//-----------------------------------------------------------------------------
// Licensing:   Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Author:      Kyle D. Gilsdorf
// IP Name:     fixed_point_arithmetic
// Unit Name:   add
// Algorithm:   carry_look_ahead_generator
// Model:       DataFlow
// Description: D-bit carry-look-ahead adder: a tree of four-way look-ahead
//              groups, for any D. Same results as carry_look_ahead_add, whose
//              carries pass from bit to bit.
//
//              Bit i generates g = a & b and propagates p = a ^ b. Every four
//              bits, then every four groups, combine into one group generate
//              and propagate, ceil(log4(D)) levels up; the carries come back
//              down the same tree. The sum is c[i] = p[i] ^ (carry into bit i).
//              At D = 32 a carry passes at most three levels up and three down.
//-----------------------------------------------------------------------------
`default_nettype wire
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
    // Local Parameters
    //-------------------------------------------------------------------------
    localparam integer L = ($clog2(D) + 1) / 2; // Look-ahead levels: ceil(log4(D))
    localparam integer W = 1 << (2 * L);        // D rounded up to a power of 4

    //-------------------------------------------------------------------------
    // Local Nets: level 0 is the bits, a group at level l spans 4**l of them.
    // Level l uses the low W / 4**l bits of its vectors.
    //-------------------------------------------------------------------------
    wire [W-1:0] g    [0:L];    // Group generate:  a carry out whatever comes in
    wire [W-1:0] p    [0:L];    // Group propagate: the carry in goes through
    wire [W-1:0] cin  [0:L];    // Carry into the group

    //-------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-------------------------------------------------------------------------
    genvar i, l;
    generate
        // Bits. Those past D only pass the carry on, so co is the top group's carry.
        for (i = 0; i < W; i = i + 1) begin : BIT
            if (i < D) begin : USED
                assign g[0][i] = a[i] & b[i];
                assign p[0][i] = a[i] ^ b[i];
                assign c[i]    = p[0][i] ^ cin[0][i];
            end : USED
            else begin : PAD
                assign g[0][i] = 1'b0;
                assign p[0][i] = 1'b1;
            end : PAD
        end : BIT

        // Each group of four at level l - 1 is one bit of level l. Its generate and
        // propagate go up the tree and its members' carries come down, each in one
        // sum of products, so no carry waits for its neighbour's.
        for (l = 1; l <= L; l = l + 1) begin : LEVEL
            for (i = 0; i < W; i = i + 1) begin : GROUP
                if (i < (W >> (2 * l))) begin : USED
                    wire [3:0] gm = g[l-1][4*i +: 4];   // Members' generates
                    wire [3:0] pm = p[l-1][4*i +: 4];   // Members' propagates
                    wire       cg = cin[l][i];          // Carry into the group
                    assign g[l][i] = gm[3] | (pm[3] & gm[2]) | (pm[3] & pm[2] & gm[1])
                                   | (pm[3] & pm[2] & pm[1] & gm[0]);
                    assign p[l][i] = &pm;
                    assign cin[l-1][4*i  ] = cg;
                    assign cin[l-1][4*i+1] = gm[0] | (pm[0] & cg);
                    assign cin[l-1][4*i+2] = gm[1] | (pm[1] & gm[0]) | (pm[1] & pm[0] & cg);
                    assign cin[l-1][4*i+3] = gm[2] | (pm[2] & gm[1]) | (pm[2] & pm[1] & gm[0])
                                           | (pm[2] & pm[1] & pm[0] & cg);
                end : USED
                else begin : UNUSED
                    assign g[l][i]   = 1'b0;
                    assign p[l][i]   = 1'b0;
                    assign cin[l][i] = 1'b0;
                end : UNUSED
            end : GROUP
        end : LEVEL
    endgenerate

    assign cin[L][0] = ci;
    assign co        = g[L][0] | (p[L][0] & ci);

endmodule : carry_look_ahead_generator
`default_nettype wire
