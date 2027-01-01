//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        triangle_engine_line.sv
//  Module:      triangle_engine_line
//  Description:
//      The two line buffers, the depth buffer, and the way out (specification, sections 6 and 8). While one
//      buffer takes the dots of the line being drawn, the other is shown; they change places at every
//      line of the engine.
//
//      FLAGS: each dot of each buffer has a flag that says whether it has been written since its line began. Only
//      the flags are cleared then, 16 a clock. A dot without it has the backdrop's colour, PRI 0 and depth 0,
//      whatever the memories hold; its first write always writes the depth too, 0 if it is light or glass.
//      The flags of the buffer that is shown stay until it is drawn into again (doc/HIDDEN_DOTS_SPEC.md).
//      DRAW: what is at the dot's place is read; a clock later the depths are compared, and both colours are weighed
//      and added; then the sum is kept within 255, and in the fourth clock it is written. A dot of the same place comes four clocks later at least
//      (triangle_engine_texture). A dot that is written in the clock in which the next line begins still counts.
//      o_there is what the depth buffer has in the four dots of i_look, a clock later, for the walk's look ahead;
//      o_first the same at i_first_x, for the first look at a dot that comes.
//      SHOW: with i_double each dot twice, and the line again when i_show_go comes without i_new. Dots of a
//      line that haven't been taken when the next begins are dropped.
//
//  Date:        2026-12-31
//---------------------------------------------------------------------------------------
`default_nettype none
module triangle_engine_line
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // Clock
    input  wire            i_rst_n,             // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Lines                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_stop,              // The line is over, finished or not
    input  wire            i_new,               // With i_stop: the buffers change places
    input  wire            i_draw_go,           // With i_new: a line is to be drawn
    input  wire  [8:0]     i_draw_line,         // Its number
    input  wire            i_show_go,           // A line is to be shown, from its first dot
    input  wire  [9:0]     i_last,              // The last dot of a line
    input  wire            i_double,            // Each dot twice
    //------------------------------------------//---------------------------------------
    // Backdrop                                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_back_wr,           // Write
    input  wire  [8:0]     i_back_adr,          // Line
    input  wire  [23:0]    i_back_dat,          // {R, G, B}
    //------------------------------------------//---------------------------------------
    // Dots to draw                             // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_hold,              // The line's flags are being cleared: look at nothing yet
    input  wire  [7:0]     i_look,              // Four dots that will come: their columns over 4,
    output logic [79:0]    o_there,             // and the depths that are there so far, the left one lowest
    input  wire  [9:0]     i_first_x,           // A dot that comes,
    output logic [19:0]    o_first,             // and the depth that is there so far
    input  wire            i_left,              // There are more to come
    input  wire            i_valid,             // A dot
    input  wire  [9:0]     i_x,                 // Its column
    input  wire  [19:0]    i_w,                 // Its depth, larger is nearer
    input  wire  [23:0]    i_rgb,               // {R, G, B}
    input  wire            i_add,               // It is light
    input  wire  [2:0]     i_clear,             // Eighths of what is behind it that are seen
    input  wire  [2:0]     i_pri,               // PRI
    //------------------------------------------//---------------------------------------
    // What happened                            // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_drawn,             // Pulse: the line has been drawn, or is late
    output logic           o_late,              // With o_drawn: it is late
    output logic [15:0]    o_clocks,            // With o_drawn: clocks it took
    //------------------------------------------//---------------------------------------
    // Dots to show                             // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_bg_valid,          // A dot is there
    input  wire            i_bg_ready,          // It is taken
    output logic [23:0]    o_bg_rgb,            // {R, G, B}
    output logic [2:0]     o_bg_pri             // PRI
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    logic               r_drawing;              // A line is being drawn
    logic               r_side;                 // Into this buffer; the other is shown
    logic [15:0]        r_clocks;               // For so long
    logic               r_look;                 // Its backdrop is being read
    logic               r_clear;                // Its flags are being cleared
    logic [5:0]         r_clear_adr;
    logic [23:0]        r_back;                 // Its backdrop,
    logic [23:0]        r_back_show;            // and that of the line in the other buffer
    logic [3:0]         r_look_has;             // The flags of the four looked at
    logic               r_first_has;            // That of the dot that comes
    logic               r_show_has;             // The flag of the dot shown
    logic               r1_valid;               // A dot whose place has been read
    logic               r1_has;                 // It has been written before
    logic [9:0]         r1_x;
    logic [19:0]        r1_w;
    logic [23:0]        r1_rgb;
    logic               r1_add;
    logic [2:0]         r1_clear;
    logic [2:0]         r1_pri;
    logic               rm_valid;               // One whose colours have been added
    logic               rm_draw;                // As r2_
    logic               rm_deep;
    logic [9:0]         rm_x;
    logic [19:0]        rm_w;
    logic [2:0]         rm_pri;
    logic [11:0]        rm_sum [0:2];           // In eighths
    logic               r2_valid;               // A dot that is written now,
    logic               r2_draw;                // if it isn't hidden
    logic               r2_deep;                // and its depth with it
    logic [9:0]         r2_x;
    logic [19:0]        r2_w;
    logic [26:0]        r2_dot;
    logic               r_show;                 // Dots are to be read for showing
    logic [9:0]         r_show_x;               // The next one
    logic               r_twice;                // It has been read once
    logic               r_read;                 // One has been read

    // Combinational signals
    logic               c_left;                 // The line isn't finished
    logic               c_move;                 // The dots shown move on
    logic [26:0]        c_under;                // What is at the dot's place
    logic [3:0]         c_own;                  // Eighths of the dot's own colour,
    logic [3:0]         c_there;                // and of what is there
    logic [11:0]        c_sum [0:2];
    logic [26:0]        c_dot;                  // What will be at the dot's place
    logic               c_wr;                   // Write into the line
    logic               c_wr_deep;              // and into the depths

    // Wire / connectivity signals
    wire  [23:0]        w_back;                 // The backdrop's memory
    wire  [19:0]        w_depth;                // What is there
    wire  [79:0]        w_look;
    wire  [26:0]        w_line [0:1];
    wire  [15:0]        w_has [0:1];            // The flags at the dot's place, or at the one shown
    wire  [15:0]        w_look_has;
    wire  [15:0]        w_first_has;
    wire  [19:0]        w_first;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign o_hold       = r_clear;
    assign c_left       = o_hold || i_left || i_valid || r1_valid || rm_valid;
    assign o_drawn      = r_drawing && (!c_left || i_stop);
    assign o_late       = c_left;
    assign o_clocks     = r_clocks;
    assign c_under      = r1_has ? w_line[r_side] : {3'd0, r_back};
    assign c_move       = !o_bg_valid || i_bg_ready;
    always_comb begin : LOOK
        for (int i = 0; i < 4; i++) o_there[20*i +: 20] = w_look[20*i +: 20] & {20{r_look_has[i]}};
    end : LOOK
    assign o_first      = w_first & {20{r_first_has}};

    // The dot's own colour in eighths, with what is there, all of it for light; and 4 of them to round
    always_comb begin : WEIGHTS
        c_own   = 4'd8 - {1'b0, r1_clear};
        c_there = r1_add ? 4'd8 : {1'b0, r1_clear};
        for (int i = 0; i < 3; i++) begin
            c_sum[i] = 12'(r1_rgb[8*i +: 8]) * 12'(c_own) + 12'(c_under[8*i +: 8]) * 12'(c_there) + 12'd4;
            c_dot[8*i +: 8] = rm_sum[i][11] ? 8'hFF : rm_sum[i][10:3];
        end
        c_dot[26:24] = rm_pri;
    end : WEIGHTS

    assign c_wr         = r2_valid && r2_draw;
    assign c_wr_deep    = c_wr && r2_deep;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : DRAWING
        r_look   <= i_draw_go;
        r_clocks <= (r_clocks == '1) ? r_clocks : r_clocks + 16'd1;
        r_clear_adr <= r_clear_adr + 6'd1;
        if (r_clear_adr == i_last[9:4]) r_clear <= 1'b0;
        if (o_drawn) r_drawing <= 1'b0;
        if (r_look) r_back <= w_back;
        if (i_stop) begin
            r_clear     <= i_draw_go;
            r_clear_adr <= '0;
            r_clocks    <= '0;
            r_drawing   <= i_draw_go;
        end
        if (i_new) begin
            r_side      <= !r_side;
            r_back      <= r_back_show;
            r_back_show <= r_back;
        end
        if (!i_rst_n) begin
            r_look    <= 1'b0;
            r_clear   <= 1'b0;
            r_side    <= 1'b0;
            r_drawing <= 1'b0;
        end
    end : DRAWING

    always_ff @(posedge i_clk) begin : LOOK_FLAGS
        r_look_has  <= w_look_has[{i_look[1:0], 2'b00} +: 4];
        r_first_has <= w_first_has[i_first_x[3:0]];
    end : LOOK_FLAGS

    always_ff @(posedge i_clk) begin : DOTS
        r1_valid <= i_valid && i_rst_n && !i_stop;
        r1_has   <= w_has[r_side][i_x[3:0]];
        r1_x     <= i_x;
        r1_w     <= i_w;
        r1_rgb   <= i_rgb;
        r1_add   <= i_add;
        r1_clear <= i_clear;
        r1_pri   <= i_pri;
        rm_valid <= r1_valid && i_rst_n && !i_stop;
        rm_draw  <= (r1_w > (w_depth & {20{r1_has}}));
        rm_deep  <= !r1_has || (!r1_add && (r1_clear == 3'd0));
        rm_x     <= r1_x;
        rm_w     <= (r1_add || (r1_clear != 3'd0)) ? 20'd0 : r1_w;
        rm_pri   <= (r1_add || (r1_clear != 3'd0)) ? c_under[26:24] : r1_pri;
        for (int i = 0; i < 3; i++) rm_sum[i] <= c_sum[i];
        r2_valid <= rm_valid && i_rst_n && !i_stop;
        r2_draw  <= rm_draw;
        r2_deep  <= rm_deep;
        r2_x     <= rm_x;
        r2_w     <= rm_w;
        r2_dot   <= c_dot;
    end : DOTS

    always_ff @(posedge i_clk) begin : SHOW
        if (c_move) begin
            r_read     <= r_show;
            o_bg_valid <= r_read;
            r_show_has <= w_has[!r_side][r_show_x[3:0]];
            {o_bg_pri, o_bg_rgb} <= r_show_has ? w_line[!r_side] : {3'd0, r_back_show};
            if (r_show) begin
                r_twice <= !r_twice;
                if (r_twice || !i_double) r_show_x <= r_show_x + 10'd1;
                if ((r_show_x == i_last) && (r_twice || !i_double)) r_show <= 1'b0;
            end
        end
        if (!i_rst_n || i_stop || i_show_go) begin
            r_show     <= i_rst_n && i_show_go;
            r_show_x   <= '0;
            r_twice    <= 1'b0;
            r_read     <= 1'b0;
            o_bg_valid <= 1'b0;
        end
    end : SHOW

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    simple_dual_port_memory #(.D(24), .N(512), .A(9))
    u_backdrop (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_wadr(i_back_adr), .i_wena(i_back_wr), .i_wstrb('1), .i_wdat(i_back_dat),
        .i_radr(i_draw_line), .i_rena(i_draw_go), .i_rstrb('1), .i_einj_mask('0), .o_rdat(w_back));

    // Three times the same: one place a clock for the dot that is drawn and for one that comes, four for the look ahead
    simple_dual_port_memory #(.D(20), .B(20), .N(1024), .A(10))
    u_first (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_wadr(r2_x), .i_wena(c_wr_deep), .i_wstrb('1), .i_wdat(r2_w),
        .i_radr(i_first_x), .i_rena(1'b1), .i_rstrb('1), .i_einj_mask('0), .o_rdat(w_first));
    simple_dual_port_memory #(.D(20), .B(20), .N(1024), .A(10))
    u_depth (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_wadr(r2_x), .i_wena(c_wr_deep), .i_wstrb('1), .i_wdat(r2_w),
        .i_radr(i_x), .i_rena(1'b1), .i_rstrb('1), .i_einj_mask('0), .o_rdat(w_depth));

    generate
        for (genvar g = 0; g < 4; g++) begin : gen_look
            simple_dual_port_memory #(.D(20), .B(20), .N(256), .A(8))
            u_look (
                .i_clk(i_clk), .i_rst_n(i_rst_n), .i_wadr(r2_x[9:2]), .i_wena(c_wr_deep && (r2_x[1:0] == 2'(g))), .i_wstrb('1), .i_wdat(r2_w),
                .i_radr(i_look), .i_rena(1'b1), .i_rstrb('1), .i_einj_mask('0), .o_rdat(w_look[20*g +: 20]));
        end : gen_look
        // The flags: dot x is place x[9:4] of memory x[3:0]
        for (genvar g = 0; g < 16; g++) begin : gen_flag
            (* ram_style = "distributed" *) logic r_flag0 [0:63];
            (* ram_style = "distributed" *) logic r_flag1 [0:63];
            (* ram_style = "distributed" *) logic r_flag_look [0:63];   // Of the buffer that is drawn into
            (* ram_style = "distributed" *) logic r_flag_first [0:63];  // The same
            wire         w_wr  = r_clear || (c_wr && (r2_x[3:0] == 4'(g)));
            wire  [5:0]  w_adr = r_clear ? r_clear_adr : r2_x[9:4];
            always_ff @(posedge i_clk) begin : WRITE
                if (w_wr && !r_side) r_flag0[w_adr]     <= !r_clear;
                if (w_wr && r_side)  r_flag1[w_adr]     <= !r_clear;
                if (w_wr)            r_flag_look[w_adr] <= !r_clear;
                if (w_wr)            r_flag_first[w_adr] <= !r_clear;
            end : WRITE
            assign w_has[0][g]   = r_flag0[r_side ? r_show_x[9:4] : i_x[9:4]];
            assign w_has[1][g]   = r_flag1[r_side ? i_x[9:4] : r_show_x[9:4]];
            assign w_look_has[g]  = r_flag_look[i_look[7:2]];
            assign w_first_has[g] = r_flag_first[i_first_x[9:4]];
        end : gen_flag
        for (genvar g = 0; g < 2; g++) begin : gen_line
            simple_dual_port_memory #(.D(27), .B(27), .N(1024), .A(10))
            u_line (
                .i_clk(i_clk), .i_rst_n(i_rst_n), .i_wadr(r2_x), .i_wena(c_wr && (r_side == 1'(g))), .i_wstrb('1), .i_wdat(r2_dot),
                .i_radr((r_side == 1'(g)) ? i_x : r_show_x), .i_rena((r_side == 1'(g)) || c_move), .i_rstrb('1), .i_einj_mask('0), .o_rdat(w_line[g]));
        end : gen_line
    endgenerate

endmodule : triangle_engine_line
`default_nettype wire
