//---------------------------------------------------------------------------------------
//  File:        Compare.sv
//  Module:      Compare
//  Description: Parameterized N-bit comparator. Compares two N-bit input vectors and
//               outputs greater-than, equal, and less-than flags.
//
//  Parameters:  N                - Input width in bits (default: 32)
//               S                - Output width in bits (log2(N))
//  Inputs:      a [N-1:0]        - First input vector
//               b [N-1:0]        - Second input vector
//  Outputs:     gt               - 1 if a > b
//               eq               - 1 if a == b
//               lt               - 1 if a < b
//
//  Copyright (c) 2025 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  Date:        2025-08-08
//---------------------------------------------------------------------------------------

`default_nettype none
module Compare
#(  //----------------------------------//-------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//-------------------------------------
    parameter int D = 32,               // Input width in bits
    parameter int S = $clog2(D)         // Output width in bits
)  (//----------------------------------//-------------------------------------
    // Inputs                           // Descriptions
    //----------------------------------//-------------------------------------
    input  wire [D-1:0] a,              // Input vector
    input  wire [D-1:0] b,              // Input vector
    input  wire         signed_unsigned,// Signed comparison
    //----------------------------------//-------------------------------------
    // Outputs                          // Descriptions
    //----------------------------------//-------------------------------------
    output wire         gt,             // Greater than
    output wire         eq,             // Equal
    output wire         lt              // Less than 
);

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Type defintions
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Continuous assignment and combinational logic
    //-------------------------------------------------------------------------
    assign gt = signed_unsigned ? $signed(a) > $signed(b) : a > b;
    assign eq = signed_unsigned ? $signed(a) == $signed(b) : a == b;
    assign lt = signed_unsigned ? $signed(a) < $signed(b) : a < b;

    //-------------------------------------------------------------------------
    // Sequential Logic
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Module Instantiation
    //-------------------------------------------------------------------------

endmodule : Compare
`default_nettype wire