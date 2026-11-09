//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description:  Testbench top for instruction_decoder UVM verification.
//-----------------------------------------------------------------------------
`timescale 1ns / 1ps
module instruction_decoder_tb
#(  //-------------------------------------------------------------------------
    // Parameter(s)
    //-------------------------------------------------------------------------
    parameter integer D  = 32,              // Data path width in bits
    parameter integer A  = 32,              // Address width in bits
    parameter integer I  = 16,              // Immediate field width in bits
    parameter integer T  = 26,              // Target field width in bits
    parameter integer R  = 32,              // Number of GPR registers
    parameter integer O  = $clog2(R),       // GPR Address width in bits
    parameter integer Op = 6,               // OpCode width in bits
    parameter integer Fu = 6                // Function code width in bits
);
    import uvm_pkg::*;
    import mips32_1_hdl_pkg::*;
    import instruction_decoder_hvl_pkg::*;

    //-------------------------------------------------------------------------
    // Local TestBench Signals
    //-------------------------------------------------------------------------
    bit i_clk = 1'b1;

    //-------------------------------------------------------------------------
    // UVM Test Bench Components
    //-------------------------------------------------------------------------
    instruction_decoder_config    idec_cfg;
    instruction_decoder_interface #(
        .D(D), .A(A), .I(I), .T(T), .R(R), .O(O)
    ) idec_intf(i_clk);

    //-------------------------------------------------------------------------
    // Module Instantiation
    //-------------------------------------------------------------------------
    instruction_decoder
    #(  //-----------------------------------------//----------------------------
        // Parameters                              // Description(s)
        //-----------------------------------------//----------------------------
        .D              ( D                ),      // Data path width in bits
        .A              ( A                ),      // Address width in bits
        .I              ( I                ),      // Immediate field width
        .T              ( T                ),      // Target field width
        .R              ( R                ),      // Number of GPR registers
        .O              ( O                ),      // GPR Address width
        .Op             ( Op               ),      // OpCode width
        .Fu             ( Fu               ))      // Function code width
    u_instruction_decoder                           //----------------------------
    (   //-----------------------------------------//----------------------------
        // Global Signals                          // Direction, Size
        //-----------------------------------------//----------------------------
        .i_clk                ( idec_intf.i_clk                ), // [I][1]
        .i_rst_n               ( idec_intf.i_rst_n               ), // [I][1]
        //-----------------------------------------//----------------------------
        // Pipeline Control                        //
        //-----------------------------------------//----------------------------
        .rd_stall           ( idec_intf.rd_stall           ), // [I][1]
        .rd_flush           ( idec_intf.rd_flush           ), // [I][1]
        //-----------------------------------------//----------------------------
        // IF Stage Inputs                         //
        //-----------------------------------------//----------------------------
        .if_instruction     ( idec_intf.if_instruction     ), // [I][D]
        .if_instruction_valid( idec_intf.if_instruction_valid ), // [I][1]
        .if_program_counter  ( idec_intf.if_program_counter  ), // [I][A]
        //-----------------------------------------//----------------------------
        // IF Stage Outputs (passthrough)          //
        //-----------------------------------------//----------------------------
        .if_stall           ( idec_intf.if_stall           ), // [O][1]
        .if_flush           ( idec_intf.if_flush           ), // [O][1]
        //-----------------------------------------//----------------------------
        // ID Stage Outputs                        //
        //-----------------------------------------//----------------------------
        .id_instruction     ( idec_intf.id_instruction     ), // [O][D]
        .id_instruction_valid( idec_intf.id_instruction_valid ), // [O][1]
        .id_a_adr           ( idec_intf.id_a_adr           ), // [O][O]
        .id_b_adr           ( idec_intf.id_b_adr           ), // [O][O]
        .id_c_adr           ( idec_intf.id_c_adr           ), // [O][O]
        .id_immediate       ( idec_intf.id_immediate       ), // [O][I]
        .id_program_counter  ( idec_intf.id_program_counter  ), // [O][A]
        .id_zero            ( idec_intf.id_zero            ), // [O][1]
        .id_jump            ( idec_intf.id_jump            ), // [O][1]
        .id_target          ( idec_intf.id_target          ), // [O][T]
        .id_branch          ( idec_intf.id_branch          ));// [O][1]

    //-------------------------------------------------------------------------
    // Clock & Reset
    //-------------------------------------------------------------------------
    initial forever #5ns i_clk <= ~i_clk;
    initial begin
        idec_intf.i_rst_n = 1'b0;
        #10ns;
        idec_intf.i_rst_n = 1'b1;
    end

    //-------------------------------------------------------------------------
    // UVM Test Start
    //-------------------------------------------------------------------------
    initial begin
        // VCD Dumping
        $dumpfile("instruction_decoder.vcd");
        $dumpvars(0, instruction_decoder_tb);
        $dumpon;
        // Initial Signals
        i_clk = 1'b1;
        // Create UVM Components
        idec_cfg = new("idec_cfg");
        // The agent's driver and monitor read id_intf and id_cfg (the keys mips32_1_tb sets);
        // the test, environment and scoreboard read idec_cfg.
        uvm_config_db#(virtual instruction_decoder_interface)::set(uvm_root::get(), "*", "id_intf", idec_intf);
        uvm_config_db#(instruction_decoder_config)::set(uvm_root::get(), "*", "id_cfg", idec_cfg);
        uvm_config_db#(instruction_decoder_config)::set(uvm_root::get(), "*", "idec_cfg", idec_cfg);
        // Start the test
        run_test("instruction_decoder_test");

        #100ns;
        $finish();
    end

    final begin : UVM_FINAL_REPORT
        automatic uvm_report_server svr = uvm_report_server::get_server();
        automatic int unsigned n_err = svr.get_severity_count(UVM_ERROR);
        automatic int unsigned n_fat = svr.get_severity_count(UVM_FATAL);
        $display("[instruction_decoder_tb] UVM Summary: Errors=%0d  Fatals=%0d", n_err, n_fat);
        if (n_err + n_fat == 0)
            $display("[instruction_decoder_tb] SIMULATION PASS");
        else
            $display("[instruction_decoder_tb] SIMULATION FAIL — %0d error(s)", n_err + n_fat);
    end : UVM_FINAL_REPORT

endmodule : instruction_decoder_tb
