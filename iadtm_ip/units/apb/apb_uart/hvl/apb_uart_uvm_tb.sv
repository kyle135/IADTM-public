// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  APB UART UVM testbench top
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module apb_uart_uvm_tb;

    import uvm_pkg::*;
    `include "uvm_macros.svh"

    import apb_hdl_pkg::*;
    import apb_uart_hvl_pkg::*;

    localparam int D = 32;
    localparam int A = 8;
    localparam int O = 1;

    logic clk = 1'b0;

    apb_uart_interface #(
        .D(D),
        .A(A),
        .O(O)
    ) uart_if (
        .clk(clk)
    );

    apb_uart #(
        .CLK_FREQ(1_000_000),
        .D(D),
        .A(A),
        .O(O),
        .I(0)
    ) dut (
        .i_pclk   ( clk             ),
        .i_presetn( uart_if.presetn ),
        .i_paddr  ( uart_if.paddr   ),
        .i_pprot  ( uart_if.pprot   ),
        .i_pselx  ( uart_if.pselx   ),
        .i_penable( uart_if.penable ),
        .i_pwrite ( uart_if.pwrite  ),
        .i_pwdata ( uart_if.pwdata  ),
        .i_pstrb  ( uart_if.pstrb   ),
        .o_pready ( uart_if.pready  ),
        .o_prdata ( uart_if.prdata  ),
        .o_pslverr( uart_if.pslverr ),
        .o_txd    ( uart_if.txd     ),
        .i_rxd    ( uart_if.rxd     )
    );

    initial forever #5ns clk <= ~clk;

    initial begin
        uart_if.apb_idle();
        uart_if.rxd = 1'b1;
        uart_if.presetn = 1'b0;
        uvm_config_db #(apb_uart_vif_t)::set(null, "uvm_test_top.env.agent.*", "apb_uart_vif", uart_if);
        run_test("apb_uart_test");
    end

    initial begin
        #2_000_000;
        `uvm_fatal("TIMEOUT", "APB UART UVM smoke timed out")
    end

endmodule : apb_uart_uvm_tb
`default_nettype wire