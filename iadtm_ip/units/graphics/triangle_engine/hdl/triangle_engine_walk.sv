//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        triangle_engine_walk.sv
//  Module:      triangle_engine_walk
//  Description:
//      Goes along a triangle's dots, one a clock: its planes' values at the first dot (specification,
//      section 6), then a step to the right for each.
//
//      START: the four planes go one after the other through two multipliers, dx times the first dot and dy
//      times the line. That takes nine clocks, while the triangle before is still being walked. Only
//      the lower bits are kept, as the specification says; inside the triangle they are right.
//
//      Between two triangles are three clocks without a dot, so that two dots at the same place are never less
//      than four clocks apart: the second one then finds what the first has written.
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
    input  wire            i_hold,              // The line buffer isn't ready
    //------------------------------------------//---------------------------------------
    // From setup, to the other set             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_edge_wr,           // Write the flags
    input  wire  [2:0]     i_pri,               // PRI
    input  wire            i_add,               // ADD
    input  wire  [2:0]     i_clear,             // CLEAR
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
    output logic           o_busy,              // There are more to come
    output logic           o_valid,             // A dot
    output logic [9:0]     o_x,                 // Its column
    output logic [19:0]    o_w,                 // Its depth, larger is nearer
    output logic [23:0]    o_rgb,               // {R, G, B}
    output logic           o_add,               // It is light
    output logic [2:0]     o_clear,             // Eighths of what is behind it that are seen
    output logic [2:0]     o_pri                // PRI
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    logic [8:0]         r_line;                 // The line
    logic               r_start;                // A triangle's start is being worked out, or waits
    logic [3:0]         r_step;                 // For so many clocks
    logic [9:0]         r_first;                // Its first dot
    logic [9:0]         r_end;                  // Its last dot
    logic signed [34:0] r_ma;                   // dx
    logic signed [10:0] r_mb;                   // The first dot
    logic signed [34:0] r_mc;                   // dy
    logic signed [9:0]  r_md;                   // The line
    logic signed [45:0] r_p1 [0:1];             // Products
    logic signed [45:0] r_p2 [0:1];
    logic [34:0]        r_sum;                  // And together
    logic [34:0]        r_value [0:3];          // The planes' values at the first dot
    logic               r_on;                   // A dot is there
    logic [1:0]         r_gap;                  // Clocks until the next may be
    logic [9:0]         r_x;
    logic [9:0]         r_last;                 // The triangle's last dot
    logic [34:0]        r_w;                    // Values at this dot
    logic [20:0]        r_rgb [0:2];
    logic [34:0]        r_w_dx;                 // Steps
    logic [20:0]        r_rgb_dx [0:2];
    logic               r_add;
    logic [2:0]         r_clear;
    logic [2:0]         r_pri;

    // Combinational signals
    logic               c_take;                 // A triangle is taken
    logic               c_load;                 // The one that waits is walked from here on
    logic [34:0]        c_at [0:3];             // The planes read
    logic [34:0]        c_dx [0:3];
    logic [34:0]        c_dy [0:3];

    // Wire / connectivity signals
    wire  [104:0]       w_depth;                // The planes' memories
    wire  [62:0]        w_color [0:2];
    wire  [6:0]         w_flags;
    wire                w_unused;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_unused     = &{1'b0, i_at[36:35], i_dx[36:35], i_dy[36:35]};
    assign c_take       = i_valid && (!r_start || c_load);
    assign c_load       = r_start && (r_step == 4'd9) && !r_on && (r_gap == 2'd0) && !i_hold;
    assign o_ready      = c_take;
    assign o_busy       = r_start || r_on || o_valid;

    always_comb begin : PLANES
        {c_at[0], c_dx[0], c_dy[0]} = w_depth;
        for (int i = 0; i < 3; i++) begin
            c_at[i+1] = 35'(w_color[i][62:42]);
            c_dx[i+1] = 35'($signed(w_color[i][41:21]));
            c_dy[i+1] = 35'($signed(w_color[i][20:0]));
        end
    end : PLANES

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : START
        // The memories answer at step 1: plane 0 to 3 at steps 1 to 4, their values four clocks later
        r_ma     <= c_dx[2'(r_step - 4'd1)];
        r_mb     <= {1'b0, r_first};
        r_mc     <= c_dy[2'(r_step - 4'd1)];
        r_md     <= {1'b0, r_line};
        r_p1[0]  <= 46'(r_ma * r_mb);
        r_p1[1]  <= 46'(r_mc * r_md);
        r_p2     <= r_p1;
        r_sum    <= r_p2[0][34:0] + r_p2[1][34:0];
        if ((r_step >= 4'd5) && (r_step <= 4'd8)) r_value[2'(r_step - 4'd5)] <= r_sum + c_at[2'(r_step - 4'd5)];
        if (r_step != 4'd9) r_step <= r_step + 4'd1;
        if (c_take) begin
            r_step  <= 4'd1;
            r_first <= i_left;
            r_end   <= i_right;
        end
        if (!i_rst_n || i_stop) r_start <= 1'b0;
        else if (c_take)        r_start <= 1'b1;
        else if (c_load)        r_start <= 1'b0;
        if (!i_rst_n)       r_line <= '0;
        else if (i_draw_go) r_line <= i_draw_line;
    end : START

    always_ff @(posedge i_clk) begin : WALK
        r_x <= r_x + 10'd1;
        r_w <= r_w + r_w_dx;
        for (int i = 0; i < 3; i++) r_rgb[i] <= r_rgb[i] + r_rgb_dx[i];
        if (r_gap != 2'd0) r_gap <= r_gap - 2'd1;
        if (r_on && (r_x == r_last)) begin
            r_on  <= 1'b0;
            r_gap <= 2'd2;
        end
        if (c_load) begin
            r_on   <= 1'b1;
            r_x    <= r_first;
            r_last <= r_end;
            r_w    <= r_value[0];
            r_w_dx <= c_dx[0];
            for (int i = 0; i < 3; i++) begin
                r_rgb[i]    <= r_value[i+1][20:0];
                r_rgb_dx[i] <= c_dx[i+1][20:0];
            end
            {r_clear, r_add, r_pri} <= w_flags;
        end
        if (!i_rst_n || i_stop) begin
            r_on  <= 1'b0;
            r_gap <= '0;
        end
    end : WALK

    // Kept within what a dot can have
    always_ff @(posedge i_clk) begin : DOTS
        o_valid <= i_rst_n && !i_stop && r_on;
        o_x     <= r_x;
        o_w     <= r_w[34] ? 20'd0 : r_w[33:14];
        o_add   <= r_add;
        o_clear <= r_clear;
        o_pri   <= r_pri;
        for (int i = 0; i < 3; i++)
            o_rgb[8*(2-i) +: 8] <= r_rgb[i][20] ? 8'd0 : r_rgb[i][19:12];
    end : DOTS

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    // Read when a triangle is taken, and held until the next
    simple_dual_port_memory #(.D(7), .B(7), .N(2048), .A(11))
    u_flags (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_wadr({!i_front, i_plane_num}), .i_wena(i_edge_wr), .i_wstrb('1), .i_wdat({i_clear, i_add, i_pri}),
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
    endgenerate

endmodule : triangle_engine_walk
`default_nettype wire
