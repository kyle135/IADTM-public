`ifndef __MULTIPLY_TB__SV
    `define __MULTIPLY_TB__SV
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM top-level testbench for the multiply IP.
//              Instantiates a single parameterized multiply DUT connected to
//              a multiply_interface. The UVM environment drives signed and
//              unsigned multiplication stimulus and verifies the product
//              via the scoreboard.
//-----------------------------------------------------------------------------
module multiply_tb;
    import uvm_pkg::*;
    import multiply_hdl_pkg::*;

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------
    parameter int D = 32;

    //-------------------------------------------------------------------------
    // Interface
    //-------------------------------------------------------------------------
    multiply_interface intf();

    //-------------------------------------------------------------------------
    // DUT Instantiation
    //-------------------------------------------------------------------------
    multiply #(.D(D)) u_dut (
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
        $dumpfile("multiply.vcd");
        $dumpvars(0, multiply_tb);
        $dumpon;

        // Register interface in config_db for UVM components
        uvm_config_db#(virtual multiply_interface)::set(uvm_root::get(), "*", "intf", intf);

        run_test("multiply_test");
    end

endmodule : multiply_tb
`endif // __MULTIPLY_TB__SV
