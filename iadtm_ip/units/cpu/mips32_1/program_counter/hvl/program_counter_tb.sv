//-----------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description:  Testbench top for program_counter UVM verification.
//-----------------------------------------------------------------------------
`timescale 1ns / 1ps
module program_counter_tb
#(  //-------------------------------------------------------------------------
    // Parameter(s)
    //-------------------------------------------------------------------------
    parameter integer A  = 32               // Address width in bits
);
    import uvm_pkg::*;
    import mips32_1_hdl_pkg::*;
    import program_counter_hvl_pkg::*;

    //-------------------------------------------------------------------------
    // Local TestBench Signals
    //-------------------------------------------------------------------------
    bit i_clk = 1'b1;

    //-------------------------------------------------------------------------
    // UVM Test Bench Components
    //-------------------------------------------------------------------------
    program_counter_config    pc_cfg;
    program_counter_interface #(
        .A(A)
    ) pc_intf(i_clk);

    //-------------------------------------------------------------------------
    // Module Instantiation
    //-------------------------------------------------------------------------
    program_counter
    #(  //-----------------------------------------//----------------------------
        // Parameters                              // Description(s)
        //-----------------------------------------//----------------------------
        .A              ( A                ))      // Address width in bits
    u_program_counter                               //----------------------------
    (   //-----------------------------------------//----------------------------
        // Global Signals                          // Direction, Size
        //-----------------------------------------//----------------------------
        .i_clk            ( pc_intf.i_clk              ), // [I][1]
        .i_rst_n           ( pc_intf.i_rst_n             ), // [I][1]
        //-----------------------------------------//----------------------------
        // Control Signals                         //
        //-----------------------------------------//----------------------------
        .instruction      ( pc_intf.instruction      ), // [I][A]
        .branch_pc        ( pc_intf.branch_pc        ), // [I][A]
        .jump             ( pc_intf.jump             ), // [I][1]
        .redirect_fire    ( pc_intf.redirect_fire    ), // [I][1]
        .redirect_target  ( pc_intf.redirect_target  ), // [I][A]
        .jump_target      ( pc_intf.jump_target      ), // [I][A]
        .stall            ( pc_intf.stall            ), // [I][1]
        .half_step        ( 1'b0                     ), // [I][1] MIPS32 only here
        .exception_taken  ( pc_intf.exception_taken  ), // [I][1]
        .exception_vector ( pc_intf.exception_vector ), // [I][A]
        //-----------------------------------------//----------------------------
        // Outputs                                 //
        //-----------------------------------------//----------------------------
        .branch_target    ( pc_intf.branch_target    ), // [O][A]
        .program_counter  ( pc_intf.program_counter  ));// [O][A]

    //-------------------------------------------------------------------------
    // Clock & Reset
    //-------------------------------------------------------------------------
    initial forever #5ns i_clk <= ~i_clk;
    initial begin
        // Defined inputs from the start (a stall, so the PC holds until the driver runs),
        // and reset released between clock edges.
        pc_intf.instruction      = '0;
        pc_intf.branch_pc        = '0;
        pc_intf.jump             = 1'b0;
        pc_intf.redirect_fire    = 1'b0;
        pc_intf.redirect_target  = '0;
        pc_intf.jump_target      = '0;
        pc_intf.stall            = 1'b1;
        pc_intf.exception_taken  = 1'b0;
        pc_intf.exception_vector = '0;
        pc_intf.i_rst_n          = 1'b0;
        #13ns;
        pc_intf.i_rst_n          = 1'b1;
    end

    //-------------------------------------------------------------------------
    // UVM Test Start
    //-------------------------------------------------------------------------
    initial begin
        // VCD Dumping
        $dumpfile("program_counter.vcd");
        $dumpvars(0, program_counter_tb);
        $dumpon;
        // Initial Signals
        i_clk = 1'b1;
        // Create UVM Components
        pc_cfg = new("pc_cfg");
        uvm_config_db#(virtual program_counter_interface)::set(uvm_root::get(), "*", "pc_intf", pc_intf);
        uvm_config_db#(program_counter_config)::set(uvm_root::get(), "*", "pc_cfg", pc_cfg);
        // Start the test
        run_test("program_counter_test");

        #100ns;
        $finish();
    end

    final begin : UVM_FINAL_REPORT
        automatic uvm_report_server svr = uvm_report_server::get_server();
        automatic int unsigned n_err = svr.get_severity_count(UVM_ERROR);
        automatic int unsigned n_fat = svr.get_severity_count(UVM_FATAL);
        $display("[program_counter_tb] UVM Summary: Errors=%0d  Fatals=%0d", n_err, n_fat);
        if (n_err + n_fat == 0)
            $display("[program_counter_tb] SIMULATION PASS");
        else
            $display("[program_counter_tb] SIMULATION FAIL — %0d error(s)", n_err + n_fat);
    end : UVM_FINAL_REPORT

endmodule : program_counter_tb
