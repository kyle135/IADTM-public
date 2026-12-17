// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// Module:   fp_convert_d
// Purpose:  The double-precision conversions of CP1 (FEAT-051, the R3010 FPA of the
//           R3000A mode), rounded in the mode rm (FCSR.RM: 0 nearest even, 1 toward
//           zero, 2 toward +inf, 3 toward -inf):
//
//   * CVT.D.S - IEEE 754 single -> double. Exact: a denormal single is normalised.
//   * CVT.D.W - signed int32 -> double. Exact.
//   * CVT.S.D - double -> single, rounded by fp_round at binary32 (the function of
//     math/floating_point's units, kept in step with them), so overflow (to inf or the
//     largest finite value), underflow (tiny before rounding and inexact) and inexact
//     are those of the arithmetic.
//   * CVT.W.D - double -> signed int32, as fp_convert's CVT.W.S: NaN, infinity and
//     values that round outside [-2^31, 2^31 - 1] give 0x7FFF_FFFF, or 0x8000_0000 for
//     a large negative value, with Invalid (no Inexact).
//
//   NaNs are legacy MIPS: the fraction's top bit set marks a signalling NaN. A NaN
//   cannot cross formats bit for bit, so CVT.D.S and CVT.S.D give the target format's
//   default NaN (0x7FF7_FFFF_FFFF_FFFF, 0x7FBF_FFFF), with Invalid for a signalling
//   one. (The R3000A mode raises Unimplemented for any NaN here instead.)
//
// Output is combinational; coprocessor_1 issues these as arithmetic ops, held in EX for
// FPU_LATENCY cycles like CVT.W.S (BUG-060).
//---------------------------------------------------------------------------------------
`default_nettype none
module fp_convert_d
(   //----------------------------------//--------------------------------------------------
    // Inputs / Outputs                 // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire  [63:0] ad,             // Double operand (CVT.S.D, CVT.W.D)
    input  wire  [31:0] as,             // Single (CVT.D.S) or word (CVT.D.W) operand
    input  wire  [1:0]  rm,             // Rounding mode (FCSR.RM)
    output logic [63:0] ds_result,      // CVT.D.S result
    output logic        ds_invalid,     // CVT.D.S Invalid (signalling NaN)
    output logic [63:0] dw_result,      // CVT.D.W result
    output logic [31:0] sd_result,      // CVT.S.D result
    output logic        sd_invalid,     // CVT.S.D Invalid (signalling NaN)
    output logic        sd_overflow,    // CVT.S.D Overflow
    output logic        sd_underflow,   // CVT.S.D Underflow
    output logic        sd_inexact,     // CVT.S.D Inexact
    output logic [31:0] wd_result,      // CVT.W.D result (signed int32)
    output logic        wd_invalid,     // CVT.W.D Invalid (NaN, infinity or out of range)
    output logic        wd_inexact      // CVT.W.D Inexact
);

    //-----------------------------------------------------------------------------------
    // fp_round at binary32 (the generic function of math/floating_point's add/subtract,
    // multiply and divide units, with D = 32: keep the four in step)
    //-----------------------------------------------------------------------------------
    localparam int D     = 32;
    localparam int EW    = 8;
    localparam int MW    = 23;
    localparam int EMAX  = 255;
    localparam int XW    = EW + 5;
    localparam int RW    = MW + 4;
    localparam int SW    = $clog2(RW);

    function automatic logic [D+2:0] fp_round(
        input logic                 sign,
        input logic signed [XW-1:0] e,
        input logic        [RW-1:0] mant,
        input logic                 sticky,
        input logic        [1:0]    rm_i
    );
        logic        [RW-1:0] m;
        logic                 st;
        logic        [EW-1:0] exp_field;
        logic signed [XW-1:0] sh;
        logic                 g;
        logic                 rs;
        logic                 inexact;
        logic                 inc;
        logic        [D-1:0]  packed_r;
        logic                 ovf;
        logic                 to_inf;
        logic        [D-1:0]  res;
        m  = mant;
        st = sticky;
        if (e < XW'(1)) begin
            sh = XW'(1) - e;
            if (sh >= XW'(RW)) begin
                st = st | (|m);
                m  = '0;
            end else begin
                st = st | (|(m & ~({RW{1'b1}} << sh[SW-1:0])));
                m  = m >> sh[SW-1:0];
            end
            exp_field = '0;
        end else begin
            exp_field = (e > XW'(EMAX - 1)) ? EW'(EMAX) : e[EW-1:0];
        end
        g       = m[2];
        rs      = m[1] | m[0] | st;
        inexact = g | rs;
        case (rm_i)
            2'd0:    inc = g & (rs | m[3]);
            2'd1:    inc = 1'b0;
            2'd2:    inc = ~sign & inexact;
            default: inc =  sign & inexact;
        endcase
        packed_r = {1'b0, exp_field, m[RW-2:3]} + D'(inc);
        ovf      = (e > XW'(EMAX - 1)) || (packed_r[D-2:MW] == {EW{1'b1}});
        to_inf   = (rm_i == 2'd0) || ((rm_i == 2'd2) && !sign) || ((rm_i == 2'd3) && sign);
        if (ovf)
            res = to_inf ? {sign, {EW{1'b1}}, {MW{1'b0}}}
                         : {sign, {(EW-1){1'b1}}, 1'b0, {MW{1'b1}}};
        else
            res = {sign, packed_r[D-2:0]};
        return {inexact | ovf, (e < XW'(1)) & inexact, ovf, res};
    endfunction : fp_round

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
    // Double operand fields
    //-----------------------------------------------------------------------------------
    wire        d_s    = ad[63];
    wire [10:0] d_e    = ad[62:52];
    wire [51:0] d_f    = ad[51:0];
    wire        d_nan  = (d_e == 11'h7FF) && (d_f != '0);
    wire        d_snan = d_nan && d_f[51];
    wire        d_inf  = (d_e == 11'h7FF) && (d_f == '0);
    wire        d_zero = (ad[62:0] == '0);
    wire [52:0] d_sig  = {(d_e != 11'h000), d_f};                       // denormal: no implicit 1

    //-----------------------------------------------------------------------------------
    // CVT.S.D: double -> single
    //   Normalise the significand to bit 52, then round its top 27 bits (24 significant,
    //   guard, round) with the rest as sticky, at the single-biased exponent.
    //-----------------------------------------------------------------------------------
    logic [5:0]           sd_lz;
    logic [52:0]          sd_n;
    logic signed [XW-1:0] sd_e;
    logic [D+2:0]         sd_rnd;
    always_comb begin : cvt_sd_eval
        sd_lz = 6'd53;
        for (int i = 0; i <= 52; i++)
            if (d_sig[i]) sd_lz = 6'(52 - i);
        sd_n   = d_sig << sd_lz;
        sd_e   = XW'($signed({1'b0, (d_e == 11'h000) ? 11'd1 : d_e})) - XW'(sd_lz) - XW'(1023 - 127);
        sd_rnd = fp_round(d_s, sd_e, sd_n[52:26], |sd_n[25:0], rm);
        sd_invalid   = d_snan;
        sd_overflow  = 1'b0;
        sd_underflow = 1'b0;
        sd_inexact   = 1'b0;
        if (d_nan)
            sd_result = 32'h7FBF_FFFF;                                  // default NaN
        else if (d_inf)
            sd_result = {d_s, 8'hFF, 23'h0};
        else if (d_zero)
            sd_result = {d_s, 31'h0};
        else begin
            sd_result    = sd_rnd[31:0];
            sd_overflow  = sd_rnd[32];
            sd_underflow = sd_rnd[33];
            sd_inexact   = sd_rnd[34];
        end
    end : cvt_sd_eval

    //-----------------------------------------------------------------------------------
    // CVT.W.D: double -> signed 32-bit integer
    //   value = d_sig * 2^(d_eu - 52); wd_wide = {d_sig, 33'b0} = value * 2^(85 - d_eu),
    //   so wd_wide >> (84 - d_eu) is twice the value: bit 0 is the guard (the half) and
    //   bits 32:1 the integer part, for -1 <= d_eu <= 31.
    //-----------------------------------------------------------------------------------
    wire signed [12:0] d_eu = $signed({2'b00, (d_e == 11'h000) ? 11'd1 : d_e}) - 13'sd1023;

    logic [85:0] wd_wide;
    logic [6:0]  wd_sh;
    logic [85:0] wd_t;
    logic [31:0] wd_ip;
    logic        wd_g, wd_st;
    logic [32:0] wd_mag;
    always_comb begin : cvt_wd_eval
        wd_wide    = {d_sig, 33'h0};
        wd_sh      = 7'(13'sd84 - d_eu);
        wd_t       = wd_wide >> wd_sh;
        wd_ip      = '0;
        wd_g       = 1'b0;
        wd_st      = 1'b0;
        wd_mag     = '0;
        wd_result  = '0;
        wd_invalid = 1'b0;
        wd_inexact = 1'b0;
        if (d_e == 11'h7FF) begin                                       // NaN or infinity
            wd_result  = 32'h7FFF_FFFF;
            wd_invalid = 1'b1;
        end else if (d_eu > 13'sd31) begin                              // |x| >= 2^32
            wd_result  = d_s ? 32'h8000_0000 : 32'h7FFF_FFFF;
            wd_invalid = 1'b1;
        end else begin
            if (d_eu < -13'sd1) begin                                   // |x| < 0.5
                wd_st = (d_sig != '0);
            end else begin                                              // wd_sh = 53 .. 85
                wd_ip = wd_t[32:1];
                wd_g  = wd_t[0];
                wd_st = |(wd_wide & ((86'd1 << wd_sh) - 86'd1));
            end
            wd_mag = {1'b0, wd_ip} + 33'(round_inc(d_s, wd_ip[0], wd_g, wd_st, rm));
            if (d_s ? (wd_mag > 33'h0_8000_0000) : (wd_mag > 33'h0_7FFF_FFFF)) begin
                wd_result  = d_s ? 32'h8000_0000 : 32'h7FFF_FFFF;
                wd_invalid = 1'b1;
            end else begin
                wd_result  = d_s ? (32'h0 - wd_mag[31:0]) : wd_mag[31:0];
                wd_inexact = wd_g | wd_st;
            end
        end
    end : cvt_wd_eval

    //-----------------------------------------------------------------------------------
    // CVT.D.S: single -> double (exact)
    //-----------------------------------------------------------------------------------
    wire        s_s   = as[31];
    wire [7:0]  s_e   = as[30:23];
    wire [22:0] s_f   = as[22:0];
    logic [4:0]  ds_p;                  // denormal: position of the leading 1 (0..22)
    logic [23:0] ds_n;
    always_comb begin : cvt_ds_eval
        ds_p = 5'd0;
        for (int i = 0; i < 23; i++)
            if (s_f[i]) ds_p = 5'(i);
        ds_n       = {1'b0, s_f} << (5'd23 - ds_p);                    // leading 1 at bit 23
        ds_invalid = (s_e == 8'hFF) && s_f[22];
        if (s_e == 8'hFF)
            ds_result = (s_f == '0) ? {s_s, 11'h7FF, 52'h0} : 64'h7FF7_FFFF_FFFF_FFFF;
        else if (s_e == 8'h00)
            ds_result = (s_f == '0) ? {s_s, 63'h0}
                                    : {s_s, 11'(11'd874 + {6'b0, ds_p}), ds_n[22:0], 29'h0};
        else
            ds_result = {s_s, 11'(11'd896 + {3'b0, s_e}), s_f, 29'h0};
    end : cvt_ds_eval

    //-----------------------------------------------------------------------------------
    // CVT.D.W: signed 32-bit integer -> double (exact)
    //-----------------------------------------------------------------------------------
    wire        w_s   = as[31];
    wire [31:0] w_abs = w_s ? (32'h0 - as) : as;                       // -2^31 -> 2^31
    logic [4:0]  dw_p;
    logic [31:0] dw_n;
    always_comb begin : cvt_dw_eval
        dw_p = 5'd0;
        for (int i = 0; i < 32; i++)
            if (w_abs[i]) dw_p = 5'(i);
        dw_n = w_abs << (5'd31 - dw_p);
        if (w_abs == '0)
            dw_result = 64'h0;
        else
            dw_result = {w_s, 11'(11'd1023 + {6'b0, dw_p}), dw_n[30:0], 21'h0};
    end : cvt_dw_eval

endmodule : fp_convert_d
`default_nettype wire
