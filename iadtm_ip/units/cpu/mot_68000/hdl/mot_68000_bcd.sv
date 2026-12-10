//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mot_68000_bcd.sv
//  Module:      mot_68000_bcd
//  Description:
//      Packed-BCD byte arithmetic for ABCD (dst + src + X), SBCD (dst - src - X) and
//      NBCD (0 - dst - X). The decimal result and the decimal carry/borrow (C = X) are
//      what the Programmer's Reference Manual defines for valid BCD. Invalid digits and
//      the "undefined" N and V come out as the 68000's datapath makes them (V from the
//      correction step, N from bit 7 of the result); MAME's microcoded 68000 and the
//      SingleStepTests/m68000 vectors agree (make step_check). The caller handles Z
//      (cleared if the result is nonzero, otherwise unchanged). Purely combinational.
//      Until 2026-12-10 this followed Musashi's algorithm, which differs on invalid
//      digits and in V.
//
//  Date:        2026-09-27
//---------------------------------------------------------------------------------------
`default_nettype none
module mot_68000_bcd
(   input  wire  [1:0] i_op,                    // 00=ABCD, 01=SBCD, 10=NBCD
    input  wire  [7:0] i_dst,                   // Destination byte
    input  wire  [7:0] i_src,                   // Source byte (ABCD/SBCD)
    input  wire        i_x,                     // X flag in
    output logic [7:0] o_res,                   // Decimal result
    output logic       o_c,                     // Decimal carry/borrow (C and X)
    output logic       o_v,                     // Undefined on the 68000 (the datapath's value)
    output logic       o_n                      // Undefined on the 68000 (bit 7 of the result)
);

    // The 68000's own BCD datapath (as MAME's microcoded core, and the SingleStepTests
    // vectors, have it): a binary add/subtract, then a correction built from the binary
    // carries (or borrows) out of bits 3 and 7 and the decimal carries. V is the
    // correction turning bit 7 on (add) or off (subtract); N is the result's bit 7.
    // NBCD is SBCD with a zero destination.
    logic [7:0] w_d, w_s;
    logic [8:0] w_ss, w_add_r;
    logic [7:0] w_bc_a, w_dc_a, w_cf_a, w_add_res;
    logic [7:0] w_dd, w_bc_s, w_cf_s, w_sub_res;
    logic       w_add_c, w_sub_c;
    logic [9:0] w_ss66;

    assign w_d = (i_op == 2'b10) ? 8'h00 : i_dst;
    assign w_s = (i_op == 2'b10) ? i_dst : i_src;

    // ABCD
    assign w_ss      = {1'b0, w_d} + {1'b0, w_s} + {8'd0, i_x};
    assign w_bc_a    = ((w_d & w_s) | (~w_ss[7:0] & (w_d | w_s))) & 8'h88;
    assign w_ss66    = {1'b0, w_ss} + 10'h066;
    assign w_dc_a    = 8'(((w_ss66 ^ {1'b0, w_ss}) & 10'h110) >> 1);
    assign w_cf_a    = (w_bc_a | w_dc_a) - ((w_bc_a | w_dc_a) >> 2);
    assign w_add_r   = w_ss + {1'b0, w_cf_a};
    assign w_add_res = w_add_r[7:0];
    assign w_add_c   = w_bc_a[7] | (w_ss[7] & ~w_add_res[7]) | w_dc_a[7];

    // SBCD / NBCD
    assign w_dd      = w_d - w_s - {7'd0, i_x};
    assign w_bc_s    = ((~w_d & w_s) | (w_dd & ~(w_d ^ w_s))) & 8'h88;
    assign w_cf_s    = w_bc_s - (w_bc_s >> 2);
    assign w_sub_res = w_dd - w_cf_s;
    assign w_sub_c   = w_bc_s[7] | (~w_dd[7] & w_sub_res[7]);

    assign o_res = (i_op == 2'b00) ? w_add_res : w_sub_res;
    assign o_c   = (i_op == 2'b00) ? w_add_c   : w_sub_c;
    assign o_v   = (i_op == 2'b00) ? (~w_ss[7] & w_add_res[7]) : (w_dd[7] & ~w_sub_res[7]);
    assign o_n   = o_res[7];

endmodule : mot_68000_bcd
`default_nettype wire
