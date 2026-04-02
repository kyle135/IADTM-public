//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   add
// Algorithm:   ripple_carry_add
// Modeling:    Structural
// Description: D-bit ripple-carry adder built from a chain of full_add cells.
//              Each bit's carry-out feeds the next bit's carry-in, forming
//              the simplest (but slowest, O(D)) adder topology.
//
//              The `signed_unsigned` input selects how `co` is interpreted:
//                0 → unsigned overflow (raw carry-out from MSB)
//                1 → signed overflow   (two's complement overflow detection)
//
// Bugs Fixed (2026-02-25):
//   1. Signed overflow used hardcoded 32'h80000000 — broke for D≠32.
//      Now uses parameterized MSB mask.
//
//-----------------------------------------------------------------------------
`default_nettype none
module ripple_carry_add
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
    assign signed_overflow = (a[D-1] == b[D-1]) && (a[D-1] != c[D-1]);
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
            full_add U_FullAdd
            (   .a   ( a[i]     ), // [I][1] Operand A
                .b   ( b[i]     ), // [I][1] Operand B
                .ci  ( ci       ), // [I][1] Carry In
                .c   ( c[i]     ), // [O][1] Sum
                .co  ( cx[i]    ));// [O][1] Carry Out
        end else if (i == D-1) begin : LAST_BIT
            full_add U_FullAdd
            (   .a   ( a[i]     ), // [I][1] Operand A
                .b   ( b[i]     ), // [I][1] Operand B
                .ci  ( cx[i-1]  ), // [I][1] Carry In
                .c   ( c[i]     ), // [O][1] Sum
                .co  ( cox      ));// [O][1] Carry Out
        end else begin : MIDDLE_BITS
            full_add U_FullAdd
            (   .a   ( a[i]     ), // [I][1] Operand A
                .b   ( b[i]     ), // [I][1] Operand B
                .ci  ( cx[i-1]  ), // [I][1] Carry In
                .c   ( c[i]     ), // [O][1] Sum
                .co  ( cx[i]    ));// [O][1] Carry Out
        end
    end endgenerate

endmodule : ripple_carry_add
`default_nettype wire
