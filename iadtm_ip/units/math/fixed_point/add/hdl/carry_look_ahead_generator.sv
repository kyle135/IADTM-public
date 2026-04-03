//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   add
// Algorithm:   carry_look_ahead_generator
// Model:       DataFlow
// Description: D-bit carry-look-ahead adder using XOR-based propagate
//              equations. This is a behaviorally equivalent alternative to
//              carry_look_ahead_add, but written with explicit XOR operators
//              instead of the AND/OR/NOT decomposition used there.
//
//              Each carry is computed as:
//                carry[i+1] = g[i] | (p[i] & carry[i])
//              where g = a & b (generate) and p = a ^ b (propagate).
//
//              The sum is:
//                c[i] = p[i] ^ carry[i]
//
//              Synthesis tools may expand the carry equations into true
//              look-ahead logic depending on optimization settings.
//-----------------------------------------------------------------------------
`default_nettype none
module carry_look_ahead_generator
#(  //--------------------------//-----------------------------------------
    // Parameters               // Descriptions
    //--------------------------//-----------------------------------------
    parameter integer   D = 32  // Datapath width in bits
)  (//--------------------------//-----------------------------------------
    // Inputs                   // Descriptions
    //--------------------------//-----------------------------------------
    input  wire [D-1:0] a,      // Operand A
    input  wire [D-1:0] b,      // Operand B
    input  wire         ci,     // Carry in
    //--------------------------//---------------------------------------------
    // Outputs                  // Descriptions
    //--------------------------//---------------------------------------------
    output wire [D-1:0] c,      // Result
    output wire         co      // Carry out
);

    //-------------------------------------------------------------------------
    // Local Nets
    //-------------------------------------------------------------------------
    wire [D-1:0] g;             // Bit-level generate:  g[i] = a[i] & b[i]
    wire [D-1:0] p;             // Bit-level propagate: p[i] = a[i] ^ b[i]
    wire [D:0]   carry;         // Carry chain: carry[0]=ci, carry[D]=co

    //-------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-------------------------------------------------------------------------
    assign g = a & b;
    assign p = a ^ b;
    assign carry[0] = ci;

    //-------------------------------------------------------------------------
    // Module Instantiation  (generate-based CLA chain)
    //-------------------------------------------------------------------------
    genvar i;
    generate
        for (i = 0; i < D; i = i + 1) begin : CLA
            assign carry[i+1] = g[i] | (p[i] & carry[i]);
            assign c[i]       = p[i] ^ carry[i];
        end : CLA
    endgenerate

    assign co = carry[D];

    //-------------------------------------------------------------------------
    // Synchronous Logic
    //-------------------------------------------------------------------------

endmodule : carry_look_ahead_generator
`default_nettype wire
