//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        hit_sh2_dmac.sv
//  Module:      hit_sh2_dmac
//  Description:
//      SH7604 DMA controller (HM section 9): two channels, dual address mode.
//      Registers on the peripheral port: SAR0/1, DAR0/1, TCR0/1 and CHCR0/1
//      (H'FFFFFF80-9C), DMAOR (H'FFFFFFB0), all longwords, and DRCR0/1 (H'FFFFFE71/72,
//      bytes). VCRDMA0/1 stay in hit_sh2_intc, which gives the vector.
//
//      A channel transfers while DE = 1, DMAOR.DME = 1 and TE, NMIF and AE are 0, on a
//      request: auto request (AR = 1), or DREQ (AR = 0, DRCR.RS = 0) by level (DS = 0;
//      DL picks high or low) or by edge (DS = 1; DL = 0 falling, 1 rising), the pin
//      synchronized by two flops. RS = 1 and 2 take the SCI's RXI and TXI (HM table
//      9.6), its interrupt requests: they go when the SCI's access clears the flag
//      (0 with hit_sh2's SCI = 0). Single address mode (TA = 1, a device with DACK) is not built: such
//      a channel never transfers.
//
//      One engine moves one transfer unit at a time: a read, then a write, of a byte,
//      a word or a longword; a 16-byte unit reads four longwords from SAR and writes
//      them to DAR (VERIFY O for its destination). Then SAR, DAR and TCR are updated,
//      TCR = 0 sets TE, and TE with IE requests DEI. TCR counts units, longwords for
//      16-byte units (a final unit with TCR 1-3 writes only that many, HM 9.3.8); 0
//      means 2^24. A byte or word is moved to its byte lanes at the destination.
//      Accesses to H'FFFFFE00 up use the peripheral bus, the rest the external bus at
//      A26-A0: the DMAC never looks in the cache.
//
//      Bus modes: cycle-steal (TB = 0) gives the bus back after each unit (o_yield:
//      a waiting CPU access goes first); burst (TB = 1) keeps it until the channel
//      ends (o_own), or until a level DREQ goes away. One DREQ edge starts one
//      cycle-steal unit, or a whole burst transfer.
//      Priority (DMAOR.PR): channel 0 first, or round robin, the channel just served
//      going last; channel 1 first after reset (VERIFY N).
//
//      Ending early: a DE or DME write of 0, NMIF (set by each NMI edge, i_nmi_ev) or
//      AE stops the channels after the unit in progress (VERIFY P). An address error
//      (HM table 4.6 for the DMAC: a misaligned access; a longword in H'FFFFFE00-
//      FFFFFEFF; a byte in H'FFFFFF00-FFFFFFFF) skips that access (a read gives 0),
//      finishes the unit, sets AE and pulses o_dmae: the CPU takes vector 10.
//      TE, AE and NMIF clear when written 0 after a read of 1.
//
//      Trace: o_trd marks each write the DMAC makes, with its channel, address, size
//      and value, for the monitor's D records.
//  Date:        2026-12-13
//---------------------------------------------------------------------------------------
`default_nettype none
module hit_sh2_dmac
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Fabric clock
    input  wire           i_ce,                 // CPU clock enable
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Peripheral port (its registers)          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_pb_req,             // Access request
    input  wire  [8:0]    i_pb_adr,             // A8-A0
    input  wire           i_pb_we,              // Write
    input  wire  [3:0]    i_pb_be,              // Byte enables
    input  wire  [31:0]   i_pb_wdat,            // Write data
    output logic [31:0]   o_pb_rdat,            // Read data, by address alone (hit_sh2.sv)
    //------------------------------------------//---------------------------------------
    // Master port (to hit_sh2's bus arbiter)   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_req,                // Access request (held until ready)
    output logic [31:0]   o_adr,                // Byte address
    output logic          o_onc,                // ... on chip: the peripheral bus
    output logic          o_we,                 // Write
    output logic [3:0]    o_be,                 // Byte enables
    output logic [31:0]   o_wdat,               // Write data, on its lanes
    output logic          o_own,                // A unit in progress, or a burst holds the bus
    output logic          o_yield,              // A cycle-steal unit ends
    input  wire           i_ready,              // Access done
    input  wire  [31:0]   i_rdat,               // Read data, on its lanes
    //------------------------------------------//---------------------------------------
    // Pins, events, interrupts                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [1:0]    i_dreq,               // DREQ1, DREQ0 pins
    input  wire           i_sci_rxi,            // The SCI's RXI (RS = 1) and TXI (RS = 2)
    input  wire           i_sci_txi,
    input  wire           i_nmi_ev,             // An NMI edge
    output logic [1:0]    o_dei,                // Transfer end interrupt requests
    output logic          o_dmae,               // Address error (one clock)
    output logic          o_busy,               // A unit in progress or a channel requests
    //------------------------------------------//---------------------------------------
    // Trace                                    // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_trd,                // A DMA write is done
    output logic          o_trd_ch,             // ... by this channel
    output logic [31:0]   o_trd_adr,            // ... at this address
    output logic [1:0]    o_trd_sz,             // ... of this size (0 byte, 1 word, 2 long)
    output logic [31:0]   o_trd_val             // ... this value (zero-extended)
);
    //-----------------------------------------------------------------------------------
    // Registers
    //-----------------------------------------------------------------------------------
    logic [31:0]  r_sar [2];
    logic [31:0]  r_dar [2];
    logic [23:0]  r_tcr [2];
    logic [15:0]  r_chcr [2];                   // DM SM TS AR AM AL DS DL TB TA IE TE DE
    logic [1:0]   r_drcr [2];
    logic [3:0]   r_dmaor;                      // PR AE NMIF DME
    logic [1:0]   r_terd;                       // TE read as 1, by channel
    logic         r_aerd, r_nmird;

    wire  [6:0]   w_lw   = i_pb_adr[8:2];
    wire          w_rd   = i_ce && i_pb_req && !i_pb_we;
    wire          w_wrl  = i_ce && i_pb_req && i_pb_we && i_pb_be == 4'hF;   // longwords
    wire          w_dme  = r_dmaor[0];
    wire          w_nmif = r_dmaor[1];
    wire          w_ae   = r_dmaor[2];
    wire          w_pr   = r_dmaor[3];

    always_comb begin
        o_pb_rdat = 32'h0;
        if (!i_pb_we) begin
            for (int c = 0; c < 2; c++) begin
                if (w_lw == 7'h60 + 7'(4 * c)) o_pb_rdat = r_sar[c];
                if (w_lw == 7'h61 + 7'(4 * c)) o_pb_rdat = r_dar[c];
                if (w_lw == 7'h62 + 7'(4 * c)) o_pb_rdat = {8'h0, r_tcr[c]};
                if (w_lw == 7'h63 + 7'(4 * c)) o_pb_rdat = {16'h0, r_chcr[c]};
            end
            if (w_lw == 7'h6C) o_pb_rdat = {28'h0, r_dmaor};
            if (w_lw == 7'h1C) o_pb_rdat = {8'h0, 6'h0, r_drcr[0], 6'h0, r_drcr[1], 8'h0};
        end
    end

    //-----------------------------------------------------------------------------------
    // Requests
    //-----------------------------------------------------------------------------------
    logic [1:0]   r_dq1, r_dq2, r_dq3;          // DREQ synchronizer and last level
    logic [1:0]   r_edge;                       // a DREQ edge waits
    logic [1:0]   r_bedge;                      // an edge started a burst: it continues
    logic [1:0]   w_en, w_req;
    always_comb begin
        for (int c = 0; c < 2; c++) begin
            w_en[c]  = r_chcr[c][0] && w_dme && !r_chcr[c][1] && !w_nmif && !w_ae &&
                       !r_chcr[c][3];
            w_req[c] = w_en[c] && (r_chcr[c][9] ||
                       (r_drcr[c] == 2'd0 && (r_chcr[c][6] ? (r_edge[c] || r_bedge[c])
                                                           : r_dq2[c] == r_chcr[c][5])) ||
                       (r_drcr[c] == 2'd1 && i_sci_rxi) || (r_drcr[c] == 2'd2 && i_sci_txi));
        end
    end
    wire  [1:0]   w_dedge;
    assign w_dedge[0] = r_chcr[0][5] ? (r_dq2[0] && !r_dq3[0]) : (!r_dq2[0] && r_dq3[0]);
    assign w_dedge[1] = r_chcr[1][5] ? (r_dq2[1] && !r_dq3[1]) : (!r_dq2[1] && r_dq3[1]);

    //-----------------------------------------------------------------------------------
    // Engine
    //-----------------------------------------------------------------------------------
    typedef enum logic [1:0] { S_IDLE, S_RD, S_WR } st_t;
    st_t          r_st;
    logic         r_ch;                         // the channel of the unit in progress
    logic [1:0]   r_i;                          // access within the unit
    logic [2:0]   r_nwr;                        // writes in the unit
    logic [31:0]  r_buf [4];
    logic         r_aeu;                        // an address error in this unit
    logic         r_rr;                         // round robin: channel 1 goes first
    logic         r_hv;                         // burst: the bus stays with channel r_hch
    logic         r_hch;

    wire  [15:0]  w_cc   = r_chcr[r_ch];
    wire  [1:0]   w_ts   = w_cc[11:10];
    wire          w_16   = w_ts == 2'd3;
    wire  [1:0]   w_sz   = w_16 ? 2'd2 : w_ts;          // access size
    wire  [1:0]   w_dm   = w_cc[15:14];
    wire  [1:0]   w_sm   = w_cc[13:12];
    wire  [31:0]  w_n    = w_16 ? 32'd16 : (w_ts == 2'd2) ? 32'd4 : (w_ts == 2'd1) ? 32'd2 : 32'd1;
    wire  [31:0]  w_off  = {28'h0, r_i, 2'b00};

    // VERIFY O: a 16-byte unit's destination is DAR + 0, 4, 8, 12 unless DM = fixed
    wire  [31:0]  w_radr = r_sar[r_ch] + (w_16 ? w_off : 32'd0);
    wire  [31:0]  w_wadr = r_dar[r_ch] + ((w_16 && w_dm != 2'd0) ? w_off : 32'd0);
    wire  [31:0]  w_adr  = (r_st == S_WR) ? w_wadr : w_radr;
    wire          w_onc  = w_adr[31:9] == 23'h7F_FFFF;
    wire          w_aerr = (w_sz == 2'd1 && w_adr[0]) ||
                           (w_sz == 2'd2 && w_adr[1:0] != 2'b00) ||
                           (w_onc && w_sz == 2'd2 && !w_adr[8]) ||
                           (w_onc && w_sz == 2'd0 && w_adr[8]);
    wire          w_act  = r_st != S_IDLE;
    wire          w_done = i_ce && w_act && (w_aerr || i_ready);
    wire          w_last = (r_st == S_WR) && (32'(r_i) + 32'd1 >= 32'(r_nwr));
    wire  [23:0]  w_tcrn = r_tcr[r_ch] - (w_16 ? 24'(r_nwr) : 24'd1);

    // the value a byte or word unit moves, from its source lanes
    logic [31:0]  w_rval;
    always_comb begin
        unique case (w_sz)
            2'd0: begin
                unique case (w_radr[1:0])
                    2'd0:    w_rval = {24'h0, i_rdat[31:24]};
                    2'd1:    w_rval = {24'h0, i_rdat[23:16]};
                    2'd2:    w_rval = {24'h0, i_rdat[15:8]};
                    default: w_rval = {24'h0, i_rdat[7:0]};
                endcase
            end
            2'd1:    w_rval = {16'h0, w_radr[1] ? i_rdat[15:0] : i_rdat[31:16]};
            default: w_rval = i_rdat;
        endcase
    end

    function automatic logic [3:0] be_of(input logic [1:0] sz, input logic [1:0] a);
        unique case (sz)
            2'd0:    return 4'b1000 >> a;
            2'd1:    return a[1] ? 4'b0011 : 4'b1100;
            default: return 4'b1111;
        endcase
    endfunction

    wire  [31:0]  w_wval = w_16 ? r_buf[r_i] : r_buf[0];
    always_comb begin
        o_req  = w_act && !w_aerr;
        o_adr  = w_adr;
        o_onc  = w_onc;
        o_we   = r_st == S_WR;
        o_be   = be_of(w_sz, w_adr[1:0]);
        o_wdat = (w_sz == 2'd0) ? {4{w_wval[7:0]}} : (w_sz == 2'd1) ? {2{w_wval[15:0]}} : w_wval;
        o_own  = w_act || r_hv;
        o_yield = w_done && w_last && !w_cc[4];
        o_busy = w_act || (|w_req);
        o_dei  = {r_chcr[1][2] && r_chcr[1][1], r_chcr[0][2] && r_chcr[0][1]};
        o_dmae = w_done && w_last && (r_aeu || w_aerr);
        o_trd     = w_done && r_st == S_WR && !w_aerr;
        o_trd_ch  = r_ch;
        o_trd_adr = w_wadr;
        o_trd_sz  = w_sz;
        o_trd_val = (w_sz == 2'd0) ? {24'h0, w_wval[7:0]} :
                    (w_sz == 2'd1) ? {16'h0, w_wval[15:0]} : w_wval;
    end

    // The next channel to serve
    logic         w_go;
    logic         w_gch;
    always_comb begin
        w_go = 1'b0; w_gch = 1'b0;
        if (r_hv && w_req[r_hch]) begin
            w_go = 1'b1; w_gch = r_hch;
        end else if (w_req == 2'b11) begin
            w_go = 1'b1; w_gch = w_pr ? r_rr : 1'b0;
        end else if (|w_req) begin
            w_go = 1'b1; w_gch = w_req[1];
        end
    end

    //-----------------------------------------------------------------------------------
    // State
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            for (int c = 0; c < 2; c++) begin
                r_sar[c] <= '0; r_dar[c] <= '0; r_tcr[c] <= '0;     // undefined on the chip
                r_chcr[c] <= '0; r_drcr[c] <= '0;
            end
            r_dmaor <= '0; r_terd <= '0; r_aerd <= 1'b0; r_nmird <= 1'b0;
            r_dq1 <= 2'b11; r_dq2 <= 2'b11; r_dq3 <= 2'b11; r_edge <= '0; r_bedge <= '0;
            r_st <= S_IDLE; r_ch <= 1'b0; r_i <= '0; r_nwr <= '0; r_aeu <= 1'b0;
            r_rr <= 1'b1; r_hv <= 1'b0; r_hch <= 1'b0;
            for (int k = 0; k < 4; k++) r_buf[k] <= '0;
        end else if (i_ce) begin
            r_dq1 <= i_dreq; r_dq2 <= r_dq1; r_dq3 <= r_dq2;
            for (int c = 0; c < 2; c++) begin
                if (w_dedge[c] && w_en[c] && r_chcr[c][6]) r_edge[c] <= 1'b1;
                if (!w_en[c]) begin r_edge[c] <= 1'b0; r_bedge[c] <= 1'b0; end
            end

            //---------------------------------------------------------------- registers
            if (w_rd) begin
                for (int c = 0; c < 2; c++)
                    if (w_lw == 7'h63 + 7'(4 * c) && r_chcr[c][1]) r_terd[c] <= 1'b1;
                if (w_lw == 7'h6C && w_ae)   r_aerd  <= 1'b1;
                if (w_lw == 7'h6C && w_nmif) r_nmird <= 1'b1;
            end
            if (w_wrl) begin
                for (int c = 0; c < 2; c++) begin
                    if (w_lw == 7'h60 + 7'(4 * c)) r_sar[c] <= i_pb_wdat;
                    if (w_lw == 7'h61 + 7'(4 * c)) r_dar[c] <= i_pb_wdat;
                    if (w_lw == 7'h62 + 7'(4 * c)) r_tcr[c] <= i_pb_wdat[23:0];
                    if (w_lw == 7'h63 + 7'(4 * c)) begin
                        r_chcr[c] <= {i_pb_wdat[15:2],
                                      r_chcr[c][1] && (i_pb_wdat[1] || !r_terd[c]),
                                      i_pb_wdat[0]};
                        r_terd[c] <= 1'b0;
                    end
                end
                if (w_lw == 7'h6C) begin
                    r_dmaor <= {i_pb_wdat[3], w_ae && (i_pb_wdat[2] || !r_aerd),
                                w_nmif && (i_pb_wdat[1] || !r_nmird), i_pb_wdat[0]};
                    r_aerd <= 1'b0; r_nmird <= 1'b0;
                end
            end
            if (i_pb_req && i_pb_we && w_lw == 7'h1C) begin
                if (i_pb_be[2]) r_drcr[0] <= i_pb_wdat[17:16];
                if (i_pb_be[1]) r_drcr[1] <= i_pb_wdat[9:8];
            end
            if (i_nmi_ev) r_dmaor[1] <= 1'b1;

            //------------------------------------------------------------------- engine
            if (!w_act) begin
                if (w_go) begin
                    r_st <= S_RD; r_ch <= w_gch; r_i <= '0; r_aeu <= 1'b0;
                    r_nwr <= (r_chcr[w_gch][11:10] != 2'd3) ? 3'd1 :
                             (r_tcr[w_gch] == 24'd0 || r_tcr[w_gch] >= 24'd4) ? 3'd4 :
                             3'(r_tcr[w_gch]);
                    r_edge[w_gch] <= 1'b0;
                    if (r_chcr[w_gch][6] && r_chcr[w_gch][4] && !r_chcr[w_gch][9])
                        r_bedge[w_gch] <= 1'b1;
                end else if (r_hv && !w_req[r_hch]) begin
                    r_hv <= 1'b0;                                   // a level DREQ went away
                end
            end else if (w_done) begin
                if (w_aerr) r_aeu <= 1'b1;
                if (r_st == S_RD) begin
                    if (w_16) r_buf[r_i] <= w_aerr ? 32'h0 : i_rdat;
                    else      r_buf[0]   <= w_aerr ? 32'h0 : w_rval;
                    if (w_16 && r_i != 2'd3) r_i <= r_i + 2'd1;
                    else begin r_st <= S_WR; r_i <= '0; end
                end else if (!w_last) begin
                    r_i <= r_i + 2'd1;
                end else begin
                    // the unit is done: SAR, DAR, TCR, TE, AE, priority, the bus
                    r_st <= S_IDLE;
                    if (w_16)                r_sar[r_ch] <= r_sar[r_ch] + 32'd16;
                    else if (w_sm == 2'd1)   r_sar[r_ch] <= r_sar[r_ch] + w_n;
                    else if (w_sm == 2'd2)   r_sar[r_ch] <= r_sar[r_ch] - w_n;
                    if (w_dm == 2'd1)        r_dar[r_ch] <= r_dar[r_ch] + w_n;
                    else if (w_dm == 2'd2)   r_dar[r_ch] <= r_dar[r_ch] - w_n;
                    r_tcr[r_ch] <= w_tcrn;
                    if (w_tcrn == 24'd0) begin
                        r_chcr[r_ch][1] <= 1'b1;
                        r_bedge[r_ch]   <= 1'b0;
                    end
                    if (r_aeu || w_aerr) r_dmaor[2] <= 1'b1;
                    r_rr  <= !r_ch;
                    r_hv  <= w_cc[4] && w_tcrn != 24'd0;
                    r_hch <= r_ch;
                end
            end
        end
    end

    wire unused = &{1'b0, i_pb_adr[1:0], i_pb_wdat[31:24], i_pb_be[3], i_pb_be[0],
                    w_cc[9:5], w_cc[3:0]};
endmodule
`default_nettype wire
