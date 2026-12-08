//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        apb_decoder_tb.sv
// Module:      apb_decoder_tb
// Description: Self-checking testbench for apb_decoder.
//
// Each environment runs one decoder configuration with N APB slave models and an APB
// master. The slaves hold a small memory, insert 0-3 wait states at random, return
// PSLVERR for word offsets 6 and 13 (and then do not write), and drive random values
// on PREADY, PRDATA and PSLVERR whenever they are not selected, so anything leaking
// through the response mux is seen. The reference decode is written from address
// ranges (explicit maps) or index arithmetic (default maps), not from BASE and MASK.
// Checked mid-cycle on every clock: o_pselx equals the reference select; with a slave
// selected the master sees exactly that slave's response; with none, PREADY = 1,
// PRDATA = 0 and PSLVERR = PSEL & PENABLE. Every transfer's read data and error are
// checked against a reference memory per slave.
//   E0: default map, N = 4, 4 KiB windows (A = 32, D = 32).
//   E1: default map, N = 8, SLOT_LSB = 6: the board peripheral decode (PADDR[8:6]).
//   E2: default map, N = 5: slots 5-7 unmapped.
//   E3: default map, N = 1, D = 8: every address reaches the only slave.
//   E4: explicit map with gaps: 4 KiB, 256 B and 128 B windows (A = 16).
//   E5: explicit overlapping map: a 256 B window inside a 16 KiB one; the lower index
//       (the small window) wins.
//   E6: default map, N = 3, D = 64.
// Timing: the decoder and the slave models act on rising edges; the master drives on
// falling edges (blocking assignments) and samples 1 ns later, and the monitor checks
// 2 ns after each falling edge, so no process reads a signal on the edge it changes.
// Each runs the first and last word of every window, aliased copies (default maps),
// unmapped addresses, back-to-back transfers between slaves without an idle clock,
// and random transfers with random strobes.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module apb_decoder_env
#(  parameter integer         ID       = 0,
    parameter integer         N        = 4,
    parameter integer         A        = 32,
    parameter integer         D        = 32,
    parameter integer         SLOT_LSB = 12,
    parameter bit             EXPLICIT = 1'b0,  // 0: the DUT uses its default map
    parameter logic [N*A-1:0] BASE     = '0,    // DUT map, when EXPLICIT
    parameter logic [N*A-1:0] MASK     = '0,
    parameter logic [N*A-1:0] LO       = '0,    // Reference: slave i owns LO[i]..HI[i], when EXPLICIT
    parameter logic [N*A-1:0] HI       = '0,
    parameter integer         N_OPS    = 2000
)  (
    output reg     done,
    output integer n_pass,
    output integer n_fail
);
    localparam integer BL    = D / 8;
    localparam integer WB    = $clog2(BL);
    localparam integer DEPTH = 16;                      // words per slave model
    localparam integer IW    = $clog2(N);

    reg              clk = 1'b0;
    always #5 clk = ~clk;

    // Master
    reg              psel    = 1'b0;
    reg              penable = 1'b0;
    reg              pwrite  = 1'b0;
    reg  [A-1:0]     paddr   = '0;
    reg  [D-1:0]     pwdata  = '0;
    reg  [BL-1:0]    pstrb   = '0;
    wire             m_pready, m_pslverr;
    wire [D-1:0]     m_prdata;

    // Slaves
    wire [N-1:0]     pselx;
    wire [N-1:0]     s_pready, s_pslverr;
    wire [N*D-1:0]   s_prdata;

    generate
        if (EXPLICIT) begin : G_DUT
            apb_decoder #(.N(N), .A(A), .D(D), .SLOT_LSB(SLOT_LSB), .BASE(BASE), .MASK(MASK)) u_dut
            (   .i_psel(psel), .i_penable(penable), .i_paddr(paddr),
                .o_pready(m_pready), .o_prdata(m_prdata), .o_pslverr(m_pslverr),
                .o_pselx(pselx), .i_s_pready(s_pready), .i_s_prdata(s_prdata), .i_s_pslverr(s_pslverr));
        end else begin : G_DUT
            apb_decoder #(.N(N), .A(A), .D(D), .SLOT_LSB(SLOT_LSB)) u_dut
            (   .i_psel(psel), .i_penable(penable), .i_paddr(paddr),
                .o_pready(m_pready), .o_prdata(m_prdata), .o_pslverr(m_pslverr),
                .o_pselx(pselx), .i_s_pready(s_pready), .i_s_prdata(s_prdata), .i_s_pslverr(s_pslverr));
        end
    endgenerate

    //-----------------------------------------------------------------------------------
    // Reference decode: index of the slave that owns an address, or -1
    //-----------------------------------------------------------------------------------
    function automatic integer ref_slave(input logic [A-1:0] a);
        integer i;
        longint slot;
        begin
            ref_slave = -1;
            if (EXPLICIT) begin
                for (i = N - 1; i >= 0; i = i - 1)
                    if (a >= LO[i*A +: A] && a <= HI[i*A +: A]) ref_slave = i;
            end else begin
                slot = (longint'(a) >> SLOT_LSB) % (64'sd1 <<< IW);
                if (slot < N) ref_slave = slot;
            end
        end
    endfunction

    function automatic integer word_of(input logic [A-1:0] a);
        word_of = (a >> WB) % DEPTH;
    endfunction

    //-----------------------------------------------------------------------------------
    // Slave models
    //-----------------------------------------------------------------------------------
    reg  [D-1:0]     ref_mem [0:N-1][0:DEPTH-1];        // expected contents

    genvar g;
    generate
        for (g = 0; g < N; g = g + 1) begin : G_SLAVE
            reg  [D-1:0] mem [0:DEPTH-1];
            integer      wait_cnt = 0;
            reg          junk_ready = 1'b0, junk_err = 1'b0;
            reg  [D-1:0] junk_data = '0;
            wire         access = pselx[g] && penable;
            wire [31:0]  w     = word_of(paddr);
            wire         err   = (w % 7 == 6);

            assign s_pready[g]           = access ? (wait_cnt == 0) : junk_ready;
            assign s_prdata[g*D +: D]    = access ? mem[w] : junk_data;
            assign s_pslverr[g]          = access ? (wait_cnt == 0 && err) : junk_err;

            initial begin : LOAD                       // after mem_init at time 0
                integer k;
                #0.5;
                for (k = 0; k < DEPTH; k = k + 1) mem[k] = ref_mem[g][k];
            end

            always @(posedge clk) begin : MODEL
                integer b;
                junk_ready <= $urandom;
                junk_err   <= $urandom;
                junk_data  <= {(D / 32 + 1) {$urandom}};
                if (pselx[g] && !penable) begin
                    wait_cnt <= $urandom_range(0, 3);
                end else if (access && wait_cnt != 0) begin
                    wait_cnt <= wait_cnt - 1;
                end else if (access && pwrite && !err) begin
                    for (b = 0; b < BL; b = b + 1)
                        if (pstrb[b]) mem[w][8*b +: 8] <= pwdata[8*b +: 8];
                end
            end
        end
    endgenerate

    task automatic mem_init();
        integer i, k;
        reg [D-1:0] v;
        for (i = 0; i < N; i = i + 1)
            for (k = 0; k < DEPTH; k = k + 1) begin
                v = {(D / 32 + 1) {$urandom}};
                ref_mem[i][k] = v;
            end
    endtask

    //-----------------------------------------------------------------------------------
    // Scorecard
    //-----------------------------------------------------------------------------------
    task automatic check(input string lbl, input bit cond);
        if (cond) begin
            n_pass = n_pass + 1;
        end else begin
            n_fail = n_fail + 1;
            if (n_fail <= 5) $display("[FAIL] E%0d (N=%0d A=%0d D=%0d): %s @%t", ID, N, A, D, lbl, $realtime);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Monitor, mid-cycle
    //-----------------------------------------------------------------------------------
    integer viol_sel = 0, viol_mux = 0, viol_default = 0, cycles = 0;

    always @(negedge clk) begin : MONITOR
        integer k;
        logic [N-1:0] exp_sel;
        #2;                                             // after the master drives (falling edge)
        k = ref_slave(paddr);
        exp_sel = (psel && k >= 0) ? (N'(1) << k) : '0;
        cycles = cycles + 1;
        if (pselx !== exp_sel) begin
            viol_sel = viol_sel + 1;
            if (viol_sel <= 3) $display("[FAIL] E%0d: PADDR=%h PSEL=%0b gave PSELx=%b, expected %b", ID, paddr, psel, pselx, exp_sel);
        end
        if (exp_sel != '0) begin
            if (m_pready !== s_pready[k] || m_prdata !== s_prdata[k*D +: D] || m_pslverr !== s_pslverr[k])
                viol_mux = viol_mux + 1;
        end else begin
            if (m_pready !== 1'b1 || m_prdata !== '0 || m_pslverr !== (psel && penable))
                viol_default = viol_default + 1;
        end
    end

    //-----------------------------------------------------------------------------------
    // Master: one transfer, driven on falling edges and sampled 1 ns later, in the clock
    // that completes it. keep_sel leaves PSEL high so the next transfer's setup phase
    // follows at once; otherwise the bus idles for a clock.
    //-----------------------------------------------------------------------------------
    integer n_xfer = 0;
    string  kind;

    task automatic xfer(input bit wr, input [A-1:0] a, input [D-1:0] wd, input [BL-1:0] st, input bit keep_sel);
        integer k, w, b;
        bit     exp_err, got_err, ready;
        reg [D-1:0] got, exp_d;
        begin
            @(negedge clk);                             // setup phase
            psel    = 1'b1;
            penable = 1'b0;
            pwrite  = wr;
            paddr   = a;
            pwdata  = wd;
            pstrb   = st;
            @(negedge clk);                             // access phase
            penable = 1'b1;
            #1;
            ready = m_pready;
            while (!ready) begin
                @(negedge clk);
                #1;
                ready = m_pready;
            end
            got     = m_prdata;
            got_err = m_pslverr;
            if (!keep_sel) begin                        // idle clock after the transfer
                @(negedge clk);
                psel    = 1'b0;
                penable = 1'b0;
            end
            // Expected
            k = ref_slave(a);
            w = word_of(a);
            exp_err = (k < 0) || (w % 7 == 6);
            check($sformatf("%s %h: PSLVERR %0b, expected %0b", wr ? "write" : "read", a, got_err, exp_err), got_err === exp_err);
            if (k < 0) begin
                check($sformatf("%s %h (unmapped): PRDATA %h, expected 0", wr ? "write" : "read", a, got), got === '0);
            end else if (!wr) begin
                if (!exp_err) check($sformatf("read %h (slave %0d): PRDATA %h, expected %h", a, k, got, ref_mem[k][w]), got === ref_mem[k][w]);
            end else if (!exp_err) begin
                exp_d = ref_mem[k][w];
                for (b = 0; b < BL; b = b + 1) if (st[b]) exp_d[8*b +: 8] = wd[8*b +: 8];
                ref_mem[k][w] = exp_d;
            end
            n_xfer = n_xfer + 1;
        end
    endtask

    // First byte address of slave i's window, and its size (default maps: one slot)
    function automatic logic [A-1:0] win_lo(input integer i);
        win_lo = EXPLICIT ? LO[i*A +: A] : A'(longint'(i) << SLOT_LSB);
    endfunction

    function automatic logic [A-1:0] win_hi(input integer i);
        win_hi = EXPLICIT ? HI[i*A +: A] : A'((longint'(i + 1) << SLOT_LSB) - 1);
    endfunction

    function automatic logic [A-1:0] rand_addr();
        integer i;
        logic [A-1:0] a;
        begin
            a = {(A / 32 + 1) {$urandom}};
            case ($urandom_range(0, 3))
                0: ;                                                     // anywhere
                1: begin i = $urandom_range(0, N - 1); a = win_lo(i) + (a % 64); end
                2: begin i = $urandom_range(0, N - 1); a = win_hi(i) - (a % 64); end
                default: begin i = $urandom_range(0, N - 1); a = win_lo(i) + (a % (win_hi(i) - win_lo(i) + 1)); end
            endcase
            rand_addr = a & ~A'(BL - 1);
        end
    endfunction

    integer i, j, r;
    reg [A-1:0] a, a2;
    bit         unmapped_seen;

    initial begin : RUN
        done   = 1'b0;
        n_pass = 0;
        n_fail = 0;
        mem_init();
        repeat (2) @(posedge clk);
        #1;
        check("idle: no select", pselx === '0);
        check("idle: PREADY 1, PRDATA 0, PSLVERR 0", m_pready === 1'b1 && m_prdata === '0 && m_pslverr === 1'b0);

        // First and last word of every window, write then read; aliased copies on default maps
        for (i = 0; i < N; i = i + 1) begin
            a  = win_lo(i);
            a2 = win_hi(i) & ~A'(BL - 1);
            xfer(1'b1, a,  {(D / 32 + 1) {$urandom}}, {BL{1'b1}}, 1'b0);
            xfer(1'b0, a,  '0, '0, 1'b0);
            xfer(1'b1, a2, {(D / 32 + 1) {$urandom}}, {BL{1'b1}}, 1'b0);
            xfer(1'b0, a2, '0, '0, 1'b0);
            if (!EXPLICIT && A > SLOT_LSB + IW) begin
                xfer(1'b0, a | (A'(1) << (SLOT_LSB + IW)), '0, '0, 1'b0);
                xfer(1'b0, a2 | {1'b1, {(A - 1) {1'b0}}}, '0, '0, 1'b0);
            end
        end

        // Unmapped addresses, where the map has any
        unmapped_seen = 1'b0;
        for (r = 0; r < 4000 && !unmapped_seen; r = r + 1) begin
            a = {(A / 32 + 1) {$urandom}} & ~A'(BL - 1);
            if (ref_slave(a) < 0) begin
                unmapped_seen = 1'b1;
                xfer(1'b1, a, '1, '1, 1'b0);
                xfer(1'b0, a, '0, '0, 1'b0);
            end
        end

        // Back to back across slaves, PSEL held high
        for (r = 0; r < 4 * N; r = r + 1) begin
            j = r % N;
            xfer(r % 3 == 0, win_lo(j) + A'(BL * (r % 4)), {(D / 32 + 1) {$urandom}}, {BL{1'b1}}, r != 4 * N - 1);
        end

        // Random
        for (r = 0; r < N_OPS; r = r + 1)
            xfer($urandom_range(0, 1), rand_addr(), {(D / 32 + 1) {$urandom}}, BL'($urandom), $urandom_range(0, 3) == 0);
        @(negedge clk);
        psel    = 1'b0;
        penable = 1'b0;
        repeat (2) @(posedge clk);

        check("unmapped addresses tested where the map has any", unmapped_seen == (EXPLICIT || N != (1 << IW)));
        check($sformatf("PSELx matched the reference decode every clock (%0d clocks)", cycles), viol_sel == 0);
        check("the master saw exactly the selected slave's response", viol_mux == 0);
        check("with no slave selected: PREADY 1, PRDATA 0, PSLVERR in the access phase", viol_default == 0);
        if (EXPLICIT) kind = "explicit map"; else kind = "default map";
        $display("E%0d (N=%0d A=%0d D=%0d, %s): %0d transfers, %0d clocks, %0d PASS, %0d FAIL",
                 ID, N, A, D, kind, n_xfer, cycles, n_pass, n_fail);
        done = 1'b1;
    end

endmodule : apb_decoder_env


//---------------------------------------------------------------------------------------
// Top
//---------------------------------------------------------------------------------------
module apb_decoder_tb;

    localparam int N_ENV = 7;

    wire [N_ENV-1:0] done;
    wire [31:0]      n_pass [0:N_ENV-1];
    wire [31:0]      n_fail [0:N_ENV-1];

    apb_decoder_env #(.ID(0), .N(4), .A(32), .D(32), .SLOT_LSB(12))
        u_e0 (.done(done[0]), .n_pass(n_pass[0]), .n_fail(n_fail[0]));
    apb_decoder_env #(.ID(1), .N(8), .A(24), .D(32), .SLOT_LSB(6))
        u_e1 (.done(done[1]), .n_pass(n_pass[1]), .n_fail(n_fail[1]));
    apb_decoder_env #(.ID(2), .N(5), .A(16), .D(32), .SLOT_LSB(8))
        u_e2 (.done(done[2]), .n_pass(n_pass[2]), .n_fail(n_fail[2]));
    apb_decoder_env #(.ID(3), .N(1), .A(16), .D(8), .SLOT_LSB(4))
        u_e3 (.done(done[3]), .n_pass(n_pass[3]), .n_fail(n_fail[3]));
    // {slave 2, slave 1, slave 0}: 0x0000-0x0FFF, 0x2000-0x20FF, 0x2100-0x217F
    apb_decoder_env #(.ID(4), .N(3), .A(16), .D(32), .EXPLICIT(1'b1),
                      .BASE({16'h2100, 16'h2000, 16'h0000}), .MASK({16'hFF80, 16'hFF00, 16'hF000}),
                      .LO  ({16'h2100, 16'h2000, 16'h0000}), .HI  ({16'h217F, 16'h20FF, 16'h0FFF}))
        u_e4 (.done(done[4]), .n_pass(n_pass[4]), .n_fail(n_fail[4]));
    // {slave 1, slave 0}: 0x4000-0x7FFF, and 0x4000-0x40FF inside it (slave 0 wins there)
    apb_decoder_env #(.ID(5), .N(2), .A(16), .D(32), .EXPLICIT(1'b1),
                      .BASE({16'h4000, 16'h4000}), .MASK({16'hC000, 16'hFF00}),
                      .LO  ({16'h4000, 16'h4000}), .HI  ({16'h7FFF, 16'h40FF}))
        u_e5 (.done(done[5]), .n_pass(n_pass[5]), .n_fail(n_fail[5]));
    apb_decoder_env #(.ID(6), .N(3), .A(32), .D(64), .SLOT_LSB(10))
        u_e6 (.done(done[6]), .n_pass(n_pass[6]), .n_fail(n_fail[6]));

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
        $display("SUMMARY: %0d PASS, %0d FAIL", total_pass, total_fail);
        if (total_fail == 0 && total_pass > 0) $display("[TEST] PASSED");
        else                                   $display("[TEST] FAILED");
        $finish;
    end

    initial begin : WATCHDOG
        #20_000_000;
        $display("[FAIL] watchdog: simulation did not finish");
        $display("[TEST] FAILED");
        $finish;
    end

endmodule : apb_decoder_tb
`default_nettype wire
