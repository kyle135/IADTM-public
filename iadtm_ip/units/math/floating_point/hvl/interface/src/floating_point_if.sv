//---------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  floating_point_if
// Description:  UVM SystemVerilog interface for floating_point top-level
//               verification.  Bundles all DUT ports (op, a, b, result,
//               exception flags, and comparison outputs) with interface tasks
//               for driving inputs and capturing outputs.
//---------------------------------------------------------------------------
`timescale 1ns/1ns
interface floating_point_if
#(  //----------------------------------//-----------------------------------------
    // Parameters                       // Description(s)
    //----------------------------------//-----------------------------------------
    parameter integer D = 32            // Operand / result width in bits (IEEE 754 SP)
)(
    input wire clk                      // Test clock (combinational DUT — used for sampling)
);

    //---------------------------------------------------------------------------
    // Op encoding constants (matches floating_point.sv localparams)
    //---------------------------------------------------------------------------
    localparam logic [2:0] FP_ADD = 3'b000;
    localparam logic [2:0] FP_SUB = 3'b001;
    localparam logic [2:0] FP_MUL = 3'b010;
    localparam logic [2:0] FP_DIV = 3'b011;
    localparam logic [2:0] FP_CMP = 3'b100;

    //---------------------------------------------------------------------------
    // Interface Signals
    //---------------------------------------------------------------------------
    // Inputs
    logic [2:0]   op;          // Operation selector
    logic [D-1:0] a;           // Operand A
    logic [D-1:0] b;           // Operand B
    // Arithmetic output
    logic [D-1:0] result;      // Muxed arithmetic result
    // Exception flags
    logic         overflow;
    logic         underflow;
    logic         invalid;
    logic         div_by_zero;
    // Comparison outputs
    logic         gt;
    logic         eq;
    logic         lt;
    logic         unordered;

    //---------------------------------------------------------------------------
    // Interface Tasks
    //---------------------------------------------------------------------------
    task drive_inputs;
    input logic [2:0]   i_op;
    input logic [D-1:0] i_a;
    input logic [D-1:0] i_b;
    begin
        op = i_op;
        a  = i_a;
        b  = i_b;
    end
    endtask : drive_inputs

    task capture_inputs;
    output logic [2:0]   o_op;
    output logic [D-1:0] o_a;
    output logic [D-1:0] o_b;
    begin
        #1ns;
        o_op = op;
        o_a  = a;
        o_b  = b;
    end
    endtask : capture_inputs

    task capture_outputs;
    output logic [D-1:0] o_result;
    output logic         o_overflow;
    output logic         o_underflow;
    output logic         o_invalid;
    output logic         o_div_by_zero;
    output logic         o_gt;
    output logic         o_eq;
    output logic         o_lt;
    output logic         o_unordered;
    begin
        #1ns;
        o_result      = result;
        o_overflow    = overflow;
        o_underflow   = underflow;
        o_invalid     = invalid;
        o_div_by_zero = div_by_zero;
        o_gt          = gt;
        o_eq          = eq;
        o_lt          = lt;
        o_unordered   = unordered;
    end
    endtask : capture_outputs

endinterface : floating_point_if
