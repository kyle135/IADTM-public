//-----------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Author:       Kyle D. Gilsdorf
// Module Name:  registers_tb
// Description:  UVM testbench top for MIPS32 registers module.
//-----------------------------------------------------------------------------
`timescale 1ns/1ns
`include "uvm_macros.svh"

module registers_tb;
    import uvm_pkg::*;
    import registers_hvl_pkg::*;

    //-------------------------------------------------------------------------
    // Parameters
    //-------------------------------------------------------------------------
    localparam integer D = 32;
    localparam integer A = 32;
    localparam integer I = 16;
    localparam integer T = 26;
    localparam integer R = 32;
    localparam integer O = $clog2(R);

    //-------------------------------------------------------------------------
    // Clock & Reset
    //-------------------------------------------------------------------------
    logic i_clk;
    logic i_rst_n;

    initial begin
        i_clk = 1'b0;
        forever #5ns i_clk = ~i_clk; // 100 MHz
    end

    initial begin
        i_rst_n = 1'b0;
        #20ns;
        i_rst_n = 1'b1;
    end

    //-------------------------------------------------------------------------
    // Interface Instantiation
    //-------------------------------------------------------------------------
    registers_interface #(
        .D ( D ),
        .A ( A ),
        .I ( I ),
        .T ( T ),
        .R ( R ),
        .O ( O )
    ) reg_intf (
        .i_clk ( i_clk )
    );

    assign reg_intf.i_rst_n = i_rst_n;

    //-------------------------------------------------------------------------
    // DUT Instantiation
    //-------------------------------------------------------------------------
    registers #(
        .D ( D ),
        .A ( A ),
        .I ( I ),
        .T ( T ),
        .R ( R ),
        .O ( O )
    ) DUT (
        // Global
        .i_clk                 ( i_clk                         ),
        .i_rst_n                ( i_rst_n                        ),
        // Pipeline Control
        .id_stall            ( reg_intf.id_stall            ),
        .id_flush            ( reg_intf.id_flush            ),
        .rd_stall            ( reg_intf.rd_stall            ),
        .rd_flush            ( reg_intf.rd_flush            ),
        // Decoded instruction Inputs
        .id_instruction      ( reg_intf.id_instruction      ),
        .id_instruction_valid ( reg_intf.id_instruction_valid ),
        .id_a_adr            ( reg_intf.id_a_adr            ),
        .id_b_adr            ( reg_intf.id_b_adr            ),
        .id_c_adr            ( reg_intf.id_c_adr            ),
        .id_immediate        ( reg_intf.id_immediate        ),
        .id_program_counter   ( reg_intf.id_program_counter   ),
        .id_zero             ( reg_intf.id_zero             ),
        .id_jump             ( reg_intf.id_jump             ),
        .id_target           ( reg_intf.id_target           ),
        .id_branch           ( reg_intf.id_branch           ),
        // Decoded instruction Outputs
        .rd_instruction      ( reg_intf.rd_instruction      ),
        .rd_instruction_valid ( reg_intf.rd_instruction_valid ),
        .rd_a_adr            ( reg_intf.rd_a_adr            ),
        .rd_b_adr            ( reg_intf.rd_b_adr            ),
        .rd_c_adr            ( reg_intf.rd_c_adr            ),
        .rd_immediate        ( reg_intf.rd_immediate        ),
        .rd_program_counter   ( reg_intf.rd_program_counter   ),
        .rd_zero             ( reg_intf.rd_zero             ),
        .rd_jump             ( reg_intf.rd_jump             ),
        .rd_target           ( reg_intf.rd_target           ),
        .rd_branch           ( reg_intf.rd_branch           ),
        // Register Read Outputs
        .rd_a_dat            ( reg_intf.rd_a_dat            ),
        .rd_b_dat            ( reg_intf.rd_b_dat            ),
        .rd_c_dat            ( reg_intf.rd_c_dat            ),
        .rd_h_dat            ( reg_intf.rd_h_dat            ),
        .rd_l_dat            ( reg_intf.rd_l_dat            ),
        // Write-Back
        .wb_c_adr            ( reg_intf.wb_c_adr            ),
        .wb_c_dat            ( reg_intf.wb_c_dat            ),
        .wb_c_val            ( reg_intf.wb_c_val            ),
        .wb_c_sel            ( reg_intf.wb_c_sel            ),
        .wb_h_dat            ( reg_intf.wb_h_dat            ),
        .wb_h_val            ( reg_intf.wb_h_val            ),
        .wb_l_dat            ( reg_intf.wb_l_dat            ),
        .wb_l_val            ( reg_intf.wb_l_val            ),
        .rd_set              ( 2'd0                         ), // one set: SETS = 1
        .wb_c_set            ( 2'd0                         ),
        .ss_set              ( 2'd0                         ),
        .ss_adr              ( 5'd0                         ),
        .ss_dat              (                              ),
        .sl_byp_v            ( 1'b0                         ), // no load slot
        .sl_byp_adr          ( '0                           ),
        .sl_byp_dat          ( '0                           )
    );

    //-------------------------------------------------------------------------
    // UVM Configuration
    //-------------------------------------------------------------------------
    registers_config reg_cfg;               // Read by the test and the driver

    initial begin
        reg_cfg = new("reg_cfg");
        uvm_config_db #(registers_config)::set(null, "*", "reg_cfg", reg_cfg);
        uvm_config_db #(virtual registers_interface #(D, A, I, T, R, O))::set(
            null, "uvm_test_top.reg_env.reg_agt.*", "reg_intf", reg_intf
        );
        run_test("registers_test");
    end

    final begin : UVM_FINAL_REPORT
        automatic uvm_report_server svr = uvm_report_server::get_server();
        automatic int unsigned n_err = svr.get_severity_count(UVM_ERROR);
        automatic int unsigned n_fat = svr.get_severity_count(UVM_FATAL);
        $display("[registers_tb] UVM Summary: Errors=%0d  Fatals=%0d", n_err, n_fat);
        if (n_err + n_fat == 0)
            $display("[registers_tb] SIMULATION PASS");
        else
            $display("[registers_tb] SIMULATION FAIL — %0d error(s)", n_err + n_fat);
    end : UVM_FINAL_REPORT

endmodule : registers_tb
