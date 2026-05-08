//---------------------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital To Me (IADTM)
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        display_port_tb.sv
// Module:      display_port_tb
// Description: Dual-top UVM testbench for the DisplayPort transmitter.
//              Instantiates the DUT at 1080p/60Hz (148.5 MHz pixel clock) with
//              a 4-lane HBR (2.7 Gbps) main link configuration.
//              The display_port_hvl_pkg is a skeleton pending full UVM agent
//              implementation; run_test() is wired up for future use.
//---------------------------------------------------------------------------------------
`timescale 1ns / 1ps
module display_port_tb;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import display_port_hvl_pkg::*;

    //-------------------------------------------------------------------------
    // Parameters
    //-------------------------------------------------------------------------
    parameter int NLANES        = 4;
    parameter int LINK_BW       = 2;            // HBR = 2.7 Gbps
    parameter int PIXEL_CLK_KHZ = 148_500;
    parameter int H_ACTIVE      = 1920;
    parameter int V_ACTIVE      = 1080;

    //-------------------------------------------------------------------------
    // Clock and reset
    //   148.5 MHz pixel / link clock ~ period 6.7 ns (rounded to 7 ns)
    //-------------------------------------------------------------------------
    bit clk  = 1'b0;
    bit rstn = 1'b0;

    always #3 clk = ~clk;

    //-------------------------------------------------------------------------
    // Pixel stimulus wires
    //-------------------------------------------------------------------------
    logic [23:0] pixel_data = '0;
    logic        hsync      = '0;
    logic        vsync      = '0;
    logic        de         = '0;

    //-------------------------------------------------------------------------
    // DUT
    //-------------------------------------------------------------------------
    display_port #(
        .NLANES       (NLANES),
        .LINK_BW      (LINK_BW),
        .PIXEL_CLK_KHZ(PIXEL_CLK_KHZ),
        .H_ACTIVE     (H_ACTIVE),
        .V_ACTIVE     (V_ACTIVE)
    ) u_display_port (
        .clk         (clk),
        .rstn        (rstn),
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
        .hpd         (1'b1)
    );

    //-------------------------------------------------------------------------
    // Reset and UVM entry
    //-------------------------------------------------------------------------
    initial begin : RESET_AND_RUN
        rstn = 1'b0;
        repeat (4) @(posedge clk);
        rstn = 1'b1;
        run_test();
    end : RESET_AND_RUN

    final begin : UVM_FINAL_REPORT
        uvm_report_server svr = uvm_report_server::get_server();
        int unsigned n_err = svr.get_severity_count(UVM_ERROR);
        int unsigned n_fat = svr.get_severity_count(UVM_FATAL);
        $display("[display_port_tb] UVM Summary: Errors=%0d  Fatals=%0d", n_err, n_fat);
        if (n_err + n_fat == 0)
            $display("[display_port_tb] SIMULATION PASS");
        else
            $display("[display_port_tb] SIMULATION FAIL — %0d error(s)", n_err + n_fat);
    end : UVM_FINAL_REPORT

endmodule : display_port_tb
