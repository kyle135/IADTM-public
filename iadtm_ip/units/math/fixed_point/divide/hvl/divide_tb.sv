`ifndef __DIVIDE_TB__SV
    `define __DIVIDE_TB__SV
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM top-level testbench for the divide IP.
//              Instantiates a single parameterized divide DUT connected to
//              a divide_interface. The UVM environment drives signed and
//              unsigned division stimulus and verifies the quotient
//              via the scoreboard.
//-----------------------------------------------------------------------------
module divide_tb;
    import uvm_pkg::*;
    import divide_hdl_pkg::*;

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------
    parameter int D = 32;

    //-------------------------------------------------------------------------
    // Interface
    //-------------------------------------------------------------------------
    divide_interface intf();

    //-------------------------------------------------------------------------
    // DUT Instantiation
    //-------------------------------------------------------------------------
    divide #(.D(D)) u_dut (
        .a               ( intf.a               ),
        .b               ( intf.b               ),
        .signed_unsigned ( intf.signed_unsigned ),
        .c               ( intf.c              )
    );

    //-------------------------------------------------------------------------
    // UVM Test Entry Point
    //-------------------------------------------------------------------------
    initial begin
        // VCD waveform dump
        $dumpfile("divide.vcd");
        $dumpvars(0, divide_tb);
        $dumpon;

        // Register interface in config_db for UVM components
        uvm_config_db#(virtual divide_interface)::set(uvm_root::get(), "*", "intf", intf);

        run_test("divide_test");
    end

    final begin : UVM_FINAL_REPORT
        automatic uvm_report_server svr = uvm_report_server::get_server();
        automatic int unsigned n_err = svr.get_severity_count(UVM_ERROR);
        automatic int unsigned n_fat = svr.get_severity_count(UVM_FATAL);
        $display("[divide_tb] UVM Summary: Errors=%0d  Fatals=%0d", n_err, n_fat);
        if (n_err + n_fat == 0)
            $display("[divide_tb] SIMULATION PASS");
        else
            $display("[divide_tb] SIMULATION FAIL — %0d error(s)", n_err + n_fat);
    end : UVM_FINAL_REPORT

endmodule : divide_tb
`endif // __DIVIDE_TB__SV
