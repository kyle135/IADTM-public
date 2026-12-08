//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        eth10_rx.sv
//  Module:      eth10_rx
//  Description:
//      10BASE-T receiver for FPGA pins (no PHY): decodes Manchester at 10 Mbit/s from
//      both wires of the receive pair, each read by an ordinary input and already
//      synchronised to i_clk.
//
//      The line is positive when P reads 1 and N reads 0, negative for the reverse.
//      When both read the same (idle, or a skewed edge) the last level is held. An
//      idle line therefore makes no edges, and noise has to flip both wires the
//      opposite way to count.
//
//      Decoding: every bit cell has a transition in its middle; a transition on the
//      boundary between cells comes only between equal bits. After a mid-bit
//      transition, transitions are ignored for BLANK clocks (3/4 of a bit). The next
//      one is the next mid-bit, and the bit is the level after it. No mid-bit
//      transition for TIMEOUT clocks (1.5 bits) ends the carrier.
//
//      A carrier starts at the first sample where the wires differ, without an edge,
//      so that the preamble's first transition (its first mid-bit) is not missed.
//      Preamble bits alternate; after at least MIN_PRE alternating bits, two ones in a
//      row are the end of the SFD. Bytes are then put together LSB first. Dribble
//      bits at the end are dropped.
//
//      A carrier that starts positive and has at most one transition (a link pulse's
//      negative tail after the transformer) is a normal link pulse (o_nlp).
//
//      GMII side, for ethernet_mac with gmii_rx_ce = o_rx_ce: at the SFD this
//      presents 0x55 then 0xD5 (rx_dv high) on two strobes, as the MAC's framing
//      expects; then one strobe per frame byte; and when the carrier ends, one strobe
//      with rx_dv low. o_rxd and o_rx_dv hold between strobes.
//
//  Date:        2026-12-05
//---------------------------------------------------------------------------------------
`default_nettype none
module eth10_rx
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int BLANK   = 7,                  // Clocks to ignore after a mid-bit (75 ns)
    parameter int TIMEOUT = 15,                 // Clocks without a mid-bit: carrier lost
    parameter int MIN_PRE = 8                   // Alternating bits needed before the SFD
)(  //------------------------------------------//---------------------------------------
    // Ports                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Clock (100 MHz for the defaults)
    input  wire           i_rst,                // Synchronous reset, active high
    input  wire           i_p,                  // RD+ (synchronised)
    input  wire           i_n,                  // RD- (synchronised)
    input  wire           i_invert,             // Swap P and N
    output logic          o_sof,                // SFD seen: a frame starts
    output logic          o_valid,              // o_data is the next frame byte
    output logic [7:0]    o_data,               // Frame byte
    output logic          o_eof,                // Carrier lost after an SFD: frame ends
    output logic          o_active,             // Carrier present
    output logic          o_nlp,                // Link pulse seen
    output logic [7:0]    o_rxd,                // To the MAC: gmii_rxd
    output logic          o_rx_dv,              //             gmii_rx_dv
    output logic          o_rx_ce               //             gmii_rx_ce (byte strobe)
);

    wire                  w_pos = (i_p ^ i_invert) & ~(i_n ^ i_invert);
    wire                  w_neg = ~(i_p ^ i_invert) & (i_n ^ i_invert);
    wire                  w_diff = w_pos | w_neg;

    logic                 r_lvl;                // Held line level
    logic                 r_carrier;
    logic                 r_first_lvl;          // Level the carrier started with
    logic                 r_any_edge;           // A mid-bit seen in this carrier
    logic                 r_two_edges;          // A second mid-bit seen
    logic [4:0]           r_t;                  // Clocks since the last mid-bit
    logic                 r_prev_bit;
    logic [4:0]           r_alt;                // Alternating preamble bits seen
    logic                 r_in_frame;
    logic [2:0]           r_bitn;
    logic [7:0]           r_sh;

    wire                  w_edge = w_diff && (w_pos != r_lvl);
    wire                  w_take = r_carrier && w_edge && (!r_any_edge || r_t >= 5'(BLANK));
    wire                  w_lost = r_carrier && (r_t >= 5'(TIMEOUT));

    assign o_active = r_carrier;

    always_ff @(posedge i_clk) begin
        o_sof   <= 1'b0;
        o_valid <= 1'b0;
        o_eof   <= 1'b0;
        o_nlp   <= 1'b0;
        if (i_rst) begin
            r_lvl <= 1'b0; r_carrier <= 1'b0; r_first_lvl <= 1'b0; r_any_edge <= 1'b0;
            r_two_edges <= 1'b0;
            r_t <= '0; r_prev_bit <= 1'b0; r_alt <= '0; r_in_frame <= 1'b0;
            r_bitn <= '0; r_sh <= '0; o_data <= '0;
        end else if (!r_carrier) begin
            r_t <= '0; r_any_edge <= 1'b0; r_two_edges <= 1'b0; r_alt <= '0; r_in_frame <= 1'b0; r_bitn <= '0;
            if (w_diff) begin                   // Carrier starts: take the level, no edge
                r_carrier   <= 1'b1;
                r_lvl       <= w_pos;
                r_first_lvl <= w_pos;
            end
        end else if (w_lost) begin
            r_carrier <= 1'b0;
            if (r_in_frame) o_eof <= 1'b1;
            if (!r_two_edges && r_first_lvl && !r_in_frame) o_nlp <= 1'b1;
        end else begin
            if (w_diff) r_lvl <= w_pos;
            if (w_take) begin                   // Mid-bit: the bit is the new level
                r_t        <= '0;
                r_any_edge <= 1'b1;
                if (r_any_edge) r_two_edges <= 1'b1;
                r_prev_bit <= w_pos;
                if (!r_in_frame) begin
                    if (r_any_edge && w_pos && r_prev_bit && r_alt >= 5'(MIN_PRE)) begin
                        r_in_frame <= 1'b1;     // "11": end of the SFD
                        r_bitn     <= '0;
                        o_sof      <= 1'b1;
                    end else if (r_any_edge && (w_pos != r_prev_bit)) begin
                        if (r_alt != 5'd31) r_alt <= r_alt + 1'b1;
                    end else begin
                        r_alt <= '0;
                    end
                end else begin
                    r_sh   <= {w_pos, r_sh[7:1]};
                    r_bitn <= r_bitn + 1'b1;
                    if (r_bitn == 3'd7) begin
                        o_valid <= 1'b1;
                        o_data  <= {w_pos, r_sh[7:1]};
                    end
                end
            end else begin
                r_t <= r_t + 1'b1;
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // GMII side: a preamble byte and the SFD, then the frame bytes, then rx_dv low
    //-----------------------------------------------------------------------------------
    logic                 r_sfd_next;           // Present the SFD on the next clock
    always_ff @(posedge i_clk) begin
        o_rx_ce <= 1'b0;
        if (i_rst) begin
            o_rxd <= 8'h00; o_rx_dv <= 1'b0; r_sfd_next <= 1'b0;
        end else begin
            r_sfd_next <= 1'b0;
            if (o_sof) begin
                o_rxd <= 8'h55; o_rx_dv <= 1'b1; o_rx_ce <= 1'b1; r_sfd_next <= 1'b1;
            end else if (r_sfd_next) begin
                o_rxd <= 8'hD5; o_rx_dv <= 1'b1; o_rx_ce <= 1'b1;
            end else if (o_valid) begin
                o_rxd <= o_data; o_rx_dv <= 1'b1; o_rx_ce <= 1'b1;
            end else if (o_eof) begin
                o_rx_dv <= 1'b0; o_rx_ce <= 1'b1;
            end
        end
    end

endmodule
`default_nettype wire
