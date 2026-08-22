//---------------------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital To Me (IADTM)
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        hdmi_tb.sv
// Module:      hdmi_tb
// Description: Dual-top UVM testbench for the hdmi TMDS transmitter.
//              Instantiates the DUT with 640x480 timing and provides
//              a pixel clock (25 MHz) and a 5x serialisation clock (125 MHz).
//              UVM test stimulus drives the RGB pixel interface.
//---------------------------------------------------------------------------------------
`timescale 1ns / 1ps
module hdmi_tb;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import hdmi_hvl_pkg::*;

    //-------------------------------------------------------------------------
    // Parameters (640x480 @ 60 Hz defaults)
    //-------------------------------------------------------------------------
    parameter int H_ACTIVE = 640;
    parameter int H_FP     = 16;
    parameter int H_SYNC   = 96;
    parameter int H_BP     = 48;
    parameter int V_ACTIVE = 480;
    parameter int V_FP     = 10;
    parameter int V_SYNC   = 2;
    parameter int V_BP     = 33;

    //-------------------------------------------------------------------------
    // Clocks and reset
    //   clk_pixel : 25.175 MHz ~ period 39.7 ns (rounded to 40 ns)
    //   clk_5x    : 5 × pixel clock ~ period 8 ns
    //-------------------------------------------------------------------------
    bit clk_pixel = 1'b0;
    bit clk_5x    = 1'b0;
    bit rst_n      = 1'b0;

    always #20 clk_pixel = ~clk_pixel;
    always #4  clk_5x    = ~clk_5x;

    //-------------------------------------------------------------------------
    // Pixel stimulus wires (driven by UVM)
    //-------------------------------------------------------------------------
    logic [7:0] red_i   = '0;
    logic [7:0] green_i = '0;
    logic [7:0] blue_i  = '0;

    //-------------------------------------------------------------------------
    // DUT
    //-------------------------------------------------------------------------
    hdmi #(
        .H_ACTIVE(H_ACTIVE), .H_FP(H_FP), .H_SYNC(H_SYNC), .H_BP(H_BP),
        .V_ACTIVE(V_ACTIVE), .V_FP(V_FP), .V_SYNC(V_SYNC), .V_BP(V_BP)
    ) u_hdmi (
        .clk_pixel  (clk_pixel),
        .clk_5x     (clk_5x),
        .rst_n       (rst_n),
        .red_i      (red_i),
        .green_i    (green_i),
        .blue_i     (blue_i),
        .tmds_clk_p (),
        .tmds_clk_n (),
        .tmds_data_p(),
        .tmds_data_n()
    );

    //-------------------------------------------------------------------------
    // Reset and UVM entry
    //-------------------------------------------------------------------------
    initial begin : RESET_AND_RUN
        rst_n = 1'b0;
        repeat (4) @(posedge clk_pixel);
        rst_n = 1'b1;
        run_test();
    end : RESET_AND_RUN

    final begin : UVM_FINAL_REPORT
        uvm_report_server svr = uvm_report_server::get_server();
        int unsigned n_err = svr.get_severity_count(UVM_ERROR);
        int unsigned n_fat = svr.get_severity_count(UVM_FATAL);
        $display("[hdmi_tb] UVM Summary: Errors=%0d  Fatals=%0d", n_err, n_fat);
        if (n_err + n_fat == 0)
            $display("[hdmi_tb] SIMULATION PASS");
        else
            $display("[hdmi_tb] SIMULATION FAIL — %0d error(s)", n_err + n_fat);
    end : UVM_FINAL_REPORT

endmodule : hdmi_tb
