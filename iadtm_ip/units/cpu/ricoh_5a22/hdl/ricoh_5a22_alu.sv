//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ricoh_5a22_alu.sv
//  Module:      ricoh_5a22_alu
//  Description:
//      Combinational 8/16-bit ALU for the 65C816 core. i_wide selects the operand
//      width (0 = 8 bits, 1 = 16 bits); results and flags are masked to that
//      width. ADC/SBC honor i_d (decimal mode) with 65C816 semantics: N and Z
//      reflect the BCD result and V is taken before the top-digit correction.
//      The caller decides which of the returned flags to commit.
//
//  Date:        2026-07-23
//---------------------------------------------------------------------------------------
`default_nettype none
module ricoh_5a22_alu
(   //------------------------------------------//---------------------------------------
    // Inputs                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [3:0]   i_op,                  // Operation (ALU_*)
    input  wire  [15:0]  i_a,                   // Register operand
    input  wire  [15:0]  i_b,                   // Memory / immediate operand
    input  wire          i_c,                   // Carry in
    input  wire          i_d,                   // Decimal mode (ADC/SBC only)
    input  wire          i_wide,                // 1 = 16-bit operation
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [15:0]  o_y,                   // Result (masked to width)
    output logic         o_n,                   // Negative
    output logic         o_v,                   // Overflow
    output logic         o_z,                   // Zero
    output logic         o_c                    // Carry out
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
`include "ricoh_5a22_defs.svh"

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic [15:0] w_mask;                        // Operand width mask
    logic [15:0] w_am;                          // A masked
    logic [15:0] w_bm;                          // B masked
    logic [15:0] w_opb;                         // Adder operand: B, or ~B for subtract
    logic        w_sub;                         // Subtract-type operation
    logic        w_cin;                         // Effective carry in
    logic [16:0] w_sum;                         // Binary adder result
    logic [15:0] w_bin_y;                       // Binary result
    logic        w_bin_c;                       // Binary carry out
    logic        w_bin_v;                       // Binary overflow
    logic [15:0] w_dec_y;                       // Decimal result
    logic [15:0] w_dec_pre;                     // Decimal result with the top digit uncorrected
    logic        w_dec_c;                       // Decimal carry out
    logic        w_dec_v;                       // Decimal overflow
    logic [5:0]  w_ds;                          // Per-digit sum
    logic [5:0]  w_dadj;                        // Per-digit corrected sum
    logic        w_dig_en;                      // Digit participates at this width
    logic        w_dig_top;                     // Digit is the most significant at this width
    logic        w_msb_b;                       // Sign bit of B
    logic        w_nxt_b;                       // Bit below the sign bit of B
    logic        w_lsb_b;                       // Bit 0 of B
    logic [15:0] w_sgn_mask;                    // One-hot sign-bit mask
    logic [15:0] w_y;                           // Pre-flag result

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_mask     = i_wide ? 16'hFFFF : 16'h00FF;
    assign w_sgn_mask = i_wide ? 16'h8000 : 16'h0080;
    assign w_am       = i_a & w_mask;
    assign w_bm       = i_b & w_mask;
    assign w_sub      = (i_op == ALU_SBC) || (i_op == ALU_CMP);
    assign w_opb      = w_sub ? (~i_b & w_mask) : w_bm;
    assign w_cin      = (i_op == ALU_CMP) ? 1'b1 : i_c;
    assign w_sum      = {1'b0, w_am} + {1'b0, w_opb} + {16'd0, w_cin};
    assign w_bin_y    = w_sum[15:0] & w_mask;
    assign w_bin_c    = i_wide ? w_sum[16] : w_sum[8];
    assign w_bin_v    = |(~(w_am ^ w_opb) & (w_am ^ w_bin_y) & w_sgn_mask);

    assign w_msb_b    = i_wide ? w_bm[15] : w_bm[7];
    assign w_nxt_b    = i_wide ? w_bm[14] : w_bm[6];
    assign w_lsb_b    = w_bm[0];

    // Decimal (BCD) adder: digit-serial ripple, corrected per digit
    always_comb begin : DECIMAL
        w_dec_y   = 16'h0000;
        w_dec_pre = 16'h0000;
        w_dec_c   = w_cin;
        w_ds      = 6'd0;
        w_dadj    = 6'd0;
        w_dig_en  = 1'b0;
        w_dig_top = 1'b0;
        for (int k = 0; k < 4; k++) begin
            w_dig_en  = (k < 2) || i_wide;
            w_dig_top = i_wide ? (k == 3) : (k == 1);
            w_ds      = {2'b00, w_am[4*k +: 4]} + {2'b00, w_opb[4*k +: 4]} + {5'b00000, w_dec_c};
            if (w_sub) w_dadj = (w_ds <= 6'd15) ? (w_ds - 6'd6) : w_ds;
            else       w_dadj = (w_ds >  6'd9)  ? (w_ds + 6'd6) : w_ds;
            if (w_dig_en) begin
                w_dec_y[4*k +: 4]   = w_dadj[3:0];
                w_dec_pre[4*k +: 4] = w_dig_top ? w_ds[3:0] : w_dadj[3:0];
                w_dec_c             = w_sub ? (w_ds > 6'd15) : (w_dadj > 6'd15);
            end
        end
        w_dec_v = |(~(w_am ^ w_opb) & (w_am ^ w_dec_pre) & w_sgn_mask);
    end : DECIMAL

    // Operation select
    always_comb begin : OPERATION
        w_y = 16'h0000;
        o_c = 1'b0;
        o_v = 1'b0;
        o_n = 1'b0;
        o_z = 1'b0;
        case (i_op)
            ALU_ADC, ALU_SBC: begin
                w_y = i_d ? w_dec_y : w_bin_y;
                o_c = i_d ? w_dec_c : w_bin_c;
                o_v = i_d ? w_dec_v : w_bin_v;
            end
            ALU_CMP: begin
                w_y = w_bin_y;
                o_c = w_bin_c;
            end
            ALU_AND: w_y = w_am & w_bm;
            ALU_ORA: w_y = w_am | w_bm;
            ALU_EOR: w_y = w_am ^ w_bm;
            ALU_ASL: begin
                w_y = (w_bm << 1) & w_mask;
                o_c = w_msb_b;
            end
            ALU_LSR: begin
                w_y = w_bm >> 1;
                o_c = w_lsb_b;
            end
            ALU_ROL: begin
                w_y = ((w_bm << 1) | {15'd0, i_c}) & w_mask;
                o_c = w_msb_b;
            end
            ALU_ROR: begin
                w_y = (w_bm >> 1) | (i_c ? w_sgn_mask : 16'h0000);
                o_c = w_lsb_b;
            end
            ALU_INC: w_y = (w_bm + 16'd1) & w_mask;
            ALU_DEC: w_y = (w_bm - 16'd1) & w_mask;
            ALU_BIT: begin
                w_y = w_am & w_bm;
                o_v = w_nxt_b;
            end
            ALU_TSB: w_y = w_am | w_bm;
            ALU_TRB: w_y = ~w_am & w_bm;
            default: w_y = w_bm;                // ALU_PASS
        endcase

        o_y = w_y;
        o_n = |(w_y & w_sgn_mask);
        o_z = (w_y == 16'h0000);
        if (i_op == ALU_BIT) o_n = w_msb_b;
        if (i_op == ALU_TSB || i_op == ALU_TRB) o_z = ((w_am & w_bm) == 16'h0000);
    end : OPERATION

endmodule : ricoh_5a22_alu
`default_nettype wire
