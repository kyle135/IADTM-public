// Author: Kyle D. Gilsdorf



package floating_point_hdl_pkg;

    // ---------------------------------------------------------------------------
    // IEEE 754-2019 floating-point packed structs.
    // Field order: {sign, exponent, mantissa} — MSB to LSB, matching the wire
    // encoding on a bus (sign = bit[N-1], mantissa = bits[M-1:0]).
    //
    // Single (binary32):  1 sign +  8 exponent + 23 mantissa =  32 bits total
    // Double (binary64):  1 sign + 11 exponent + 52 mantissa =  64 bits total
    // Quad   (binary128): 1 sign + 15 exponent +112 mantissa = 128 bits total
    //
    // Bias:  SP=127 (8'h7F), DP=1023 (11'h3FF), QP=16383 (15'h3FFF)
    // ---------------------------------------------------------------------------

    // IEEE 754 Single Precision (binary32) — 32 bits
    typedef struct packed {
        logic        sign;        // [31]    : 0=positive, 1=negative
        logic [7:0]  exponent;    // [30:23] : biased exponent (bias=127)
        logic [22:0] mantissa;    // [22: 0] : fraction (implied leading 1 for normals)
    } fp32_s;

    // IEEE 754 Double Precision (binary64) — 64 bits
    typedef struct packed {
        logic         sign;       // [63]    : 0=positive, 1=negative
        logic [10:0]  exponent;   // [62:52] : biased exponent (bias=1023)
        logic [51:0]  mantissa;   // [51: 0] : fraction (implied leading 1 for normals)
    } fp64_s;

    // IEEE 754 Quadruple Precision (binary128) — 128 bits
    typedef struct packed {
        logic          sign;      // [127]     : 0=positive, 1=negative
        logic [14:0]   exponent;  // [126:112] : biased exponent (bias=16383)
        logic [111:0]  mantissa;  // [111:  0] : fraction (implied leading 1 for normals)
    } fp128_s;

endpackage : floating_point_hdl_pkg