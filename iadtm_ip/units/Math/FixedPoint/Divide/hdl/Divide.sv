//---------------------------------------------------------------------------------------
//  File:        Divide.sv
//  Module:      Divide
//  Description: Parameterized divider supporting signed and unsigned operations.
//               Performs division using SystemVerilog operators, with result width R.
//
//  Parameters:  N                - Data path width in bits (default: 32)
//               R                - Result width in bits (default: 2*N)
//               TOP              - Modeling technique (default: "RTL")
//  Inputs:      a, b [N-1:0]     - Operands
//               signed_unsigned  - 1 for signed, 0 for unsigned division
//  Outputs:     c [R-1:0]        - Result
//
//  Copyright (c) 2025 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  Date:        2025-08-08
//---------------------------------------------------------------------------------------

`default_nettype none
module Divide
#(  //----------------------------------//---------------------------------
    // Parameter(s)                     // Description(s)
    //----------------------------------//---------------------------------
    parameter integer D   = 32,         // Data Path width in bits.
    parameter integer R   = 2 * D,      // Result width for division
    parameter string  TOP = "RTL"       // Modeling Technique
)  (//----------------------------------//---------------------------------
    // Inputs                           // Description(s)
    //----------------------------------//---------------------------------
    input  wire [D-1:0] a,              // Operand A
    input  wire [D-1:0] b,              // Operand B
    input  wire         signed_unsigned,// Signed/Unsigned flag
    //----------------------------------//--------------------------------
    // Outputs                          // Description(s)
    //----------------------------------//--------------------------------
    output reg  [R-1:0] c
);

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Type definitions
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-------------------------------------------------------------------------
    always_comb
        if (signed_unsigned) begin : SIGNED_DIVISION
            c = $signed(a) / $signed(b);
        end : SIGNED_DIVISION
        else begin : UNSIGNED_DIVISION
            c = a / b;
        end : UNSIGNED_DIVISION

    //-------------------------------------------------------------------------
    // Sequential Logic
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Module Instances
    //-------------------------------------------------------------------------


endmodule : Divide
`default_nettype wire
