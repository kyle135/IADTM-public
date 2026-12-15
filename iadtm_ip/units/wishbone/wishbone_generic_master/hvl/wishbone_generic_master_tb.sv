//-----------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:         wishbone_generic_master_tb.sv
// Description:  Self-checking testbench for `wishbone_generic_master`. Each
//               `wgm_env` holds one DUT configuration (REQ_DEPTH,
//               MAX_OUTSTANDING, MAX_RETRIES, USE_LOCK / USE_TGA / USE_TGC),
//               a pipelined Wishbone B4 slave model (stall, response latency,
//               per-word err / rty faults, word memory) and AXI-Lite drivers;
//               the top level runs the configurations one after another.
//
// Suites:
//   0 (defaults, single outstanding): T1-T8 original directed tests, combinational
//     ack, unlimited retry (20 rty then ack), concurrent write+read, queued burst,
//     write address and data arriving apart (AW first, W first, random interleaving).
//   1 (pipelined): burst timing and in-flight depth, mixed concurrent traffic,
//     slave stall and latency, err and rty in the middle of a burst (younger
//     requests are re-issued), AXI B/R back-pressure with response credits, AW and W
//     arriving apart with either channel running ahead, and random scoreboard runs
//     with paired and with independent AW / W timing.
//   2 (MAX_RETRIES > 0): retry budget boundaries (MAX_RETRIES rty then ack is OKAY,
//     one more rty is SLVERR), budget reset after give-up and between requests,
//     a give-up ahead of younger pipelined requests, and random scoreboard runs with
//     paired and with independent AW / W timing.
//   3 (USE_LOCK, optionally USE_TGA / USE_TGC): LOCK_O and a held CYC_O while idle, a
//     locked read-modify-write, err and rty inside a lock (CYC_O and LOCK_O stay up),
//     a locked burst with faults (one request in flight), a lock raised while unlocked
//     requests are in flight, TGA_O = AxPROT for every prot value and across re-issued
//     requests, and TGC_O sampled before CYC_O rises and held through a locked cycle.
//   Every configuration: CYC_O drops for one clock after err_i / rty_i exactly when no
//   lock is held or younger requests are abandoned, a disabled tag stays 0 while
//   req_lock_i, req_tgc_i and AxPROT change at random, LOCK_O is only high inside a
//   cycle, CYC_O is only high with nothing to do while LOCK_O is, and a locked sequence
//   keeps CYC_O and LOCK_O from its first request until req_lock_i falls. A WishBone_if
//   instance checks the Wishbone port against the shared B4 protocol assertions.
//-----------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

