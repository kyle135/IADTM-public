`ifndef __ADD_TB__SV
    `define __ADD_TB__SV
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM top-level testbench for the adder IP.
//              Instantiates all 7 adder architectures in parallel, sharing
//              the same stimulus interface. A single UVM environment drives
//              stimulus, captures all outputs, and checks correctness via
//              the scoreboard.
//
//              Architectures under test:
//                [0] ripple_carry_add          (full_add chain)
//                [1] carry_look_ahead_add       (flat CLA, AND/OR/NOT)
//                [2] block_carry_look_ahead_add  (two-level blocked CLA)
//                [3] carry_skip_add            (blocked ripple + bypass)
//                [4] carry_save_add            (reduced_full_add chain)
//                [5] carry_select_add          (dual-adder + mux)
//                [6] carry_look_ahead_generator (flat CLA, XOR-based)
//
//              signed_unsigned is tied to 0 (unsigned mode) so that all
//              adders produce comparable raw carry-out on co.
//-----------------------------------------------------------------------------
module add_tb;
    import uvm_pkg::*;
    import add_hdl_pkg::*;

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------
    parameter int D = 32;

    //-------------------------------------------------------------------------
    // Interface
    //-------------------------------------------------------------------------
    add_interface intf();

    //-------------------------------------------------------------------------
    // Configuration
    //-------------------------------------------------------------------------
    add_config cfg;

    //-------------------------------------------------------------------------
    // DUT Instantiations — all share the same stimulus via intf
    //-------------------------------------------------------------------------

    // [0] ripple_carry_add — structural chain of full_add cells, O(D)
    ripple_carry_add #(.D(D)) u_rca (
        .a               ( intf.a               ),
        .b               ( intf.b               ),
        .ci              ( intf.ci              ),
        .signed_unsigned ( intf.signed_unsigned ),
        .c               ( intf.c_rca           ),
        .co              ( intf.co_rca          )
    );

    // [1] carry_look_ahead_add — flat CLA, AND/OR/NOT gates
    carry_look_ahead_add #(.D(D)) u_cla (
        .a  ( intf.a      ),
        .b  ( intf.b      ),
        .ci ( intf.ci     ),
        .c  ( intf.c_cla  ),
        .co ( intf.co_cla )
    );

    // [2] block_carry_look_ahead_add — two-level blocked CLA
    block_carry_look_ahead_add #(.D(D)) u_bcla (
        .a  ( intf.a       ),
        .b  ( intf.b       ),
        .ci ( intf.ci      ),
        .c  ( intf.c_bcla  ),
        .co ( intf.co_bcla )
    );

    // [3] carry_skip_add — blocked ripple + bypass mux, O(sqrt(D))
    carry_skip_add #(.D(D)) u_cska (
        .a  ( intf.a       ),
        .b  ( intf.b       ),
        .ci ( intf.ci      ),
        .c  ( intf.c_cska  ),
        .co ( intf.co_cska )
    );

    // [4] carry_save_add — reduced_full_add (AND/OR/NOT only) chain
    carry_save_add #(.D(D)) u_csa (
        .a  ( intf.a      ),
        .b  ( intf.b      ),
        .ci ( intf.ci     ),
        .c  ( intf.c_csa  ),
        .co ( intf.co_csa )
    );

    // [5] carry_select_add — dual-adder blocks + carry-select mux
    carry_select_add #(.D(D)) u_csla (
        .a  ( intf.a       ),
        .b  ( intf.b       ),
        .ci ( intf.ci      ),
        .c  ( intf.c_csla  ),
        .co ( intf.co_csla )
    );

    // [6] carry_look_ahead_generator — flat CLA, XOR-based propagate
    carry_look_ahead_generator #(.D(D)) u_clag (
        .a  ( intf.a       ),
        .b  ( intf.b       ),
        .ci ( intf.ci      ),
        .c  ( intf.c_clag  ),
        .co ( intf.co_clag )
    );

    //-------------------------------------------------------------------------
    // UVM Test Entry Point
    //-------------------------------------------------------------------------
    initial begin
        // VCD waveform dump
        $dumpfile("add.vcd");
        $dumpvars(0, add_tb);
        $dumpon;

        // Build configuration and register in config_db
        cfg = new("cfg");
        cfg.DUT       = "add";
        cfg.D         = D;
        cfg.num_tests = 1000;

        uvm_config_db#(virtual add_interface)::set(uvm_root::get(), "*", "intf", intf);
        uvm_config_db#(add_config)::set(uvm_root::get(), "*", "cfg", cfg);

        run_test("add_test");
    end

    final begin : UVM_FINAL_REPORT
        automatic uvm_report_server svr = uvm_report_server::get_server();
        automatic int unsigned n_err = svr.get_severity_count(UVM_ERROR);
        automatic int unsigned n_fat = svr.get_severity_count(UVM_FATAL);
        $display("[add_tb] UVM Summary: Errors=%0d  Fatals=%0d", n_err, n_fat);
        if (n_err + n_fat == 0)
            $display("[add_tb] SIMULATION PASS");
        else
            $display("[add_tb] SIMULATION FAIL — %0d error(s)", n_err + n_fat);
    end : UVM_FINAL_REPORT

endmodule : add_tb
`endif // __ADD_TB__SV

