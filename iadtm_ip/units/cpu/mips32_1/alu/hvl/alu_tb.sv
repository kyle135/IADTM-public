//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
`timescale 1ns / 1ps
module alu_tb
#(  //-------------------------------------------------------------------------
    // Parameter(s)
    //-------------------------------------------------------------------------
    parameter integer D = 32,               // Data path width in bits
    parameter integer A = 32,               // Address width in bits
    parameter integer I = 16,               // Immediate field width in bits
    parameter integer T = 26,               // Target field width in bits
    parameter integer R = 32,               // Number of GPR registers
    parameter integer O = $clog2(R)         // GPR Address width in bits
);
    import uvm_pkg::*;
    import mips32_1_hdl_pkg::*;
    import alu_hvl_pkg::*;

    //-------------------------------------------------------------------------
    // Local TestBench Signals
    //-------------------------------------------------------------------------
    bit i_clk  = 1'b1;

    //-----------------------------------------------------------------------------------
    // UVM Test Bench Components
    //-----------------------------------------------------------------------------------
    alu_config    alu_cfg;                  // The alu Configuration Object.
    alu_interface #(                        // Interface to connect DUT to UVM test
        .D(D), .A(A), .I(I), .T(T), .R(R)   // O is left at its default: overriding it gives
    ) alu_intf(i_clk);                      // a type the default virtual handle rejects

    //-----------------------------------------------------------------------------------
    // Module Instantiation
    //-----------------------------------------------------------------------------------
    alu
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Description(s)
        //-----------------------------------------//------------------------------------
        .D              ( D                ),      // Data path width in bits
        .A              ( A                ),      // Address width in bits
        .I              ( I                ),      // Immediate field width in bits
        .T              ( T                ),      // Target field width in bits
        .R              ( R                ),      // Number of GPR registers
        .O              ( O                ))      // GPR Address width in bits
    u_alu                                          //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Direction, Size & Description(s) 
        //-----------------------------------------//------------------------------------
        .i_clk                ( alu_intf.i_clk             ), // [I][1]   Core Clock
        .i_rst_n               ( alu_intf.i_rst_n            ), // [I][1]   Active-Low Reset
        //-----------------------------------------//------------------------------------
        // instruction Decode                      // Direction, Size & Description(s)
        //-----------------------------------------//------------------------------------
        .rd_instruction     ( alu_intf.rd_instruction     ), // [I][D]   instruction
        .rd_instruction_valid( alu_intf.rd_instruction_valid ), // [I][1]   instruction Valid
        .rd_a_adr           ( alu_intf.rd_a_adr           ), // [I][O]   GPR A Address
        .rd_b_adr           ( alu_intf.rd_b_adr           ), // [I][O]   GPR B Address
        .rd_c_adr           ( alu_intf.rd_c_adr           ), // [I][O]   GPR Write Address
        .rd_immediate       ( alu_intf.rd_immediate       ), // [I][I]   Immediate value
        .rd_program_counter  ( alu_intf.rd_program_counter  ), // [I][A]   Program counter
        .rd_zero            ( alu_intf.rd_zero            ), // [I][1]   instruction is zero
        .rd_jump            ( alu_intf.rd_jump            ), // [I][1]   jump instruction
        .rd_target          ( alu_intf.rd_target          ), // [I][T]   Target address
        .rd_branch          ( alu_intf.rd_branch          ), // [I][1]   branch instruction
        //-----------------------------------------//------------------------------------
        // Register Data                           // Direction, Size & Description(s)
        //-----------------------------------------//------------------------------------
        .rd_a_dat           ( alu_intf.rd_a_dat           ), // [I][D]   GPR a read data
        .rd_b_dat           ( alu_intf.rd_b_dat           ), // [I][D]   GPR b read data
        .rd_c_dat           ( alu_intf.rd_c_dat           ), // [I][D]   GPR c read data
        .rd_h_dat           ( alu_intf.rd_h_dat           ), // [I][D]   SPR h read data
        .rd_l_dat           ( alu_intf.rd_l_dat           ), // [I][D]   SPR l read data
        //-----------------------------------------//------------------------------------
        // alu Outputs                             // Direction, Size & Description(s) 
        //-----------------------------------------//------------------------------------
        .ex_c_adr           ( alu_intf.ex_c_adr           ), // [O][O]   GPR c write address
        .ex_c_dat           ( alu_intf.ex_c_dat           ), // [O][D]   GPR c write data
        .ex_c_val           ( alu_intf.ex_c_val           ), // [O][1]   GPR c write enable
        .ex_h_dat           ( alu_intf.ex_h_dat           ), // [O][D]   SPR h write data
        .ex_h_val           ( alu_intf.ex_h_val           ), // [O][1]   SPR h write enable
        .ex_l_dat           ( alu_intf.ex_l_dat           ), // [O][D]   SPR l write data
        .ex_l_val           ( alu_intf.ex_l_val           ), // [O][1]   SPR l write enable
        .ex_o_val           ( alu_intf.ex_o_val           ), // [O][1]   Overflow flag
        .ex_z_val           ( alu_intf.ex_z_val           ));// [O][1]   zero flag

    //-----------------------------------------------------------------------------------
    // UVM Test Start
    //-----------------------------------------------------------------------------------
    initial forever  #5ns i_clk <= ~i_clk;
    initial begin
        // Reset the alu
        alu_intf.i_rst_n = 1'b0;
        #10ns;
        alu_intf.i_rst_n = 1'b1;
    end

    initial begin
        // VCD Dumping                      //-------------------------------------------
        $dumpfile("alu.vcd");               // VCD file name
        $dumpvars(0, alu_tb);               // Dump all variables in alu_tb
        $dumpon;                            // Turn on dumping
        // Initial Signals                  //-------------------------------------------
        i_clk = 1'b1;                         // Initialize clock
        // Create UVM Components            //
        alu_cfg = new ("alu_cfg");          // Create the configuration object
        uvm_config_db#(virtual alu_interface)::set(uvm_root::get( ), "*", "alu_intf", alu_intf );
        uvm_config_db#(alu_config)::set(uvm_root::get( ), "*", "alu_cfg", alu_cfg );
        // Start the test                   //-------------------------------------------
        run_test("alu_test");               // Start the alu test

        #100ns;
        $finish();
    end

    final begin : UVM_FINAL_REPORT
        automatic uvm_report_server svr = uvm_report_server::get_server();
        automatic int unsigned n_err = svr.get_severity_count(UVM_ERROR);
        automatic int unsigned n_fat = svr.get_severity_count(UVM_FATAL);
        $display("[alu_tb] UVM Summary: Errors=%0d  Fatals=%0d", n_err, n_fat);
        if (n_err + n_fat == 0)
            $display("[alu_tb] SIMULATION PASS");
        else
            $display("[alu_tb] SIMULATION FAIL — %0d error(s)", n_err + n_fat);
    end : UVM_FINAL_REPORT

endmodule : alu_tb
