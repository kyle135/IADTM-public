//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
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
module divide_sim_tb;
    parameter D = 32;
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
    int pass_count [0:5];
    int fail_count [0:5];

    function automatic string arch_name(input int idx);
        case (idx)
            0: arch_name = "restoring";
            1: arch_name = "non_restoring";
            2: arch_name = "radix4_srt";
            3: arch_name = "newton_raphson";
            4: arch_name = "goldschmidt";
            5: arch_name = "digit_recurrence";
            default: arch_name = "unknown";
        endcase
    endfunction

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

    //---------------------------------------------------------------------------------------
    // DUT Instantiations (all 6 architectures)
    //---------------------------------------------------------------------------------------
    divide
    #(  //------------------------------------//---------------------------------------------
        // Parameters                         // Descriptions
        //------------------------------------//---------------------------------------------
        .D                ( D              ), // Width of dividend/divisor
        .TOP              ( "restoring"    )) // Architecture type
    u_div_restoring                               //---------------------------------------------
    (   //------------------------------------//---------------------------------------------
        // Operands                           // Size & Descriptions
        //------------------------------------//---------------------------------------------
        .i_dividend       ( dividend       ), // [D] Input dividend
        .i_divisor        ( divisor        ), // [D] Input divisor
        .i_signed_unsigned( signed_unsigned), // [1] 0=unsigned, 1=signed two's complement
        //------------------------------------//---------------------------------------------
        // Results                            // Size & Descriptions
        //------------------------------------//---------------------------------------------
        .o_quotient       ( quotient[0]    ), // [D] Output quotient
        .o_remainder      ( remainder[0]   ));// [D] Output remainder

    divide
    #(  //------------------------------------//---------------------------------------------
        // Parameters                         // Descriptions
        //------------------------------------//---------------------------------------------
        .D                ( D              ), // Width of dividend/divisor
        .TOP              ( "non_restoring" )) // Architecture type
    u_div_non_restoring                           //---------------------------------------------
    (   //------------------------------------//---------------------------------------------
        // Operands                           // Size & Descriptions
        //------------------------------------//---------------------------------------------
        .i_dividend       ( dividend       ), // [D] Input dividend
        .i_divisor        ( divisor        ), // [D] Input divisor
        .i_signed_unsigned( signed_unsigned), // [1] 0=unsigned, 1=signed two's complement
        //------------------------------------//---------------------------------------------
        // Results                            // Size & Descriptions
        //------------------------------------//---------------------------------------------
        .o_quotient       ( quotient[1]    ), // [D] Output quotient
        .o_remainder      ( remainder[1]   ));// [D] Output remainder

    divide
    #(  //------------------------------------//---------------------------------------------
        // Parameters                         // Descriptions
        //------------------------------------//---------------------------------------------
        .D                ( D              ), // Width of dividend/divisor
        .TOP              ( "radix4_srt"   )) // Architecture type
    u_div_radix4_srt                              //---------------------------------------------
    (   //------------------------------------//---------------------------------------------
        // Operands                           // Size & Descriptions
        //------------------------------------//---------------------------------------------
        .i_dividend       ( dividend       ), // [D] Input dividend
        .i_divisor        ( divisor        ), // [D] Input divisor
        .i_signed_unsigned( signed_unsigned), // [1] 0=unsigned, 1=signed two's complement
        //------------------------------------//---------------------------------------------
        // Results                            // Size & Descriptions
        //------------------------------------//---------------------------------------------
        .o_quotient       ( quotient[2]    ), // [D] Output quotient
        .o_remainder      ( remainder[2]   ));// [D] Output remainder

    divide
    #(  //------------------------------------//---------------------------------------------
        // Parameters                         // Descriptions
        //------------------------------------//---------------------------------------------
        .D                ( D              ), // Width of dividend/divisor
        .TOP              ( "newton_raphson" )) // Architecture type
    u_div_newton_raphson                          //---------------------------------------------
    (   //------------------------------------//---------------------------------------------
        // Operands                           // Size & Descriptions
        //------------------------------------//---------------------------------------------
        .i_dividend       ( dividend       ), // [D] Input dividend
        .i_divisor        ( divisor        ), // [D] Input divisor
        .i_signed_unsigned( signed_unsigned), // [1] 0=unsigned, 1=signed two's complement
        //------------------------------------//---------------------------------------------
        // Results                            // Size & Descriptions
        //------------------------------------//---------------------------------------------
        .o_quotient       ( quotient[3]    ), // [D] Output quotient
        .o_remainder      ( remainder[3]   ));// [D] Output remainder

    divide
    #(  //------------------------------------//---------------------------------------------
        // Parameters                         // Descriptions
        //------------------------------------//---------------------------------------------
        .D                ( D              ), // Width of dividend/divisor
        .TOP              ( "goldschmidt"  )) // Architecture type
    u_div_goldschmidt                             //---------------------------------------------
    (   //------------------------------------//---------------------------------------------
        // Operands                           // Size & Descriptions
        //------------------------------------//---------------------------------------------
        .i_dividend       ( dividend       ), // [D] Input dividend
        .i_divisor        ( divisor        ), // [D] Input divisor
        .i_signed_unsigned( signed_unsigned), // [1] 0=unsigned, 1=signed two's complement
        //------------------------------------//---------------------------------------------
        // Results                            // Size & Descriptions
        //------------------------------------//---------------------------------------------
        .o_quotient       ( quotient[4]    ), // [D] Output quotient
        .o_remainder      ( remainder[4]   ));// [D] Output remainder

    divide
    #(  //------------------------------------//---------------------------------------------
        // Parameters                         // Descriptions
        //------------------------------------//---------------------------------------------
        .D                ( D              ), // Width of dividend/divisor
        .TOP              ( "digit_recurrence" )) // Architecture type
    u_div_digit_recurrence                        //---------------------------------------------
    (   //------------------------------------//---------------------------------------------
        // Operands                           // Size & Descriptions
        //------------------------------------//---------------------------------------------
        .i_dividend       ( dividend       ), // [D] Input dividend
        .i_divisor        ( divisor        ), // [D] Input divisor
        .i_signed_unsigned( signed_unsigned), // [1] 0=unsigned, 1=signed two's complement
        //------------------------------------//---------------------------------------------
        // Results                            // Size & Descriptions
        //------------------------------------//---------------------------------------------
        .o_quotient       ( quotient[5]    ), // [D] Output quotient
        .o_remainder      ( remainder[5]   ));// [D] Output remainder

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
        for (int i = 0; i < 6; i++) begin
            pass_count[i] = 0;
            fail_count[i] = 0;
        end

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
        test_random_unsigned(500);

        // ===== PHASE 4: Random Signed =====
        $display("\n[Phase 4] Random Signed Vectors");
        test_random_signed(500);

        // ===== Summary =====
        $display("\n========================================================");
        $display("  Test Summary");
        $display("========================================================");
        $display("Total vectors: %0d", total_vectors);
        $display("Failed vectors: %0d", failed_vectors);
        for (int i = 0; i < 6; i++) begin
            $display("  %s: %0d pass, %0d fail", arch_name(i), pass_count[i], fail_count[i]);
        end
        if (failed_vectors == 0) begin
            $display("\n✅ All tests PASSED!");
        end else begin
            $display("\n❌ Some tests FAILED!");
            $display("SIMULATION FAIL");   // the make recipe looks for this marker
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
        logic [63:0] seed;
        int i;

        seed = SEED;
        for (i = 0; i < count; i++) begin
            dividend = $urandom(seed);
            divisor  = $urandom(seed);
            if (divisor == 0) divisor = 1;  // Avoid divide-by-zero
            test_vector(dividend, divisor, 1'b0);
        end
    endtask

    //-------------------------------------------------------------------------
    // Random Signed Vectors
    //-------------------------------------------------------------------------
    task test_random_signed(int count);
        logic [63:0] seed;
        int i;

        seed = SEED + 1000;
        for (i = 0; i < count; i++) begin
            dividend = $urandom(seed);
            divisor  = $urandom(seed);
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

        // Let the six combinational dividers settle. #0 is not enough: Verilator
        // resumes this task before re-evaluating the DUTs, so every output read as 0.
        #1;

        // Compute expected values
        compute_expected(dvd, dvs, su, q_exp, r_exp);

        // Check all 6 architectures
        failed = 1'b0;
        for (i = 0; i < 6; i++) begin
            if (quotient[i] !== q_exp || remainder[i] !== r_exp) begin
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
                             arch_name(i),
                             signed_unsigned ? $signed(quotient[i]) : quotient[i], quotient[i],
                             signed_unsigned ? $signed(remainder[i]) : remainder[i], remainder[i]);
                end
            end
        end
    endtask

endmodule
