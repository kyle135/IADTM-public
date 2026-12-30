//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sprite_engine_cache.sv
//  Module:      sprite_engine_cache
//  Description:
//      The texture cache (specification, section 10): lines of 32 bytes, one place for each
//      address. Every dot of a line passes through, in order, one a clock, whether or not it
//      needs a texel.
//
//      AHEAD: a dot's tag is looked up as soon as the walk gives it. A miss takes the tag
//      over at once and asks memory for the line; then the dot waits in a FIFO. Up to eight
//      reads are asked for ahead, and each has a place kept for its 32 bytes.
//
//      BEHIND: a dot leaves the FIFO with its 8 bytes. One that missed waits for its read,
//      and only then is that line written into the cache, so an earlier dot has always had
//      what was there before. Four clocks are left between the last dot of a sprite and the
//      first of the next, so that dots of two sprites never meet where they are blended.
//      This has to be done here, for in the FIFO dots close up.
//
//      A line that ends early (i_stop) drops its dots. What they asked for is still waited
//      for and goes into the cache, since the tags say it is there, and dots of the next
//      line leave only after that. A new frame clears every tag, one a clock, so textures
//      may change in vertical blank.
//
//      A line whose read was answered with an error is kept with a mark, and its dots are.
//
//  Date:        2026-12-29
//---------------------------------------------------------------------------------------
`default_nettype none
module sprite_engine_cache
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int          CACHE_KB = 16,       // Size, a power of two
    parameter int          DOT_FIFO = 64,       // Dots that wait, a power of two
    parameter int          NW       = 1         // Bits that a dot carries through unchanged
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // Clock
    input  wire            i_rst_n,             // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Control                                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_frame_go,          // A frame begins: textures may have changed
    input  wire            i_stop,              // A line or a frame begins: drop the dots
    input  wire            i_wait,              // No dot may leave yet
    output logic           o_hold,              // The tags are being cleared: no dots yet
    output logic           o_left,              // There are dots still to come
    //------------------------------------------//---------------------------------------
    // Dots in, sprite_engine_walk              // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_ready,             // They move on in this clock
    input  wire            i_dot_valid,         // A dot
    input  wire            i_dot_last,          // Its sprite's last
    input  wire            i_dot_read,          // It has a texel, at i_dot_adr
    input  wire  [31:3]    i_dot_adr,           // The 8 bytes it is in
    input  wire  [NW-1:0]  i_dot_with,          // What goes with it
    //------------------------------------------//---------------------------------------
    // Dots out, sprite_engine_color            // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_dot_valid,         // A dot
    output logic           o_dot_bad,           // Its texel's read gave an error
    output logic [63:0]    o_dot_dat,           // The 8 bytes, if it has a texel
    output logic [NW-1:0]  o_dot_with,
    //------------------------------------------//---------------------------------------
    // AXI read master                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_turn,              // The list loader isn't reading
    output logic           o_reading,           // A read is asked for or on its way
    output logic [31:5]    o_araddr,            // Aligned to 32 bytes
    output logic           o_arvalid,           // Four beats of 8 bytes, INCR
    input  wire            i_arready,           // The address is taken
    input  wire  [63:0]    i_rdata,             // Read data
    input  wire            i_rerror,            // With i_rvalid: an error
    input  wire            i_rvalid             // A beat is there; it is always taken
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int LINES = CACHE_KB * 32;       // Of 32 bytes
    localparam int IW    = $clog2(LINES);       // Bits of a place
    localparam int TW    = 27 - IW;             // Bits of a tag
    localparam int FW    = $clog2(DOT_FIFO);
    localparam int READS = 8;                   // Asked for ahead

    localparam logic [2:0] GAP = 3'd4;          // Clocks between two sprites

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef struct packed {                     // A dot in the FIFO
        logic          last;
        logic          read;                    // It has a texel
        logic          miss;                    // Its line comes with the oldest read
        logic [IW-1:0] place;                   // Where its line is
        logic [1:0]    beat;                    // Which 8 bytes of it
        logic [NW-1:0] with_;
    } dot_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Memories that are read in the same clock
    (* ram_style = "distributed" *) logic [NW+IW+4:0] r_fifo [0:DOT_FIFO-1];
    (* ram_style = "distributed" *) logic [31:5] r_adr [0:READS-1];     // The lines asked for

    // Registered signals (flip-flop outputs)
    logic               r_clear;                // The tags are being cleared
    logic [IW-1:0]      r_clear_at;             // This one
    logic               r1_valid;               // Clock 1: the tag is there
    logic               r1_last;
    logic               r1_read;
    logic [31:3]        r1_adr;
    logic [NW-1:0]      r1_with;
    logic               r2_valid;               // Clock 2: into the FIFO, and the queue of reads
    logic               r2_gone;                // The dot was dropped, its read wasn't
    logic               r2_last;
    logic               r2_read;
    logic               r2_miss;
    logic [31:3]        r2_adr;
    logic [NW-1:0]      r2_with;
    logic [FW:0]        r_put;                  // The FIFO's ends, a bit more than an address
    logic [FW:0]        r_get;
    logic [3:0]         r_new;                  // Reads: the next one's place,
    logic [3:0]         r_ask;                  // the next to be asked for,
    logic [3:0]         r_come;                 // the next to come in,
    logic [3:0]         r_keep;                 // and the next to go into the cache
    logic [3:0]         r_orphans;              // The oldest so many have no dot any more
    logic [1:0]         r_beat;                 // Beat to come
    logic [READS-1:0]   r_bad;                  // Reads with an error
    logic [2:0]         r_gap;                  // Clocks until the next sprite's dots may leave
    logic               r3_valid;               // A dot has left the FIFO: its data is there
    logic               r3_miss;
    logic [1:0]         r3_beat;
    logic               r3_read;
    logic [64:0]        r3_came;                // {error, 8 bytes} straight from its read
    logic [NW-1:0]      r3_with;

    // Combinational signals
    logic               c_go;                   // Clocks 0 to 2 move on
    logic               c_full;                 // The FIFO is
    logic               c_same;                 // The dot before took the same place's tag over
    logic               c_miss;                 // Clock 1's line isn't there
    logic               c_push;                 // Clock 2's dot goes into the FIFO
    logic               c_new;                  // Its read into the queue
    dot_t               c_head;                 // The oldest dot in the FIFO
    logic               c_here;                 // The oldest read has come in
    logic               c_leave;                // The oldest dot leaves
    logic               c_store;                // The oldest read's line goes into the cache
    logic               c_ask;                  // The next read goes out
    logic [3:0]         c_waiting;              // Reads in the queue
    logic [31:5]        c_store_adr;
    logic [255:0]       c_store_dat;
    logic [64:0]        c_dat;                  // Clock 3's data
    logic               c_tag_wr;
    logic [IW-1:0]      c_tag_adr;
    logic [TW:0]        c_tag_dat;

    // Wire / connectivity signals
    wire  [TW:0]        w_tag;                  // {valid, tag}
    wire  [64:0]        w_line [0:3];           // Each 8 bytes of a line, and its error bit
    wire                w_unused;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_unused    = &{1'b0, w_line[1][64], w_line[2][64], w_line[3][64], c_store_adr};

    // Ahead. The tag memory gives what was there before a write in the same clock, so the
    // tag that the dot before has just written is taken from that dot
    assign c_full      = ((r_put - r_get) == (FW+1)'(DOT_FIFO));
    assign c_waiting   = r_new - r_keep;
    assign c_go        = !(r2_valid && ((r2_miss && (c_waiting == 4'(READS))) || (!r2_gone && c_full)));
    assign c_same      = r2_valid && r2_miss && (r2_adr[5 +: IW] == r1_adr[5 +: IW]);
    assign c_miss      = r1_valid && r1_read &&
                         ({1'b1, r1_adr[31 -: TW]} != (c_same ? {1'b1, r2_adr[31 -: TW]} : w_tag));
    assign c_push      = c_go && r2_valid && !r2_gone && !i_stop;
    assign c_new       = c_go && r2_valid && r2_miss;
    assign o_ready     = c_go;
    assign o_hold      = r_clear;

    always_comb begin : TAG_WRITE
        c_tag_wr  = c_go && c_miss && !i_stop;
        c_tag_adr = r1_adr[5 +: IW];
        c_tag_dat = {1'b1, r1_adr[31 -: TW]};
        if (r_clear) begin
            c_tag_wr  = 1'b1;
            c_tag_adr = r_clear_at;
            c_tag_dat = '0;
        end
    end : TAG_WRITE

    // Behind
    assign c_head      = r_fifo[r_get[FW-1:0]];
    assign c_here      = (r_come != r_keep);
    assign c_leave     = (r_put != r_get) && !i_wait && (r_gap == 3'd0) && (r_orphans == 4'd0) &&
                         (!c_head.miss || c_here);
    assign c_store     = c_here && ((r_orphans != 4'd0) || (c_leave && c_head.miss));
    assign c_store_adr = r_adr[r_keep[2:0]];
    assign c_dat       = r3_miss ? r3_came : {w_line[0][64], w_line[r3_beat][63:0]};
    assign o_left      = r1_valid || (r2_valid && !r2_gone) || (r_put != r_get) || r3_valid || o_dot_valid;

    // Reads
    assign c_ask       = (r_ask != r_new) && i_turn && (!o_arvalid || i_arready);
    assign o_reading   = o_arvalid || (r_come != r_ask);

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : CLEAR
        if (!i_rst_n || i_frame_go) begin
            r_clear    <= 1'b1;
            r_clear_at <= '0;
        end
        else if (r_clear) begin
            r_clear_at <= r_clear_at + IW'(1);
            if (r_clear_at == '1) r_clear <= 1'b0;
        end
    end : CLEAR

    always_ff @(posedge i_clk) begin : AHEAD
        if (!i_rst_n) begin
            r1_valid <= 1'b0;
            r2_valid <= 1'b0;
            r2_gone  <= 1'b0;
            r_put    <= '0;
        end
        else begin
            if (c_go) begin
                r1_valid <= i_dot_valid;
                r2_valid <= r1_valid;
                r2_gone  <= 1'b0;
            end
            if (c_push) r_put <= r_put + (FW+1)'(1);
            if (i_stop) begin
                // A miss in clock 2 has its tag written already, so its read must be made
                r1_valid <= 1'b0;
                r2_valid <= !c_go && r2_miss;
                r2_gone  <= 1'b1;
                r_put    <= '0;
            end
        end
    end : AHEAD

    always_ff @(posedge i_clk) begin : BEHIND
        if (!i_rst_n) begin
            r_get       <= '0;
            r_gap       <= '0;
            r3_valid    <= 1'b0;
            o_dot_valid <= 1'b0;
        end
        else if (i_stop) begin
            r_get       <= '0;
            r_gap       <= '0;
            r3_valid    <= 1'b0;
            o_dot_valid <= 1'b0;
        end
        else begin
            r3_valid    <= c_leave;
            o_dot_valid <= r3_valid;
            if (c_leave) r_get <= r_get + (FW+1)'(1);
            if (c_leave && c_head.last) r_gap <= GAP;
            else if (r_gap != 3'd0) r_gap <= r_gap - 3'd1;
        end
    end : BEHIND

    always_ff @(posedge i_clk) begin : READING
        if (!i_rst_n) begin
            r_new     <= '0;
            r_ask     <= '0;
            r_come    <= '0;
            r_keep    <= '0;
            r_orphans <= '0;
            r_beat    <= '0;
            o_arvalid <= 1'b0;
        end
        else begin
            if (c_new) r_new <= r_new + 4'd1;
            if (c_ask) r_ask <= r_ask + 4'd1;
            if (c_ask) o_arvalid <= 1'b1;
            else if (i_arready) o_arvalid <= 1'b0;
            if (i_rvalid) begin
                r_beat <= r_beat + 2'd1;
                if (r_beat == 2'd3) r_come <= r_come + 4'd1;
            end
            if (c_store) r_keep <= r_keep + 4'd1;
            // With i_stop all that are in the queue lose their dots
            r_orphans <= (i_stop ? c_waiting : r_orphans) + 4'(c_new && (i_stop || r2_gone)) -
                         4'(c_store && (i_stop || (r_orphans != 4'd0)));
        end
    end : READING

    // Data beside the valid bits
    always_ff @(posedge i_clk) begin : DATA
        if (c_go) begin
            r1_last <= i_dot_last;
            r1_read <= i_dot_read;
            r1_adr  <= i_dot_adr;
            r1_with <= i_dot_with;
            r2_last <= r1_last;
            r2_read <= r1_read;
            r2_miss <= c_miss;
            r2_adr  <= r1_adr;
            r2_with <= r1_with;
        end
        if (c_push) r_fifo[r_put[FW-1:0]] <= {r2_last, r2_read, r2_miss, r2_adr[5 +: IW], r2_adr[4:3], r2_with};
        if (c_new)  r_adr[r_new[2:0]] <= r2_adr[31:5];
        if (c_ask)  o_araddr <= r_adr[r_ask[2:0]];
        if (i_rvalid) r_bad[r_come[2:0]] <= i_rerror || (r_bad[r_come[2:0]] && (r_beat != 2'd0));
        r3_miss    <= c_head.miss;
        r3_beat    <= c_head.beat;
        r3_read    <= c_head.read;
        r3_with    <= c_head.with_;
        r3_came    <= {r_bad[r_keep[2:0]], c_store_dat[{c_head.beat, 6'd0} +: 64]};
        o_dot_bad  <= r3_read && c_dat[64];
        o_dot_dat  <= c_dat[63:0];
        o_dot_with <= r3_with;
    end : DATA

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    simple_dual_port_memory
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D                  ( TW + 1            ), // {valid, tag}
        .B                  ( TW + 1            ), // Written whole
        .N                  ( LINES             ), // One a line
        .A                  ( IW                )) // Address bits
    u_tags                                         //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]    Clock
        .i_rst_n            ( i_rst_n           ), // [I][1]    Not used (RESET_RDAT 0)
        .i_wadr             ( c_tag_adr         ), // [I][IW]
        .i_wena             ( c_tag_wr          ), // [I][1]    Write
        .i_wstrb            ( 1'b1              ), // [I][1]
        .i_wdat             ( c_tag_dat         ), // [I][TW+1]
        .i_radr             ( i_dot_adr[5 +: IW]), // [I][IW]
        .i_rena             ( c_go              ), // [I][1]    Read
        .i_rstrb            ( 1'b1              ), // [I][1]    Not used (READ_STRB 0)
        .i_einj_mask        ( '0                ), // [I][TW+1] Not used (INJECT_PORT 0)
        .o_rdat             ( w_tag             )); // [O][TW+1] Read data

    genvar gb;
    generate
        for (gb = 0; gb < 4; gb = gb + 1) begin : gen_beat
            // A read's beats, until its line goes into the cache whole
            (* ram_style = "distributed" *) logic [63:0] r_came [0:READS-1];
            always_ff @(posedge i_clk) begin : COME
                if (i_rvalid && (r_beat == gb[1:0])) r_came[r_come[2:0]] <= i_rdata;
            end : COME
            assign c_store_dat[64*gb +: 64] = r_came[r_keep[2:0]];

            // Each 8 bytes of a line in a memory of their own: a line is written in one clock,
            // and the filter of build step 6 reads one in one
            simple_dual_port_memory
            #(  //---------------------------------//------------------------------------
                // Parameters                      // Descriptions
                //---------------------------------//------------------------------------
                .D          ( 65                ), // {error, 8 bytes}
                .B          ( 65                ), // Written whole
                .N          ( LINES             ), // A beat of each line
                .A          ( IW                )) // Address bits
            u_data                                 //------------------------------------
            (   //---------------------------------//------------------------------------
                // Ports                           // Direction, width, description
                //---------------------------------//------------------------------------
                .i_clk      ( i_clk             ), // [I][1]    Clock
                .i_rst_n    ( i_rst_n           ), // [I][1]    Not used (RESET_RDAT 0)
                .i_wadr     ( c_store_adr[5 +: IW] ), // [I][IW]
                .i_wena     ( c_store           ), // [I][1]    Write
                .i_wstrb    ( 1'b1              ), // [I][1]
                .i_wdat     ( {r_bad[r_keep[2:0]], c_store_dat[64*gb +: 64]} ), // [I][65]
                .i_radr     ( c_head.place      ), // [I][IW]
                .i_rena     ( 1'b1              ), // [I][1]    Read
                .i_rstrb    ( 1'b1              ), // [I][1]    Not used (READ_STRB 0)
                .i_einj_mask( '0                ), // [I][65]   Not used (INJECT_PORT 0)
                .o_rdat     ( w_line[gb]        )); // [O][65]  Read data
        end : gen_beat
    endgenerate

endmodule : sprite_engine_cache
`default_nettype wire
