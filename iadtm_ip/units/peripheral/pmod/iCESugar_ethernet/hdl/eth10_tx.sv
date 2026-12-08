//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        eth10_tx.sv
//  Module:      eth10_tx
//  Description:
//      10BASE-T transmit PHY for FPGA pins (no PHY chip): takes GMII-style bytes from
//      ethernet_mac and sends them as Manchester at 10 Mbit/s on one twisted pair,
//      driven as a pseudo-differential pair of outputs.
//
//      Byte slots: a free-running 800 ns slot (8 bits x 2 halves x HALF_BIT clocks).
//      o_tx_ce is high on the last clock of every slot; the MAC moves one byte on it
//      (connect it to the MAC's gmii_tx_ce). On that same clock this PHY takes the
//      MAC's current gmii_tx_en / gmii_txd (the byte the MAC presented at the previous
//      strobe) and sends it during the next slot, LSB first. The MAC supplies the
//      preamble, SFD and FCS, and its 12-byte IFG is 9.6 us here, as 10BASE-T needs.
//
//      Manchester per IEEE 802.3: the first half of a bit cell is the complement of the
//      bit, the second half the bit. After a frame (gmii_tx_en low at a strobe) the line
//      stays positive for 300 ns (TP_IDL), then goes idle.
//
//      Line states on (o_p, o_n): positive (1, 0), negative (0, 1), idle (0, 0), so no
//      DC flows through the transformer while idle. i_invert swaps P and N on the
//      active states.
//
//      While idle, a normal link pulse (positive, 100 ns) goes out at the start of a
//      slot every NLP_PERIOD clocks (16 ms by default, spec 8-24 ms; the period is
//      rounded up to whole slots), so the far end reports a 10 Mbit/s half-duplex link.
//
//  Date:        2026-12-05
//---------------------------------------------------------------------------------------
`default_nettype none
module eth10_tx
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int HALF_BIT   = 5,               // Clocks per half bit (5 at 100 MHz)
    parameter int NLP_PERIOD = 1_600_000,       // Clocks between link pulses (16 ms)
    parameter int NLP_WIDTH  = 10,              // Link pulse width in clocks (100 ns)
    parameter int IDL_WIDTH  = 30               // TP_IDL width in clocks (300 ns)
)(  //------------------------------------------//---------------------------------------
    // Ports                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Clock
    input  wire           i_rst,                // Synchronous reset, active high
    input  wire  [7:0]    i_txd,                // MAC gmii_txd
    input  wire           i_tx_en,              // MAC gmii_tx_en
    output wire           o_tx_ce,              // Byte strobe to the MAC (gmii_tx_ce)
    input  wire           i_invert,             // Swap P and N
    output logic          o_p,                  // TD+ line
    output logic          o_n,                  // TD- line
    output wire           o_busy,               // A frame or TP_IDL going out
    output wire           o_nlp                 // Link pulse going out
);

    typedef enum logic [1:0] { M_IDLE, M_DATA, M_TPIDL, M_NLP } mode_t;

    mode_t                r_mode;
    logic [$clog2(HALF_BIT)-1:0] r_hc;          // Clock within the half bit
    logic                 r_ph;                 // 0: first half, 1: second half
    logic [2:0]           r_bitn;               // Bit within the slot
    logic [7:0]           r_sh;                 // Byte in this slot
    logic [$clog2(IDL_WIDTH+NLP_WIDTH+1)-1:0] r_cnt; // TP_IDL / link pulse timer
    logic [$clog2(NLP_PERIOD+1)-1:0] r_nlp_cnt; // Clocks since the last link pulse

    localparam int CW = $clog2(IDL_WIDTH+NLP_WIDTH+1);
    localparam int NW = $clog2(NLP_PERIOD+1);

    wire                  w_half_end = (r_hc == ($clog2(HALF_BIT))'(HALF_BIT - 1));
    wire                  w_slot_end = w_half_end && r_ph && (r_bitn == 3'd7);

    assign o_tx_ce = w_slot_end;
    assign o_busy  = (r_mode == M_DATA) || (r_mode == M_TPIDL);
    assign o_nlp   = (r_mode == M_NLP);

    always_ff @(posedge i_clk) begin
        if (i_rst) begin
            r_mode <= M_IDLE; r_hc <= '0; r_ph <= 1'b0; r_bitn <= '0; r_sh <= '0;
            r_cnt <= '0; r_nlp_cnt <= '0;
        end else begin
            // Free-running bit and slot timing
            r_hc <= w_half_end ? '0 : r_hc + 1'b1;
            if (w_half_end) begin
                r_ph <= ~r_ph;
                if (r_ph) r_bitn <= r_bitn + 1'b1;
            end

            if (r_mode == M_DATA || r_mode == M_TPIDL) r_nlp_cnt <= '0;
            else if (r_nlp_cnt != NW'(NLP_PERIOD))   r_nlp_cnt <= r_nlp_cnt + 1'b1;

            if (w_slot_end) begin               // Next slot: what goes out in it
                r_cnt <= '0;
                if (i_tx_en) begin
                    r_mode <= M_DATA;
                    r_sh   <= i_txd;
                end else if (r_mode == M_DATA) begin
                    r_mode <= M_TPIDL;
                end else if (r_nlp_cnt >= NW'(NLP_PERIOD - 1)) begin
                    r_mode    <= M_NLP;
                    r_nlp_cnt <= '0;
                end else begin
                    r_mode <= M_IDLE;
                end
            end else begin
                if (r_cnt != CW'(IDL_WIDTH + NLP_WIDTH)) r_cnt <= r_cnt + 1'b1;
                if ((r_mode == M_TPIDL && r_cnt == CW'(IDL_WIDTH - 1)) ||
                    (r_mode == M_NLP   && r_cnt == CW'(NLP_WIDTH - 1)))
                    r_mode <= M_IDLE;
            end
        end
    end

    // Line level: 1 positive, 0 negative; registered outputs.
    logic                 c_active, c_level;
    always_comb begin
        c_active = 1'b1;
        case (r_mode)
            M_DATA:          c_level = r_ph ? r_sh[r_bitn] : ~r_sh[r_bitn];
            M_TPIDL, M_NLP:  c_level = 1'b1;
            default: begin   c_active = 1'b0; c_level = 1'b0; end
        endcase
    end

    always_ff @(posedge i_clk) begin
        if (i_rst || !c_active) begin
            o_p <= 1'b0; o_n <= 1'b0;
        end else begin
            o_p <= c_level ^ i_invert;
            o_n <= ~c_level ^ i_invert;
        end
    end

endmodule
`default_nettype wire
