`ifndef __COUNTLEADING_TB__SV
    `define __COUNTLEADING_TB__SV
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM top-level testbench for the count_leading IP.
//              Instantiates both count_leading_zeros and count_leading_ones in
//              parallel, sharing the same stimulus interface. A single UVM
//              environment drives stimulus, captures all outputs, and checks
//              correctness via the scoreboard.
//
//              Modules under test:
//                [0] count_leading_zeros
//                [1] count_leading_ones
//-----------------------------------------------------------------------------
module count_leading_tb;
    import uvm_pkg::*;
    import count_leading_hdl_pkg::*;

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------
    parameter int D = 32;
    parameter int S = $clog2(D+1);

    //-------------------------------------------------------------------------
    // Interface
    //-------------------------------------------------------------------------
    count_leading_interface intf();

    //-------------------------------------------------------------------------
    // Configuration
    //-------------------------------------------------------------------------
    count_leading_config cfg;

    //-------------------------------------------------------------------------
    // DUT Instantiations — both share the same stimulus via intf
    //-------------------------------------------------------------------------

    // [0] count_leading_zeros
    count_leading_zeros #(.D(D)) u_clz (
        .a ( intf.a     ),
        .c ( intf.c_clz )
    );

    // [1] count_leading_ones
    count_leading_ones #(.D(D)) u_clo (
        .a ( intf.a     ),
        .c ( intf.c_clo )
    );

    //-------------------------------------------------------------------------
    // UVM Test Entry Point
    //-------------------------------------------------------------------------
    initial begin
        // VCD waveform dump
        $dumpfile("count_leading.vcd");
        $dumpvars(0, count_leading_tb);
        $dumpon;

        // Build configuration and register in config_db
        cfg = new("cfg");
        cfg.DUT       = "count_leading";
        cfg.D         = D;
        cfg.S         = S;
        cfg.num_tests = 1000;

        uvm_config_db#(virtual count_leading_interface)::set(uvm_root::get(), "*", "intf", intf);
        uvm_config_db#(count_leading_config)::set(uvm_root::get(), "*", "count_leading_config", cfg);

        run_test("count_leading_test");
    end

    final begin : UVM_FINAL_REPORT
        automatic uvm_report_server svr = uvm_report_server::get_server();
        automatic int unsigned n_err = svr.get_severity_count(UVM_ERROR);
        automatic int unsigned n_fat = svr.get_severity_count(UVM_FATAL);
        $display("[count_leading_tb] UVM Summary: Errors=%0d  Fatals=%0d", n_err, n_fat);
        if (n_err + n_fat == 0)
            $display("[count_leading_tb] SIMULATION PASS");
        else
            $display("[count_leading_tb] SIMULATION FAIL — %0d error(s)", n_err + n_fat);
    end : UVM_FINAL_REPORT

endmodule : count_leading_tb
`endif // __COUNTLEADING_TB__SV
