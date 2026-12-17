// Author: Kyle D. Gilsdorf
`default_nettype none
`timescale 1ns/1ps
//-----------------------------------------------------------------------------
// true_dual_port_memory_tb - directed self-checking TB for the symmetric
// true-dual-port memory. Every test exercises Port A and Port B together so
// the round-trips between the two ports are real, not single-port shadow plays.
//
// DUT1 (u_dut):      RESET_RDAT=0 — default, no read-port reset.
// DUT2 (u_dut_rst):  RESET_RDAT=1 — sync reset of o_ardat / o_brdat.
// DUT3 (u_dut_init): MEM_INIT_FILE preloaded from a hex file.
//
// Clocks: i_aclk = 100 MHz, i_bclk = ~71 MHz (different periods so the read on
// one port and write on the other don't share an edge by construction).
//
// Tests:
//   T1: A writes 8 entries; B reads each back; verify (READ_FIRST).
//   T2: B writes 3 entries; A reads them back; verify Port B can also write.
//   T3: i_aena=0 holds o_ardat across multiple i_aclk edges.
//   T4: i_bena=0 holds o_brdat across multiple i_bclk edges.
//   T5: A read with i_awena=1 same cycle => o_ardat == OLD mem (READ_FIRST proof).
//   T6: Byte-strobe write on Port A — only strobed lanes update.
//   T7: Byte-strobe write on Port B — only strobed lanes update (symmetry).
//   T8: RESET_RDAT=1 — pulse i_arst_n=0, i_brst_n=0 and verify o_*rdat → 0.
//   T9: MEM_INIT_FILE — read addresses 0..3 on both ports, verify preload.
//
// tdp_env (eight configurations) covers asymmetric widths and the read-during-write modes.
// Random traffic on both ports, each limited to its own half of the bit space, is compared
// every clock with a flat-bit reference model (a registered read follows READ_MODE_x:
// READ_FIRST, WRITE_FIRST merges the strobed bytes, NO_CHANGE holds on a write), with directed
// layout and cross-port checks (lowest storage word in the LSBs):
//   t0: 32/32 modes A=0 B=1        t1: 32/32 modes A=2 B=0       t2: DA=32 DB=8  modes 1/2
//   t3: DA=8 DB=32 modes 2/1       t4: DA=16 DB=64 combinational  t5: DA=9 DB=36 modes 1/1, RESET_RDAT
//   t6: 8/8 modes 1/2, RESET_RDAT  t7: DA=64 DB=16 modes 1/0
//
// tdp_fifo_env (six configurations) exercises tdp_cdc_fifo against a bit-stream scoreboard:
//   no overflow, no underflow, in-order data across asynchronous clocks, exactly N words accepted
//   when full, asymmetric widths, reset in the middle of traffic.
//   f0: 32/32 100/71 MHz   f1: 32/32 71/100   f2: DW=32 DR=8   f3: DW=8 DR=32   f4: DW=16 DR=64
//   f5: DW=64 DR=16 with nearly equal clocks
//-----------------------------------------------------------------------------

