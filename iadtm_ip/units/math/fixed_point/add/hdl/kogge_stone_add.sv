//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   add
// Algorithm:   kogge_stone_add
// Modeling:    Dataflow (generate-based parallel-prefix tree)
// Description: D-bit Kogge-Stone parallel-prefix adder.
//
//              The Kogge-Stone network is the canonical parallel-prefix adder.
//              Every bit position receives its carry in O(log₂ D) stages by
//              combining generate (G) and propagate (P) signals across
//              exponentially growing distances in each stage.
//
//              Stage structure (D=8 example, distances 1,2,4,...):
//
//              Stage 0  (distance=1):
//                G[i] = g[i] | (p[i] & G_prev[i-1])    i ≥ 1
//                P[i] = p[i] & P_prev[i-1]             i ≥ 1
//
//              Stage 1  (distance=2):
//                G[i] = G_prev[i] | (P_prev[i] & G_prev[i-2])   i ≥ 2
//                P[i] = P_prev[i] & P_prev[i-2]                 i ≥ 2
//
//              ...continuing for ⌈log₂ D⌉ stages.
//
//              After all stages, carry[i+1] = G[i] (prefix generate for
//              bits 0..i given carry-in = ci).
//              Sum bit: c[i] = p[i] ^ carry[i]
//
//              Timing:   O(log₂ D)   — optimal depth
//              Area:     O(D log₂ D) — most wiring of any prefix adder
//              Wire fan-out grows with D (each stage fans out broadly)
//
//              D must be a power of 2 for a clean tree; non-power-of-2
//              values work correctly — unused upper nodes are harmless.
//-----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype wire
module kogge_stone_add
#(  //--------------------------------------//---------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//---------------------------------
    parameter integer D = 32               // Datapath width in bits
)  (//--------------------------------------//---------------------------------
    // Inputs                               // Descriptions
    //--------------------------------------//---------------------------------
    input  wire [D-1:0] a,                 // Operand A
    input  wire [D-1:0] b,                 // Operand B
    input  wire         ci,                // Carry in
    //--------------------------------------//---------------------------------
    // Outputs                              // Descriptions
    //--------------------------------------//---------------------------------
    output wire [D-1:0] c,                 // Result C
    output wire         co                 // Carry out
);

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------
    // We unroll 6 prefix stages (covers D ≤ 64).  For D=32 stages 0-4 are
    // active; stage 5 nodes pass through unchanged and are unused.
    localparam integer STAGES = 6;

    //-------------------------------------------------------------------------
    // Bit-level generate and propagate
    //   g[i] = a[i] & b[i]   (generates carry regardless of carry-in)
    //   p[i] = a[i] ^ b[i]   (propagates an incoming carry)
    //-------------------------------------------------------------------------
    wire [D-1:0] g;
    wire [D-1:0] p;
    assign g = a & b;
    assign p = a ^ b;

    //-------------------------------------------------------------------------
    // Prefix-tree wire planes  G[s][i], P[s][i]  (s=0..STAGES, i=0..D-1)
    //
    // Stage 0 seeds:  G[0][0] = g[0]|(p[0]&ci),  G[0][i]=g[i] for i>0
    //                 P[0][i] = p[i]
    //
    // Stage s (dist = 2^(s-1)):
    //   i >= dist: G[s][i] = G[s-1][i] | (P[s-1][i] & G[s-1][i-dist])
    //              P[s][i] = P[s-1][i] & P[s-1][i-dist]
    //   i <  dist: pass-through
    //
    // Flat naming: GS<s> / PS<s> for stage s.
    //-------------------------------------------------------------------------
    wire [D-1:0] GS0, PS0;
    wire [D-1:0] GS1, PS1;
    wire [D-1:0] GS2, PS2;
    wire [D-1:0] GS3, PS3;
    wire [D-1:0] GS4, PS4;
    wire [D-1:0] GS5, PS5;
    wire [D-1:0] GS6, PS6;

    // Stage 0 — seed (absorb ci into bit 0)
    assign GS0[0] = g[0] | (p[0] & ci);
    assign PS0[0] = p[0];
    genvar i0;
    generate
        for (i0 = 1; i0 < D; i0 = i0 + 1) begin : STAGE0
            assign GS0[i0] = g[i0];
            assign PS0[i0] = p[i0];
        end
    endgenerate

    // Macro-like task: each stage s with distance dist=2^(s-1)
    // Stage 1  dist=1
    genvar i1;
    generate
        for (i1 = 0; i1 < D; i1 = i1 + 1) begin : STAGE1
            if (i1 >= 1) begin : COMBINE
                assign GS1[i1] = GS0[i1] | (PS0[i1] & GS0[i1-1]);
                assign PS1[i1] = PS0[i1] & PS0[i1-1];
            end else begin : PASSTHRU
                assign GS1[i1] = GS0[i1];
                assign PS1[i1] = PS0[i1];
            end
        end
    endgenerate

    // Stage 2  dist=2
    genvar i2;
    generate
        for (i2 = 0; i2 < D; i2 = i2 + 1) begin : STAGE2
            if (i2 >= 2) begin : COMBINE
                assign GS2[i2] = GS1[i2] | (PS1[i2] & GS1[i2-2]);
                assign PS2[i2] = PS1[i2] & PS1[i2-2];
            end else begin : PASSTHRU
                assign GS2[i2] = GS1[i2];
                assign PS2[i2] = PS1[i2];
            end
        end
    endgenerate

    // Stage 3  dist=4
    genvar i3;
    generate
        for (i3 = 0; i3 < D; i3 = i3 + 1) begin : STAGE3
            if (i3 >= 4) begin : COMBINE
                assign GS3[i3] = GS2[i3] | (PS2[i3] & GS2[i3-4]);
                assign PS3[i3] = PS2[i3] & PS2[i3-4];
            end else begin : PASSTHRU
                assign GS3[i3] = GS2[i3];
                assign PS3[i3] = PS2[i3];
            end
        end
    endgenerate

    // Stage 4  dist=8
    genvar i4;
    generate
        for (i4 = 0; i4 < D; i4 = i4 + 1) begin : STAGE4
            if (i4 >= 8) begin : COMBINE
                assign GS4[i4] = GS3[i4] | (PS3[i4] & GS3[i4-8]);
                assign PS4[i4] = PS3[i4] & PS3[i4-8];
            end else begin : PASSTHRU
                assign GS4[i4] = GS3[i4];
                assign PS4[i4] = PS3[i4];
            end
        end
    endgenerate

    // Stage 5  dist=16
    genvar i5;
    generate
        for (i5 = 0; i5 < D; i5 = i5 + 1) begin : STAGE5
            if (i5 >= 16) begin : COMBINE
                assign GS5[i5] = GS4[i5] | (PS4[i5] & GS4[i5-16]);
                assign PS5[i5] = PS4[i5] & PS4[i5-16];
            end else begin : PASSTHRU
                assign GS5[i5] = GS4[i5];
                assign PS5[i5] = PS4[i5];
            end
        end
    endgenerate

    // Stage 6  dist=32  (pass-through for D<=32; active for D=33..64)
    genvar i6;
    generate
        for (i6 = 0; i6 < D; i6 = i6 + 1) begin : STAGE6
            if (i6 >= 32) begin : COMBINE
                assign GS6[i6] = GS5[i6] | (PS5[i6] & GS5[i6-32]);
                assign PS6[i6] = PS5[i6] & PS5[i6-32];
            end else begin : PASSTHRU
                assign GS6[i6] = GS5[i6];
                assign PS6[i6] = PS5[i6];
            end
        end
    endgenerate

    //-------------------------------------------------------------------------
    // Final prefix results (use GS6 — all active stages have propagated)
    //   carry[i] = GS6[i-1] for i>=1,  carry[0] = ci
    //   c[i]     = p[i] ^ carry[i]
    //   co       = GS6[D-1]
    //-------------------------------------------------------------------------
    wire [D-1:0] carry;
    assign carry[0] = ci;
    genvar ci_;
    generate
        for (ci_ = 1; ci_ < D; ci_ = ci_ + 1) begin : CARRY_EXTRACT
            assign carry[ci_] = GS6[ci_ - 1];
        end
    endgenerate

    genvar si;
    generate
        for (si = 0; si < D; si = si + 1) begin : SUM_EXTRACT
            assign c[si] = p[si] ^ carry[si];
        end
    endgenerate

    assign co = GS6[D-1];

endmodule : kogge_stone_add
`default_nettype wire
