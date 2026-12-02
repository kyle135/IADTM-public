//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   fixed_point_count_leading_zeros
// Modeling:    Structural
// Description: Integration wrapper for the count_leading_zeros IP. Counts the
//              number of consecutive 0-bits from the MSB of the D-bit input.
//
// Parameters:
//   D — Input width in bits (default 32).
//   C — Result width in bits (auto-derived: clog2(D+1), so the count can reach D;
//       with clog2(D) a count of 32 for D=32 wrapped to 0).
//
// Ports:
//   a [D-1:0] — Input vector
//   c [C-1:0] — Count of leading zeros
//
// Date:        2025-08-08
//-----------------------------------------------------------------------------
`default_nettype wire
import math_common_pkg::clog2;
module fixed_point_count_leading_zeros
#(  //------------------------------------------//---------------------------------------
    // Parameter(s)                             // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int D = 32,                       // Data path width in bits
    parameter int C = clog2(D+1)               // Result width in bits
)  (//------------------------------------------//---------------------------------------
    // Input(s)                                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [D-1:0] a,                      // Operand A
    //------------------------------------------//---------------------------------------
    // Output(s)                                // Descriptions
    //------------------------------------------//---------------------------------------
    output wire [C-1:0] c                       // Count of Leading Zeros
);

    //-----------------------------------------------------------------------------------
    // Local Net Declarations.
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Combinational Logic
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------

    count_leading_zeros                       //-------------------------------------------
    #(  //----------------------------------//-------------------------------------------
        // Parameter(s)                     // Descriptions
        //----------------------------------//-------------------------------------------
        .D          ( D                  )) // Integer Width in bits.
    u_count_leadingZeros                     //-------------------------------------------
    (   //----------------------------------//-------------------------------------------
        // Inputs                           // Direction, Size & Descriptions
        //----------------------------------//------------------------------------------
        .a          ( a                  ), // [I][N] Operand A
        //----------------------------------//-------------------------------------------
        // Outputs                          // Direction, Size & Descriptions
        //----------------------------------//-------------------------------------------
        .c          ( c                  ));// [O][R] Result of Count Leading Zeros

endmodule : fixed_point_count_leading_zeros
`default_nettype wire
