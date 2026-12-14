//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ng_zed_cache.sv
//  Module:      ng_zed_cache
//  Description:
//      A read-only, direct-mapped cache of one Neo Geo ROM region in the PS DDR, on the
//      fast (DDR-side) clock, for ng_zed_mem. Lines are 2^LINE_LG bytes (4 or 16 beats
//      of 8 bytes); the data RAM holds 64-bit beats.
//
//      Request: i_req (one clock) with the byte address i_adr; o_ack (one clock) gives
//      the 8-byte beat holding it, o_beat (byte 0 of the region's beat in bits 7:0). A
//      new request may come once o_ack has been given, even while the line is still
//      being filled; it is held until the fill ends.
//      Hit: o_ack three clocks after i_req (tag and data read, then compare).
//      Miss: the line is fetched with one burst through the arbiter (o_ar_*). With WRAP
//      the burst is a WRAP burst starting at the requested beat, so it comes first and
//      o_ack goes with it; without, an INCR burst from the line's start, o_ack with the
//      requested beat. The tag is written with the last beat.
//
//      Reset (i_rst_n, only at configuration: the ROMs do not change while the image
//      runs): the tags are cleared, then o_ready rises. Nothing may be requested before.
//  Date:        2026-12-14
//---------------------------------------------------------------------------------------
`default_nettype none
module ng_zed_cache
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int          AW      = 24,        // Region bytes, log 2
    parameter int          LINE_LG = 5,         // Line bytes, log 2 (5: 4 beats, 7: 16)
    parameter int          IDX_W   = 8,         // Lines, log 2
    parameter logic [31:0] BASE    = 32'h1000_0000,
    parameter bit          WRAP    = 1'b0       // Critical beat first (WRAP burst)
)
(   //------------------------------------------//---------------------------------------
    // Clock and reset                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire              i_clk,             // [CLK] Fast clock
    input  wire              i_rst_n,
    output logic             o_ready,           // Tags cleared
    //------------------------------------------//---------------------------------------
    // Requests                                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire              i_req,
    input  wire  [AW-1:0]    i_adr,             // Byte address in the region
    output logic             o_ack,
    output logic [63:0]      o_beat,
    //------------------------------------------//---------------------------------------
    // To the arbiter                           // Descriptions
    //------------------------------------------//---------------------------------------
    output logic             o_ar_req,          // A burst wanted (held until i_ar_ack)
    output logic [31:0]      o_ar_addr,
    output logic [3:0]       o_ar_len,
    output logic [1:0]       o_ar_burst,
    input  wire              i_ar_ack,          // The arbiter took it
    input  wire              i_r_valid,         // A beat of this cache's burst
    input  wire  [63:0]      i_r_data,
    input  wire              i_r_last
);

    localparam int BEATS_LG = LINE_LG - 3;
    localparam int BEATS    = 1 << BEATS_LG;
    localparam int TAG_W    = AW - LINE_LG - IDX_W;
    localparam int LINES    = 1 << IDX_W;

    //-----------------------------------------------------------------------------------
    // Memories
    //-----------------------------------------------------------------------------------
    logic [63:0]            r_data [0:LINES*BEATS-1];
    logic [TAG_W:0]         r_tag  [0:LINES-1];
    logic [63:0]            r_data_q;
    logic [TAG_W:0]         r_tag_q;

    logic                   w_data_we, w_tag_we;
    logic [IDX_W+BEATS_LG-1:0] w_data_wa, w_data_ra;
    logic [IDX_W-1:0]       w_tag_wa, w_tag_ra;
    logic [TAG_W:0]         w_tag_wd;

    always_ff @(posedge i_clk) begin : DATA_RAM
        r_data_q <= r_data[w_data_ra];
        if (w_data_we) r_data[w_data_wa] <= i_r_data;
    end : DATA_RAM

    always_ff @(posedge i_clk) begin : TAG_RAM
        r_tag_q <= r_tag[w_tag_ra];
        if (w_tag_we) r_tag[w_tag_wa] <= w_tag_wd;
    end : TAG_RAM

    //-----------------------------------------------------------------------------------
    // Control
    //-----------------------------------------------------------------------------------
    typedef enum logic [2:0] { S_CLEAR, S_IDLE, S_READ, S_LOOK, S_AR, S_FILL } state_t;
    state_t                 r_st;
    logic [IDX_W-1:0]       r_clr;
    logic [AW-1:0]          r_adr;              // The request being served
    logic                   r_pend;             // A request came during a fill
    logic [AW-1:0]          r_pend_adr;
    logic                   r_acked;            // This fill's request has its o_ack
    logic [BEATS_LG-1:0]    r_beat;             // Beat being filled

    wire  [IDX_W-1:0]       w_idx  = r_adr[LINE_LG +: IDX_W];
    wire  [TAG_W-1:0]       w_tagv = r_adr[AW-1 -: TAG_W];
    wire  [BEATS_LG-1:0]    w_want = r_adr[3 +: BEATS_LG];
    wire                    w_hit  = (r_tag_q == {1'b1, w_tagv});

    assign w_data_ra = {w_idx, w_want};
    assign w_tag_ra  = w_idx;
    assign w_data_we = (r_st == S_FILL) && i_r_valid;
    assign w_data_wa = {w_idx, r_beat};
    assign w_tag_we  = (r_st == S_CLEAR) || (w_data_we && i_r_last);
    assign w_tag_wa  = (r_st == S_CLEAR) ? r_clr : w_idx;
    assign w_tag_wd  = (r_st == S_CLEAR) ? '0 : {1'b1, w_tagv};

    assign o_ready    = (r_st != S_CLEAR);
    assign o_ar_req   = (r_st == S_AR);
    assign o_ar_addr  = BASE + 32'({r_adr[AW-1:LINE_LG], (WRAP ? w_want : BEATS_LG'(0)), 3'd0});
    assign o_ar_len   = 4'(BEATS - 1);
    assign o_ar_burst = WRAP ? 2'b10 : 2'b01;

    always_ff @(posedge i_clk) begin : CONTROL
        o_ack <= 1'b0;
        if (!i_rst_n) begin
            r_st   <= S_CLEAR;
            r_clr  <= '0;
            r_pend <= 1'b0;
        end
        else begin
            // A request while busy is kept for later (one at most: the port waits for
            // its acknowledge, which the busy line has already given)
            if (i_req && r_st != S_IDLE) begin
                r_pend     <= 1'b1;
                r_pend_adr <= i_adr;
            end
            case (r_st)
                S_CLEAR: begin
                    r_clr <= r_clr + 1'b1;
                    if (r_clr == IDX_W'(LINES - 1)) r_st <= S_IDLE;
                end
                S_IDLE: begin
                    if (i_req) begin
                        r_adr <= i_adr; r_st <= S_READ;
                    end
                    else if (r_pend) begin
                        r_adr <= r_pend_adr; r_pend <= 1'b0; r_st <= S_READ;
                    end
                end
                S_READ: r_st <= S_LOOK;                 // Tag and data being read
                S_LOOK: begin
                    if (w_hit) begin
                        o_ack  <= 1'b1;
                        o_beat <= r_data_q;
                        r_st   <= S_IDLE;
                    end
                    else begin
                        r_beat  <= WRAP ? w_want : '0;
                        r_acked <= 1'b0;
                        r_st    <= S_AR;
                    end
                end
                S_AR: if (i_ar_ack) r_st <= S_FILL;
                S_FILL: if (i_r_valid) begin
                    r_beat <= r_beat + 1'b1;
                    if (!r_acked && r_beat == w_want) begin
                        o_ack   <= 1'b1;
                        o_beat  <= i_r_data;
                        r_acked <= 1'b1;
                    end
                    if (i_r_last) r_st <= S_IDLE;
                end
                default: r_st <= S_IDLE;
            endcase
        end
    end : CONTROL

endmodule : ng_zed_cache
`default_nettype wire
