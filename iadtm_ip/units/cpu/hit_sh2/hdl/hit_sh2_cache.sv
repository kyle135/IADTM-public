//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        hit_sh2_cache.sv
//  Module:      hit_sh2_cache
//  Description:
//      SH7604 cache (HM section 8): 4 KB, four ways of 64 lines of 16 bytes, mixed
//      instructions and data, write-through, pseudo-LRU replacement, and CCR
//      (H'FFFFFE92). It sits between hit_sh2_core's bus port and the pins and decodes
//      the address areas of HM table 8.2 by A31-A29:
//        000 cache area: cached when CCR.CE = 1;
//        001 cache-through, 111 I/O (and 100, 101): straight to the bus;
//        010 associative purge: a write clears the valid bit of the way whose tag
//            matches (any size; a read gives 0 and changes nothing);
//        011 address array: the tag, LRU and valid bit of entry A9-A4 in the way
//            CCR.W1-W0 picks (longwords);
//        110 data array: the 4 KB as RAM, way A11-A10, entry A9-A4, byte A3-A0.
//      The purge and array areas never reach the bus. The arrays answer at once; a purge
//      takes 2 clocks (HM 8.4.7).
//
//      Reads in the cache area with CE = 1 compare all four ways' tags (in two-way
//      mode too, HM 8.4.5). A hit answers in the clock of the request, so the core
//      sees the one-clock memory of Gate 1. A miss fills the line with four longword
//      reads marked o_bus_burst, starting with the longword after the wanted one so
//      that the wanted one comes last (HM 8.4.1, figure 8.4); its data goes to the
//      core with the fourth. With OD = 1 (data) or ID = 1 (instructions) a miss reads
//      only what was asked and leaves the cache alone. TAS.B's read never looks in the
//      cache (HM 8.4.4).
//      Writes always go to the bus. In the cache area with CE = 1, a hit also writes
//      the bytes to the way that hit, when the bus write is done (HM 8.4.2).
//      The LRU (HM tables 8.3, 8.4) is updated by a read hit, a write hit and a fill.
//      In two-way mode (TW = 1) a fill replaces way 2 or 3 by LRU bit 0, and ways 0
//      and 1 are 2 KB of RAM in the data array area.
//      CP = 1 clears every valid bit and every LRU; CP reads 0. Reset clears CCR only:
//      the arrays keep their contents (HM 8.5.1). They start at 0 at configuration.
//
//      Decisions the HM leaves open, marked VERIFY in sh2_ref.py and HIT_SH2_GATE2.md:
//        I  two-way replacement: way 2 when LRU bit 0 is 1, else way 3;
//        J  an LRU value no row of table 8.4 selects (32 of 64; software is told to
//           write only 0) replaces way 3;
//        K  a cache-through write and TAS.B's read leave the LRU alone;
//        L  the address array's unused bits read 0; a purge-area read gives 0;
//           A28-A12 of the data array area are ignored;
//        M  a fill writes the tag and valid bit with its last longword, not its first.
//
//      PAIR = 1: each read of a fill brings two words, the one at o_bus_adr and, on
//      i_bus_rdat_mate, the other of its 8 bytes: first the 8 bytes without the wanted
//      word, then those with it, its own address on o_bus_adr. So the wanted one still
//      comes last.
//
//      ENABLE = 0 (the SH-1 build): no cache; every access goes to the bus and CCR
//      reads 0.
//  Date:        2026-12-13
//---------------------------------------------------------------------------------------
`default_nettype none
module hit_sh2_cache
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter bit         ENABLE = 1'b1,        // 0: no cache (SH-1)
    parameter bit         PAIR   = 1'b0         // 1: a fill is two reads of 8 bytes, not four of 4
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Fabric clock
    input  wire           i_ce,                 // CPU clock enable
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // CPU side (hit_sh2_core's bus port)       // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_req,                // Cycle request
    input  wire  [31:0]   i_adr,                // Byte address
    input  wire           i_we,                 // Write
    input  wire  [3:0]    i_be,                 // Byte enables, bit 3 = D31-D24
    input  wire  [31:0]   i_wdat,               // Write data
    input  wire           i_ifetch,             // Instruction fetch
    input  wire           i_tas,                // TAS.B's read
    input  wire           i_ahead,              // No request: is i_adr here? Changes nothing, also not the LRU
    output logic          o_ready,              // Cycle done
    output logic [31:0]   o_rdat,               // Read data
    output logic          o_ahead_hit,          // It is, and its data is on o_ahead_rdat in this clock
    output logic [31:0]   o_ahead_rdat,
    //------------------------------------------//---------------------------------------
    // External bus                             // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_bus_req,            // Cycle request
    output logic [26:0]   o_bus_adr,            // Byte address, A26-A0
    output logic          o_bus_we,             // Write
    output logic [3:0]    o_bus_be,             // Byte enables
    output logic [31:0]   o_bus_wdat,           // Write data
    output logic          o_bus_burst,          // Part of a line fill
    output logic          o_bus_more,           // ... and more of the fill follows
    input  wire           i_bus_ready,          // Cycle done
    input  wire  [31:0]   i_bus_rdat,           // Read data
    input  wire  [31:0]   i_bus_rdat_mate,      // With PAIR, in a line fill: the other word of its 8 bytes
    //------------------------------------------//---------------------------------------
    // Peripheral port (CCR)                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_pb_req,             // Access request
    input  wire  [8:0]    i_pb_adr,             // A8-A0
    input  wire           i_pb_we,              // Write
    input  wire  [3:0]    i_pb_be,              // Byte enables
    input  wire  [31:0]   i_pb_wdat,            // Write data
    output logic [31:0]   o_pb_rdat             // Read data, by address alone (hit_sh2.sv)
);
    //-----------------------------------------------------------------------------------
    // CCR: W1 W0 - CP TW OD ID CE (CP is not kept: it acts and reads 0)
    //-----------------------------------------------------------------------------------
    logic [7:0]   r_ccr;
    wire          w_ccr_adr = i_pb_adr[8:2] == 7'h24 && i_pb_be[1];               // H'FE92
    wire          w_ccr_sel = i_pb_req && w_ccr_adr;
    wire          w_ccr_wr  = i_ce && w_ccr_sel && i_pb_we;
    wire          w_cp      = ENABLE && w_ccr_wr && i_pb_wdat[12];
    wire          w_cce     = ENABLE && r_ccr[0];
    wire          w_id      = r_ccr[1];
    wire          w_od      = r_ccr[2];
    wire          w_tw      = r_ccr[3];
    wire  [1:0]   w_ccrw    = r_ccr[7:6];

    assign o_pb_rdat = (w_ccr_adr && !i_pb_we) ? {16'h0, r_ccr, 8'h0} : 32'h0;

    //-----------------------------------------------------------------------------------
    // Arrays: tags and data in RAM; valid bits and LRU in flops (CP clears them at once)
    //-----------------------------------------------------------------------------------
    logic [18:0]  r_tag  [256];                 // {way, entry}
    logic [3:0]   r_v    [64];                  // valid, by way
    logic [5:0]   r_lru  [64];

    initial begin
        for (int i = 0; i < 256; i++) r_tag[i] = '0;
        for (int i = 0; i < 64; i++) begin r_v[i] = '0; r_lru[i] = '0; end
    end

    wire  [2:0]   w_area  = i_adr[31:29];
    wire  [5:0]   w_ent   = i_adr[9:4];
    wire  [18:0]  w_tagin = i_adr[28:10];
    wire  [5:0]   w_lru   = r_lru[w_ent];
    wire  [3:0]   w_v     = r_v[w_ent];

    // Tag compare, all four ways
    logic [3:0]   w_hitv;
    logic [1:0]   w_hway;
    always_comb begin
        w_hway = 2'd0;
        for (int w = 0; w < 4; w++) begin
            w_hitv[w] = w_v[w] && r_tag[{w[1:0], w_ent}] == w_tagin;
            if (w_hitv[w]) w_hway = w[1:0];
        end
    end
    wire          w_hit = |w_hitv;

    // The way a fill replaces (HM table 8.4; VERIFY I and J)
    logic [1:0]   w_rway;
    always_comb begin
        if (w_tw)                                       w_rway = w_lru[0] ? 2'd2 : 2'd3;
        else if (w_lru[5] && w_lru[4] && w_lru[3])      w_rway = 2'd0;
        else if (!w_lru[5] && w_lru[2] && w_lru[1])     w_rway = 2'd1;
        else if (!w_lru[4] && !w_lru[2] && w_lru[0])    w_rway = 2'd2;
        else                                            w_rway = 2'd3;
    end

    // LRU after an access to way w (HM table 8.3)
    function automatic logic [5:0] lru_use(input logic [5:0] l, input logic [1:0] w);
        logic [5:0] n;
        n = l;
        unique case (w)
            2'd0: begin n[5] = 1'b0; n[4] = 1'b0; n[3] = 1'b0; end
            2'd1: begin n[5] = 1'b1; n[2] = 1'b0; n[1] = 1'b0; end
            2'd2: begin n[4] = 1'b1; n[2] = 1'b1; n[0] = 1'b0; end
            default: begin n[3] = 1'b1; n[1] = 1'b1; n[0] = 1'b1; end
        endcase
        return n;
    endfunction

    //-----------------------------------------------------------------------------------
    // Access kinds
    //-----------------------------------------------------------------------------------
    wire          w_purge  = ENABLE && w_area == 3'b010;
    wire          w_aarr   = ENABLE && w_area == 3'b011;
    wire          w_darr   = ENABLE && w_area == 3'b110;
    wire          w_inside = w_purge || w_aarr || w_darr;
    wire          w_cached = w_cce && w_area == 3'b000;
    wire          w_lookup = w_cached && !i_we && !i_tas;           // a cached read
    wire          w_rhit   = w_lookup && w_hit;
    wire          w_fill   = w_lookup && !w_hit && !(i_ifetch ? w_id : w_od);
    wire          w_whit   = w_cached && i_we && w_hit;

    logic [1:0]   r_beat;                       // fill longwords done
    logic         r_purge;                      // a purge's second clock
    wire          w_last   = r_beat == (PAIR ? 2'd1 : 2'd3);
    wire  [1:0]   w_bword  = PAIR ? {i_adr[3] ^ !r_beat[0], i_adr[2]}
                                  : i_adr[3:2] + 2'd1 + r_beat;   // wanted longword last
    wire          w_step   = i_ce && i_req;
    assign o_bus_more = i_req && w_fill && !w_last;

    // Data array read port: the way that hit, the data array area's own address, or the
    // way a fill writes
    logic [9:0]   w_radr;
    logic [31:0]  w_rword;
    wire  [31:0]  w_q [2];                      // of the even words, of the odd words
    always_comb begin
        w_radr  = w_darr ? i_adr[11:2] : {w_hway, w_ent, i_adr[3:2]};
        w_rword = w_q[w_radr[0]];
    end

    //-----------------------------------------------------------------------------------
    // CPU side and bus
    //-----------------------------------------------------------------------------------
    always_comb begin
        o_ready = 1'b0; o_rdat = i_bus_rdat;
        o_bus_req = 1'b0; o_bus_adr = i_adr[26:0]; o_bus_we = i_we; o_bus_be = i_be;
        o_bus_wdat = i_wdat; o_bus_burst = 1'b0;
        if (i_req) begin
            if (w_inside) begin
                o_ready = !(w_purge && i_we) || r_purge;
                if (w_darr)      o_rdat = w_rword;
                else if (w_aarr) o_rdat = {3'b000, r_tag[{w_ccrw, w_ent}], w_lru, 1'b0,
                                           w_v[w_ccrw], 2'b00};
                else             o_rdat = 32'h0;
            end else if (w_rhit) begin
                o_ready = 1'b1;
                o_rdat  = w_rword;
            end else if (w_fill) begin
                o_bus_req   = 1'b1;
                o_bus_adr   = {i_adr[26:4], w_bword, 2'b00};
                o_bus_be    = 4'hF;
                o_bus_burst = 1'b1;
                o_ready     = i_bus_ready && w_last;
            end else begin
                o_bus_req = 1'b1;
                o_ready   = i_bus_ready;
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // Looking ahead for the core (hit_sh2_core, FAST): a hit alone, never the bus
    //-----------------------------------------------------------------------------------
    assign o_ahead_hit  = i_ahead && w_cached && w_hit;
    assign o_ahead_rdat = w_rword;

    //-----------------------------------------------------------------------------------
    // Array writes: one port each for the tags, the even words and the odd words
    //-----------------------------------------------------------------------------------
    logic         w_twe;
    logic [7:0]   w_tadr;
    logic [3:0]   w_dbe;
    logic [9:0]   w_dadr;
    logic [31:0]  w_dwd;
    logic         w_dpair;                      // The other word of the 8 bytes as well
    always_comb begin
        w_twe = 1'b0; w_tadr = {w_ccrw, w_ent};
        w_dbe = 4'h0; w_dadr = w_radr; w_dwd = i_wdat; w_dpair = 1'b0;
        if (w_step) begin
            if (w_aarr && i_we) begin
                w_twe = 1'b1;
            end else if (w_darr && i_we) begin
                w_dbe = i_be;
            end else if (w_fill && i_bus_ready) begin
                w_dadr = {w_rway, w_ent, w_bword};
                w_dwd  = i_bus_rdat;
                w_dbe  = 4'hF;
                w_dpair = PAIR;
                w_twe  = w_last;
                w_tadr = {w_rway, w_ent};
            end else if (w_whit && i_bus_ready) begin
                w_dbe = i_be;
            end
        end
    end

    // Plain always, not always_ff: the initial block above also writes these arrays,
    // which Questa rejects for always_ff (vlog-7061, as in VER-061). Same hardware.
    always @(posedge i_clk) begin
        if (w_twe) r_tag[w_tadr] <= w_tagin;
    end

    // The data: for the even words and the odd ones four byte lanes each (3 = D31-D24), by
    // {way, entry, word bit 1}. Each is a RAM of its own, or Vivado makes registers of them
    for (genvar b = 0; b < 2; b++) begin : g_half
        wire         w_mine = w_dadr[0] == 1'(b);
        wire  [31:0] w_d    = (!PAIR || w_mine) ? w_dwd : i_bus_rdat_mate;
        for (genvar l = 0; l < 4; l++) begin : g_lane
            (* ram_style = "distributed" *)
            logic [7:0] r_data [512];
            initial for (int i = 0; i < 512; i++) r_data[i] = '0;
            always @(posedge i_clk)
                if (w_dbe[l] && (w_mine || w_dpair)) r_data[w_dadr[9:1]] <= w_d[8 * l +: 8];
            assign w_q[b][8 * l +: 8] = r_data[w_radr[9:1]];
        end
    end

    //-----------------------------------------------------------------------------------
    // CCR, fill sequence, valid bits and LRU (plain always: r_v and r_lru are preloaded
    // by the initial block, vlog-7061)
    //-----------------------------------------------------------------------------------
    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_ccr  <= 8'h00;
            r_beat <= 2'd0;
            r_purge <= 1'b0;
        end else if (i_ce) begin
            r_purge <= i_req && w_purge && i_we && !r_purge;
            if (w_ccr_wr) r_ccr <= ENABLE ? (i_pb_wdat[15:8] & 8'hCF) : 8'h00;
            if (w_step && w_fill && i_bus_ready) r_beat <= w_last ? 2'd0 : r_beat + 2'd1;
        end
        if (w_cp) begin
            for (int i = 0; i < 64; i++) begin r_v[i] <= '0; r_lru[i] <= '0; end
        end else if (w_step) begin
            if (w_purge && i_we) begin
                r_v[w_ent] <= w_v & ~w_hitv;
            end else if (w_aarr && i_we) begin
                r_v[w_ent][w_ccrw] <= i_adr[2];
                r_lru[w_ent]       <= i_wdat[9:4];
            end else if (w_rhit) begin
                r_lru[w_ent] <= lru_use(w_lru, w_hway);
            end else if (w_fill && i_bus_ready && w_last) begin
                r_v[w_ent][w_rway] <= 1'b1;
                r_lru[w_ent]       <= lru_use(w_lru, w_rway);
            end else if (w_whit && i_bus_ready) begin
                r_lru[w_ent] <= lru_use(w_lru, w_hway);
            end
        end
    end

    wire unused = &{1'b0, PAIR ? 32'd0 : i_bus_rdat_mate, i_pb_adr[1:0], i_pb_be[3:2], i_pb_be[0], i_pb_wdat[31:16],
                       i_pb_wdat[7:0]};
endmodule
`default_nettype wire
