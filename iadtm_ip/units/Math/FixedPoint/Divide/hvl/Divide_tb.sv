`ifndef __DIVIDE_TB__SV
    `define __DIVIDE_TB__SV
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM top-level testbench for the Divide IP.
//              Instantiates a single parameterized Divide DUT connected to
//              a DivideInterface. The UVM environment drives signed and
//              unsigned division stimulus and verifies the quotient
//              via the scoreboard.
//-----------------------------------------------------------------------------
module Divide_tb;
    import uvm_pkg::*;
    import DivideHDL_pkg::*;

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------
    parameter int D = 32;

    //-------------------------------------------------------------------------
    // Interface
    //-------------------------------------------------------------------------
    DivideInterface intf();

    //-------------------------------------------------------------------------
    // DUT Instantiation
    //-------------------------------------------------------------------------
    Divide #(.D(D)) u_dut (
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
        $dumpfile("Divide.vcd");
        $dumpvars(0, Divide_tb);
        $dumpon;

        // Register interface in config_db for UVM components
        uvm_config_db#(virtual DivideInterface)::set(uvm_root::get(), "*", "intf", intf);

        run_test("DivideTest");
    end

endmodule : Divide_tb
`endif // __DIVIDE_TB__SV
