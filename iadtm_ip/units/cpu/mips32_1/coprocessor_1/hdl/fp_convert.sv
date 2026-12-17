// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// Module:   fp_convert
// Purpose:  Single-precision <-> word conversions for the MIPS32 CP1 CVT.W.S and
//           CVT.S.W instructions, rounded in the mode rm (FCSR.RM: 0 nearest even,
//           1 toward zero, 2 toward +inf, 3 toward -inf).
//
//   * CVT.W.S - IEEE 754 single -> signed int32. The integer part, a guard bit and a
//     sticky bit come from one right shift of the significand; the increment follows
//     rm. NaN, infinity, and values that round outside [-2^31, 2^31 - 1] give
//     0x7FFF_FFFF, or 0x8000_0000 for a large negative value, with Invalid (no
//     Inexact). -2^31 itself converts exactly.
//   * CVT.S.W - signed int32 -> IEEE 754 single. The magnitude is normalised to bit 31;
//     bits 31:8 are the significand, bit 7 the guard and bits 6:0 the sticky. A carry
//     out of the fraction bumps the exponent (0x7FFF_FFFF rounds to 2^31 in RN).
//   Inexact is set when the result is not exact (never with Invalid).
//
// Output is combinational. coprocessor_1 issues both as arithmetic ops, so they are
// held in EX for FPU_LATENCY cycles like ADD.S (BUG-060): the negate, leading-one
// search and shift are about 58.6 ns on an EP4CGX75 -7 (before rounding was added).
// Board constraints give paths through this instance the same multicycle allowance
// as u_floating_point and u_fp_sqrt.
//
// tools/fp_unary_model.py models both conversions bit for bit and checks them against
// exact references in all four rounding modes (BUG-066).
//---------------------------------------------------------------------------------------
`default_nettype none
module fp_convert
#(  //----------------------------------//--------------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//--------------------------------------------------
    parameter int D = 32                // Data width (IEEE 754 single precision = 32)
)  (//----------------------------------//--------------------------------------------------
    // Inputs / Outputs                 // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire  [D-1:0] a,             // Operand: single (CVT.W.S) or word (CVT.S.W)
    input  wire  [1:0]   rm,            // Rounding mode (FCSR.RM)
    output logic [D-1:0] ws_result,     // CVT.W.S result (signed int32)
    output logic         ws_invalid,    // CVT.W.S Invalid (NaN, infinity or out of range)
    output logic         ws_inexact,    // CVT.W.S Inexact
    output logic [D-1:0] sw_result,     // CVT.S.W result (IEEE 754 single)
    output logic         sw_inexact     // CVT.S.W Inexact
);

    //-----------------------------------------------------------------------------------
    // Round-increment rule shared by both conversions
    //-----------------------------------------------------------------------------------
    function automatic logic round_inc(input logic sign, input logic lsb, input logic g,
                                       input logic st, input logic [1:0] mode);
        unique case (mode)
            2'd0:    return g & (st | lsb);     // nearest, ties to even
            2'd1:    return 1'b0;               // toward zero
            2'd2:    return ~sign & (g | st);   // toward +inf
            default: return  sign & (g | st);   // toward -inf
        endcase
    endfunction

    //-----------------------------------------------------------------------------------
    // CVT.W.S: float -> signed 32-bit integer
    //-----------------------------------------------------------------------------------
    wire               ws_s   = a[31];
    wire        [7:0]  ws_e   = a[30:23];
    wire        [23:0] ws_sig = {(ws_e != 8'h00), a[22:0]};        // denormal: no implicit 1
    // value = ws_sig * 2^(ws_eu - 23); a denormal has exponent 1
    wire signed [9:0]  ws_eu  = $signed({2'b00, (ws_e == 8'h00) ? 8'd1 : ws_e}) - 10'sd127;

    logic [56:0] ws_wide;               // {ws_sig, 33'b0}: value = ws_wide * 2^(ws_eu - 56)
    logic [5:0]  ws_sh;                 // 55 - ws_eu: keeps the integer part and the guard
    logic [56:0] ws_t;
    logic [31:0] ws_ip;                 // integer part (truncated)
    logic        ws_g, ws_st;           // guard and sticky
    logic [32:0] ws_mag;                // rounded magnitude

    always_comb begin : cvt_ws_eval
        ws_wide    = {ws_sig, 33'h0};
        ws_sh      = 6'(10'sd55 - ws_eu);
        ws_t       = ws_wide >> ws_sh;
        ws_ip      = '0;
        ws_g       = 1'b0;
        ws_st      = 1'b0;
        ws_mag     = '0;
        ws_result  = '0;
        ws_invalid = 1'b0;
        ws_inexact = 1'b0;
        if (ws_e == 8'hFF) begin                                        // NaN or infinity
            ws_result  = 32'h7FFF_FFFF;                                 // MIPS "indeterminate" pattern
            ws_invalid = 1'b1;
        end else if (ws_eu > 10'sd31) begin                             // |x| >= 2^32
            ws_result  = ws_s ? 32'h8000_0000 : 32'h7FFF_FFFF;
            ws_invalid = 1'b1;
        end else begin
            if (ws_eu < -10'sd1) begin                                  // |x| < 0.5
                ws_st = (ws_sig != 24'h0);
            end else begin                                              // ws_sh = 24 .. 56
                ws_ip = ws_t[32:1];
                ws_g  = ws_t[0];
                ws_st = |(ws_wide & ((57'd1 << ws_sh) - 57'd1));
            end
            ws_mag = {1'b0, ws_ip} + 33'(round_inc(ws_s, ws_ip[0], ws_g, ws_st, rm));
            if (ws_s ? (ws_mag > 33'h0_8000_0000) : (ws_mag > 33'h0_7FFF_FFFF)) begin
                ws_result  = ws_s ? 32'h8000_0000 : 32'h7FFF_FFFF;     // rounds out of range
                ws_invalid = 1'b1;
            end else begin
                ws_result  = ws_s ? (32'h0 - ws_mag[31:0]) : ws_mag[31:0];
                ws_inexact = ws_g | ws_st;
            end
        end
    end : cvt_ws_eval

    //-----------------------------------------------------------------------------------
    // CVT.S.W: signed 32-bit integer -> IEEE 754 single
    //-----------------------------------------------------------------------------------
    wire        sw_s   = a[31];
    wire [31:0] sw_abs = sw_s ? (32'h0 - a) : a;                       // -2^31 -> 2^31

    logic [4:0]  sw_p;                  // position of the leading 1 (0..31)
    logic [31:0] sw_n;                  // sw_abs with the leading 1 at bit 31
    logic        sw_g, sw_st, sw_inc;
    logic [30:0] sw_packed;             // {exponent, fraction} + increment

    always_comb begin : cvt_sw_eval
        sw_p = 5'd0;
        for (int i = 0; i < 32; i++)
            if (sw_abs[i]) sw_p = 5'(i);                                // the highest set bit wins
        sw_n       = sw_abs << (5'd31 - sw_p);
        sw_g       = sw_n[7];
        sw_st      = |sw_n[6:0];
        sw_inc     = round_inc(sw_s, sw_n[8], sw_g, sw_st, rm);
        sw_packed  = {8'(8'd127 + {3'b000, sw_p}), sw_n[30:8]} + 31'(sw_inc);
        if (sw_abs == 32'h0) begin
            sw_result  = 32'h0;
            sw_inexact = 1'b0;
        end else begin
            sw_result  = {sw_s, sw_packed};
            sw_inexact = sw_g | sw_st;
        end
    end : cvt_sw_eval

endmodule : fp_convert
`default_nettype wire
