//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description:  Testbench top for InstructionDecoder UVM verification.
//-----------------------------------------------------------------------------
`timescale 1ns / 1ps
module InstructionDecoder_tb
#(  //-------------------------------------------------------------------------
    // Parameter(s)
    //-------------------------------------------------------------------------
    parameter integer D  = 32,              // Data path width in bits
    parameter integer A  = 32,              // Address width in bits
    parameter integer I  = 16,              // Immediate field width in bits
    parameter integer T  = 26,              // Target field width in bits
    parameter integer R  = 32,              // Number of GPR Registers
    parameter integer O  = $clog2(R),       // GPR Address width in bits
    parameter integer Op = 6,               // OpCode width in bits
    parameter integer Fu = 6                // Function code width in bits
);
    import uvm_pkg::*;
    import MIPS32_1_hdl_pkg::*;
    import InstructionDecoder_hvl_pkg::*;

    //-------------------------------------------------------------------------
    // Local TestBench Signals
    //-------------------------------------------------------------------------
    bit clk = 1'b1;

    //-------------------------------------------------------------------------
    // UVM Test Bench Components
    //-------------------------------------------------------------------------
    InstructionDecoder_Config    idec_cfg;
    InstructionDecoder_Interface #(
        .D(D), .A(A), .I(I), .T(T), .R(R), .O(O)
    ) idec_intf(clk);

    //-------------------------------------------------------------------------
    // Module Instantiation
    //-------------------------------------------------------------------------
    InstructionDecoder
    #(  //-----------------------------------------//----------------------------
        // Parameters                              // Description(s)
        //-----------------------------------------//----------------------------
        .D              ( D                ),      // Data path width in bits
        .A              ( A                ),      // Address width in bits
        .I              ( I                ),      // Immediate field width
        .T              ( T                ),      // Target field width
        .R              ( R                ),      // Number of GPR Registers
        .O              ( O                ),      // GPR Address width
        .Op             ( Op               ),      // OpCode width
        .Fu             ( Fu               ))      // Function code width
    u_InstructionDecoder                           //----------------------------
    (   //-----------------------------------------//----------------------------
        // Global Signals                          // Direction, Size
        //-----------------------------------------//----------------------------
        .clk                ( idec_intf.clk                ), // [I][1]
        .rstn               ( idec_intf.rstn               ), // [I][1]
        //-----------------------------------------//----------------------------
        // Pipeline Control                        //
        //-----------------------------------------//----------------------------
        .rd_Stall           ( idec_intf.rd_Stall           ), // [I][1]
        .rd_Flush           ( idec_intf.rd_Flush           ), // [I][1]
        //-----------------------------------------//----------------------------
        // IF Stage Inputs                         //
        //-----------------------------------------//----------------------------
        .if_Instruction     ( idec_intf.if_Instruction     ), // [I][D]
        .if_InstructionValid( idec_intf.if_InstructionValid ), // [I][1]
        .if_ProgramCounter  ( idec_intf.if_ProgramCounter  ), // [I][A]
        //-----------------------------------------//----------------------------
        // IF Stage Outputs (passthrough)          //
        //-----------------------------------------//----------------------------
        .if_Stall           ( idec_intf.if_Stall           ), // [O][1]
        .if_Flush           ( idec_intf.if_Flush           ), // [O][1]
        //-----------------------------------------//----------------------------
        // ID Stage Outputs                        //
        //-----------------------------------------//----------------------------
        .id_Instruction     ( idec_intf.id_Instruction     ), // [O][D]
        .id_InstructionValid( idec_intf.id_InstructionValid ), // [O][1]
        .id_a_adr           ( idec_intf.id_a_adr           ), // [O][O]
        .id_b_adr           ( idec_intf.id_b_adr           ), // [O][O]
        .id_c_adr           ( idec_intf.id_c_adr           ), // [O][O]
        .id_Immediate       ( idec_intf.id_Immediate       ), // [O][I]
        .id_ProgramCounter  ( idec_intf.id_ProgramCounter  ), // [O][A]
        .id_Zero            ( idec_intf.id_Zero            ), // [O][1]
        .id_Jump            ( idec_intf.id_Jump            ), // [O][1]
        .id_Target          ( idec_intf.id_Target          ), // [O][T]
        .id_Branch          ( idec_intf.id_Branch          ));// [O][1]

    //-------------------------------------------------------------------------
    // Clock & Reset
    //-------------------------------------------------------------------------
    initial forever #5ns clk <= ~clk;
    initial begin
        idec_intf.rstn = 1'b0;
        #10ns;
        idec_intf.rstn = 1'b1;
    end

    //-------------------------------------------------------------------------
    // UVM Test Start
    //-------------------------------------------------------------------------
    initial begin
        // VCD Dumping
        $dumpfile("InstructionDecoder.vcd");
        $dumpvars(0, InstructionDecoder_tb);
        $dumpon;
        // Initial Signals
        clk = 1'b1;
        // Create UVM Components
        idec_cfg = new("idec_cfg");
        uvm_config_db#(virtual InstructionDecoder_Interface)::set(uvm_root::get(), "*", "idec_intf", idec_intf);
        uvm_config_db#(InstructionDecoder_Config)::set(uvm_root::get(), "*", "idec_cfg", idec_cfg);
        // Start the test
        run_test("InstructionDecoder_Test");

        #100ns;
        $finish();
    end

endmodule : InstructionDecoder_tb
