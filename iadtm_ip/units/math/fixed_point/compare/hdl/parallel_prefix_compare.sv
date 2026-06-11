//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   compare
// Algorithm:   parallel_prefix_compare
// Modeling:    Dataflow (Kogge-Stone-style prefix tree)
// Description: D-bit comparator using a parallel-prefix (Kogge-Stone) tree
//              for O(log₂ D) critical-path depth.
//
//              Algorithm
//              ─────────
//              Define per-bit primitives (scanning from MSB down to LSB):
//                G[i] = a_u[i] & ~b_u[i]   "bit i: a greater than b"
//                E[i] = ~(a_u[i] ^ b_u[i]) "bit i: a equal to b"
//
//              Prefix operator (combines a group covering [D-1:i] with the
//              group covering [D-1:j] where j < i, i.e. j is less significant):
//                G_combined = G_hi | (E_hi & G_lo)
//                E_combined = E_hi & E_lo
//
//              The prefix scans from MSB (bit D-1) downward to bit 0.
//              After ⌈log₂ D⌉ stages each node covers all bits from D-1
//              down to itself:
//                gt (unsigned) = G_final[0]   (all D bits considered)
//                eq            = E_final[0]
//                lt            = !gt && !eq
//
//              Signed comparison (signed_unsigned = 1):
//                Flip both MSBs before comparison:
//                  a_u = {~a[D-1], a[D-2:0]}
//                  b_u = {~b[D-1], b[D-2:0]}
//                This remaps two's-complement ordering to unsigned ordering:
//                  negatives  (MSB=1 → flipped 0) map below positives.
//                The unsigned prefix then gives the correct signed result.
//
//              Timing:  O(log₂ D) — 6 stages covers D ≤ 64.
//              Area:    O(D log₂ D) — same wire density as Kogge-Stone adder.
//
//              Stage distances (same as Kogge-Stone adder, but going up):
//                Stage 1: dist=1   Stage 2: dist=2   Stage 3: dist=4
//                Stage 4: dist=8   Stage 5: dist=16  Stage 6: dist=32
//-----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype wire
module parallel_prefix_compare
#(  //--------------------------------------//---------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//---------------------------------
    parameter integer D = 32               // Input width in bits
)  (//--------------------------------------//---------------------------------
    // Inputs                               // Descriptions
    //--------------------------------------//---------------------------------
    input  wire [D-1:0] a,                 // First  input operand
    input  wire [D-1:0] b,                 // Second input operand
    input  wire         signed_unsigned,   // 0 = unsigned, 1 = signed
    //--------------------------------------//---------------------------------
    // Outputs                              // Descriptions
    //--------------------------------------//---------------------------------
    output wire         gt,                // Greater-than flag
    output wire         eq,                // Equal flag
    output wire         lt                 // Less-than flag
);

    //-------------------------------------------------------------------------
    // Sign-adjust inputs
    //   Unsigned: use a, b unchanged.
    //   Signed:   flip MSB of both operands to convert two's-complement
    //             ordering into unsigned ordering.
    //-------------------------------------------------------------------------
    wire [D-1:0] au;
    wire [D-1:0] bu;
    assign au = signed_unsigned ? {~a[D-1], a[D-2:0]} : a;
    assign bu = signed_unsigned ? {~b[D-1], b[D-2:0]} : b;

    //-------------------------------------------------------------------------
    // Bit-level generate (gt) and equal primitives
    //   G0[i] = au[i] & ~bu[i]   "at bit i, a > b"
    //   E0[i] = ~(au[i] ^ bu[i]) "at bit i, a == b"
    //-------------------------------------------------------------------------
    wire [D-1:0] G0;
    wire [D-1:0] E0;
    assign G0 = au & ~bu;
    assign E0 = ~(au ^ bu);

    //-------------------------------------------------------------------------
    // Prefix tree — 6 unrolled stages, distance doubles each stage.
    //
    // Direction: each bit i combines with bit (i + dist) — the MORE-significant
    // neighbour — so after all stages, G_final[0] / E_final[0] encode the
    // comparison result over all D bits.
    //
    // Stage s  combines with distance d = 2^(s-1): 1, 2, 4, 8, 16, 32.
    // If (i + d) >= D there is no more-significant neighbour → pass-through.
    //
    // Operator:  G_out = G_lo | (E_lo & G_hi)   (lo = bit i, hi = bit i+d)
    //            E_out = E_lo & E_hi
    //-------------------------------------------------------------------------

    // Stage 1  dist=1
    wire [D-1:0] G1, E1;
    genvar s1;
    generate
        for (s1 = 0; s1 < D; s1 = s1 + 1) begin : STAGE1
            if (s1 + 1 < D) begin : COMBINE
                // i+1 is more significant → it has priority
                assign G1[s1] = G0[s1+1] | (E0[s1+1] & G0[s1]);
                assign E1[s1] = E0[s1+1] & E0[s1];
            end else begin : PASSTHRU
                assign G1[s1] = G0[s1];
                assign E1[s1] = E0[s1];
            end
        end
    endgenerate

    // Stage 2  dist=2
    wire [D-1:0] G2, E2;
    genvar s2;
    generate
        for (s2 = 0; s2 < D; s2 = s2 + 1) begin : STAGE2
            if (s2 + 2 < D) begin : COMBINE
                assign G2[s2] = G1[s2+2] | (E1[s2+2] & G1[s2]);
                assign E2[s2] = E1[s2+2] & E1[s2];
            end else begin : PASSTHRU
                assign G2[s2] = G1[s2];
                assign E2[s2] = E1[s2];
            end
        end
    endgenerate

    // Stage 3  dist=4
    wire [D-1:0] G3, E3;
    genvar s3;
    generate
        for (s3 = 0; s3 < D; s3 = s3 + 1) begin : STAGE3
            if (s3 + 4 < D) begin : COMBINE
                assign G3[s3] = G2[s3+4] | (E2[s3+4] & G2[s3]);
                assign E3[s3] = E2[s3+4] & E2[s3];
            end else begin : PASSTHRU
                assign G3[s3] = G2[s3];
                assign E3[s3] = E2[s3];
            end
        end
    endgenerate

    // Stage 4  dist=8
    wire [D-1:0] G4, E4;
    genvar s4;
    generate
        for (s4 = 0; s4 < D; s4 = s4 + 1) begin : STAGE4
            if (s4 + 8 < D) begin : COMBINE
                assign G4[s4] = G3[s4+8] | (E3[s4+8] & G3[s4]);
                assign E4[s4] = E3[s4+8] & E3[s4];
            end else begin : PASSTHRU
                assign G4[s4] = G3[s4];
                assign E4[s4] = E3[s4];
            end
        end
    endgenerate

    // Stage 5  dist=16
    wire [D-1:0] G5, E5;
    genvar s5;
    generate
        for (s5 = 0; s5 < D; s5 = s5 + 1) begin : STAGE5
            if (s5 + 16 < D) begin : COMBINE
                assign G5[s5] = G4[s5+16] | (E4[s5+16] & G4[s5]);
                assign E5[s5] = E4[s5+16] & E4[s5];
            end else begin : PASSTHRU
                assign G5[s5] = G4[s5];
                assign E5[s5] = E4[s5];
            end
        end
    endgenerate

    // Stage 6  dist=32  (pass-through for D≤32; active for D=33..64)
    wire [D-1:0] G6, E6;
    genvar s6;
    generate
        for (s6 = 0; s6 < D; s6 = s6 + 1) begin : STAGE6
            if (s6 + 32 < D) begin : COMBINE
                assign G6[s6] = G5[s6+32] | (E5[s6+32] & G5[s6]);
                assign E6[s6] = E5[s6+32] & E5[s6];
            end else begin : PASSTHRU
                assign G6[s6] = G5[s6];
                assign E6[s6] = E5[s6];
            end
        end
    endgenerate

    //-------------------------------------------------------------------------
    // Result extraction
    //   After 6 stages, G6[0] and E6[0] cover all D bits [D-1:0].
    //   lt = !(gt || eq) — no separate prefix needed.
    //-------------------------------------------------------------------------
    assign gt = G6[0];
    assign eq = E6[0];
    assign lt = ~G6[0] & ~E6[0];

endmodule : parallel_prefix_compare
`default_nettype wire
