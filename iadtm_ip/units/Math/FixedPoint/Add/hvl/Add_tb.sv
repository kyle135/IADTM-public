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
//                [0] RippleCarryAdd          (FullAdd chain)
//                [1] CarryLookAheadAdd       (flat CLA, AND/OR/NOT)
//                [2] BlockCarryLookAheadAdd  (two-level blocked CLA)
//                [3] CarrySkipAdd            (blocked ripple + bypass)
//                [4] CarrySaveAdd            (ReducedFullAdd chain)
//                [5] CarrySelectAdd          (dual-adder + mux)
//                [6] CarryLookAheadGenerator (flat CLA, XOR-based)
//
//              signed_unsigned is tied to 0 (unsigned mode) so that all
//              adders produce comparable raw carry-out on co.
//-----------------------------------------------------------------------------
module Add_tb;
    import uvm_pkg::*;
    import AddHDL_pkg::*;

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------
    parameter int D = 32;

    //-------------------------------------------------------------------------
    // Interface
    //-------------------------------------------------------------------------
    AddInterface intf();

    //-------------------------------------------------------------------------
    // Configuration
    //-------------------------------------------------------------------------
    AddConfig cfg;

    //-------------------------------------------------------------------------
    // DUT Instantiations — all share the same stimulus via intf
    //-------------------------------------------------------------------------

    // [0] RippleCarryAdd — structural chain of FullAdd cells, O(D)
    RippleCarryAdd #(.D(D)) u_rca (
        .a               ( intf.a               ),
        .b               ( intf.b               ),
        .ci              ( intf.ci              ),
        .signed_unsigned ( intf.signed_unsigned ),
        .c               ( intf.c_rca           ),
        .co              ( intf.co_rca          )
    );

    // [1] CarryLookAheadAdd — flat CLA, AND/OR/NOT gates
    CarryLookAheadAdd #(.D(D)) u_cla (
        .a  ( intf.a      ),
        .b  ( intf.b      ),
        .ci ( intf.ci     ),
        .c  ( intf.c_cla  ),
        .co ( intf.co_cla )
    );

    // [2] BlockCarryLookAheadAdd — two-level blocked CLA
    BlockCarryLookAheadAdd #(.D(D)) u_bcla (
        .a  ( intf.a       ),
        .b  ( intf.b       ),
        .ci ( intf.ci      ),
        .c  ( intf.c_bcla  ),
        .co ( intf.co_bcla )
    );

    // [3] CarrySkipAdd — blocked ripple + bypass mux, O(sqrt(D))
    CarrySkipAdd #(.D(D)) u_cska (
        .a  ( intf.a       ),
        .b  ( intf.b       ),
        .ci ( intf.ci      ),
        .c  ( intf.c_cska  ),
        .co ( intf.co_cska )
    );

    // [4] CarrySaveAdd — ReducedFullAdd (AND/OR/NOT only) chain
    CarrySaveAdd #(.D(D)) u_csa (
        .a  ( intf.a      ),
        .b  ( intf.b      ),
        .ci ( intf.ci     ),
        .c  ( intf.c_csa  ),
        .co ( intf.co_csa )
    );

    // [5] CarrySelectAdd — dual-adder blocks + carry-select mux
    CarrySelectAdd #(.D(D)) u_csla (
        .a  ( intf.a       ),
        .b  ( intf.b       ),
        .ci ( intf.ci      ),
        .c  ( intf.c_csla  ),
        .co ( intf.co_csla )
    );

    // [6] CarryLookAheadGenerator — flat CLA, XOR-based propagate
    CarryLookAheadGenerator #(.D(D)) u_clag (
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
        $dumpfile("Add.vcd");
        $dumpvars(0, Add_tb);
        $dumpon;

        // Build configuration and register in config_db
        cfg = new("cfg");
        cfg.DUT       = "Add";
        cfg.D         = D;
        cfg.num_tests = 1000;

        uvm_config_db#(virtual AddInterface)::set(uvm_root::get(), "*", "intf", intf);
        uvm_config_db#(AddConfig)::set(uvm_root::get(), "*", "cfg", cfg);

        run_test("AddTest");
    end

endmodule : Add_tb
`endif // __ADD_TB__SV

