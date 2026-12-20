// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
// Gate 9 state-by-state trace regression for mot_68000_bus_cycle_unit. Each i_clk is
// one bus state; every cycle's /AS, /UDS, /LDS, R/W, data-drive, /VMA and CLK are
// recorded one character per state from S0 to the end of S7 and compared with the
// MC68000 state tables:
//   read  zero-wait, with wait states, byte lanes (even/odd)
//   write zero-wait, byte lane (odd), byte replicated on both lanes
//   /BERR termination; /BERR+/HALT rerun (bus floated until /HALT negates, then the
//   same cycle runs again); /HALT alone and bus hold (no cycle starts, busy held)
//   M6800 cycles (/VPA) from every E phase: /VMA only asserts entering a CLK-low state
//   with E low and >= 2 clocks before E rises, data is latched as E falls and /AS
//   negates then; IACK with /VPA (autovector, E-synchronised) and with /DTACK
//   TAS's read-modify-write (i_rmw): one 20-state cycle, with wait states in each half,
//   /HALT and hold ignored inside it, /BERR (with or without /HALT: never a rerun) in
//   either half, and at an M6800 address
//   /BERR and /BERR+/HALT at every clock of an M6800 cycle's wait for E
//   o_adr_oe: the address is driven from S1 to the end of S7, and all through TAS
//   E itself: 20 states per period, high for 8, edges only entering CLK-low states
module mot_68000_bus_cycle_tb;
    logic        clk;
    logic        rst_n;
    logic        req;
    logic        wr;
    logic        byte_x;
    logic [23:0] req_adr;
    logic [15:0] req_wdat;
    logic [ 2:0] req_fc;
    logic        hold;
    logic        dtack_n, berr_n, vpa_n, halt_n;
    logic        halt_manual;                // /HALT asserted by the test directly
    logic        halt_latched;               // /HALT asserted with /BERR, held until cleared
    wire  [15:0] dat;
    logic        busy, done, err, vpa;
    logic [15:0] rdat;
    logic        as_n, rd_wr_n, uds_n, lds_n;
    logic [23:1] adr;
    logic [ 2:0] fc;
    logic [15:0] wdat;
    logic        rmw, adr_oe, lock;
    logic        dat_oe, vma_n, e, cpu_clk, cycle_act, float_x;

    // Responder: which termination, after how many wait clocks.
    typedef enum logic [1:0] {R_DTACK, R_BERR, R_VPA} resp_t;
    resp_t resp;
    int    waits;
    logic  halt_with_berr;
    int    as_states;                    // States /AS has been asserted so far
    logic  w_term;
    logic  berr_force = 1'b0;            // /BERR asserted by the test directly
    logic [15:0] read_data;

    assign w_term  = !as_n && (as_states >= 2 + 2*waits);
    assign dtack_n = !(w_term && resp == R_DTACK);
    assign berr_n  = !((w_term && resp == R_BERR) || berr_force);
    assign vpa_n   = !(w_term && resp == R_VPA);
    // A rerun: the device asserts /HALT with /BERR and keeps it asserted afterwards.
    assign halt_n  = !(halt_manual || halt_latched || (halt_with_berr && w_term && resp == R_BERR));
    always @(posedge clk) if (halt_with_berr && w_term && resp == R_BERR) halt_latched <= 1'b1;
    // M6800 peripherals drive data only while E is high.
    assign dat = (!as_n && rd_wr_n) ? ((resp == R_VPA) ? (e ? read_data : 16'hBAD0) : read_data)
                                    : 16'hzzzz;

    mot_68000_bus_cycle_unit dut (
        .i_clk       ( clk       ), .i_rst_n    ( rst_n     ),
        .i_ce       ( 1'b1          ),
        .i_req       ( req       ), .i_wr       ( wr        ), .i_byte ( byte_x ),
        .i_adr       ( req_adr   ), .i_wdat     ( req_wdat  ), .i_fc   ( req_fc ),
        .i_rmw       ( rmw       ), .i_hold     ( hold      ),
        .i_dtack_n   ( dtack_n   ), .i_berr_n   ( berr_n    ), .i_vpa_n ( vpa_n ),
        .i_halt_n    ( halt_n    ), .t_dat      ( dat       ),
        .o_busy      ( busy      ), .o_done     ( done      ), .o_err  ( err    ),
        .o_vpa       ( vpa       ), .o_rdat     ( rdat      ),
        .o_as_n      ( as_n      ), .o_rd_wr_n  ( rd_wr_n   ),
        .o_uds_n     ( uds_n     ), .o_lds_n    ( lds_n     ),
        .o_adr       ( adr       ), .o_fc       ( fc        ), .o_wdat ( wdat   ),
        .o_dat_oe    ( dat_oe    ), .o_vma_n    ( vma_n     ), .o_e    ( e      ),
        .o_clk       ( cpu_clk   ), .o_cycle_act( cycle_act ), .o_float ( float_x ),
        .o_adr_oe    ( adr_oe    ), .o_lock     ( lock      )
    );

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)     as_states <= 0;
        else if (as_n || (rd_wr_n && uds_n && lds_n)) as_states <= 0;  // or between TAS's halves
        else            as_states <= as_states + 1;
    end

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    task automatic tick;
        @(posedge clk);
        #1;
    endtask

    // Traces of the last cycle, one character per bus state.
    string t_aoe;
    string t_as, t_uds, t_lds, t_rw, t_doe, t_vma, t_clk, t_e;
    int    n_states;
    logic  got_err, got_vpa;
    logic [15:0] got_rdat;
    logic [23:1] adr_s0;                 // Address during S0 (previous cycle's)
    logic [23:1] adr_s1;                 // Address during S1
    logic [ 2:0] fc_s0;

    function automatic logic has_low(input string t);
        for (int i = 0; i < t.len(); i++) if (t[i] == "0") return 1'b1;
        return 1'b0;
    endfunction

    function automatic string b(input logic v);
        return v ? "1" : "0";
    endfunction

    task automatic record_state;
        t_as  = {t_as,  b(as_n)};
        t_uds = {t_uds, b(uds_n)};
        t_lds = {t_lds, b(lds_n)};
        t_rw  = {t_rw,  b(rd_wr_n)};
        t_doe = {t_doe, b(dat_oe)};
        t_vma = {t_vma, b(vma_n)};
        t_clk = {t_clk, b(cpu_clk)};
        t_e   = {t_e,   b(e)};
        t_aoe = {t_aoe, b(adr_oe)};
        if (n_states == 0) begin adr_s0 = adr; fc_s0 = fc; end
        if (n_states == 1) adr_s1 = adr;
        n_states++;
    endtask

    // Issue one request and trace it from S0 to the end of S7. A rerun (the cycle
    // ending without o_done) is returned to the caller with done=0.
    task automatic issue(input logic w, input logic bt, input logic [23:0] a,
                         input logic [15:0] d, input logic [2:0] f);
        wr = w; byte_x = bt; req_adr = a; req_wdat = d; req_fc = f;
        req = 1'b1;
        tick;
        req = 1'b0;
    endtask

    task automatic trace_cycle(input int limit);
        t_as = ""; t_uds = ""; t_lds = ""; t_rw = ""; t_doe = ""; t_vma = ""; t_clk = ""; t_e = ""; t_aoe = "";
        n_states = 0;
        while (!cycle_act) begin
            tick;
            if (++n_states > limit) $fatal(1, "cycle never started (req adr %h, busy %b, state %0d)", req_adr, busy, dut.r_state);
        end
        n_states = 0;
        while (cycle_act) begin
            record_state;
            tick;
            if (n_states > limit) $fatal(1, "cycle never ended");
        end
        got_err = err; got_vpa = vpa; got_rdat = rdat;
    endtask

    task automatic expect_trace(input string name, input string as_x, input string uds_x,
                                input string lds_x, input string rw_x, input string doe_x);
        if (t_as != as_x || t_uds != uds_x || t_lds != lds_x || t_rw != rw_x || t_doe != doe_x)
            $fatal(1, "%s trace mismatch\n  AS  %s (expected %s)\n  UDS %s (expected %s)\n  LDS %s (expected %s)\n  R/W %s (expected %s)\n  DOE %s (expected %s)",
                   name, t_as, as_x, t_uds, uds_x, t_lds, lds_x, t_rw, rw_x, t_doe, doe_x);
        if (t_clk.substr(0, 1) != "10")
            $fatal(1, "%s did not start on a CLK rising edge: CLK %s", name, t_clk);
        if (has_low(t_vma) && resp != R_VPA)
            $fatal(1, "%s asserted /VMA on a non-M6800 cycle", name);
        for (int i = 0; i < t_aoe.len(); i++)
            if ((t_aoe[i] == "1") != (i != 0))
                $fatal(1, "%s: address drive %s, expected S1 to the end", name, t_aoe);
        if (adr_oe) $fatal(1, "%s: address still driven after the cycle", name);
    endtask

    // TAS: the read request, then its write requested in the read's S7 as the CPU does, or
    // `late` states after it. Traced from S0 to the end. n_done counts the halves completed.
    int n_done, n_err, rd_len;
    task automatic trace_rmw(input logic [23:0] a, input int late, input resp_t wr_resp,
                             input logic wr_halt, input int limit);
        int since;
        since = -1; n_done = 0; n_err = 0; rd_len = 0;
        t_as = ""; t_uds = ""; t_lds = ""; t_rw = ""; t_doe = ""; t_vma = ""; t_clk = ""; t_e = ""; t_aoe = "";
        rmw = 1'b1;
        issue(1'b0, 1'b1, a, 16'h0, 3'b101);
        rmw = 1'b0;
        n_states = 0;
        while (!cycle_act) begin
            tick;
            if (++n_states > limit) $fatal(1, "TAS never started");
        end
        n_states = 0;
        while (cycle_act) begin
            if (dut.o_done_now) begin
                n_done++;
                if (dut.o_err_now) n_err++;
                else if (n_done == 1) begin
                    since = 0; rd_len = n_states + 1;
                    resp = wr_resp; halt_with_berr = wr_halt;
                end
            end
            if (since >= 0 && n_done == 1 && since == late) begin
                wr = 1'b1; byte_x = 1'b1; req_adr = a; req_wdat = 16'h00C3; req = 1'b1;
            end
            if (since >= 0) since++;
            record_state;
            if (lock && as_n) $fatal(1, "TAS: /AS negated between its halves");
            tick;
            req = 1'b0;
            if (n_states > limit) $fatal(1, "TAS never ended");
        end
        got_err = err; got_rdat = rdat;
    endtask

    int lens [$];
    int min_len, max_len;
    int vma_at, e_rise_at, e_fall_at;

    initial begin
        rst_n = 1'b0; req = 1'b0; rmw = 1'b0; wr = 1'b0; byte_x = 1'b0; req_adr = '0; req_wdat = '0;
        req_fc = 3'b101; hold = 1'b0; halt_manual = 1'b0; halt_latched = 1'b0; halt_with_berr = 1'b0;
        resp = R_DTACK; waits = 0; read_data = 16'h1234;
        repeat (2) tick;
        rst_n = 1'b1;
        tick;

        // --- E: 20 states per period, 8 high, edges entering CLK-low states -------
        begin
            int hi, period_start, prev_e, first;
            hi = 0; first = -1; prev_e = e;
            for (int i = 0; i < 80; i++) begin
                tick;
                if (e !== prev_e) begin
                    if (cpu_clk !== 1'b0) $fatal(1, "E changed entering a CLK-high state");
                    if (e && first < 0) first = i;
                    if (e && first >= 0 && i != first && (i - first) % 20 != 0)
                        $fatal(1, "E period is not 20 bus states (rise at %0d, first %0d)", i, first);
                end
                if (first >= 0 && i >= first && i < first + 20 && e) hi++;
                prev_e = e;
            end
            if (hi != 8) $fatal(1, "E high for %0d bus states per period, expected 8", hi);
        end

        // --- word read, zero wait states ---------------------------------------------
        read_data = 16'h1234;
        issue(1'b0, 1'b0, 24'h000910, 16'h0, 3'b101);
        trace_cycle(40);
        expect_trace("read", "11000001", "11000001", "11000001", "11111111", "00000000");
        if (got_rdat !== 16'h1234 || got_err) $fatal(1, "read data %h err %b", got_rdat, got_err);
        if (adr_s1 !== 23'h000488 || fc_s0 !== 3'b101)
            $fatal(1, "read address/FC mismatch: S1 adr %h, S0 FC %b", adr_s1, fc_s0);
        if (busy) $fatal(1, "still busy after the read");

        // --- word read, two wait clocks: S4 SW S4 SW S4 ---------------------------------
        waits = 2; read_data = 16'h5678;
        issue(1'b0, 1'b0, 24'h000912, 16'h0, 3'b101);
        trace_cycle(60);
        expect_trace("read, 2 waits", "110000000001", "110000000001", "110000000001",
                     "111111111111", "000000000000");
        if (t_clk != "101010101010") $fatal(1, "wait states are not whole clocks: CLK %s", t_clk);
        if (got_rdat !== 16'h5678) $fatal(1, "read-with-waits data %h", got_rdat);
        waits = 0;

        // --- byte reads: one strobe per lane ------------------------------------------
        issue(1'b0, 1'b1, 24'h000914, 16'h0, 3'b101);
        trace_cycle(40);
        expect_trace("byte read even", "11000001", "11000001", "11111111", "11111111", "00000000");
        issue(1'b0, 1'b1, 24'h000915, 16'h0, 3'b101);
        trace_cycle(40);
        expect_trace("byte read odd", "11000001", "11111111", "11000001", "11111111", "00000000");

        // --- word write -------------------------------------------------------------
        issue(1'b1, 1'b0, 24'h000A00, 16'hBEEF, 3'b101);
        if (wdat !== 16'hBEEF) $fatal(1, "write data %h", wdat);
        trace_cycle(40);
        expect_trace("write", "11000001", "11110001", "11110001", "11000000", "00011111");
        if (rd_wr_n !== 1'b1 || dat_oe !== 1'b0) $fatal(1, "R/W or data not released after S7");

        // --- byte write, odd: /LDS only, the byte on both lanes -----------------------------
        issue(1'b1, 1'b1, 24'h000A03, 16'h00C3, 3'b101);
        if (wdat !== 16'hC3C3) $fatal(1, "byte write lanes %h, expected C3C3", wdat);
        trace_cycle(40);
        expect_trace("byte write odd", "11000001", "11111111", "11110001", "11000000", "00011111");

        // --- /BERR -----------------------------------------------------------------
        resp = R_BERR; read_data = 16'hDEAD;
        issue(1'b0, 1'b0, 24'h000B00, 16'h0, 3'b101);
        trace_cycle(40);
        expect_trace("bus error", "11000001", "11000001", "11000001", "11111111", "00000000");
        if (!got_err) $fatal(1, "/BERR did not report an error");
        if (got_rdat === 16'hDEAD) $fatal(1, "/BERR cycle latched read data");

        // --- /BERR + /HALT: rerun ----------------------------------------------------
        halt_with_berr = 1'b1;           // /HALT with /BERR, then held
        issue(1'b0, 1'b0, 24'h000C00, 16'h0, 3'b101);
        trace_cycle(40);
        expect_trace("rerun, first attempt", "11000001", "11000001", "11000001", "11111111", "00000000");
        if (got_err) $fatal(1, "/BERR+/HALT reported a bus error instead of rerunning");
        for (int i = 0; i < 12; i++) begin
            if (!float_x || !as_n || !busy || done) $fatal(1, "rerun wait: float %b AS %b busy %b done %b",
                                                         float_x, as_n, busy, done);
            tick;
        end
        resp = R_DTACK; read_data = 16'h0C0C;
        halt_with_berr = 1'b0;
        halt_latched = 1'b0;
        trace_cycle(40);
        expect_trace("rerun, second attempt", "11000001", "11000001", "11000001", "11111111", "00000000");
        if (adr_s1 !== 23'h000600 || got_err || got_rdat !== 16'h0C0C)
            $fatal(1, "rerun did not repeat the same cycle: adr %h err %b data %h", adr_s1, got_err, got_rdat);

        // --- /HALT alone and bus hold: nothing starts, the request is kept ---------------
        halt_manual = 1'b1;
        issue(1'b0, 1'b0, 24'h000D00, 16'h0, 3'b101);
        repeat (20) begin
            if (cycle_act || !busy || !float_x) $fatal(1, "a cycle started while halted");
            tick;
        end
        halt_manual = 1'b0;
        trace_cycle(40);
        if (adr_s1 !== 23'h000680) $fatal(1, "halted request lost");
        hold = 1'b1;
        issue(1'b0, 1'b0, 24'h000E00, 16'h0, 3'b101);
        repeat (20) begin
            if (cycle_act || !busy || float_x) $fatal(1, "a cycle started while the bus was granted away");
            tick;
        end
        hold = 1'b0;
        trace_cycle(40);
        if (adr_s1 !== 23'h000700) $fatal(1, "held request lost");

        // --- M6800 cycles from every E phase ---------------------------------------------
        resp = R_VPA; read_data = 16'hE00D;
        min_len = 1000; max_len = 0;
        for (int ph = 0; ph < 20; ph++) begin
            repeat (ph) tick;
            issue(1'b0, 1'b0, 24'h00F000, 16'h0, 3'b101);
            trace_cycle(100);
            if (got_rdat !== 16'hE00D) $fatal(1, "M6800 read (phase %0d) latched %h", ph, got_rdat);
            vma_at = -1; e_rise_at = -1; e_fall_at = -1;
            for (int i = 0; i < n_states; i++) begin
                if (t_vma[i] == "0" && vma_at < 0) vma_at = i;
                if (i > 0 && t_e[i] == "1" && t_e[i-1] == "0" && vma_at >= 0 && e_rise_at < 0) e_rise_at = i;
                if (i > 0 && t_e[i] == "0" && t_e[i-1] == "1" && e_rise_at >= 0 && e_fall_at < 0) e_fall_at = i;
            end
            if (vma_at < 0 || e_rise_at < 0 || e_fall_at < 0)
                $fatal(1, "M6800 cycle (phase %0d): VMA %0d, E rise %0d, E fall %0d\n VMA %s\n E   %s",
                       ph, vma_at, e_rise_at, e_fall_at, t_vma, t_e);
            if (t_clk[vma_at] != "0" || t_e[vma_at] != "0" || e_rise_at - vma_at != 4)
                $fatal(1, "M6800 cycle (phase %0d): VMA not asserted 2 clocks before E rises\n VMA %s\n E   %s\n CLK %s",
                       ph, t_vma, t_e, t_clk);
            // /AS, /VMA negate in the state E falls (S7), which is the cycle's last state.
            if (e_fall_at != n_states - 1 || t_as[e_fall_at] != "1" || t_vma[e_fall_at] != "1" ||
                t_as[e_fall_at-1] != "0" || t_vma[e_fall_at-1] != "0")
                $fatal(1, "M6800 cycle (phase %0d) did not end as E fell\n AS  %s\n VMA %s\n E   %s",
                       ph, t_as, t_vma, t_e);
            if (n_states < min_len) min_len = n_states;
            if (n_states > max_len) max_len = n_states;
        end
        if (min_len != 20 || max_len != 38)
            $fatal(1, "M6800 cycle length range %0d-%0d bus states, expected 20-38 (10-19 clocks)",
                   min_len, max_len);

        // --- IACK: /VPA autovector (E-synchronised) and /DTACK vector -------------------
        issue(1'b0, 1'b0, 24'hFFFFF9, 16'h0, 3'b111);
        trace_cycle(100);
        if (!got_vpa || got_err || !has_low(t_vma))
            $fatal(1, "IACK /VPA: vpa %b err %b, VMA %s", got_vpa, got_err, t_vma);
        resp = R_DTACK; read_data = 16'h0040;
        issue(1'b0, 1'b0, 24'hFFFFF9, 16'h0, 3'b111);
        trace_cycle(40);
        if (got_vpa || got_rdat[7:0] !== 8'h40) $fatal(1, "IACK /DTACK: vpa %b vector %h", got_vpa, got_rdat);
        expect_trace("IACK", "11000001", "11000001", "11000001", "11111111", "00000000");

        // --- TAS: S0-S19, /AS asserted S2-S18 ---------------------------------------------
        read_data = 16'h5A00; resp = R_DTACK;
        trace_rmw(24'h000A02, 0, R_DTACK, 1'b0, 60);
        expect_trace("TAS", "11000000000000000001", "11000001111111110001", "11111111111111111111",
                     "11111111111111000000", "00000000000000011111");
        if (n_done != 2 || n_err != 0 || got_rdat !== 16'h5A00) $fatal(1, "TAS: %0d done, %0d err, read %h", n_done, n_err, got_rdat);
        if (wdat !== 16'hC3C3) $fatal(1, "TAS write data %h", wdat);
        trace_rmw(24'h000A03, 0, R_DTACK, 1'b0, 60);                      // odd byte: /LDS
        expect_trace("TAS odd", "11000000000000000001", "11111111111111111111", "11000001111111110001",
                     "11111111111111000000", "00000000000000011111");
        trace_rmw(24'h000A02, 4, R_DTACK, 1'b0, 60);                      // the write asked for in S11
        if (n_states != 22) $fatal(1, "TAS, late write: %0d states, expected 22", n_states);
        waits = 1;
        trace_rmw(24'h000A02, 0, R_DTACK, 1'b0, 60);
        expect_trace("TAS, 1 wait each", "110000000000000000000001", "110000000111111111000001",
                     "111111111111111111111111", "111111111111111100000000", "000000000000000001111111");
        waits = 0;

        // /HALT or a bus grant during the read: the write still runs, and only then the bus goes
        for (int k = 0; k < 2; k++) begin
            fork
                begin
                    while (!lock) tick;
                    if (k == 0) halt_manual = 1'b1; else hold = 1'b1;
                end
                trace_rmw(24'h000A02, 0, R_DTACK, 1'b0, 60);
            join
            if (n_states != 20 || n_done != 2) $fatal(1, "TAS split by %s: %0d states", k ? "hold" : "/HALT", n_states);
            halt_manual = 1'b0; hold = 1'b0;
            repeat (2) tick;
        end

        // /BERR in the read: no write. In the write: an error too. /HALT changes neither.
        for (int k = 0; k < 4; k++) begin
            resp = k[0] ? R_DTACK : R_BERR; halt_with_berr = !k[0] && k[1];
            trace_rmw(24'h000A02, 0, R_BERR, k[1], 60);
            halt_with_berr = 1'b0; halt_latched = 1'b0;
            if (n_err != 1 || !got_err || n_done != (k[0] ? 2 : 1) || n_states != (k[0] ? 20 : 8))
                $fatal(1, "TAS /BERR%s in the %s: %0d done, %0d err, %0d states", k[1] ? "+/HALT" : "",
                       k[0] ? "write" : "read", n_done, n_err, n_states);
            if (!k[0] && has_low(t_rw)) $fatal(1, "TAS wrote after its read's /BERR");
            repeat (3) tick;
            if (cycle_act || busy || !as_n) $fatal(1, "TAS /BERR left the bus busy");
        end

        // At an M6800 address, from every E phase: both halves wait for E, /AS stays on
        read_data = 16'hE00D;
        for (int ph = 0; ph < 20; ph++) begin
            repeat (ph) tick;
            resp = R_VPA;
            trace_rmw(24'h00F000, 0, R_VPA, 1'b0, 120);
            if (n_done != 2 || n_err != 0 || got_rdat !== 16'hE00D) $fatal(1, "M6800 TAS (phase %0d): %0d done, read %h", ph, n_done, got_rdat);
            for (int i = 2; i < n_states - 1; i++)
                if (t_as[i] != "0") $fatal(1, "M6800 TAS (phase %0d): /AS %s", ph, t_as);
            if (t_vma[rd_len - 1] != "1" || t_vma[n_states - 2] != "0") $fatal(1, "M6800 TAS (phase %0d): /VMA %s", ph, t_vma);
        end

        // --- /BERR at every clock of an M6800 cycle ------------------------------------------
        // A cycle's length without /BERR, then /BERR from state `at` on: the cycle ends S5-S7
        // after the first CLK falling edge that sees it, and never later than it would have.
        for (int h = 0; h < 2; h++) begin
            int seen, full, ended, vma_low_end;
            seen = 0;
            for (int ph = 0; ph < 20; ph += 2) begin
                for (int at = 6; at < 40; at++) begin
                    while (dut.r_e_cnt != 5'(ph)) tick;                    // the same E phase each time
                    resp = R_VPA; read_data = 16'hE00D;
                    n_states = 0; vma_low_end = -1;
                    issue(1'b0, 1'b0, 24'h00F000, 16'h0, 3'b101);
                    while (!cycle_act) tick;
                    ended = 0;
                    while (cycle_act) begin
                        if (n_states == at) begin berr_force = 1'b1; halt_manual = (h == 1); end
                        if (!vma_n) vma_low_end = n_states;
                        ended = (dut.r_state == dut.S5) ? n_states : ended;
                        n_states++;
                        tick;
                        if (n_states > 60) $fatal(1, "M6800 /BERR: the cycle never ended");
                    end
                    berr_force = 1'b0;
                    full = 0;
                    if (ended != 0) begin                                  // /BERR ended it
                        seen++;
                        if (ended != ((at % 2) ? at + 2 : at + 1) && ended != at + 1 && ended != at + 2)
                            $fatal(1, "M6800 /BERR at state %0d (E %0d) reached S5 at %0d", at, ph, ended);
                        if (n_states != ended + 3) $fatal(1, "M6800 /BERR: %0d states after S5", n_states - ended);
                        if (vma_low_end >= 0 && vma_low_end != n_states - 2)
                            $fatal(1, "M6800 /BERR: /VMA negated at %0d of %0d", vma_low_end, n_states);
                        if (h == 0) begin
                            if (!err || !done || busy) $fatal(1, "M6800 /BERR: err %b done %b", err, done);
                        end else begin                                     // rerun once /HALT goes
                            if (done || !busy || !float_x) $fatal(1, "M6800 /BERR+/HALT: done %b busy %b float %b", done, busy, float_x);
                            halt_manual = 1'b0;
                            trace_cycle(100);
                            if (got_err || got_rdat !== 16'hE00D) $fatal(1, "M6800 rerun: err %b data %h", got_err, got_rdat);
                        end
                    end else if (err || rdat !== 16'hE00D) begin           // too late: it ended as usual
                        $fatal(1, "M6800 cycle, /BERR at %0d (E %0d): err %b data %h", at, ph, err, rdat);
                    end
                    halt_manual = 1'b0;
                    repeat (2) tick;
                end
            end
            if (seen < 100) $fatal(1, "M6800 /BERR ended only %0d cycles", seen);
        end

        // An acknowledge cycle waiting for E as an autovector, then /BERR: spurious, not a vector
        resp = R_VPA;
        issue(1'b0, 1'b0, 24'hFFFFF9, 16'h0, 3'b111);
        while (dut.r_state != dut.M_SYNC && dut.r_state != dut.M_VMA) tick;
        berr_force = 1'b1;
        while (cycle_act) tick;
        berr_force = 1'b0;
        if (!err || vpa) $fatal(1, "IACK /VPA then /BERR: err %b vpa %b", err, vpa);

        $display("[mot_68000_bus_cycle_tb] PASS: S0-S7 traces for read/write/wait states/byte lanes, /BERR, /BERR+/HALT rerun, /HALT and bus hold, M6800 cycles from all 20 E phases (%0d-%0d clocks), IACK autovector and vector, TAS's read-modify-write, /BERR in M6800 cycles, address float, E timing",
                 min_len/2, max_len/2);
        $finish;
    end
endmodule : mot_68000_bus_cycle_tb
`default_nettype wire