//-----------------------------------------------------------------------------
// Two-port environment: asymmetric widths and read-during-write modes
//-----------------------------------------------------------------------------
module tdp_env
#(  parameter integer ID         = 0,
    parameter integer N          = 32,
    parameter integer DA         = 32,
    parameter integer DB         = 32,
    parameter integer REGISTERED = 1,
    parameter integer RESET_RDAT = 0,
    parameter integer MODE_A     = 0,
    parameter integer MODE_B     = 0,
    parameter integer CYCLES     = 5000
)  (
    output reg     done,
    output integer pass_count,
    output integer fail_count
);

    localparam integer A   = $clog2(N);
    localparam integer NBW = (N * DA) / DB;
    localparam integer AB  = (DA == DB) ? A : $clog2(NBW);
    localparam integer SA  = (DA + 7) / 8;
    localparam integer SB  = (DB + 7) / 8;
    localparam integer DM  = (DA < DB) ? DA : DB;
    localparam integer BYTEWISE = ((DM >= 8) && (DM % 8) == 0) ? 1 : 0;
    localparam integer HALF = (N * DA) / 2;      // port A owns bits [0, HALF), port B the rest

    reg aclk = 1'b0, bclk = 1'b0;
    always #5 aclk = ~aclk;
    always #7 bclk = ~bclk;

    reg              arst_n = 1'b1, brst_n = 1'b1;
    reg  [A-1:0]     aadr = '0;   reg aena = 1'b0, awena = 1'b0;
    reg  [SA-1:0]    awstrb = {SA{1'b1}};   reg [DA-1:0] awdat = '0;   wire [DA-1:0] ardat;
    reg  [AB-1:0]    badr = '0;   reg bena = 1'b0, bwena = 1'b0;
    reg  [SB-1:0]    bwstrb = {SB{1'b1}};   reg [DB-1:0] bwdat = '0;   wire [DB-1:0] brdat;

    true_dual_port_memory
    #(  .N(N), .A(A), .DA(DA), .DB(DB), .REGISTERED(REGISTERED), .RESET_RDAT(RESET_RDAT),
        .READ_MODE_A(MODE_A), .READ_MODE_B(MODE_B))
    u_dut
    (   .i_aclk(aclk), .i_arst_n(arst_n), .i_aadr(aadr), .i_aena(aena), .i_awena(awena),
        .i_awstrb(awstrb), .i_awdat(awdat), .o_ardat(ardat),
        .i_bclk(bclk), .i_brst_n(brst_n), .i_badr(badr), .i_bena(bena), .i_bwena(bwena),
        .i_bwstrb(bwstrb), .i_bwdat(bwdat), .o_brdat(brdat));

    task automatic check(input string lbl, input bit cond);
        if (cond) begin
            pass_count = pass_count + 1;
        end else begin
            fail_count = fail_count + 1;
            $display("[FAIL] tdp env%0d: %s @%t", ID, lbl, $realtime);
        end
    endtask

    // Reference: one flat bit string; word x of port P at bit x * D_P, bit 0 first
    reg ref_flat [0:N*DA-1];
    reg [DA-1:0] exp_a = {DA{1'bx}};
    reg [DB-1:0] exp_b = {DB{1'bx}};

    function automatic [DA-1:0] rd_a(input integer a);
        integer i;
        begin for (i = 0; i < DA; i = i + 1) rd_a[i] = ref_flat[a * DA + i]; end
    endfunction
    function automatic [DB-1:0] rd_b(input integer a);
        integer i;
        begin for (i = 0; i < DB; i = i + 1) rd_b[i] = ref_flat[a * DB + i]; end
    endfunction

    // Apply a write of a D_P-bit word with strobes to the flat memory (or to a read word for WRITE_FIRST)
    task automatic wr_a(input integer a, input [SA-1:0] st, input [DA-1:0] d);
        integer b, i;
        begin
            if (BYTEWISE != 0) begin
                for (b = 0; b < SA; b = b + 1) if (st[b]) for (i = 0; i < 8; i = i + 1) ref_flat[a * DA + b * 8 + i] = d[b * 8 + i];
            end else if (st[0]) begin
                for (i = 0; i < DA; i = i + 1) ref_flat[a * DA + i] = d[i];
            end
        end
    endtask
    task automatic wr_b(input integer a, input [SB-1:0] st, input [DB-1:0] d);
        integer b, i;
        begin
            if (BYTEWISE != 0) begin
                for (b = 0; b < SB; b = b + 1) if (st[b]) for (i = 0; i < 8; i = i + 1) ref_flat[a * DB + b * 8 + i] = d[b * 8 + i];
            end else if (st[0]) begin
                for (i = 0; i < DB; i = i + 1) ref_flat[a * DB + i] = d[i];
            end
        end
    endtask

    function automatic [DA-1:0] merge_a(input [DA-1:0] old, input [SA-1:0] st, input [DA-1:0] d);
        integer b, i;
        begin
            merge_a = old;
            if (BYTEWISE != 0) begin
                for (b = 0; b < SA; b = b + 1) if (st[b]) for (i = 0; i < 8; i = i + 1) merge_a[b * 8 + i] = d[b * 8 + i];
            end else if (st[0]) merge_a = d;
        end
    endfunction
    function automatic [DB-1:0] merge_b(input [DB-1:0] old, input [SB-1:0] st, input [DB-1:0] d);
        integer b, i;
        begin
            merge_b = old;
            if (BYTEWISE != 0) begin
                for (b = 0; b < SB; b = b + 1) if (st[b]) for (i = 0; i < 8; i = i + 1) merge_b[b * 8 + i] = d[b * 8 + i];
            end else if (st[0]) merge_b = d;
        end
    endfunction

    wire w_wra = awena && ((BYTEWISE != 0) ? (|awstrb) : awstrb[0]);
    wire w_wrb = bwena && ((BYTEWISE != 0) ? (|bwstrb) : bwstrb[0]);

    integer cmp_a = 0, cmp_b = 0;

    always @(posedge aclk) begin : MODEL_A
        if (REGISTERED != 0) begin
            if (RESET_RDAT != 0 && !arst_n) exp_a = {DA{1'b0}};
            else if (aena) begin
                case (MODE_A)
                    1: exp_a = (w_wra) ? merge_a(rd_a(aadr), awstrb, awdat) : rd_a(aadr);
                    2: if (!w_wra) exp_a = rd_a(aadr);
                    default: exp_a = rd_a(aadr);
                endcase
            end
        end
        if (aena && awena && !(REGISTERED != 0 && RESET_RDAT != 0 && !arst_n)) wr_a(aadr, awstrb, awdat);
        #1;
        if (cmp_a > 1) begin
            if (REGISTERED != 0 ? (ardat !== exp_a) : (ardat !== rd_a(aadr))) begin
                fail_count = fail_count + 1;
                if (fail_count < 6) $display("[FAIL] tdp env%0d: o_ardat=%h expected %h @%t", ID, ardat, (REGISTERED != 0) ? exp_a : rd_a(aadr), $realtime);
            end else pass_count = pass_count + 1;
        end
        cmp_a = cmp_a + 1;
    end

    always @(posedge bclk) begin : MODEL_B
        if (REGISTERED != 0) begin
            if (RESET_RDAT != 0 && !brst_n) exp_b = {DB{1'b0}};
            else if (bena) begin
                case (MODE_B)
                    1: exp_b = (w_wrb) ? merge_b(rd_b(badr), bwstrb, bwdat) : rd_b(badr);
                    2: if (!w_wrb) exp_b = rd_b(badr);
                    default: exp_b = rd_b(badr);
                endcase
            end
        end
        if (bena && bwena && !(REGISTERED != 0 && RESET_RDAT != 0 && !brst_n)) wr_b(badr, bwstrb, bwdat);
        #1;
        if (cmp_b > 1) begin
            if (REGISTERED != 0 ? (brdat !== exp_b) : (brdat !== rd_b(badr))) begin
                fail_count = fail_count + 1;
                if (fail_count < 6) $display("[FAIL] tdp env%0d: o_brdat=%h expected %h @%t", ID, brdat, (REGISTERED != 0) ? exp_b : rd_b(badr), $realtime);
            end else pass_count = pass_count + 1;
        end
        cmp_b = cmp_b + 1;
    end

    // Random drivers, each port inside its own half of the bit space
    bit rand_en = 1'b0;
    always @(negedge aclk) if (rand_en) begin
        aena   = ($urandom_range(0, 99) < 75);
        awena  = ($urandom_range(0, 99) < 50);
        aadr   = $urandom_range(0, N / 2 - 1);
        awdat  = {$urandom, $urandom};
        awstrb = (($urandom_range(0, 3) != 0) && (BYTEWISE != 0)) ? {SA{1'b1}} : $urandom;
        if (RESET_RDAT != 0) arst_n = ($urandom_range(0, 99) >= 6);
    end
    always @(negedge bclk) if (rand_en) begin
        bena   = ($urandom_range(0, 99) < 75);
        bwena  = ($urandom_range(0, 99) < 50);
        badr   = $urandom_range(NBW / 2, NBW - 1);
        bwdat  = {$urandom, $urandom};
        bwstrb = (($urandom_range(0, 3) != 0) && (BYTEWISE != 0)) ? {SB{1'b1}} : $urandom;
        if (RESET_RDAT != 0) brst_n = ($urandom_range(0, 99) >= 6);
    end

    // Directed: port A writes, port B reads the same bits, and the other way round
    task automatic a_wr(input integer a, input [DA-1:0] d);
        begin
            @(negedge aclk); aadr = a; awdat = d; awstrb = {SA{1'b1}}; aena = 1'b1; awena = 1'b1;
            @(negedge aclk); aena = 1'b0; awena = 1'b0;
        end
    endtask
    task automatic b_wr(input integer a, input [DB-1:0] d);
        begin
            @(negedge bclk); badr = a; bwdat = d; bwstrb = {SB{1'b1}}; bena = 1'b1; bwena = 1'b1;
            @(negedge bclk); bena = 1'b0; bwena = 1'b0;
        end
    endtask
    task automatic a_rd(input integer a, output [DA-1:0] q);
        begin
            @(negedge aclk); aadr = a; aena = 1'b1; awena = 1'b0;
            if (REGISTERED != 0) begin @(posedge aclk); #2; end else #2;
            q = ardat;
            @(negedge aclk); aena = 1'b0;
        end
    endtask
    task automatic b_rd(input integer a, output [DB-1:0] q);
        begin
            @(negedge bclk); badr = a; bena = 1'b1; bwena = 1'b0;
            if (REGISTERED != 0) begin @(posedge bclk); #2; end else #2;
            q = brdat;
            @(negedge bclk); bena = 1'b0;
        end
    endtask

    reg [DA-1:0] qa, wa;
    reg [DB-1:0] qb, wb;
    integer k, ratio, bad;

    initial begin : SUITE
        done = 1'b0;
        pass_count = 0;
        fail_count = 0;
        for (k = 0; k < N * DA; k = k + 1) ref_flat[k] = 1'b0;
        repeat (4) @(posedge aclk);

        // Port A writes a word; port B reads it back through its own width
        wa = {$urandom, $urandom};
        a_wr(3, wa);
        repeat (3) @(posedge bclk);
        if (DA > DB) begin
            ratio = DA / DB;
            bad = 0;
            for (k = 0; k < ratio; k = k + 1) begin
                b_rd(3 * ratio + k, qb);
                if (qb !== DB'(wa >> (k * DB))) bad = bad + 1;
            end
            check("A writes a wide word, B reads it as narrow words, lowest address in the LSBs", bad == 0);
        end else if (DA < DB) begin
            ratio = DB / DA;
            wb = 0;
            for (k = 0; k < ratio; k = k + 1) begin
                wa = {$urandom, $urandom};
                a_wr(2 * ratio + k, wa);
                wb = wb | (DB'(wa) << (k * DA));
            end
            repeat (3) @(posedge bclk);
            b_rd(2, qb);
            check("A writes narrow words, B reads one wide word, lowest address in the LSBs", qb === wb);
        end else begin
            b_rd(3, qb);
            check("A writes a word, B reads it", qb === wa);
        end

        // Port B writes a word; port A reads it back
        wb = {$urandom, $urandom};
        b_wr(NBW / 2 + 1, wb);
        repeat (3) @(posedge aclk);
        if (DB > DA) begin
            ratio = DB / DA;
            bad = 0;
            for (k = 0; k < ratio; k = k + 1) begin
                a_rd((HALF / DA) + ((1 * DB) / DA) + k, qa);
                if (qa !== DA'(wb >> (k * DA))) bad = bad + 1;
            end
            check("B writes a wide word, A reads it as narrow words", bad == 0);
        end else if (DB < DA) begin
            ratio = DA / DB;
            wa = 0;
            for (k = 0; k < ratio; k = k + 1) begin
                wb = {$urandom, $urandom};
                b_wr((HALF / DB) + ratio + k, wb);
                wa = wa | (DA'(wb) << (k * DB));
            end
            repeat (3) @(posedge aclk);
            a_rd((HALF / DA) + 1, qa);
            check("B writes narrow words, A reads one wide word", qa === wa);
        end else begin
            a_rd(NBW / 2 + 1, qa);
            check("B writes a word, A reads it", qa === wb);
        end

        // Random traffic, each port in its own half
        rand_en = 1'b1;
        repeat (CYCLES) @(posedge aclk);
        rand_en = 1'b0;
        @(negedge aclk); aena = 1'b0; awena = 1'b0;
        @(negedge bclk); bena = 1'b0; bwena = 1'b0;
        repeat (4) @(posedge aclk);
        $display("tdp env%0d (DA=%0d DB=%0d REG=%0d RST=%0d modes %0d/%0d): %0d PASS, %0d FAIL",
                 ID, DA, DB, REGISTERED, RESET_RDAT, MODE_A, MODE_B, pass_count, fail_count);
        done = 1'b1;
    end

endmodule : tdp_env

//-----------------------------------------------------------------------------
// tdp_cdc_fifo environment: bit-stream scoreboard across asynchronous clocks
//-----------------------------------------------------------------------------
module tdp_fifo_env
#(  parameter integer ID     = 0,
    parameter integer DW     = 32,
    parameter integer DR     = 32,
    parameter integer N      = 16,
    parameter real    WNS    = 10.0,
    parameter real    RNS    = 14.0,
    parameter integer CYCLES = 3000
)  (
    output reg     done,
    output integer pass_count,
    output integer fail_count
);

    localparam integer DM  = (DW < DR) ? DW : DR;
    localparam integer RW  = DW / DM;
    localparam integer RR  = DR / DM;
    localparam integer NR  = (N * DW) / DR;           // read words when full

    reg wclk = 1'b0, rclk = 1'b0;
    reg wrst_n = 1'b0, rrst_n = 1'b0;
    reg wena = 1'b0, rena = 1'b0;
    reg [DW-1:0] wdat = '0;
    wire full, empty;
    wire [DR-1:0] rdat;

    always #(WNS / 2.0) wclk = ~wclk;
    always #(RNS / 2.0) rclk = ~rclk;

    tdp_cdc_fifo #(.DW(DW), .DR(DR), .N(N)) u_dut
    (   .i_wclk(wclk), .i_wrst_n(wrst_n), .i_wena(wena), .i_wdat(wdat), .o_full(full),
        .i_rclk(rclk), .i_rrst_n(rrst_n), .i_rena(rena), .o_rdat(rdat), .o_empty(empty));

    task automatic check(input string lbl, input bit cond);
        if (cond) begin
            pass_count = pass_count + 1;
        end else begin
            fail_count = fail_count + 1;
            $display("[FAIL] fifo env%0d: %s @%t", ID, lbl, $realtime);
        end
    endtask

    // Scoreboard: the FIFO as a queue of storage words, lowest storage word first
    reg [DM-1:0] exp_q [$];
    integer      acc_w = 0, acc_r = 0, bad_data = 0, good_data = 0, underflow = 0;
    bit          rpend = 1'b0;
    reg [DR-1:0] rexp;
    bit          saw_full = 1'b0, saw_empty = 1'b0;

    always @(posedge wclk) begin : WPROC
        if (wrst_n) begin
            if (full) saw_full = 1'b1;
            if (wena && !full) begin
                for (int k = 0; k < RW; k = k + 1) exp_q.push_back(wdat[k*DM +: DM]);
                acc_w = acc_w + 1;
            end
        end
    end

    always @(posedge rclk) begin : RPROC
        if (rpend) begin
            if (rdat !== rexp) begin
                bad_data = bad_data + 1;
                if (bad_data < 4) $display("[FAIL] fifo env%0d: o_rdat=%h expected %h @%t", ID, rdat, rexp, $realtime);
            end else good_data = good_data + 1;
        end
        rpend = 1'b0;
        if (rrst_n) begin
            if (empty) saw_empty = 1'b1;
            if (rena && !empty) begin
                if (exp_q.size() < RR) begin
                    underflow = underflow + 1;
                end else begin
                    rexp = '0;
                    for (int k = 0; k < RR; k = k + 1) rexp[k*DM +: DM] = exp_q.pop_front();
                    rpend  = 1'b1;
                    acc_r  = acc_r + 1;
                end
            end
        end
    end

    integer w_pct = 60, r_pct = 60;
    bit     drv_en = 1'b0;

    // A read refused because the FIFO is empty must leave o_rdat unchanged
    reg [DR-1:0] rdat_q;
    bit          rej_q = 1'b0;
    integer      hold_chk = 0, hold_bad = 0;
    always @(posedge rclk) begin : RHOLD
        if (rej_q) begin
            hold_chk = hold_chk + 1;
            if (rdat !== rdat_q) begin
                hold_bad = hold_bad + 1;
                if (hold_bad < 4) $display("[FAIL] fifo env%0d: o_rdat changed on a refused read (%h -> %h) @%t", ID, rdat_q, rdat, $realtime);
            end
        end
        rej_q  = rrst_n && rena && empty;
        rdat_q = rdat;
    end

    always @(negedge wclk) if (drv_en) begin
        wena = ($urandom_range(0, 99) < w_pct);
        wdat = {$urandom, $urandom};
    end
    always @(negedge rclk) if (drv_en) rena = ($urandom_range(0, 99) < r_pct);

    task automatic do_reset();
        begin
            drv_en = 1'b0;
            @(negedge wclk); wena = 1'b0;
            @(negedge rclk); rena = 1'b0;
            wrst_n = 1'b0; rrst_n = 1'b0;
            exp_q.delete();
            rpend = 1'b0;
            acc_w = 0; acc_r = 0;
            repeat (5) @(posedge wclk);
            repeat (5) @(posedge rclk);
            @(negedge wclk); wrst_n = 1'b1;
            @(negedge rclk); rrst_n = 1'b1;
            repeat (4) @(posedge wclk);
            repeat (4) @(posedge rclk);
        end
    endtask

    task automatic run(input integer wp, input integer rp, input integer cycles);
        begin
            w_pct = wp; r_pct = rp;
            drv_en = 1'b1;
            repeat (cycles) @(posedge wclk);
        end
    endtask

    task automatic drain();
        integer g;
        begin
            w_pct = 0; r_pct = 100;
            drv_en = 1'b1;
            @(negedge wclk); wena = 1'b0;
            g = 0;
            while ((!empty || rpend) && g < 4 * N * RW + 100) begin @(posedge rclk); g = g + 1; end
            repeat (6) @(posedge rclk);
            drv_en = 1'b0;
            @(negedge rclk); rena = 1'b0;
            repeat (4) @(posedge rclk);
        end
    endtask

    initial begin : SUITE
        done = 1'b0;
        pass_count = 0;
        fail_count = 0;
        repeat (3) @(posedge wclk);
        do_reset();
        check("empty after reset", empty === 1'b1);
        check("not full after reset", full === 1'b0);

        // Fill with no reads: exactly N write words are accepted, then full holds
        run(100, 0, 3 * N + 20);
        drv_en = 1'b0;
        @(negedge wclk); wena = 1'b0;
        repeat (6) @(posedge rclk);
        check("exactly N words accepted into the empty FIFO", acc_w == N);
        check("full asserted", full === 1'b1);
        check("not empty once data is stored", empty === 1'b0);
        w_pct = 100; r_pct = 0; drv_en = 1'b1;
        repeat (20) @(posedge wclk);
        drv_en = 1'b0;
        @(negedge wclk); wena = 1'b0;
        check("writes while full are refused", acc_w == N);

        // Drain: everything comes out in order, then empty
        drain();
        check("every stored word read", acc_r == NR && exp_q.size() == 0);
        check("empty after the drain", empty === 1'b1);
        repeat (6) @(posedge wclk);
        check("not full after the drain", full === 1'b0);

        // Random traffic in several mixes
        run(60, 60, CYCLES);
        run(90, 25, CYCLES / 2);
        run(25, 90, CYCLES / 2);
        for (int p = 0; p < 6; p = p + 1) begin
            run(95, 10, 60);
            run(10, 95, 60);
        end
        run(100, 100, CYCLES / 2);
        drain();
        check("all words read back after the random traffic", exp_q.size() < RR);
        check("stored words conserved (written = read + leftover)", acc_w * RW == acc_r * RR + exp_q.size());
        check("the FIFO reached full", saw_full);
        check("the FIFO reached empty", saw_empty);

        // Reset in the middle of traffic
        run(80, 40, 120);
        do_reset();
        check("empty after a mid-traffic reset", empty === 1'b1);
        check("not full after a mid-traffic reset", full === 1'b0);
        run(60, 60, CYCLES / 2);
        drain();
        check("data after the reset is exact", exp_q.size() < RR && acc_w * RW == acc_r * RR + exp_q.size());

        check("no stale or wrong data", bad_data == 0);
        check("no read accepted from an empty model (underflow)", underflow == 0);
        check("data was compared", good_data > 4 * N);
        check("o_rdat holds on a read refused while empty", hold_bad == 0);
        check("refused reads were exercised", hold_chk > 0);
        pass_count = pass_count + good_data;
        $display("fifo env%0d (DW=%0d DR=%0d N=%0d): %0d words compared, %0d PASS, %0d FAIL",
                 ID, DW, DR, N, good_data, pass_count, fail_count);
        done = 1'b1;
    end

    initial begin : WATCHDOG
        #50_000_000;
        $display("[FAIL] fifo env%0d watchdog", ID);
        fail_count = fail_count + 1;
        done = 1'b1;
    end

endmodule : tdp_fifo_env

module true_dual_port_memory_tb;

    localparam integer D  = 32;
    localparam integer N  = 1024;
    localparam integer AW = 10;
    localparam integer B  = (D + 7) / 8;

    // ---- DUT 1: RESET_RDAT=0 (default), no reset on read registers ----
    reg              aclk = 1'b0;
    reg              bclk = 1'b0;
    reg              arst_n = 1'b1;
    reg              brst_n = 1'b1;

    reg  [AW-1:0]    i_aadr  = {AW{1'b0}};
    reg              i_aena  = 1'b0;
    reg              i_awena = 1'b0;
    reg  [B-1:0]     i_awstrb = {B{1'b1}};
    reg  [D-1:0]     i_awdat = {D{1'b0}};
    wire [D-1:0]     o_ardat;

    reg  [AW-1:0]    i_badr  = {AW{1'b0}};
    reg              i_bena  = 1'b0;
    reg              i_bwena = 1'b0;
    reg  [B-1:0]     i_bwstrb = {B{1'b1}};
    reg  [D-1:0]     i_bwdat = {D{1'b0}};
    wire [D-1:0]     o_brdat;

    // ---- DUT 2: RESET_RDAT=1 ----
    reg              arst_n_r = 1'b1;
    reg              brst_n_r = 1'b1;
    reg  [AW-1:0]    i_aadr_r  = {AW{1'b0}};
    reg              i_aena_r  = 1'b0;
    reg              i_awena_r = 1'b0;
    reg  [B-1:0]     i_awstrb_r = {B{1'b1}};
    reg  [D-1:0]     i_awdat_r = {D{1'b0}};
    wire [D-1:0]     o_ardat_r;
    reg  [AW-1:0]    i_badr_r  = {AW{1'b0}};
    reg              i_bena_r  = 1'b0;
    wire [D-1:0]     o_brdat_r;

    // ---- DUT 3: MEM_INIT_FILE ----
    reg  [AW-1:0]    i_aadr_i = {AW{1'b0}};
    reg              i_aena_i = 1'b0;
    wire [D-1:0]     o_ardat_i;
    reg  [AW-1:0]    i_badr_i = {AW{1'b0}};
    reg              i_bena_i = 1'b0;
    wire [D-1:0]     o_brdat_i;

    true_dual_port_memory #(
        .D(D), .N(N)
    ) u_dut (
        .i_aclk   ( aclk     ),
        .i_arst_n  ( 1'b1     ),
        .i_aadr   ( i_aadr   ),
        .i_aena   ( i_aena   ),
        .i_awena  ( i_awena  ),
        .i_awstrb ( i_awstrb ),
        .i_awdat  ( i_awdat  ),
        .o_ardat  ( o_ardat  ),
        .i_bclk   ( bclk     ),
        .i_brst_n  ( 1'b1     ),
        .i_badr   ( i_badr   ),
        .i_bena   ( i_bena   ),
        .i_bwena  ( i_bwena  ),
        .i_bwstrb ( i_bwstrb ),
        .i_bwdat  ( i_bwdat  ),
        .o_brdat  ( o_brdat  )
    );

    true_dual_port_memory #(
        .D(D), .N(N), .RESET_RDAT(1)
    ) u_dut_rst (
        .i_aclk   ( aclk      ),
        .i_arst_n  ( arst_n_r   ),
        .i_aadr   ( i_aadr_r  ),
        .i_aena   ( i_aena_r  ),
        .i_awena  ( i_awena_r ),
        .i_awstrb ( i_awstrb_r),
        .i_awdat  ( i_awdat_r ),
        .o_ardat  ( o_ardat_r ),
        .i_bclk   ( bclk      ),
        .i_brst_n  ( brst_n_r   ),
        .i_badr   ( i_badr_r  ),
        .i_bena   ( i_bena_r  ),
        .i_bwena  ( 1'b0      ),
        .i_bwstrb ( {B{1'b0}} ),
        .i_bwdat  ( {D{1'b0}} ),
        .o_brdat  ( o_brdat_r )
    );

    true_dual_port_memory #(
        .D(D), .N(N),
        .MEM_INIT_FILE("hvl/true_dual_port_memory_init.hex")
    ) u_dut_init (
        .i_aclk   ( aclk      ),
        .i_arst_n  ( 1'b1      ),
        .i_aadr   ( i_aadr_i  ),
        .i_aena   ( i_aena_i  ),
        .i_awena  ( 1'b0      ),
        .i_awstrb ( {B{1'b0}} ),
        .i_awdat  ( {D{1'b0}} ),
        .o_ardat  ( o_ardat_i ),
        .i_bclk   ( bclk      ),
        .i_brst_n  ( 1'b1      ),
        .i_badr   ( i_badr_i  ),
        .i_bena   ( i_bena_i  ),
        .i_bwena  ( 1'b0      ),
        .i_bwstrb ( {B{1'b0}} ),
        .i_bwdat  ( {D{1'b0}} ),
        .o_brdat  ( o_brdat_i )
    );

    integer pass_count = 0;
    integer fail_count = 0;

    wire [13:0] env_d;
    integer ep0, ef0, ep1, ef1, ep2, ef2, ep3, ef3, ep4, ef4, ep5, ef5, ep6, ef6, ep7, ef7;
    integer fp0, ff0, fp1, ff1, fp2, ff2, fp3, ff3, fp4, ff4, fp5, ff5;
    wire env_done = &env_d;

    tdp_env #(.ID(0), .DA(32), .DB(32), .MODE_A(0), .MODE_B(1))
        u_t0 (.done(env_d[0]), .pass_count(ep0), .fail_count(ef0));
    tdp_env #(.ID(1), .DA(32), .DB(32), .MODE_A(2), .MODE_B(0))
        u_t1 (.done(env_d[1]), .pass_count(ep1), .fail_count(ef1));
    tdp_env #(.ID(2), .DA(32), .DB(8),  .MODE_A(1), .MODE_B(2))
        u_t2 (.done(env_d[2]), .pass_count(ep2), .fail_count(ef2));
    tdp_env #(.ID(3), .DA(8),  .DB(32), .MODE_A(2), .MODE_B(1))
        u_t3 (.done(env_d[3]), .pass_count(ep3), .fail_count(ef3));
    tdp_env #(.ID(4), .DA(16), .DB(64), .REGISTERED(0))
        u_t4 (.done(env_d[4]), .pass_count(ep4), .fail_count(ef4));
    tdp_env #(.ID(5), .DA(9),  .DB(36), .MODE_A(1), .MODE_B(1), .RESET_RDAT(1))
        u_t5 (.done(env_d[5]), .pass_count(ep5), .fail_count(ef5));
    tdp_env #(.ID(6), .DA(8),  .DB(8),  .MODE_A(1), .MODE_B(2), .RESET_RDAT(1))
        u_t6 (.done(env_d[6]), .pass_count(ep6), .fail_count(ef6));
    tdp_env #(.ID(7), .DA(64), .DB(16), .MODE_A(1), .MODE_B(0), .N(16))
        u_t7 (.done(env_d[7]), .pass_count(ep7), .fail_count(ef7));

    tdp_fifo_env #(.ID(0), .DW(32), .DR(32), .N(16), .WNS(10.0), .RNS(14.0))
        u_f0 (.done(env_d[8]),  .pass_count(fp0), .fail_count(ff0));
    tdp_fifo_env #(.ID(1), .DW(32), .DR(32), .N(16), .WNS(14.0), .RNS(10.0))
        u_f1 (.done(env_d[9]),  .pass_count(fp1), .fail_count(ff1));
    tdp_fifo_env #(.ID(2), .DW(32), .DR(8),  .N(16), .WNS(10.0), .RNS(3.7))
        u_f2 (.done(env_d[10]), .pass_count(fp2), .fail_count(ff2));
    tdp_fifo_env #(.ID(3), .DW(8),  .DR(32), .N(32), .WNS(3.7),  .RNS(10.0))
        u_f3 (.done(env_d[11]), .pass_count(fp3), .fail_count(ff3));
    tdp_fifo_env #(.ID(4), .DW(16), .DR(64), .N(16), .WNS(10.0), .RNS(7.0))
        u_f4 (.done(env_d[12]), .pass_count(fp4), .fail_count(ff4));
    tdp_fifo_env #(.ID(5), .DW(64), .DR(16), .N(8),  .WNS(10.0), .RNS(10.3))
        u_f5 (.done(env_d[13]), .pass_count(fp5), .fail_count(ff5));

    initial forever #5  aclk = ~aclk;    // 100 MHz
    initial forever #7  bclk = ~bclk;    //  ~71 MHz

    initial begin
        repeat(5000000) @(posedge aclk);
        $display("[TIMEOUT] @%0t", $realtime);
        $finish;
    end

    task check_eq;
        input [63:0] tnum;
        input [D-1:0] got;
        input [D-1:0] exp;
        begin
            if (got !== exp) begin
                $display("[FAIL] T%0d: got=0x%08h  exp=0x%08h", tnum, got, exp);
                fail_count = fail_count + 1;
            end else begin
                $display("[PASS] T%0d: 0x%08h", tnum, got);
                pass_count = pass_count + 1;
            end
        end
    endtask

    // Drive a port-A write: i_aena=1, i_awena=1 for one i_aclk edge.
    task a_write;
        input [AW-1:0] addr;
        input [D-1:0]  data;
        input [B-1:0]  strb;
        begin
            @(negedge aclk);
            i_aadr   = addr;
            i_awdat  = data;
            i_awstrb = strb;
            i_aena   = 1'b1;
            i_awena  = 1'b1;
            @(posedge aclk);
            @(negedge aclk);
            i_aena   = 1'b0;
            i_awena  = 1'b0;
        end
    endtask

    // Drive a port-B read: i_bena=1 for one i_bclk edge; sample o_brdat on the
    // following negedge.
    task b_read;
        input [AW-1:0] addr;
        output [D-1:0] data;
        begin
            @(negedge bclk);
            i_badr  = addr;
            i_bena  = 1'b1;
            @(posedge bclk);            // mem[addr] captured into o_brdat
            @(negedge bclk);
            i_bena  = 1'b0;
            data    = o_brdat;          // sample after NBA settles
        end
    endtask

    task b_write;
        input [AW-1:0] addr;
        input [D-1:0]  data;
        input [B-1:0]  strb;
        begin
            @(negedge bclk);
            i_badr   = addr;
            i_bwdat  = data;
            i_bwstrb = strb;
            i_bena   = 1'b1;
            i_bwena  = 1'b1;
            @(posedge bclk);
            @(negedge bclk);
            i_bena   = 1'b0;
            i_bwena  = 1'b0;
        end
    endtask

    task a_read;
        input [AW-1:0] addr;
        output [D-1:0] data;
        begin
            @(negedge aclk);
            i_aadr  = addr;
            i_aena  = 1'b1;
            @(posedge aclk);
            @(negedge aclk);
            i_aena  = 1'b0;
            data    = o_ardat;
        end
    endtask

    integer j;
    reg [D-1:0] tmp;

    initial begin : STIMULUS
        repeat(4) @(posedge aclk);

        // T1: A writes 8 entries; B reads each back
        $display("--- T1: Port A writes 8 entries, Port B reads back ---");
        for (j = 0; j < 8; j = j + 1)
            a_write('h100 + j, 32'hA000_0000 | j, {B{1'b1}});
        for (j = 0; j < 8; j = j + 1) begin
            b_read('h100 + j, tmp);
            check_eq(1, tmp, 32'hA000_0000 | j);
        end

        // T2: B writes 3 entries; A reads back
        $display("--- T2: Port B writes 3 entries, Port A reads back ---");
        for (j = 0; j < 3; j = j + 1)
            b_write('h200 + j, 32'hB000_0000 | (j*5), {B{1'b1}});
        for (j = 0; j < 3; j = j + 1) begin
            a_read('h200 + j, tmp);
            check_eq(2, tmp, 32'hB000_0000 | (j*5));
        end

        // T3: i_aena=0 holds o_ardat
        $display("--- T3: i_aena=0 holds o_ardat ---");
        a_read('h100, tmp);
        check_eq(3, o_ardat, 32'hA000_0000);
        @(negedge aclk);
        i_aadr = 'h101;          // different address
        i_aena = 1'b0;
        @(posedge aclk);
        @(posedge aclk);
        check_eq(3, o_ardat, 32'hA000_0000);  // still the T1 value

        // T4: i_bena=0 holds o_brdat
        $display("--- T4: i_bena=0 holds o_brdat ---");
        b_read('h200, tmp);
        check_eq(4, o_brdat, 32'hB000_0000);
        @(negedge bclk);
        i_badr = 'h201;
        i_bena = 1'b0;
        @(posedge bclk);
        @(posedge bclk);
        check_eq(4, o_brdat, 32'hB000_0000);

        // T5: READ_FIRST proof — writing and reading the same address on Port A
        // in one cycle returns the OLD mem[] value on o_ardat.
        $display("--- T5: READ_FIRST on Port A self-overlap ---");
        a_write('h300, 32'hDEAD_BEEF, {B{1'b1}});   // seed
        // Now write a NEW value at 'h300 AND read 'h300 in the same cycle.
        @(negedge aclk);
        i_aadr   = 'h300;
        i_awdat  = 32'h0000_1111;
        i_awstrb = {B{1'b1}};
        i_aena   = 1'b1;
        i_awena  = 1'b1;
        @(posedge aclk);                // single edge: mem updates AND o_ardat captures old
        @(negedge aclk);
        i_aena   = 1'b0;
        i_awena  = 1'b0;
        check_eq(5, o_ardat, 32'hDEAD_BEEF);  // READ_FIRST: still old
        // Follow-up read confirms new value committed
        a_read('h300, tmp);
        check_eq(5, tmp, 32'h0000_1111);

        // T6: Port-A byte-strobe write
        $display("--- T6: Port A byte-strobe ---");
        a_write('h400, 32'hAABB_CCDD, {B{1'b1}});
        a_read ('h400, tmp);
        check_eq(6, tmp, 32'hAABB_CCDD);
        a_write('h400, 32'h0011_2233, 4'b0101);  // bytes 0,2 only
        a_read ('h400, tmp);
        check_eq(6, tmp, 32'hAA11_CC33);

        // T7: Port-B byte-strobe write (symmetry)
        $display("--- T7: Port B byte-strobe ---");
        b_write('h500, 32'h1122_3344, {B{1'b1}});
        b_read ('h500, tmp);
        check_eq(7, tmp, 32'h1122_3344);
        b_write('h500, 32'h0099_0077, 4'b1010);  // bytes 1,3 only
        b_read ('h500, tmp);
        check_eq(7, tmp, 32'h0022_0044);

        // T8: RESET_RDAT — pulse i_arst_n / i_brst_n low
        $display("--- T8: RESET_RDAT clears o_ardat / o_brdat ---");
        // Load both read registers via the reset-capable DUT
        @(negedge aclk);
        i_awena_r = 1'b1; i_aena_r = 1'b1;
        i_aadr_r = 'h050; i_awdat_r = 32'hCAFE_F00D; i_awstrb_r = {B{1'b1}};
        @(posedge aclk);
        @(negedge aclk);
        i_awena_r = 1'b0;
        // Read on Port A
        i_aadr_r = 'h050;
        @(posedge aclk);
        @(negedge aclk);
        i_aena_r = 1'b0;
        check_eq(8, o_ardat_r, 32'hCAFE_F00D);
        // Drive Port B read of the same address
        @(negedge bclk);
        i_badr_r = 'h050; i_bena_r = 1'b1;
        @(posedge bclk);
        @(negedge bclk);
        i_bena_r = 1'b0;
        check_eq(8, o_brdat_r, 32'hCAFE_F00D);
        // Pulse resets low
        @(negedge aclk);
        arst_n_r = 1'b0;
        @(posedge aclk);
        @(negedge aclk);
        arst_n_r = 1'b1;
        @(posedge aclk);
        check_eq(8, o_ardat_r, 32'h0000_0000);
        @(negedge bclk);
        brst_n_r = 1'b0;
        @(posedge bclk);
        @(negedge bclk);
        brst_n_r = 1'b1;
        @(posedge bclk);
        check_eq(8, o_brdat_r, 32'h0000_0000);

        // T9: MEM_INIT_FILE — preload visible on both ports
        $display("--- T9: MEM_INIT_FILE preload ---");
        for (j = 0; j < 4; j = j + 1) begin
            @(negedge aclk);
            i_aadr_i = j[AW-1:0];
            i_aena_i = 1'b1;
            @(posedge aclk);
            @(negedge aclk);
            i_aena_i = 1'b0;
            check_eq(9, o_ardat_i, 32'hAAAA_AAAA + (32'h1111_1111 * j));
        end
        for (j = 0; j < 4; j = j + 1) begin
            @(negedge bclk);
            i_badr_i = j[AW-1:0];
            i_bena_i = 1'b1;
            @(posedge bclk);
            @(negedge bclk);
            i_bena_i = 1'b0;
            check_eq(9, o_brdat_i, 32'hAAAA_AAAA + (32'h1111_1111 * j));
        end

        wait (env_done === 1'b1);
        pass_count = pass_count + ep0 + ep1 + ep2 + ep3 + ep4 + ep5 + ep6 + ep7 + fp0 + fp1 + fp2 + fp3 + fp4 + fp5;
        fail_count = fail_count + ef0 + ef1 + ef2 + ef3 + ef4 + ef5 + ef6 + ef7 + ff0 + ff1 + ff2 + ff3 + ff4 + ff5;
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) $display("[TEST] PASSED");
        else                 $display("[TEST] FAILED");
        $finish;
    end

endmodule : true_dual_port_memory_tb
`default_nettype wire
