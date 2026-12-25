//---------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Author:       Kyle D. Gilsdorf
// Description:  Testbench top for coprocessor_1 UVM verification.
//---------------------------------------------------------------------------
`timescale 1ns/1ns
module coprocessor_1_tb
#(  //-------------------------------------------------------------------------
    // Parameter(s)
    //-------------------------------------------------------------------------
    parameter integer D = 32,           // Data width in bits
    parameter integer O = 5             // Address width in bits
);
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import coprocessor_1_hdl_pkg::*;
    import coprocessor_1_hvl_pkg::*;

    //-------------------------------------------------------------------------
    // Local TestBench Signals
    //-------------------------------------------------------------------------
    bit i_clk;

    //-------------------------------------------------------------------------
    // UVM Test Bench Components
    //-------------------------------------------------------------------------
    coprocessor_1_config    cp1_cfg;
    coprocessor_1_interface #(
        .D(D),
        .O(O)
    ) cp1_intf(.i_clk(i_clk));

    //-------------------------------------------------------------------------
    // Module Instantiation
    //-------------------------------------------------------------------------
    coprocessor_1
    #(  //-----------------------------------------//----------------------------
        // Parameters                              // Description(s)
        //-----------------------------------------//----------------------------
        .D              ( D                ),       // Data width in bits
        .O              ( O                ))       // Address width in bits
    u_dut
    (   //-----------------------------------------//----------------------------
        // Global Signals                          // Direction, Size
        //-----------------------------------------//----------------------------
        .i_clk            ( cp1_intf.i_clk             ), // [I][1]
        .i_rst_n           ( cp1_intf.i_rst_n            ), // [I][1]
        //-----------------------------------------//----------------------------
        // FPR interface                           //
        //-----------------------------------------//----------------------------
        .cp1_en         ( cp1_intf.cp1_en          ), // [I][1]
        .cp1_we         ( cp1_intf.cp1_we          ), // [I][1]
        .cp1_hi_we      ( 1'b0                     ), // [I][1] MFHC1/MTHC1 upper-half path unused in this TB
        .cp1_hi_read    ( 1'b0                     ), // [I][1] MFHC1 read-select unused in this TB
        .cp1_addr       ( cp1_intf.cp1_addr        ), // [I][O]
        .cp1_wdata      ( cp1_intf.cp1_wdata       ), // [I][D]
        .cp1_rdata      ( cp1_intf.cp1_rdata       ), // [O][D]
        .cp1_rd_move    ( 1'b0                     ), // [I][1] CMP_STAGE only
        .cp1_rd_addr    ( {O{1'b0}}                ), // [I][O]
        .cp1_rd_hi_read ( 1'b0                     ), // [I][1]
        .cp1_ex_read    ( 1'b0                     ), // [I][1]
        .cp1_ex_wr_status ( 1'b0                   ), // [I][1]
        .cp1_rd_wait    (                          ), // [O][1]
        .cp1_ready      ( cp1_intf.cp1_ready       ), // [O][1]
        .cp1_hold       ( cp1_intf.cp1_hold        ), // [O][1]
        .cp1_usable     ( cp1_intf.cp1_usable      ), // [O][1]
        //-----------------------------------------//----------------------------
        // Control-register interface              //
        //-----------------------------------------//----------------------------
        .cp1_ctrl_we    ( cp1_intf.cp1_ctrl_we     ), // [I][1]
        .cp1_ctrl_addr  ( cp1_intf.cp1_ctrl_addr   ), // [I][O]
        .cp1_ctrl_wdata ( cp1_intf.cp1_ctrl_wdata  ), // [I][D]
        .cp1_ctrl_rdata ( cp1_intf.cp1_ctrl_rdata  ), // [O][D]
        // FP arithmetic: not exercised by this bench (mips32_1_exception_tb and the core
        // benches cover it). Tied off so these inputs are not left floating at Z.
        .cp1_fp_en      ( 1'b0                     ), // [I][1]
        .cp1_fp_first   ( 1'b0                     ), // [I][1]
        .cp1_fp_op      ( 4'd0                     ), // [I][4]
        .cp1_fp_fs      ( {O{1'b0}}                ), // [I][O]
        .cp1_fp_ft      ( {O{1'b0}}                ), // [I][O]
        .cp1_fp_fd      ( {O{1'b0}}                ), // [I][O]
        .cp1_fp_cc      ( 3'd0                     ), // [I][3]
        .cp1_fp_cond    ( 4'd0                     ), // [I][4]
        .cp1_fcc        ( cp1_intf.cp1_fcc         ), // [O][8]
        .cp1_fr         ( 1'b1                     ), // [I][1] Status.FR: MTHC1/MFHC1 path unused here
        .cp1_fp_except  ( cp1_intf.cp1_fp_except   )); // [O][1]

    //-------------------------------------------------------------------------
    // Clock & Reset
    //-------------------------------------------------------------------------
    initial forever #5ns i_clk = ~i_clk;
    initial begin
        cp1_intf.i_rst_n = 1'b0;
        repeat(5) @(posedge i_clk);
        cp1_intf.i_rst_n = 1'b1;
    end

    //-------------------------------------------------------------------------
    // UVM Test Start
    //-------------------------------------------------------------------------
    initial begin
        $dumpfile("coprocessor_1.vcd");
        $dumpvars(0, coprocessor_1_tb);
        $dumpon;
        i_clk = 1'b0;
        cp1_cfg = new("cp1_cfg");
        uvm_config_db#(virtual coprocessor_1_interface)::set(uvm_root::get(), "*", "cp1_intf", cp1_intf);
        uvm_config_db#(coprocessor_1_config)::set(uvm_root::get(), "*", "cp1_cfg", cp1_cfg);
        run_test("coprocessor_1_test");

        #100ns;
        $finish();
    end

    final begin : UVM_FINAL_REPORT
        automatic uvm_report_server svr = uvm_report_server::get_server();
        automatic int unsigned n_err = svr.get_severity_count(UVM_ERROR);
        automatic int unsigned n_fat = svr.get_severity_count(UVM_FATAL);
        $display("[coprocessor_1_tb] UVM Summary: Errors=%0d  Fatals=%0d", n_err, n_fat);
        if (n_err + n_fat == 0)
            $display("[coprocessor_1_tb] SIMULATION PASS");
        else
            $display("[coprocessor_1_tb] SIMULATION FAIL — %0d error(s)", n_err + n_fat);
    end : UVM_FINAL_REPORT

endmodule : coprocessor_1_tb
