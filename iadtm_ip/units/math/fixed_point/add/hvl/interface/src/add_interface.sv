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
interface add_interface;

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
    // [0] ripple_carry_add
    logic [D-1:0] c_rca;     logic co_rca;
    // [1] carry_look_ahead_add
    logic [D-1:0] c_cla;     logic co_cla;
    // [2] block_carry_look_ahead_add
    logic [D-1:0] c_bcla;    logic co_bcla;
    // [3] carry_skip_add
    logic [D-1:0] c_cska;    logic co_cska;
    // [4] carry_save_add
    logic [D-1:0] c_csa;     logic co_csa;
    // [5] carry_select_add
    logic [D-1:0] c_csla;    logic co_csla;
    // [6] carry_look_ahead_generator
    logic [D-1:0] c_clag;    logic co_clag;
    // [7] kogge_stone_add
    logic [D-1:0] c_ksa;     logic co_ksa;
    // [8] brent_kung_add
    logic [D-1:0] c_bka;     logic co_bka;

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

endinterface : add_interface
