//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        pcie_sniffer.sv
//  Module:      pcie_sniffer
//  Description:
//      Records the packets in one direction of a PCI Express 1.x lane, from the 8-bit
//      symbol stream between the link's MAC and its transceiver (250 MHz, one symbol per
//      clock). It undoes the scrambling (LFSR x^16+x^5+x^4+x^3+1, set to FFFF by COM,
//      held by SKP, advanced by every other symbol; K symbols are not scrambled), finds
//      packets by their framing symbols, counts them by kind and stores them.
//
//      Two memories of 2^AW entries of 36 bits: {K, symbol[7:0], time[26:0]}, the time
//      in i_clk cycles. "All" holds the first packets after i_arm, "TLP" the first
//      transaction packets only (the flow-control updates of an idle link fill "all" in
//      tens of milliseconds, long before a host enumerates). Both stop when full.
//
//      Ordered sets are not stored. A COM inside a packet, or a second start symbol,
//      ends it and counts in BAD.
//
//  Date:        2026-12-19
//---------------------------------------------------------------------------------------
`default_nettype none
module pcie_sniffer
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer AW = 12                   // log2 of the entries in each memory
)  (//------------------------------------------//---------------------------------------
    // Symbol clock domain (250 MHz)            // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // Symbol clock
    input  wire            i_arm,               // Pulse: empty both memories
    input  wire [26:0]     i_time,              // Free-running cycle count
    input  wire            i_k,                 // The symbol is a K symbol
    input  wire [7:0]      i_data,              // The symbol, scrambled
    output wire [287:0]    o_counts,            // Nine 32-bit counts, see COUNT_* below
    output wire [AW:0]     o_all_len,           // Entries used in "all"
    output wire [AW:0]     o_tlp_len,           // Entries used in "TLP"
    //------------------------------------------//---------------------------------------
    // Read port                                // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_rd_clk,            // Read clock
    input  wire [AW-1:0]   i_rd_adr,            // Entry
    output logic [35:0]    o_rd_all,            // "All" entry, two clocks later
    output logic [35:0]    o_rd_tlp             // "TLP" entry, two clocks later
);
    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [7:0] K_COM = 8'hBC;       // K28.5
    localparam logic [7:0] K_SKP = 8'h1C;       // K28.0
    localparam logic [7:0] K_SDP = 8'h5C;       // K28.2: start of a DLLP
    localparam logic [7:0] K_STP = 8'hFB;       // K27.7: start of a TLP
    localparam logic [7:0] K_END = 8'hFD;       // K29.7
    localparam logic [7:0] K_EDB = 8'hFE;       // K30.7: end of a nullified TLP
    // Positions in o_counts (32 bits each)
    localparam int COUNT_ACK = 0, COUNT_NAK = 1, COUNT_FC1 = 2, COUNT_FC2 = 3, COUNT_UPD = 4,
                   COUNT_OTHER = 5, COUNT_TLP = 6, COUNT_EDB = 7, COUNT_BAD = 8, COUNTS = 9;

    //-----------------------------------------------------------------------------------
    // Functions
    //-----------------------------------------------------------------------------------
    // Eight serial steps of the scrambler: the byte it makes for data 00 and its next
    // state. The output bit is lfsr[15], sent first as bit 0.
    function automatic logic [23:0] scramble_step(input logic [15:0] lfsr);
        logic [15:0] s;
        logic [7:0]  b;
        begin
            s = lfsr;
            b = 8'h00;
            for (int n = 0; n < 8; n = n + 1) begin
                b[n] = s[15];
                s = {s[14:0], 1'b0} ^ (s[15] ? 16'h0039 : 16'h0000);
            end
            scramble_step = {b, s};
        end
    endfunction

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs; no reset: i_arm and COM set the state)
    logic          r_k0 = 1'b0, r_k1 = 1'b0, r_k2 = 1'b0;   // Symbol pipeline
    logic [7:0]    r_d0 = '0, r_d1 = '0, r_d2 = '0;
    logic [15:0]   r_lfsr = '1;                 // Scrambler state for r_d0
    logic          r_start_dl = 1'b0, r_start_tl = 1'b0;    // r_d1 starts a packet
    logic          r_end = 1'b0, r_edb = 1'b0, r_com = 1'b0;
    logic          r_in = 1'b0;                 // Inside a packet
    logic          r_tlp = 1'b0;                // ... that is a TLP
    logic          r_type = 1'b0;               // r_d1 is a DLLP's type byte
    logic          r_we_all = 1'b0, r_we_tlp = 1'b0;        // r_d2 is stored
    logic [26:0]   r_time = '0;
    logic [AW:0]   r_all_ptr = '0, r_tlp_ptr = '0;
    logic [COUNTS-1:0] r_hit = '0;              // One pulse per count
    logic [32*COUNTS-1:0] r_count = '0;         // 32 bits each
    logic [35:0]   r_mem_all [0:(1<<AW)-1];
    logic [35:0]   r_mem_tlp [0:(1<<AW)-1];
    logic [35:0]   r_q_all, r_q_tlp;

    // Combinational signals
    logic [23:0]   c_step;
    logic          c_start;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_step    = scramble_step(r_lfsr);
    assign c_start   = r_start_dl | r_start_tl;
    assign o_all_len = r_all_ptr;
    assign o_tlp_len = r_tlp_ptr;
    assign o_counts  = r_count;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : DESCRAMBLE
        r_k0 <= i_k;
        r_d0 <= i_data;
        r_k1 <= r_k0;
        r_d1 <= r_k0 ? r_d0 : (r_d0 ^ c_step[23:16]);
        if (r_k0 && r_d0 == K_COM)         r_lfsr <= 16'hFFFF;
        else if (!(r_k0 && r_d0 == K_SKP)) r_lfsr <= c_step[15:0];
        r_start_dl <= r_k0 && (r_d0 == K_SDP);
        r_start_tl <= r_k0 && (r_d0 == K_STP);
        r_end      <= r_k0 && (r_d0 == K_END || r_d0 == K_EDB);
        r_edb      <= r_k0 && (r_d0 == K_EDB);
        r_com      <= r_k0 && (r_d0 == K_COM);
    end : DESCRAMBLE

    always_ff @(posedge i_clk) begin : FRAME
        r_k2     <= r_k1;
        r_d2     <= r_d1;
        r_time   <= i_time;
        r_hit    <= '0;
        r_type   <= r_start_dl;
        r_we_all <= c_start | (r_in & ~r_com);
        r_we_tlp <= r_start_tl | (r_in & r_tlp & ~r_com & ~r_start_dl);
        if (c_start) begin
            r_in  <= 1'b1;
            r_tlp <= r_start_tl;
        end
        else if (r_end | r_com)
            r_in <= 1'b0;
        r_hit[COUNT_BAD] <= r_in & (c_start | r_com);
        r_hit[COUNT_TLP] <= r_in & r_tlp & r_end & ~r_edb;
        r_hit[COUNT_EDB] <= r_in & r_tlp & r_end & r_edb;
        if (r_type & ~r_k1) begin
            case (r_d1[7:4])
                4'h0:             r_hit[COUNT_ACK]   <= 1'b1;
                4'h1:             r_hit[COUNT_NAK]   <= 1'b1;
                4'h4, 4'h5, 4'h6: r_hit[COUNT_FC1]   <= 1'b1;
                4'hC, 4'hD, 4'hE: r_hit[COUNT_FC2]   <= 1'b1;
                4'h8, 4'h9, 4'hA: r_hit[COUNT_UPD]   <= 1'b1;
                default:          r_hit[COUNT_OTHER] <= 1'b1;   // power management, vendor
            endcase
        end
    end : FRAME

    always_ff @(posedge i_clk) begin : COUNT
        for (int n = 0; n < COUNTS; n = n + 1)
            if (r_hit[n]) r_count[32*n +: 32] <= r_count[32*n +: 32] + 32'd1;
    end : COUNT

    always_ff @(posedge i_clk) begin : STORE_ALL
        if (r_we_all & ~r_all_ptr[AW]) r_mem_all[r_all_ptr[AW-1:0]] <= {r_k2, r_d2, r_time};
        if (i_arm)                          r_all_ptr <= '0;
        else if (r_we_all & ~r_all_ptr[AW]) r_all_ptr <= r_all_ptr + 1'b1;
    end : STORE_ALL

    always_ff @(posedge i_clk) begin : STORE_TLP
        if (r_we_tlp & ~r_tlp_ptr[AW]) r_mem_tlp[r_tlp_ptr[AW-1:0]] <= {r_k2, r_d2, r_time};
        if (i_arm)                          r_tlp_ptr <= '0;
        else if (r_we_tlp & ~r_tlp_ptr[AW]) r_tlp_ptr <= r_tlp_ptr + 1'b1;
    end : STORE_TLP

    always_ff @(posedge i_rd_clk) begin : READ_PORT
        r_q_all  <= r_mem_all[i_rd_adr];
        r_q_tlp  <= r_mem_tlp[i_rd_adr];
        o_rd_all <= r_q_all;
        o_rd_tlp <= r_q_tlp;
    end : READ_PORT
endmodule : pcie_sniffer
`default_nettype wire
