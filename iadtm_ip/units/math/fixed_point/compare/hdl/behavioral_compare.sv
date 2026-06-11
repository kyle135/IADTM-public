//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   compare
// Algorithm:   behavioral_compare
// Modeling:    Dataflow (synthesis operators)
// Description: Parameterised D-bit comparator using SystemVerilog relational
//              operators. Synthesis maps these to a subtraction or prefix-tree
//              automatically depending on the tool and target library.
//-----------------------------------------------------------------------------

`default_nettype wire
module behavioral_compare
#(  //----------------------------------//-------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//-------------------------------------
    parameter int D = 32                // Input width in bits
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

endmodule : behavioral_compare
`default_nettype wire