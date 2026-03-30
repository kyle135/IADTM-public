`ifndef __COMPARE_TB__SV
    `define __COMPARE_TB__SV
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM top-level testbench for the compare IP.
//              Instantiates a single parameterized compare DUT connected to
//              a compare_interface. The UVM environment drives signed and
//              unsigned comparison stimulus and verifies gt, eq, lt outputs
//              via the scoreboard.
//-----------------------------------------------------------------------------
module compare_tb;
    import uvm_pkg::*;
    import compare_hdl_pkg::*;

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------
    parameter int D = 32;

    //-------------------------------------------------------------------------
    // Interface
    //-------------------------------------------------------------------------
    compare_interface intf();

    //-------------------------------------------------------------------------
    // DUT Instantiation
    //-------------------------------------------------------------------------
    compare #(.D(D)) u_dut (
        .a               ( intf.a               ),
        .b               ( intf.b               ),
        .signed_unsigned ( intf.signed_unsigned ),
        .gt              ( intf.gt              ),
        .eq              ( intf.eq              ),
        .lt              ( intf.lt              )
    );

    //-------------------------------------------------------------------------
    // UVM Test Entry Point
    //-------------------------------------------------------------------------
    initial begin
        // VCD waveform dump
        $dumpfile("compare.vcd");
        $dumpvars(0, compare_tb);
        $dumpon;

        // Register interface in config_db for UVM components
        uvm_config_db#(virtual compare_interface)::set(uvm_root::get(), "*", "intf", intf);

        run_test("compare_test");
    end

endmodule : compare_tb
`endif // __COMPARE_TB__SV
