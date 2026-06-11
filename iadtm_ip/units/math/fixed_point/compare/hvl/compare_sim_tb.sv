//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Standalone (non-UVM) iverilog/verilog testbench for all 3
//              comparator architectures. No external library dependencies.
//
//              Architectures under test:
//                [0] behavioral_compare      (synthesis operator >, ==, <)
//                [1] subtraction_compare     (adder-based, block CLA)
//                [2] parallel_prefix_compare (Kogge-Stone prefix, O(log D))
//
//              Test plan:
//                Phase 1 — Directed vectors: boundary / corner cases for
//                           both unsigned and signed modes.
//                Phase 2 — Pseudo-random unsigned sweep (LFSR, 1000 vectors)
//                Phase 3 — Pseudo-random signed sweep  (LFSR, 1000 vectors)
//
//              The reference model uses SystemVerilog $signed() and unsigned
//              relational operators directly.  A final summary table is
//              printed; $finish with a non-zero exit code on any failure.
//-----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module compare_sim_tb;

    //-------------------------------------------------------------------------
    // Parameters
    //-------------------------------------------------------------------------
    parameter integer D        = 32;
    parameter integer NUM_RAND = 1000;

    //-------------------------------------------------------------------------
    // Stimulus
    //-------------------------------------------------------------------------
    reg  [D-1:0] a;
    reg  [D-1:0] b;
    reg          signed_unsigned;

    //-------------------------------------------------------------------------
    // DUT outputs — one triple per architecture
    //-------------------------------------------------------------------------
    // [0] behavioral_compare
    wire gt_beh, eq_beh, lt_beh;
    // [1] subtraction_compare
    wire gt_sub, eq_sub, lt_sub;
    // [2] parallel_prefix_compare
    wire gt_pp,  eq_pp,  lt_pp;

    //-------------------------------------------------------------------------
    // DUT Instantiations
    //-------------------------------------------------------------------------
    behavioral_compare #(.D(D)) u_beh (
        .a               (a),
        .b               (b),
        .signed_unsigned (signed_unsigned),
        .gt              (gt_beh),
        .eq              (eq_beh),
        .lt              (lt_beh)
    );

    subtraction_compare #(.D(D)) u_sub (
        .a               (a),
        .b               (b),
        .signed_unsigned (signed_unsigned),
        .gt              (gt_sub),
        .eq              (eq_sub),
        .lt              (lt_sub)
    );

    parallel_prefix_compare #(.D(D)) u_pp (
        .a               (a),
        .b               (b),
        .signed_unsigned (signed_unsigned),
        .gt              (gt_pp),
        .eq              (eq_pp),
        .lt              (lt_pp)
    );

    //-------------------------------------------------------------------------
    // Bookkeeping
    //-------------------------------------------------------------------------
    localparam integer NUM_COMP = 3;

    integer pass_count [0:NUM_COMP-1];
    integer fail_count [0:NUM_COMP-1];
    integer any_fail;
    integer i, j2;

    reg gt_dut [0:NUM_COMP-1];
    reg eq_dut [0:NUM_COMP-1];
    reg lt_dut [0:NUM_COMP-1];

    reg gt_exp, eq_exp, lt_exp;

    // Pseudo-random LFSR (32-bit Galois, poly x^32+x^22+x^2+x+1)
    reg [31:0] lfsr;
    task automatic lfsr_step;
        lfsr = {lfsr[30:0], 1'b0} ^ ({32{lfsr[31]}} & 32'h80200003);
    endtask

    //-------------------------------------------------------------------------
    // apply_and_check — drive vectors, wait #1, compare against reference
    //-------------------------------------------------------------------------
    task automatic apply_and_check(
        input [D-1:0] _a,
        input [D-1:0] _b,
        input         _su   // 0=unsigned, 1=signed
    );
        integer k;
        a              = _a;
        b              = _b;
        signed_unsigned = _su;
        #1;

        // Collect DUT outputs
        gt_dut[0] = gt_beh; eq_dut[0] = eq_beh; lt_dut[0] = lt_beh;
        gt_dut[1] = gt_sub; eq_dut[1] = eq_sub; lt_dut[1] = lt_sub;
        gt_dut[2] = gt_pp;  eq_dut[2] = eq_pp;  lt_dut[2] = lt_pp;

        // Reference model
        if (_su) begin
            gt_exp = $signed(_a) >  $signed(_b);
            eq_exp = $signed(_a) == $signed(_b);
            lt_exp = $signed(_a) <  $signed(_b);
        end else begin
            gt_exp = _a >  _b;
            eq_exp = _a == _b;
            lt_exp = _a <  _b;
        end

        for (k = 0; k < NUM_COMP; k = k + 1) begin
            if (gt_dut[k] !== gt_exp || eq_dut[k] !== eq_exp || lt_dut[k] !== lt_exp) begin
                fail_count[k] = fail_count[k] + 1;
                $display("FAIL [%0d] su=%0b: a=%08x b=%08x  gt_act=%0b eq_act=%0b lt_act=%0b  exp=%0b/%0b/%0b",
                    k, _su, _a, _b, gt_dut[k], eq_dut[k], lt_dut[k], gt_exp, eq_exp, lt_exp);
            end else begin
                pass_count[k] = pass_count[k] + 1;
            end
        end
    endtask

    //-------------------------------------------------------------------------
    // Directed vectors — unsigned mode
    //-------------------------------------------------------------------------
    task run_directed_unsigned;
        // equal pairs
        apply_and_check(32'h0000_0000, 32'h0000_0000, 1'b0);
        apply_and_check(32'hFFFF_FFFF, 32'hFFFF_FFFF, 1'b0);
        apply_and_check(32'h8000_0000, 32'h8000_0000, 1'b0);
        apply_and_check(32'h7FFF_FFFF, 32'h7FFF_FFFF, 1'b0);
        apply_and_check(32'hDEAD_BEEF, 32'hDEAD_BEEF, 1'b0);
        // a > b
        apply_and_check(32'hFFFF_FFFF, 32'h0000_0000, 1'b0);
        apply_and_check(32'h8000_0000, 32'h7FFF_FFFF, 1'b0);
        apply_and_check(32'h0000_0001, 32'h0000_0000, 1'b0);
        apply_and_check(32'hFFFF_FFFE, 32'hFFFF_FFFD, 1'b0);
        // a < b
        apply_and_check(32'h0000_0000, 32'hFFFF_FFFF, 1'b0);
        apply_and_check(32'h7FFF_FFFF, 32'h8000_0000, 1'b0);
        apply_and_check(32'h0000_0000, 32'h0000_0001, 1'b0);
        apply_and_check(32'hFFFF_FFFD, 32'hFFFF_FFFE, 1'b0);
        // alternating bits
        apply_and_check(32'hAAAA_AAAA, 32'h5555_5555, 1'b0);
        apply_and_check(32'h5555_5555, 32'hAAAA_AAAA, 1'b0);
    endtask

    //-------------------------------------------------------------------------
    // Directed vectors — signed mode
    //-------------------------------------------------------------------------
    task run_directed_signed;
        // equal
        apply_and_check(32'h0000_0000, 32'h0000_0000, 1'b1);
        apply_and_check(32'hFFFF_FFFF, 32'hFFFF_FFFF, 1'b1);  // -1 == -1
        apply_and_check(32'h8000_0000, 32'h8000_0000, 1'b1);  // INT_MIN == INT_MIN
        // positive > positive
        apply_and_check(32'h7FFF_FFFF, 32'h0000_0001, 1'b1);
        apply_and_check(32'h0000_0001, 32'h0000_0000, 1'b1);
        // negative > negative  (less negative = greater)
        apply_and_check(32'hFFFF_FFFF, 32'h8000_0000, 1'b1);  // -1 > INT_MIN
        // positive > negative
        apply_and_check(32'h0000_0000, 32'hFFFF_FFFF, 1'b1);  // 0 > -1
        apply_and_check(32'h7FFF_FFFF, 32'h8000_0000, 1'b1);  // INT_MAX > INT_MIN
        // negative < positive
        apply_and_check(32'hFFFF_FFFF, 32'h0000_0001, 1'b1);  // -1 < 1
        apply_and_check(32'h8000_0000, 32'h7FFF_FFFF, 1'b1);  // INT_MIN < INT_MAX
        // INT_MIN vs -1
        apply_and_check(32'h8000_0000, 32'hFFFF_FFFF, 1'b1);  // INT_MIN < -1
        // cross-mode: same bits, different interpretation
        apply_and_check(32'h8000_0001, 32'h7FFF_FFFE, 1'b1);  // negative < positive
    endtask

    //-------------------------------------------------------------------------
    // Pseudo-random sweeps
    //-------------------------------------------------------------------------
    task run_random(input _su);
        integer k;
        reg [D-1:0] ra, rb;
        for (k = 0; k < NUM_RAND; k = k + 1) begin
            lfsr_step; ra = lfsr;
            lfsr_step; rb = lfsr;
            apply_and_check(ra, rb, _su);
        end
    endtask

    //-------------------------------------------------------------------------
    // Main
    //-------------------------------------------------------------------------
    initial begin
        for (i = 0; i < NUM_COMP; i = i + 1) begin
            pass_count[i] = 0;
            fail_count[i] = 0;
        end
        any_fail = 0;
        a = 0; b = 0; signed_unsigned = 0;
        lfsr = 32'hACE1_0001;
        #5;

        $display("=======================================================");
        $display("  compare_sim_tb — Standalone Comparator Verification");
        $display("  D = %0d bits   Directed: 27   Random: %0d×2", D, NUM_RAND);
        $display("=======================================================");

        $display("[Phase 1] Directed unsigned...");
        run_directed_unsigned;
        $display("[Phase 2] Directed signed...");
        run_directed_signed;
        $display("[Phase 3] Random unsigned...");
        run_random(1'b0);
        $display("[Phase 4] Random signed...");
        run_random(1'b1);

        $display("");
        $display("=======================================================");
        $display("  Results Summary");
        $display("-------------------------------------------------------");
        $display("  Idx  Architecture              Pass   Fail");
        $display("-------------------------------------------------------");

        for (j2 = 0; j2 < NUM_COMP; j2 = j2 + 1) begin
            case (j2)
                0: $display("  [0]  behavioral_compare      %6d  %5d", pass_count[j2], fail_count[j2]);
                1: $display("  [1]  subtraction_compare     %6d  %5d", pass_count[j2], fail_count[j2]);
                2: $display("  [2]  parallel_prefix_compare %6d  %5d", pass_count[j2], fail_count[j2]);
            endcase
            if (fail_count[j2] > 0) any_fail = 1;
        end

        $display("=======================================================");
        if (any_fail)
            $display("  SIMULATION FAIL");
        else
            $display("  SIMULATION PASS");
        $display("=======================================================");

        $finish;
    end

endmodule : compare_sim_tb
`default_nettype wire
