//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  Registers_tb
// Description:  UVM testbench top for MIPS32 Registers module.
//-----------------------------------------------------------------------------
`timescale 1ns/1ns
`include "uvm_macros.svh"

module Registers_tb;
    import uvm_pkg::*;
    import Registers_hvl_pkg::*;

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
    logic clk;
    logic rstn;

    initial begin
        clk = 1'b0;
        forever #5ns clk = ~clk; // 100 MHz
    end

    initial begin
        rstn = 1'b0;
        #20ns;
        rstn = 1'b1;
    end

    //-------------------------------------------------------------------------
    // Interface Instantiation
    //-------------------------------------------------------------------------
    Registers_Interface #(
        .D ( D ),
        .A ( A ),
        .I ( I ),
        .T ( T ),
        .R ( R ),
        .O ( O )
    ) reg_intf (
        .clk ( clk )
    );

    assign reg_intf.rstn = rstn;

    //-------------------------------------------------------------------------
    // DUT Instantiation
    //-------------------------------------------------------------------------
    Registers #(
        .D ( D ),
        .A ( A ),
        .I ( I ),
        .T ( T ),
        .R ( R ),
        .O ( O )
    ) DUT (
        // Global
        .clk                 ( clk                         ),
        .rstn                ( rstn                        ),
        // Pipeline Control
        .id_Stall            ( reg_intf.id_Stall            ),
        .id_Flush            ( reg_intf.id_Flush            ),
        .rd_Stall            ( reg_intf.rd_Stall            ),
        .rd_Flush            ( reg_intf.rd_Flush            ),
        // Decoded Instruction Inputs
        .id_Instruction      ( reg_intf.id_Instruction      ),
        .id_InstructionValid ( reg_intf.id_InstructionValid ),
        .id_a_adr            ( reg_intf.id_a_adr            ),
        .id_b_adr            ( reg_intf.id_b_adr            ),
        .id_c_adr            ( reg_intf.id_c_adr            ),
        .id_Immediate        ( reg_intf.id_Immediate        ),
        .id_ProgramCounter   ( reg_intf.id_ProgramCounter   ),
        .id_Zero             ( reg_intf.id_Zero             ),
        .id_Jump             ( reg_intf.id_Jump             ),
        .id_Target           ( reg_intf.id_Target           ),
        .id_Branch           ( reg_intf.id_Branch           ),
        // Decoded Instruction Outputs
        .rd_Instruction      ( reg_intf.rd_Instruction      ),
        .rd_InstructionValid ( reg_intf.rd_InstructionValid ),
        .rd_a_adr            ( reg_intf.rd_a_adr            ),
        .rd_b_adr            ( reg_intf.rd_b_adr            ),
        .rd_c_adr            ( reg_intf.rd_c_adr            ),
        .rd_Immediate        ( reg_intf.rd_Immediate        ),
        .rd_ProgramCounter   ( reg_intf.rd_ProgramCounter   ),
        .rd_Zero             ( reg_intf.rd_Zero             ),
        .rd_Jump             ( reg_intf.rd_Jump             ),
        .rd_Target           ( reg_intf.rd_Target           ),
        .rd_Branch           ( reg_intf.rd_Branch           ),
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
        .wb_l_val            ( reg_intf.wb_l_val            )
    );

    //-------------------------------------------------------------------------
    // UVM Configuration
    //-------------------------------------------------------------------------
    initial begin
        uvm_config_db #(virtual Registers_Interface #(D, A, I, T, R, O))::set(
            null, "uvm_test_top.reg_env.reg_agt.*", "reg_intf", reg_intf
        );
        run_test("Registers_Test");
    end

endmodule : Registers_tb
