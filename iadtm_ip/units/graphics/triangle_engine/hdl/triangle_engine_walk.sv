//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        triangle_engine_walk.sv
//  Module:      triangle_engine_walk
//  Description:
//      Goes along a triangle's dots, one a clock, or four that are all hidden: its planes' values at the first
//      dot (specification, section 6), then a step to the right for each (doc/HIDDEN_DOTS_SPEC.md).
//
//      START: the planes go one after the other through two multipliers, dx times the first dot and dy times
//      the line, and the next triangle's follow at once: six clocks for a triangle with a texture, four for one
//      without. The values come four clocks later. Only the lower bits are kept, as the specification says; inside
//      the triangle they are right. Two triangles have a place where they wait to be walked, r_hold, so those
//      that are narrow don't wait for each other's start (doc/TWO_DOTS_SPEC.md, P1).
//
//      LOOK AHEAD: with a W of its own, from the clock in which the first dot's is known, and up to four groups in
//      front of the walk. A group is four dots whose columns differ in their two lowest bits. It reads the four
//      depths that are there; a clock later it compares, and a bit for each dot waits in a queue: it is hidden.
//      A depth only grows while a line is drawn, so what is hidden now is hidden when it would be drawn.
//      The walk passes over a whole group of hidden dots in one clock. A hidden dot among others takes its own clock
//      and isn't handed on. A group that the triangle begins in the middle of is always walked, since a step of
//      1 or 4 is all there is.
//
//      i_ready = 0 stops the dots, since those behind have no room for more.
//
//  Date:        2026-12-31
//---------------------------------------------------------------------------------------
`default_nettype none
module triangle_engine_walk
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // Clock
    input  wire            i_rst_n,             // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Lines                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_stop,              // The line is over, finished or not
    input  wire            i_draw_go,           // With i_stop: the next one begins
    input  wire  [8:0]     i_draw_line,         // Its number
    input  wire            i_front,             // The set shown
    input  wire            i_hold,              // Nothing may be looked at yet
    //------------------------------------------//---------------------------------------
    // From setup, to the other set             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_edge_wr,           // Write what follows
    input  wire  [2:0]     i_pri,               // PRI
    input  wire            i_add,               // ADD
    input  wire  [2:0]     i_clear,             // CLEAR
    input  wire            i_through,           // THROUGH
    input  wire            i_texture,           // TEXTURE
    input  wire            i_holes,             // HOLES
    input  wire  [5:0]     i_tex,               // TEX
    input  wire            i_plane_wr,          // Write a plane
    input  wire  [2:0]     i_plane,             // Which
    input  wire  [9:0]     i_plane_num,         // Of which triangle
    input  wire  [36:0]    i_at,                // Its value at dot (0, 0)
    input  wire  [36:0]    i_dx,                // and steps
    input  wire  [36:0]    i_dy,                // 
    //------------------------------------------//---------------------------------------
    // Triangles                                // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_valid,             // One is there
    output logic           o_ready,             // It is taken
    input  wire  [9:0]     i_num,               // Its number
    input  wire  [9:0]     i_left,              // Its first dot
    input  wire  [9:0]     i_right,             // Its last dot
    //------------------------------------------//---------------------------------------
    // Dots                                     // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [7:0]     o_look,              // A group: its columns over 4,
    input  wire  [79:0]    i_there,             // and a clock later the depths that are there
    output logic [2:0]     o_passed,            // So many dots were passed over
    input  wire            i_ready,             // They may go on
    output logic           o_busy,              // There are more to come
    output logic           o_valid,             // A dot
    output logic [9:0]     o_x,                 // Its column
    output logic [19:0]    o_w,                 // Its depth, larger is nearer
    output logic [23:0]    o_rgb,               // {R, G, B}
    output logic           o_add,               // It is light
    output logic [2:0]     o_clear,             // Eighths of what is behind it that are seen
    output logic [2:0]     o_pri,               // PRI
    output logic           o_texture,           // It has a texture
    output logic           o_holes,             // whose texel 0 isn't drawn
    output logic           o_through,           // Fog doesn't cover it
    output logic [5:0]     o_tex,               // Which
    output logic [31:0]    o_uw,                // U x W without its 4 lowest bits
    output logic [31:0]    o_vw                 // V x W, the same
);

    //-----------------------------------------------------------------------------------
    // Types
    //-----------------------------------------------------------------------------------
    typedef struct packed {
        logic [9:0]       first;                // A triangle that waits: its first dot
        logic [9:0]       last;                 // and its last one
        logic [15:0]      flags;
        logic [5:0][36:0] value;                // Its planes' values at the first dot
        logic [5:0][36:0] dx;                   // and their steps
    } hold_t;
    typedef struct packed {
        logic             on;
        logic             slot;
        logic [2:0]       plane;
        logic             last;                 // The triangle's last plane
    } tag_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    logic [8:0]         r_line;                 // The line
    logic               r_run;                  // A triangle's planes go into the multipliers
    logic [2:0]         r_plane;                // This one now
    logic               r_slot;                 // Its place in r_hold
    logic               r_in;                   // The place for the next triangle that is taken,
    logic               r_scan;                 // for the next one that is looked at,
    logic               r_out;                  // and for the next one that is walked
    logic [1:0]         r_full;                 // There is one in it
    logic [1:0]         r_known;                // Its W is known, and it hasn't been looked at yet
    logic [1:0]         r_ready;                // All of it is known
    hold_t              r_hold [0:1];
    tag_t               r_tag [0:3];            // Whose values are on their way: beside r_ma, r_p1, r_p2 and r_sum
    logic [36:0]        r_at [0:3];             // The plane's value at dot (0, 0), beside them
    logic [9:0]         r_first;                // Its first dot
    logic [9:0]         r_end;                  // Its last dot
    logic signed [36:0] r_ma;                   // dx
    logic signed [10:0] r_mb;                   // The first dot
    logic signed [36:0] r_mc;                   // dy
    logic signed [9:0]  r_md;                   // The line
    logic signed [47:0] r_p1 [0:1];             // Products
    logic signed [47:0] r_p2 [0:1];
    logic [36:0]        r_sum;                  // And together
    logic               r_on;                   // A dot is there
    logic [9:0]         r_x;
    logic [1:0]         r_last;                 // The triangle's last dot, in its group
    logic               r_final;                // The dot's group is the last one
    logic               r_pass;                 // All of it is hidden
    logic [3:0]         r_hidden;               // or these of its dots
    logic               ra_on;                  // Look ahead: there are groups to look at
    logic [9:0]         ra_x;                   // The first dot of the next one
    logic [9:0]         ra_last;                // The triangle's last dot
    logic [34:0]        ra_w;                   // W at ra_x
    logic [34:0]        ra_dx;
    logic [34:0]        ra_dx3;                 // 3 dx
    logic               rb_on;                  // A group whose depths have been read
    logic               rb_final;
    logic [3:0]         rb_in;                  // Its dots that belong to the triangle
    logic               rb_whole;               // The triangle doesn't begin in the middle of it
    logic [20:0]        rb_w [0:3];             // Below 0, and W
    logic [5:0]         r_queue [0:3];          // Groups that wait for the walk: {last, all hidden, hidden}
    logic [1:0]         r_put;
    logic [1:0]         r_get;
    logic [2:0]         r_wait;                 // How many
    logic [2:0]         r_ahead;                // and with those that are on their way
    logic [34:0]        r_w;                    // Values at this dot
    logic [20:0]        r_rgb [0:2];
    logic [36:0]        r_uv [0:1];
    logic [34:0]        r_w_dx;                 // Steps
    logic [20:0]        r_rgb_dx [0:2];
    logic [36:0]        r_uv_dx [0:1];
    logic               r_add;
    logic [2:0]         r_clear;
    logic [2:0]         r_pri;
    logic               r_texture;
    logic               r_holes;
    logic               r_through;
    logic [5:0]         r_tex;

    // Combinational signals
    logic               c_take;                 // A triangle is taken
    logic               c_load;                 // The one that waits is walked from here on
    logic               c_scan;                 // and looked at from here on
    logic               c_look;                 // A group is read
    logic               c_ends;                 // It is the triangle's last
    logic [34:0]        c_step [0:4];           // 0 to 4 dx
    logic [34:0]        c_w [0:3];              // W at the group's four dots
    logic [3:0]         c_hidden;
    logic               c_done;                 // The triangle's last dots go now
    logic               c_pop;                  // The next group is walked from here on
    logic               c_last;                 // The triangle's last plane goes into the multipliers
    logic [36:0]        c_at [0:5];             // The planes read
    logic [36:0]        c_dx [0:5];
    logic [36:0]        c_dy [0:5];

    // Wire / connectivity signals
    wire  [104:0]       w_depth;                // The planes' memories
    wire  [62:0]        w_color [0:2];
    wire  [110:0]       w_uv [0:1];
    wire  [15:0]        w_flags;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // A place that is free is known a clock later, so what is taken doesn't depend on i_ready
    assign c_last       = r_run && (r_plane == (w_flags[15] ? 3'd5 : 3'd3));
    assign c_take       = i_valid && (!r_run || c_last) && !r_full[r_in];
    assign c_load       = r_ready[r_out] && i_ready && (!r_on || c_done) && (r_wait != 3'd0);
    assign o_ready      = c_take;
    assign o_busy       = (r_full != 2'b00) || r_on || o_valid;

    // Look ahead. The queue has nothing of the triangle before when c_done comes, so c_load finds its own first group
    assign c_scan       = r_known[r_scan] && !i_hold && (!ra_on || (c_look && c_ends));
    assign c_look       = ra_on && (r_ahead != 3'd4);
    assign c_ends       = (ra_x[9:2] == ra_last[9:2]);
    assign o_look       = ra_x[9:2];
    assign c_step[0]    = '0;
    assign c_step[1]    = ra_dx;
    assign c_step[2]    = {ra_dx[33:0], 1'b0};
    assign c_step[3]    = ra_dx3;
    assign c_step[4]    = {ra_dx[32:0], 2'b00};
    always_comb begin : AHEAD
        for (int i = 0; i < 4; i++) begin
            c_w[i]      = ra_w + c_step[{1'b0, 2'(2'(i) - ra_x[1:0])}];
            c_hidden[i] = rb_w[i][20] || (rb_w[i][19:0] <= i_there[20*i +: 20]);
        end
    end : AHEAD

    assign c_done       = r_final && (r_pass || (r_x[1:0] == r_last));
    assign c_pop        = c_load || (r_on && i_ready && !r_final && (r_pass || (r_x[1:0] == 2'd3)));

    always_comb begin : PLANES
        c_at[0] = 37'(w_depth[104:70]);
        c_dx[0] = 37'($signed(w_depth[69:35]));
        c_dy[0] = 37'($signed(w_depth[34:0]));
        for (int i = 0; i < 3; i++) begin
            c_at[i+1] = 37'(w_color[i][62:42]);
            c_dx[i+1] = 37'($signed(w_color[i][41:21]));
            c_dy[i+1] = 37'($signed(w_color[i][20:0]));
        end
        for (int i = 0; i < 2; i++) {c_at[i+4], c_dx[i+4], c_dy[i+4]} = w_uv[i];
    end : PLANES

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : START
        // The memories answer when r_plane is 0, and hold their answer until the next triangle is taken
        r_ma     <= c_dx[r_plane];
        r_mb     <= {1'b0, r_first};
        r_mc     <= c_dy[r_plane];
        r_md     <= {1'b0, r_line};
        r_at[0]  <= c_at[r_plane];
        r_p1[0]  <= 48'(r_ma * r_mb);
        r_p1[1]  <= 48'(r_mc * r_md);
        r_p2     <= r_p1;
        r_sum    <= r_p2[0][36:0] + r_p2[1][36:0];
        r_tag[0] <= '{on: r_run, slot: r_slot, plane: r_plane, last: c_last};
        for (int i = 1; i < 4; i++) begin
            r_at[i]  <= r_at[i-1];
            r_tag[i] <= r_tag[i-1];
        end
        if (r_run && (r_plane == 3'd0)) begin
            r_hold[r_slot].first <= r_first;
            r_hold[r_slot].last  <= r_end;
            r_hold[r_slot].flags <= w_flags;
            for (int i = 0; i < 6; i++) r_hold[r_slot].dx[i] <= c_dx[i];
        end
        if (r_tag[3].on) r_hold[r_tag[3].slot].value[r_tag[3].plane] <= r_sum + r_at[3];

        r_plane <= r_plane + 3'd1;
        if (c_last) r_run <= 1'b0;
        if (c_take) begin
            r_run        <= 1'b1;
            r_plane      <= 3'd0;
            r_slot       <= r_in;
            r_first      <= i_left;
            r_end        <= i_right;
            r_full[r_in] <= 1'b1;
            r_in         <= !r_in;
        end
        if (r_tag[3].on && (r_tag[3].plane == 3'd0)) r_known[r_tag[3].slot] <= 1'b1;
        if (r_tag[3].on && r_tag[3].last)            r_ready[r_tag[3].slot] <= 1'b1;
        if (c_scan) begin
            r_known[r_scan] <= 1'b0;
            r_scan          <= !r_scan;
        end
        if (c_load) begin
            r_full[r_out]  <= 1'b0;
            r_ready[r_out] <= 1'b0;
            r_out          <= !r_out;
        end
        if (!i_rst_n || i_stop) begin
            r_run   <= 1'b0;
            r_full  <= '0;
            r_known <= '0;
            r_ready <= '0;
            r_in    <= 1'b0;
            r_scan  <= 1'b0;
            r_out   <= 1'b0;
            for (int i = 0; i < 4; i++) r_tag[i].on <= 1'b0;
        end
        if (!i_rst_n)       r_line <= '0;
        else if (i_draw_go) r_line <= i_draw_line;
    end : START

    always_ff @(posedge i_clk) begin : LOOK_AHEAD
        if (c_look) begin
            ra_w  <= ra_w + c_step[3'd4 - {1'b0, ra_x[1:0]}];
            ra_x  <= {ra_x[9:2] + 8'd1, 2'b00};
            ra_on <= !c_ends;
        end
        if (c_scan) begin
            ra_on   <= 1'b1;
            ra_x    <= r_hold[r_scan].first;
            ra_last <= r_hold[r_scan].last;
            ra_w    <= r_hold[r_scan].value[0][34:0];
            ra_dx   <= r_hold[r_scan].dx[0][34:0];
            ra_dx3  <= r_hold[r_scan].dx[0][34:0] + {r_hold[r_scan].dx[0][33:0], 1'b0};
        end
        rb_on    <= c_look;
        rb_final <= c_ends;
        rb_whole <= (ra_x[1:0] == 2'd0);
        for (int i = 0; i < 4; i++) begin
            rb_in[i] <= (2'(i) >= ra_x[1:0]) && (!c_ends || (2'(i) <= ra_last[1:0]));
            rb_w[i]  <= c_w[i][34:14];
        end
        if (rb_on) r_queue[r_put] <= {rb_final, rb_whole && ((c_hidden | ~rb_in) == 4'hF), c_hidden};
        if (rb_on) r_put <= r_put + 2'd1;
        if (c_pop) r_get <= r_get + 2'd1;
        r_wait  <= r_wait + 3'(rb_on) - 3'(c_pop);
        r_ahead <= r_ahead + 3'(c_look) - 3'(c_pop);
        if (!i_rst_n || i_stop) begin
            ra_on   <= 1'b0;
            rb_on   <= 1'b0;
            r_put   <= '0;
            r_get   <= '0;
            r_wait  <= '0;
            r_ahead <= '0;
        end
    end : LOOK_AHEAD

    // A step of four begins at a group's first dot
    always_ff @(posedge i_clk) begin : WALK
        if (i_ready) begin
            r_x <= r_x + (r_pass ? 10'd4 : 10'd1);
            r_w <= r_w + (r_pass ? {r_w_dx[32:0], 2'b00} : r_w_dx);
            for (int i = 0; i < 3; i++) r_rgb[i] <= r_rgb[i] + (r_pass ? {r_rgb_dx[i][18:0], 2'b00} : r_rgb_dx[i]);
            for (int i = 0; i < 2; i++) r_uv[i] <= r_uv[i] + (r_pass ? {r_uv_dx[i][34:0], 2'b00} : r_uv_dx[i]);
            if (c_done) r_on <= 1'b0;
        end
        if (c_pop) {r_final, r_pass, r_hidden} <= r_queue[r_get];
        if (c_load) begin
            r_on   <= 1'b1;
            r_x    <= r_hold[r_out].first;
            r_last <= r_hold[r_out].last[1:0];
            r_w    <= r_hold[r_out].value[0][34:0];
            r_w_dx <= r_hold[r_out].dx[0][34:0];
            for (int i = 0; i < 3; i++) begin
                r_rgb[i]    <= r_hold[r_out].value[i+1][20:0];
                r_rgb_dx[i] <= r_hold[r_out].dx[i+1][20:0];
            end
            for (int i = 0; i < 2; i++) begin
                r_uv[i]    <= r_hold[r_out].value[i+4];
                r_uv_dx[i] <= r_hold[r_out].dx[i+4];
            end
            {r_texture, r_holes, r_tex, r_clear, r_add, r_pri, r_through} <= r_hold[r_out].flags;
        end
        if (!i_rst_n || i_stop) r_on <= 1'b0;
    end : WALK

    // Kept within what a dot can have
    always_ff @(posedge i_clk) begin : DOTS
        o_valid <= i_rst_n && !i_stop && r_on && i_ready && !r_pass && !r_hidden[r_x[1:0]];
        o_passed <= !(i_rst_n && !i_stop && r_on && i_ready && r_pass) ? 3'd0 : r_final ? {1'b0, r_last} + 3'd1 : 3'd4;
        o_x     <= r_x;
        o_w     <= r_w[34] ? 20'd0 : r_w[33:14];
        o_add   <= r_add;
        o_clear <= r_clear;
        o_pri   <= r_pri;
        o_texture <= r_texture;
        o_holes   <= r_holes;
        o_through <= r_through;
        o_tex     <= r_tex;
        o_uw      <= r_uv[0][36] ? 32'd0 : r_uv[0][35:4];
        o_vw      <= r_uv[1][36] ? 32'd0 : r_uv[1][35:4];
        for (int i = 0; i < 3; i++)
            o_rgb[8*(2-i) +: 8] <= r_rgb[i][20] ? 8'd0 : r_rgb[i][19:12];
    end : DOTS

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    // Read when a triangle is taken, and held until the next
    simple_dual_port_memory #(.D(16), .B(16), .N(2048), .A(11))
    u_flags (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_wadr({!i_front, i_plane_num}), .i_wena(i_edge_wr), .i_wstrb('1), .i_wdat({i_texture, i_holes, i_tex, i_clear, i_add, i_pri, i_through}),
        .i_radr({i_front, i_num}), .i_rena(c_take), .i_rstrb('1), .i_einj_mask('0), .o_rdat(w_flags));
    simple_dual_port_memory #(.D(105), .B(105), .N(2048), .A(11))
    u_depth (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_wadr({!i_front, i_plane_num}), .i_wena(i_plane_wr && (i_plane == 3'd0)), .i_wstrb('1), .i_wdat({i_at[34:0], i_dx[34:0], i_dy[34:0]}),
        .i_radr({i_front, i_num}), .i_rena(c_take), .i_rstrb('1), .i_einj_mask('0), .o_rdat(w_depth));
    generate
        for (genvar g = 0; g < 3; g++) begin : gen_color
            simple_dual_port_memory #(.D(63), .B(63), .N(2048), .A(11))
            u_color (
                .i_clk(i_clk), .i_rst_n(i_rst_n), .i_wadr({!i_front, i_plane_num}), .i_wena(i_plane_wr && (i_plane == 3'(g + 1))), .i_wstrb('1),
                .i_wdat({i_at[20:0], i_dx[20:0], i_dy[20:0]}), .i_radr({i_front, i_num}), .i_rena(c_take), .i_rstrb('1), .i_einj_mask('0), .o_rdat(w_color[g]));
        end : gen_color
        for (genvar g = 0; g < 2; g++) begin : gen_uv
            simple_dual_port_memory #(.D(111), .B(111), .N(2048), .A(11))
            u_uv (
                .i_clk(i_clk), .i_rst_n(i_rst_n), .i_wadr({!i_front, i_plane_num}), .i_wena(i_plane_wr && (i_plane == 3'(g + 4))), .i_wstrb('1),
                .i_wdat({i_at, i_dx, i_dy}), .i_radr({i_front, i_num}), .i_rena(c_take), .i_rstrb('1), .i_einj_mask('0), .o_rdat(w_uv[g]));
        end : gen_uv
    endgenerate

endmodule : triangle_engine_walk
`default_nettype wire
