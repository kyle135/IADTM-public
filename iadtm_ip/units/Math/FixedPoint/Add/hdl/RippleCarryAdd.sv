//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     FixedPointArithmetic
// Unit Name:   AddS
// Algorithm:   RippleCarryAdd
// Model:       Behavioral, Dataflow, Structural
// Description:
//-----------------------------------------------------------------------------
`default_nettype none
module RippleCarryAdd
#(  //--------------------------------------//---------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//---------------------------------
    parameter integer D     = 32            // Datapath width in bits.
)  (//--------------------------------------//---------------------------------
    // Inputs                               // Descriptions
    //--------------------------------------//---------------------------------
    input  wire [D-1:0] a,                  // Operand A
    input  wire [D-1:0] b,                  // Operand B
    input  wire         ci,                 // Carry in
    input  wire         signed_unsigned,    // Signed/unsigned indicator
    //--------------------------------------//---------------------------------
    // Outputs                              // Descriptions
    //--------------------------------------//---------------------------------
    output reg  [D-1:0] c,                  // Result C
    output wire         co                  // Carry out
);

    //-------------------------------------------------------------------------
    // Local Nets
    //-------------------------------------------------------------------------
    logic [D-1:0] cx;                       // Internal carry chain
    wire          cox;                      // Internal carry out
    wire          signed_overflow;          // Signed overflow flag
    wire          unsigned_overflow;        // Unsigned overflow flag

    //-------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-------------------------------------------------------------------------
    assign signed_overflow = (((a ^ b) & 32'h80000000) == 0) && (((a ^ c) & 32'h80000000) != 0);
    assign unsigned_overflow = cox;
    assign co = signed_unsigned ? signed_overflow : unsigned_overflow;
    //-------------------------------------------------------------------------
    // Synchronous Logic
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Module Instantiation
    //-------------------------------------------------------------------------
    genvar i;
    generate for (i = 0; i < D; i = i + 1) begin : STRUCTURAL_GENERATION
        if (i == 0) begin : FIRST_BIT
            FullAdd U_FullAdd
            (   .a   ( a[i]     ), // [I][1] Operand A
                .b   ( b[i]     ), // [I][1] Operand B
                .ci  ( ci       ), // [I][1] Carry In
                .c   ( c[i]     ), // [O][1] Sum
                .co  ( cx[i]    ));// [O][1] Carry Out
        end else if (i == D-1) begin : LAST_BIT
            FullAdd U_FullAdd
            (   .a   ( a[i]     ), // [I][1] Operand A
                .b   ( b[i]     ), // [I][1] Operand B
                .ci  ( cx[i-1]  ), // [I][1] Carry In
                .c   ( c[i]     ), // [O][1] Sum
                .co  ( cox      ));// [O][1] Carry Out
        end else begin : MIDDLE_BITS
            FullAdd U_FullAdd
            (   .a   ( a[i]     ), // [I][1] Operand A
                .b   ( b[i]     ), // [I][1] Operand B
                .ci  ( cx[i-1]  ), // [I][1] Carry In
                .c   ( c[i]     ), // [O][1] Sum
                .co  ( cx[i]    ));// [O][1] Carry Out
        end
    end endgenerate

endmodule : RippleCarryAdd
`default_nettype wire
