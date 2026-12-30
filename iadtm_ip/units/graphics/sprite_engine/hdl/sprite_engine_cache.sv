//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sprite_engine_cache.sv
//  Module:      sprite_engine_cache
//  Description:
//      The texture cache (specification, section 10): lines of 32 bytes, one place for each
//      address. Every dot of a line passes through, in order, whether or not it needs a texel.
//      A smooth dot has up to four, in up to four lines, and the cache gives one line a clock.
//      So the four lines used last are kept beside it, whole, and all texels come from those.
//
//      AHEAD: the lines that a dot needs are held against the four that will be kept when its
//      turn comes. It takes a clock for each one that is new, and at least one: a dot goes on
//      as so many steps, each with one line to fetch or none, and its last has the dot. Which of
//      the four is replaced follows from the line: one place for even and odd rows (of
//      blocks), by one for even and odd lines. Then a step's tag is looked up. A miss takes the
//      tag over at once and asks memory for the line, and the step waits in a FIFO. Up to eight
//      reads are asked for ahead, and each has a place kept for its 32 bytes.
//
//      BEHIND: a step leaves the FIFO, and its line goes from the cache to the four. One that
//      missed waits for its read, and only then is that line written into the cache, so an
//      earlier one has always had what was there before. Then the dot's texels are picked from
//      the four. Four clocks are left between the last dot of a sprite and the first of the
//      next, so that dots of two sprites never meet where they are blended. This has to be done
//      here, for in the FIFO they close up.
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
    parameter int          DOT_FIFO = 64,       // Steps that wait, a power of two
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
    input  wire  [3:0]     i_dot_need,          // The texels it needs: upper left and right,
                                                // lower left and right
    input  wire  [131:0]   i_dot_place,         // Where each is, in units of 4 bits
    input  wire  [1:0]     i_dot_low,           // The lowest bit of the upper and the lower row
    input  wire            i_dot_apart,         // Left and right aren't neighbours in the texture
    input  wire  [NW-1:0]  i_dot_with,          // What goes with it
    //------------------------------------------//---------------------------------------
    // Dots out, sprite_engine_color            // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_dot_valid,         // A dot
    output logic [3:0]     o_dot_bad,           // Texels it needs whose read gave an error
    output logic [127:0]   o_dot_dat,           // For each texel the 32 bits that it is in
    output logic [11:0]    o_dot_at,            // and where in them, in units of 4 bits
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
    localparam int DB    = NW + 37;             // Bits of a dot_t
    localparam int SB    = DB + IW + 5;         // and of a step_t

    localparam logic [2:0] GAP = 3'd4;          // Clocks between two sprites

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef struct packed {                     // What a dot needs once its lines are there
        logic          last;                    // Its sprite's last
        logic [3:0]    need;
        logic [7:0]    from;                    // Which of the four lines each texel is in
        logic [23:0]   at;                      // And where in it, in units of 4 bits
        logic [NW-1:0] with_;
    } dot_t;
    typedef struct packed {                     // A step in the FIFO
        logic          done;                    // The dot's last
        logic          fetch;                   // It has a line to fetch
        logic          miss;                    // It comes with the oldest read
        logic [1:0]    to;                      // Which of the four it replaces
        logic [IW-1:0] place;                   // Where it is in the cache
        logic [DB-1:0] dot;                     // A dot_t
    } step_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Memories that are read in the same clock
    (* ram_style = "distributed" *) logic [SB-1:0] r_fifo [0:DOT_FIFO-1];
    (* ram_style = "distributed" *) logic [31:5] r_adr [0:READS-1];     // The lines asked for

    // Registered signals (flip-flop outputs)
    logic               r_clear;                // The tags are being cleared
    logic [IW-1:0]      r_clear_at;             // This one
    logic               ra_valid;               // Two clocks before the tags: the lines it needs
    logic [3:0]         ra_want;                // By their places among the four
    logic [31:5]        ra_line [0:3];
    dot_t               ra_dot;
    logic               rb_valid;               // The clock before: the ones that are new
    logic [3:0]         rb_new;                 // and haven't gone on yet
    logic [31:5]        rb_line [0:3];
    dot_t               rb_dot;
    logic [3:0]         r_four_valid;           // The lines that will be kept when the dots
    logic [31:5]        r_four [0:3];           // up to there have left
    logic               r1_valid;               // Clock 1: the tag is there
    logic               r1_done;
    logic               r1_fetch;
    logic [1:0]         r1_to;
    logic [31:5]        r1_adr;
    dot_t               r1_dot;
    logic               r2_valid;               // Clock 2: into the FIFO, and the queue of reads
    logic               r2_gone;                // The step was dropped, its read wasn't
    logic               r2_done;
    logic               r2_fetch;
    logic               r2_miss;
    logic [1:0]         r2_to;
    logic [31:5]        r2_adr;
    dot_t               r2_dot;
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
    logic               r3_valid;               // A step has left the FIFO: its line is there
    logic               r3_done;
    logic               r3_fetch;
    logic               r3_miss;
    logic [1:0]         r3_to;
    logic [256:0]       r3_came;                // {error, 32 bytes} straight from its read
    dot_t               r3_dot;
    logic               r4_valid;               // A dot, and its lines are among the four
    dot_t               r4_dot;

    // Combinational signals
    logic               c_go;                   // Clocks 1 and 2 move on
    logic               c_full;                 // The FIFO is
    logic [3:0]         c_want;                 // Lines that a dot from the walk needs
    logic [31:5]        c_want_line [0:3];
    logic [7:0]         c_from;                 // And which of them each of its texels is in
    logic [3:0]         c_new;                  // Lines that won't be there yet
    logic [1:0]         c_pick;                 // The one to go on now
    logic               c_done;                 // After it there is no other
    logic               c_same;                 // The step before took the same place's tag over
    logic               c_miss;                 // Clock 1's line isn't there
    logic               c_push;                 // Clock 2's step goes into the FIFO
    logic               c_queue;                // Its read into the queue
    step_t              c_head;                 // The oldest step in the FIFO
    dot_t               c_head_dot;
    logic               c_here;                 // The oldest read has come in
    logic               c_leave;                // The oldest step leaves
    logic               c_store;                // The oldest read's line goes into the cache
    logic               c_ask;                  // The next read goes out
    logic [3:0]         c_waiting;              // Reads in the queue
    logic [31:5]        c_store_adr;
    logic [255:0]       c_store_dat;
    logic [256:0]       c_line;                 // Clock 3's line
    logic [3:0]         c_bad;
    logic               c_tag_wr;
    logic [IW-1:0]      c_tag_adr;
    logic [TW:0]        c_tag_dat;

    // Wire / connectivity signals
    wire  [TW:0]        w_tag;                  // {valid, tag}
    wire  [64:0]        w_line [0:3];           // Each 8 bytes of a line, and its error bit
    wire  [1023:0]      w_kept;                 // The four lines
    wire  [127:0]       w_picked;               // Each texel's 32 bits
    wire  [3:0]         w_error;                // Whether each of the four has an error
    wire                w_unused;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_unused    = &{1'b0, w_line[1][64], w_line[2][64], w_line[3][64], c_store_adr, r4_dot.last};

    // Which of the four a texel's line goes to. Texels side by side are in one line or in two
    // that follow each other, so the lowest bit of the line's address tells them apart, and
    // the lowest bit of the row does so for those above each other. Where the texture repeats
    // they can be far apart: then the second takes the place that the first doesn't
    always_comb begin : PLACES
        for (int i = 0; i < 4; i++) begin
            c_from[2*i+1] = i_dot_low[i/2];
            c_from[2*i]   = (i_dot_apart && (i % 2 == 1)) ? !i_dot_place[33*(i-1)+6] : i_dot_place[33*i+6];
        end
        for (int k = 0; k < 4; k++) begin
            c_want[k]      = 1'b0;
            c_want_line[k] = i_dot_place[6 +: 27];
            for (int i = 3; i >= 0; i--)        // Two in the same place are in the same line
                if (i_dot_need[i] && (c_from[2*i +: 2] == k[1:0])) begin
                    c_want[k]      = 1'b1;
                    c_want_line[k] = i_dot_place[33*i+6 +: 27];
                end
            c_new[k] = ra_want[k] && !(r_four_valid[k] && (r_four[k] == ra_line[k]));
        end
    end : PLACES
    assign c_pick      = rb_new[0] ? 2'd0 : rb_new[1] ? 2'd1 : rb_new[2] ? 2'd2 : 2'd3;
    assign c_done      = ((rb_new & (rb_new - 4'd1)) == 4'd0);

    // The tag memory gives what was there before a write in the same clock, so the
    // tag that the step before has just written is taken from that step
    assign c_full      = ((r_put - r_get) == (FW+1)'(DOT_FIFO));
    assign c_waiting   = r_new - r_keep;
    assign c_go        = !(r2_valid && ((r2_miss && (c_waiting == 4'(READS))) || (!r2_gone && c_full)));
    assign c_same      = r2_valid && r2_miss && (r2_adr[5 +: IW] == r1_adr[5 +: IW]);
    assign c_miss      = r1_valid && r1_fetch &&
                         ({1'b1, r1_adr[31 -: TW]} != (c_same ? {1'b1, r2_adr[31 -: TW]} : w_tag));
    assign c_push      = c_go && r2_valid && !r2_gone && !i_stop;
    assign c_queue     = c_go && r2_valid && r2_miss;
    assign o_ready     = c_go && (!rb_valid || c_done);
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
    assign c_head_dot  = c_head.dot;
    assign c_here      = (r_come != r_keep);
    assign c_leave     = (r_put != r_get) && !i_wait && (r_gap == 3'd0) && (r_orphans == 4'd0) &&
                         (!c_head.miss || c_here);
    assign c_store     = c_here && ((r_orphans != 4'd0) || (c_leave && c_head.miss));
    assign c_store_adr = r_adr[r_keep[2:0]];
    assign c_line      = r3_miss ? r3_came : {w_line[0][64], w_line[3][63:0], w_line[2][63:0],
                                              w_line[1][63:0], w_line[0][63:0]};
    assign o_left      = ra_valid || rb_valid || r1_valid || (r2_valid && !r2_gone) || (r_put != r_get) ||
                         r3_valid || r4_valid || o_dot_valid;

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
            ra_valid     <= 1'b0;
            rb_valid     <= 1'b0;
            rb_new       <= '0;
            r_four_valid <= '0;
            r1_valid     <= 1'b0;
            r2_valid     <= 1'b0;
            r2_gone      <= 1'b0;
            r_put        <= '0;
        end
        else begin
            if (o_ready) begin
                ra_valid <= i_dot_valid;
                rb_valid <= ra_valid;
                rb_new   <= c_new;
                if (ra_valid) r_four_valid <= r_four_valid | ra_want;
            end
            else if (c_go) rb_new <= rb_new & (rb_new - 4'd1);
            if (c_go) begin
                r1_valid <= rb_valid;
                r2_valid <= r1_valid;
                r2_gone  <= 1'b0;
            end
            if (c_push) r_put <= r_put + (FW+1)'(1);
            if (i_stop) begin
                // A miss in clock 2 has its tag written already, so its read must be made
                ra_valid     <= 1'b0;
                rb_valid     <= 1'b0;
                r_four_valid <= '0;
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
            r4_valid    <= 1'b0;
            o_dot_valid <= 1'b0;
        end
        else if (i_stop) begin
            r_get       <= '0;
            r_gap       <= '0;
            r3_valid    <= 1'b0;
            r4_valid    <= 1'b0;
            o_dot_valid <= 1'b0;
        end
        else begin
            r3_valid    <= c_leave;
            r4_valid    <= r3_valid && r3_done;
            o_dot_valid <= r4_valid;
            if (c_leave) r_get <= r_get + (FW+1)'(1);
            if (c_leave && c_head.done && c_head_dot.last) r_gap <= GAP;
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
            if (c_queue) r_new <= r_new + 4'd1;
            if (c_ask) r_ask <= r_ask + 4'd1;
            if (c_ask) o_arvalid <= 1'b1;
            else if (i_arready) o_arvalid <= 1'b0;
            if (i_rvalid) begin
                r_beat <= r_beat + 2'd1;
                if (r_beat == 2'd3) r_come <= r_come + 4'd1;
            end
            if (c_store) r_keep <= r_keep + 4'd1;
            // With i_stop all that are in the queue lose their steps
            r_orphans <= (i_stop ? c_waiting : r_orphans) + 4'(c_queue && (i_stop || r2_gone)) -
                         4'(c_store && (i_stop || (r_orphans != 4'd0)));
        end
    end : READING

    // Data beside the valid bits
    always_ff @(posedge i_clk) begin : DATA
        if (o_ready) begin
            ra_want       <= c_want;
            ra_dot.last   <= i_dot_last;
            ra_dot.need   <= i_dot_need;
            ra_dot.from   <= c_from;
            ra_dot.with_  <= i_dot_with;
            rb_dot        <= ra_dot;
            for (int k = 0; k < 4; k++) begin
                ra_dot.at[6*k +: 6] <= i_dot_place[33*k +: 6];
                ra_line[k]          <= c_want_line[k];
                rb_line[k]          <= ra_line[k];
                if (ra_valid && ra_want[k]) r_four[k] <= ra_line[k];
            end
        end
        if (c_go) begin
            r1_done  <= c_done;
            r1_fetch <= (rb_new != 4'd0);
            r1_to    <= c_pick;
            r1_adr   <= rb_line[c_pick];
            r1_dot   <= rb_dot;
            r2_done  <= r1_done;
            r2_fetch <= r1_fetch;
            r2_miss  <= c_miss;
            r2_to    <= r1_to;
            r2_adr   <= r1_adr;
            r2_dot   <= r1_dot;
        end
        if (c_push)  r_fifo[r_put[FW-1:0]] <= {r2_done, r2_fetch, r2_miss, r2_to, r2_adr[5 +: IW], r2_dot};
        if (c_queue) r_adr[r_new[2:0]] <= r2_adr;
        if (c_ask)   o_araddr <= r_adr[r_ask[2:0]];
        if (i_rvalid) r_bad[r_come[2:0]] <= i_rerror || (r_bad[r_come[2:0]] && (r_beat != 2'd0));
        r3_done    <= c_head.done;
        r3_fetch   <= c_head.fetch;
        r3_miss    <= c_head.miss;
        r3_to      <= c_head.to;
        r3_dot     <= c_head_dot;
        r3_came    <= {r_bad[r_keep[2:0]], c_store_dat};
        r4_dot     <= r3_dot;
        o_dot_bad  <= c_bad;
        o_dot_dat  <= w_picked;
        for (int i = 0; i < 4; i++) o_dot_at[3*i +: 3] <= r4_dot.at[6*i +: 3];
        o_dot_with <= r4_dot.with_;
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
        .i_radr             ( rb_line[c_pick][5 +: IW] ), // [I][IW]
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
            // and read in one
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

        // The four lines. Each texel has a way of its own to all of them
        for (gb = 0; gb < 4; gb = gb + 1) begin : gen_four
            logic [256:0] r_kept;               // {error, 32 bytes}
            always_ff @(posedge i_clk) begin : KEEP
                if (r3_valid && r3_fetch && (r3_to == gb[1:0])) r_kept <= c_line;
            end : KEEP
            assign w_error[gb] = r_kept[256];
            assign w_kept[256*gb +: 256] = r_kept[255:0];
            assign w_picked[32*gb +: 32] = w_kept[{r4_dot.from[2*gb +: 2], r4_dot.at[6*gb+3 +: 3], 5'd0} +: 32];
            assign c_bad[gb] = r4_dot.need[gb] && w_error[r4_dot.from[2*gb +: 2]];
        end : gen_four
    endgenerate

endmodule : sprite_engine_cache
`default_nettype wire
