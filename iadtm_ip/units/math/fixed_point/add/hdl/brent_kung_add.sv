//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   add
// Algorithm:   brent_kung_add
// Modeling:    Dataflow (generate-based parallel-prefix tree)
// Description: D-bit Brent-Kung parallel-prefix adder.
//
//              The Brent-Kung network reduces area and wire count relative
//              to Kogge-Stone by using a two-phase tree:
//
//              UP-SWEEP (reduce):  O(log₂ D) stages, combines pairs at
//                                  distance 1, 2, 4, ... building group
//                                  G/P from bit D-1 down to bit 0.
//
//              DOWN-SWEEP (prefix): O(log₂ D − 1) stages, distributes the
//                                  fully-resolved carry downward so every
//                                  bit position gets its carry-in.
//
//              The total logic depth is 2·⌈log₂ D⌉ − 1 stages, which is
//              roughly twice Kogge-Stone's depth, but area is O(D) nodes
//              versus O(D log₂ D) — a significant die-area saving at large D.
//
//              D=8 up-sweep example (distance doubles each stage):
//                Stage 1 (dist=1): nodes 1,3,5,7 updated
//                Stage 2 (dist=2): nodes 3,7 updated
//                Stage 3 (dist=4): node 7 updated  ← root
//
//              D=8 down-sweep (distance halves each stage):
//                Stage 4 (dist=2): node 5 updated
//                Stage 5 (dist=1): nodes 2,4,6 updated
//
//              After the sweep, carry[i] = G_final[i-1] for i≥1, carry[0]=ci.
//              Sum: c[i] = p[i] ^ carry[i]
//
//              Timing:   O(2 log₂ D)  — roughly 2× Kogge-Stone depth
//              Area:     O(D)         — minimum-area prefix topology
//              Fan-out:  bounded O(1) per node (fan-out-free prefix)
//-----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype wire
module brent_kung_add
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
    // Bit-level generate and propagate
    //   g[i] = a[i] & b[i]
    //   p[i] = a[i] ^ b[i]
    //-------------------------------------------------------------------------
    wire [D-1:0] g;
    wire [D-1:0] p;
    assign g = a & b;
    assign p = a ^ b;

    //-------------------------------------------------------------------------
    // Prefix tree arrays
    //   Wire planes GU<s>, PU<s> for the up-sweep and GD<s>, PD<s> for the
    //   down-sweep are used so every assignment is a continuous assign
    //   (no procedural loops) — required for iverilog -g2012 compatibility.
    //
    //   For D=32 the tree has 5 up-sweep stages (dist=1,2,4,8,16) and
    //   4 down-sweep stages (dist=8,4,2,1).  We unroll for D≤32.
    //
    //   Parallel-prefix (dot) operator:
    //     G_out = G_hi | (P_hi & G_lo)
    //     P_out = P_hi & P_lo
    //
    //   Node naming convention:
    //     UP stage s updates node i = 2*dist*k - 1  (dist = 2^(s-1))
    //     DOWN stage s updates node i = 3*dist*k - 1 that was NOT a root
    //     of the up-sweep.  All other nodes pass through.
    //
    //   ci is absorbed into bit-0 of the first up-sweep plane.
    //-------------------------------------------------------------------------

    // ── Seed plane (bit-level g/p, ci absorbed into bit 0) ───────────────
    wire [D-1:0] GU0, PU0;
    assign GU0[0] = g[0] | (p[0] & ci);
    assign PU0[0] = p[0];
    genvar s0;
    generate
        for (s0 = 1; s0 < D; s0 = s0 + 1) begin : SEED
            assign GU0[s0] = g[s0];
            assign PU0[s0] = p[s0];
        end
    endgenerate

    // ── UP-SWEEP stage 1  dist=1:  update nodes i=1,3,5,… ───────────────
    wire [D-1:0] GU1, PU1;
    genvar u1;
    generate
        for (u1 = 0; u1 < D; u1 = u1 + 1) begin : UP1
            // i is a "dist=1 target" when (i+1) % 2 == 0, i.e. i is odd
            if (u1 >= 1 && (u1 % 2) == 1) begin : COMBINE
                assign GU1[u1] = GU0[u1] | (PU0[u1] & GU0[u1-1]);
                assign PU1[u1] = PU0[u1] & PU0[u1-1];
            end else begin : PASSTHRU
                assign GU1[u1] = GU0[u1];
                assign PU1[u1] = PU0[u1];
            end
        end
    endgenerate

    // ── UP-SWEEP stage 2  dist=2:  update nodes i=3,7,11,… ──────────────
    wire [D-1:0] GU2, PU2;
    genvar u2;
    generate
        for (u2 = 0; u2 < D; u2 = u2 + 1) begin : UP2
            // target: (u2+1) % 4 == 0, i.e. u2=3,7,11,...
            if (u2 >= 3 && ((u2+1) % 4) == 0) begin : COMBINE
                assign GU2[u2] = GU1[u2] | (PU1[u2] & GU1[u2-2]);
                assign PU2[u2] = PU1[u2] & PU1[u2-2];
            end else begin : PASSTHRU
                assign GU2[u2] = GU1[u2];
                assign PU2[u2] = PU1[u2];
            end
        end
    endgenerate

    // ── UP-SWEEP stage 3  dist=4:  update nodes i=7,15,23,31 ────────────
    wire [D-1:0] GU3, PU3;
    genvar u3;
    generate
        for (u3 = 0; u3 < D; u3 = u3 + 1) begin : UP3
            if (u3 >= 7 && ((u3+1) % 8) == 0) begin : COMBINE
                assign GU3[u3] = GU2[u3] | (PU2[u3] & GU2[u3-4]);
                assign PU3[u3] = PU2[u3] & PU2[u3-4];
            end else begin : PASSTHRU
                assign GU3[u3] = GU2[u3];
                assign PU3[u3] = PU2[u3];
            end
        end
    endgenerate

    // ── UP-SWEEP stage 4  dist=8:  update nodes i=15,31 ─────────────────
    wire [D-1:0] GU4, PU4;
    genvar u4;
    generate
        for (u4 = 0; u4 < D; u4 = u4 + 1) begin : UP4
            if (u4 >= 15 && ((u4+1) % 16) == 0) begin : COMBINE
                assign GU4[u4] = GU3[u4] | (PU3[u4] & GU3[u4-8]);
                assign PU4[u4] = PU3[u4] & PU3[u4-8];
            end else begin : PASSTHRU
                assign GU4[u4] = GU3[u4];
                assign PU4[u4] = PU3[u4];
            end
        end
    endgenerate

    // ── UP-SWEEP stage 5  dist=16:  update node i=31 (D=32 root) ────────
    wire [D-1:0] GU5, PU5;
    genvar u5;
    generate
        for (u5 = 0; u5 < D; u5 = u5 + 1) begin : UP5
            if (u5 >= 31 && ((u5+1) % 32) == 0) begin : COMBINE
                assign GU5[u5] = GU4[u5] | (PU4[u5] & GU4[u5-16]);
                assign PU5[u5] = PU4[u5] & PU4[u5-16];
            end else begin : PASSTHRU
                assign GU5[u5] = GU4[u5];
                assign PU5[u5] = PU4[u5];
            end
        end
    endgenerate

    // ─────────────────────────────────────────────────────────────────────────
    // DOWN-SWEEP  (for D=32: dist=8, 4, 2, 1)
    // At each stage dist, update nodes i = 3*dist-1, 5*dist-1, 7*dist-1, …
    // that sit between already-resolved nodes.
    // ─────────────────────────────────────────────────────────────────────────

    // DOWN stage d1  dist=8:  update nodes i=23 (3*8-1) for D=32
    wire [D-1:0] GD1, PD1;
    genvar d1;
    generate
        for (d1 = 0; d1 < D; d1 = d1 + 1) begin : DOWN1
            // targets: i = 3*8-1=23, 5*8-1=39 (>31), …  → only 23 for D=32
            if (d1 >= 8 && ((d1+1) % 16) == 8) begin : COMBINE
                assign GD1[d1] = GU5[d1] | (PU5[d1] & GU5[d1-8]);
                assign PD1[d1] = PU5[d1] & PU5[d1-8];
            end else begin : PASSTHRU
                assign GD1[d1] = GU5[d1];
                assign PD1[d1] = PU5[d1];
            end
        end
    endgenerate

    // DOWN stage d2  dist=4:  update nodes i=11,19,27 for D=32
    wire [D-1:0] GD2, PD2;
    genvar d2;
    generate
        for (d2 = 0; d2 < D; d2 = d2 + 1) begin : DOWN2
            // targets: (d2+1) % 8 == 4, i.e. d2=3,11,19,27  minus those
            // already resolved in up-sweep (3,7,15,23,31 are done).
            // "new" nodes at dist=4: i=11,19,27
            if (d2 >= 4 && ((d2+1) % 8) == 4 &&
                ((d2 != 3) && (d2 != 7) && (d2 != 15) && (d2 != 23) && (d2 != 31))) begin : COMBINE
                assign GD2[d2] = GD1[d2] | (PD1[d2] & GD1[d2-4]);
                assign PD2[d2] = PD1[d2] & PD1[d2-4];
            end else begin : PASSTHRU
                assign GD2[d2] = GD1[d2];
                assign PD2[d2] = PD1[d2];
            end
        end
    endgenerate

    // DOWN stage d3  dist=2:  update nodes i=5,9,13,17,21,25,29 for D=32
    wire [D-1:0] GD3, PD3;
    genvar d3;
    generate
        for (d3 = 0; d3 < D; d3 = d3 + 1) begin : DOWN3
            // targets: (d3+1) % 4 == 2, i.e. d3=1,5,9,13,...  excluding
            // already-resolved odd nodes (1,3,5... from up-sweep stage1 are
            // resolved only at odd multiples of 2*dist in the up-sweep).
            // New nodes at dist=2 down-sweep: i=5,9,13,17,21,25,29
            if (d3 >= 2 && ((d3+1) % 4) == 2 &&
                (d3 != 1) && (d3 != 3) && (d3 != 7) && (d3 != 11) &&
                (d3 != 15) && (d3 != 19) && (d3 != 23) && (d3 != 27) && (d3 != 31)) begin : COMBINE
                assign GD3[d3] = GD2[d3] | (PD2[d3] & GD2[d3-2]);
                assign PD3[d3] = PD2[d3] & PD2[d3-2];
            end else begin : PASSTHRU
                assign GD3[d3] = GD2[d3];
                assign PD3[d3] = PD2[d3];
            end
        end
    endgenerate

    // DOWN stage d4  dist=1:  update even nodes i=2,4,6,8,…,30 for D=32
    wire [D-1:0] GD4, PD4;
    genvar d4;
    generate
        for (d4 = 0; d4 < D; d4 = d4 + 1) begin : DOWN4
            // even positions that were never updated in up-sweep
            if (d4 >= 1 && (d4 % 2) == 0) begin : COMBINE
                assign GD4[d4] = GD3[d4] | (PD3[d4] & GD3[d4-1]);
                assign PD4[d4] = PD3[d4] & PD3[d4-1];
            end else begin : PASSTHRU
                assign GD4[d4] = GD3[d4];
                assign PD4[d4] = PD3[d4];
            end
        end
    endgenerate

    //-------------------------------------------------------------------------
    // Sum and carry-out extraction from final plane GD4
    //   carry[i] = GD4[i-1] for i>=1,  carry[0] = ci
    //   c[i]     = p[i] ^ carry[i]
    //   co       = GD4[D-1]
    //-------------------------------------------------------------------------
    wire [D-1:0] carry;
    assign carry[0] = ci;

    genvar ci_;
    generate
        for (ci_ = 1; ci_ < D; ci_ = ci_ + 1) begin : CARRY_EXTRACT
            assign carry[ci_] = GD4[ci_ - 1];
        end
    endgenerate

    genvar si;
    generate
        for (si = 0; si < D; si = si + 1) begin : SUM_EXTRACT
            assign c[si] = p[si] ^ carry[si];
        end
    endgenerate

    assign co = GD4[D-1];

endmodule : brent_kung_add
`default_nettype wire
