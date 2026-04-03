//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   add
// Algorithm:   block_carry_look_ahead_add
// Modeling:    Structural / Dataflow
// Description: D-bit blocked (two-level) carry-look-ahead adder.
//
//              Level 1 — Intra-block: Each block of B bits uses a flat CLA
//              to compute local sums and to generate block-level Generate (G)
//              and Propagate (P) signals.
//
//              Level 2 — Inter-block: A CLA chain across blocks computes
//              each block's carry-in from the block-level G and P signals.
//
//              Timing:   O(B + D/B)  — much faster than ripple O(D).
//              Area:     D generate/propagate cells + block CLA logic.
//              Default:  B = 4.
//
//              This module is referenced by the add.sv wrapper when
//              TOP = "block_carry_look_ahead_add".
//
//              Unlike ripple_carry_add, this module does not provide
//              signed_unsigned overflow detection — `co` is always the
//              raw (unsigned) carry-out from the MSB position.
//-----------------------------------------------------------------------------
`default_nettype none
module block_carry_look_ahead_add
#(  //--------------------------------------//---------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//---------------------------------
    parameter integer D     = 32,           // Datapath width in bits.
    parameter integer B     = 4             // Block size in bits.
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
    localparam integer NUM_BLOCKS = (D + B - 1) / B;

    // Bit-level generate & propagate (XOR-based propagate for sums)
    wire [D-1:0] g;                         // g[i] = a[i] & b[i]
    wire [D-1:0] p;                         // p[i] = a[i] ^ b[i]

    assign g = a & b;
    assign p = a ^ b;

    // Block-level generate & propagate
    wire [NUM_BLOCKS-1:0] block_g;
    wire [NUM_BLOCKS-1:0] block_p;

    // Inter-block carry chain (CLA at block level)
    wire [NUM_BLOCKS:0] block_carry;
    assign block_carry[0] = ci;

    //-------------------------------------------------------------------------
    // Combinational Logic
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Sequential Logic
    //-------------------------------------------------------------------------

    //-------------------------------------------------------------------------
    // Module Instantiation  (generate-based two-level CLA)
    //-------------------------------------------------------------------------
    genvar blk, j;
    generate
        for (blk = 0; blk < NUM_BLOCKS; blk = blk + 1) begin : CLA_BLOCK
            localparam integer LO    = blk * B;
            localparam integer BSIZE = (LO + B > D) ? (D - LO) : B;

            // ── Block-level generate (cascaded) ─────────────────────
            //   cumul_g[0]  = g[LO]
            //   cumul_g[j]  = g[LO+j] | (p[LO+j] & cumul_g[j-1])
            //   block_g     = cumul_g[BSIZE-1]
            wire [BSIZE-1:0] cumul_g;

            for (j = 0; j < BSIZE; j = j + 1) begin : CUM_G
                if (j == 0) begin : FIRST
                    assign cumul_g[0] = g[LO];
                end : FIRST
                else begin : REST
                    assign cumul_g[j] = g[LO + j] | (p[LO + j] & cumul_g[j - 1]);
                end : REST
            end : CUM_G

            assign block_g[blk] = cumul_g[BSIZE - 1];

            // ── Block-level propagate ───────────────────────────────
            assign block_p[blk] = &p[LO +: BSIZE];

            // ── Inter-block CLA carry ───────────────────────────────
            assign block_carry[blk + 1] = block_g[blk]
                                        | (block_p[blk] & block_carry[blk]);

            // ── Intra-block sum computation (local CLA) ─────────────
            wire [BSIZE:0] local_carry;
            assign local_carry[0] = block_carry[blk];

            for (j = 0; j < BSIZE; j = j + 1) begin : LOCAL_CLA
                assign local_carry[j + 1] = g[LO + j]
                                           | (p[LO + j] & local_carry[j]);
                assign c[LO + j] = p[LO + j] ^ local_carry[j];
            end : LOCAL_CLA
        end : CLA_BLOCK
    endgenerate

    assign co = block_carry[NUM_BLOCKS];

endmodule : block_carry_look_ahead_add
`default_nettype wire
