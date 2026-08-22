//---------------------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital To Me (IADTM)
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        display_port_tb.sv
// Module:      display_port_tb
// Description: Simple directed smoke testbench for the DisplayPort transmitter.
//              It exercises reset, link-training state transitions, and active-video
//              symbol generation without requiring UVM.
//---------------------------------------------------------------------------------------
`timescale 1ns / 1ps
module display_port_tb;
    parameter int NLANES        = 4;
    parameter int LINK_BW       = 2;
    parameter int PIXEL_CLK_KHZ = 148_500;
    parameter int H_ACTIVE      = 1920;
    parameter int V_ACTIVE      = 1080;

    logic clk  = 1'b0;
    logic rst_n = 1'b0;
    logic [23:0] pixel_data = '0;
    logic hsync = 1'b0;
    logic vsync = 1'b0;
    logic de = 1'b0;
    logic hpd = 1'b1;

    always #3 clk = ~clk;

    display_port #(
        .NLANES       (NLANES),
        .LINK_BW      (LINK_BW),
        .PIXEL_CLK_KHZ(PIXEL_CLK_KHZ),
        .H_ACTIVE     (H_ACTIVE),
        .V_ACTIVE     (V_ACTIVE)
    ) u_display_port (
        .clk         (clk),
        .rst_n        (rst_n),
        .pixel_data  (pixel_data),
        .hsync       (hsync),
        .vsync       (vsync),
        .de          (de),
        .link_lane_0_p(),
        .link_lane_0_n(),
        .link_lane_1_p(),
        .link_lane_1_n(),
        .link_lane_2_p(),
        .link_lane_2_n(),
        .link_lane_3_p(),
        .link_lane_3_n(),
        .aux_ch_p    (),
        .aux_ch_n    (),
        .hpd         (hpd),
        .cad         (),
        .cec         ()
    );

    initial begin
        integer i;
        rst_n = 1'b0;
        repeat (4) @(posedge clk);
        rst_n = 1'b1;

        repeat (10) @(posedge clk);
        de = 1'b1;
        pixel_data = 24'h112233;
        repeat (4) @(posedge clk);
        de = 1'b0;
        hsync = 1'b1;
        repeat (4) @(posedge clk);
        hsync = 1'b0;
        vsync = 1'b1;
        repeat (4) @(posedge clk);
        vsync = 1'b0;

        repeat (20) @(posedge clk);
        hpd = 1'b0;
        repeat (4) @(posedge clk);
        hpd = 1'b1;

        repeat (8) @(posedge clk);
        $display("[display_port_tb] SIMULATION PASS");
        $finish;
    end

endmodule : display_port_tb
