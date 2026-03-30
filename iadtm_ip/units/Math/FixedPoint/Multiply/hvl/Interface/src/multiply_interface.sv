//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Shared interface for the multiply DUT. Carries stimulus
//              inputs (a, b, signed_unsigned) and DUT output (c).
//-----------------------------------------------------------------------------
interface multiply_interface;

    parameter int D = 32;
    parameter int R = 2*D;

    //-------------------------------------------------------------------------
    // Stimulus Signals
    //-------------------------------------------------------------------------
    logic [D-1:0] a;
    logic [D-1:0] b;
    logic         signed_unsigned;

    //-------------------------------------------------------------------------
    // DUT Outputs
    //-------------------------------------------------------------------------
    logic [R-1:0] c;

    //-------------------------------------------------------------------------
    // Interface Tasks
    //-------------------------------------------------------------------------
    task drive_inputs(
        input logic [D-1:0] _a,
        input logic [D-1:0] _b,
        input logic         _su
    );
        a               = _a;
        b               = _b;
        signed_unsigned = _su;
    endtask : drive_inputs

endinterface : multiply_interface
