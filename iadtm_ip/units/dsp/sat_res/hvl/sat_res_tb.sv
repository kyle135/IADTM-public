//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        sat_res_tb.sv
// Module:      sat_res_tb
// Description: Self-checking testbench for sat_res and the sat_resize functions of
//              inc/sat_res.svh.
//
// The reference model works on the value as a 64-bit signed integer with ordinary
// signed compares against the W_OUT range: a different method from the design's
// guard-bit test. Each configuration checks o_y and o_overflow:
//   S: every W_INT from 1 to 8 with every W_OUT from 1 to 8, both SATURATE values
//      (128 configurations), every input value.
//   W: 16 wider configurations up to 64 bits (narrowing, widening, equal, one-bit
//      outputs and inputs, both modes): 0, +-1, both input extremes, every power of
//      two and its neighbours, the W_OUT range limits and their neighbours, and random
//      values, half of them near the limits.
//   I: a second module includes inc/sat_res.svh with its own parameters (as a user of
//      the functions would) and must agree with a sat_res instance.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

//---------------------------------------------------------------------------------------
// One configuration
//---------------------------------------------------------------------------------------
module sat_res_env
#(  parameter int W_INT    = 18,
    parameter int W_OUT    = 16,
    parameter bit SATURATE = 1'b1,
    parameter int N_RANDOM = 0
)  (
    output reg     done,
    output integer n_pass,
    output integer n_fail
);
    logic signed [W_INT-1:0] x = '0;
    wire  signed [W_OUT-1:0] y;
    wire                     ovf;

    sat_res #(.W_INT(W_INT), .W_OUT(W_OUT), .SATURATE(SATURATE)) u_dut
    (   .i_x        ( x   ),
        .o_y        ( y   ),
        .o_overflow ( ovf ));

    // W_OUT range, for narrowing configurations (W_OUT < W_INT <= 64, so W_OUT <= 63)
    localparam longint OUT_MAX = (W_OUT < 64) ? ((64'sd1 <<< (W_OUT - 1)) - 64'sd1) : 64'sd0;
    localparam longint OUT_MIN = (W_OUT < 64) ? (-(64'sd1 <<< (W_OUT - 1)))         : 64'sd0;

    /* verilator lint_off WIDTHEXPAND */
    /* verilator lint_off WIDTHTRUNC */
    task automatic check_value(input logic [63:0] raw);
        logic [W_INT-1:0]  v;
        logic signed [W_INT-1:0] vs;
        longint            xv, ev;
        logic [W_OUT-1:0]  exp_y;
        logic              exp_o;
        begin
            v  = raw[W_INT-1:0];
            vs = v;
            xv = vs;                                    // sign-extended to 64 bits
            if (W_OUT >= W_INT) begin
                exp_o = 1'b0;
                ev    = xv;
            end else begin
                exp_o = (xv > OUT_MAX) || (xv < OUT_MIN);
                ev    = (exp_o && SATURATE) ? ((xv > OUT_MAX) ? OUT_MAX : OUT_MIN) : xv;
            end
            exp_y = ev[W_OUT-1:0];
            x = v;
            #1;
            if (y !== exp_y || ovf !== exp_o) begin
                n_fail = n_fail + 1;
                if (n_fail <= 3)
                    $display("[FAIL] W_INT=%0d W_OUT=%0d SATURATE=%0d: x=%0d gave y=%0d overflow=%0b, expected y=%0d overflow=%0b",
                             W_INT, W_OUT, SATURATE, xv, $signed(y), ovf, $signed(exp_y), exp_o);
            end else begin
                n_pass = n_pass + 1;
            end
        end
    endtask
    /* verilator lint_on WIDTHTRUNC */
    /* verilator lint_on WIDTHEXPAND */

    longint k, b, lim;
    integer r;

    initial begin : RUN
        done   = 1'b0;
        n_pass = 0;
        n_fail = 0;
        #1;
        if (W_INT <= 12) begin
            for (k = 0; k < (64'sd1 <<< W_INT); k = k + 1) check_value(k);
        end else begin
            check_value(64'd0);
            check_value(64'd1);
            check_value({64{1'b1}});                                    // -1
            check_value(64'd1 << (W_INT - 1));                          // most negative input
            check_value((64'd1 << (W_INT - 1)) - 64'd1);                // most positive input
            for (b = 0; b < W_INT; b = b + 1) begin
                check_value(64'd1 << b);
                check_value((64'd1 << b) - 64'd1);
                check_value((64'd1 << b) + 64'd1);
                check_value(-(64'sd1 <<< b));
                check_value(-(64'sd1 <<< b) - 64'sd1);
                check_value(-(64'sd1 <<< b) + 64'sd1);
            end
            if (W_OUT < W_INT) begin
                for (b = -2; b <= 2; b = b + 1) begin
                    check_value(OUT_MAX + b);
                    check_value(OUT_MIN + b);
                end
            end
            for (r = 0; r < N_RANDOM; r = r + 1) begin
                if (r % 2 == 0 || W_OUT >= W_INT) begin
                    check_value({$urandom, $urandom});
                end else begin
                    lim = (r % 4 == 1) ? OUT_MAX : OUT_MIN;
                    check_value(lim + $signed($urandom_range(0, 64)) - 32);
                end
            end
        end
        done = 1'b1;
    end

endmodule : sat_res_env


//---------------------------------------------------------------------------------------
// Inline use: a module that includes the functions with its own parameters
//---------------------------------------------------------------------------------------
module sat_res_inline_user
#(  parameter int W_INT    = 20,
    parameter int W_OUT    = 12,
    parameter bit SATURATE = 1'b1
)  (
    input  wire signed [W_INT-1:0] i_x,
    output wire signed [W_OUT-1:0] o_y,
    output wire                    o_overflow
);
    `include "sat_res.svh"

    assign o_y        = sat_resize(i_x);
    assign o_overflow = sat_resize_overflow(i_x);
endmodule : sat_res_inline_user

module sat_res_inline_env
(   output reg     done,
    output integer n_pass,
    output integer n_fail
);
    localparam int W_INT = 20;
    localparam int W_OUT = 12;

    logic signed [W_INT-1:0] x = '0;
    wire  signed [W_OUT-1:0] y_mod, y_inl;
    wire                     o_mod, o_inl;
    integer                  r;

    sat_res             #(.W_INT(W_INT), .W_OUT(W_OUT), .SATURATE(1'b1)) u_mod (.i_x(x), .o_y(y_mod), .o_overflow(o_mod));
    sat_res_inline_user #(.W_INT(W_INT), .W_OUT(W_OUT), .SATURATE(1'b1)) u_inl (.i_x(x), .o_y(y_inl), .o_overflow(o_inl));

    initial begin : RUN
        done   = 1'b0;
        n_pass = 0;
        n_fail = 0;
        for (r = 0; r < 4000; r = r + 1) begin
            x = (r % 2 == 0) ? W_INT'($urandom) : W_INT'($signed($urandom_range(0, 8191)) - 4096);
            #1;
            if (y_inl !== y_mod || o_inl !== o_mod) begin
                n_fail = n_fail + 1;
                if (n_fail <= 3) $display("[FAIL] inline use: x=%0d gave y=%0d overflow=%0b, sat_res gave y=%0d overflow=%0b",
                                          x, y_inl, o_inl, y_mod, o_mod);
            end else begin
                n_pass = n_pass + 1;
            end
        end
        done = 1'b1;
    end
endmodule : sat_res_inline_env


//---------------------------------------------------------------------------------------
// Top
//---------------------------------------------------------------------------------------
module sat_res_tb;

    localparam int N_SMALL = 128;
    localparam int N_WIDE  = 16;
    localparam int N_ENV   = N_SMALL + N_WIDE + 1;

    // Wide configurations: {W_INT, W_OUT, SATURATE}
    function automatic int wide_w_int(input int k);
        case (k)
            0, 1:        wide_w_int = 18;
            2, 3:        wide_w_int = 32;
            4, 5:        wide_w_int = 16;
            6:           wide_w_int = 24;
            7, 8, 9, 10: wide_w_int = 64;
            11:          wide_w_int = 33;
            12:          wide_w_int = 40;
            13:          wide_w_int = 13;
            14:          wide_w_int = 64;
            default:     wide_w_int = 1;
        endcase
    endfunction

    function automatic int wide_w_out(input int k);
        case (k)
            0, 1, 2, 3:  wide_w_out = 16;
            4, 5:        wide_w_out = 32;
            6:           wide_w_out = 24;
            7, 8:        wide_w_out = 32;
            9:           wide_w_out = 63;
            10:          wide_w_out = 1;
            11:          wide_w_out = 32;
            12:          wide_w_out = 8;
            13:          wide_w_out = 12;
            14:          wide_w_out = 64;
            default:     wide_w_out = 64;
        endcase
    endfunction

    function automatic bit wide_sat(input int k);
        wide_sat = !(k == 1 || k == 3 || k == 5 || k == 8 || k == 12);
    endfunction

    wire [N_ENV-1:0] done;
    wire [31:0]      n_pass [0:N_ENV-1];
    wire [31:0]      n_fail [0:N_ENV-1];

    genvar g;
    generate
        for (g = 0; g < N_SMALL; g = g + 1) begin : G_SMALL
            sat_res_env #(.W_INT(1 + (g / 16) % 8), .W_OUT(1 + (g / 2) % 8), .SATURATE(g % 2), .N_RANDOM(0))
                u_env (.done(done[g]), .n_pass(n_pass[g]), .n_fail(n_fail[g]));
        end
        for (g = 0; g < N_WIDE; g = g + 1) begin : G_WIDE
            sat_res_env #(.W_INT(wide_w_int(g)), .W_OUT(wide_w_out(g)), .SATURATE(wide_sat(g)), .N_RANDOM(4000))
                u_env (.done(done[N_SMALL + g]), .n_pass(n_pass[N_SMALL + g]), .n_fail(n_fail[N_SMALL + g]));
        end
    endgenerate

    sat_res_inline_env u_inline (.done(done[N_ENV - 1]), .n_pass(n_pass[N_ENV - 1]), .n_fail(n_fail[N_ENV - 1]));

    integer i, total_pass, total_fail;

    initial begin : FINISH
        wait (&done === 1'b1);
        #1;
        total_pass = 0;
        total_fail = 0;
        for (i = 0; i < N_ENV; i = i + 1) begin
            total_pass = total_pass + n_pass[i];
            total_fail = total_fail + n_fail[i];
        end
        $display("sat_res: %0d configurations (%0d exhaustive, %0d wide, 1 inline use)", N_ENV, N_SMALL, N_WIDE);
        $display("SUMMARY: %0d PASS, %0d FAIL", total_pass, total_fail);
        if (total_fail == 0 && total_pass > 0) $display("[TEST] PASSED");
        else                                   $display("[TEST] FAILED");
        $finish;
    end

    initial begin : WATCHDOG
        #50_000_000;
        $display("[FAIL] watchdog: simulation did not finish");
        $display("[TEST] FAILED");
        $finish;
    end

endmodule : sat_res_tb
`default_nettype wire
