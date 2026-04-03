// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : shift_rotate_interface                                          ║
// ║ Description : SystemVerilog interface for the shift_rotate DUT. Bundles all   ║
// ║               stimulus and result signals and provides a drive_inputs task.  ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
interface shift_rotate_interface #(parameter int D = 32, parameter int S = $clog2(D));
    logic [D-1:0] a;
    logic         shift_direction;
    logic [S-1:0] shift_amount;
    logic [  1:0] shift_type;
    logic [D-1:0] c;

    task drive_inputs(
        input logic [D-1:0] _a,
        input logic         _shift_direction,
        input logic [S-1:0] _shift_amount,
        input logic [  1:0] _shift_type
    );
        a               = _a;
        shift_direction = _shift_direction;
        shift_amount    = _shift_amount;
        shift_type      = _shift_type;
    endtask
endinterface
