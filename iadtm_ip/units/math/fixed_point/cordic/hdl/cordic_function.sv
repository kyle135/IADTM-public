//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     math
// Unit Name:   cordic_function
// Modeling:    RTL (range reduction + iterative cordic + scaling)
// Description: Elementary functions on signed fixed-point numbers, computed
//              by one cordic core with range reduction before it and gain
//              removal and rescaling after it. FUNCTION selects one:
//
//   FUNCTION   Inputs              Outputs                          o_error
//   "SIN_COS"  i_angle (BAM)       o_a = cos, o_b = sin             0
//   "POLAR"    i_a = x, i_b = y    o_a = sqrt(x^2+y^2),             magnitude
//                                  o_angle = atan2(y, x) (BAM)      saturated
//   "EXP"      i_a = x             o_a = e^x, o_b = sinh x,         any output
//                                  o_c = cosh x                     saturated
//   "LN"       i_a = w             o_a = ln w                       w <= 0
//   "SQRT"     i_a = w             o_a = sqrt w                     w < 0
//   "DIVIDE"   i_a = y, i_b = x    o_a = y / x                      x = 0 or
//                                                                   saturated
//
//              Numbers are W-bit two's complement with F fraction bits
//              (Q(W-F).F; the default W = 32, F = 16 is Q16.16). Angles are
//              32-bit signed BAM (2^32 = one turn, 32'h4000_0000 = +90 deg).
//              Results that do not fit saturate to the largest or smallest
//              W-bit value; unused outputs are 0. On o_error: LN gives the
//              smallest value, SQRT gives 0, DIVIDE by zero gives the largest
//              value with the sign of y.
//
//              Range reduction, so any representable input works:
//                POLAR:  x and y are shifted together so the larger
//                        magnitude has its top bit at bit FI-1 of the core.
//                EXP:    x = n ln2 + r with n = round(x / ln2), |r| <= ln2/2;
//                        hyperbolic rotation gives cosh r and sinh r, and
//                        e^x = 2^n (cosh r + sinh r),
//                        cosh x, sinh x = (2^n e^r +/- 2^-n e^-r) / 2.
//                LN:     w = m 2^e, m in [0.5, 1); hyperbolic vectoring with
//                        (m+1, m-1) gives ln(m)/2; ln w = 2 z + e ln2.
//                SQRT:   w = m 4^k, m in [0.25, 1); hyperbolic vectoring with
//                        (m+1/4, m-1/4) gives Kh sqrt(m); sqrt w = sqrt(m) 2^k.
//                DIVIDE: |y| normalized to [0.25, 0.5) and |x| to [0.5, 1);
//                        linear vectoring gives the ratio, then the exponent
//                        difference and the sign are applied.
//              The CORDIC gains are removed by constant multiplies (POLAR,
//              SQRT) or by starting from 1/K or 1/Kh (SIN_COS, EXP).
//
//              Internally the core runs with x/y in DI = 26 bits scaled by
//              2^FI (FI = 22), z in BAM or Q3.29, ITERATIONS iterations.
//              Accuracy (bit-exact model, W = 32, F = 16, ITERATIONS = 24):
//              within 1 LSB plus 2^-17 of the value for every function, and
//              atan2 within 1,540 BAM counts (0.00013 deg) for |v| >= 1.0.
//
//              Handshake: i_start is taken while o_busy is low. The result
//              loads and o_valid pulses ITERATIONS+1 clocks after the start
//              edge (the core's ITERATIONS, one for the output stage); o_busy
//              falls with o_valid, so a new start may come in the o_valid
//              cycle. Inputs need only be valid while i_start is high.
//
// Parameters:
//   FUNCTION   — "SIN_COS", "POLAR", "EXP", "LN", "SQRT" or "DIVIDE"
//   W          — Number width, 8..32 (default 32)
//   F          — Fraction bits, 1..22 and at most W-2 (default 16)
//   ITERATIONS — cordic iterations, 1..24 (default 24); fewer trade
//                accuracy for latency
//
// Ports:
//   i_clk, i_rst_n (active-low synchronous), i_start, o_busy, o_valid
//   i_a, i_b  [W-1:0]  — Operands (see table)
//   i_angle   [31:0]   — Angle operand (SIN_COS)
//   o_a, o_b, o_c [W-1:0] — Results (see table)
//   o_angle   [31:0]   — Angle result (POLAR)
//   o_error            — See table
//-----------------------------------------------------------------------------
`default_nettype none

module cordic_function
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter         FUNCTION   = "SIN_COS",   // Function, see table
    parameter integer W          = 32,          // Number width
    parameter integer F          = 16,          // Fraction bits
    parameter integer ITERATIONS = 24           // cordic iterations
)
(   //------------------------------------------//---------------------------------------
    // Clocks and control                       // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire             i_clk,              // System clock
    input  wire             i_rst_n,            // Active-low synchronous reset
    input  wire             i_start,            // Start pulse, taken while idle
    output wire             o_busy,             // Request in progress
    output reg              o_valid,            // Result valid pulse
    //------------------------------------------//---------------------------------------
    // Operands                                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [W-1:0]     i_a,                // Operand a
    input  wire [W-1:0]     i_b,                // Operand b
    input  wire [31:0]      i_angle,            // Angle operand (BAM)
    //------------------------------------------//---------------------------------------
    // Results                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output reg  [W-1:0]     o_a,                // Result a
    output reg  [W-1:0]     o_b,                // Result b
    output reg  [W-1:0]     o_c,                // Result c
    output reg  [31:0]      o_angle,            // Angle result (BAM)
    output reg              o_error             // Error / saturation
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam integer FI = 22;                 // Core x/y fraction bits
    localparam integer DI = 26;                 // Core x/y width
    localparam integer ZF = 29;                 // Core Q3.29 z fraction bits

    localparam FN_SIN_COS = (FUNCTION == "SIN_COS");
    localparam FN_POLAR   = (FUNCTION == "POLAR");
    localparam FN_EXP     = (FUNCTION == "EXP");
    localparam FN_LN      = (FUNCTION == "LN");
    localparam FN_SQRT    = (FUNCTION == "SQRT");
    localparam FN_DIVIDE  = (FUNCTION == "DIVIDE");

    localparam CORE_MODE  = (FN_SIN_COS || FN_EXP)   ? "ROTATION" : "VECTORING";
    localparam CORE_COORD = (FN_SIN_COS || FN_POLAR) ? "CIRCULAR"
                          : FN_DIVIDE                ? "LINEAR"   : "HYPERBOLIC";

    // Constants (K = 1.646760258, Kh = 0.828159361)
    localparam signed [63:0] INV_K_X0    = 64'sd2547003;    // round(2^22 / K)
    localparam signed [63:0] INV_KH_X0   = 64'sd5064610;    // round(2^22 / Kh)
    localparam signed [63:0] INV_K_Q24   = 64'sd10188014;   // round(2^24 / K)
    localparam signed [63:0] INV_KH_Q24  = 64'sd20258439;   // round(2^24 / Kh)
    localparam signed [63:0] LN2_FI      = 64'sd2907270;    // round(ln2 * 2^22)
    localparam signed [63:0] LN2_Q29     = 64'sd372130559;  // round(ln2 * 2^29)
    localparam signed [63:0] INV_LN2_Q24 = 64'sd24204406;   // round(2^24 / ln2)
    localparam signed [63:0] ONE_FI      = 64'sd1 <<< FI;   // 1.0 at the core scale

    //-----------------------------------------------------------------------------------
    // Helpers
    //-----------------------------------------------------------------------------------
    // v * 2^s with round-half-up on right shifts. s is clamped: above W every nonzero
    // value saturates anyway, below -64 the result is 0.
    function automatic signed [127:0] scale;
        input signed [127:0] v;
        input integer        s;
        integer              t;
        begin
            t = (s > W) ? (W + 1) : s;
            if (t < -64)     scale = '0;
            else if (t >= 0) scale = v <<< t;
            else             scale = (v + (128'sd1 <<< (-t - 1))) >>> (-t);
        end
    endfunction

    function automatic [W-1:0] saturate;
        input signed [127:0] v;
        begin
            if      (v > ((128'sd1 <<< (W - 1)) - 1)) saturate = {1'b0, {(W-1){1'b1}}};
            else if (v < -(128'sd1 <<< (W - 1)))      saturate = {1'b1, {(W-1){1'b0}}};
            else                                     saturate = v[W-1:0];
        end
    endfunction

    function automatic overflows;
        input signed [127:0] v;
        begin
            overflows = (v > ((128'sd1 <<< (W - 1)) - 1)) || (v < -(128'sd1 <<< (W - 1)));
        end
    endfunction

    // Index of the highest set bit (-1 for zero).
    function automatic integer msb;
        input [W:0] v;
        integer     i;
        begin
            msb = -1;
            for (i = 0; i <= W; i = i + 1)
                if (v[i]) msb = i;
        end
    endfunction

    // Nonnegative v shifted so its top bit lands at bit `target` (truncating).
    function automatic signed [63:0] normalize;
        input [W:0]   v;
        input integer shift;                    // msb(v) - target
        begin
            if (shift >= 0) normalize = $signed(64'(v) >> shift);
            else            normalize = $signed(64'(v) << (-shift));
        end
    endfunction

    //-----------------------------------------------------------------------------------
    // Range reduction (combinational, from the operands)
    //-----------------------------------------------------------------------------------
    reg  signed [63:0]  w_x0;                   // Core x
    reg  signed [63:0]  w_y0;                   // Core y
    reg  signed [63:0]  w_z0;                   // Core z
    reg  signed [31:0]  w_side;                 // Exponent / shift for the output stage
    reg                 w_negative;             // DIVIDE: negate the quotient
    reg                 w_zero;                 // Result is 0 (no core result used)
    reg                 w_error;                // Operand error

    reg  signed [63:0]  pre_a;                  // i_a sign-extended
    reg  signed [63:0]  pre_b;                  // i_b sign-extended
    reg         [W:0]   pre_abs_a;              // |i_a|
    reg         [W:0]   pre_abs_b;              // |i_b|
    reg  signed [63:0]  pre_product;            // EXP: x / ln2 at scale 2^(F+24)
    reg  signed [63:0]  pre_n;                  // EXP: round(x / ln2)
    reg  signed [63:0]  pre_r;                  // EXP: x - n ln2 at scale 2^FI
    integer             pre_p;                  // msb index
    integer             pre_s;                  // normalization shift
    integer             pre_s2;                 // second normalization shift
    integer             pre_e;                  // exponent

    always_comb begin : RANGE_REDUCTION
        pre_a       = 64'($signed(i_a));
        pre_b       = 64'($signed(i_b));
        pre_abs_a   = i_a[W-1] ? (W+1)'(-pre_a) : (W+1)'(pre_a);
        pre_abs_b   = i_b[W-1] ? (W+1)'(-pre_b) : (W+1)'(pre_b);
        pre_product = '0;
        pre_n       = '0;
        pre_r       = '0;
        pre_p       = 0;
        pre_s       = 0;
        pre_s2      = 0;
        pre_e       = 0;
        w_x0        = '0;
        w_y0        = '0;
        w_z0        = '0;
        w_side      = '0;
        w_negative  = 1'b0;
        w_zero      = 1'b0;
        w_error     = 1'b0;

        if (FN_SIN_COS) begin
            w_x0 = INV_K_X0;
            w_z0 = 64'($signed(i_angle));
        end
        else if (FN_POLAR) begin
            if (pre_abs_a == '0 && pre_abs_b == '0) begin
                w_zero = 1'b1;
            end
            else begin
                pre_p  = msb(pre_abs_a | pre_abs_b);
                pre_s  = pre_p - (FI - 1);
                w_x0   = (pre_s >= 0) ? (pre_a >>> pre_s) : (pre_a <<< (-pre_s));
                w_y0   = (pre_s >= 0) ? (pre_b >>> pre_s) : (pre_b <<< (-pre_s));
                w_side = pre_s;
            end
        end
        else if (FN_EXP) begin
            pre_product = pre_a * INV_LN2_Q24;
            pre_n       = (pre_product + (64'sd1 <<< (F + 23))) >>> (F + 24);
            pre_r       = (pre_a <<< (FI - F)) - pre_n * LN2_FI;
            w_x0        = INV_KH_X0;
            w_z0        = pre_r <<< (ZF - FI);
            w_side      = 32'(pre_n);
        end
        else if (FN_LN) begin
            if (i_a[W-1] || pre_abs_a == '0) begin
                w_error = 1'b1;
                w_x0    = ONE_FI;               // harmless core input
            end
            else begin
                pre_p  = msb(pre_abs_a);
                pre_s  = pre_p - (FI - 1);
                w_x0   = normalize(pre_abs_a, pre_s) + ONE_FI;
                w_y0   = normalize(pre_abs_a, pre_s) - ONE_FI;
                w_side = pre_s + FI - F;        // w = m 2^side, m in [0.5, 1)
            end
        end
        else if (FN_SQRT) begin
            if (i_a[W-1]) begin
                w_error = 1'b1;
                w_x0    = ONE_FI;
            end
            else if (pre_abs_a == '0) begin
                w_zero  = 1'b1;
                w_x0    = ONE_FI;
            end
            else begin
                pre_p = msb(pre_abs_a);
                pre_e = pre_p + 1 - F;          // exponent with m in [0.5, 1)
                if (pre_e % 2 != 0) begin       // odd: use m in [0.25, 0.5)
                    pre_s = pre_p - (FI - 2);
                    pre_e = pre_e + 1;
                end
                else begin
                    pre_s = pre_p - (FI - 1);
                end
                w_x0   = normalize(pre_abs_a, pre_s) + (ONE_FI >>> 2);
                w_y0   = normalize(pre_abs_a, pre_s) - (ONE_FI >>> 2);
                w_side = pre_e >>> 1;
            end
        end
        else if (FN_DIVIDE) begin
            if (pre_abs_b == '0) begin
                w_error    = 1'b1;
                w_negative = i_a[W-1];
                w_x0       = ONE_FI;
            end
            else if (pre_abs_a == '0) begin
                w_zero = 1'b1;
                w_x0   = ONE_FI;
            end
            else begin
                pre_s      = msb(pre_abs_a) - (FI - 2);     // |y| -> [0.25, 0.5)
                pre_s2     = msb(pre_abs_b) - (FI - 1);     // |x| -> [0.5, 1)
                w_y0       = normalize(pre_abs_a, pre_s);
                w_x0       = normalize(pre_abs_b, pre_s2);
                w_side     = pre_s - pre_s2 + F - ZF;
                w_negative = i_a[W-1] ^ i_b[W-1];
            end
        end
    end : RANGE_REDUCTION

    //-----------------------------------------------------------------------------------
    // Request registers and the core
    //-----------------------------------------------------------------------------------
    reg  signed [31:0]  r_side;
    reg                 r_negative;
    reg                 r_zero;
    reg                 r_error;
    wire                w_accept;
    wire                w_core_busy;
    wire                w_core_valid;
    wire [DI-1:0]       w_core_x;
    wire [DI-1:0]       w_core_y;
    wire [31:0]         w_core_z;

    assign w_accept = i_start && !o_busy;
    assign o_busy   = w_core_busy || w_core_valid;  // result still in the output stage

    always_ff @(posedge i_clk) begin : REQUEST
        if (!i_rst_n) begin
            r_side     <= '0;
            r_negative <= 1'b0;
            r_zero     <= 1'b0;
            r_error    <= 1'b0;
        end
        else if (w_accept) begin
            r_side     <= w_side;
            r_negative <= w_negative;
            r_zero     <= w_zero;
            r_error    <= w_error;
        end
    end : REQUEST

    cordic #(
        .D(DI), .ITERATIONS(ITERATIONS), .MODE(CORE_MODE), .COORD(CORE_COORD)
    ) u_cordic (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_start(w_accept),
        .o_busy(w_core_busy), .o_valid(w_core_valid),
        .i_x(w_x0[DI-1:0]), .i_y(w_y0[DI-1:0]), .i_z(w_z0[31:0]),
        .o_x(w_core_x), .o_y(w_core_y), .o_z(w_core_z)
    );

    //-----------------------------------------------------------------------------------
    // Output stage (combinational, from the core result and the request registers)
    //-----------------------------------------------------------------------------------
    reg  signed [127:0] post_x;                 // Core x, sign-extended
    reg  signed [127:0] post_y;                 // Core y
    reg  signed [127:0] post_z;                 // Core z
    reg  signed [127:0] post_t0;
    reg  signed [127:0] post_t1;
    reg  signed [127:0] post_t2;
    reg  [W-1:0]        p_a;
    reg  [W-1:0]        p_b;
    reg  [W-1:0]        p_c;
    reg  [31:0]         p_angle;
    reg                 p_error;

    always_comb begin : OUTPUT_STAGE
        post_x  = 128'($signed(w_core_x));
        post_y  = 128'($signed(w_core_y));
        post_z  = 128'($signed(w_core_z));
        post_t0 = '0;
        post_t1 = '0;
        post_t2 = '0;
        p_a     = '0;
        p_b     = '0;
        p_c     = '0;
        p_angle = '0;
        p_error = 1'b0;

        if (FN_SIN_COS) begin
            p_a = saturate(scale(post_x, F - FI));
            p_b = saturate(scale(post_y, F - FI));
        end
        else if (FN_POLAR) begin
            if (!r_zero) begin
                post_t0 = (post_x * INV_K_Q24 + (128'sd1 <<< 23)) >>> 24;  // gain removed
                post_t1 = scale(post_t0, r_side);
                p_a     = saturate(post_t1);
                p_error = overflows(post_t1);
                p_angle = w_core_z;
            end
        end
        else if (FN_EXP) begin
            post_t0 = scale(post_x + post_y, r_side + F - FI);         // e^x
            post_t1 = scale(post_x + post_y, r_side + F - FI - 1);     // e^x / 2
            post_t2 = scale(post_x - post_y, -r_side + F - FI - 1);    // e^-x / 2
            p_a     = saturate(post_t0);
            p_b     = saturate(post_t1 - post_t2);
            p_c     = saturate(post_t1 + post_t2);
            p_error = overflows(post_t0) || overflows(post_t1 - post_t2)
                   || overflows(post_t1 + post_t2);
        end
        else if (FN_LN) begin
            if (r_error) begin
                p_a     = {1'b1, {(W-1){1'b0}}};
                p_error = 1'b1;
            end
            else begin
                post_t0 = 2 * post_z + 128'(r_side) * LN2_Q29;
                p_a     = saturate(scale(post_t0, F - ZF));
            end
        end
        else if (FN_SQRT) begin
            if (r_error) begin
                p_error = 1'b1;
            end
            else if (!r_zero) begin
                post_t0 = (post_x * INV_KH_Q24 + (128'sd1 <<< 23)) >>> 24; // gain removed
                p_a     = saturate(scale(post_t0, r_side + F - FI));
            end
        end
        else if (FN_DIVIDE) begin
            if (r_error) begin
                p_a     = r_negative ? {1'b1, {(W-1){1'b0}}} : {1'b0, {(W-1){1'b1}}};
                p_error = 1'b1;
            end
            else if (!r_zero) begin
                post_t0 = scale(r_negative ? -post_z : post_z, r_side);
                p_a     = saturate(post_t0);
                p_error = overflows(post_t0);
            end
        end
    end : OUTPUT_STAGE

    always_ff @(posedge i_clk) begin : RESULT
        if (!i_rst_n) begin
            o_valid <= 1'b0;
            o_a     <= '0;
            o_b     <= '0;
            o_c     <= '0;
            o_angle <= '0;
            o_error <= 1'b0;
        end
        else begin
            o_valid <= w_core_valid;
            if (w_core_valid) begin
                o_a     <= p_a;
                o_b     <= p_b;
                o_c     <= p_c;
                o_angle <= p_angle;
                o_error <= p_error;
            end
        end
    end : RESULT

endmodule : cordic_function

`default_nettype wire
