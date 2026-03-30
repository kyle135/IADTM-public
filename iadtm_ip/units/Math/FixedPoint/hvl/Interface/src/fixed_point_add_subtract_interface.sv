// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : fixed_point_add_subtract_interface                                ║
// ║ Description : SystemVerilog interface for the fixed_point_add_subtract DUT.    ║
// ║               Bundles all stimulus and result signals and provides a        ║
// ║               drive_inputs task.                                            ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
interface fixed_point_add_subtract_interface;
    parameter int D = 32;

    logic         subtract;
    logic [D-1:0] a;
    logic [D-1:0] b;
    logic         ci;
    logic         signed_unsigned;
    logic [D-1:0] c;
    logic         co;

    task drive_inputs(
        input logic         _subtract,
        input logic [D-1:0] _a,
        input logic [D-1:0] _b,
        input logic         _ci,
        input logic         _su
    );
        subtract        = _subtract;
        a               = _a;
        b               = _b;
        ci              = _ci;
        signed_unsigned = _su;
    endtask
endinterface
