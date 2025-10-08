//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
`timescale 1ns / 1ps
module ALU_tb
#(  //-------------------------------------------------------------------------
    // Parameter(s)
    //-------------------------------------------------------------------------
    parameter integer N     = 32,
    parameter integer O     = $clog2(N)
);
    import uvm_pkg::*;
    import MIPS32_1_hdl_pkg::*;
    import ALU_hvl_pkg::*;

    //------------------------------------------------------------------------------------
    // Type Definitions
    //------------------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------
    localparam MAX_DELAY=150;
    localparam T = 32;              // Number of random test cases

    //-------------------------------------------------------------------------
    // Local TestBench Signals
    //-------------------------------------------------------------------------
    bit clk  = 1'b1;
    // reg         ADD;
    reg [N-1:0] a_exp;
    reg [N-1:0] b_exp;
    reg [N-1:0] c_exp;
    reg         o_exp;
    reg         z_exp;

    //-----------------------------------------------------------------------------------
    // Module Instantiation
    //-----------------------------------------------------------------------------------
    ALU
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Description(s)
        //-----------------------------------------//------------------------------------
        .N              ( N           )) // Data path bit-width
    u_ALU                                          //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Direction, Size & Description(s) 
        //-----------------------------------------//------------------------------------
        .clk            ( alu_intf.clk), // [I][1] Core Clock
        .rstn           ( alu_intf.rstn), // [I][1] Asynchronous Reset, Synchronous Set (Active-Low)
        //-----------------------------------------//------------------------------------
        // Register data                           // Direction, Size & Description(s) 
        //-----------------------------------------//------------------------------------
        .Instruction   ( alu_intf.Instruction), // [I][N] Instruction
        .ProgramCounter( alu_intf.ProgramCounter), // [I][N] Program Counter
        .GPR_a         ( alu_intf.GPR_a), // [I][N] GPR a register read data.
        .GPR_b         ( alu_intf.GPR_b), // [I][N] GPR b register read data.
        .GPR_c         ( alu_intf.GPR_c), // [I][N] GPR c register read data.
        .SPR_h         ( alu_intf.SPR_h), // [I][N] SPR h register read data.
        .SPR_l         ( alu_intf.SPR_l), // [I][N] SPR l register read data.
        //-----------------------------------------//---------------------------------------
        //                                         // Direction, Size & Description(s) 
        //-----------------------------------------//---------------------------------------
        .GPR_a_dat     ( alu_intf.GPR_a_dat), // [O][N] GPR a register write back data.
        .GPR_a_val     ( alu_intf.GPR_a_val), // [O][1] GPR a register write back enable.
        .GPR_b_dat     ( alu_intf.GPR_b_dat), // [O][N] GPR b register write back data.
        .GPR_b_val     ( alu_intf.GPR_b_val), // [O][1] GPR b register write back enable.
        .GPR_c_dat     ( alu_intf.GPR_c_dat), // [O][N] GPR c register write back data.
        .GPR_c_val     ( alu_intf.GPR_c_val), // [O][1] GPR c register write back enable.
        .SPR_h_dat     ( alu_intf.SPR_h_dat), // [O][N] SPR h register write back data.
        .SPR_h_val     ( alu_intf.SPR_h_val), // [O][1] SPR h register write back enable.
        .SPR_l_dat     ( alu_intf.SPR_l_dat), // [O][N] SPR l register write back data
        .SPR_l_val     ( alu_intf.SPR_l_val), // [O][1] SPR l register write back enable
        .SPR_o_val     ( alu_intf.SPR_o_val), // [O][1] SPR OverFlow flag 
        .SPR_z_val     ( alu_intf.SPR_z_val));// [O][1] SPR Zero flag

    //-----------------------------------------------------------------------------------
    // UVM Test Bench Components
    //-----------------------------------------------------------------------------------
    ALU_Config    alu_cfg;                  // The ALU Confgiuration Object.
    ALU_Interface alu_intf(clk);            // Interface to connect DUT to UVM test

    //-----------------------------------------------------------------------------------
    // UVM Test Start
    //-----------------------------------------------------------------------------------
    initial forever  #5ns clk <= ~clk;
    initial begin
        // Reset the ALU
        alu_intf.rstn = 1'b0;
        #10ns;
        alu_intf.rstn = 1'b1;
    end

    initial begin
        // VCD Dumping                      //-------------------------------------------
        $dumpfile("ALU.vcd");               // VCD file name
        $dumpvars(0, ALU_tb);               // Dump all variables in Add_tb
        $dumpon;                            // Turn on dumping
        // Initial Signals                  //-------------------------------------------
        clk = 1'b1;                         // Initialize clock
        // Create UVM Components            //
        alu_cfg = new ("alu_cfg");          // Create the configuration object
        uvm_config_db#(virtual ALU_Interface)::set(uvm_root::get( ), "*", "alu_intf", alu_intf );
        uvm_config_db#(ALU_Config)::set(uvm_root::get( ), "*", "alu_cfg", alu_cfg );
        // Start the test                   //-------------------------------------------
        run_test("ALU_Test");               // Start the ALU test

        // // ADD Tests
        // `include "ADD_tests.svh"

        #100ns;
        $finish();
    end
    // assign ADD   = (alu_intf.Instruction[`OP_LOC] == SPECIAL_OP)  & (alu_intf.Instruction[`FUNC_LOC] == ADD_FUNC);
    // assign ADDI  = (alu_intf.Instruction[`OP_LOC] == ADDI_OP);
    // assign ADDIU = (alu_intf.Instruction[`OP_LOC] == ADDIU_OP);
    // assign ADDU  = (alu_intf.Instruction[`OP_LOC] == SPECIAL_OP)  & (alu_intf.Instruction[`FUNC_LOC] == ADDU_FUNC);
    // assign AND   = (alu_intf.Instruction[`OP_LOC] == SPECIAL_OP)  & (alu_intf.Instruction[`FUNC_LOC] == AND_FUNC);
    // assign ANDI  = (alu_intf.Instruction[`OP_LOC] == ANDI_OP);
    
    // assign CLO   = (alu_intf.Instruction[`OP_LOC] == SPECIAL2_OP) & (alu_intf.Instruction[`FUNC_LOC] == CLO_FUNC);
    // assign CLZ   = (alu_intf.Instruction[`OP_LOC] == SPECIAL2_OP) & (alu_intf.Instruction[`FUNC_LOC] == CLZ_FUNC);
    // assign NOR   = (alu_intf.Instruction[`OP_LOC] == SPECIAL_OP)  & (alu_intf.Instruction[`FUNC_LOC] == NOR_FUNC);
    // assign OR    = (alu_intf.Instruction[`OP_LOC] == SPECIAL_OP)  & (alu_intf.Instruction[`FUNC_LOC] == OR_FUNC);
    // assign ORI   = (alu_intf.Instruction[`OP_LOC] == ORI_OP);
    // assign SLT   = (alu_intf.Instruction[`OP_LOC] == SLT_OP)      & (alu_intf.Instruction[`FUNC_LOC] == SLT_FUNC);
    // assign SLTI  = (alu_intf.Instruction[`OP_LOC] == SLTI_OP);
    // assign SLTIU = (alu_intf.Instruction[`OP_LOC] == SLTIU_OP);
    // assign SLTU  = (alu_intf.Instruction[`OP_LOC] == SLTU_OP)     & (alu_intf.Instruction[`FUNC_LOC] == SLTU_FUNC);
    // assign SUB   = (alu_intf.Instruction[`OP_LOC] == SPECIAL_OP)  & (alu_intf.Instruction[`FUNC_LOC] == SUB_FUNC);
    // assign SUBU  = (alu_intf.Instruction[`OP_LOC] == SPECIAL_OP)  & (alu_intf.Instruction[`FUNC_LOC] == SUBU_FUNC);
    // assign XOR   = (alu_intf.Instruction[`OP_LOC] == SPECIAL_OP)  & (alu_intf.Instruction[`FUNC_LOC] == XOR_FUNC);
    // assign XORI  = (alu_intf.Instruction[`OP_LOC] == XORI_OP);

endmodule : ALU_tb
