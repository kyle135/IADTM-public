// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : fixed_point_count_leading_interface                               ║
// ║ Description : SystemVerilog interface for the fixed_point_count_leading DUTs.  ║
// ║               Bundles the shared stimulus input and per-module result       ║
// ║               outputs. Both fixed_point_count_leading_zeros and                 ║
// ║               fixed_point_count_leading_ones receive the same input; the        ║
// ║               monitor captures each module's output independently.         ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
//-----------------------------------------------------------------------------
// Licensing:   Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
interface fixed_point_count_leading_interface;

    parameter int D = 32;
    parameter int C = $clog2(D+1);

    //-------------------------------------------------------------------------
    // Stimulus Signals
    //-------------------------------------------------------------------------
    logic [D-1:0] a;

    //-------------------------------------------------------------------------
    // DUT Outputs — one per module
    //-------------------------------------------------------------------------
    logic [C-1:0] c_clz;    // fixed_point_count_leading_zeros output
    logic [C-1:0] c_clo;    // fixed_point_count_leading_ones  output

    //-------------------------------------------------------------------------
    // Interface Tasks
    //-------------------------------------------------------------------------
    task drive_inputs(
        input logic [D-1:0] _a
    );
        a = _a;
    endtask : drive_inputs

endinterface : fixed_point_count_leading_interface
