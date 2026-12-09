//-----------------------------------------------------------------------------
// Licensing:   Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   multiply_sim_tb
// Type:        Standalone combinational testbench (non-UVM)
// Description: All seven multiply architectures (behavioral, array, shift_add, booth,
//              wallace, dadda, karatsuba) side by side against the SystemVerilog `*` on
//              the full 2*D-bit product, unsigned and signed two's complement.
//                Phase 1: directed corners in both modes (0, 1, -1, the most negative
//                         and most positive values, alternating bit patterns, powers
//                         of two);
//                Phase 2: every operand pair in both modes when D <= 8 (2 x 65,536 at
//                         D = 8), otherwise NRAND random pairs per mode.
//              ONLY = 0..6 checks one architecture (the others see zero inputs).
//              Prints "All tests PASSED" when nothing fails.
//-----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module multiply_sim_tb;
    parameter int D     = 32;
    parameter int ONLY  = -1;
    parameter int NRAND = 20000;
    localparam int R = 2 * D;
    localparam int N = 7;

    logic [D-1:0] a, b;
    logic         su;
    wire  [R-1:0] c [N];
    string        names [N] = '{"behavioral", "array", "shift_add", "booth", "wallace", "dadda", "karatsuba"};

    logic [D-1:0] a_in [N], b_in [N];
    logic         su_in [N];
    for (genvar g = 0; g < N; g++) begin : g_in
        assign a_in[g]  = (ONLY < 0 || ONLY == g) ? a  : '0;
        assign b_in[g]  = (ONLY < 0 || ONLY == g) ? b  : '0;
        assign su_in[g] = (ONLY < 0 || ONLY == g) ? su : 1'b0;
    end

    multiply #(.D(D), .R(R), .TOP("behavioral")) u_m0 (.a(a_in[0]), .b(b_in[0]), .signed_unsigned(su_in[0]), .c(c[0]));
    multiply #(.D(D), .R(R), .TOP("array"))      u_m1 (.a(a_in[1]), .b(b_in[1]), .signed_unsigned(su_in[1]), .c(c[1]));
    multiply #(.D(D), .R(R), .TOP("shift_add"))  u_m2 (.a(a_in[2]), .b(b_in[2]), .signed_unsigned(su_in[2]), .c(c[2]));
    multiply #(.D(D), .R(R), .TOP("booth"))      u_m3 (.a(a_in[3]), .b(b_in[3]), .signed_unsigned(su_in[3]), .c(c[3]));
    multiply #(.D(D), .R(R), .TOP("wallace"))    u_m4 (.a(a_in[4]), .b(b_in[4]), .signed_unsigned(su_in[4]), .c(c[4]));
    multiply #(.D(D), .R(R), .TOP("dadda"))      u_m5 (.a(a_in[5]), .b(b_in[5]), .signed_unsigned(su_in[5]), .c(c[5]));
    multiply #(.D(D), .R(R), .TOP("karatsuba"))  u_m6 (.a(a_in[6]), .b(b_in[6]), .signed_unsigned(su_in[6]), .c(c[6]));

    int pass_n [N], fail_n [N];
    int vectors = 0;

    function automatic logic [R-1:0] ref_mul(input logic [D-1:0] x, input logic [D-1:0] y, input logic s);
        logic signed [R-1:0] xs = R'($signed(x)), ys = R'($signed(y));
        logic        [R-1:0] xu = R'(x),          yu = R'(y);
        return s ? R'(xs * ys) : R'(xu * yu);
    endfunction

    task automatic apply(input logic [D-1:0] x, input logic [D-1:0] y, input logic s);
        logic [R-1:0] e;
        a = x; b = y; su = s;
        #1;
        e = ref_mul(x, y, s);
        vectors++;
        for (int k = 0; k < N; k++) begin
            if (ONLY >= 0 && ONLY != k) continue;
            if (c[k] === e) pass_n[k]++;
            else begin
                if (fail_n[k] < 5)
                    $display("  FAIL %-10s %s a=%h b=%h got %h expected %h", names[k], s ? "signed  " : "unsigned", x, y, c[k], e);
                fail_n[k]++;
            end
        end
    endtask

    initial begin
        logic [D-1:0] corner [$];
        int failed = 0;
        $display("multiply_sim_tb: D = %0d, %s", D, (ONLY < 0) ? "all seven architectures" : names[ONLY]);
        for (int k = 0; k < N; k++) begin pass_n[k] = 0; fail_n[k] = 0; end

        // Phase 1: directed corners
        corner = '{'0, D'(1), D'(2), D'(3), {D{1'b1}}, {1'b1, {(D-1){1'b0}}}, {1'b0, {(D-1){1'b1}}},
                   {(D/2){2'b01}}, {(D/2){2'b10}}, {1'b1, {(D-2){1'b0}}, 1'b1}, D'(1) << (D/2), ~(D'(1) << (D/2))};
        foreach (corner[i]) foreach (corner[j]) begin
            apply(corner[i], corner[j], 1'b0);
            apply(corner[i], corner[j], 1'b1);
        end

        // Phase 2: exhaustive or random
        if (D <= 8) begin
            for (int x = 0; x < (1 << D); x++)
                for (int y = 0; y < (1 << D); y++) begin
                    apply(D'(x), D'(y), 1'b0);
                    apply(D'(x), D'(y), 1'b1);
                end
        end else begin
            void'($urandom(42));
            for (int i = 0; i < NRAND; i++) begin
                logic [D-1:0] x, y;
                for (int w = 0; w < D; w += 32) begin
                    x[w +: 32] = $urandom();
                    y[w +: 32] = $urandom();
                end
                apply(x, y, 1'b0);
                apply(x, y, 1'b1);
            end
        end

        $display("multiply_sim_tb: %0d vectors", vectors);
        for (int k = 0; k < N; k++) begin
            if (ONLY >= 0 && ONLY != k) continue;
            $display("  %-10s %0d pass, %0d fail", names[k], pass_n[k], fail_n[k]);
            failed += fail_n[k];
        end
        if (failed == 0) $display("All tests PASSED");
        else $display("FAILED: %0d mismatches", failed);
        $finish;
    end
endmodule : multiply_sim_tb

`default_nettype wire
