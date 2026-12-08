//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        seg7_top.sv
//  Module:      seg7_top
//  Description:
//      Basys 2 board test for the seven_segment unit.
//
//      Digits 1:0 (right)  sw[7:0] in hex; the LEDs echo the switches.
//      Digits 3:2 (left)   an 8-bit counter that steps 4 times a second.
//      Decimal point i     lit while btn[i] is held (btn[0] is the rightmost
//                          button, under digit 0). btn[3] also clears the counter.
//---------------------------------------------------------------------------------------
`default_nettype none
module seg7_top
#(
    parameter int CLK_HZ  = 50_000_000,
    parameter int STEP_HZ = 4
)  (
    input  wire       i_clk,        // 50 MHz clock
    input  wire [3:0] btn,          // Push buttons, active high
    input  wire [7:0] sw,           // Slide switches
    output wire [7:0] led,          // LEDs
    output wire [3:0] o_seg_an,     // Digit anodes, active low (an[0] is rightmost)
    output wire       o_seg_ca,     // Segment cathodes, active low
    output wire       o_seg_cb,
    output wire       o_seg_cc,
    output wire       o_seg_cd,
    output wire       o_seg_ce,
    output wire       o_seg_cf,
    output wire       o_seg_cg,
    output wire       o_seg_dp
);

    localparam int          STEP_DIV = CLK_HZ / STEP_HZ;
    localparam logic [25:0] STEP_MAX = STEP_DIV - 1;

    // Power-on reset: held for 15 clocks after configuration
    reg  [3:0] r_por = 4'd0;
    wire       w_rst_n = &r_por;
    always @(posedge i_clk)
        if (!w_rst_n) r_por <= r_por + 4'd1;

    // Two-flop synchronizers for the buttons and switches
    reg  [3:0] r_btn_meta = 4'd0, r_btn = 4'd0;
    reg  [7:0] r_sw_meta  = 8'd0, r_sw  = 8'd0;
    always @(posedge i_clk) begin
        r_btn_meta <= btn;  r_btn <= r_btn_meta;
        r_sw_meta  <= sw;   r_sw  <= r_sw_meta;
    end

    // Counter shown on the left two digits
    reg [25:0] r_step  = 26'd0;
    reg [ 7:0] r_count = 8'd0;
    always @(posedge i_clk) begin
        if (r_btn[3]) begin
            r_step  <= 26'd0;
            r_count <= 8'd0;
        end else if (r_step == STEP_MAX) begin
            r_step  <= 26'd0;
            r_count <= r_count + 8'd1;
        end else begin
            r_step  <= r_step + 26'd1;
        end
    end

    wire [7:0] w_seg;

    seven_segment #(
        .CLK_HZ     (CLK_HZ)
    ) u_seven_segment (
        .clk        (i_clk),
        .rst_n      (w_rst_n),
        .value      ({r_count, r_sw}),
        .dp         (r_btn),
        .dig        (o_seg_an),
        .seg        (w_seg)
    );

    assign {o_seg_dp, o_seg_cg, o_seg_cf, o_seg_ce, o_seg_cd, o_seg_cc, o_seg_cb, o_seg_ca} = w_seg;
    assign led = r_sw;

endmodule
`default_nettype wire
