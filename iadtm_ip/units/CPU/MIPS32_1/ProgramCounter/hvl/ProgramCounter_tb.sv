//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description:  Testbench top for ProgramCounter UVM verification.
//-----------------------------------------------------------------------------
`timescale 1ns / 1ps
module ProgramCounter_tb
#(  //-------------------------------------------------------------------------
    // Parameter(s)
    //-------------------------------------------------------------------------
    parameter integer A  = 32               // Address width in bits
);
    import uvm_pkg::*;
    import MIPS32_1_hdl_pkg::*;
    import ProgramCounter_hvl_pkg::*;

    //-------------------------------------------------------------------------
    // Local TestBench Signals
    //-------------------------------------------------------------------------
    bit clk = 1'b1;

    //-------------------------------------------------------------------------
    // UVM Test Bench Components
    //-------------------------------------------------------------------------
    ProgramCounter_Config    pc_cfg;
    ProgramCounter_Interface #(
        .A(A)
    ) pc_intf(clk);

    //-------------------------------------------------------------------------
    // Module Instantiation
    //-------------------------------------------------------------------------
    ProgramCounter
    #(  //-----------------------------------------//----------------------------
        // Parameters                              // Description(s)
        //-----------------------------------------//----------------------------
        .A              ( A                ))      // Address width in bits
    u_ProgramCounter                               //----------------------------
    (   //-----------------------------------------//----------------------------
        // Global Signals                          // Direction, Size
        //-----------------------------------------//----------------------------
        .clk            ( pc_intf.clk              ), // [I][1]
        .rstn           ( pc_intf.rstn             ), // [I][1]
        //-----------------------------------------//----------------------------
        // Control Signals                         //
        //-----------------------------------------//----------------------------
        .Instruction    ( pc_intf.Instruction      ), // [I][A]
        .Zero           ( pc_intf.Zero             ), // [I][1]
        .Jump           ( pc_intf.Jump             ), // [I][1]
        .Branch         ( pc_intf.Branch           ), // [I][1]
        .JumpTarget     ( pc_intf.JumpTarget       ), // [I][A]
        //-----------------------------------------//----------------------------
        // Outputs                                 //
        //-----------------------------------------//----------------------------
        .ProgramCounter ( pc_intf.ProgramCounter   ));// [O][A]

    //-------------------------------------------------------------------------
    // Clock & Reset
    //-------------------------------------------------------------------------
    initial forever #5ns clk <= ~clk;
    initial begin
        pc_intf.rstn = 1'b0;
        #10ns;
        pc_intf.rstn = 1'b1;
    end

    //-------------------------------------------------------------------------
    // UVM Test Start
    //-------------------------------------------------------------------------
    initial begin
        // VCD Dumping
        $dumpfile("ProgramCounter.vcd");
        $dumpvars(0, ProgramCounter_tb);
        $dumpon;
        // Initial Signals
        clk = 1'b1;
        // Create UVM Components
        pc_cfg = new("pc_cfg");
        uvm_config_db#(virtual ProgramCounter_Interface)::set(uvm_root::get(), "*", "pc_intf", pc_intf);
        uvm_config_db#(ProgramCounter_Config)::set(uvm_root::get(), "*", "pc_cfg", pc_cfg);
        // Start the test
        run_test("ProgramCounter_Test");

        #100ns;
        $finish();
    end

endmodule : ProgramCounter_tb
