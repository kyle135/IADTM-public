//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mot_68000_condition_unit.sv
//  Module:      mot_68000_condition_unit
//  Description:
//      Combinational evaluator for all 16 condition codes shared by Bcc, DBcc, Scc,
//      and TRAPcc/CHK-adjacent condition tests: T, F, HI, LS, CC(HI-or-same carry
//      clear), CS, NE, EQ, VC, VS, PL, MI, GE, LT, GT, LE. Decoded from the decoder's
//      4-bit o_cond field (opcode[11:8]) against the current CCR (X is not a condition
//      input -- none of the 16 conditions test it). Purely combinational: it performs
//      no register-file or bus access itself.
//
//  Date:        2026-09-01
//---------------------------------------------------------------------------------------
`default_nettype none
module mot_68000_condition_unit
(   //------------------------------------------//---------------------------------------
    // Inputs                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [  3:0] i_cond,                  // Condition-code field: opcode[11:8]
    input  wire          i_n,                     // Negative flag
    input  wire          i_z,                     // Zero flag
    input  wire          i_v,                     // Overflow flag
    input  wire          i_c,                     // Carry flag
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_true                  // 1 if the selected condition holds
);

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    always_comb begin : COND_DECODE
        case (i_cond)
            4'h0: o_true = 1'b1;                              // T  (true)
            4'h1: o_true = 1'b0;                              // F  (false)
            4'h2: o_true = ~i_c & ~i_z;                        // HI (high)
            4'h3: o_true = i_c | i_z;                          // LS (low or same)
            4'h4: o_true = ~i_c;                               // CC (carry clear)
            4'h5: o_true = i_c;                                // CS (carry set)
            4'h6: o_true = ~i_z;                               // NE (not equal)
            4'h7: o_true = i_z;                                // EQ (equal)
            4'h8: o_true = ~i_v;                               // VC (overflow clear)
            4'h9: o_true = i_v;                                // VS (overflow set)
            4'hA: o_true = ~i_n;                               // PL (plus)
            4'hB: o_true = i_n;                                // MI (minus)
            4'hC: o_true = (i_n & i_v) | (~i_n & ~i_v);         // GE (greater or equal)
            4'hD: o_true = (i_n & ~i_v) | (~i_n & i_v);         // LT (less than)
            4'hE: o_true = (~i_z) & ((i_n & i_v) | (~i_n & ~i_v)); // GT (greater than)
            4'hF: o_true = i_z | (i_n & ~i_v) | (~i_n & i_v);   // LE (less or equal)
            default: o_true = 1'b0;
        endcase
    end : COND_DECODE

endmodule : mot_68000_condition_unit
`default_nettype wire
