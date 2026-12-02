//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Shared interface for count_leading_zeros and count_leading_ones.
//              Carries the stimulus input (a) and per-module DUT outputs.
//              Both modules receive the same input; the monitor captures
//              each module's output independently.
//-----------------------------------------------------------------------------
interface count_leading_interface;

    parameter int D = 32;
    parameter int S = $clog2(D+1);

    //-------------------------------------------------------------------------
    // Stimulus Signals
    //-------------------------------------------------------------------------
    logic [D-1:0] a;

    //-------------------------------------------------------------------------
    // DUT Outputs — one per module
    //-------------------------------------------------------------------------
    logic [S-1:0] c_clz;    // count_leading_zeros output
    logic [S-1:0] c_clo;    // count_leading_ones  output

    //-------------------------------------------------------------------------
    // Interface Tasks
    //-------------------------------------------------------------------------
    task drive_inputs(
        input logic [D-1:0] _a
    );
        a = _a;
    endtask : drive_inputs

endinterface : count_leading_interface
