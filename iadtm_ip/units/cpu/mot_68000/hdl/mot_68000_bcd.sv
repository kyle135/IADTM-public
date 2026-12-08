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
//      what the Programmer's Reference Manual defines. N and V are "undefined" there;
//      they are produced here the way the widely used Musashi 68000 core produces them
//      (V from the adjustment step, N from bit 7 of the result), so software that
//      happens to look at them sees a plausible value. The caller handles Z (cleared if
//      the result is nonzero, otherwise unchanged). NBCD of zero with X clear is zero
//      with no borrow (and, as in Musashi, N set). Purely combinational.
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
    output logic       o_v,                     // Undefined on the 68000 (Musashi's value)
    output logic       o_n                      // Undefined on the 68000 (bit 7 of the result)
);

    logic [9:0] w_add_lo, w_add_adj, w_add_sum;   // Wide enough for the intermediate values
    logic [9:0] w_sub_lo, w_sub_adj, w_sub_dif;
    logic [7:0] w_neg_raw, w_neg_adj;

    // ABCD
    assign w_add_lo  = {6'd0, i_src[3:0]} + {6'd0, i_dst[3:0]} + {9'd0, i_x};
    assign w_add_adj = (w_add_lo > 10'd9) ? w_add_lo + 10'd6 : w_add_lo;
    assign w_add_sum = w_add_adj + {2'd0, i_src[7:4], 4'd0} + {2'd0, i_dst[7:4], 4'd0};

    // SBCD (unsigned wrap-around, as in the reference model)
    assign w_sub_lo  = {6'd0, i_dst[3:0]} - {6'd0, i_src[3:0]} - {9'd0, i_x};
    assign w_sub_adj = (w_sub_lo > 10'd9) ? w_sub_lo - 10'd6 : w_sub_lo;
    assign w_sub_dif = w_sub_adj + {2'd0, i_dst[7:4], 4'd0} - {2'd0, i_src[7:4], 4'd0};

    // NBCD
    assign w_neg_raw = 8'h9a - i_dst - {7'd0, i_x};
    assign w_neg_adj = (w_neg_raw[3:0] == 4'ha) ? {w_neg_raw[7:4] + 4'd1, 4'h0} : w_neg_raw;

    // Per-operation results as continuous assigns (no always_comb block reading its
    // own outputs -- see the Icarus note in mot_68000_ea_unit.sv).
    logic       w_add_c, w_sub_c, w_neg_zero;
    logic [7:0] w_add_res, w_sub_res, w_neg_res;
    assign w_add_c    = (w_add_sum > 10'h99);
    assign w_add_res  = w_add_c ? 8'(w_add_sum - 10'ha0) : w_add_sum[7:0];
    assign w_sub_c    = (w_sub_dif > 10'h99);
    assign w_sub_res  = w_sub_c ? 8'(w_sub_dif + 10'ha0) : w_sub_dif[7:0];
    assign w_neg_zero = (w_neg_raw == 8'h9a);
    assign w_neg_res  = w_neg_zero ? 8'h00 : w_neg_adj;

    assign o_res = (i_op == 2'b00) ? w_add_res : (i_op == 2'b01) ? w_sub_res : w_neg_res;
    assign o_c   = (i_op == 2'b00) ? w_add_c   : (i_op == 2'b01) ? w_sub_c   : !w_neg_zero;
    assign o_v   = (i_op == 2'b00) ? (!w_add_lo[7] && w_add_res[7])
                 : (i_op == 2'b01) ? (w_sub_lo[7] && !w_sub_res[7])
                 : (!w_neg_zero && !w_neg_raw[7] && w_neg_adj[7]);
    // Musashi's N for a zero NBCD is bit 7 of the internal $9A: set.
    assign o_n   = (i_op == 2'b10 && w_neg_zero) ? 1'b1 : o_res[7];

endmodule : mot_68000_bcd
`default_nettype wire
