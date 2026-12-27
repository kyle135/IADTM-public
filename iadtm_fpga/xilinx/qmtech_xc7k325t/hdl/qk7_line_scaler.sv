//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        qk7_line_scaler.sv
//  Module:      qk7_line_scaler
//  Description:
//      A console's line-doubled picture, on the console's clock, as 640 x 480 on another
//      clock, for DVI (which needs 25 MHz or more and a steady line). No frame buffer:
//      four lines of memory, each line shown two lines after it came in (its width must be
//      known in the blank before it).
//
//      The two clocks must come from one oscillator, with a ratio that makes H_TOTAL
//      output pixels last exactly a console line and V_TOTAL lines a console frame. The
//      output then runs on its own counters and stays that far behind for good. Each frame it
//      is compared with the input: within SLACK pixels it is left alone; else (after a reset
//      or a change of the input's timing) it is put right, in the vertical blank.
//
//      Lines are counted from i_vsync's falling edge by i_hsync's. Line V_OFFSET of the
//      input is line 0 of the output. A line's pixels are the i_ce clocks with i_de high,
//      up to 1,024 of them, and are stretched over the 640 by linear interpolation. A
//      line without any is black.
//  Date:        2026-12-27
//---------------------------------------------------------------------------------------
`default_nettype none
module qk7_line_scaler
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int         H_TOTAL  = 800,       // Output: 640 + front porch + 96 + 48
    parameter int         V_TOTAL  = 526,       // 480 + 10 + 2 + back porch
    parameter int         V_OFFSET = 36,        // Input lines from the vertical sync to line 0
    parameter int         SLACK    = 2
)
(   //------------------------------------------//---------------------------------------
    // The console's picture                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // [CLK] Console clock
    input  wire           i_rst_n,              // Active low, synchronous
    input  wire           i_ce,                 // A pixel this clock
    input  wire           i_de,
    input  wire           i_hsync,              // Active low
    input  wire           i_vsync,              // Active low
    input  wire  [23:0]   i_rgb,
    //------------------------------------------//---------------------------------------
    // 640 x 480                                // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_pclk,               // [CLK] Output pixel clock
    input  wire           i_prst_n,             // Active low, synchronous to it
    output logic [23:0]   o_rgb,
    output wire           o_hsync,              // Active low
    output wire           o_vsync,              // Active low
    output wire           o_de,
    output logic          o_resync              // One clock: the output was put right
);

    localparam int H_ACTIVE = 640;
    localparam int V_ACTIVE = 480;
    localparam int H_SYNC0  = H_TOTAL - 48 - 96;        // Back porch 48, sync 96
    localparam int V_SYNC0  = V_ACTIVE + 10;
    localparam int D        = 5;                        // Counters to output

    //-----------------------------------------------------------------------------------
    // In: pixels to one of four lines, even and odd ones in two memories
    //-----------------------------------------------------------------------------------
    (* ram_style = "block" *) logic [23:0] r_even [2048];
    (* ram_style = "block" *) logic [23:0] r_odd  [2048];
    logic [10:0]          r_width [4];                  // Pixels in each line; stands still
                                                        // while that line is shown
    logic [9:0]           r_line;                       // Since the vertical sync
    logic [10:0]          r_x;
    logic                 r_hs, r_vs;
    logic                 r_start = 1'b0;               // Toggles: the line after V_OFFSET is
                                                        // complete

    wire                  w_hs_fall = r_hs && !i_hsync;
    wire                  w_vs_fall = r_vs && !i_vsync;
    wire                  w_we      = i_ce && i_de && !r_x[10];

    always_ff @(posedge i_clk) begin : WRITE
        if (w_we && !r_x[0]) r_even[{r_line[1:0], r_x[9:1]}] <= i_rgb;
        if (w_we &&  r_x[0]) r_odd [{r_line[1:0], r_x[9:1]}] <= i_rgb;
    end : WRITE

    logic                 r_vs_seen;                    // The next line is line 0
    always_ff @(posedge i_clk) begin : LINES
        if (!i_rst_n) begin
            r_line <= 10'd512;                          // Not V_OFFSET before a vertical sync
            r_x <= '0; r_hs <= 1'b1; r_vs <= 1'b1; r_vs_seen <= 1'b0;
            for (int i = 0; i < 4; i++) r_width[i] <= '0;
        end
        else begin
            r_hs <= i_hsync;
            r_vs <= i_vsync;
            if (w_vs_fall) r_vs_seen <= 1'b1;
            if (w_hs_fall) begin                        // The line is complete
                r_width[r_line[1:0]] <= r_x;
                r_x       <= '0;
                r_vs_seen <= 1'b0;
                r_line    <= (r_vs_seen || w_vs_fall) ? 10'd0 : r_line + 10'd1;
                if (r_line == 10'(V_OFFSET + 1)) r_start <= ~r_start;
            end
            else if (w_we) r_x <= r_x + 11'd1;
        end
    end : LINES

    //-----------------------------------------------------------------------------------
    // Out: counters, kept in step with the input once a frame
    //-----------------------------------------------------------------------------------
    (* ASYNC_REG = "TRUE" *) logic [2:0] r_start_s;
    logic [9:0]           r_px, r_py;
    wire                  w_edge = r_start_s[2] ^ r_start_s[1];
    wire                  w_last = (r_px == 10'(H_TOTAL - 1));
    wire                  w_near = (r_py == 10'd0 && r_px <= 10'(SLACK)) ||
                                   (r_py == 10'(V_TOTAL - 1) && r_px >= 10'(H_TOTAL - SLACK));

    always_ff @(posedge i_pclk) begin : COUNTERS
        if (!i_prst_n) begin
            r_start_s <= '0; r_px <= '0; r_py <= '0; o_resync <= 1'b0;
        end
        else begin
            r_start_s <= {r_start_s[1:0], r_start};
            o_resync  <= w_edge && !w_near;
            if (w_edge && !w_near) begin
                r_px <= 10'd1;
                r_py <= '0;
            end
            else begin
                r_px <= w_last ? 10'd0 : r_px + 10'd1;
                if (w_last) r_py <= (r_py == 10'(V_TOTAL - 1)) ? 10'd0 : r_py + 10'd1;
            end
        end
    end : COUNTERS

    //-----------------------------------------------------------------------------------
    // Scaling: position = pixel x width / 640, 16 bits of fraction
    //-----------------------------------------------------------------------------------
    // The slot of the line after this one
    wire  [9:0]           w_next = (r_py == 10'(V_TOTAL - 1)) ? 10'd0 : r_py + 10'd1;
    wire  [1:0]           w_next_slot = w_next[1:0] + 2'(V_OFFSET);
    logic [10:0]          r_w;                          // This line's width
    logic [16:0]          r_step;                       // width / 640
    logic [26:0]          r_pos;                        // [26:16] pixel, [15:0] fraction
    logic [1:0]           r_slot;
    logic                 r_single2, r_single3;         // No pixel to the right: no blend
    logic                 r_odd2;
    logic [7:0]           r_frac2, r_frac3;
    logic [23:0]          r_qe, r_qo;
    logic [23:0]          r_a3, r_b3;
    logic [7:0]           r_a4 [3];
    logic signed [17:0]   r_m4 [3];
    logic                 r_blank2, r_blank3, r_blank4;
    logic [D-1:0]         r_de, r_hsq, r_vsq;

    wire  [10:0]          w_n    = r_pos[26:16];
    wire  [10:0]          w_n1   = w_n + 11'd1;

    always_ff @(posedge i_pclk) begin : SCALE
        // the line's numbers are fetched in the blank before it
        if (r_px == 10'(H_ACTIVE + 8)) begin
            r_slot <= w_next_slot;
            r_w    <= r_width[w_next_slot];
        end
        r_step <= 17'((28'(r_w) * 28'd6554) >> 6);
        // 1: the position
        r_pos  <= (r_px == 10'd0) ? 27'd0 : r_pos + 27'(r_step);
        // 2: both neighbours
        r_qe      <= r_even[{r_slot, w_n1[9:1]}];
        r_qo      <= r_odd [{r_slot, w_n[9:1]}];
        r_odd2    <= w_n[0];
        r_frac2   <= r_pos[15:8];
        r_single2 <= (w_n1 >= r_w);
        r_blank2  <= (r_w == '0);
        // 3: left and right
        r_a3      <= r_odd2 ? r_qo : r_qe;
        r_b3      <= r_odd2 ? r_qe : r_qo;
        r_frac3   <= r_frac2;
        r_single3 <= r_single2;
        r_blank3  <= r_blank2;
        // 4: the difference times the fraction
        for (int c = 0; c < 3; c++) begin
            r_a4[c] <= r_a3[8*c +: 8];
            r_m4[c] <= r_single3 ? 18'sd0
                     : (18'({10'd0, r_b3[8*c +: 8]}) - 18'({10'd0, r_a3[8*c +: 8]})) *
                       $signed({10'd0, r_frac3});
        end
        r_blank4 <= r_blank3;
        // 5: the sum
        for (int c = 0; c < 3; c++)
            o_rgb[8*c +: 8] <= (!r_de[D-2] || r_blank4) ? 8'd0
                             : 8'(($signed({2'b00, r_a4[c], 8'd0}) + r_m4[c]) >>> 8);
        r_de  <= {r_de[D-2:0],  (r_px < 10'(H_ACTIVE)) && (r_py < 10'(V_ACTIVE))};
        r_hsq <= {r_hsq[D-2:0], !((r_px >= 10'(H_SYNC0)) && (r_px < 10'(H_SYNC0 + 96)))};
        r_vsq <= {r_vsq[D-2:0], !((r_py >= 10'(V_SYNC0)) && (r_py < 10'(V_SYNC0 + 2)))};
    end : SCALE

    assign o_de    = r_de[D-1];
    assign o_hsync = r_hsq[D-1];
    assign o_vsync = r_vsq[D-1];

endmodule : qk7_line_scaler
`default_nettype wire
