// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : FixedPointCountLeadingInterface                               ║
// ║ Description : SystemVerilog interface for the FixedPointCountLeading DUTs.  ║
// ║               Bundles the shared stimulus input and per-module result       ║
// ║               outputs. Both FixedPointCountLeadingZeros and                 ║
// ║               FixedPointCountLeadingOnes receive the same input; the        ║
// ║               monitor captures each module's output independently.         ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
interface FixedPointCountLeadingInterface;

    parameter int D = 32;
    parameter int C = $clog2(D);

    //-------------------------------------------------------------------------
    // Stimulus Signals
    //-------------------------------------------------------------------------
    logic [D-1:0] a;

    //-------------------------------------------------------------------------
    // DUT Outputs — one per module
    //-------------------------------------------------------------------------
    logic [C-1:0] c_clz;    // FixedPointCountLeadingZeros output
    logic [C-1:0] c_clo;    // FixedPointCountLeadingOnes  output

    //-------------------------------------------------------------------------
    // Interface Tasks
    //-------------------------------------------------------------------------
    task drive_inputs(
        input logic [D-1:0] _a
    );
        a = _a;
    endtask : drive_inputs

endinterface : FixedPointCountLeadingInterface
