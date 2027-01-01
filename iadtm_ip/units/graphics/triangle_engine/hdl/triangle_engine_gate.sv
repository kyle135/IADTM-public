//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        triangle_engine_gate.sv
//  Module:      triangle_engine_gate
//  Description:
//      Takes what the program asks for in its order: corners to be turned go to the geometry unit,
//      and a triangle waits until those before it are done. Then six bits of each of its corners say
//      whether it can't be seen, has to be cut by the program, or goes on to setup. The rules are
//      doc/GEOMETRY_UNIT_SPEC.md, section 5.
//
//      A triangle takes 6 clocks here. 1,024 can wait for setup, and 64 for the program.
//
//  Date:        2026-12-31
//---------------------------------------------------------------------------------------
`default_nettype none
module triangle_engine_gate
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // Clock
    input  wire            i_rst_n,             // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // What the program asks for                // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_swap,              // The set is shown from now on: begin the other
    input  wire            i_valid,             // Something waits
    output logic           o_ready,             // It is taken
    input  wire            i_run,               // Corners to be turned, not a triangle
    input  wire  [31:0]    i_tri_a,             // TRI_A
    input  wire  [31:0]    i_tri_b,             // TRI_B, or RUN
    //------------------------------------------//---------------------------------------
    // Corners to be turned                     // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_run_valid,         // Corners wait
    input  wire            i_run_ready,         // They are taken
    output logic [31:0]    o_run,               // RUN
    input  wire            i_run_busy,          // Some aren't done
    //------------------------------------------//---------------------------------------
    // The six bits of each corner              // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_flags_wr,          // Write
    input  wire  [10:0]    i_flags_adr,         // The corner
    input  wire  [5:0]     i_flags,             // {CUT, below, above, right, left, too near}
    //------------------------------------------//---------------------------------------
    // To setup                                 // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_tri_valid,         // A triangle waits
    input  wire            i_tri_ready,         // It is taken
    output logic [31:0]    o_tri_a,             // TRI_A
    output logic [31:0]    o_tri_b,             // TRI_B
    //------------------------------------------//---------------------------------------
    // For the program                          // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_busy,              // Corners or a triangle are at work here
    output logic           o_queued,            // Triangles wait for setup
    input  wire            i_cut_take,          // The first on the list has been read
    output logic [6:0]     o_cuts,              // Triangles on the list
    output logic [31:0]    o_cut_a,             // TRI_A of the first, a clock after it is the first
    output logic [31:0]    o_cut_b,             // Its TRI_B
    output logic           o_cut_over,          // Pulse: the list was full
    output logic [10:0]    o_outside,           // Triangles of this set that can't be seen
    output logic [10:0]    o_cut                // that had to be cut
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [2:0] DECIDE = 3'd4;       // All three corners are known

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    logic               r_on;                   // A triangle is there
    logic [2:0]         r_step;                 // Clocks it has been there
    logic [31:0]        r_a;                    // TRI_A
    logic [31:0]        r_b;                    // TRI_B
    logic [5:0]         r_all;                  // Bits that all its corners have
    logic [5:0]         r_any;                  // Bits that one has
    (* ram_style = "distributed" *)
    logic [63:0]        r_list [0:63];          // Those to be cut; too few for a block RAM
    logic [5:0]         r_list_put;             // The next place
    logic [5:0]         r_list_take;            // The oldest
    logic [9:0]         r_put;                  // The next place in the queue for setup
    logic [9:0]         r_take;                 // The oldest
    logic [10:0]        r_wait;                 // How many are in its memory
    logic               r_out;                  // One has been read from it

    // Combinational signals
    logic [10:0]        c_corner;               // The corner to look up
    logic               c_outside;              // It can't be seen
    logic               c_cut;                  // It has to be cut
    logic               c_decide;               // It leaves
    logic               c_list;                 // to the list
    logic               c_queue;                // to setup
    logic               c_read;                 // One is read from the queue

    // Wire / connectivity signals
    wire  [5:0]         w_flags;                // The corner's bits

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // In order: corners may follow corners at once, a triangle only when they are done
    assign o_run_valid = i_valid && i_run && !r_on;
    assign o_run       = i_tri_b;
    assign o_ready     = !r_on && (i_run ? i_run_ready : !i_run_busy);
    assign o_busy      = r_on || i_run_busy;

    // The memory answers a clock after it is asked
    assign c_corner    = (r_step == 3'd0) ? r_a[10:0] : (r_step == 3'd1) ? r_a[21:11] : r_b[10:0];
    assign c_outside   = (r_all[4:0] != 5'd0);
    assign c_cut       = !c_outside && r_any[5];
    assign c_decide    = r_on && (r_step == DECIDE) && (c_outside || c_cut || !r_wait[10]);
    assign c_list      = c_decide && c_cut && !o_cuts[6];
    assign c_queue     = c_decide && !c_outside && !c_cut;
    assign o_cut_over  = c_decide && c_cut && o_cuts[6];

    // The queue: its memory's output is the one that setup sees
    assign c_read      = (r_wait != 11'd0) && (!r_out || i_tri_ready);
    assign o_tri_valid = r_out;
    assign o_queued    = r_out || (r_wait != 11'd0);

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : TRIANGLE
        if (r_step != DECIDE) r_step <= r_step + 3'd1;
        if (i_valid && o_ready && !i_run) begin
            r_on   <= 1'b1;
            r_step <= '0;
            r_a    <= i_tri_a;
            r_b    <= i_tri_b;
        end
        else if (c_decide) r_on <= 1'b0;
        r_all <= (r_step == 3'd1) ? w_flags : (r_step == DECIDE) ? r_all : r_all & w_flags;
        r_any <= (r_step == 3'd1) ? w_flags : (r_step == DECIDE) ? r_any : r_any | w_flags;
        if (!i_rst_n) r_on <= 1'b0;
    end : TRIANGLE

    always_ff @(posedge i_clk) begin : LIST
        if (c_list) r_list[r_list_put] <= {r_a, r_b};
        {o_cut_a, o_cut_b} <= r_list[r_list_take];
        if (c_list) r_list_put <= r_list_put + 6'd1;
        if (i_cut_take && (o_cuts != 7'd0)) r_list_take <= r_list_take + 6'd1;
        o_cuts <= o_cuts + 7'(c_list) - 7'(i_cut_take && (o_cuts != 7'd0));
        if (c_decide && c_outside && (o_outside != '1)) o_outside <= o_outside + 11'd1;
        if (c_list && (o_cut != '1)) o_cut <= o_cut + 11'd1;
        if (i_swap || !i_rst_n) begin
            r_list_put  <= '0;
            r_list_take <= '0;
            o_cuts      <= '0;
            o_outside   <= '0;
            o_cut       <= '0;
        end
    end : LIST

    always_ff @(posedge i_clk) begin : QUEUE
        if (c_queue) r_put  <= r_put + 10'd1;
        if (c_read)  r_take <= r_take + 10'd1;
        r_wait <= r_wait + 11'(c_queue) - 11'(c_read);
        if (c_read)           r_out <= 1'b1;
        else if (i_tri_ready) r_out <= 1'b0;
        if (!i_rst_n) begin
            r_put  <= '0;
            r_take <= '0;
            r_wait <= '0;
            r_out  <= 1'b0;
        end
    end : QUEUE

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    simple_dual_port_memory #(.D(6), .B(6), .N(2048), .A(11))
    u_flags (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_wadr(i_flags_adr), .i_wena(i_flags_wr), .i_wstrb('1), .i_wdat(i_flags),
        .i_radr(c_corner), .i_rena(r_on), .i_rstrb('1), .i_einj_mask('0), .o_rdat(w_flags));
    simple_dual_port_memory #(.D(64), .N(1024), .A(10))
    u_queue (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_wadr(r_put), .i_wena(c_queue), .i_wstrb('1), .i_wdat({r_a, r_b}),
        .i_radr(r_take), .i_rena(c_read), .i_rstrb('1), .i_einj_mask('0), .o_rdat({o_tri_a, o_tri_b}));

endmodule : triangle_engine_gate
`default_nettype wire
