//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        triangle_engine_geometry.sv
//  Module:      triangle_engine_geometry
//  Description:
//      Turns corners in space with a matrix, says what each is outside of, and gives those that
//      have one their place on the screen. The rules are doc/GEOMETRY_UNIT_SPEC.md, section 4.
//
//      Three stages work at once, each on a corner of its own: turn (9 clocks), divide (20) and
//      project (7 and the writes). So a corner takes 21 clocks when there are many.
//
//  Date:        2026-12-31
//---------------------------------------------------------------------------------------
`default_nettype none
module triangle_engine_geometry
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // Clock
    input  wire            i_rst_n,             // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Corners in space and matrices, written   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_space_wr,          // Write a corner in space
    input  wire            i_matrix_wr,         // Write a matrix
    input  wire  [11:0]    i_adr,               // {corner, word}, or {matrix, word} in 7:0
    input  wire  [31:0]    i_dat,               // Data
    input  wire  [3:0]     i_strb,              // Byte strobes
    //------------------------------------------//---------------------------------------
    // How the camera sees                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [31:0]    i_focal,             // FOCAL
    input  wire  [31:0]    i_middle,            // MIDDLE
    input  wire  [15:0]    i_nearest,           // NEAREST
    input  wire            i_double,            // The picture is 320 x 240
    //------------------------------------------//---------------------------------------
    // What to do                               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_run_valid,         // Corners wait
    output logic           o_run_ready,         // They are taken
    input  wire  [31:0]    i_run,               // RUN
    output logic           o_busy,              // Some aren't done
    //------------------------------------------//---------------------------------------
    // What comes of it                         // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_hold,              // The corners' memory is in use: wait
    output logic           o_flags_wr,          // Write the six bits
    output logic           o_corner_wr,         // Write a word of the corner
    output logic [12:0]    o_corner_adr,        // {corner, word}
    output logic [31:0]    o_corner_dat,        // Data
    output logic [5:0]     o_flags              // {CUT, below, above, right, left, too near}
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [3:0] TURNED    = 4'd9;    // The turn has ended
    localparam logic [4:0] DIVIDED   = 5'd20;   // The division has
    localparam logic [3:0] PLACE     = 4'd7;    // X and Y are written, or that there are none
    localparam logic [3:0] DEPTH     = 4'd8;    // W is

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    logic [31:0]        r_matrix [0:255];       // Matrices, 8 words each
    logic signed [17:0] r_right;                // MIDDLE less the width
    logic signed [17:0] r_below;                // and less the height
    logic [15:0]        r_nearest;              // NEAREST, at least 1
    // Which corners
    logic               r_run;                  // There are more to turn
    logic [4:0]         r_which;                // With this matrix
    logic [10:0]        r_next;                 // The next one
    logic [10:0]        r_last;                 // The last one
    // Turn
    logic               rt_on;                  // A corner is there
    logic [3:0]         rt_step;                // Clocks it has been there
    logic [10:0]        rt_num;                 // Its number
    logic [4:0]         rt_which;               // Its matrix; the next corners may have another by now
    logic [31:0]        rt_word;                // A word of its matrix
    logic signed [15:0] rt_ma;                  // The multipliers' inputs
    logic signed [15:0] rt_mb;
    logic signed [15:0] rt_mc;
    logic signed [15:0] rt_md;
    logic signed [31:0] rt_p;                   // Products
    logic signed [31:0] rt_q;
    logic signed [33:0] rt_part;                // The first part of a row
    logic signed [33:0] rt_row [0:2];           // A row of the matrix times the corner
    logic signed [31:0] rt_v [0:2];             // The corner as the camera sees it
    // Divide
    logic               rd_on;
    logic [4:0]         rd_step;
    logic [10:0]        rd_num;
    logic signed [31:0] rd_v [0:2];
    logic [4:0]         rd_top;                 // The highest 1 of its depth
    logic signed [27:0] rd_coarse;              // Shifted by whole bytes
    logic [16:0]        rd_n;                   // Its depth, the highest 1 at bit 16
    logic signed [20:0] rd_x;                   // Across, shifted as far
    logic signed [20:0] rd_y;                   // Up
    logic [17:0]        rd_rem;                 // The remainder
    logic [16:0]        rd_q;                   // The quotient so far
    logic signed [31:0] rd_ma;                  // The multiplier's inputs
    logic signed [17:0] rd_mb;
    logic signed [49:0] rd_p1;                  // Products
    logic signed [49:0] rd_p2;
    logic signed [49:0] rd_keep;                // The one that two others are compared with
    logic [4:0]         rd_out;                 // What it is outside of
    logic               rd_wide;                // Too far across or up for a place
    // Project
    logic               rp_on;
    logic [3:0]         rp_step;
    logic [10:0]        rp_num;
    logic [4:0]         rp_shift;               // rd_top and 1
    logic [16:0]        rp_q;
    logic signed [20:0] rp_y;
    logic [4:0]         rp_out;
    logic               rp_wide;
    logic signed [21:0] rp_ma;                  // The multiplier's inputs
    logic signed [17:0] rp_mb;
    logic signed [39:0] rp_p1;                  // Products
    logic signed [39:0] rp_p2;
    logic signed [23:0] rp_sx;                  // X and Y, before it is known whether they fit
    logic signed [23:0] rp_sy;
    logic [23:0]        rp_coarse;              // W, shifted by whole bytes
    logic [15:0]        rp_w;                   // W

    // Combinational signals
    logic               c_begin;                // A corner enters the turn
    logic               c_turned;               // It leaves it for the division
    logic               c_divided;              // It leaves that for the projection
    logic               c_ended;                // It leaves that
    logic signed [33:0] c_row;                  // What the row has now
    logic signed [47:0] c_wide;                 // What is to be shifted, 16 bits up
    logic [18:0]        c_try;                  // Twice the remainder, less the depth
    logic signed [49:0] c_sum;                  // The sum or difference whose sign counts
    logic signed [35:0] c_over_x;               // Eight times the depth and the place across
    logic signed [35:0] c_under_x;              // less it
    logic signed [35:0] c_over_y;
    logic signed [35:0] c_under_y;
    logic signed [39:0] c_at_x;                 // X and Y with 16 bits after the point
    logic signed [39:0] c_at_y;
    logic               c_cut;                  // It has no place on the screen
    logic               c_place;                // The clock for X and Y
    logic               c_depth;                // The clock for W

    // Wire / connectivity signals
    wire  [31:0]        w_xy;                   // The corner in space
    wire  [15:0]        w_z;
    wire                w_unused;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_unused    = &{1'b0, i_run[26:22], c_at_x[15:0], c_at_y[15:0], c_sum[48:0]};
    assign o_run_ready = !r_run;
    assign o_busy      = r_run || rt_on || rd_on || rp_on;

    // From stage to stage
    assign c_begin     = r_run && (!rt_on || c_turned);
    assign c_turned    = rt_on && (rt_step == TURNED) && (!rd_on || c_divided);
    assign c_divided   = rd_on && (rd_step == DIVIDED) && (!rp_on || c_ended);
    assign c_ended     = rp_on && !i_hold && ((c_place && c_cut) || c_depth);

    // A row is done with the second word that has some of it
    assign c_row       = rt_part + 34'(rt_p) + ((rt_step == 4'd5) ? 34'(rt_q) : 34'sd0);

    // The shifter: depth, across, up
    assign c_wide      = {(rd_step == 5'd1) ? rd_v[2] : (rd_step == 5'd2) ? rd_v[0] : rd_v[1], 16'd0};

    // 2^33 over the depth. The first bit is always 1, and a depth of 2^16 gives 17 of them, which is the limit
    assign c_try       = {rd_rem, 1'b0} - {2'd0, rd_n};

    assign c_sum       = (rd_step <= 5'd5) ? rd_p2 + rd_keep : rd_p2 - rd_keep;
    assign c_over_x    = 36'(rd_v[2]) * 36'sd8 + 36'(rd_v[0]);
    assign c_under_x   = 36'(rd_v[2]) * 36'sd8 - 36'(rd_v[0]);
    assign c_over_y    = 36'(rd_v[2]) * 36'sd8 + 36'(rd_v[1]);
    assign c_under_y   = 36'(rd_v[2]) * 36'sd8 - 36'(rd_v[1]);

    // Rounded: half a step is added before the 16 bits go. For Y, which is less by the rounded number, it is one bit less
    assign c_at_x      = 40'($signed({i_middle[31:16], 16'h8000})) + rp_p2;
    assign c_at_y      = 40'($signed({i_middle[15:0], 16'h7FFF})) - rp_p2;

    // The writes
    assign c_place     = (rp_step == PLACE);
    assign c_depth     = (rp_step == DEPTH);
    assign c_cut       = rp_out[0] || rp_wide || (rp_sx[23:15] != {9{rp_sx[15]}}) || (rp_sy[23:15] != {9{rp_sy[15]}});
    assign o_flags_wr  = rp_on && c_place && !i_hold;
    assign o_corner_wr = rp_on && ((c_place && !c_cut) || c_depth) && !i_hold;
    assign o_corner_adr = {rp_num, 1'b0, c_depth};
    assign o_corner_dat = c_depth ? {rp_w, 16'd0} : {rp_sx[15:0], rp_sy[15:0]};
    assign o_flags     = {c_cut, rp_out};

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : SETTINGS
        for (int b = 0; b < 4; b++)
            if (i_matrix_wr && i_strb[b]) r_matrix[i_adr[7:0]][8*b +: 8] <= i_dat[8*b +: 8];
        r_right   <= 18'($signed(i_middle[31:16])) - (i_double ? 18'sd5120 : 18'sd10240);
        r_below   <= 18'($signed(i_middle[15:0])) - (i_double ? 18'sd3840 : 18'sd7680);
        r_nearest <= (i_nearest == 16'd0) ? 16'd1 : i_nearest;
    end : SETTINGS

    always_ff @(posedge i_clk) begin : WHICH
        if (i_run_valid && o_run_ready) begin
            r_run   <= (i_run[10:0] <= i_run[21:11]);
            r_which <= i_run[31:27];
            r_last  <= i_run[21:11];
            r_next  <= i_run[10:0];
        end
        else if (c_begin) begin
            r_run  <= (r_next != r_last);
            r_next <= r_next + 11'd1;
        end
        if (!i_rst_n) r_run <= 1'b0;
    end : WHICH

    // The matrix comes word by word: {m00, m01}, {m02, m10}, {m11, m12}, {m20, m21}, {m22, 0}, tx, ty, tz. Word k is there
    // in clock k + 1, on the multipliers in k + 2, multiplied in k + 3
    always_ff @(posedge i_clk) begin : TURN
        rt_step <= (rt_step == TURNED) ? rt_step : rt_step + 4'd1;
        if (c_begin) begin
            rt_on    <= 1'b1;
            rt_step  <= '0;
            rt_num   <= r_next;
            rt_which <= r_which;
        end
        else if (c_turned) rt_on <= 1'b0;
        rt_word <= r_matrix[{rt_which, rt_step[2:0]}];
        rt_ma   <= rt_word[31:16];
        rt_mc   <= rt_word[15:0];
        unique case (rt_step)
            4'd1:    {rt_mb, rt_md} <= w_xy;
            4'd2:    {rt_mb, rt_md} <= {w_z, w_xy[31:16]};
            4'd3:    {rt_mb, rt_md} <= {w_xy[15:0], w_z};
            4'd4:    {rt_mb, rt_md} <= w_xy;
            default: {rt_mb, rt_md} <= {w_z, 16'd0};
        endcase
        rt_p    <= rt_ma * rt_mb;
        rt_q    <= rt_mc * rt_md;
        unique case (rt_step)
            4'd3:    rt_part   <= 34'(rt_p) + 34'(rt_q);
            4'd4:    begin
                rt_row[0] <= c_row;
                rt_part   <= 34'(rt_q);
            end
            4'd5:    rt_row[1] <= c_row;
            4'd6:    begin
                rt_part   <= 34'(rt_p) + 34'(rt_q);
                rt_v[0]   <= 32'(rt_row[0] >>> 6) + rt_word;
            end
            4'd7:    begin
                rt_row[2] <= c_row;
                rt_v[1]   <= 32'(rt_row[1] >>> 6) + rt_word;
            end
            4'd8:    rt_v[2]   <= 32'(rt_row[2] >>> 6) + rt_word;
            default: ;
        endcase
        if (!i_rst_n) rt_on <= 1'b0;
    end : TURN

    always_ff @(posedge i_clk) begin : DIVIDE
        rd_step <= (rd_step == DIVIDED) ? rd_step : rd_step + 5'd1;
        if (c_turned) begin
            rd_on   <= 1'b1;
            rd_step <= '0;
            rd_num  <= rt_num;
            rd_v    <= rt_v;
        end
        else if (c_divided) rd_on <= 1'b0;

        // Everything is shifted as far as brings the highest 1 of the depth to bit 16
        if (rd_step == 5'd0) begin
            rd_top <= '0;
            for (int i = 0; i < 31; i++) if (rd_v[2][i]) rd_top <= 5'(i);
        end
        rd_coarse <= 28'(c_wide >>> {rd_top[4:3], 3'd0});
        if (rd_step == 5'd2) rd_n <= 17'(rd_coarse >>> rd_top[2:0]);
        if (rd_step == 5'd3) rd_x <= 21'(rd_coarse >>> rd_top[2:0]);
        if (rd_step == 5'd4) rd_y <= 21'(rd_coarse >>> rd_top[2:0]);

        // A bit a clock, in clocks 3 to 19
        if (rd_step == 5'd2) rd_rem <= 18'h1_0000;
        else if (rd_step != DIVIDED) begin
            rd_rem <= c_try[18] ? {rd_rem[16:0], 1'b0} : c_try[17:0];
            rd_q   <= {rd_q[15:0], !c_try[18]};
        end

        // Half spaces. A product is asked for in clock k and there in k + 3
        unique case (rd_step)
            5'd0:    begin rd_ma <= rd_v[0]; rd_mb <= {2'd0, i_focal[31:16]};           end
            5'd1:    begin rd_ma <= rd_v[2]; rd_mb <= 18'($signed(i_middle[31:16]));    end
            5'd2:    begin rd_ma <= rd_v[2]; rd_mb <= r_right;                          end
            5'd3:    begin rd_ma <= rd_v[1]; rd_mb <= {2'd0, i_focal[15:0]};            end
            5'd4:    begin rd_ma <= rd_v[2]; rd_mb <= 18'($signed(i_middle[15:0]));     end
            default: begin rd_ma <= rd_v[2]; rd_mb <= r_below;                          end
        endcase
        rd_p1 <= rd_ma * rd_mb;
        rd_p2 <= rd_p1;
        if ((rd_step == 5'd3) || (rd_step == 5'd6)) rd_keep <= rd_p2;
        if (rd_step == 5'd0) rd_out[0] <= (rd_v[2] < $signed({16'd0, r_nearest}));
        if (rd_step == 5'd4) rd_out[1] <= c_sum[49];
        if (rd_step == 5'd5) rd_out[2] <= !c_sum[49];
        if (rd_step == 5'd7) rd_out[3] <= c_sum[49];
        if (rd_step == 5'd8) rd_out[4] <= !c_sum[49];
        if (rd_step == 5'd0) rd_wide   <= (c_over_x <= 0) || (c_under_x <= 0) || (c_over_y <= 0) || (c_under_y <= 0);
        if (!i_rst_n) rd_on <= 1'b0;
    end : DIVIDE

    // One multiplier: across and up times the quotient, NEAREST times it, then the first two times the focal lengths
    always_ff @(posedge i_clk) begin : PROJECT
        if (rp_step < PLACE) rp_step <= rp_step + 4'd1;
        else if (c_place && !i_hold) rp_step <= DEPTH;
        if (c_divided) begin
            rp_on    <= 1'b1;
            rp_step  <= '0;
            rp_num   <= rd_num;
            rp_shift <= rd_top + 5'd1;
            rp_q     <= rd_q;
            rp_y     <= rd_y;
            rp_out   <= rd_out;
            rp_wide  <= rd_wide;
        end
        else if (c_ended) rp_on <= 1'b0;
        // Across is on the multiplier when the corner enters
        unique case (rp_step)
            4'd0:    begin rp_ma <= 22'(rp_y);              rp_mb <= {1'b0, rp_q};           end
            4'd1:    begin rp_ma <= {6'd0, r_nearest};      rp_mb <= {1'b0, rp_q};           end
            4'd2:    begin rp_ma <= 22'(rp_p2 >>> 17);      rp_mb <= {2'd0, i_focal[31:16]}; end
            default: begin rp_ma <= 22'(rp_p2 >>> 17);      rp_mb <= {2'd0, i_focal[15:0]};  end
        endcase
        if (c_divided) begin
            rp_ma <= 22'(rd_x);
            rp_mb <= {1'b0, rd_q};
        end
        rp_p1 <= rp_ma * rp_mb;
        rp_p2 <= rp_p1;
        if (rp_step == 4'd4) rp_coarse <= 24'(rp_p2 >>> {rp_shift[4:3], 3'd0});
        if (rp_step == 4'd5) begin
            // It can't be more than 16 bits: NEAREST is at most the depth, and one over a power of two is kept to 17 bits
            rp_w  <= 16'(rp_coarse >> rp_shift[2:0]);
            rp_sx <= c_at_x[39:16];
        end
        if (rp_step == 4'd6) begin
            if (rp_w == 16'd0) rp_w <= 16'd1;
            rp_sy <= c_at_y[39:16];
        end
        if (!i_rst_n) rp_on <= 1'b0;
    end : PROJECT

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    // Corners in space: x and y
    simple_dual_port_memory #(.D(32), .N(2048), .A(11))
    u_across (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_wadr(i_adr[11:1]), .i_wena(i_space_wr && !i_adr[0]),
        .i_wstrb(i_strb), .i_wdat(i_dat), .i_radr(r_next), .i_rena(c_begin), .i_rstrb('1), .i_einj_mask('0), .o_rdat(w_xy));
    // z
    simple_dual_port_memory #(.D(16), .N(2048), .A(11))
    u_away (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_wadr(i_adr[11:1]), .i_wena(i_space_wr && i_adr[0]),
        .i_wstrb(i_strb[3:2]), .i_wdat(i_dat[31:16]), .i_radr(r_next), .i_rena(c_begin), .i_rstrb('1), .i_einj_mask('0), .o_rdat(w_z));

endmodule : triangle_engine_geometry
`default_nettype wire
