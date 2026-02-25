//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Shared interface for all adder architectures. Carries stimulus
//              inputs (a, b, ci, signed_unsigned) and per-architecture DUT
//              outputs. All 7 adders receive the same inputs; the monitor
//              captures each adder's outputs independently.
//-----------------------------------------------------------------------------
interface AddInterface;

    parameter int D = 32;

    //-------------------------------------------------------------------------
    // Stimulus Signals
    //-------------------------------------------------------------------------
    logic [D-1:0] a;
    logic [D-1:0] b;
    logic         ci;
    logic         signed_unsigned;

    //-------------------------------------------------------------------------
    // DUT Outputs — one pair per architecture
    //-------------------------------------------------------------------------
    // [0] RippleCarryAdd
    logic [D-1:0] c_rca;     logic co_rca;
    // [1] CarryLookAheadAdd
    logic [D-1:0] c_cla;     logic co_cla;
    // [2] BlockCarryLookAheadAdd
    logic [D-1:0] c_bcla;    logic co_bcla;
    // [3] CarrySkipAdd
    logic [D-1:0] c_cska;    logic co_cska;
    // [4] CarrySaveAdd
    logic [D-1:0] c_csa;     logic co_csa;
    // [5] CarrySelectAdd
    logic [D-1:0] c_csla;    logic co_csla;
    // [6] CarryLookAheadGenerator
    logic [D-1:0] c_clag;    logic co_clag;

    //-------------------------------------------------------------------------
    // Interface Tasks
    //-------------------------------------------------------------------------
    task drive_inputs(
        input logic [D-1:0] _a,
        input logic [D-1:0] _b,
        input logic         _ci,
        input logic         _su
    );
        a               = _a;
        b               = _b;
        ci              = _ci;
        signed_unsigned = _su;
    endtask : drive_inputs

endinterface : AddInterface
