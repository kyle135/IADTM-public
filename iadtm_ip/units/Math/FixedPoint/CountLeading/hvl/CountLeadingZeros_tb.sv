`ifndef __COUNTLEADING_TB__SV
    `define __COUNTLEADING_TB__SV
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM top-level testbench for the CountLeading IP.
//              Instantiates both CountLeadingZeros and CountLeadingOnes in
//              parallel, sharing the same stimulus interface. A single UVM
//              environment drives stimulus, captures all outputs, and checks
//              correctness via the scoreboard.
//
//              Modules under test:
//                [0] CountLeadingZeros
//                [1] CountLeadingOnes
//-----------------------------------------------------------------------------
module CountLeading_tb;
    import uvm_pkg::*;
    import CountLeadingHDL_pkg::*;

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------
    parameter int D = 32;
    parameter int S = $clog2(D);

    //-------------------------------------------------------------------------
    // Interface
    //-------------------------------------------------------------------------
    CountLeadingInterface intf();

    //-------------------------------------------------------------------------
    // Configuration
    //-------------------------------------------------------------------------
    CountLeadingConfig cfg;

    //-------------------------------------------------------------------------
    // DUT Instantiations — both share the same stimulus via intf
    //-------------------------------------------------------------------------

    // [0] CountLeadingZeros
    CountLeadingZeros #(.D(D)) u_clz (
        .a ( intf.a     ),
        .c ( intf.c_clz )
    );

    // [1] CountLeadingOnes
    CountLeadingOnes #(.D(D)) u_clo (
        .a ( intf.a     ),
        .c ( intf.c_clo )
    );

    //-------------------------------------------------------------------------
    // UVM Test Entry Point
    //-------------------------------------------------------------------------
    initial begin
        // VCD waveform dump
        $dumpfile("CountLeading.vcd");
        $dumpvars(0, CountLeading_tb);
        $dumpon;

        // Build configuration and register in config_db
        cfg = new("cfg");
        cfg.DUT       = "CountLeading";
        cfg.D         = D;
        cfg.S         = S;
        cfg.num_tests = 1000;

        uvm_config_db#(virtual CountLeadingInterface)::set(uvm_root::get(), "*", "intf", intf);
        uvm_config_db#(CountLeadingConfig)::set(uvm_root::get(), "*", "CountLeadingConfig", cfg);

        run_test("CountLeadingTest");
    end

endmodule : CountLeading_tb
`endif // __COUNTLEADING_TB__SV
