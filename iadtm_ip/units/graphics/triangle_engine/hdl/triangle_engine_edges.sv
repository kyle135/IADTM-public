//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        triangle_engine_edges.sv
//  Module:      triangle_engine_edges
//  Description:
//      Which dots of the line a triangle has (specification, section 5): from its corners the first and the
//      last. One edge a clock goes in, three clocks a triangle:
//
//        A  the edge's two corners               C, D  the products
//        B  ex, ey, and how far the line's first dot is from the corner
//        E  the edge's value at that dot          F  what is to be divided, and by what
//        then ten steps of a division, a bit each, since only 0 to 1023 matters: what is larger is known
//        beforehand; and then the largest of the left ends and the smallest of the right ones.
//
//      Nothing in the row can wait, so a triangle goes in only when there is room for its result behind it.
//
//  Date:        2026-12-31
//---------------------------------------------------------------------------------------
`default_nettype none
module triangle_engine_edges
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
    input  wire  [9:0]     i_last,              // The last dot of a line
    input  wire            i_front,             // The set shown
    //------------------------------------------//---------------------------------------
    // From setup, to the other set             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_edge_wr,           // Write
    input  wire  [9:0]     i_edge_num,          // The triangle
    input  wire  [95:0]    i_edge,              // Corners {ry, rx, qy, qx, py, px}
    //------------------------------------------//---------------------------------------
    // Triangles on the line                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_valid,             // One is there
    output logic           o_ready,             // It is taken
    input  wire  [9:0]     i_num,               // Its number
    //------------------------------------------//---------------------------------------
    // Their dots                               // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_busy,              // There are more to come
    output logic           o_valid,             // One with dots is there
    input  wire            i_ready,             // It is taken
    output logic [9:0]     o_num,               // Its number
    output logic [9:0]     o_left,              // Its first dot
    output logic [9:0]     o_right              // Its last dot
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam int DEEP = 10;                   // Bits of a quotient

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    logic [8:0]         r_line;                 // The line
    logic [1:0]         r_edge;                 // Which edge is read, 3 none
    logic [9:0]         r_num;                  // and of which triangle
    logic [4:0]         r_room;                 // Places behind the row that are still free
    logic [DEEP+5:0]    r_on;                   // An edge is at A to F, in the division, or done
    logic [DEEP+5:0]    r_first;                // It is its triangle's first
    logic [DEEP+5:0]    r_final;                // or last
    logic [9:0]         r_nums [0:DEEP+5];      // Its triangle
    logic signed [15:0] ra_ax, ra_ay, ra_bx, ra_by;
    logic signed [16:0] rb_ex, rb_ey, rb_kx, rb_ky;
    logic signed [33:0] rc_p [0:1], rd_p [0:1];
    logic signed [16:0] rc_ex, rd_ex, re_ex;
    logic               rc_on, rd_on;           // A dot exactly on the edge belongs to it
    logic signed [34:0] re_e;
    logic [DEEP:0]      r_left;                 // At F and behind: the edge is a left one
    logic [DEEP:0]      r_right;                // or a right one
    logic [DEEP:0]      r_none;                 // No dot can be inside
    logic [DEEP:0]      r_zero;                 // A left one that is left of the screen
    logic [DEEP:0]      r_far;                  // The quotient is too large
    logic [15:0]        r_den [0:DEEP];         // What it is divided by
    logic [15:0]        r_rem [0:DEEP];         // The remainder
    logic [9:0]         r_bits [0:DEEP];        // The bits that come, then the quotient's
    logic [10:0]        r_lo;                   // The triangle's dots so far
    logic [9:0]         r_hi;
    logic               r_out;                  // It has none
    logic [29:0]        r_queue [0:15];         // Triangles that have some
    logic [3:0]         r_put;
    logic [3:0]         r_take;
    logic [4:0]         r_wait;

    // Combinational signals
    logic               c_go;                   // A triangle goes in
    logic [34:0]        c_m;                    // What is to be divided
    logic [16:0]        c_size;                 // The size of ex
    logic [16:0]        c_try [0:DEEP-1];
    logic [10:0]        c_lo;                   // The triangle's dots, with this edge
    logic [9:0]         c_hi;
    logic               c_out;
    logic               c_push;
    logic               c_drop;                 // It had none after all
    logic               c_pop;

    // Wire / connectivity signals
    wire  [95:0]        w_edge;                 // The corners' memory
    wire                w_unused;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_unused     = &{1'b0, c_size[16], c_m[3:0], r_den[DEEP], r_rem[DEEP]};
    assign c_go         = i_valid && (r_room != 5'd0) && ((r_edge == 2'd2) || (r_edge == 2'd3));
    assign o_ready      = c_go;
    assign o_busy       = (r_edge != 2'd3) || (r_on != '0) || (r_wait != 5'd0);
    assign o_valid      = (r_wait != 5'd0);
    assign {o_num, o_left, o_right} = r_queue[r_take];

    // F: with ex > 0 the first dot is the least x with e + 16 ex x >= 0, which is 0 or (-e - 1) / 16 ex + 1.
    // With ex < 0 the last is e / -16 ex. The four lowest bits of either change nothing
    assign c_m          = (re_ex > 0) ? ~re_e : re_e;
    assign c_size       = re_ex[16] ? -re_ex : re_ex;

    always_comb begin : DIVISION
        for (int i = 0; i < DEEP; i++) c_try[i] = {r_rem[i], r_bits[i][9]} - {1'b0, r_den[i]};
    end : DIVISION

    // The largest left end and the smallest right one
    always_comb begin : ENDS
        c_lo  = r_first[DEEP+5] ? 11'd0  : r_lo;
        c_hi  = r_first[DEEP+5] ? i_last : r_hi;
        c_out = (!r_first[DEEP+5] && r_out) || r_none[DEEP];
        if (r_left[DEEP] && !r_zero[DEEP]) begin
            if (r_far[DEEP]) c_out = 1'b1;
            else if (11'(r_bits[DEEP]) + 11'd1 > c_lo) c_lo = 11'(r_bits[DEEP]) + 11'd1;
        end
        if (r_right[DEEP] && !r_far[DEEP] && (r_bits[DEEP] < c_hi)) c_hi = r_bits[DEEP];
    end : ENDS

    assign c_pop        = o_valid && i_ready;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : INTO_THE_ROW
        r_on    <= {r_on[DEEP+4:0], r_edge != 2'd3};
        r_first <= {r_first[DEEP+4:0], r_edge == 2'd0};
        r_final <= {r_final[DEEP+4:0], r_edge == 2'd2};
        r_nums[0] <= r_num;
        for (int i = 1; i <= DEEP + 5; i++) r_nums[i] <= r_nums[i-1];
        if (c_go) begin
            r_edge <= 2'd0;
            r_num  <= i_num;
        end
        else if (r_edge != 2'd3) r_edge <= r_edge + 2'd1;
        if (!i_rst_n || i_stop) begin
            r_on   <= '0;
            r_edge <= 2'd3;
        end
        if (!i_rst_n)       r_line <= '0;
        else if (i_draw_go) r_line <= i_draw_line;
    end : INTO_THE_ROW

    always_ff @(posedge i_clk) begin : EDGE_VALUE
        // A
        unique case (r_edge)
            2'd0:    {ra_by, ra_bx, ra_ay, ra_ax} <= w_edge[63:0];
            2'd1:    {ra_by, ra_bx, ra_ay, ra_ax} <= w_edge[95:32];
            default: {ra_by, ra_bx, ra_ay, ra_ax} <= {w_edge[31:0], w_edge[95:64]};
        endcase
        // B
        rb_ex <= 17'(ra_ay) - 17'(ra_by);
        rb_ey <= 17'(ra_bx) - 17'(ra_ax);
        rb_kx <= 17'sd8 - 17'(ra_ax);
        rb_ky <= $signed({4'd0, r_line, 4'd8}) - 17'(ra_ay);
        // C and D
        rc_p[0] <= rb_ex * rb_kx;
        rc_p[1] <= rb_ey * rb_ky;
        rc_ex   <= rb_ex;
        rc_on   <= (rb_ex > 0) || ((rb_ex == 0) && (rb_ey > 0));
        rd_p    <= rc_p;
        rd_ex   <= rc_ex;
        rd_on   <= rc_on;
        // E
        re_e    <= 35'(rd_p[0]) + 35'(rd_p[1]) - (rd_on ? 35'sd0 : 35'sd1);
        re_ex   <= rd_ex;
    end : EDGE_VALUE

    always_ff @(posedge i_clk) begin : QUOTIENT
        // F
        r_left[0]  <= (re_ex > 0);
        r_right[0] <= (re_ex < 0);
        r_none[0]  <= (re_ex <= 0) && re_e[34];
        r_zero[0]  <= !re_e[34];
        r_far[0]   <= (c_m[34:14] >= 21'(c_size[15:0]));
        r_den[0]   <= c_size[15:0];
        r_rem[0]   <= c_m[29:14];
        r_bits[0]  <= c_m[13:4];
        for (int i = 0; i < DEEP; i++) begin
            r_rem[i+1]   <= c_try[i][16] ? {r_rem[i][14:0], r_bits[i][9]} : c_try[i][15:0];
            r_bits[i+1]  <= {r_bits[i][8:0], !c_try[i][16]};
            r_den[i+1]   <= r_den[i];
            r_left[i+1]  <= r_left[i];
            r_right[i+1] <= r_right[i];
            r_none[i+1]  <= r_none[i];
            r_zero[i+1]  <= r_zero[i];
            r_far[i+1]   <= r_far[i];
        end
    end : QUOTIENT

    assign c_push = r_on[DEEP+5] && r_final[DEEP+5] && !c_out && (c_lo <= 11'(c_hi));
    assign c_drop = r_on[DEEP+5] && r_final[DEEP+5] && !c_push;

    always_ff @(posedge i_clk) begin : RESULTS
        r_lo  <= c_lo;
        r_hi  <= c_hi;
        r_out <= c_out;
        if (c_push) r_queue[r_put] <= {r_nums[DEEP+5], c_lo[9:0], c_hi};
        if (!i_rst_n || i_stop) begin
            r_room <= 5'd16;
            r_put  <= '0;
            r_take <= '0;
            r_wait <= '0;
        end
        else begin
            r_room <= r_room - 5'(c_go) + 5'(c_drop) + 5'(c_pop);
            if (c_push) r_put  <= r_put + 4'd1;
            if (c_pop)  r_take <= r_take + 4'd1;
            r_wait <= r_wait + 5'(c_push) - 5'(c_pop);
        end
    end : RESULTS

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    // Read when a triangle goes in, and held for its three edges
    simple_dual_port_memory #(.D(96), .N(2048), .A(11))
    u_corners (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_wadr({!i_front, i_edge_num}), .i_wena(i_edge_wr), .i_wstrb('1), .i_wdat(i_edge),
        .i_radr({i_front, i_num}), .i_rena(c_go), .i_rstrb('1), .i_einj_mask('0), .o_rdat(w_edge));

endmodule : triangle_engine_edges
`default_nettype wire
