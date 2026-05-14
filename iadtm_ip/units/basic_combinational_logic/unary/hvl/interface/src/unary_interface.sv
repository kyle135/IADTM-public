//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is
//               licensed under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:      BasicCombinationalLogic
// Unit Name:    Unary
// Module Name:  unary_interface
// Description:  Interface for n-bit unary reduction operators. Drives a single
//               input vector `a` and captures a 1-bit reduction result `c`.
//-----------------------------------------------------------------------------
interface unary_interface;

    parameter integer N = 32;
    //-------------------------------------------------------------------------
    // Interface Attributes
    //-------------------------------------------------------------------------
    // Internal Signals that connect to the DUT
    logic [N-1:0] a;
    logic         c;

    //-------------------------------------------------------------------------
    // Interface Tasks
    //-------------------------------------------------------------------------
    task drive_inputs;
        input logic [N-1:0] _a;
        begin
            a = _a;
        end
    endtask : drive_inputs

    task capture_outputs;
        output logic _c;
        begin
            _c = c;
        end
    endtask : capture_outputs

endinterface : unary_interface

//-----------------------------------------------------------------------------
// Revision History
//   v1.0  2026-05-14  934f18b  KDG  Initial release. Single-vector input
//                                   interface for unary reduction operators.
//-----------------------------------------------------------------------------
