`ifndef __COMPARE_TB__SV
    `define __COMPARE_TB__SV
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM top-level testbench for the Compare IP.
//              Instantiates a single parameterized Compare DUT connected to
//              a CompareInterface. The UVM environment drives signed and
//              unsigned comparison stimulus and verifies gt, eq, lt outputs
//              via the scoreboard.
//-----------------------------------------------------------------------------
module Compare_tb;
    import uvm_pkg::*;
    import CompareHDL_pkg::*;

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------
    parameter int D = 32;

    //-------------------------------------------------------------------------
    // Interface
    //-------------------------------------------------------------------------
    CompareInterface intf();

    //-------------------------------------------------------------------------
    // DUT Instantiation
    //-------------------------------------------------------------------------
    Compare #(.D(D)) u_dut (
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
        $dumpfile("Compare.vcd");
        $dumpvars(0, Compare_tb);
        $dumpon;

        // Register interface in config_db for UVM components
        uvm_config_db#(virtual CompareInterface)::set(uvm_root::get(), "*", "intf", intf);

        run_test("CompareTest");
    end

endmodule : Compare_tb
`endif // __COMPARE_TB__SV
