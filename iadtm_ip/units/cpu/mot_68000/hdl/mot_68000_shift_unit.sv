//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mot_68000_shift_unit.sv
//  Module:      mot_68000_shift_unit
//  Description:
//      Size-qualified (byte/word/long) shift/rotate datapath for Gate 6: ASL/ASR,
//      LSL/LSR, ROL/ROR, and ROXL/ROXR, for any register-form count (0-63, e.g. the
//      low 6 bits of a data register) or the memory form's fixed count of 1. Built
//      entirely from Verilog's native variable-amount shift operators rather than a
//      bit-serial loop:
//        - ASL/LSL/LSR use built-in << / >> (zero-fill); ASR uses a signed >>> so it
//          sign-extends natively, including for counts >= the operand width.
//        - The carry/extend bit out is the *last* bit that would have exited the
//          operand, computed directly from the count rather than by iterating.
//        - ASL overflow (V) is detected by re-shifting the signed operand right by
//          (width-1-count) [clipped to width-1] and comparing against an all-sign-bit
//          value: this is true iff any bit shifted through the sign position during
//          the count differed from the original sign, without needing to inspect
//          every intermediate step. A count of the width or more shifts every bit
//          through the sign position and a zero in after them, so V is then set for
//          any nonzero operand (even all ones, whose sign only changes at the end).
//        - ROL/ROR are a width-W circular rotate (count mod W); ROXL/ROXR are
//          modeled as a (W+1)-bit circular rotate of {X, data}, which naturally
//          reproduces the datasheet's zero-count behaviour (X unaffected, C=X, data
//          unchanged) without a special case.
//      Register-count zero-count semantics follow the Programmer's Reference Manual
//      (and Musashi): a zero count clears C for shifts and for ROL/ROR. A nonzero ROL/ROR
//      count that is a multiple of the width leaves the data unchanged, and C is the
//      last bit rotated out -- bit 0 for ROL, the MSB for ROR -- as for any other count.
//      Exact silicon-quirk fidelity for every edge case is a Gate 16 concern.
//      Purely combinational: it performs no register-file or bus access itself.
//
//  Date:        2026-09-01
//---------------------------------------------------------------------------------------
`default_nettype none
module mot_68000_shift_unit
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer D = 32                    // Operand width in bits
)  (//------------------------------------------//---------------------------------------
    // Inputs                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [  1:0] i_op,                   // 00=AS, 01=LS, 10=ROX, 11=RO
    input  wire          i_dir,                  // 0=right, 1=left
    input  wire  [  1:0] i_size,                 // 00=byte, 01=word, 10=long
    input  wire  [D-1:0] i_data,                 // Source value
    input  wire  [  5:0] i_count,                // Shift/rotate count (0-63)
    input  wire          i_x_in,                 // Extend flag in (ROXL/ROXR ring bit)
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [D-1:0] o_result,               // Result (low bits valid per i_size)
    output logic          o_n,                   // Negative flag
    output logic          o_z,                   // Zero flag
    output logic          o_v,                   // Overflow flag (ASL only; else 0)
    output logic          o_c,                   // Carry flag
    output logic          o_x                    // Extend flag (mirrors o_c on AS/LS/ROX;
                                                  // caller does not apply it for RO)
);

    //-----------------------------------------------------------------------------------
    // Local parameters -- operation select
    //-----------------------------------------------------------------------------------
    localparam logic [1:0] OP_AS  = 2'b00;
    localparam logic [1:0] OP_LS  = 2'b01;
    localparam logic [1:0] OP_ROX = 2'b10;
    localparam logic [1:0] OP_RO  = 2'b11;

    //-----------------------------------------------------------------------------------
    // Local nets -- byte (W=8)
    //-----------------------------------------------------------------------------------
    logic [7:0] b_data;
    logic [7:0] b_shl, b_lsr;
    logic signed [7:0] b_asr_s;
    logic [7:0] b_asr;
    logic       b_c_left, b_c_lsr, b_c_asr;
    logic [3:0] b_eff_cnt_v, b_eff_shift_v;
    logic signed [7:0] b_chk_s;
    logic       b_v_asl;
    logic [5:0] b_rot_amt;
    logic [7:0] b_rol, b_ror;
    logic       b_c_rol, b_c_ror;
    logic [8:0] b_ring, b_roxl_ring, b_roxr_ring;
    logic [5:0] b_rox_amt;

    //-----------------------------------------------------------------------------------
    // Local nets -- word (W=16)
    //-----------------------------------------------------------------------------------
    logic [15:0] w_data;
    logic [15:0] w_shl, w_lsr;
    logic signed [15:0] w_asr_s;
    logic [15:0] w_asr;
    logic        w_c_left, w_c_lsr, w_c_asr;
    logic [4:0]  w_eff_cnt_v, w_eff_shift_v;
    logic signed [15:0] w_chk_s;
    logic        w_v_asl;
    logic [5:0]  w_rot_amt;
    logic [15:0] w_rol, w_ror;
    logic        w_c_rol, w_c_ror;
    logic [16:0] w_ring, w_roxl_ring, w_roxr_ring;
    logic [5:0]  w_rox_amt;

    //-----------------------------------------------------------------------------------
    // Local nets -- long (W=32)
    //-----------------------------------------------------------------------------------
    logic [31:0] l_data;
    logic [31:0] l_shl, l_lsr;
    logic signed [31:0] l_asr_s;
    logic [31:0] l_asr;
    logic        l_c_left, l_c_lsr, l_c_asr;
    logic [5:0]  l_eff_cnt_v, l_eff_shift_v;
    logic signed [31:0] l_chk_s;
    logic        l_v_asl;
    logic [5:0]  l_rot_amt;
    logic [31:0] l_rol, l_ror;
    logic        l_c_rol, l_c_ror;
    logic [32:0] l_ring, l_roxl_ring, l_roxr_ring;
    logic [5:0]  l_rox_amt;

    //-----------------------------------------------------------------------------------
    // Local nets -- size-muxed results
    //-----------------------------------------------------------------------------------
    logic [D-1:0] c_shl, c_lsr, c_asr, c_rol, c_ror;
    logic [D-1:0] c_roxl_data, c_roxr_data;
    logic         c_c_left, c_c_lsr, c_c_asr, c_c_rol, c_c_ror;
    logic         c_roxl_x, c_roxr_x;
    logic         c_v_asl;
    logic         c_result_msb, c_result_z;

    // ROXL/ROXR counts reduced modulo 9, 17 and 33 (the size plus X) by conditional
    // subtraction: i_count is at most 63, and XST 14.7 only accepts % by a power of 2.
    logic [5:0]   r9_a, r9_b, r17_a;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic -- byte (W=8)
    //-----------------------------------------------------------------------------------
    assign b_data   = i_data[7:0];
    assign b_shl    = b_data << i_count;
    assign b_lsr    = b_data >> i_count;
    assign b_asr_s  = $signed(b_data);
    assign b_asr    = b_asr_s >>> i_count;
    assign b_c_left = (i_count == 6'd0) ? 1'b0 : (i_count <= 6'd8) ? b_data[8 - i_count] : 1'b0;
    assign b_c_lsr  = (i_count == 6'd0) ? 1'b0 : (i_count <= 6'd8) ? b_data[i_count - 1] : 1'b0;
    assign b_c_asr  = (i_count == 6'd0) ? 1'b0 : (i_count <= 6'd8) ? b_data[i_count - 1] : b_data[7];
    assign b_eff_cnt_v   = (i_count > 6'd7) ? 4'd7 : i_count[3:0];
    assign b_eff_shift_v = 4'd7 - b_eff_cnt_v;
    assign b_chk_s  = b_asr_s >>> b_eff_shift_v;
    assign b_v_asl  = (i_count >= 6'd8)  ? (b_data != 8'd0)  : (b_chk_s != {8{b_data[7]}});
    assign b_rot_amt = i_count % 6'd8;
    assign b_rol = (b_rot_amt == 6'd0) ? b_data : ((b_data << b_rot_amt) | (b_data >> (6'd8 - b_rot_amt)));
    assign b_ror = (b_rot_amt == 6'd0) ? b_data : ((b_data >> b_rot_amt) | (b_data << (6'd8 - b_rot_amt)));
    assign b_c_rol = (i_count == 6'd0) ? 1'b0 : b_rol[0];
    assign b_c_ror = (i_count == 6'd0) ? 1'b0 : b_ror[7];
    assign b_ring = {i_x_in, b_data};
    assign r9_a      = (i_count >= 6'd36) ? i_count - 6'd36 : i_count;
    assign r9_b      = (r9_a    >= 6'd18) ? r9_a    - 6'd18 : r9_a;
    assign b_rox_amt = (r9_b    >= 6'd9)  ? r9_b    - 6'd9  : r9_b;       // i_count % 9
    assign b_roxl_ring = (b_rox_amt == 6'd0) ? b_ring : ((b_ring << b_rox_amt) | (b_ring >> (6'd9 - b_rox_amt)));
    assign b_roxr_ring = (b_rox_amt == 6'd0) ? b_ring : ((b_ring >> b_rox_amt) | (b_ring << (6'd9 - b_rox_amt)));

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic -- word (W=16)
    //-----------------------------------------------------------------------------------
    assign w_data   = i_data[15:0];
    assign w_shl    = w_data << i_count;
    assign w_lsr    = w_data >> i_count;
    assign w_asr_s  = $signed(w_data);
    assign w_asr    = w_asr_s >>> i_count;
    assign w_c_left = (i_count == 6'd0) ? 1'b0 : (i_count <= 6'd16) ? w_data[16 - i_count] : 1'b0;
    assign w_c_lsr  = (i_count == 6'd0) ? 1'b0 : (i_count <= 6'd16) ? w_data[i_count - 1] : 1'b0;
    assign w_c_asr  = (i_count == 6'd0) ? 1'b0 : (i_count <= 6'd16) ? w_data[i_count - 1] : w_data[15];
    assign w_eff_cnt_v   = (i_count > 6'd15) ? 5'd15 : {1'b0, i_count[3:0]};
    assign w_eff_shift_v = 5'd15 - w_eff_cnt_v;
    assign w_chk_s  = w_asr_s >>> w_eff_shift_v;
    assign w_v_asl  = (i_count >= 6'd16) ? (w_data != 16'd0) : (w_chk_s != {16{w_data[15]}});
    assign w_rot_amt = i_count % 6'd16;
    assign w_rol = (w_rot_amt == 6'd0) ? w_data : ((w_data << w_rot_amt) | (w_data >> (6'd16 - w_rot_amt)));
    assign w_ror = (w_rot_amt == 6'd0) ? w_data : ((w_data >> w_rot_amt) | (w_data << (6'd16 - w_rot_amt)));
    assign w_c_rol = (i_count == 6'd0) ? 1'b0 : w_rol[0];
    assign w_c_ror = (i_count == 6'd0) ? 1'b0 : w_ror[15];
    assign w_ring = {i_x_in, w_data};
    assign r17_a     = (i_count >= 6'd34) ? i_count - 6'd34 : i_count;
    assign w_rox_amt = (r17_a   >= 6'd17) ? r17_a   - 6'd17 : r17_a;      // i_count % 17
    assign w_roxl_ring = (w_rox_amt == 6'd0) ? w_ring : ((w_ring << w_rox_amt) | (w_ring >> (6'd17 - w_rox_amt)));
    assign w_roxr_ring = (w_rox_amt == 6'd0) ? w_ring : ((w_ring >> w_rox_amt) | (w_ring << (6'd17 - w_rox_amt)));

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic -- long (W=32)
    //-----------------------------------------------------------------------------------
    assign l_data   = i_data;
    assign l_shl    = l_data << i_count;
    assign l_lsr    = l_data >> i_count;
    assign l_asr_s  = $signed(l_data);
    assign l_asr    = l_asr_s >>> i_count;
    assign l_c_left = (i_count == 6'd0) ? 1'b0 : (i_count <= 6'd32) ? l_data[32 - i_count] : 1'b0;
    assign l_c_lsr  = (i_count == 6'd0) ? 1'b0 : (i_count <= 6'd32) ? l_data[i_count - 1] : 1'b0;
    assign l_c_asr  = (i_count == 6'd0) ? 1'b0 : (i_count <= 6'd32) ? l_data[i_count - 1] : l_data[31];
    assign l_eff_cnt_v   = (i_count > 6'd31) ? 6'd31 : i_count;
    assign l_eff_shift_v = 6'd31 - l_eff_cnt_v;
    assign l_chk_s  = l_asr_s >>> l_eff_shift_v;
    assign l_v_asl  = (i_count >= 6'd32) ? (l_data != 32'd0) : (l_chk_s != {32{l_data[31]}});
    assign l_rot_amt = i_count % 6'd32;
    assign l_rol = (l_rot_amt == 6'd0) ? l_data : ((l_data << l_rot_amt) | (l_data >> (6'd32 - l_rot_amt)));
    assign l_ror = (l_rot_amt == 6'd0) ? l_data : ((l_data >> l_rot_amt) | (l_data << (6'd32 - l_rot_amt)));
    assign l_c_rol = (i_count == 6'd0) ? 1'b0 : l_rol[0];
    assign l_c_ror = (i_count == 6'd0) ? 1'b0 : l_ror[31];
    assign l_ring = {i_x_in, l_data};
    assign l_rox_amt = (i_count >= 6'd33) ? i_count - 6'd33 : i_count;  // i_count % 33
    assign l_roxl_ring = (l_rox_amt == 6'd0) ? l_ring : ((l_ring << l_rox_amt) | (l_ring >> (6'd33 - l_rox_amt)));
    assign l_roxr_ring = (l_rox_amt == 6'd0) ? l_ring : ((l_ring >> l_rox_amt) | (l_ring << (6'd33 - l_rox_amt)));

    //-----------------------------------------------------------------------------------
    // Continuous assignments -- size mux
    //-----------------------------------------------------------------------------------
    assign c_shl = (i_size == 2'b00) ? {24'h0, b_shl} : (i_size == 2'b01) ? {16'h0, w_shl} : l_shl;
    assign c_lsr = (i_size == 2'b00) ? {24'h0, b_lsr} : (i_size == 2'b01) ? {16'h0, w_lsr} : l_lsr;
    assign c_asr = (i_size == 2'b00) ? {24'h0, b_asr} : (i_size == 2'b01) ? {16'h0, w_asr} : l_asr;
    assign c_rol = (i_size == 2'b00) ? {24'h0, b_rol} : (i_size == 2'b01) ? {16'h0, w_rol} : l_rol;
    assign c_ror = (i_size == 2'b00) ? {24'h0, b_ror} : (i_size == 2'b01) ? {16'h0, w_ror} : l_ror;
    assign c_roxl_data = (i_size == 2'b00) ? {24'h0, b_roxl_ring[7:0]}
                       : (i_size == 2'b01) ? {16'h0, w_roxl_ring[15:0]}
                                            : l_roxl_ring[31:0];
    assign c_roxr_data = (i_size == 2'b00) ? {24'h0, b_roxr_ring[7:0]}
                       : (i_size == 2'b01) ? {16'h0, w_roxr_ring[15:0]}
                                            : l_roxr_ring[31:0];

    assign c_c_left = (i_size == 2'b00) ? b_c_left : (i_size == 2'b01) ? w_c_left : l_c_left;
    assign c_c_lsr  = (i_size == 2'b00) ? b_c_lsr  : (i_size == 2'b01) ? w_c_lsr  : l_c_lsr;
    assign c_c_asr  = (i_size == 2'b00) ? b_c_asr  : (i_size == 2'b01) ? w_c_asr  : l_c_asr;
    assign c_c_rol  = (i_size == 2'b00) ? b_c_rol  : (i_size == 2'b01) ? w_c_rol  : l_c_rol;
    assign c_c_ror  = (i_size == 2'b00) ? b_c_ror  : (i_size == 2'b01) ? w_c_ror  : l_c_ror;
    assign c_roxl_x = (i_size == 2'b00) ? b_roxl_ring[8] : (i_size == 2'b01) ? w_roxl_ring[16] : l_roxl_ring[32];
    assign c_roxr_x = (i_size == 2'b00) ? b_roxr_ring[8] : (i_size == 2'b01) ? w_roxr_ring[16] : l_roxr_ring[32];
    assign c_v_asl  = (i_size == 2'b00) ? b_v_asl  : (i_size == 2'b01) ? w_v_asl  : l_v_asl;

    always_comb begin : RESULT_MUX
        case ({i_op, i_dir})
            {OP_AS, 1'b1}:  o_result = c_shl;           // ASL
            {OP_AS, 1'b0}:  o_result = c_asr;           // ASR
            {OP_LS, 1'b1}:  o_result = c_shl;           // LSL
            {OP_LS, 1'b0}:  o_result = c_lsr;           // LSR
            {OP_ROX, 1'b1}: o_result = c_roxl_data;     // ROXL
            {OP_ROX, 1'b0}: o_result = c_roxr_data;     // ROXR
            {OP_RO, 1'b1}:  o_result = c_rol;           // ROL
            {OP_RO, 1'b0}:  o_result = c_ror;           // ROR
            default:        o_result = i_data;
        endcase
    end : RESULT_MUX

    assign c_result_msb = (i_size == 2'b00) ? o_result[7]
                        : (i_size == 2'b01) ? o_result[15]
                                             : o_result[D-1];
    assign c_result_z   = (o_result == '0);

    assign o_n = c_result_msb;
    assign o_z = c_result_z;
    assign o_v = ((i_op == OP_AS) && i_dir) ? c_v_asl : 1'b0;   // ASL only
    assign o_c = (i_op == OP_AS)  ? (i_dir ? c_c_left : c_c_asr)
               : (i_op == OP_LS)  ? (i_dir ? c_c_left : c_c_lsr)
               : (i_op == OP_ROX) ? (i_dir ? c_roxl_x : c_roxr_x)
                                   : (i_dir ? c_c_rol  : c_c_ror);
    assign o_x = ((i_op == OP_AS) || (i_op == OP_LS) || (i_op == OP_ROX)) ? o_c : 1'b0;

endmodule : mot_68000_shift_unit
`default_nettype wire
