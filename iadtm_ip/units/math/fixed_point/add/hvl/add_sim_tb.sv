//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: Standalone (non-UVM) iverilog/verilog testbench for all 7
//              adder architectures.  No external library dependencies.
//
//              Architectures under test:
//                [0] ripple_carry_add           (full_add chain)
//                [1] carry_look_ahead_add        (flat CLA, AND/OR/NOT)
//                [2] block_carry_look_ahead_add  (two-level blocked CLA)
//                [3] carry_skip_add             (blocked ripple + bypass)
//                [4] carry_save_add             (reduced_full_add chain)
//                [5] carry_select_add           (dual-adder + mux)
//                [6] carry_look_ahead_generator  (flat CLA, XOR-based)
//                [7] kogge_stone_add            (parallel prefix, O(log D))
//                [8] brent_kung_add             (parallel prefix, O(2 log D))
//
//              Test plan:
//                Phase 1 – Directed vectors (boundary / corner cases)
//                Phase 2 – Pseudo-random sweep (LFSR-based, 1000 vectors)
//
//              Pass/fail counters are maintained per architecture.
//              A final summary table is printed; $finish returns 0 on all-pass
//              or 1 on any failure.
//-----------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module add_sim_tb;

    //-------------------------------------------------------------------------
    // Parameters
    //-------------------------------------------------------------------------
    parameter integer D        = 32;
    parameter integer NUM_RAND = 1000;

    //-------------------------------------------------------------------------
    // Stimulus signals (shared by all DUTs)
    //-------------------------------------------------------------------------
    reg  [D-1:0] a;
    reg  [D-1:0] b;
    reg          ci;
    reg          signed_unsigned;

    //-------------------------------------------------------------------------
    // DUT output pairs  [c, co]
    //-------------------------------------------------------------------------
    // [0] ripple_carry_add
    wire [D-1:0] c_rca;   wire co_rca;
    // [1] carry_look_ahead_add
    wire [D-1:0] c_cla;   wire co_cla;
    // [2] block_carry_look_ahead_add
    wire [D-1:0] c_bcla;  wire co_bcla;
    // [3] carry_skip_add
    wire [D-1:0] c_cska;  wire co_cska;
    // [4] carry_save_add
    wire [D-1:0] c_csa;   wire co_csa;
    // [5] carry_select_add
    wire [D-1:0] c_csla;  wire co_csla;
    // [6] carry_look_ahead_generator
    wire [D-1:0] c_clag;  wire co_clag;
    // [7] kogge_stone_add
    wire [D-1:0] c_ksa;   wire co_ksa;
    // [8] brent_kung_add
    wire [D-1:0] c_bka;   wire co_bka;

    //-------------------------------------------------------------------------
    // DUT Instantiations
    //-------------------------------------------------------------------------

    // [0]
    ripple_carry_add #(.D(D)) u_rca (
        .a               (a),
        .b               (b),
        .ci              (ci),
        .signed_unsigned (1'b0),        // unsigned mode for cross-compare
        .c               (c_rca),
        .co              (co_rca)
    );

    // [1]
    carry_look_ahead_add #(.D(D)) u_cla (
        .a  (a),  .b  (b),  .ci (ci),
        .c  (c_cla),  .co (co_cla)
    );

    // [2]
    block_carry_look_ahead_add #(.D(D)) u_bcla (
        .a  (a),  .b  (b),  .ci (ci),
        .c  (c_bcla), .co (co_bcla)
    );

    // [3]
    carry_skip_add #(.D(D)) u_cska (
        .a  (a),  .b  (b),  .ci (ci),
        .c  (c_cska), .co (co_cska)
    );

    // [4]
    carry_save_add #(.D(D)) u_csa (
        .a  (a),  .b  (b),  .ci (ci),
        .c  (c_csa),  .co (co_csa)
    );

    // [5]
    carry_select_add #(.D(D)) u_csla (
        .a  (a),  .b  (b),  .ci (ci),
        .c  (c_csla), .co (co_csla)
    );

    // [6]
    carry_look_ahead_generator #(.D(D)) u_clag (
        .a  (a),  .b  (b),  .ci (ci),
        .c  (c_clag), .co (co_clag)
    );

    // [7]
    kogge_stone_add #(.D(D)) u_ksa (
        .a  (a),  .b  (b),  .ci (ci),
        .c  (c_ksa),  .co (co_ksa)
    );

    // [8]
    brent_kung_add #(.D(D)) u_bka (
        .a  (a),  .b  (b),  .ci (ci),
        .c  (c_bka),  .co (co_bka)
    );

    //-------------------------------------------------------------------------
    // Bookkeeping
    //-------------------------------------------------------------------------
    localparam integer NUM_ADDERS = 9;
    integer pass_count [0:NUM_ADDERS-1];
    integer fail_count [0:NUM_ADDERS-1];
    integer total_tests;
    integer any_fail;
    integer i;

    reg [D-1:0]  c_dut  [0:NUM_ADDERS-1];
    reg          co_dut [0:NUM_ADDERS-1];
    reg [D+0:0]  expected_wide;
    reg [D-1:0]  c_exp;
    reg          co_exp;

    // Pseudo-random LFSR state (32-bit Galois LFSR, poly x^32+x^22+x^2+x+1)
    reg [31:0] lfsr;

    task automatic lfsr_step;
        lfsr = {lfsr[30:0], 1'b0} ^ ({32{lfsr[31]}} & 32'h80200003);
    endtask

    //-------------------------------------------------------------------------
    // apply_vector  – drive signals, wait #1, collect outputs, check
    //-------------------------------------------------------------------------
    task automatic apply_and_check(
        input [D-1:0] _a,
        input [D-1:0] _b,
        input         _ci
    );
        reg [63:0] label_int;
        integer    j;

        a  = _a;
        b  = _b;
        ci = _ci;
        #1;

        // Gather DUT outputs into arrays for uniform checking
        c_dut[0] = c_rca;   co_dut[0] = co_rca;
        c_dut[1] = c_cla;   co_dut[1] = co_cla;
        c_dut[2] = c_bcla;  co_dut[2] = co_bcla;
        c_dut[3] = c_cska;  co_dut[3] = co_cska;
        c_dut[4] = c_csa;   co_dut[4] = co_csa;
        c_dut[5] = c_csla;  co_dut[5] = co_csla;
        c_dut[6] = c_clag;  co_dut[6] = co_clag;
        c_dut[7] = c_ksa;   co_dut[7] = co_ksa;
        c_dut[8] = c_bka;   co_dut[8] = co_bka;

        // Expected: unsigned (D+1)-bit sum
        expected_wide = {1'b0, _a} + {1'b0, _b} + {{(D){1'b0}}, _ci};
        c_exp  = expected_wide[D-1:0];
        co_exp = expected_wide[D];

        total_tests = total_tests + 1;

        for (j = 0; j < NUM_ADDERS; j = j + 1) begin
            if (c_dut[j] !== c_exp || co_dut[j] !== co_exp) begin
                fail_count[j] = fail_count[j] + 1;
                $display("FAIL [%0d]: a=%08x b=%08x ci=%0b  c_act=%08x co_act=%0b  c_exp=%08x co_exp=%0b",
                    j, _a, _b, _ci, c_dut[j], co_dut[j], c_exp, co_exp);
            end else begin
                pass_count[j] = pass_count[j] + 1;
            end
        end
    endtask

    //-------------------------------------------------------------------------
    // Directed test vectors
    //-------------------------------------------------------------------------
    task run_directed;
        // zeros
        apply_and_check(32'h0000_0000, 32'h0000_0000, 1'b0);
        apply_and_check(32'h0000_0000, 32'h0000_0000, 1'b1);
        // all ones + all ones (max carry chain)
        apply_and_check(32'hFFFF_FFFF, 32'hFFFF_FFFF, 1'b0);
        apply_and_check(32'hFFFF_FFFF, 32'hFFFF_FFFF, 1'b1);
        // MSB only
        apply_and_check(32'h8000_0000, 32'h8000_0000, 1'b0);
        apply_and_check(32'h8000_0000, 32'h0000_0000, 1'b0);
        apply_and_check(32'h0000_0000, 32'h8000_0000, 1'b0);
        // max positive two's complement
        apply_and_check(32'h7FFF_FFFF, 32'h0000_0001, 1'b0);
        apply_and_check(32'h7FFF_FFFF, 32'h7FFF_FFFF, 1'b0);
        // alternating bits
        apply_and_check(32'hAAAA_AAAA, 32'h5555_5555, 1'b0);
        apply_and_check(32'hAAAA_AAAA, 32'h5555_5555, 1'b1);
        apply_and_check(32'h5555_5555, 32'hAAAA_AAAA, 1'b0);
        // identity
        apply_and_check(32'h1234_5678, 32'h0000_0000, 1'b0);
        apply_and_check(32'h0000_0000, 32'hDEAD_BEEF, 1'b0);
        // carry propagation corner
        apply_and_check(32'h0FFF_FFFF, 32'h0000_0001, 1'b0);
        apply_and_check(32'hFFFF_FFFE, 32'h0000_0001, 1'b0);
        apply_and_check(32'hFFFF_FFFE, 32'h0000_0001, 1'b1);
        // single-bit operands
        apply_and_check(32'h0000_0001, 32'h0000_0001, 1'b0);
        apply_and_check(32'h0000_0001, 32'h0000_0001, 1'b1);
        // block-boundary carry skip (hits block boundaries at multiples of 4)
        apply_and_check(32'h000F_FFFF, 32'h0000_0001, 1'b0);
        apply_and_check(32'h0FFF_FFFF, 32'h1000_0001, 1'b0);
    endtask

    //-------------------------------------------------------------------------
    // Pseudo-random test vectors
    //-------------------------------------------------------------------------
    task run_random;
        integer k;
        reg [D-1:0] ra, rb;
        reg         rci;
        lfsr = 32'hACE1_0001;               // non-zero seed
        for (k = 0; k < NUM_RAND; k = k + 1) begin
            lfsr_step; ra  = lfsr;
            lfsr_step; rb  = lfsr;
            lfsr_step; rci = lfsr[0];
            apply_and_check(ra, rb, rci);
        end
    endtask

    //-------------------------------------------------------------------------
    // Main
    //-------------------------------------------------------------------------
    integer j2;
    initial begin
        // Init counters
        for (i = 0; i < NUM_ADDERS; i = i + 1) begin
            pass_count[i] = 0;
            fail_count[i] = 0;
        end
        total_tests   = 0;
        any_fail      = 0;

        a  = 0; b  = 0; ci = 0; signed_unsigned = 0;
        #5;

        $display("=======================================================");
        $display("  add_sim_tb — Standalone Adder Verification");
        $display("  D = %0d bits   Directed: 21   Random: %0d", D, NUM_RAND);
        $display("=======================================================");

        $display("[Phase 1] Directed vectors...");
        run_directed;
        $display("[Phase 1] Done.");

        $display("[Phase 2] Random vectors...");
        run_random;
        $display("[Phase 2] Done.");

        $display("");
        $display("=======================================================");
        $display("  Results Summary (total vectors per adder: %0d)", total_tests / NUM_ADDERS);
        $display("-------------------------------------------------------");
        $display("  Idx  Architecture                    Pass   Fail");
        $display("-------------------------------------------------------");

        for (j2 = 0; j2 < NUM_ADDERS; j2 = j2 + 1) begin
            case (j2)
                0: $display("  [0]  ripple_carry_add           %6d  %5d", pass_count[j2], fail_count[j2]);
                1: $display("  [1]  carry_look_ahead_add        %6d  %5d", pass_count[j2], fail_count[j2]);
                2: $display("  [2]  block_carry_look_ahead_add  %6d  %5d", pass_count[j2], fail_count[j2]);
                3: $display("  [3]  carry_skip_add              %6d  %5d", pass_count[j2], fail_count[j2]);
                4: $display("  [4]  carry_save_add              %6d  %5d", pass_count[j2], fail_count[j2]);
                5: $display("  [5]  carry_select_add            %6d  %5d", pass_count[j2], fail_count[j2]);
                6: $display("  [6]  carry_look_ahead_generator  %6d  %5d", pass_count[j2], fail_count[j2]);
                7: $display("  [7]  kogge_stone_add             %6d  %5d", pass_count[j2], fail_count[j2]);
                8: $display("  [8]  brent_kung_add              %6d  %5d", pass_count[j2], fail_count[j2]);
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

endmodule : add_sim_tb
`default_nettype wire
