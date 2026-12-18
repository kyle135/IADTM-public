// Randomized AXI4 master with a byte-accurate reference model.
// - Each master owns a private PART-sized window in each SRAM, so its model
//   is exact even while the other master hammers the same slaves.
// - Beat addresses and byte lanes use the AXI spec formulas (A3.4.1),
//   independently of the RTL.
// - Writes and reads are issued in pipelined batches of 1-4 bursts that may
//   target different slaves (exercises the fabric's ordering rule); W may be
//   presented before AW.
// - Byte-write stimulus: full, partial, all-zero and (optionally) stray
//   strobes outside the legal lanes, plus directed byte/halfword/word tests
//   and bursts with a wrong WLAST position.
module axim_xbar_tb_master #(
  parameter int          MID   = 0,
  parameter int          IDW   = 4,
  parameter int          AW    = 32,
  parameter int          DW    = 64,
  parameter int          NOPS  = 300,
  parameter bit          STRAY = 1,
  parameter int unsigned SEED  = 1,
  parameter logic [31:0] S0_BASE  = 32'h0000_0000,
  parameter logic [31:0] S1_BASE  = 32'h0010_0000,
  parameter logic [31:0] ERR_BASE = 32'h8000_0000,
  parameter int unsigned PART     = 32'h0001_0000
) (
  input  logic            clk,
  input  logic            rst_n,
  output logic            awvalid,
  input  logic            awready,
  output logic [IDW-1:0]  awid,
  output logic [AW-1:0]   awaddr,
  output logic [7:0]      awlen,
  output logic [2:0]      awsize,
  output logic [1:0]      awburst,
  output logic            wvalid,
  input  logic            wready,
  output logic [DW-1:0]   wdata,
  output logic [DW/8-1:0] wstrb,
  output logic            wlast,
  input  logic            bvalid,
  output logic            bready,
  input  logic [IDW-1:0]  bid,
  input  logic [1:0]      bresp,
  output logic            arvalid,
  input  logic            arready,
  output logic [IDW-1:0]  arid,
  output logic [AW-1:0]   araddr,
  output logic [7:0]      arlen,
  output logic [2:0]      arsize,
  output logic [1:0]      arburst,
  input  logic            rvalid,
  output logic            rready,
  input  logic [IDW-1:0]  rid,
  input  logic [DW-1:0]   rdata,
  input  logic [1:0]      rresp,
  input  logic            rlast,
  output logic            done,
  output int              errors
);
  import axim_xbar_hvl_pkg::*;
  localparam int NB = DW / 8;
  localparam int KMAX = 4;
  localparam logic [1:0] FIXED = 2'b00, INCR = 2'b01, WRAP = 2'b10;
  localparam logic [1:0] OKAY = 2'b00, SLVERR = 2'b10, DECERR = 2'b11;

  // coverage counters
  int c_wr, c_rd, c_burst[3], c_size[4], c_unal, c_zero_beat, c_part_beat,
      c_full_beat, c_stray, c_decerr, c_slverr, c_maxlen, c_pipe_rd, c_pipe_wr,
      c_xslave_rd, c_xslave_wr;

  // Drive just after the rising edge; sample on the falling edge.
  task automatic cyc();
    @(posedge clk);
    #1;
  endtask

  // ---------------- RNG ----------------
  int unsigned rs = SEED;
  function automatic int unsigned rnd();
    rs ^= rs << 13; rs ^= rs >> 17; rs ^= rs << 5;
    return rs;
  endfunction

  // ---------------- reference model ----------------
  logic [7:0] refm [logic [31:0]];

  function automatic logic [7:0] ref_byte(input logic [31:0] a);
    int unsigned slv;
    logic [31:0] base;
    if (refm.exists(a)) return refm[a];
    slv  = (a >= S1_BASE) ? 1 : 0;
    base = slv ? S1_BASE : S0_BASE;
    return init_word(slv, (a - base) >> 3) >> (8 * (a % 8));
  endfunction

  // ---------------- beat address / lane math (AXI spec) ----------------
  logic [31:0] b_addr [256];
  logic [NB-1:0] b_lanes [256];

  function automatic void beats(input logic [31:0] start, input int len,
                                input int size, input logic [1:0] bt);
    int unsigned nbytes, blen, aligned, wb, total, an, alg, lo, hi;
    nbytes  = 1 << size;
    blen    = len + 1;
    total   = nbytes * blen;
    aligned = (start / nbytes) * nbytes;
    wb      = (start / total) * total;
    for (int n = 0; n < blen; n++) begin
      case (bt)
        FIXED: an = start;
        WRAP: begin
          an = start + n * nbytes;
          if (an >= wb + total) an -= total;
        end
        default: an = (n == 0) ? start : aligned + n * nbytes;
      endcase
      alg  = (an / nbytes) * nbytes;
      lo   = an - (an / NB) * NB;
      hi   = alg + (nbytes - 1) - (an / NB) * NB;
      b_addr[n] = an;
      for (int i = 0; i < NB; i++) b_lanes[n][i] = (i >= lo && i <= hi);
    end
  endfunction

  // ---------------- random transaction ----------------
  task automatic pick(output logic [31:0] a, output int len, output int size,
                      output logic [1:0] bt, output bit err);
    int unsigned r, pages, page, off, total, slv;
    r    = rnd() % 100;
    err  = (r < 8);
    slv  = rnd() % 2;
    size = rnd() % 4;
    r    = rnd() % 100;
    bt   = (r < 60) ? INCR : (r < 85) ? WRAP : FIXED;
    if (bt == WRAP) begin
      int wl[4] = '{1, 3, 7, 15};
      len = wl[rnd() % 4];
    end else if (bt == INCR && (rnd() % 10) == 0) begin
      len = 255;   // max-length INCR burst
    end else begin
      len = rnd() % 16;
    end
    total = (len + 1) << size;
    pages = PART / 4096;
    page  = rnd() % pages;
    if (bt == FIXED) off = rnd() % 4096 & ~((1 << size) - 1);
    else             off = (rnd() % ((4096 - total) / (1 << size) + 1)) << size;
    if (bt != WRAP && (rnd() % 3) == 0) off += rnd() % (1 << size);   // unaligned
    if (err) a = ERR_BASE + MID * PART + page * 4096 + off;
    else     a = (slv ? S1_BASE : S0_BASE) + MID * PART + page * 4096 + off;
  endtask

  function automatic int tgt_of(input logic [31:0] a);
    if (a >= ERR_BASE) return 2;
    return (a >= S1_BASE) ? 1 : 0;
  endfunction

  // ---------------- batch state shared with channel processes ----------------
  // (Verilator 5.020 crashes on fork inside automatic tasks, so each channel
  //  is its own process, started through a request flag.)
  bit             aw_go = 0, w_go = 0, ar_go = 0, r_go = 0;
  int             wk, rk;
  logic [IDW-1:0] w_id, r_id;
  logic [31:0]    wa   [KMAX], ra   [KMAX];
  int             wlen [KMAX], rlen [KMAX], wsize [KMAX], rsize [KMAX];
  int             wnb  [KMAX];                  // W beats actually sent
  logic [1:0]     wbt  [KMAX], rbt  [KMAX];
  logic [DW-1:0]  wd   [KMAX][256];
  logic [NB-1:0]  ws   [KMAX][256];
  logic [DW-1:0]  exp_d[$];
  logic [NB-1:0]  exp_m[$];
  bit             exp_l[$], exp_e[$];

  initial forever begin : p_aw
    wait (aw_go);
    for (int t = 0; t < wk; t++) begin
      if (!perf && rnd() % 3 == 0) begin awvalid = 0; repeat (1 + rnd() % 2) cyc(); end
      awvalid = 1; awid = w_id; awaddr = wa[t]; awlen = 8'(wlen[t]);
      awsize = 3'(wsize[t]); awburst = wbt[t];
      do @(negedge clk); while (!awready);
      cyc();
    end
    awvalid = 0;
    aw_go = 0;
  end

  initial forever begin : p_w
    wait (w_go);
    for (int t = 0; t < wk; t++)
      for (int n = 0; n < wnb[t]; n++) begin
        int gap;
        gap = (!perf && rnd() % 4 == 0) ? rnd() % 3 : 0;
        if (gap > 0) begin wvalid = 0; repeat (gap) cyc(); end
        wvalid = 1; wdata = wd[t][n]; wstrb = ws[t][n]; wlast = (n == wnb[t] - 1);
        do @(negedge clk); while (!wready);
        cyc();
      end
    wvalid = 0; wlast = 0;
    w_go = 0;
  end

  initial forever begin : p_ar
    wait (ar_go);
    for (int t = 0; t < rk; t++) begin
      if (!perf && rnd() % 3 == 0) begin arvalid = 0; cyc(); end
      arvalid = 1; arid = r_id; araddr = ra[t]; arlen = 8'(rlen[t]);
      arsize = 3'(rsize[t]); arburst = rbt[t];
      do @(negedge clk); while (!arready);
      cyc();
    end
    arvalid = 0;
    ar_go = 0;
  end

  initial forever begin : p_r
    wait (r_go);
    while (exp_d.size() > 0) begin
      rready = perf || (rnd() % 4 != 0);
      @(negedge clk);
      if (rvalid && rready) begin
        logic [DW-1:0] ed;
        logic [NB-1:0] em;
        bit            el, ee;
        ed = exp_d.pop_front(); em = exp_m.pop_front();
        el = exp_l.pop_front(); ee = exp_e.pop_front();
        if (rid !== r_id) begin
          $display("[%0t] M%0d ERROR: RID %h expected %h", $time, MID, rid, r_id); errors++;
        end
        if (rlast !== el) begin
          $display("[%0t] M%0d ERROR: RLAST %0d expected %0d", $time, MID, rlast, el); errors++;
        end
        if (rresp !== (ee ? DECERR : OKAY)) begin
          $display("[%0t] M%0d ERROR: RRESP %0d", $time, MID, rresp); errors++;
        end
        if (!ee)
          for (int i = 0; i < NB; i++)
            if (em[i] && rdata[8*i +: 8] !== ed[8*i +: 8]) begin
              $display("[%0t] M%0d ERROR: RDATA lane %0d got %h expected %h (word %h)",
                       $time, MID, i, rdata[8*i +: 8], ed[8*i +: 8], ed);
              errors++;
            end
      end
      cyc();
    end
    rready = 0;
    r_go = 0;
  end

  // ---------------- write batch ----------------
  // strb_mode: -1 random, 0 full lanes, 9 all-zero.
  // extra_beats: 0 normal; <0 WLAST early by that many beats; >0 late.
  task automatic add_write(input logic [31:0] a, input int len, input int size,
                           input logic [1:0] bt, input int strb_mode,
                           input int extra_beats);
    int t = wk;
    wa[t] = a; wlen[t] = len; wsize[t] = size; wbt[t] = bt;
    wnb[t] = len + 1 + extra_beats;
    beats(a, len, size, bt);
    for (int n = 0; n < wnb[t]; n++) begin
      int unsigned mode;
      logic [NB-1:0] lm;
      lm = (n <= len) ? b_lanes[n] : b_lanes[len];
      wd[t][n] = {rnd(), rnd()};
      mode = (strb_mode >= 0) ? strb_mode : rnd() % 10;
      if (mode < 7)      ws[t][n] = lm;
      else if (mode < 9) ws[t][n] = lm & NB'(rnd());
      else               ws[t][n] = '0;
      if (ws[t][n] == '0)      c_zero_beat++;
      else if (ws[t][n] == lm) c_full_beat++;
      else                     c_part_beat++;
      if (STRAY && strb_mode < 0 && (rnd() % 16) == 0 && lm != '1) begin
        ws[t][n] = ws[t][n] | (~lm & NB'(rnd() | 1));
        c_stray++;
      end
    end
    // Reference update now: the batch completes before anything reads it,
    // and only legal lanes of beats the slave will accept are applied.
    if (tgt_of(a) != 2)
      for (int n = 0; n < wnb[t] && n <= len; n++)
        for (int i = 0; i < NB; i++)
          if (ws[t][n][i] && b_lanes[n][i])
            refm[(b_addr[n] & ~32'(NB - 1)) + i] = wd[t][n][8*i +: 8];
    c_wr++; c_burst[bt]++; c_size[size]++;
    if (a % (1 << size) != 0) c_unal++;
    if (len == 255) c_maxlen++;
    wk++;
  endtask

  task automatic run_writes();
    logic [1:0] got [KMAX];
    w_id = IDW'(rnd());
    if (wk > 1) c_pipe_wr++;
    for (int t = 1; t < wk; t++) if (tgt_of(wa[t]) != tgt_of(wa[0])) begin c_xslave_wr++; break; end
    aw_go = 1; w_go = 1;
    // B responses must come back in issue order (same ID)
    for (int t = 0; t < wk; t++) begin
      forever begin
        bready = perf || (rnd() % 4 != 0);
        @(negedge clk);
        if (bvalid && bready) begin
          logic [1:0] e;
          e = (tgt_of(wa[t]) == 2) ? DECERR : (wnb[t] != wlen[t] + 1) ? SLVERR : OKAY;
          if (bid !== w_id) begin
            $display("[%0t] M%0d ERROR: BID %h expected %h", $time, MID, bid, w_id); errors++;
          end
          if (bresp !== e) begin
            $display("[%0t] M%0d ERROR: BRESP %0d expected %0d (write %0d of %0d, addr %h)",
                     $time, MID, bresp, e, t, wk, wa[t]);
            errors++;
          end
          if (e == DECERR) c_decerr++;
          if (e == SLVERR) c_slverr++;
          cyc();
          break;
        end
        cyc();
      end
    end
    bready = 0;
    wait (!aw_go && !w_go);
    wk = 0;
  endtask

  task automatic do_writes(input int k);
    wk = 0;
    for (int t = 0; t < k; t++) begin
      logic [31:0] a; int len, size; logic [1:0] bt; bit err;
      pick(a, len, size, bt, err);
      add_write(a, len, size, bt, -1, 0);
    end
    run_writes();
  endtask

  // ---------------- read batch ----------------
  task automatic add_read(input logic [31:0] a, input int len, input int size,
                          input logic [1:0] bt);
    int t = rk;
    bit err = (tgt_of(a) == 2);
    ra[t] = a; rlen[t] = len; rsize[t] = size; rbt[t] = bt;
    beats(a, len, size, bt);
    for (int n = 0; n <= len; n++) begin
      logic [DW-1:0] w = '0;
      for (int i = 0; i < NB; i++) w[8*i +: 8] = ref_byte((b_addr[n] & ~32'(NB - 1)) + i);
      exp_d.push_back(w);
      exp_m.push_back(b_lanes[n]);
      exp_l.push_back(n == len);
      exp_e.push_back(err);
    end
    c_rd++; c_burst[bt]++; c_size[size]++;
    if (err) c_decerr++;
    if (a % (1 << size) != 0) c_unal++;
    if (len == 255) c_maxlen++;
    rk++;
  endtask

  task automatic run_reads();
    r_id = IDW'(rnd());
    if (rk > 1) c_pipe_rd++;
    for (int t = 1; t < rk; t++) if (tgt_of(ra[t]) != tgt_of(ra[0])) begin c_xslave_rd++; break; end
    ar_go = 1; r_go = 1;
    wait (!ar_go && !r_go);
    rk = 0;
  endtask

  task automatic do_reads(input int k);
    rk = 0;
    for (int t = 0; t < k; t++) begin
      logic [31:0] a; int len, size; logic [1:0] bt; bit err;
      pick(a, len, size, bt, err);
      add_read(a, len, size, bt);
    end
    run_reads();
  endtask

  task automatic rd_word(input logic [31:0] a);
    rk = 0;
    add_read(a & ~32'(NB - 1), 0, 3, INCR);
    run_reads();
  endtask

  task automatic wr_one(input logic [31:0] a, input int len, input int size,
                        input int strb_mode, input int extra);
    wk = 0;
    add_write(a, len, size, INCR, strb_mode, extra);
    run_writes();
  endtask

  // ---------------- directed byte-write tests ----------------
  task automatic directed_bytes(input logic [31:0] base);
    wr_one(base, 0, 3, 0, 0);                        // full 64-bit word
    for (int i = 0; i < NB; i++) begin               // each byte lane alone
      wr_one(base + i, 0, 0, 0, 0);
      rd_word(base);
    end
    for (int i = 0; i < NB; i += 2) begin wr_one(base + 8 + i, 0, 1, 0, 0);  rd_word(base + 8);  end
    for (int i = 0; i < NB; i += 4) begin wr_one(base + 16 + i, 0, 2, 0, 0); rd_word(base + 16); end
    wr_one(base + 32, 7, 3, -1, 0);                  // mixed strobes in a burst
    rk = 0; add_read(base + 32, 7, 3, INCR); run_reads();
    wr_one(base + 96, 3, 3, 9, 0);                   // all-zero strobes: no change
    rk = 0; add_read(base + 96, 3, 3, INCR); run_reads();
    wr_one(base + 128, 3, 3, 0, -2);                 // WLAST 2 beats early -> SLVERR
    rk = 0; add_read(base + 128, 3, 3, INCR); run_reads();
    wr_one(base + 192, 1, 3, 0, 2);                  // WLAST 2 beats late -> SLVERR, extras dropped
    rk = 0; add_read(base + 192, 3, 3, INCR); run_reads();
  endtask

  // ---------------- main ----------------
  int unsigned seed;
  int          nops;
  bit          perf = 0;
  longint      t0, t1;
  initial begin
    errors = 0; done = 0; wk = 0; rk = 0;
    awvalid = 0; wvalid = 0; bready = 0; arvalid = 0; rready = 0; wlast = 0;
    awid = 0; awaddr = 0; awlen = 0; awsize = 0; awburst = 0; wdata = 0; wstrb = 0;
    arid = 0; araddr = 0; arlen = 0; arsize = 0; arburst = 0;
    c_wr = 0; c_rd = 0; c_unal = 0; c_zero_beat = 0; c_part_beat = 0; c_full_beat = 0;
    c_stray = 0; c_decerr = 0; c_slverr = 0; c_maxlen = 0; c_pipe_rd = 0; c_pipe_wr = 0;
    c_xslave_rd = 0; c_xslave_wr = 0;
    for (int i = 0; i < 3; i++) c_burst[i] = 0;
    for (int i = 0; i < 4; i++) c_size[i] = 0;
    if ($value$plusargs("seed=%d", seed)) rs = seed * 32'd7919 + MID * 32'd104729 + 1;
    if (!$value$plusargs("nops=%d", nops)) nops = NOPS;
    for (int i = 0; i < 8; i++) void'(rnd());
    @(posedge rst_n);
    repeat (5) @(posedge clk);
    #1;

    perf = $test$plusargs("perf");
    if (perf) begin
      // Throughput: 64 x 16-beat 64-bit INCR bursts per pattern, no backpressure.
      if (MID == 0) begin
        int pt;
        logic [31:0] base;
        if (!$value$plusargs("perf_slv=%d", pt)) pt = 0;
        base = (pt ? S1_BASE : S0_BASE) + 32'h1000;
        t0 = $time;
        for (int i = 0; i < 16; i++) begin
          wk = 0;
          for (int j = 0; j < 4; j++) add_write(base + (i * 4 + j) * 128, 15, 3, INCR, 0, 0);
          run_writes();
        end
        t1 = $time;
        $display("PERF write: %0d beats in %0d cycles = %0.2f beats/cycle",
                 64 * 16, (t1 - t0) / 10, real'(64 * 16) / ((t1 - t0) / 10));
        t0 = $time;
        for (int i = 0; i < 16; i++) begin
          rk = 0;
          for (int j = 0; j < 4; j++) add_read(base + (i * 4 + j) * 128, 15, 3, INCR);
          run_reads();
        end
        t1 = $time;
        $display("PERF read:  %0d beats in %0d cycles = %0.2f beats/cycle",
                 64 * 16, (t1 - t0) / 10, real'(64 * 16) / ((t1 - t0) / 10));
        if (errors) $display("PERF data errors: %0d", errors);
      end
      done = 1;
    end else begin
    directed_bytes(S0_BASE + MID * PART + 32'h100);
    directed_bytes(S1_BASE + MID * PART + 32'h100);

    for (int op = 0; op < nops; op++) begin
      if (rnd() % 2 == 0) do_writes(1 + rnd() % KMAX);
      else                do_reads (1 + rnd() % KMAX);
    end
    repeat (10) cyc();
    $display("M%0d: %0d write bursts, %0d read bursts, errors=%0d", MID, c_wr, c_rd, errors);
    $display("M%0d:   burst FIXED/INCR/WRAP = %0d/%0d/%0d, size 1/2/4/8B = %0d/%0d/%0d/%0d",
             MID, c_burst[0], c_burst[1], c_burst[2], c_size[0], c_size[1], c_size[2], c_size[3]);
    $display("M%0d:   unaligned=%0d len256=%0d DECERR=%0d SLVERR=%0d",
             MID, c_unal, c_maxlen, c_decerr, c_slverr);
    $display("M%0d:   pipelined batches wr/rd=%0d/%0d, cross-slave batches wr/rd=%0d/%0d",
             MID, c_pipe_wr, c_pipe_rd, c_xslave_wr, c_xslave_rd);
    $display("M%0d:   W beats full=%0d partial=%0d zero-strobe=%0d stray-strobe=%0d",
             MID, c_full_beat, c_part_beat, c_zero_beat, c_stray);
    done = 1;
    end
  end
endmodule
