//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     FixedPointArithmetic
// Unit Name:   Add
// Algorithm:   ReducedFullAdd
// Modeling:    Behavioral, Dataflow, Structural
// Description: 
//-----------------------------------------------------------------------------
`default_nettype none
module ReducedFullAdd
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

    //-------------------------------------------------------------------------
    // Synchronous Logic
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Module Instantiation
    //-------------------------------------------------------------------------


endmodule : ReducedFullAdd
`default_nettype wire
