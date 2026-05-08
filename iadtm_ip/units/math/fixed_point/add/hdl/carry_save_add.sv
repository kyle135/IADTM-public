//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   add
// Algorithm:   carry_save_add
// Modeling:    Structural
// Description: D-bit ripple-carry adder built from reduced_full_add cells.
//              Functionally identical to ripple_carry_add, but uses only AND,
//              OR, and NOT gates (via reduced_full_add) instead of XOR-based
//              full_add/half_add cells. This makes it suitable for gate-
//              libraries or technologies where XOR is expensive.
//
//              With only two operand inputs, there is no multi-operand
//              carry-save reduction to perform; instead this module serves
//              as a structural showcase of the reduced_full_add primitive
//              chained into a full-width adder.
//
//              Complexity: O(D) gate delay (ripple).
//-----------------------------------------------------------------------------
`default_nettype wire
module carry_save_add
#(  //--------------------------------------//---------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//---------------------------------
    parameter int       D = 32              // Datapath width in bits.
)  (//--------------------------------------//---------------------------------
    // Inputs                               // Descriptions
    //--------------------------------------//---------------------------------
    input  wire [D-1:0] a,                  // Operand A
    input  wire [D-1:0] b,                  // Operand B
    input  wire         ci,                 // Carry in
    //--------------------------------------//---------------------------------
    // Outputs                              // Descriptions
    //--------------------------------------//---------------------------------
    output wire [D-1:0] c,                  // Result C
    output wire         co                  // Carry out
);

    //-------------------------------------------------------------------------
    // Local Nets
    //-------------------------------------------------------------------------
    wire [D:0] carry;
    assign carry[0] = ci;

    //-------------------------------------------------------------------------
    // Combinational Logic
    //-------------------------------------------------------------------------
    
    //-------------------------------------------------------------------------
    // Sequential Logic
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Module Instantiation
    //-------------------------------------------------------------------------
    genvar i;
    generate
        for (i = 0; i < D; i = i + 1) begin : RFA_CHAIN
            reduced_full_add u_rfa (
                .a  ( a[i]       ),
                .b  ( b[i]       ),
                .ci ( carry[i]   ),
                .c  ( c[i]       ),
                .co ( carry[i+1] )
            );
        end : RFA_CHAIN
    endgenerate

    assign co = carry[D];

endmodule : carry_save_add
`default_nettype wire
