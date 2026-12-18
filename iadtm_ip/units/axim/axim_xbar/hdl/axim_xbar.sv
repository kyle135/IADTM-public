// FEAT-046: AXI4 N-master x M-slave crossbar.
//
// - Address decode per slave: hit when (addr & MASK[s]) == BASE[s]; lowest
//   index wins on overlap; no hit routes to an internal DECERR slave.
// - Per-slave round-robin arbitration on AW and AR, with grant lock so VALID
//   and payload stay stable until the handshake.
// - Slave-side ID = {master index, master ID}; B and R are routed back on the
//   upper ID bits.
// - Ordering: a master may have up to MAXO outstanding writes (and MAXO reads)
//   but all to ONE slave at a time. A new AW/AR to a different slave waits
//   until earlier responses for that channel have returned. This keeps
//   same-ID responses in order without per-ID tracking and makes B/R routing
//   conflict-free.
// - Write data: W is routed in AW order. Each master keeps a FIFO of AW
//   targets; each slave keeps a FIFO of granted masters. A W beat passes only
//   when both heads agree, so W bursts are never interleaved at a slave.
//   W arriving before its AW is held (legal: masters may not wait on WREADY).
module axim_xbar #(
  parameter int NM   = 2,
  parameter int NS   = 2,
  parameter int IDW  = 4,
  parameter int AW   = 32,
  parameter int DW   = 64,
  parameter int MAXO = 4,
  parameter logic [NS*AW-1:0] BASE = '0,
  parameter logic [NS*AW-1:0] MASK = '0,
  // derived (do not override)
  parameter int NB   = DW / 8,
  parameter int MW   = (NM > 1) ? $clog2(NM) : 1,
  parameter int SIDW = IDW + MW
) (
  input  logic                     clk,
  input  logic                     rst_n,

  // ---------------- master-facing ports (xbar is the slave) --------------
  input  logic [NM-1:0]            s_awvalid,
  output logic [NM-1:0]            s_awready,
  input  logic [NM-1:0][IDW-1:0]   s_awid,
  input  logic [NM-1:0][AW-1:0]    s_awaddr,
  input  logic [NM-1:0][7:0]       s_awlen,
  input  logic [NM-1:0][2:0]       s_awsize,
  input  logic [NM-1:0][1:0]       s_awburst,
  input  logic [NM-1:0]            s_awlock,
  input  logic [NM-1:0][2:0]       s_awprot,

  input  logic [NM-1:0]            s_wvalid,
  output logic [NM-1:0]            s_wready,
  input  logic [NM-1:0][DW-1:0]    s_wdata,
  input  logic [NM-1:0][NB-1:0]    s_wstrb,
  input  logic [NM-1:0]            s_wlast,

  output logic [NM-1:0]            s_bvalid,
  input  logic [NM-1:0]            s_bready,
  output logic [NM-1:0][IDW-1:0]   s_bid,
  output logic [NM-1:0][1:0]       s_bresp,

  input  logic [NM-1:0]            s_arvalid,
  output logic [NM-1:0]            s_arready,
  input  logic [NM-1:0][IDW-1:0]   s_arid,
  input  logic [NM-1:0][AW-1:0]    s_araddr,
  input  logic [NM-1:0][7:0]       s_arlen,
  input  logic [NM-1:0][2:0]       s_arsize,
  input  logic [NM-1:0][1:0]       s_arburst,
  input  logic [NM-1:0]            s_arlock,
  input  logic [NM-1:0][2:0]       s_arprot,

  output logic [NM-1:0]            s_rvalid,
  input  logic [NM-1:0]            s_rready,
  output logic [NM-1:0][IDW-1:0]   s_rid,
  output logic [NM-1:0][DW-1:0]    s_rdata,
  output logic [NM-1:0][1:0]       s_rresp,
  output logic [NM-1:0]            s_rlast,

  // ---------------- slave-facing ports (xbar is the master) --------------
  output logic [NS-1:0]            m_awvalid,
  input  logic [NS-1:0]            m_awready,
  output logic [NS-1:0][SIDW-1:0]  m_awid,
  output logic [NS-1:0][AW-1:0]    m_awaddr,
  output logic [NS-1:0][7:0]       m_awlen,
  output logic [NS-1:0][2:0]       m_awsize,
  output logic [NS-1:0][1:0]       m_awburst,
  output logic [NS-1:0]            m_awlock,
  output logic [NS-1:0][2:0]       m_awprot,

  output logic [NS-1:0]            m_wvalid,
  input  logic [NS-1:0]            m_wready,
  output logic [NS-1:0][DW-1:0]    m_wdata,
  output logic [NS-1:0][NB-1:0]    m_wstrb,
  output logic [NS-1:0]            m_wlast,

  input  logic [NS-1:0]            m_bvalid,
  output logic [NS-1:0]            m_bready,
  input  logic [NS-1:0][SIDW-1:0]  m_bid,
  input  logic [NS-1:0][1:0]       m_bresp,

  output logic [NS-1:0]            m_arvalid,
  input  logic [NS-1:0]            m_arready,
  output logic [NS-1:0][SIDW-1:0]  m_arid,
  output logic [NS-1:0][AW-1:0]    m_araddr,
  output logic [NS-1:0][7:0]       m_arlen,
  output logic [NS-1:0][2:0]       m_arsize,
  output logic [NS-1:0][1:0]       m_arburst,
  output logic [NS-1:0]            m_arlock,
  output logic [NS-1:0][2:0]       m_arprot,

  input  logic [NS-1:0]            m_rvalid,
  output logic [NS-1:0]            m_rready,
  input  logic [NS-1:0][SIDW-1:0]  m_rid,
  input  logic [NS-1:0][DW-1:0]    m_rdata,
  input  logic [NS-1:0][1:0]       m_rresp,
  input  logic [NS-1:0]            m_rlast
);
  localparam int NSE = NS + 1;               // + internal DECERR slave
  localparam int TW  = $clog2(NSE);
  localparam int CW  = $clog2(MAXO + 1);
  localparam int WOD = NM * MAXO;            // slave-side W order depth
  localparam int WOC = $clog2(WOD + 1);
  localparam int TFC = $clog2(MAXO + 1);

  // ------------------------------------------------------------------------
  // Address decode
  // ------------------------------------------------------------------------
  function automatic logic [TW-1:0] decode(input logic [AW-1:0] a);
    logic [TW-1:0] t;
    t = TW'(NS);
    for (int s = NS - 1; s >= 0; s--)
      if ((a & MASK[s*AW +: AW]) == BASE[s*AW +: AW]) t = TW'(s);
    return t;
  endfunction

  // ------------------------------------------------------------------------
  // Internal slave-side bus (index NS = DECERR slave)
  // ------------------------------------------------------------------------
  logic             x_awvalid [NSE];
  logic             x_awready [NSE];
  logic [SIDW-1:0]  x_awid    [NSE];
  logic             x_wvalid  [NSE];
  logic             x_wready  [NSE];
  logic             x_wlast   [NSE];
  logic             x_bvalid  [NSE];
  logic             x_bready  [NSE];
  logic [SIDW-1:0]  x_bid     [NSE];
  logic [1:0]       x_bresp   [NSE];
  logic             x_arvalid [NSE];
  logic             x_arready [NSE];
  logic [SIDW-1:0]  x_arid    [NSE];
  logic             x_rvalid  [NSE];
  logic             x_rready  [NSE];
  logic [SIDW-1:0]  x_rid     [NSE];
  logic [DW-1:0]    x_rdata   [NSE];
  logic [1:0]       x_rresp   [NSE];
  logic             x_rlast   [NSE];

  // arbiter outputs / W-order FIFO per slave
  logic             aw_any [NSE], ar_any [NSE];
  logic [MW-1:0]    aw_gi  [NSE], ar_gi  [NSE];
  logic [NM-1:0]    aw_req [NSE], ar_req [NSE];
  logic             aw_hs_s[NSE], ar_hs_s[NSE];
  logic             wo_push[NSE], wo_pop [NSE], wo_empty[NSE], wo_full[NSE];
  logic [MW-1:0]    wo_head[NSE];
  /* verilator lint_off UNUSEDSIGNAL */
  logic [WOC-1:0]   wo_cnt [NSE];
  /* verilator lint_on UNUSEDSIGNAL */
  logic             w_route[NSE];
  logic [MW-1:0]    w_sel  [NSE];   // master whose W beats slave s takes now

  // master-side state
  logic [TW-1:0]    aw_tgt [NM], ar_tgt [NM];
  logic [CW-1:0]    wr_cnt [NM], rd_cnt [NM];
  logic [TW-1:0]    wr_cur [NM], rd_cur [NM];
  logic             wt_push[NM], wt_pop [NM], wt_empty[NM], wt_full[NM];
  logic [TW-1:0]    wt_head[NM];
  /* verilator lint_off UNUSEDSIGNAL */
  logic [TFC-1:0]   wt_cnt [NM];
  /* verilator lint_on UNUSEDSIGNAL */
  logic             aw_hs_m[NM], ar_hs_m[NM], b_hs_m[NM], rl_hs_m[NM];
  logic [TW-1:0]    b_pick [NM], r_pick [NM];

  // ------------------------------------------------------------------------
  // Master side: decode, single-target rule, requests
  // ------------------------------------------------------------------------
  always_comb begin
    for (int s = 0; s < NSE; s++) begin
      aw_req[s] = '0;
      ar_req[s] = '0;
    end
    for (int m = 0; m < NM; m++) begin
      logic aw_stall, ar_stall;
      aw_tgt[m] = decode(s_awaddr[m]);
      ar_tgt[m] = decode(s_araddr[m]);
      aw_stall  = (wr_cnt[m] != '0 && aw_tgt[m] != wr_cur[m]) ||
                  (wr_cnt[m] == CW'(MAXO)) || wt_full[m];
      ar_stall  = (rd_cnt[m] != '0 && ar_tgt[m] != rd_cur[m]) ||
                  (rd_cnt[m] == CW'(MAXO));
      for (int s = 0; s < NSE; s++) begin
        aw_req[s][m] = s_awvalid[m] && !aw_stall && (aw_tgt[m] == TW'(s));
        ar_req[s][m] = s_arvalid[m] && !ar_stall && (ar_tgt[m] == TW'(s));
      end
    end
  end

  // ------------------------------------------------------------------------
  // Slave side: arbiters and W-order FIFOs
  // ------------------------------------------------------------------------
  for (genvar s = 0; s < NSE; s++) begin : g_slv
    axim_xbar_arb #(.N(NM)) u_aw_arb (
      .clk, .rst_n, .req(aw_req[s]), .hs(aw_hs_s[s]),
      .any(aw_any[s]), .gnt_idx(aw_gi[s])
    );
    axim_xbar_arb #(.N(NM)) u_ar_arb (
      .clk, .rst_n, .req(ar_req[s]), .hs(ar_hs_s[s]),
      .any(ar_any[s]), .gnt_idx(ar_gi[s])
    );
    axim_xbar_fifo #(.W(MW), .D(WOD)) u_word (
      .clk, .rst_n,
      .push(wo_push[s]), .din(aw_gi[s]),
      .pop(wo_pop[s]),   .dout(wo_head[s]),
      .empty(wo_empty[s]), .full(wo_full[s]), .count(wo_cnt[s])
    );
  end

  for (genvar m = 0; m < NM; m++) begin : g_mst
    axim_xbar_fifo #(.W(TW), .D(MAXO)) u_wtgt (
      .clk, .rst_n,
      .push(wt_push[m]), .din(aw_tgt[m]),
      .pop(wt_pop[m]),   .dout(wt_head[m]),
      .empty(wt_empty[m]), .full(wt_full[m]), .count(wt_cnt[m])
    );
  end

  // AW / AR / W muxing toward slaves
  always_comb begin
    for (int s = 0; s < NSE; s++) begin
      x_awvalid[s] = aw_any[s] && !wo_full[s];
      x_awid[s]    = {aw_gi[s], s_awid[aw_gi[s]]};
      aw_hs_s[s]   = x_awvalid[s] && x_awready[s];
      wo_push[s]   = aw_hs_s[s];

      x_arvalid[s] = ar_any[s];
      x_arid[s]    = {ar_gi[s], s_arid[ar_gi[s]]};
      ar_hs_s[s]   = x_arvalid[s] && x_arready[s];

      w_sel[s]     = wo_head[s];   // strictly AW order
      w_route[s]   = !wo_empty[s] && !wt_empty[w_sel[s]] &&
                     (wt_head[w_sel[s]] == TW'(s));
      x_wvalid[s]  = w_route[s] && s_wvalid[w_sel[s]];
      x_wlast[s]   = s_wlast[w_sel[s]];
      wo_pop[s]    = x_wvalid[s] && x_wready[s] && x_wlast[s];
    end
  end

  // Payload to real slaves (shared fields come straight from the granted master)
  always_comb begin
    for (int s = 0; s < NS; s++) begin
      m_awvalid[s] = x_awvalid[s];
      m_awid[s]    = x_awid[s];
      m_awaddr[s]  = s_awaddr [aw_gi[s]];
      m_awlen[s]   = s_awlen  [aw_gi[s]];
      m_awsize[s]  = s_awsize [aw_gi[s]];
      m_awburst[s] = s_awburst[aw_gi[s]];
      m_awlock[s]  = s_awlock [aw_gi[s]];
      m_awprot[s]  = s_awprot [aw_gi[s]];
      x_awready[s] = m_awready[s];

      m_wvalid[s]  = x_wvalid[s];
      m_wdata[s]   = s_wdata[w_sel[s]];
      m_wstrb[s]   = s_wstrb[w_sel[s]];
      m_wlast[s]   = x_wlast[s];
      x_wready[s]  = m_wready[s];

      x_bvalid[s]  = m_bvalid[s];
      x_bid[s]     = m_bid[s];
      x_bresp[s]   = m_bresp[s];
      m_bready[s]  = x_bready[s];

      m_arvalid[s] = x_arvalid[s];
      m_arid[s]    = x_arid[s];
      m_araddr[s]  = s_araddr [ar_gi[s]];
      m_arlen[s]   = s_arlen  [ar_gi[s]];
      m_arsize[s]  = s_arsize [ar_gi[s]];
      m_arburst[s] = s_arburst[ar_gi[s]];
      m_arlock[s]  = s_arlock [ar_gi[s]];
      m_arprot[s]  = s_arprot [ar_gi[s]];
      x_arready[s] = m_arready[s];

      x_rvalid[s]  = m_rvalid[s];
      x_rid[s]     = m_rid[s];
      x_rdata[s]   = m_rdata[s];
      x_rresp[s]   = m_rresp[s];
      x_rlast[s]   = m_rlast[s];
      m_rready[s]  = x_rready[s];
    end
  end

  // Internal DECERR slave on index NS
  axim_xbar_decerr #(.IDW(SIDW), .DW(DW)) u_err (
    .clk, .rst_n,
    .awvalid(x_awvalid[NS]), .awready(x_awready[NS]), .awid(x_awid[NS]),
    .wvalid (x_wvalid[NS]),  .wready (x_wready[NS]),  .wlast(x_wlast[NS]),
    .bvalid (x_bvalid[NS]),  .bready (x_bready[NS]),  .bid(x_bid[NS]), .bresp(x_bresp[NS]),
    .arvalid(x_arvalid[NS]), .arready(x_arready[NS]), .arid(x_arid[NS]),
    .arlen  (s_arlen[ar_gi[NS]]),
    .rvalid (x_rvalid[NS]),  .rready (x_rready[NS]),  .rid(x_rid[NS]),
    .rdata  (x_rdata[NS]),   .rresp  (x_rresp[NS]),   .rlast(x_rlast[NS])
  );

  // ------------------------------------------------------------------------
  // Back toward masters: AW/AR/W ready, B and R routing
  // ------------------------------------------------------------------------
  always_comb begin
    for (int s = 0; s < NSE; s++) begin
      x_bready[s] = 1'b0;
      x_rready[s] = 1'b0;
    end
    for (int m = 0; m < NM; m++) begin
      logic b_any, r_any;
      s_awready[m] = 1'b0;
      s_arready[m] = 1'b0;
      s_wready[m]  = 1'b0;
      for (int s = 0; s < NSE; s++) begin
        if (aw_hs_s[s] && aw_gi[s] == MW'(m)) s_awready[m] = 1'b1;
        if (ar_hs_s[s] && ar_gi[s] == MW'(m)) s_arready[m] = 1'b1;
        if (w_route[s] && w_sel[s] == MW'(m) && x_wready[s]) s_wready[m] = 1'b1;
      end

      // B: with the single-target rule only one slave can hold B for master
      // m, so a fixed-priority pick is starvation-free.
      b_any     = 1'b0;
      b_pick[m] = '0;
      r_any     = 1'b0;
      r_pick[m] = '0;
      for (int s = NSE - 1; s >= 0; s--) begin
        if (x_bvalid[s] && x_bid[s][SIDW-1 -: MW] == MW'(m)) begin
          b_any = 1'b1; b_pick[m] = TW'(s);
        end
        if (x_rvalid[s] && x_rid[s][SIDW-1 -: MW] == MW'(m)) begin
          r_any = 1'b1; r_pick[m] = TW'(s);
        end
      end
      s_bvalid[m] = b_any;
      s_bid[m]    = x_bid[b_pick[m]][IDW-1:0];
      s_bresp[m]  = x_bresp[b_pick[m]];
      if (b_any) x_bready[b_pick[m]] = s_bready[m];

      s_rvalid[m] = r_any;
      s_rid[m]    = x_rid[r_pick[m]][IDW-1:0];
      s_rdata[m]  = x_rdata[r_pick[m]];
      s_rresp[m]  = x_rresp[r_pick[m]];
      s_rlast[m]  = x_rlast[r_pick[m]];
      if (r_any) x_rready[r_pick[m]] = s_rready[m];

      aw_hs_m[m] = s_awvalid[m] && s_awready[m];
      ar_hs_m[m] = s_arvalid[m] && s_arready[m];
      b_hs_m[m]  = s_bvalid[m] && s_bready[m];
      rl_hs_m[m] = s_rvalid[m] && s_rready[m] && s_rlast[m];
      wt_push[m] = aw_hs_m[m];
      wt_pop[m]  = s_wvalid[m] && s_wready[m] && s_wlast[m];
    end
  end

  // ------------------------------------------------------------------------
  // Outstanding counters
  // ------------------------------------------------------------------------
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      for (int m = 0; m < NM; m++) begin
        wr_cnt[m] <= '0; wr_cur[m] <= '0;
        rd_cnt[m] <= '0; rd_cur[m] <= '0;
      end
    end else begin
      for (int m = 0; m < NM; m++) begin
        wr_cnt[m] <= wr_cnt[m] + CW'(aw_hs_m[m]) - CW'(b_hs_m[m]);
        rd_cnt[m] <= rd_cnt[m] + CW'(ar_hs_m[m]) - CW'(rl_hs_m[m]);
        if (aw_hs_m[m]) wr_cur[m] <= aw_tgt[m];
        if (ar_hs_m[m]) rd_cur[m] <= ar_tgt[m];
      end
    end
  end
endmodule
