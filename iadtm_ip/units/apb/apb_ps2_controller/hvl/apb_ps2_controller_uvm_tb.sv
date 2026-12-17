// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  APB PS/2 controller UVM testbench top
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module apb_ps2_controller_uvm_tb;

    import uvm_pkg::*;
    `include "uvm_macros.svh"

    import apb_hdl_pkg::*;
    import apb_ps2_controller_hvl_pkg::*;

    localparam int D = 32;
    localparam int A = 8;
    localparam int O = 1;

    logic clk = 1'b0;

    apb_ps2_controller_interface #(
        .D(D),
        .A(A),
        .O(O)
    ) ps2_if (
        .clk(clk)
    );

    apb_ps2_controller #(
        .D(D),
        .A(A),
        .O(O),
        .I(0)
    ) dut (
        .i_pclk    ( clk             ),
        .i_presetn ( ps2_if.presetn  ),
        .i_paddr   ( ps2_if.paddr    ),
        .i_pprot   ( ps2_if.pprot    ),
        .i_pselx   ( ps2_if.pselx    ),
        .i_penable ( ps2_if.penable  ),
        .i_pwrite  ( ps2_if.pwrite   ),
        .i_pwdata  ( ps2_if.pwdata   ),
        .i_pstrb   ( ps2_if.pstrb    ),
        .o_pready  ( ps2_if.pready   ),
        .o_prdata  ( ps2_if.prdata   ),
        .o_pslverr ( ps2_if.pslverr  ),
        .i_ps2_clk ( ps2_if.ps2_clk  ),
        .i_ps2_data( ps2_if.ps2_data ),
        .o_irq     ( ps2_if.irq      )
    );

    initial forever #5ns clk <= ~clk;

    initial begin
        ps2_if.apb_idle();
        ps2_if.ps2_idle();
        ps2_if.presetn = 1'b0;
        uvm_config_db #(apb_ps2_vif_t)::set(null, "uvm_test_top.env.agent.*", "apb_ps2_vif", ps2_if);
        run_test("apb_ps2_controller_test");
    end

    initial begin
        #2_000_000;
        `uvm_fatal("TIMEOUT", "APB PS/2 UVM smoke timed out")
    end

endmodule : apb_ps2_controller_uvm_tb
`default_nettype wire