// FEAT-046 testbench: 2 masters -> axim_xbar -> 2 SRAM controllers + DECERR.
//   Slave 0 @ 0x0000_0000 (1 MB): pipelined SRAM  (PL0, WL0)
//   Slave 1 @ 0x0010_0000 (1 MB): second SRAM      (PL1, WL1)
//   Anything else                : internal DECERR slave
module axim_xbar_tb #(
  parameter int          PL0  = 2,
  parameter int          WL0  = 0,
  parameter int          PL1  = 1,
  parameter int          WL1  = 2,
  parameter int          NOPS = 300,
  parameter int unsigned SEED = 1
);
  localparam int NM = 2, NS = 2, IDW = 4, AW = 32, DW = 64, NB = 8;
  localparam int MW = 1, SIDW = IDW + MW, SAW = 17;

  logic clk = 0, rst_n = 0;
  always #5 clk = ~clk;   // 10 ns period, timescale 1ns
  initial begin repeat (4) @(posedge clk); rst_n = 1; end

  // master side
  logic [NM-1:0]            s_awvalid, s_awready, s_wvalid, s_wready, s_wlast, s_bvalid, s_bready;
  logic [NM-1:0]            s_arvalid, s_arready, s_rvalid, s_rready, s_rlast;
  logic [NM-1:0][IDW-1:0]   s_awid, s_bid, s_arid, s_rid;
  logic [NM-1:0][AW-1:0]    s_awaddr, s_araddr;
  logic [NM-1:0][7:0]       s_awlen, s_arlen;
  logic [NM-1:0][2:0]       s_awsize, s_arsize;
  logic [NM-1:0][1:0]       s_awburst, s_arburst, s_bresp, s_rresp;
  logic [NM-1:0][DW-1:0]    s_wdata, s_rdata;
  logic [NM-1:0][NB-1:0]    s_wstrb;
  // slave side
  logic [NS-1:0]            m_awvalid, m_awready, m_wvalid, m_wready, m_wlast, m_bvalid, m_bready;
  logic [NS-1:0]            m_arvalid, m_arready, m_rvalid, m_rready, m_rlast, m_awlock, m_arlock;
  logic [NS-1:0][SIDW-1:0]  m_awid, m_bid, m_arid, m_rid;
  logic [NS-1:0][AW-1:0]    m_awaddr, m_araddr;
  logic [NS-1:0][7:0]       m_awlen, m_arlen;
  logic [NS-1:0][2:0]       m_awsize, m_arsize, m_awprot, m_arprot;
  logic [NS-1:0][1:0]       m_awburst, m_arburst, m_bresp, m_rresp;
  logic [NS-1:0][DW-1:0]    m_wdata, m_rdata;
  logic [NS-1:0][NB-1:0]    m_wstrb;

  logic [NM-1:0] done;
  int            m_err [NM];

  for (genvar m = 0; m < NM; m++) begin : g_m
    axim_xbar_tb_master #(.MID(m), .IDW(IDW), .NOPS(NOPS), .SEED(SEED * 7919 + m * 104729 + 1)) u_bfm (
      .clk, .rst_n,
      .awvalid(s_awvalid[m]), .awready(s_awready[m]), .awid(s_awid[m]), .awaddr(s_awaddr[m]),
      .awlen(s_awlen[m]), .awsize(s_awsize[m]), .awburst(s_awburst[m]),
      .wvalid(s_wvalid[m]), .wready(s_wready[m]), .wdata(s_wdata[m]), .wstrb(s_wstrb[m]), .wlast(s_wlast[m]),
      .bvalid(s_bvalid[m]), .bready(s_bready[m]), .bid(s_bid[m]), .bresp(s_bresp[m]),
      .arvalid(s_arvalid[m]), .arready(s_arready[m]), .arid(s_arid[m]), .araddr(s_araddr[m]),
      .arlen(s_arlen[m]), .arsize(s_arsize[m]), .arburst(s_arburst[m]),
      .rvalid(s_rvalid[m]), .rready(s_rready[m]), .rid(s_rid[m]), .rdata(s_rdata[m]),
      .rresp(s_rresp[m]), .rlast(s_rlast[m]),
      .done(done[m]), .errors(m_err[m])
    );
  end

  axim_xbar #(
    .NM(NM), .NS(NS), .IDW(IDW), .AW(AW), .DW(DW), .MAXO(4),
    .BASE({32'h0010_0000, 32'h0000_0000}),
    .MASK({32'hFFF0_0000, 32'hFFF0_0000})
  ) u_xbar (
    .clk, .rst_n,
    .s_awvalid, .s_awready, .s_awid, .s_awaddr, .s_awlen, .s_awsize, .s_awburst,
    .s_awlock('0), .s_awprot('0),
    .s_wvalid, .s_wready, .s_wdata, .s_wstrb, .s_wlast,
    .s_bvalid, .s_bready, .s_bid, .s_bresp,
    .s_arvalid, .s_arready, .s_arid, .s_araddr, .s_arlen, .s_arsize, .s_arburst,
    .s_arlock('0), .s_arprot('0),
    .s_rvalid, .s_rready, .s_rid, .s_rdata, .s_rresp, .s_rlast,
    .m_awvalid, .m_awready, .m_awid, .m_awaddr, .m_awlen, .m_awsize, .m_awburst,
    .m_awlock, .m_awprot,
    .m_wvalid, .m_wready, .m_wdata, .m_wstrb, .m_wlast,
    .m_bvalid, .m_bready, .m_bid, .m_bresp,
    .m_arvalid, .m_arready, .m_arid, .m_araddr, .m_arlen, .m_arsize, .m_arburst,
    .m_arlock, .m_arprot,
    .m_rvalid, .m_rready, .m_rid, .m_rdata, .m_rresp, .m_rlast
  );

  // SRAM pins
  logic             ce_n [NS], we_n [NS], oe [NS];
  logic [NB-1:0]    bw_n [NS];
  logic [SAW-1:0]   sa   [NS];
  logic [DW-1:0]    dqo  [NS], dqi [NS];
  int               s_err[NS], s_wr[NS], s_rd[NS], s_part[NS];

  localparam int PLV [NS] = '{PL0, PL1};
  localparam int WLV [NS] = '{WL0, WL1};

  typedef struct packed {
    logic [SIDW-1:0] id; logic [AW-1:0] addr; logic [7:0] len;
    logic [2:0] size; logic [1:0] burst; logic lock; logic [2:0] prot;
  } aw_t;

  for (genvar s = 0; s < NS; s++) begin : g_s
    // Slave 1 gets a 4-deep AW queue (accepts AWs ahead of W); slave 0 none.
    logic c_awvalid, c_awready;
    aw_t  x_aw, c_aw;
    assign x_aw = '{m_awid[s], m_awaddr[s], m_awlen[s], m_awsize[s], m_awburst[s], m_awlock[s], m_awprot[s]};
    if (s == 1) begin : g_buf
      axim_xbar_tb_awq #(.W($bits(aw_t)), .D(4)) u_awq (.clk, .rst_n,
        .in_valid(m_awvalid[s]), .in_ready(m_awready[s]), .in_data(x_aw),
        .out_valid(c_awvalid), .out_ready(c_awready), .out_data(c_aw));
    end else begin : g_nobuf
      assign c_awvalid    = m_awvalid[s];
      assign m_awready[s] = c_awready;
      assign c_aw         = x_aw;
    end
    axim_sync_sram #(.IDW(SIDW), .AW(AW), .DW(DW), .SAW(SAW), .PL(PLV[s]), .WL(WLV[s]), .RFD(PLV[s] + 4)) u_ctrl (
      .clk, .rst_n,
      .s_awvalid(c_awvalid), .s_awready(c_awready), .s_awid(c_aw.id), .s_awaddr(c_aw.addr),
      .s_awlen(c_aw.len), .s_awsize(c_aw.size), .s_awburst(c_aw.burst),
      .s_awlock(c_aw.lock), .s_awprot(c_aw.prot),
      .s_wvalid(m_wvalid[s]), .s_wready(m_wready[s]), .s_wdata(m_wdata[s]), .s_wstrb(m_wstrb[s]),
      .s_wlast(m_wlast[s]),
      .s_bvalid(m_bvalid[s]), .s_bready(m_bready[s]), .s_bid(m_bid[s]), .s_bresp(m_bresp[s]),
      .s_arvalid(m_arvalid[s]), .s_arready(m_arready[s]), .s_arid(m_arid[s]), .s_araddr(m_araddr[s]),
      .s_arlen(m_arlen[s]), .s_arsize(m_arsize[s]), .s_arburst(m_arburst[s]),
      .s_arlock(m_arlock[s]), .s_arprot(m_arprot[s]),
      .s_rvalid(m_rvalid[s]), .s_rready(m_rready[s]), .s_rid(m_rid[s]), .s_rdata(m_rdata[s]),
      .s_rresp(m_rresp[s]), .s_rlast(m_rlast[s]),
      .sram_ce_n(ce_n[s]), .sram_we_n(we_n[s]), .sram_bw_n(bw_n[s]), .sram_addr(sa[s]),
      .sram_dq_o(dqo[s]), .sram_dq_oe(oe[s]), .sram_dq_i(dqi[s])
    );
    axim_xbar_tb_sram #(.DW(DW), .SAW(SAW), .PL(PLV[s]), .WL(WLV[s]), .SLV(s)) u_sram (
      .clk, .rst_n, .ce_n(ce_n[s]), .we_n(we_n[s]), .bw_n(bw_n[s]), .addr(sa[s]),
      .dq_ctrl(dqo[s]), .dq_ctrl_oe(oe[s]), .dq_sram(dqi[s]),
      .errors(s_err[s]), .n_wr(s_wr[s]), .n_rd(s_rd[s]), .n_partial(s_part[s])
    );
  end

  // ---------------- protocol stability checks on every channel ----------------
  int c_err [2*NM*5];
  for (genvar m = 0; m < NM; m++) begin : g_cm
    axim_xbar_tb_stab #(.W(IDW+AW+13), .NAME("M.AW")) u_aw (.clk, .rst_n, .valid(s_awvalid[m]), .ready(s_awready[m]),
      .payload({s_awid[m], s_awaddr[m], s_awlen[m], s_awsize[m], s_awburst[m]}), .errors(c_err[m*5+0]));
    axim_xbar_tb_stab #(.W(DW+NB+1), .NAME("M.W")) u_w (.clk, .rst_n, .valid(s_wvalid[m]), .ready(s_wready[m]),
      .payload({s_wdata[m], s_wstrb[m], s_wlast[m]}), .errors(c_err[m*5+1]));
    axim_xbar_tb_stab #(.W(IDW+2), .NAME("XBAR.B")) u_b (.clk, .rst_n, .valid(s_bvalid[m]), .ready(s_bready[m]),
      .payload({s_bid[m], s_bresp[m]}), .errors(c_err[m*5+2]));
    axim_xbar_tb_stab #(.W(IDW+AW+13), .NAME("M.AR")) u_ar (.clk, .rst_n, .valid(s_arvalid[m]), .ready(s_arready[m]),
      .payload({s_arid[m], s_araddr[m], s_arlen[m], s_arsize[m], s_arburst[m]}), .errors(c_err[m*5+3]));
    axim_xbar_tb_stab #(.W(IDW+DW+3), .NAME("XBAR.R")) u_r (.clk, .rst_n, .valid(s_rvalid[m]), .ready(s_rready[m]),
      .payload({s_rid[m], s_rdata[m], s_rresp[m], s_rlast[m]}), .errors(c_err[m*5+4]));
  end
  for (genvar s = 0; s < NS; s++) begin : g_cs
    axim_xbar_tb_stab #(.W(SIDW+AW+13), .NAME("XBAR.AW")) u_aw (.clk, .rst_n, .valid(m_awvalid[s]), .ready(m_awready[s]),
      .payload({m_awid[s], m_awaddr[s], m_awlen[s], m_awsize[s], m_awburst[s]}), .errors(c_err[NM*5+s*5+0]));
    axim_xbar_tb_stab #(.W(DW+NB+1), .NAME("XBAR.W")) u_w (.clk, .rst_n, .valid(m_wvalid[s]), .ready(m_wready[s]),
      .payload({m_wdata[s], m_wstrb[s], m_wlast[s]}), .errors(c_err[NM*5+s*5+1]));
    axim_xbar_tb_stab #(.W(SIDW+2), .NAME("SRAM.B")) u_b (.clk, .rst_n, .valid(m_bvalid[s]), .ready(m_bready[s]),
      .payload({m_bid[s], m_bresp[s]}), .errors(c_err[NM*5+s*5+2]));
    axim_xbar_tb_stab #(.W(SIDW+AW+13), .NAME("XBAR.AR")) u_ar (.clk, .rst_n, .valid(m_arvalid[s]), .ready(m_arready[s]),
      .payload({m_arid[s], m_araddr[s], m_arlen[s], m_arsize[s], m_arburst[s]}), .errors(c_err[NM*5+s*5+3]));
    axim_xbar_tb_stab #(.W(SIDW+DW+3), .NAME("SRAM.R")) u_r (.clk, .rst_n, .valid(m_rvalid[s]), .ready(m_rready[s]),
      .payload({m_rid[s], m_rdata[s], m_rresp[s], m_rlast[s]}), .errors(c_err[NM*5+s*5+4]));
  end

  // ---------------- end of test ----------------
  longint cyc = 0;
  always @(posedge clk) cyc <= cyc + 1;

  initial begin
    int tot;
    wait (&done);
    repeat (20) @(posedge clk);
    tot = 0;
    for (int m = 0; m < NM; m++) tot += m_err[m];
    for (int s = 0; s < NS; s++) begin
      tot += s_err[s];
      $display("SRAM%0d (PL=%0d WL=%0d): %0d write cycles (%0d partial-byte), %0d read cycles, errors=%0d",
               s, PLV[s], WLV[s], s_wr[s], s_part[s], s_rd[s], s_err[s]);
    end
    for (int i = 0; i < 2*NM*5; i++) tot += c_err[i];
    $display("cycles=%0d", cyc);
    if (tot == 0) $display("*** TEST PASSED ***");
    else          $display("*** TEST FAILED: %0d errors ***", tot);
    $finish;
  end

  initial begin
    repeat (4_000_000) @(posedge clk);
    $display("*** TEST FAILED: timeout (hang) ***");
    $finish;
  end
endmodule
