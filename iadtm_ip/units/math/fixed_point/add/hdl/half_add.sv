//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   add
// Algorithm:   half_add
// Modeling:    Dataflow (gate-level)
// Description: 1-bit half adder. Computes sum (XOR) and carry (AND) of two
//              single-bit inputs using AND/OR/NOT decomposition for sum:
//                c  = ~a & b | a & ~b    (equivalent to a ^ b)
//                co = a & b

//       Half add
// .---.---.---.----.
// | A | B | C | Co |
// :---+---+---+----:
// | 0 | 0 | 0 | 0  |
// | 0 | 1 | 1 | 0  |
// | 1 | 0 | 1 | 0  |
// | 1 | 1 | 0 | 1  |
// '---'---'---'----'
// Truth Table for Half add
// .----.----.----.   C = ¬A·B + A·¬B   .-----.----.----.  Co   A·B
// |  C | ~B |  B |   C = A ^ B         | Co  | ~B |  B |
// :----+----+----:                     :-----+----+----:
// | ~A |  0 |  1 |                     | ~A  |  0 |  0 |
// |  A |  1 |  0 |                     |  A  |  0 |  1 |
// '----'----'----'                     '-----'----'----'
// 
// 
//-----------------------------------------------------------------------------
`default_nettype wire
module half_add
(   //--------------------------------------//---------------------------------
    // Inputs                               // Descriptions
    //--------------------------------------//---------------------------------
    input  wire a,                          // Operand A
    input  wire b,                          // Operand B
    //--------------------------------------//---------------------------------
    // Outputs                              // Descriptions
    //--------------------------------------//---------------------------------
    output wire c,                          // Result C
    output wire co                          // Carry out
);
    
    //-------------------------------------------------------------------------
    // Local Nets
    //-------------------------------------------------------------------------
    wire not_b;
    wire not_a;
    wire not_a_and_b;
    wire a_and_not_b;

    //-------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-------------------------------------------------------------------------
    assign not_a       = ~a;
    assign not_b       = ~b;
    assign not_a_and_b = not_a & b;
    assign a_and_not_b = a & not_b;
    assign c           = not_a_and_b | a_and_not_b;
    assign co          = a & b;

    //-------------------------------------------------------------------------
    // Synchronous Logic
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Module Instantiation
    //-------------------------------------------------------------------------

endmodule : half_add
`default_nettype wire