//-----------------------------------------------------------------------------
// One DUT configuration with its slave model, drivers and suite
//-----------------------------------------------------------------------------
module wgm_env
#(  parameter int ID              = 0,
    parameter int REQ_DEPTH       = 1,
    parameter int MAX_OUTSTANDING = 1,
    parameter int MAX_RETRIES     = 0,
    parameter int USE_LOCK        = 0,
    parameter int USE_TGA         = 0,
    parameter int USE_TGC         = 0,
    parameter int SUITE           = 0
)  (
    input  wire    clk_i,
    input  wire    go,
    output reg     done,
    output integer pass_count,
    output integer fail_count
);

    // Questa 2021.1 with +acc can give X/Z bits for a size cast applied straight to
    // $urandom or $urandom_range, and for $urandom() passed as a task argument (sel_o
    // went Z, RULE 3.60, VER-061). Cast or pass these wrappers instead.
    function automatic int unsigned urand();
        return $urandom();
    endfunction
    function automatic int unsigned urand_range(input int unsigned lo, input int unsigned hi);
        return $urandom_range(lo, hi);
    endfunction

    localparam int D       = 32;
    localparam int A       = 32;
    localparam int B       = D / 8;
    localparam int MAXOPS  = 128;
    localparam int OUT_EFF = (MAX_OUTSTANDING < 1) ? 1 :
                             (MAX_OUTSTANDING > REQ_DEPTH) ? REQ_DEPTH : MAX_OUTSTANDING;
    localparam logic [1:0] OKAY   = 2'b00;
    localparam logic [1:0] SLVERR = 2'b10;

    //-------------------------------------------------------------------------
    // Signals
    //-------------------------------------------------------------------------
    reg           rst_i = 1'b1;
    reg           s_axi_awvalid = 1'b0;  wire s_axi_awready;
    reg  [A-1:0]  s_axi_awaddr  = '0;    reg [2:0] s_axi_awprot = 3'b000;
    reg           s_axi_wvalid  = 1'b0;  wire s_axi_wready;
    reg  [D-1:0]  s_axi_wdata   = '0;    reg [B-1:0] s_axi_wstrb = '0;
    wire          s_axi_bvalid;          reg s_axi_bready = 1'b0;
    wire [1:0]    s_axi_bresp;
    reg           s_axi_arvalid = 1'b0;  wire s_axi_arready;
    reg  [A-1:0]  s_axi_araddr  = '0;    reg [2:0] s_axi_arprot = 3'b000;
    wire          s_axi_rvalid;          reg s_axi_rready = 1'b0;
    wire [D-1:0]  s_axi_rdata;           wire [1:0] s_axi_rresp;
    reg           req_lock_i    = 1'b0;  reg [2:0] req_tgc_i = 3'b000;

    wire [A-1:0]  addr_o;
    wire [D-1:0]  dat_o;
    wire          we_o;
    wire [B-1:0]  sel_o;
    wire          stb_o, cyc_o, lock_o;
    wire [2:0]    tga_o, tgc_o;
    wire [D-1:0]  dat_i;
    wire          ack_i, err_i, rty_i, stall_i;

    wishbone_generic_master
    #(.D(D), .A(A), .B(B), .REQ_DEPTH(REQ_DEPTH),
      .MAX_OUTSTANDING(MAX_OUTSTANDING), .MAX_RETRIES(MAX_RETRIES),
      .USE_LOCK(USE_LOCK), .USE_TGA(USE_TGA), .USE_TGC(USE_TGC))
    u_dut (
        .clk_i        (clk_i),
        .rst_i        (rst_i),
        .s_axi_awvalid(s_axi_awvalid), .s_axi_awready(s_axi_awready),
        .s_axi_awaddr (s_axi_awaddr),  .s_axi_awprot (s_axi_awprot),
        .s_axi_wvalid (s_axi_wvalid),  .s_axi_wready (s_axi_wready),
        .s_axi_wdata  (s_axi_wdata),   .s_axi_wstrb  (s_axi_wstrb),
        .s_axi_bvalid (s_axi_bvalid),  .s_axi_bready (s_axi_bready),
        .s_axi_bresp  (s_axi_bresp),
        .s_axi_arvalid(s_axi_arvalid), .s_axi_arready(s_axi_arready),
        .s_axi_araddr (s_axi_araddr),  .s_axi_arprot (s_axi_arprot),
        .s_axi_rvalid (s_axi_rvalid),  .s_axi_rready (s_axi_rready),
        .s_axi_rdata  (s_axi_rdata),   .s_axi_rresp  (s_axi_rresp),
        .req_lock_i   (req_lock_i),    .req_tgc_i    (req_tgc_i),
        .addr_o(addr_o), .dat_o(dat_o), .dat_i(dat_i),
        .we_o(we_o),     .sel_o(sel_o),
        .stb_o(stb_o),   .cyc_o(cyc_o),
        .lock_o(lock_o), .tga_o(tga_o), .tgc_o(tgc_o),
        .ack_i(ack_i),   .err_i(err_i), .rty_i(rty_i),
        .stall_i(stall_i)
    );

    //-------------------------------------------------------------------------
    // Wishbone B4 protocol checker on the DUT's Wishbone port
    //-------------------------------------------------------------------------
    WishBone_if #(.D(D), .A(A), .B(B)) u_wb_chk (.clk_i(clk_i), .rst_i(rst_i));

    assign u_wb_chk.addr_o  = addr_o;
    assign u_wb_chk.dat_o   = dat_o;
    assign u_wb_chk.dat_i   = dat_i;
    assign u_wb_chk.we_o    = we_o;
    assign u_wb_chk.sel_o   = sel_o;
    assign u_wb_chk.stb_o   = stb_o;
    assign u_wb_chk.cyc_o   = cyc_o;
    assign u_wb_chk.lock_o  = lock_o;
    assign u_wb_chk.tga_o   = tga_o;
    assign u_wb_chk.tgc_o   = tgc_o;
    assign u_wb_chk.tgd_o   = 1'b0;
    assign u_wb_chk.tgd_i   = 1'b0;
    assign u_wb_chk.ack_i   = ack_i;
    assign u_wb_chk.err_i   = err_i;
    assign u_wb_chk.rty_i   = rty_i;
    assign u_wb_chk.stall_i = stall_i;

    //-------------------------------------------------------------------------
    // Scoreboard
    //-------------------------------------------------------------------------
    task automatic check(input string lbl, input bit cond);
        if (cond) begin
            pass_count = pass_count + 1;
        end else begin
            fail_count = fail_count + 1;
            $display("[FAIL] env%0d %s @%t", ID, lbl, $realtime);
        end
    endtask

    //-------------------------------------------------------------------------
    // Wishbone B4 pipelined slave model
    //   stall_cycles : cycles stall_i is held high for each request before it is accepted
    //   rsp_lat      : clocks from accept to response (1 = next clock, 0 = same clock,
    //                  combinational ack when nothing else is pending and no fault is set)
    //   f_kind[w]    : fault on word w = addr[11:2]: 0 none, 1 err_i, 2 rty_i f_n[w] times
    // Writes execute when acknowledged. err_i / rty_i terminate the cycle and drop
    // every younger request still pending in the slave.
    //-------------------------------------------------------------------------
    int  stall_cycles = 0;
    int  rsp_lat      = 1;

    reg  [D-1:0] mem      [0:1023];
    reg  [D-1:0] exp_mem  [0:1023];
    reg  [1:0]   f_kind   [0:1023];
    int          f_n      [0:1023];
    int          f_left   [0:1023];
    int          acc_cnt  [0:1023];
    int          exec_cnt [0:1023];
    reg          ex_we    [0:1023];
    reg  [A-1:0] ex_addr  [0:1023];
    reg  [D-1:0] ex_data  [0:1023];
    int          ex_n;
    int          exec_w_total, exec_r_total;
    int          max_inflight;
    int          x_cnt;
    int          cyc_viol;                  // CYC_O after err_i / rty_i not as required
    int          lk_drop_cnt;               // terminations under LOCK_O that ended the cycle
    int          lk_hold_cnt;               // terminations under LOCK_O that kept the cycle
    int          stb_viol;                  // STB_O withdrawn while stalled
    reg          term_prev = 1'b0;
    reg          drop_prev = 1'b0;          // the last termination must end the cycle
    reg          young_sched = 1'b0;        // younger requests pending when err / rty was scheduled
    reg          hold_prev = 1'b0;
    int          cyc_n;

    reg  [A-1:0] last_addr;
    reg  [D-1:0] last_wdata;
    reg  [B-1:0] last_wstrb;
    reg          last_we;
    reg  [2:0]   last_tga, last_tgc;
    reg  [2:0]   exp_prot [0:1023];         // AxPROT of the last request queued for each word
    bit  [7:0]   tga_seen;                  // TGA_O values seen on accepted requests
    int          tga_viol;                  // TGA_O wrong on an accepted request, or not 0 when disabled

    reg          ack_r = 1'b0, err_r = 1'b0, rty_r = 1'b0;
    reg  [D-1:0] dat_r = '0;

    reg  [A-1:0] pq_addr [0:63];
    reg          pq_we   [0:63];
    reg  [D-1:0] pq_wd   [0:63];
    reg  [B-1:0] pq_ws   [0:63];
    int          pq_due  [0:63];
    int          pq_head, pq_tail, pq_n;
    int          pq_cnt     = 0;
    int          stall_left = 0;

    function automatic int widx(input [A-1:0] a);
        widx = (a >> 2) & 1023;
    endfunction

    assign stall_i = stb_o & (stall_left != 0);

    wire         comb_ok = (rsp_lat == 0) && stb_o && cyc_o && !stall_i && (pq_cnt == 0) &&
                           (f_kind[widx(addr_o)] == 2'd0);
    wire         ack_c   = comb_ok;
    wire [D-1:0] dat_c   = we_o ? '0 : mem[widx(addr_o)];

    assign ack_i = ack_r | ack_c;
    assign err_i = err_r;
    assign rty_i = rty_r;
    assign dat_i = ack_c ? dat_c : dat_r;

    task automatic slv_exec(input [A-1:0] a, input we, input [D-1:0] wd, input [B-1:0] ws);
        int i;
        i = widx(a);
        exec_cnt[i] = exec_cnt[i] + 1;
        if (we) begin
            for (int b = 0; b < B; b++)
                if (ws[b]) mem[i][8*b +: 8] = wd[8*b +: 8];
            exec_w_total = exec_w_total + 1;
        end else begin
            exec_r_total = exec_r_total + 1;
        end
        if (ex_n < 1024) begin
            ex_we[ex_n]   = we;
            ex_addr[ex_n] = a;
            ex_data[ex_n] = we ? wd : mem[i];
            ex_n          = ex_n + 1;
        end
    endtask

    always @(posedge clk_i) begin : SLAVE
        bit term_now, drop_now;
        int i;
        int stall_n;
        if (rst_i) begin
            ack_r      <= 1'b0;
            err_r      <= 1'b0;
            rty_r      <= 1'b0;
            dat_r      <= '0;
            pq_head    = 0;
            pq_tail    = 0;
            pq_n       = 0;
            pq_cnt     <= 0;
            stall_left <= stall_cycles;
            term_prev  = 1'b0;
            drop_prev  = 1'b0;
            young_sched = 1'b0;
            hold_prev  = 1'b0;
        end else begin
            ack_r <= 1'b0;
            err_r <= 1'b0;
            rty_r <= 1'b0;
            term_now = err_i | rty_i;
            // A termination ends the cycle unless LOCK_O is up and no younger request is
            // in flight: none pending here when it was scheduled, and none taken by the
            // master in the termination clock. A kept cycle keeps LOCK_O too.
            drop_now = term_now && (!lock_o || young_sched || (stb_o && !stall_i));
            if (term_now && lock_o) begin
                if (drop_now) lk_drop_cnt = lk_drop_cnt + 1;
                else          lk_hold_cnt = lk_hold_cnt + 1;
            end
            if (term_prev && (drop_prev ? cyc_o : !(cyc_o && lock_o))) cyc_viol = cyc_viol + 1;
            drop_prev = drop_now;
            if (hold_prev && !stb_o && !term_prev)     stb_viol = stb_viol + 1;
            term_prev = term_now;
            hold_prev = stb_o && stall_i;
            if (stb_o && cyc_o && ((^{addr_o, dat_o, we_o, sel_o}) === 1'bx)) x_cnt = x_cnt + 1;
            // Accept a request
            if (stb_o && cyc_o && !stall_i && !term_now) begin
                i = widx(addr_o);
                acc_cnt[i] = acc_cnt[i] + 1;
                last_addr  = addr_o;
                last_wdata = dat_o;
                last_wstrb = sel_o;
                last_we    = we_o;
                last_tga   = tga_o;
                last_tgc   = tgc_o;
                tga_seen[tga_o] = 1'b1;
                if (tga_o !== ((USE_TGA != 0) ? exp_prot[i] : 3'b000)) tga_viol = tga_viol + 1;
                if (comb_ok) begin
                    slv_exec(addr_o, we_o, dat_o, sel_o);
                end else begin
                    pq_addr[pq_tail] = addr_o;
                    pq_we[pq_tail]   = we_o;
                    pq_wd[pq_tail]   = dat_o;
                    pq_ws[pq_tail]   = sel_o;
                    pq_due[pq_tail]  = cyc_n + ((rsp_lat > 1) ? rsp_lat - 1 : 0);
                    pq_tail = (pq_tail + 1) % 64;
                    pq_n    = pq_n + 1;
                    if (pq_n > max_inflight) max_inflight = pq_n;
                end
            end
            // Respond to the oldest pending request
            if (pq_n > 0 && pq_due[pq_head] <= cyc_n && !term_now) begin
                i = widx(pq_addr[pq_head]);
                if (f_kind[i] == 2'd1) begin
                    err_r   <= 1'b1;
                    young_sched = (pq_n > 1);
                    pq_head = 0;  pq_tail = 0;  pq_n = 0;
                end else if (f_kind[i] == 2'd2 && f_left[i] > 0) begin
                    f_left[i] = f_left[i] - 1;
                    rty_r   <= 1'b1;
                    young_sched = (pq_n > 1);
                    pq_head = 0;  pq_tail = 0;  pq_n = 0;
                end else begin
                    slv_exec(pq_addr[pq_head], pq_we[pq_head], pq_wd[pq_head], pq_ws[pq_head]);
                    ack_r   <= 1'b1;
                    dat_r   <= pq_we[pq_head] ? '0 : mem[i];
                    pq_head = (pq_head + 1) % 64;
                    pq_n    = pq_n - 1;
                end
            end
            pq_cnt <= pq_n;
            if (stb_o && stall_i) stall_n = stall_left - 1;
            else                  stall_n = stall_cycles;
            stall_left <= stall_n;
            cyc_n = cyc_n + 1;
        end
    end : SLAVE

    //-------------------------------------------------------------------------
    // Slave / model helpers
    //-------------------------------------------------------------------------
    function automatic bit [1:0] exp_resp(input [A-1:0] a);
        int i;
        i = widx(a);
        if (f_kind[i] == 2'd1)
            exp_resp = SLVERR;
        else if (f_kind[i] == 2'd2)
            exp_resp = (MAX_RETRIES == 0 || f_n[i] <= MAX_RETRIES) ? OKAY : SLVERR;
        else
            exp_resp = OKAY;
    endfunction

    task automatic init_mem(input [D-1:0] pat);
        for (int i = 0; i < 1024; i++) begin
            mem[i]     = pat + i;
            exp_mem[i] = pat + i;
        end
    endtask

    task automatic set_mem(input [A-1:0] a, input [D-1:0] d);
        mem[widx(a)]     = d;
        exp_mem[widx(a)] = d;
    endtask

    task automatic set_fault(input [A-1:0] a, input int kind, input int n);
        f_kind[widx(a)] = kind[1:0];
        f_n[widx(a)]    = n;
        f_left[widx(a)] = n;
    endtask

    task automatic clear_faults();
        for (int i = 0; i < 1024; i++) begin
            f_kind[i] = 2'd0;
            f_n[i]    = 0;
            f_left[i] = 0;
        end
    endtask

    //-------------------------------------------------------------------------
    // AW / W arrival-order coverage: each write is counted once, at the second of its
    // two handshakes, as AW first, W first, or both in the same clock.
    //-------------------------------------------------------------------------
    int aw_hs, w_hs, cov_aw_first, cov_w_first, cov_same;

    always @(posedge clk_i) begin : AW_W_ORDER
        reg a, w;
        a = s_axi_awvalid & s_axi_awready;
        w = s_axi_wvalid  & s_axi_wready;
        if (a && w && aw_hs == w_hs) cov_same = cov_same + 1;
        else begin
            if (a && w_hs > aw_hs) cov_w_first  = cov_w_first + 1;
            if (w && aw_hs > w_hs) cov_aw_first = cov_aw_first + 1;
        end
        if (a) aw_hs = aw_hs + 1;
        if (w) w_hs  = w_hs + 1;
    end : AW_W_ORDER

    //-------------------------------------------------------------------------
    // Lock and tag monitor. lock_win (set through <= by the suite) marks a span in which
    // req_lock_i has been high for at least two clocks; lock_gap and lock_low count the
    // clocks in it with CYC_O or LOCK_O low, and term_cnt the terminations. A locked
    // sequence starts with a request taken under LOCK_O with nothing else in flight;
    // from then until req_lock_i falls CYC_O and LOCK_O must stay high (lkseq_viol).
    //-------------------------------------------------------------------------
    int  lock_viol;                         // LOCK_O when disabled or outside a cycle
    int  tgc_viol;                          // TGC_O not sampled before CYC_O rose, changed
                                            // inside a cycle, or not 0 when disabled
    int  idle_viol;                         // CYC_O high with nothing to do and no LOCK_O
    int  lkseq_viol;                        // CYC_O or LOCK_O low inside a locked sequence
    reg  lk_seq      = 1'b0;
    int  cyc_starts;
    int  lock_gap, lock_low, term_cnt;
    reg  lock_win    = 1'b0;
    reg  cyc_prev    = 1'b0;
    reg  [2:0] tgc_prev    = 3'b000;
    reg  [2:0] tgc_in_prev = 3'b000;

    always @(posedge clk_i) begin : TAG_MON
        if (!rst_i) begin
            if (lock_o && (USE_LOCK == 0 || !cyc_o))                  lock_viol = lock_viol + 1;
            if (USE_TGA == 0 && tga_o !== 3'b000)                     tga_viol  = tga_viol + 1;
            if (USE_TGC == 0 && tgc_o !== 3'b000)                     tgc_viol  = tgc_viol + 1;
            if (USE_TGC != 0 && cyc_o && !cyc_prev && tgc_o !== tgc_in_prev) tgc_viol = tgc_viol + 1;
            if (cyc_o && cyc_prev && tgc_o !== tgc_prev)              tgc_viol  = tgc_viol + 1;
            if (cyc_o && !lock_o && !stb_o && pq_cnt == 0 && !ack_r && !err_r && !rty_r)
                idle_viol = idle_viol + 1;
            if (cyc_o && !cyc_prev)    cyc_starts = cyc_starts + 1;
            if (lock_win && !cyc_o)    lock_gap   = lock_gap + 1;
            if (lock_win && !lock_o)   lock_low   = lock_low + 1;
            if (lock_win && (err_i | rty_i)) term_cnt = term_cnt + 1;
            if (!req_lock_i) begin
                lk_seq = 1'b0;
            end else begin
                if (lk_seq && !(cyc_o && lock_o)) lkseq_viol = lkseq_viol + 1;
                if (lock_o && cyc_o && stb_o && !stall_i &&
                    pq_cnt == 0 && !ack_r && !err_r && !rty_r) lk_seq = 1'b1;
            end
        end else begin
            lk_seq = 1'b0;
        end
        cyc_prev    = cyc_o;
        tgc_prev    = tgc_o;
        tgc_in_prev = req_tgc_i;
    end : TAG_MON

    // A disabled feature's inputs change at random every clock; they must have no effect.
    always @(posedge clk_i) begin : IGNORED_INPUTS
        if (USE_LOCK == 0) req_lock_i <= 1'(urand_range(0, 1));
        if (USE_TGC  == 0) req_tgc_i  <= 3'(urand_range(0, 7));
    end : IGNORED_INPUTS

    task automatic clear_stats();
        for (int i = 0; i < 1024; i++) begin
            acc_cnt[i]  = 0;
            exec_cnt[i] = 0;
        end
        ex_n = 0;  exec_w_total = 0;  exec_r_total = 0;  max_inflight = 0;
        aw_hs = 0;  w_hs = 0;  cov_aw_first = 0;  cov_w_first = 0;  cov_same = 0;
        tga_seen = '0;  lock_gap = 0;  lock_low = 0;  term_cnt = 0;  cyc_starts = 0;
        lk_drop_cnt = 0;  lk_hold_cnt = 0;
    endtask

    task automatic slave_defaults();
        stall_cycles = 0;
        rsp_lat      = 1;
        clear_faults();
    endtask

    //-----------------------------------------------------------------------------------
    // Clocking block: every wait below is on cb, and the DUT's outputs are read as
    // sampled just before each rising edge (#1step). Reading them straight after
    // @(posedge clk_i) raced the DUT's own update at that edge, and simulators
    // resolve that race differently.
    //-----------------------------------------------------------------------------------
    clocking cb @(posedge clk_i);
        default input #1step;
        input s_axi_awready, s_axi_wready, s_axi_bvalid, s_axi_bresp,
              s_axi_arready, s_axi_rvalid, s_axi_rdata, s_axi_rresp,
              addr_o, dat_o, we_o, sel_o,
              stb_o, cyc_o, lock_o, tga_o,
              tgc_o;
    endclocking

    task automatic reset_dut();
        rst_i = 1'b1;
        repeat (4) @(cb);
        rst_i = 1'b0;
        repeat (2) @(cb);
    endtask

    //-------------------------------------------------------------------------
    // Blocking AXI-Lite driver tasks (one transaction at a time). AxPROT is prot_sel,
    // or random when prot_sel is negative, and is recorded for the TGA_O check.
    //-------------------------------------------------------------------------
    int prot_sel = -1;

    function automatic [2:0] pick_prot(input [A-1:0] addr);
        pick_prot = (prot_sel < 0) ? 3'(urand_range(0, 7)) : 3'(prot_sel);
        exp_prot[widx(addr)] = pick_prot;
    endfunction

    task automatic axi_write(input [A-1:0] addr, input [D-1:0] data, input [B-1:0] strb,
                             output [1:0] bresp);
        int g;
        reg aw_d, w_d;
        s_axi_awprot  <= pick_prot(addr);
        s_axi_awaddr  <= addr;  s_axi_awvalid <= 1'b1;
        s_axi_wdata   <= data;  s_axi_wstrb   <= strb;  s_axi_wvalid <= 1'b1;
        s_axi_bready  <= 1'b1;
        aw_d = 1'b0;  w_d = 1'b0;  g = 0;
        while (!(aw_d && w_d) && g < 20000) begin
            @(cb);
            g = g + 1;
            if (!aw_d && cb.s_axi_awready) begin aw_d = 1'b1; s_axi_awvalid <= 1'b0; end
            if (!w_d  && cb.s_axi_wready)  begin w_d  = 1'b1; s_axi_wvalid  <= 1'b0; end
        end
        g = 0;
        do begin
            @(cb);
            g = g + 1;
        end while (!cb.s_axi_bvalid && g < 20000);
        bresp = cb.s_axi_bresp;
        s_axi_bready <= 1'b0;
        check("axi_write completed", g < 20000);
    endtask

    task automatic axi_read(input [A-1:0] addr, output [D-1:0] data, output [1:0] rresp);
        int g;
        s_axi_arprot  <= pick_prot(addr);
        s_axi_araddr  <= addr;  s_axi_arvalid <= 1'b1;  s_axi_rready <= 1'b1;
        g = 0;
        do begin
            @(cb);
            g = g + 1;
        end while (!cb.s_axi_arready && g < 20000);
        s_axi_arvalid <= 1'b0;
        g = 0;
        do begin
            @(cb);
            g = g + 1;
        end while (!cb.s_axi_rvalid && g < 20000);
        data  = cb.s_axi_rdata;
        rresp = cb.s_axi_rresp;
        s_axi_rready <= 1'b0;
        check("axi_read completed", g < 20000);
    endtask

    //-------------------------------------------------------------------------
    // Concurrent burst driver: AW+W, AR, B and R each run as their own process
    //-------------------------------------------------------------------------
    reg              op_we    [0:MAXOPS-1];
    reg  [A-1:0]     op_addr  [0:MAXOPS-1];
    reg  [D-1:0]     op_data  [0:MAXOPS-1];
    reg  [B-1:0]     op_strb  [0:MAXOPS-1];
    reg  [2:0]       op_prot  [0:MAXOPS-1];
    int              wr_idx   [0:MAXOPS-1];
    int              rd_idx   [0:MAXOPS-1];
    reg  [1:0]       got_resp [0:MAXOPS-1];
    reg  [D-1:0]     got_rdata[0:MAXOPS-1];
    int              n_ops, n_wr, n_rd;
    int              w_gap, r_gap, b_gap, rr_gap, hold_first;
    int              wr_split;                   // 1: AW and W driven by independent processes
    int              aw_delay, wd_delay;         // wr_split: clocks before each channel starts
    int              aw_gap_max, wd_gap_max;     // wr_split: random 0..max clocks after each beat
    int              aw_lag, wd_lag;             // wr_split: present each beat this many clocks after
                                                 // the other channel's handshake of the same write
    int              drv_timeouts;

    task automatic new_burst();
        n_ops = 0;  n_wr = 0;  n_rd = 0;
        w_gap = 0;  r_gap = 0;  b_gap = 0;  rr_gap = 0;  hold_first = 0;
        wr_split = 0;  aw_delay = 0;  wd_delay = 0;  aw_gap_max = 0;  wd_gap_max = 0;
        aw_lag = 0;  wd_lag = 0;
    endtask

    task automatic add_op(input bit we, input [A-1:0] a, input [D-1:0] d, input [B-1:0] s);
        op_we[n_ops]   = we;
        op_addr[n_ops] = a;
        op_data[n_ops] = d;
        op_strb[n_ops] = s;
        op_prot[n_ops] = pick_prot(a);
        n_ops = n_ops + 1;
    endtask

    task automatic split_ops();
        n_wr = 0;  n_rd = 0;
        for (int i = 0; i < n_ops; i++) begin
            if (op_we[i]) begin wr_idx[n_wr] = i;  n_wr = n_wr + 1; end
            else          begin rd_idx[n_rd] = i;  n_rd = n_rd + 1; end
        end
    endtask

    // The burst tasks give each signal at most one <= per time step. A beat that ends on a
    // clock where the next beat starts leaves VALID (or READY) high instead of dropping it
    // and raising it again: Verilator 5.052 keeps the first of two such writes from one
    // loop, not the last (verilator#8346), so the next beat would lose a clock of VALID.
    task automatic wr_drive();
        int i, k, g;
        reg aw_d, w_d;
        if (wr_split != 0) begin
            fork
                aw_drive();
                wd_drive();
            join
        end else begin
            for (k = 0; k < n_wr; k = k + 1) begin
                i = wr_idx[k];
                s_axi_awaddr  <= op_addr[i];  s_axi_awprot <= op_prot[i];  s_axi_awvalid <= 1'b1;
                s_axi_wdata   <= op_data[i];  s_axi_wstrb   <= op_strb[i];  s_axi_wvalid <= 1'b1;
                aw_d = 1'b0;  w_d = 1'b0;  g = 0;
                while (!(aw_d && w_d) && g < 20000) begin
                    @(cb);
                    g = g + 1;
                    if (!aw_d && cb.s_axi_awready) aw_d = 1'b1;
                    if (!w_d  && cb.s_axi_wready)  w_d  = 1'b1;
                    // Drop a channel's VALID once it has handshaken while the other still waits
                    if (aw_d && !w_d) s_axi_awvalid <= 1'b0;
                    if (w_d && !aw_d) s_axi_wvalid  <= 1'b0;
                end
                if (g >= 20000) drv_timeouts = drv_timeouts + 1;
                if (w_gap > 0 || k + 1 >= n_wr) begin
                    s_axi_awvalid <= 1'b0;  s_axi_wvalid <= 1'b0;
                end
                if (w_gap > 0) repeat (w_gap) @(cb);
            end
        end
    endtask

    // wr_split: the AW and W channels run as independent processes. Each starts after its
    // own delay and waits a random 0..*_gap_max clocks after every handshake, so either
    // channel can run several writes ahead of the other. With *_lag > 0 every beat of that
    // channel waits for the other channel's handshake of the same write, then lags it.
    task automatic aw_drive();
        int k, g, base, gap;
        base = w_hs;
        if (aw_delay > 0) repeat (aw_delay) @(cb);
        for (k = 0; k < n_wr; k = k + 1) begin
            if (aw_lag > 0) begin
                wait (w_hs > base + k);
                repeat (aw_lag) @(cb);
            end
            s_axi_awaddr <= op_addr[wr_idx[k]];  s_axi_awprot <= op_prot[wr_idx[k]];  s_axi_awvalid <= 1'b1;
            g = 0;
            do begin
                @(cb);
                g = g + 1;
            end while (!cb.s_axi_awready && g < 20000);
            gap = (aw_gap_max > 0) ? $urandom_range(0, aw_gap_max) : 0;
            if (gap > 0 || aw_lag > 0 || k + 1 >= n_wr) s_axi_awvalid <= 1'b0;
            if (g >= 20000) drv_timeouts = drv_timeouts + 1;
            if (gap > 0) repeat (gap) @(cb);
        end
    endtask

    task automatic wd_drive();
        int k, g, base, gap;
        base = aw_hs;
        if (wd_delay > 0) repeat (wd_delay) @(cb);
        for (k = 0; k < n_wr; k = k + 1) begin
            if (wd_lag > 0) begin
                wait (aw_hs > base + k);
                repeat (wd_lag) @(cb);
            end
            s_axi_wdata <= op_data[wr_idx[k]];  s_axi_wstrb <= op_strb[wr_idx[k]];  s_axi_wvalid <= 1'b1;
            g = 0;
            do begin
                @(cb);
                g = g + 1;
            end while (!cb.s_axi_wready && g < 20000);
            gap = (wd_gap_max > 0) ? $urandom_range(0, wd_gap_max) : 0;
            if (gap > 0 || wd_lag > 0 || k + 1 >= n_wr) s_axi_wvalid <= 1'b0;
            if (g >= 20000) drv_timeouts = drv_timeouts + 1;
            if (gap > 0) repeat (gap) @(cb);
        end
    endtask

    task automatic rd_drive();
        int i, k, g;
        for (k = 0; k < n_rd; k = k + 1) begin
            i = rd_idx[k];
            s_axi_araddr <= op_addr[i];  s_axi_arprot <= op_prot[i];  s_axi_arvalid <= 1'b1;
            g = 0;
            do begin
                @(cb);
                g = g + 1;
            end while (!cb.s_axi_arready && g < 20000);
            if (r_gap > 0 || k + 1 >= n_rd) s_axi_arvalid <= 1'b0;
            if (g >= 20000) drv_timeouts = drv_timeouts + 1;
            if (r_gap > 0) repeat (r_gap) @(cb);
        end
    endtask

    task automatic b_collect();
        int k, g;
        if (hold_first > 0 || b_gap > 0) s_axi_bready <= 1'b0;
        if (hold_first > 0) repeat (hold_first) @(cb);
        for (k = 0; k < n_wr; k = k + 1) begin
            if (b_gap > 0) repeat (b_gap) @(cb);
            s_axi_bready <= 1'b1;
            g = 0;
            do begin
                @(cb);
                g = g + 1;
            end while (!cb.s_axi_bvalid && g < 20000);
            got_resp[wr_idx[k]] = cb.s_axi_bresp;
            if (g >= 20000) drv_timeouts = drv_timeouts + 1;
            if (b_gap > 0) s_axi_bready <= 1'b0;
        end
        s_axi_bready <= 1'b0;
    endtask

    task automatic r_collect();
        int k, g;
        if (hold_first > 0 || rr_gap > 0) s_axi_rready <= 1'b0;
        if (hold_first > 0) repeat (hold_first) @(cb);
        for (k = 0; k < n_rd; k = k + 1) begin
            if (rr_gap > 0) repeat (rr_gap) @(cb);
            s_axi_rready <= 1'b1;
            g = 0;
            do begin
                @(cb);
                g = g + 1;
            end while (!cb.s_axi_rvalid && g < 20000);
            got_resp[rd_idx[k]]  = cb.s_axi_rresp;
            got_rdata[rd_idx[k]] = cb.s_axi_rdata;
            if (g >= 20000) drv_timeouts = drv_timeouts + 1;
            if (rr_gap > 0) s_axi_rready <= 1'b0;
        end
        s_axi_rready <= 1'b0;
    endtask

    task automatic run_burst();
        split_ops();
        fork
            wr_drive();
            rd_drive();
            b_collect();
            r_collect();
        join
        repeat (3) @(cb);
    endtask

    // Compare responses, read data, execution counts, final memory and per-channel
    // execution order of the last burst against the fault map.
    task automatic score_burst(input string tag);
        int i, w, ei, wk, rk;
        int bad_resp, bad_data, bad_exec, bad_mem, bad_ord;
        reg [1:0] er;
        bad_resp = 0;  bad_data = 0;  bad_exec = 0;  bad_mem = 0;  bad_ord = 0;
        for (i = 0; i < n_ops; i = i + 1) begin
            w  = widx(op_addr[i]);
            er = exp_resp(op_addr[i]);
            if (got_resp[i] !== er) bad_resp = bad_resp + 1;
            if (!op_we[i] && er == OKAY && got_rdata[i] !== exp_mem[w]) bad_data = bad_data + 1;
            if (exec_cnt[w] != ((er == OKAY) ? 1 : 0)) bad_exec = bad_exec + 1;
        end
        for (i = 0; i < n_ops; i = i + 1) begin
            if (op_we[i] && exp_resp(op_addr[i]) == OKAY) begin
                w = widx(op_addr[i]);
                for (int b = 0; b < B; b++)
                    if (op_strb[i][b]) exp_mem[w][8*b +: 8] = op_data[i][8*b +: 8];
            end
        end
        for (w = 0; w < 1024; w = w + 1)
            if (mem[w] !== exp_mem[w]) bad_mem = bad_mem + 1;
        wk = 0;  rk = 0;
        for (ei = 0; ei < ex_n; ei = ei + 1) begin
            if (ex_we[ei]) begin
                while (wk < n_wr && exp_resp(op_addr[wr_idx[wk]]) != OKAY) wk = wk + 1;
                if (wk >= n_wr || ex_addr[ei] !== op_addr[wr_idx[wk]]) bad_ord = bad_ord + 1;
                wk = wk + 1;
            end else begin
                while (rk < n_rd && exp_resp(op_addr[rd_idx[rk]]) != OKAY) rk = rk + 1;
                if (rk >= n_rd || ex_addr[ei] !== op_addr[rd_idx[rk]]) bad_ord = bad_ord + 1;
                rk = rk + 1;
            end
        end
        check({tag, ": no driver timeouts"},                 drv_timeouts == 0);
        check({tag, ": responses match the fault map"},      bad_resp == 0);
        check({tag, ": read data"},                          bad_data == 0);
        check({tag, ": each access executed once or never"}, bad_exec == 0);
        check({tag, ": memory matches the model"},           bad_mem  == 0);
        check({tag, ": per-channel order preserved"},        bad_ord  == 0);
        check({tag, ": in flight never above the limit"},    max_inflight <= OUT_EFF);
    endtask

    function automatic [A-1:0] addr_w(input int k);  addr_w = 32'h0000_0400 + 4 * k;  endfunction
    function automatic [A-1:0] addr_r(input int k);  addr_r = 32'h0000_0800 + 4 * k;  endfunction
    function automatic [A-1:0] addr_x(input int k);  addr_x = 32'h0000_0C00 + 4 * k;  endfunction

    //-------------------------------------------------------------------------
    // Suite 0: defaults (single outstanding, unlimited retry)
    //-------------------------------------------------------------------------
    task automatic suite0();
        reg [1:0]  bresp, rresp;
        reg [D-1:0] rdata;
        reg [1:0]  b2, r2;
        reg [D-1:0] d2;
        slave_defaults();  init_mem(32'h1000_0000);  clear_stats();

        // T1: simple write, zero-latency-style ack
        axi_write(32'h1000_0000, 32'hCAFE_BABE, 4'hF, bresp);
        check("T1 BRESP=OKAY",           bresp == OKAY);
        check("T1 last_addr=0x10000000", last_addr  == 32'h1000_0000);
        check("T1 last_wdata=CAFE_BABE", last_wdata == 32'hCAFE_BABE);
        check("T1 last_we=1",            last_we    == 1'b1);
        check("T1 last_wstrb=0xF",       last_wstrb == 4'hF);

        // T2: simple read
        set_mem(32'h2000_0000, 32'hDEAD_BEEF);
        axi_read(32'h2000_0000, rdata, rresp);
        check("T2 RRESP=OKAY",           rresp == OKAY);
        check("T2 RDATA=DEAD_BEEF",      rdata == 32'hDEAD_BEEF);
        check("T2 last_addr=0x20000000", last_addr == 32'h2000_0000);
        check("T2 last_we=0",            last_we   == 1'b0);

        // T3: write held off by stall_i
        stall_cycles = 3;
        axi_write(32'h3000_0000, 32'h1234_5678, 4'hF, bresp);
        check("T3 BRESP=OKAY",           bresp == OKAY);
        check("T3 last_wdata=12345678",  last_wdata == 32'h1234_5678);
        stall_cycles = 0;

        // T4: read with deferred ack
        rsp_lat = 4;
        set_mem(32'h4000_0000, 32'hAA55_AA55);
        axi_read(32'h4000_0000, rdata, rresp);
        check("T4 RDATA=AA55_AA55",      rdata == 32'hAA55_AA55);
        check("T4 RRESP=OKAY",           rresp == OKAY);
        rsp_lat = 1;

        // T5: slave returns err_i
        clear_stats();
        set_fault(32'h5000_0000, 1, 0);
        axi_write(32'h5000_0000, 32'h0000_DEAD, 4'hF, bresp);
        check("T5 BRESP=SLVERR",         bresp == SLVERR);
        check("T5 write not executed",   exec_cnt[widx(32'h5000_0000)] == 0);
        clear_faults();

        // T6: slave returns rty once, then ack
        clear_stats();
        set_fault(32'h6000_0000, 2, 1);
        axi_write(32'h6000_0000, 32'h6666_6666, 4'hF, bresp);
        check("T6 BRESP=OKAY after retry", bresp == OKAY);
        check("T6 last_wdata=66666666",    last_wdata == 32'h6666_6666);
        check("T6 two attempts, one execution",
              acc_cnt[widx(32'h6000_0000)] == 2 && exec_cnt[widx(32'h6000_0000)] == 1);
        clear_faults();

        // T7: write then read back-to-back
        axi_write(32'h7000_0000, 32'h7777_7777, 4'hF, bresp);
        check("T7 write BRESP=OKAY",     bresp == OKAY);
        set_mem(32'h7000_0004, 32'h7777_AAAA);
        axi_read(32'h7000_0004, rdata, rresp);
        check("T7 read RRESP=OKAY",      rresp == OKAY);
        check("T7 read RDATA",           rdata == 32'h7777_AAAA);
        check("T7 read addr",            last_addr == 32'h7000_0004);

        // T8: non-trivial address routed
        set_mem(32'hFFFF_FFFC, 32'h8888_9999);
        axi_read(32'hFFFF_FFFC, rdata, rresp);
        check("T8 last_addr=0xFFFFFFFC", last_addr == 32'hFFFF_FFFC);
        check("T8 RDATA",                rdata == 32'h8888_9999);

        // T9: byte strobes
        set_mem(32'h0000_0100, 32'hFFFF_FFFF);
        axi_write(32'h0000_0100, 32'h1122_3344, 4'b0101, bresp);
        check("T9 sel_o carries wstrb",  last_wstrb == 4'b0101);
        check("T9 only strobed bytes written", mem[widx(32'h0000_0100)] === 32'hFF22_FF44);

        // T10: combinational ack in the accept cycle
        rsp_lat = 0;
        axi_write(32'h0000_0104, 32'hC0DE_0001, 4'hF, bresp);
        check("T10 comb ack write OKAY", bresp == OKAY);
        check("T10 comb ack write data", mem[widx(32'h0000_0104)] === 32'hC0DE_0001);
        set_mem(32'h0000_0108, 32'hC0DE_0002);
        axi_read(32'h0000_0108, rdata, rresp);
        check("T10 comb ack read OKAY",  rresp == OKAY);
        check("T10 comb ack read data",  rdata == 32'hC0DE_0002);
        rsp_lat = 1;

        // T11: unlimited retry (20 rty, then ack)
        clear_stats();
        set_fault(32'h0000_010C, 2, 20);
        axi_write(32'h0000_010C, 32'hAB12_CD34, 4'hF, bresp);
        check("T11 BRESP=OKAY after 20 retries", bresp == OKAY);
        check("T11 21 attempts, one execution",
              acc_cnt[widx(32'h0000_010C)] == 21 && exec_cnt[widx(32'h0000_010C)] == 1);
        clear_faults();

        // T12: write and read issued together, one request in flight at a time
        clear_stats();
        set_mem(addr_r(0), 32'h5151_5151);
        fork
            axi_write(addr_w(0), 32'h4242_4242, 4'hF, b2);
            axi_read(addr_r(0), d2, r2);
        join
        check("T12 write OKAY",  b2 == OKAY);
        check("T12 read OKAY",   r2 == OKAY);
        check("T12 read data",   d2 == 32'h5151_5151);
        check("T12 write data",  mem[widx(addr_w(0))] === 32'h4242_4242);
        check("T12 at most one in flight", max_inflight <= 1);

        // T13: queued burst of 8 writes and 8 reads
        init_mem(32'h3000_0000);  clear_stats();  new_burst();
        for (int k = 0; k < 8; k++) add_op(1'b1, addr_w(k), 32'hB000_0000 + k * 32'h111, 4'hF);
        for (int k = 0; k < 8; k++) add_op(1'b0, addr_r(k), 32'h0, 4'h0);
        run_burst();
        score_burst("T13 burst");

        // T14: write address and data arriving apart
        for (int c = 0; c < 4; c++) begin
            init_mem(32'h3100_0000 + c * 32'h0100_0000);  clear_stats();  new_burst();
            wr_split = 1;
            case (c)
                0:       wd_lag   = 2;                              // every W 2 clocks after its AW
                1:       aw_lag   = 2;                              // every AW 2 clocks after its W
                2:       aw_delay = 25;                             // W first, AW held off 25 clocks
                default: begin aw_gap_max = 3;  wd_gap_max = 3; end // random interleaving
            endcase
            for (int k = 0; k < 6; k++) add_op(1'b1, addr_w(k), 32'h5100_0000 + c * 32'h100 + k, 4'hF);
            for (int k = 0; k < 2; k++) add_op(1'b0, addr_r(k), 32'h0, 4'h0);
            run_burst();
            score_burst($sformatf("T14 AW/W apart, case %0d", c));
            if (c == 0) check("T14 case 0 every write AW first", cov_aw_first == 6);
            if (c == 1) check("T14 case 1 every write W first",  cov_w_first  == 6);
            if (c == 2) check("T14 case 2 first write W first",  cov_w_first  >= 1);
        end
    endtask

    //-------------------------------------------------------------------------
    // Suite 1: pipelined traffic
    //-------------------------------------------------------------------------
    task automatic suite1();
        reg [1:0]   bresp, rresp;
        reg [D-1:0] rdata;
        int         t0, dur, w_at, r_at;

        slave_defaults();  init_mem(32'h1000_0000);  clear_stats();

        // P1: basic write then read
        axi_write(addr_x(0), 32'hCAFE_F00D, 4'hF, bresp);
        check("P1 write OKAY", bresp == OKAY);
        check("P1 write data", mem[widx(addr_x(0))] === 32'hCAFE_F00D);
        axi_read(addr_x(0), rdata, rresp);
        check("P1 read OKAY",  rresp == OKAY);
        check("P1 read data",  rdata === 32'hCAFE_F00D);

        // P2: write burst, latency 4 (pipelining visible)
        rsp_lat = 4;  init_mem(32'h2000_0000);  clear_stats();  new_burst();
        for (int k = 0; k < 16; k++) add_op(1'b1, addr_w(k), 32'hD000_0000 + k * 32'h0101_0101, 4'hF);
        t0 = cyc_n;
        run_burst();
        dur = cyc_n - t0;
        score_burst("P2 write burst");
        check("P2 in-flight depth reached the limit", max_inflight == OUT_EFF);
        if (OUT_EFF >= 2) check("P2 pipelined burst faster than serial", dur < 16 * 4);

        // P3: read burst, latency 4
        init_mem(32'h3000_0000);  clear_stats();  new_burst();
        for (int k = 0; k < 16; k++) add_op(1'b0, addr_r(k), 32'h0, 4'h0);
        t0 = cyc_n;
        run_burst();
        dur = cyc_n - t0;
        score_burst("P3 read burst");
        check("P3 in-flight depth reached the limit", max_inflight == OUT_EFF);
        if (OUT_EFF >= 2) check("P3 pipelined burst faster than serial", dur < 16 * 4);

        // P4: mixed concurrent reads and writes with stall and latency
        stall_cycles = 2;  rsp_lat = 3;  init_mem(32'h4000_0000);  clear_stats();  new_burst();
        w_gap = 1;  r_gap = 2;
        for (int k = 0; k < 12; k++) begin
            add_op(1'b1, addr_w(k), 32'hE000_0000 + k * 32'h0003_0005, (k % 3 == 0) ? 4'b0011 : 4'hF);
            add_op(1'b0, addr_r(k), 32'h0, 4'h0);
        end
        run_burst();
        score_burst("P4 mixed traffic");

        // P5: err_i in the middle of a burst (younger requests re-issued)
        stall_cycles = 0;  rsp_lat = 3;  clear_faults();  init_mem(32'h5000_0000);  clear_stats();
        new_burst();
        for (int k = 0; k < 12; k++) begin
            add_op(1'b1, addr_w(k), 32'hF000_0000 + k * 32'h0000_0F0F, 4'hF);
            add_op(1'b0, addr_r(k), 32'h0, 4'h0);
        end
        set_fault(addr_w(5), 1, 0);
        set_fault(addr_r(7), 1, 0);
        run_burst();
        score_burst("P5 err in burst");
        check("P5 err write returned SLVERR", got_resp[10] == SLVERR);
        check("P5 err read returned SLVERR",  got_resp[15] == SLVERR);

        // P6: rty_i in the middle of a burst
        clear_faults();  init_mem(32'h6000_0000);  clear_stats();
        set_fault(addr_w(3), 2, 2);
        set_fault(addr_w(9), 2, 1);
        set_fault(addr_r(2), 2, 3);
        set_fault(addr_r(10), 2, 1);
        run_burst();
        score_burst("P6 rty in burst");
        check("P6 all responses OKAY", (got_resp[6] == OKAY) && (got_resp[18] == OKAY) &&
                                       (got_resp[5] == OKAY) && (got_resp[21] == OKAY));

        // P7: AXI B/R back-pressure; credits bound what the slave sees
        clear_faults();  rsp_lat = 2;  init_mem(32'h7000_0000);  clear_stats();  new_burst();
        hold_first = 60;
        for (int k = 0; k < 12; k++) begin
            add_op(1'b1, addr_w(k), 32'h7A00_0000 + k, 4'hF);
            add_op(1'b0, addr_r(k), 32'h0, 4'h0);
        end
        fork
            run_burst();
            begin
                repeat (hold_first - 3) @(cb);
                w_at = exec_w_total;
                r_at = exec_r_total;
            end
        join
        score_burst("P7 back-pressure");
        check("P7 writes in the slave before release within credit", w_at <= REQ_DEPTH);
        check("P7 reads in the slave before release within credit",  r_at <= REQ_DEPTH);

        // P8: random rounds with random faults, latency, stall and AXI gaps
        for (int rnd = 0; rnd < 3; rnd++) begin
            clear_faults();  init_mem(32'h8000_0000 + rnd * 32'h0100_0000);  clear_stats();  new_burst();
            stall_cycles = $urandom_range(0, 2);
            rsp_lat      = $urandom_range(1, 5);
            w_gap        = $urandom_range(0, 2);
            r_gap        = $urandom_range(0, 2);
            b_gap        = $urandom_range(0, 2);
            rr_gap       = $urandom_range(0, 2);
            for (int k = 0; k < 24; k++) begin
                add_op(1'b1, addr_w(k), urand(), 4'(urand_range(1, 15)));
                add_op(1'b0, addr_r(k), 32'h0, 4'h0);
                case ($urandom_range(0, 7))
                    0:       set_fault(addr_w(k), 1, 0);
                    1:       set_fault(addr_w(k), 2, $urandom_range(1, 3));
                    2:       set_fault(addr_r(k), 1, 0);
                    3:       set_fault(addr_r(k), 2, $urandom_range(1, 3));
                    default: ;
                endcase
            end
            run_burst();
            score_burst($sformatf("P8 random round %0d", rnd));
        end

        // P9: write address and data arriving apart, with stall and latency
        for (int c = 0; c < 4; c++) begin
            clear_faults();  stall_cycles = 1;  rsp_lat = 3;
            init_mem(32'h9000_0000 + c * 32'h0100_0000);  clear_stats();  new_burst();
            wr_split = 1;
            case (c)
                0:       wd_lag = 3;                                // every W 3 clocks after its AW
                1:       aw_lag = 3;                                // every AW 3 clocks after its W
                2:       begin wd_delay = 2;  wd_gap_max = 4; end   // W keeps falling behind
                default: begin aw_delay = 2;  aw_gap_max = 4; end   // AW keeps falling behind
            endcase
            for (int k = 0; k < 12; k++) begin
                add_op(1'b1, addr_w(k), 32'h9A00_0000 + c * 32'h100 + k, 4'hF);
                add_op(1'b0, addr_r(k), 32'h0, 4'h0);
            end
            run_burst();
            score_burst($sformatf("P9 AW/W apart, case %0d", c));
            if (c == 0) check("P9 case 0 every write AW first", cov_aw_first == 12);
            if (c == 1) check("P9 case 1 every write W first",  cov_w_first  == 12);
            if (c == 2) check("P9 case 2 writes with AW first", cov_aw_first >= 1);
            if (c == 3) check("P9 case 3 writes with W first",  cov_w_first  >= 1);
        end

        // P10: random rounds with independent AW / W timing, faults, latency and stall
        for (int rnd = 0; rnd < 3; rnd++) begin
            clear_faults();  init_mem(32'hA000_0000 + rnd * 32'h0100_0000);  clear_stats();  new_burst();
            stall_cycles = $urandom_range(0, 2);
            rsp_lat      = $urandom_range(1, 5);
            r_gap        = $urandom_range(0, 2);
            b_gap        = $urandom_range(0, 2);
            rr_gap       = $urandom_range(0, 2);
            wr_split     = 1;
            aw_delay     = $urandom_range(0, 6);
            wd_delay     = $urandom_range(0, 6);
            aw_gap_max   = $urandom_range(0, 3);
            wd_gap_max   = $urandom_range(0, 3);
            for (int k = 0; k < 24; k++) begin
                add_op(1'b1, addr_w(k), urand(), 4'(urand_range(1, 15)));
                add_op(1'b0, addr_r(k), 32'h0, 4'h0);
                case ($urandom_range(0, 7))
                    0:       set_fault(addr_w(k), 1, 0);
                    1:       set_fault(addr_w(k), 2, $urandom_range(1, 3));
                    2:       set_fault(addr_r(k), 1, 0);
                    3:       set_fault(addr_r(k), 2, $urandom_range(1, 3));
                    default: ;
                endcase
            end
            run_burst();
            score_burst($sformatf("P10 split random round %0d", rnd));
        end
    endtask

    //-------------------------------------------------------------------------
    // Suite 2: bounded retry policy (MAX_RETRIES > 0)
    //-------------------------------------------------------------------------
    task automatic suite2();
        reg [1:0]   bresp, rresp;
        reg [D-1:0] rdata;
        slave_defaults();  init_mem(32'h1000_0000);  clear_stats();

        // R1: MAX_RETRIES rty responses then ack is still OKAY
        set_fault(addr_x(1), 2, MAX_RETRIES);
        axi_write(addr_x(1), 32'hAAAA_0001, 4'hF, bresp);
        check("R1 BRESP=OKAY at the retry limit", bresp == OKAY);
        check("R1 MAX_RETRIES+1 attempts",        acc_cnt[widx(addr_x(1))] == MAX_RETRIES + 1);
        check("R1 executed once",                 exec_cnt[widx(addr_x(1))] == 1);
        check("R1 data written",                  mem[widx(addr_x(1))] === 32'hAAAA_0001);

        // R2: one more rty gives up with SLVERR and the write never executes
        set_mem(addr_x(2), 32'h0BAD_0BAD);
        set_fault(addr_x(2), 2, MAX_RETRIES + 1);
        axi_write(addr_x(2), 32'hAAAA_0002, 4'hF, bresp);
        check("R2 BRESP=SLVERR past the limit",   bresp == SLVERR);
        check("R2 MAX_RETRIES+1 attempts only",   acc_cnt[widx(addr_x(2))] == MAX_RETRIES + 1);
        check("R2 write not executed",            exec_cnt[widx(addr_x(2))] == 0);
        check("R2 memory unchanged",              mem[widx(addr_x(2))] === 32'h0BAD_0BAD);

        // R3: a read that always retries gives up
        set_mem(addr_x(3), 32'h3333_3333);
        set_fault(addr_x(3), 2, 100000);
        axi_read(addr_x(3), rdata, rresp);
        check("R3 RRESP=SLVERR",                  rresp == SLVERR);
        check("R3 MAX_RETRIES+1 attempts only",   acc_cnt[widx(addr_x(3))] == MAX_RETRIES + 1);

        // R4: retry budget is fresh after a give-up
        set_fault(addr_x(4), 2, MAX_RETRIES);
        axi_write(addr_x(4), 32'hAAAA_0004, 4'hF, bresp);
        check("R4 BRESP=OKAY after an earlier give-up", bresp == OKAY);
        check("R4 MAX_RETRIES+1 attempts",        acc_cnt[widx(addr_x(4))] == MAX_RETRIES + 1);

        // R5: two back-to-back requests each use the full budget
        set_fault(addr_x(5), 2, MAX_RETRIES);
        set_fault(addr_x(6), 2, MAX_RETRIES);
        axi_write(addr_x(5), 32'hAAAA_0005, 4'hF, bresp);
        check("R5 first BRESP=OKAY",              bresp == OKAY);
        axi_write(addr_x(6), 32'hAAAA_0006, 4'hF, bresp);
        check("R5 second BRESP=OKAY",             bresp == OKAY);
        check("R5 second used MAX_RETRIES+1 attempts", acc_cnt[widx(addr_x(6))] == MAX_RETRIES + 1);

        // R6: a give-up ahead of younger requests (they are re-issued, not lost)
        clear_faults();  init_mem(32'h6000_0000);  clear_stats();  rsp_lat = 3;
        new_burst();
        add_op(1'b1, addr_w(0), 32'h6A6A_6A6A, 4'hF);
        add_op(1'b0, addr_r(0), 32'h0, 4'h0);
        add_op(1'b0, addr_r(1), 32'h0, 4'h0);
        set_fault(addr_w(0), 2, 100000);
        run_burst();
        score_burst("R6 give-up ahead of younger reads");
        check("R6 give-up response is SLVERR",    got_resp[0] == SLVERR);
        check("R6 younger reads OKAY",            (got_resp[1] == OKAY) && (got_resp[2] == OKAY));

        // R7: random rounds with rty counts around the limit and some errors
        for (int rnd = 0; rnd < 3; rnd++) begin
            clear_faults();  init_mem(32'h7000_0000 + rnd * 32'h0100_0000);  clear_stats();  new_burst();
            stall_cycles = $urandom_range(0, 2);
            rsp_lat      = $urandom_range(1, 4);
            w_gap        = $urandom_range(0, 2);
            r_gap        = $urandom_range(0, 2);
            for (int k = 0; k < 20; k++) begin
                add_op(1'b1, addr_w(k), urand(), 4'hF);
                add_op(1'b0, addr_r(k), 32'h0, 4'h0);
                case ($urandom_range(0, 5))
                    0:       set_fault(addr_w(k), 2, $urandom_range(1, MAX_RETRIES + 2));
                    1:       set_fault(addr_r(k), 2, $urandom_range(1, MAX_RETRIES + 2));
                    2:       set_fault(addr_w(k), 1, 0);
                    default: ;
                endcase
            end
            run_burst();
            score_burst($sformatf("R7 random round %0d", rnd));
        end

        // R8: random rounds with independent AW / W timing and rty counts around the limit
        for (int rnd = 0; rnd < 2; rnd++) begin
            clear_faults();  init_mem(32'hB000_0000 + rnd * 32'h0100_0000);  clear_stats();  new_burst();
            stall_cycles = $urandom_range(0, 2);
            rsp_lat      = $urandom_range(1, 4);
            r_gap        = $urandom_range(0, 2);
            wr_split     = 1;
            aw_delay     = $urandom_range(0, 6);
            wd_delay     = $urandom_range(0, 6);
            aw_gap_max   = $urandom_range(0, 3);
            wd_gap_max   = $urandom_range(0, 3);
            for (int k = 0; k < 20; k++) begin
                add_op(1'b1, addr_w(k), urand(), 4'hF);
                add_op(1'b0, addr_r(k), 32'h0, 4'h0);
                case ($urandom_range(0, 5))
                    0:       set_fault(addr_w(k), 2, $urandom_range(1, MAX_RETRIES + 2));
                    1:       set_fault(addr_r(k), 2, $urandom_range(1, MAX_RETRIES + 2));
                    2:       set_fault(addr_w(k), 1, 0);
                    default: ;
                endcase
            end
            run_burst();
            score_burst($sformatf("R8 split random round %0d", rnd));
        end
    endtask

    //-------------------------------------------------------------------------
    // Suite 3: LOCK_O, TGA_O and TGC_O (USE_LOCK = 1; TGA / TGC checked when enabled)
    //-------------------------------------------------------------------------
    task automatic lock_on();
        req_lock_i <= 1'b1;
        repeat (2) @(cb);
        lock_win   <= 1'b1;
    endtask

    task automatic lock_off();
        lock_win   <= 1'b0;
        req_lock_i <= 1'b0;
        repeat (2) @(cb);
    endtask

    task automatic random_faults(input int k);
        case ($urandom_range(0, 7))
            0:       set_fault(addr_w(k), 1, 0);
            1:       set_fault(addr_w(k), 2, $urandom_range(1, 3));
            2:       set_fault(addr_r(k), 1, 0);
            3:       set_fault(addr_r(k), 2, $urandom_range(1, 3));
            default: ;
        endcase
    endtask

    task automatic suite3();
        reg [1:0]   bresp, rresp;
        reg [D-1:0] rdata;
        bit         tgc_run;
        slave_defaults();  init_mem(32'h1000_0000);  clear_stats();

        // L1: req_lock_i while idle raises CYC_O and LOCK_O one clock later, with no STB_O
        req_lock_i <= 1'b1;
        @(cb);
        check("L1 LOCK_O not up in the clock req_lock_i rises", cb.lock_o == 1'b0 && cb.cyc_o == 1'b0);
        @(cb);
        check("L1 LOCK_O and CYC_O up one clock later", cb.lock_o == 1'b1 && cb.cyc_o == 1'b1);
        check("L1 no STB_O while only locked",          cb.stb_o == 1'b0);
        repeat (5) @(cb);
        check("L1 bus held while locked and idle",      cb.lock_o == 1'b1 && cb.cyc_o == 1'b1);
        req_lock_i <= 1'b0;
        @(cb);
        @(cb);
        check("L1 CYC_O and LOCK_O drop one clock after release", cb.lock_o == 1'b0 && cb.cyc_o == 1'b0);
        check("L1 slave saw no request",                exec_w_total == 0 && exec_r_total == 0);

        // L2: locked read-modify-write; CYC_O and LOCK_O stay up between the two requests
        clear_stats();
        set_mem(addr_x(0), 32'h0000_0041);
        lock_on();
        axi_read(addr_x(0), rdata, rresp);
        repeat (3) @(cb);                             // requester "modifies" for a few clocks
        axi_write(addr_x(0), rdata + 1, 4'hF, bresp);
        lock_off();
        check("L2 read OKAY",                     rresp == OKAY);
        check("L2 write OKAY",                    bresp == OKAY);
        check("L2 value incremented",             mem[widx(addr_x(0))] === 32'h0000_0042);
        check("L2 CYC_O never dropped in the lock",  lock_gap == 0);
        check("L2 LOCK_O never dropped in the lock", lock_low == 0);
        check("L2 one cycle for both requests",   cyc_starts == 1);

        // L3: rty_i inside a lock keeps CYC_O and LOCK_O up; STB_O idles a clock per rty
        clear_stats();
        set_mem(addr_x(1), 32'h0000_0100);
        set_fault(addr_x(1), 2, 2);
        lock_on();
        axi_read(addr_x(1), rdata, rresp);
        axi_write(addr_x(1), rdata + 1, 4'hF, bresp);
        lock_off();
        check("L3 read OKAY after two rty",       rresp == OKAY && rdata === 32'h0000_0100);
        check("L3 write OKAY",                    bresp == OKAY);
        check("L3 value incremented",             mem[widx(addr_x(1))] === 32'h0000_0101);
        check("L3 two terminations",              term_cnt == 2 && lk_hold_cnt == 2);
        check("L3 CYC_O held through each rty",   lock_gap == 0);
        check("L3 LOCK_O held through each rty",  lock_low == 0);
        check("L3 one cycle for the sequence",    cyc_starts == 1);
        clear_faults();

        // L4: err_i inside a lock keeps CYC_O and LOCK_O up
        clear_stats();
        set_mem(addr_x(2), 32'h0BAD_0BAD);
        set_fault(addr_x(2), 1, 0);
        lock_on();
        axi_read(addr_x(2), rdata, rresp);
        axi_write(addr_x(2), 32'h1234_5678, 4'hF, bresp);
        lock_off();
        check("L4 read SLVERR",                   rresp == SLVERR);
        check("L4 write SLVERR",                  bresp == SLVERR);
        check("L4 write not executed",            mem[widx(addr_x(2))] === 32'h0BAD_0BAD);
        check("L4 two terminations",              term_cnt == 2 && lk_hold_cnt == 2);
        check("L4 CYC_O held through each err",   lock_gap == 0);
        check("L4 LOCK_O held through each err",  lock_low == 0);
        check("L4 one cycle for the sequence",    cyc_starts == 1);
        clear_faults();

        // L5: locked burst with random faults, stall and latency: one request in flight,
        // and the bus is never given up
        for (int rnd = 0; rnd < 2; rnd++) begin
            clear_faults();  stall_cycles = rnd;  rsp_lat = 3;
            init_mem(32'h5000_0000 + rnd * 32'h0100_0000);  clear_stats();  new_burst();
            for (int k = 0; k < 12; k++) begin
                add_op(1'b1, addr_w(k), urand(), 4'(urand_range(1, 15)));
                add_op(1'b0, addr_r(k), 32'h0, 4'h0);
                random_faults(k);
            end
            lock_on();
            run_burst();
            lock_off();
            score_burst($sformatf("L5 locked burst %0d", rnd));
            check($sformatf("L5 round %0d one request in flight", rnd),  max_inflight == 1);
            check($sformatf("L5 round %0d CYC_O never dropped", rnd),    lock_gap == 0);
            check($sformatf("L5 round %0d LOCK_O never dropped", rnd),   lock_low == 0);
            check($sformatf("L5 round %0d no termination dropped the lock", rnd), lk_drop_cnt == 0);
        end

        // L6: req_lock_i rises while unlocked requests are in flight, and the oldest is
        // retried. With younger requests in flight (MAX_OUTSTANDING > 1) the cycle must still
        // end; they were issued before the lock and are re-issued under it one at a time.
        // Terminations of requests issued under the lock keep the bus.
        for (int rnd = 0; rnd < 2; rnd++) begin
            clear_faults();  stall_cycles = rnd;  rsp_lat = 8;
            init_mem(32'h5800_0000 + rnd * 32'h0100_0000);  clear_stats();  new_burst();
            for (int k = 0; k < 8; k++) begin
                add_op(1'b1, addr_w(k), urand(), 4'hF);
                add_op(1'b0, addr_r(k), 32'h0, 4'h0);
            end
            set_fault(addr_w(0), 2, 1);               // the oldest request, whichever goes first
            set_fault(addr_r(0), 2, 1);
            set_fault(addr_w(5), 2, 2);               // issued under the lock
            set_fault(addr_r(6), 1, 0);
            tgc_run = 1'b1;
            fork
                begin
                    run_burst();
                    tgc_run = 1'b0;
                end
                begin
                    do @(cb); while (tgc_run && max_inflight < ((OUT_EFF > 1) ? 2 : 1));
                    req_lock_i <= 1'b1;
                end
            join
            lock_off();
            score_burst($sformatf("L6 lock raised mid-burst %0d", rnd));
            if (OUT_EFF > 1)
                check($sformatf("L6 round %0d termination with younger requests ended the cycle", rnd),
                      lk_drop_cnt >= 1);
            check($sformatf("L6 round %0d terminations of locked requests kept the bus", rnd),
                  lk_hold_cnt >= 3);
        end

        // G1: every AxPROT value on writes and reads reaches TGA_O (0 when USE_TGA = 0)
        slave_defaults();  init_mem(32'h6000_0000);  clear_stats();
        for (int p = 0; p < 8; p++) begin
            prot_sel = p;
            axi_write(addr_x(16 + p), 32'h6000_0000 + p, 4'hF, bresp);
            check($sformatf("G1 write prot %0d: TGA_O", p), last_tga == ((USE_TGA != 0) ? 3'(p) : 3'b000));
            axi_read(addr_x(16 + p), rdata, rresp);
            check($sformatf("G1 read prot %0d: TGA_O", p),  last_tga == ((USE_TGA != 0) ? 3'(p) : 3'b000));
        end
        prot_sel = -1;
        check("G1 every TGA_O value seen", tga_seen == ((USE_TGA != 0) ? 8'hFF : 8'h01));

        // G2: random AxPROT per request in an unlocked burst with AW / W apart and faults:
        // re-issued requests keep their tag (checked on every accept)
        clear_faults();  stall_cycles = 1;  rsp_lat = 2;
        init_mem(32'h6100_0000);  clear_stats();  new_burst();
        wr_split = 1;  aw_gap_max = 2;  wd_gap_max = 2;
        for (int k = 0; k < 16; k++) begin
            add_op(1'b1, addr_w(k), urand(), 4'hF);
            add_op(1'b0, addr_r(k), 32'h0, 4'h0);
            random_faults(k);
        end
        run_burst();
        score_burst("G2 burst with random AxPROT");

        // C1-C3: cycle tag (USE_TGC only; otherwise req_tgc_i is driven at random above)
        if (USE_TGC != 0) begin
            slave_defaults();  init_mem(32'h7000_0000);  clear_stats();

            // C1: TGC_O carries req_tgc_i on a single request
            req_tgc_i <= 3'b011;
            @(cb);
            axi_write(addr_x(32), 32'h7000_0001, 4'hF, bresp);
            check("C1 TGC_O = req_tgc_i", last_tgc == 3'b011);

            // C2: inside a locked cycle TGC_O keeps the value sampled when it opened
            req_tgc_i <= 3'b110;
            @(cb);
            lock_on();
            axi_write(addr_x(33), 32'h7000_0002, 4'hF, bresp);
            check("C2 first request carries the cycle's tag", last_tgc == 3'b110);
            req_tgc_i <= 3'b001;
            @(cb);
            axi_read(addr_x(33), rdata, rresp);
            check("C2 tag unchanged inside the cycle",        last_tgc == 3'b110);
            lock_off();
            axi_write(addr_x(34), 32'h7000_0003, 4'hF, bresp);
            check("C2 next cycle carries the new tag",        last_tgc == 3'b001);

            // C3: req_tgc_i changes every clock during a burst; each cycle takes the value from
            // the clock before it opens and holds it (checked by the monitor)
            clear_faults();  rsp_lat = 2;  init_mem(32'h7100_0000);  clear_stats();  new_burst();
            // 32 write/read pairs: with 16, env8 opened 5 cycles on xsim's default seed
            // (11-25 on other seeds and on Verilator), under the >= 8 the check needs
            w_gap = 2;  r_gap = 3;
            for (int k = 0; k < 32; k++) begin
                add_op(1'b1, addr_w(k), urand(), 4'hF);
                add_op(1'b0, addr_r(k), 32'h0, 4'h0);
                random_faults(k);
            end
            tgc_run = 1'b1;
            fork
                begin
                    run_burst();
                    tgc_run = 1'b0;
                end
                while (tgc_run) begin
                    req_tgc_i <= 3'(urand_range(0, 7));
                    @(cb);
                end
            join
            score_burst("C3 burst with req_tgc_i changing every clock");
            check($sformatf("C3 many cycles opened (%0d)", cyc_starts), cyc_starts >= 8);
        end
    endtask

    //-------------------------------------------------------------------------
    // Run the suite when started
    //-------------------------------------------------------------------------
    initial begin : RUN
        done         = 1'b0;
        pass_count   = 0;
        fail_count   = 0;
        drv_timeouts = 0;
        x_cnt        = 0;
        cyc_viol     = 0;
        lkseq_viol   = 0;
        stb_viol     = 0;
        cyc_n        = 0;
        ex_n         = 0;
        exec_w_total = 0;
        exec_r_total = 0;
        max_inflight = 0;
        tga_viol     = 0;
        lock_viol    = 0;
        tgc_viol     = 0;
        idle_viol    = 0;
        pq_head = 0;  pq_tail = 0;  pq_n = 0;
        for (int i = 0; i < 1024; i++) exp_prot[i] = 3'b000;
        clear_faults();
        clear_stats();
        new_burst();
        wait (go);
        @(cb);
        reset_dut();
        case (SUITE)
            0:       suite0();
            1:       suite1();
            2:       suite2();
            default: suite3();
        endcase
        check("no X on Wishbone request signals", x_cnt == 0);
        check("CYC_O drops after err_i / rty_i unless held by a lock", cyc_viol == 0);
        check("a locked sequence keeps CYC_O and LOCK_O until release", lkseq_viol == 0);
        check("STB_O held until accepted", stb_viol == 0);
        check("LOCK_O only when enabled and inside a cycle", lock_viol == 0);
        check("TGA_O is the request's AxPROT, or 0 when disabled", tga_viol == 0);
        check("TGC_O sampled before CYC_O rises and held, or 0 when disabled", tgc_viol == 0);
        check("CYC_O high with nothing to do only under LOCK_O", idle_viol == 0);
        check("B4 protocol checker saw requests and responses",
              u_wb_chk.n_req > 0 && u_wb_chk.n_rsp > 0);
        check("B4 protocol checker: no violations", u_wb_chk.n_viol == 0);
        $display("[env%0d] REQ_DEPTH=%0d MAX_OUTSTANDING=%0d MAX_RETRIES=%0d LOCK/TGA/TGC=%0d%0d%0d suite %0d: %0d passed, %0d failed",
                 ID, REQ_DEPTH, MAX_OUTSTANDING, MAX_RETRIES, USE_LOCK, USE_TGA, USE_TGC, SUITE,
                 pass_count, fail_count);
        done = 1'b1;
    end : RUN

endmodule : wgm_env

//-----------------------------------------------------------------------------
// Top level: run each configuration in turn
//-----------------------------------------------------------------------------
module wishbone_generic_master_tb;

    bit clk_i = 1'b0;
    initial forever #5ns clk_i = ~clk_i;

    reg  go0 = 0, go1 = 0, go2 = 0, go3 = 0, go4 = 0, go5 = 0, go6 = 0, go7 = 0;
    reg  go8 = 0, go9 = 0, go10 = 0;
    wire dn0, dn1, dn2, dn3, dn4, dn5, dn6, dn7, dn8, dn9, dn10;
    integer p0, p1, p2, p3, p4, p5, p6, p7, p8, p9, p10;
    integer f0, f1, f2, f3, f4, f5, f6, f7, f8, f9, f10;

    wgm_env #(.ID(0), .REQ_DEPTH(1), .MAX_OUTSTANDING(1), .MAX_RETRIES(0), .SUITE(0))
        e0 (.clk_i(clk_i), .go(go0), .done(dn0), .pass_count(p0), .fail_count(f0));
    wgm_env #(.ID(1), .REQ_DEPTH(8), .MAX_OUTSTANDING(4), .MAX_RETRIES(0), .SUITE(1))
        e1 (.clk_i(clk_i), .go(go1), .done(dn1), .pass_count(p1), .fail_count(f1));
    wgm_env #(.ID(2), .REQ_DEPTH(3), .MAX_OUTSTANDING(3), .MAX_RETRIES(0), .SUITE(1))
        e2 (.clk_i(clk_i), .go(go2), .done(dn2), .pass_count(p2), .fail_count(f2));
    wgm_env #(.ID(3), .REQ_DEPTH(4), .MAX_OUTSTANDING(1), .MAX_RETRIES(0), .SUITE(1))
        e3 (.clk_i(clk_i), .go(go3), .done(dn3), .pass_count(p3), .fail_count(f3));
    wgm_env #(.ID(4), .REQ_DEPTH(4), .MAX_OUTSTANDING(2), .MAX_RETRIES(3), .SUITE(2))
        e4 (.clk_i(clk_i), .go(go4), .done(dn4), .pass_count(p4), .fail_count(f4));
    wgm_env #(.ID(5), .REQ_DEPTH(2), .MAX_OUTSTANDING(1), .MAX_RETRIES(1), .SUITE(2))
        e5 (.clk_i(clk_i), .go(go5), .done(dn5), .pass_count(p5), .fail_count(f5));
    wgm_env #(.ID(6), .REQ_DEPTH(3), .MAX_OUTSTANDING(3), .MAX_RETRIES(2), .SUITE(2))
        e6 (.clk_i(clk_i), .go(go6), .done(dn6), .pass_count(p6), .fail_count(f6));
    // MAX_OUTSTANDING above REQ_DEPTH is clamped
    wgm_env #(.ID(7), .REQ_DEPTH(2), .MAX_OUTSTANDING(8), .MAX_RETRIES(0), .SUITE(1))
        e7 (.clk_i(clk_i), .go(go7), .done(dn7), .pass_count(p7), .fail_count(f7));
    // Lock and tags
    wgm_env #(.ID(8), .REQ_DEPTH(4), .MAX_OUTSTANDING(2), .MAX_RETRIES(0),
              .USE_LOCK(1), .USE_TGA(1), .USE_TGC(1), .SUITE(3))
        e8 (.clk_i(clk_i), .go(go8), .done(dn8), .pass_count(p8), .fail_count(f8));
    wgm_env #(.ID(9), .REQ_DEPTH(1), .MAX_OUTSTANDING(1), .MAX_RETRIES(0),
              .USE_LOCK(1), .USE_TGA(1), .USE_TGC(1), .SUITE(3))
        e9 (.clk_i(clk_i), .go(go9), .done(dn9), .pass_count(p9), .fail_count(f9));
    wgm_env #(.ID(10), .REQ_DEPTH(3), .MAX_OUTSTANDING(3), .MAX_RETRIES(3),
              .USE_LOCK(1), .USE_TGA(0), .USE_TGC(0), .SUITE(3))
        e10 (.clk_i(clk_i), .go(go10), .done(dn10), .pass_count(p10), .fail_count(f10));

    initial begin : TIMEOUT
        #40ms;
        $display("[TIMEOUT] @%t", $realtime);
        $display("[wishbone_generic_master_tb] SIMULATION FAIL");
        $finish;
    end : TIMEOUT

    initial begin : MAIN
        integer pass_total, fail_total;
        $timeformat(-9, 3, " ns", 12);
        go0 = 1;  wait (dn0);
        go1 = 1;  wait (dn1);
        go2 = 1;  wait (dn2);
        go3 = 1;  wait (dn3);
        go4 = 1;  wait (dn4);
        go5 = 1;  wait (dn5);
        go6 = 1;  wait (dn6);
        go7 = 1;  wait (dn7);
        go8 = 1;  wait (dn8);
        go9 = 1;  wait (dn9);
        go10 = 1; wait (dn10);
        pass_total = p0 + p1 + p2 + p3 + p4 + p5 + p6 + p7 + p8 + p9 + p10;
        fail_total = f0 + f1 + f2 + f3 + f4 + f5 + f6 + f7 + f8 + f9 + f10;
        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_total, fail_total);
        if (fail_total == 0) $display("[wishbone_generic_master_tb] SIMULATION PASS");
        else                 $display("[wishbone_generic_master_tb] SIMULATION FAIL");
        $finish;
    end : MAIN

endmodule : wishbone_generic_master_tb
`default_nettype wire
