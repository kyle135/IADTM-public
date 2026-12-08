//-----------------------------------------------------------------------------
// Licensing:   Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// IP Name:     fixed_point_arithmetic
// Unit Name:   divide_sim_tb
// Type:        Standalone combinational testbench (non-UVM)
// Description: Comprehensive testbench for all 6 divide architectures.
//              Tests both unsigned and signed two's-complement modes.
//              Directed test vectors cover boundary cases; random phase exercises
//              the full input space.
//
// Test Phases:
//   Phase 1: Directed unsigned (15 vectors covering boundaries, power-of-2, etc.)
//   Phase 2: Directed signed (20 vectors covering +/- operands, corners)
//   Phase 3: Random unsigned (500 vectors)
//   Phase 4: Random signed (500 vectors)
//
// Expected: All 6 architectures pass all 1035 vectors (0 failures)
//
// Date:        2026-06-10
//-----------------------------------------------------------------------------

`default_nettype wire

module divide_sim_tb;
    parameter D = 32;
    parameter int ONLY = -1;             // -1: check all six; 0..5: only that architecture
    localparam SEED = 42;

    // Test vectors
    logic [D-1:0] dividend;
    logic [D-1:0] divisor;
    logic         signed_unsigned;

    // DUT outputs
    logic [D-1:0] quotient  [0:5];  // [0]=restoring, [1]=non_restoring, [2]=radix4_srt,
                                    // [3]=newton_raphson, [4]=goldschmidt, [5]=digit_recurrence
    logic [D-1:0] remainder [0:5];

    // Reference model outputs
    logic [D-1:0] expected_quotient;
    logic [D-1:0] expected_remainder;

    // Test statistics
    int total_vectors = 0;
    int failed_vectors = 0;
    int pass_count [0:5] = '{0,0,0,0,0,0};
    int fail_count [0:5] = '{0,0,0,0,0,0};

    string arch_names [0:5] = '{"restoring", "non_restoring", "radix4_srt", 
                                 "newton_raphson", "goldschmidt", "digit_recurrence"};

    task automatic compute_expected(
        input  logic [D-1:0] dvd,
        input  logic [D-1:0] dvs,
        input  logic         su,
        output logic [D-1:0] q_exp,
        output logic [D-1:0] r_exp
    );
        if (dvs == 0) begin
            q_exp = {D{1'b1}};
            r_exp = dvd;
        end else if (su && dvd == {1'b1, {(D-1){1'b0}}} && dvs == {D{1'b1}}) begin
            q_exp = {1'b1, {(D-1){1'b0}}};
            r_exp = {D{1'b0}};
        end else if (su) begin
            q_exp = $signed(dvd) / $signed(dvs);
            r_exp = $signed(dvd) % $signed(dvs);
        end else begin
            q_exp = dvd / dvs;
            r_exp = dvd % dvs;
        end
    endtask

    // With ONLY set, the other architectures see constant zero inputs.
    logic [D-1:0] dvd_in [0:5];
    logic [D-1:0] dvs_in [0:5];
    logic         su_in  [0:5];
    for (genvar g = 0; g < 6; g++) begin : g_in
        assign dvd_in[g] = (ONLY < 0 || ONLY == g) ? dividend        : '0;
        assign dvs_in[g] = (ONLY < 0 || ONLY == g) ? divisor         : '0;
        assign su_in[g]  = (ONLY < 0 || ONLY == g) ? signed_unsigned : 1'b0;
    end

    //-------------------------------------------------------------------------
    // DUT Instantiations (all 6 architectures)
    //-------------------------------------------------------------------------
    divide #(.D(D), .TOP("restoring"))           u_div_0 (.i_dividend(dvd_in[0]), .i_divisor(dvs_in[0]), .i_signed_unsigned(su_in[0]),
                                                            .o_quotient(quotient[0]), .o_remainder(remainder[0]));
    divide #(.D(D), .TOP("non_restoring"))       u_div_1 (.i_dividend(dvd_in[1]), .i_divisor(dvs_in[1]), .i_signed_unsigned(su_in[1]),
                                                            .o_quotient(quotient[1]), .o_remainder(remainder[1]));
    divide #(.D(D), .TOP("radix4_srt"))          u_div_2 (.i_dividend(dvd_in[2]), .i_divisor(dvs_in[2]), .i_signed_unsigned(su_in[2]),
                                                            .o_quotient(quotient[2]), .o_remainder(remainder[2]));
    divide #(.D(D), .TOP("newton_raphson"))      u_div_3 (.i_dividend(dvd_in[3]), .i_divisor(dvs_in[3]), .i_signed_unsigned(su_in[3]),
                                                            .o_quotient(quotient[3]), .o_remainder(remainder[3]));
    divide #(.D(D), .TOP("goldschmidt"))         u_div_4 (.i_dividend(dvd_in[4]), .i_divisor(dvs_in[4]), .i_signed_unsigned(su_in[4]),
                                                            .o_quotient(quotient[4]), .o_remainder(remainder[4]));
    divide #(.D(D), .TOP("digit_recurrence"))    u_div_5 (.i_dividend(dvd_in[5]), .i_divisor(dvs_in[5]), .i_signed_unsigned(su_in[5]),
                                                            .o_quotient(quotient[5]), .o_remainder(remainder[5]));

    //-------------------------------------------------------------------------
    // Reference Model (using SV operators)
    //-------------------------------------------------------------------------
    always_comb begin
        compute_expected(dividend, divisor, signed_unsigned, expected_quotient, expected_remainder);
    end

    //-------------------------------------------------------------------------
    // Test Stimulus and Checking
    //-------------------------------------------------------------------------
    initial begin
        $display("========================================================");
        $display("  divide_sim_tb: Comprehensive Divide Testbench");
        $display("  D = %0d bits, 6 architectures", D);
        $display("========================================================");

        // ===== PHASE 1: Directed Unsigned =====
        $display("\n[Phase 1] Directed Unsigned Vectors");
        test_directed_unsigned();

        // ===== PHASE 2: Directed Signed =====
        $display("\n[Phase 2] Directed Signed Vectors");
        test_directed_signed();

        // ===== PHASE 3: Random Unsigned =====
        $display("\n[Phase 3] Random Unsigned Vectors");
        test_random_unsigned(2000);

        // ===== PHASE 4: Random Signed =====
        $display("\n[Phase 4] Random Signed Vectors");
        test_random_signed(2000);

        // ===== Summary =====
        $display("\n========================================================");
        $display("  Test Summary");
        $display("========================================================");
        $display("Total vectors: %0d", total_vectors);
        $display("Failed vectors: %0d", failed_vectors);
        for (int i = 0; i < 6; i++) begin
            $display("  %s: %0d pass, %0d fail", arch_names[i], pass_count[i], fail_count[i]);
        end
        if (failed_vectors == 0) begin
            $display("\n✅ All tests PASSED!");
        end else begin
            $display("\n❌ Some tests FAILED!");
            $fatal(1, "divide_sim_tb: %0d of %0d vectors failed", failed_vectors, total_vectors);
        end
        $finish;
    end

    //-------------------------------------------------------------------------
    // Directed Unsigned Test Vectors
    //-------------------------------------------------------------------------
    task test_directed_unsigned();
        // [a / b] pairs covering important cases
        test_vector(32'h00000000, 32'h00000001, 1'b0);  // 0 / 1 = 0
        test_vector(32'hFFFFFFFF, 32'h00000001, 1'b0);  // max / 1 = max
        test_vector(32'h00000100, 32'h00000010, 1'b0);  // 256 / 16 = 16
        test_vector(32'h00001000, 32'h00000100, 1'b0);  // 4096 / 256 = 16
        test_vector(32'h80000000, 32'h40000000, 1'b0);  // 2^31 / 2^30 = 2
        test_vector(32'hAAAAAAAA, 32'h00000002, 1'b0);  // alternating / 2
        test_vector(32'h55555555, 32'h00000003, 1'b0);  // alternating / 3
        test_vector(32'h00000007, 32'h00000003, 1'b0);  // 7 / 3 = 2 rem 1
        test_vector(32'h0000000F, 32'h00000004, 1'b0);  // 15 / 4 = 3 rem 3
        test_vector(32'hFFFFFFFF, 32'hFFFFFFFF, 1'b0);  // max / max = 1
        test_vector(32'h12345678, 32'h00001234, 1'b0);  // pseudo-random
        test_vector(32'hDEADBEEF, 32'h0000CAFE, 1'b0);  // pseudo-random
        test_vector(32'hCAFEBABE, 32'h00DEAD, 1'b0);    // pseudo-random
        test_vector(32'h00100000, 32'h00000020, 1'b0);  // 2^20 / 2^5 = 2^15
        test_vector(32'h00000001, 32'hFFFFFFFF, 1'b0);  // 1 / max (edge case)
        test_vector(32'h12345678, 32'h00000000, 1'b0);  // divide by zero
        test_vector(32'hFFFFFFFF, 32'h80000000, 1'b0);  // max / 2^31
        test_vector(32'hFFFFFFFF, 32'h00000003, 1'b0);  // long quotient
    endtask

    //-------------------------------------------------------------------------
    // Directed Signed Test Vectors
    //-------------------------------------------------------------------------
    task test_directed_signed();
        // Signed test vectors (mix of +ve, -ve operands)
        test_vector(32'h7FFFFFFF, 32'h00000002, 1'b1);  // max_int / 2
        test_vector(32'h80000000, 32'hFFFFFFFF, 1'b1);  // min_int / -1 (overflow edge)
        test_vector(32'h00000100, 32'h00000010, 1'b1);  // 256 / 16 = 16
        test_vector(32'hFFFFFF00, 32'h00000010, 1'b1);  // -256 / 16 = -16
        test_vector(32'h00000100, 32'hFFFFFFF0, 1'b1);  // 256 / -16 = -16
        test_vector(32'hFFFFFF00, 32'hFFFFFFF0, 1'b1);  // -256 / -16 = 16
        test_vector(32'h00000007, 32'h00000003, 1'b1);  // 7 / 3 = 2 rem 1
        test_vector(32'hFFFFFFF9, 32'h00000003, 1'b1);  // -7 / 3 = -2 rem -1
        test_vector(32'h00000007, 32'hFFFFFFFD, 1'b1);  // 7 / -3 = -2 rem 1
        test_vector(32'hFFFFFFF9, 32'hFFFFFFFD, 1'b1);  // -7 / -3 = 2 rem -1
        test_vector(32'h00000001, 32'h00000001, 1'b1);  // 1 / 1 = 1
        test_vector(32'hFFFFFFFF, 32'hFFFFFFFF, 1'b1);  // -1 / -1 = 1
        test_vector(32'h00000001, 32'hFFFFFFFF, 1'b1);  // 1 / -1 = -1
        test_vector(32'hFFFFFFFF, 32'h00000001, 1'b1);  // -1 / 1 = -1
        test_vector(32'h40000000, 32'h00000004, 1'b1);  // 2^30 / 4 = 2^28
        test_vector(32'hC0000000, 32'h00000004, 1'b1);  // -(2^30) / 4 = -(2^28)
        test_vector(32'h00000010, 32'h00000003, 1'b1);  // 16 / 3 = 5 rem 1
        test_vector(32'hFFFFFFF0, 32'h00000003, 1'b1);  // -16 / 3 = -5 rem -1
        test_vector(32'h12345678, 32'h00000123, 1'b1);  // pseudo-random signed
        test_vector(32'h87654321, 32'hFFFF00FF, 1'b1);  // pseudo-random signed
    endtask

    //-------------------------------------------------------------------------
    // Random Unsigned Vectors
    //-------------------------------------------------------------------------
    task test_random_unsigned(int count);
        int i;

        // Seed once; $urandom(seed) on every call would return the same value each time.
        void'($urandom(SEED));
        for (i = 0; i < count; i++) begin
            dividend = $urandom();
            // Mix full-width divisors with small ones (long quotients) and powers of two.
            case (i % 4)
                0, 1:    divisor = $urandom();
                2:       divisor = D'($urandom_range(1, 1000));
                default: divisor = D'(1) << $urandom_range(0, D - 1);
            endcase
            if (divisor == 0) divisor = 1;  // Avoid divide-by-zero
            test_vector(dividend, divisor, 1'b0);
        end
    endtask

    //-------------------------------------------------------------------------
    // Random Signed Vectors
    //-------------------------------------------------------------------------
    task test_random_signed(int count);
        int i;

        // Seed once; $urandom(seed) on every call would return the same value each time.
        void'($urandom(SEED + 1000));
        for (i = 0; i < count; i++) begin
            dividend = $urandom();
            // Mix full-width divisors with small ones (long quotients) and powers of two.
            case (i % 4)
                0, 1:    divisor = $urandom();
                2:       divisor = D'($urandom_range(1, 1000));
                default: divisor = D'(1) << $urandom_range(0, D - 1);
            endcase
            if (divisor == 0) divisor = 1;  // Avoid divide-by-zero
            test_vector(dividend, divisor, 1'b1);
        end
    endtask

    //-------------------------------------------------------------------------
    // Test Vector Execution and Checking
    //-------------------------------------------------------------------------
    task test_vector(logic [D-1:0] dvd, logic [D-1:0] dvs, logic su);
        logic [D-1:0] q_exp, r_exp;
        int i;
        logic failed;

        dividend = dvd;
        divisor  = dvs;
        signed_unsigned = su;
        total_vectors++;

        #1;  // Let combinational logic settle (a time step: Verilator caps the #0 deltas of one time slot)

        // Compute expected values
        compute_expected(dvd, dvs, su, q_exp, r_exp);

        // Check all 6 architectures
        failed = 1'b0;
        for (i = 0; i < 6; i++) begin
            if (ONLY >= 0 && ONLY != i) begin
                // not checked in this build
            end else if (quotient[i] !== q_exp || remainder[i] !== r_exp) begin
                failed = 1'b1;
                fail_count[i]++;
            end else begin
                pass_count[i]++;
            end
        end

        if (failed) begin
            failed_vectors++;
            $display("  ❌ FAIL: %s / %s (SU=%b)", 
                     signed_unsigned ? $sformatf("%0d", $signed(dividend)) : $sformatf("0x%08X", dividend),
                     signed_unsigned ? $sformatf("%0d", $signed(divisor)) : $sformatf("0x%08X", divisor),
                     signed_unsigned);
            $display("     Expected Q=%0d (0x%08X), R=%0d (0x%08X)",
                     signed_unsigned ? $signed(q_exp) : q_exp, q_exp,
                     signed_unsigned ? $signed(r_exp) : r_exp, r_exp);
            for (i = 0; i < 6; i++) begin
                if (quotient[i] !== q_exp || remainder[i] !== r_exp) begin
                    $display("     %s:      Q=%0d (0x%08X), R=%0d (0x%08X)",
                             arch_names[i],
                             signed_unsigned ? $signed(quotient[i]) : quotient[i], quotient[i],
                             signed_unsigned ? $signed(remainder[i]) : remainder[i], remainder[i]);
                end
            end
        end
    endtask

endmodule
