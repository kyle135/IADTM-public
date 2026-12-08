//---------------------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital To Me (IADTM)
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        structural_dff.sv
// Module:      structural_dff
// Description: Positive-edge-triggered D flip-flop built from 8 NAND gates and
//              2 NOT gates (classic master-slave construction). No reset.
//              Demonstrates gate-level structural design.
//---------------------------------------------------------------------------------------
`default_nettype none
module structural_dff (
    //---------------------------------//--------------------------------------
    // Global Signal(s)                // Description(s)
    //---------------------------------//--------------------------------------
    input  wire clock,                 // Core Clock
    //---------------------------------//--------------------------------------
    // Data                            // Description(s)
    //---------------------------------//--------------------------------------
    input  wire d,                     // Data in
    output wire q,                     // Data out (Q)
    output wire q_b                    // Data out (Q-bar)
);

    //---------------------------------------------------------------------------
    // Internal wires
    //---------------------------------------------------------------------------
    wire d_b, clk_b;
    wire s1, r1, qm, qm_b;
    wire s2, r2;

    //---------------------------------------------------------------------------
    // Input inverters
    //---------------------------------------------------------------------------
    not g_inv_d  (d_b,  d    );
    not g_inv_clk(clk_b, clock);

    //---------------------------------------------------------------------------
    // Master SR latch (transparent when CLK=1)
    // s1 = ~(D  & CLK),  r1 = ~(~D & CLK)
    //---------------------------------------------------------------------------
    nand g1 (s1,   d,    clock);
    nand g2 (r1,   d_b,  clock);
    nand g3 (qm,   s1,   qm_b);
    nand g4 (qm_b, r1,   qm  );

    //---------------------------------------------------------------------------
    // Slave SR latch (transparent when CLK=0)
    // s2 = ~(QM  & CLK_B),  r2 = ~(QM_B & CLK_B)
    //---------------------------------------------------------------------------
    nand g5 (s2,  qm,   clk_b);
    nand g6 (r2,  qm_b, clk_b);
    nand g7 (q,   s2,   q_b  );
    nand g8 (q_b, r2,   q    );

endmodule : structural_dff
`default_nettype wire


