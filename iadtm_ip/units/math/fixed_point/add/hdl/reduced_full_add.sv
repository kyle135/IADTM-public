//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   add
// Algorithm:   reduced_full_add
// Modeling:    Dataflow (AND/OR/NOT only — no XOR gate)
// Description: 1-bit full adder implemented using only AND, OR, and NOT gates.
//              Functionally identical to full_add / half_add, but avoids XOR
//              primitives. Useful as a building block for carry-save arrays
//              where XOR gates are expensive or unavailable.
//
//              equations:
//                cg  = a & b                       (carry generate)
//                cp  = a | b                       (carry propagate)
//                pre = ~cg & cp                     (= a XOR b, via AND/OR/NOT)
//                c   = ~(pre & ci) & (pre | ci)     (= pre XOR ci = a^b^ci)
//                co  = cg | (pre & ci)              (= (a&b) | ((a^b)&ci))
//
// Bugs Fixed (2026-02-25):
//   1. co output was never assigned — always X.
//
//-----------------------------------------------------------------------------
`default_nettype wire
module reduced_full_add
(   //--------------------------------------//---------------------------------
    // Inputs                               // Descriptions
    //--------------------------------------//---------------------------------
    input  wire a,                          // Operand A
    input  wire b,                          // Operand B
    input  wire ci,                         // Carry in
    //--------------------------------------//---------------------------------
    // Outputs                              // Descriptions
    //--------------------------------------//---------------------------------
    output reg  c,                          // Result C
    output reg  co                          // Carry out
);
    
    //-------------------------------------------------------------------------
    // Local Nets
    //-------------------------------------------------------------------------
    logic cg;
    logic cp;
    logic not_cg;
    logic pre;
    logic pre_and_ci;
    logic pre_or_ci;
    logic not_pre_and_ci;

    //-------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-------------------------------------------------------------------------
    always@* cg              = a & b;
    always@* cp              = a | b;
    always@* not_cg          = ~cg;
    always@* pre             = not_cg & cp;

    always@* pre_and_ci     = pre & ci;
    always@* pre_or_ci      = pre | ci;
    always@* not_pre_and_ci = ~pre_and_ci;
    always@* c               = not_pre_and_ci & pre_or_ci;
    always@* co              = cg | pre_and_ci;

    //-------------------------------------------------------------------------
    // Synchronous Logic
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Module Instantiation
    //-------------------------------------------------------------------------


endmodule : reduced_full_add
`default_nettype wire
