//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        triangle_engine_find.sv
//  Module:      triangle_engine_find
//  Description:
//      Finds the triangles of the set shown that are on the line being drawn: goes through all of them, one
//      a clock, and queues the numbers of those whose first and last line have it between them. It waits
//      while the queue is nearly full.
//
//  Date:        2026-12-31
//---------------------------------------------------------------------------------------
`default_nettype none
module triangle_engine_find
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
    input  wire  [10:0]    i_count,             // Triangles in it
    //------------------------------------------//---------------------------------------
    // From setup, to the other set             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_edge_wr,           // Write
    input  wire  [9:0]     i_num,               // The triangle
    input  wire  [8:0]     i_y0,                // Its first line
    input  wire  [8:0]     i_y1,                // Its last line
    //------------------------------------------//---------------------------------------
    // Triangles on the line                    // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_busy,              // There are more to look at
    output logic           o_valid,             // One is there
    input  wire            i_ready,             // It is taken
    output logic [9:0]     o_num                // Its number
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    logic               r_on;                   // There are triangles to look at
    logic [10:0]        r_next;                 // The next one
    logic [8:0]         r_line;                 // The line
    logic               r1_valid;               // One is read
    logic [9:0]         r1_num;
    logic [9:0]         r_queue [0:15];         // Those that were found
    logic [3:0]         r_put;
    logic [3:0]         r_take;
    logic [4:0]         r_wait;                 // How many

    // Combinational signals
    logic               c_look;                 // The next one is read now
    logic               c_push;
    logic               c_pop;

    // Wire / connectivity signals
    wire  [17:0]        w_lines;                // {last, first}

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_look       = r_on && (r_next != i_count) && (r_wait < 5'd14);
    assign c_push       = r1_valid && (r_line >= w_lines[8:0]) && (r_line <= w_lines[17:9]);
    assign c_pop        = o_valid && i_ready;
    assign o_busy       = (r_on && (r_next != i_count)) || r1_valid || (r_wait != 5'd0);
    assign o_valid      = (r_wait != 5'd0);
    assign o_num        = r_queue[r_take];

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : LOOK
        r1_num <= r_next[9:0];
        if (c_push) r_queue[r_put] <= r1_num;
        if (!i_rst_n || i_stop) begin
            r_on     <= i_rst_n && i_draw_go;
            r_next   <= '0;
            r1_valid <= 1'b0;
            r_put    <= '0;
            r_take   <= '0;
            r_wait   <= '0;
        end
        else begin
            r1_valid <= c_look;
            if (c_look) r_next <= r_next + 11'd1;
            if (c_push) r_put  <= r_put + 4'd1;
            if (c_pop)  r_take <= r_take + 4'd1;
            r_wait <= r_wait + 5'(c_push) - 5'(c_pop);
        end
        if (!i_rst_n)       r_line <= '0;
        else if (i_draw_go) r_line <= i_draw_line;
    end : LOOK

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    simple_dual_port_memory #(.D(18), .B(18), .N(2048), .A(11))
    u_lines (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_wadr({!i_front, i_num}), .i_wena(i_edge_wr), .i_wstrb('1), .i_wdat({i_y1, i_y0}),
        .i_radr({i_front, r_next[9:0]}), .i_rena(c_look), .i_rstrb('1), .i_einj_mask('0), .o_rdat(w_lines));

endmodule : triangle_engine_find
`default_nettype wire
