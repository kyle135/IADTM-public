//-----------------------------------------------------------------------------
// Licensing:   Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Author:      Kyle D. Gilsdorf
// IP Name:     math
// Unit Name:   cordic
// Modeling:    RTL (iterative, one CORDIC iteration per clock)
// Description: Generalized CORDIC: rotation or vectoring mode, in circular,
//              linear or hyperbolic coordinates, chosen by parameters. One
//              shared shift/add datapath runs one iteration per clock.
//
//              Iteration with shift k and direction d (+1 or -1):
//
//                circular:    x' = x - d*(y >>> k)
//                linear:      x' = x
//                hyperbolic:  x' = x + d*(y >>> k)
//                all:         y' = y + d*(x >>> k)
//                             z' = z - d*e(k)
//
//              with e(k) = atan(2^-k), 2^-k or atanh(2^-k). The direction is
//                rotation  (MODE = "ROTATION"):  d = +1 when z >= 0, drives z to 0
//                vectoring (MODE = "VECTORING"): d = +1 when y <  0, drives y to 0
//
//              Results (K = 1.646760258, Kh = 0.828159361; neither is
//              compensated):
//
//                COORD        ROTATION                      VECTORING
//                CIRCULAR     x = K (x0 cos z0 - y0 sin z0) x = K sqrt(x0^2 + y0^2)
//                             y = K (y0 cos z0 + x0 sin z0) z = z0 + atan2(y0, x0)
//                LINEAR       y = y0 + x0 z0                z = z0 + y0 / x0
//                HYPERBOLIC   x = Kh (x0 cosh z0 + y0 sinh z0) x = Kh sqrt(x0^2 - y0^2)
//                             y = Kh (y0 cosh z0 + x0 sinh z0) z = z0 + atanh(y0 / x0)
//
//              Common uses: circular rotation with x0 = 1/K, y0 = 0 gives
//              cos and sin; circular vectoring gives magnitude and phase;
//              linear gives multiply and divide; hyperbolic rotation with
//              x0 = 1/Kh, y0 = 0 gives cosh, sinh and e^z = x + y;
//              hyperbolic vectoring with x0 = w+1, y0 = w-1 gives
//              z = ln(w)/2, and with x0 = w+1/4, y0 = w-1/4 gives
//              x = Kh sqrt(w).
//
//              Shift sequence: k = 0, 1, 2, ... for circular and linear;
//              k = 1, 2, 3, 4, 4, 5, ..., 13, 13, 14, ... for hyperbolic
//              (k = 0 has no atanh; repeating k = 4 and 13 is what makes
//              hyperbolic CORDIC converge).
//
//              z format:
//                CIRCULAR:            32-bit signed BAM, 2^32 = one turn
//                                     (32'h4000_0000 = +90 deg), as in
//                                     cordic_rotation.
//                LINEAR, HYPERBOLIC:  32-bit signed Q3.29 (1.0 = 32'h2000_0000).
//
//              Convergence:
//                CIRCULAR:   any angle and any (x0, y0). Rotation requests
//                            outside +/-90 deg, and vectoring inputs with
//                            x0 < 0, are first turned by 180 deg (negate x and
//                            y, flip the BAM sign bit of z).
//                LINEAR:     rotation |z0| < 2; vectoring x0 > 0, |y0/x0| < 2.
//                HYPERBOLIC: rotation |z0| <= 1.118; vectoring x0 > 0,
//                            |y0/x0| <= 0.806.
//
//              Handshake / timing (edge 0 samples i_start), as cordic_rotation:
//                edge 0               : request captured, o_busy rises
//                edges 1..ITERATIONS  : iterations run
//                edge ITERATIONS      : o_x/o_y/o_z load, o_valid pulses one
//                                       cycle, o_busy falls
//                - i_x, i_y and i_z need only be valid while i_start is high.
//                - i_start is ignored while o_busy is high.
//                - A new i_start may come in the cycle o_valid is high: one
//                  result every ITERATIONS+1 clocks.
//                - o_x/o_y/o_z hold until the next result.
//
//              Notes:
//                - x and y must leave headroom for the circular gain K, for a
//                  1/Kh (1.207) hyperbolic pre-scale, and for the result;
//                  overflow wraps.
//                - Negating -2^(D-1) wraps to itself; avoid it on the circular
//                  180 deg pre-rotation.
//                - ITERATIONS must be 1..32, and the largest shift should be
//                  below D (a shift of D or more contributes only sign bits).
//                - Each iteration adds about one bit; accuracy is also limited
//                  by D, since each shift truncates.
//
// Parameters:
//   D          — Signed x/y width in bits (default 18).
//   ITERATIONS — Number of iterations, 1..32 (default 16).
//   MODE       — "ROTATION" or "VECTORING".
//   COORD      — "CIRCULAR", "LINEAR" or "HYPERBOLIC".
//
// Ports:
//   i_clk          — System clock
//   i_rst_n        — Active-low synchronous reset
//   i_start        — Start pulse, accepted only while idle
//   o_busy         — High while iterations are in progress
//   o_valid        — One-cycle pulse when o_x/o_y/o_z hold a new result
//   i_x, i_y [D-1:0] — Input vector (signed)
//   i_z     [31:0] — Input angle / accumulator (BAM or Q3.29, see above)
//   o_x, o_y [D-1:0] — Output vector (signed)
//   o_z     [31:0] — Output angle / accumulator
//-----------------------------------------------------------------------------
`default_nettype none

module cordic
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer D          = 18,          // Signed x/y width
    parameter integer ITERATIONS = 16,          // Iterations (1-32)
    parameter         MODE       = "ROTATION",  // "ROTATION" or "VECTORING"
    parameter         COORD      = "CIRCULAR"   // "CIRCULAR", "LINEAR" or "HYPERBOLIC"
)
(   //------------------------------------------//---------------------------------------
    // Clocks and control                       // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire             i_clk,              // System clock
    input  wire             i_rst_n,            // Active-low synchronous reset
    input  wire             i_start,            // Start pulse, accepted while idle
    output wire             o_busy,             // Iteration in progress
    output reg              o_valid,            // Result valid pulse
    //------------------------------------------//---------------------------------------
    // Request                                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [D-1:0]     i_x,                // Signed x
    input  wire [D-1:0]     i_y,                // Signed y
    input  wire [31:0]      i_z,                // Signed z (BAM or Q3.29)
    //------------------------------------------//---------------------------------------
    // Result                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output reg  [D-1:0]     o_x,                // Signed x
    output reg  [D-1:0]     o_y,                // Signed y
    output reg  [31:0]      o_z                 // Signed z
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam integer ZF            = 29;      // Q3.29 fraction bits (linear, hyperbolic)
    localparam integer COUNT_WIDTH   = 6;       // Counts 0..31
    localparam         IS_CIRCULAR   = (COORD == "CIRCULAR");
    localparam         IS_HYPERBOLIC = (COORD == "HYPERBOLIC");
    localparam         IS_VECTORING  = (MODE  == "VECTORING");
    localparam signed [31:0] QUARTER_TURN = 32'sh4000_0000;   // +90 deg in BAM

    //-----------------------------------------------------------------------------------
    // Elementary values
    //-----------------------------------------------------------------------------------
    // atan_bam(k)  = round(atan(2^-k) / (2*pi) * 2^32)
    // atanh_q29(k) = round(atanh(2^-k) * 2^29)
    // Both are indexed by the run-time shift, so each is a 32-entry constant ROM.
    function automatic [31:0] atan_bam;
        input [4:0] k;
        begin
            case (k)
                5'd0:  atan_bam = 32'h2000_0000;    // 45.000000000 deg
                5'd1:  atan_bam = 32'h12e4_051e;    // 26.565051177 deg
                5'd2:  atan_bam = 32'h09fb_385b;    // 14.036243468 deg
                5'd3:  atan_bam = 32'h0511_11d4;    // 7.125016349 deg
                5'd4:  atan_bam = 32'h028b_0d43;    // 3.576334375 deg
                5'd5:  atan_bam = 32'h0145_d7e1;    // 1.789910608 deg
                5'd6:  atan_bam = 32'h00a2_f61e;    // 0.895173710 deg
                5'd7:  atan_bam = 32'h0051_7c55;    // 0.447614171 deg
                5'd8:  atan_bam = 32'h0028_be53;    // 0.223810500 deg
                5'd9:  atan_bam = 32'h0014_5f2f;    // 0.111905677 deg
                5'd10: atan_bam = 32'h000a_2f98;    // 0.055952892 deg
                5'd11: atan_bam = 32'h0005_17cc;    // 0.027976453 deg
                5'd12: atan_bam = 32'h0002_8be6;    // 0.013988227 deg
                5'd13: atan_bam = 32'h0001_45f3;    // 0.006994114 deg
                5'd14: atan_bam = 32'h0000_a2fa;    // 0.003497057 deg
                5'd15: atan_bam = 32'h0000_517d;    // 0.001748528 deg
                5'd16: atan_bam = 32'h0000_28be;    // 0.000874264 deg
                5'd17: atan_bam = 32'h0000_145f;    // 0.000437132 deg
                5'd18: atan_bam = 32'h0000_0a30;    // 0.000218566 deg
                5'd19: atan_bam = 32'h0000_0518;    // 0.000109283 deg
                5'd20: atan_bam = 32'h0000_028c;    // 0.000054642 deg
                5'd21: atan_bam = 32'h0000_0146;    // 0.000027321 deg
                5'd22: atan_bam = 32'h0000_00a3;    // 0.000013660 deg
                5'd23: atan_bam = 32'h0000_0051;    // 0.000006830 deg
                5'd24: atan_bam = 32'h0000_0029;    // 0.000003415 deg
                5'd25: atan_bam = 32'h0000_0014;    // 0.000001708 deg
                5'd26: atan_bam = 32'h0000_000a;    // 0.000000854 deg
                5'd27: atan_bam = 32'h0000_0005;    // 0.000000427 deg
                5'd28: atan_bam = 32'h0000_0003;    // 0.000000213 deg
                5'd29: atan_bam = 32'h0000_0001;    // 0.000000107 deg
                5'd30: atan_bam = 32'h0000_0001;    // 0.000000053 deg
                5'd31: atan_bam = 32'h0000_0000;    // 0.000000027 deg
                default: atan_bam = 32'h0000_0000;
            endcase
        end
    endfunction

    function automatic [31:0] atanh_q29;
        input [4:0] k;
        begin
            case (k)
                5'd1:  atanh_q29 = 32'h1193_ea7b;    // 0.5493061443
                5'd2:  atanh_q29 = 32'h082c_577d;    // 0.2554128119
                5'd3:  atanh_q29 = 32'h0405_6247;    // 0.1256572141
                5'd4:  atanh_q29 = 32'h0200_ab11;    // 0.0625815715
                5'd5:  atanh_q29 = 32'h0100_1559;    // 0.0312601785
                5'd6:  atanh_q29 = 32'h0080_02ab;    // 0.0156262718
                5'd7:  atanh_q29 = 32'h0040_0055;    // 0.0078126590
                5'd8:  atanh_q29 = 32'h0020_000b;    // 0.0039062699
                5'd9:  atanh_q29 = 32'h0010_0001;    // 0.0019531275
                5'd10: atanh_q29 = 32'h0008_0000;    // 0.0009765628
                5'd11: atanh_q29 = 32'h0004_0000;    // 0.0004882813
                5'd12: atanh_q29 = 32'h0002_0000;    // 0.0002441406
                5'd13: atanh_q29 = 32'h0001_0000;    // 0.0001220703
                5'd14: atanh_q29 = 32'h0000_8000;    // 0.0000610352
                5'd15: atanh_q29 = 32'h0000_4000;    // 0.0000305176
                5'd16: atanh_q29 = 32'h0000_2000;    // 0.0000152588
                5'd17: atanh_q29 = 32'h0000_1000;    // 0.0000076294
                5'd18: atanh_q29 = 32'h0000_0800;    // 0.0000038147
                5'd19: atanh_q29 = 32'h0000_0400;    // 0.0000019073
                5'd20: atanh_q29 = 32'h0000_0200;    // 0.0000009537
                5'd21: atanh_q29 = 32'h0000_0100;    // 0.0000004768
                5'd22: atanh_q29 = 32'h0000_0080;    // 0.0000002384
                5'd23: atanh_q29 = 32'h0000_0040;    // 0.0000001192
                5'd24: atanh_q29 = 32'h0000_0020;    // 0.0000000596
                5'd25: atanh_q29 = 32'h0000_0010;    // 0.0000000298
                5'd26: atanh_q29 = 32'h0000_0008;    // 0.0000000149
                5'd27: atanh_q29 = 32'h0000_0004;    // 0.0000000075
                5'd28: atanh_q29 = 32'h0000_0002;    // 0.0000000037
                5'd29: atanh_q29 = 32'h0000_0001;    // 0.0000000019
                5'd30: atanh_q29 = 32'h0000_0000;    // 0.0000000009
                5'd31: atanh_q29 = 32'h0000_0000;    // 0.0000000005
                default: atanh_q29 = 32'h0000_0000;   // k = 0 is never used
            endcase
        end
    endfunction

    function automatic [31:0] linear_q29;       // 2^-k in Q3.29
        input [4:0] k;
        begin
            linear_q29 = (k <= ZF) ? (32'h2000_0000 >> k) : 32'h0000_0000;
        end
    endfunction

    //-----------------------------------------------------------------------------------
    // Registers and wires
    //-----------------------------------------------------------------------------------
    reg                         r_busy;         // Iterating
    reg  [COUNT_WIDTH-1:0]      r_count;        // Iterations done, 0..ITERATIONS-1
    reg  [4:0]                  r_shift;        // Shift k of this iteration
    reg  [3:0]                  r_fine;         // r_shift[1:0], one-hot
    reg  [7:0]                  r_coarse;       // r_shift[4:2], one-hot
    reg  signed [31:0]          r_elementary;   // e(r_shift)
    reg                         r_repeated;     // Hyperbolic: k = 4 or 13 already repeated
    reg  signed [D-1:0]         r_x;            // Working x
    reg  signed [D-1:0]         r_y;            // Working y
    reg  signed [31:0]          r_z;            // Working z

    wire                        w_turn;         // Circular 180 deg pre-rotation needed
    wire signed [D-1:0]         w_initial_x;    // x after pre-rotation
    wire signed [D-1:0]         w_initial_y;    // y after pre-rotation
    wire [31:0]                 w_initial_z;    // z after pre-rotation
    wire                        w_d_positive;   // d = +1
    wire signed [D-1:0]         w_x_shifted;    // x >>> k
    wire signed [D-1:0]         w_y_shifted;    // y >>> k
    wire signed [D-1:0]         w_next_x;       // x after this iteration
    wire signed [D-1:0]         w_next_y;       // y after this iteration
    wire signed [31:0]          w_next_z;       // z after this iteration
    wire [4:0]                  w_first_shift;  // k of the first iteration
    wire [4:0]                  w_next_shift;   // k + 1
    wire                        w_repeat;       // Hyperbolic: run this k once more

    //-----------------------------------------------------------------------------------
    // Combinational logic
    //-----------------------------------------------------------------------------------
    assign o_busy = r_busy;

    // Circular pre-rotation by 180 deg: (x, y) -> (-x, -y), z -> z + 180 deg (flip
    // the BAM sign bit). Rotation: when |z0| > 90 deg. Vectoring: when x0 < 0, so
    // that z = z0 + atan2(y0, x0) covers all four quadrants.
    generate
        if (IS_CIRCULAR && IS_VECTORING) begin : g_turn_vectoring
            assign w_turn = i_x[D-1];
        end
        else if (IS_CIRCULAR) begin : g_turn_rotation
            assign w_turn = ($signed(i_z) > QUARTER_TURN) || ($signed(i_z) < -QUARTER_TURN);
        end
        else begin : g_no_turn
            assign w_turn = 1'b0;
        end
    endgenerate

    assign w_initial_x = w_turn ? -$signed(i_x) : $signed(i_x);
    assign w_initial_y = w_turn ? -$signed(i_y) : $signed(i_y);
    assign w_initial_z = w_turn ? (i_z ^ 32'h8000_0000) : i_z;

    // Arithmetic right shift by {coarse, fine}, both one-hot: two AND-OR levels
    function automatic signed [D-1:0] shift_right;
        input signed [D-1:0] v;
        input [3:0] fine;
        input [7:0] coarse;
        reg signed [D-1:0] part;
        begin
            part        = '0;
            shift_right = '0;
            for (int i = 0; i < 4; i++) part        |= {D{fine[i]}}   & D'(v    >>> i);
            for (int i = 0; i < 8; i++) shift_right |= {D{coarse[i]}} & D'(part >>> (4 * i));
        end
    endfunction

    // a - b or a + b from one adder: the extra low bit carries in the + 1 of the subtraction
    function automatic signed [D-1:0] add_sub;
        input signed [D-1:0] a;
        input signed [D-1:0] b;
        input                subtract;
        reg                  unused;
        {add_sub, unused} = {a, 1'b1} + {b ^ {D{subtract}}, subtract};
    endfunction

    function automatic [31:0] elementary;       // e(k)
        input [4:0] k;
        elementary = IS_CIRCULAR ? atan_bam(k) : IS_HYPERBOLIC ? atanh_q29(k) : linear_q29(k);
    endfunction

    // Direction: rotation follows the sign of z, vectoring the sign of y.
    assign w_d_positive = IS_VECTORING ? r_y[D-1] : ~r_z[31];

    assign w_x_shifted  = shift_right(r_x, r_fine, r_coarse);
    assign w_y_shifted  = shift_right(r_y, r_fine, r_coarse);

    generate
        if (IS_CIRCULAR) begin : g_x_circular
            assign w_next_x = add_sub(r_x, w_y_shifted, w_d_positive);
        end
        else if (IS_HYPERBOLIC) begin : g_x_hyperbolic
            assign w_next_x = add_sub(r_x, w_y_shifted, !w_d_positive);
        end
        else begin : g_x_linear
            assign w_next_x = r_x;
        end
    endgenerate

    logic w_unused_z;
    assign w_next_y = add_sub(r_y, w_x_shifted, !w_d_positive);
    assign {w_next_z, w_unused_z} = {r_z, 1'b1} + {r_elementary ^ {32{w_d_positive}}, w_d_positive};

    // Shift sequence. Hyperbolic starts at k = 1 and runs k = 4 and k = 13 twice.
    assign w_first_shift = IS_HYPERBOLIC ? 5'd1 : 5'd0;
    assign w_repeat      = IS_HYPERBOLIC && !r_repeated
                        && ((r_shift == 5'd4) || (r_shift == 5'd13));
    assign w_next_shift  = r_shift + 5'd1;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // The shift and what the next iteration needs decoded from it, one clock ahead: decoding r_shift in
    // front of the shifters and adders missed 10 ns at sky130's slow corner. While idle they wait at the
    // first iteration, which also puts them right after a reset, so they need no reset of their own.
    always_ff @(posedge i_clk) begin : SHIFT_SEQUENCE
        if (!r_busy) begin
            r_shift      <= w_first_shift;
            r_fine       <= 4'd1 << w_first_shift[1:0];
            r_coarse     <= 8'd1;
            r_elementary <= elementary(w_first_shift);
        end
        else if (!w_repeat) begin
            r_shift      <= w_next_shift;
            r_fine       <= 4'd1 << w_next_shift[1:0];
            r_coarse     <= 8'd1 << w_next_shift[4:2];
            r_elementary <= elementary(w_next_shift);
        end
    end : SHIFT_SEQUENCE

    always_ff @(posedge i_clk) begin : CORDIC_SEQUENCE
        if (!i_rst_n) begin
            r_busy     <= 1'b0;
            r_count    <= '0;
            r_repeated <= 1'b0;
            r_x        <= '0;
            r_y        <= '0;
            r_z        <= '0;
            o_valid    <= 1'b0;
            o_x        <= '0;
            o_y        <= '0;
            o_z        <= '0;
        end
        else begin
            o_valid <= 1'b0;
            if (!r_busy) begin
                if (i_start) begin
                    r_busy     <= 1'b1;
                    r_count    <= '0;
                    r_repeated <= 1'b0;
                    r_x        <= w_initial_x;
                    r_y        <= w_initial_y;
                    r_z        <= w_initial_z;
                end
            end
            else begin
                r_x <= w_next_x;
                r_y <= w_next_y;
                r_z <= w_next_z;
                r_repeated <= w_repeat;
                if (r_count == COUNT_WIDTH'(ITERATIONS-1)) begin
                    r_busy  <= 1'b0;
                    o_valid <= 1'b1;
                    o_x     <= w_next_x;
                    o_y     <= w_next_y;
                    o_z     <= w_next_z;
                end
                else begin
                    r_count <= r_count + 1'b1;
                end
            end
        end
    end : CORDIC_SEQUENCE

endmodule : cordic

`default_nettype wire
