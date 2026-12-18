// FEAT-046: AXI4 slave to external synchronous SRAM with byte-write enables.
//
// Byte writes
//   - Each W beat drives SRAM BW_n = ~(WSTRB & lane_mask). lane_mask is the
//     set of byte lanes legal for that beat's address and AxSIZE (AXI A3.4),
//     so stray strobes outside the transfer container never write the SRAM.
//   - A beat whose effective strobe is all-zero is accepted on AXI but issues
//     no SRAM cycle (CE_n stays high), so the array is never touched.
//   - Narrow and unaligned transfers need no read-modify-write: only the
//     selected lanes' BW_n go low.
//
// SRAM timing (all SRAM outputs come straight from flops)
//   - Address/control/BW_n are driven for one cycle per access (cycle C0).
//   - PL: read pipeline latency of the part (1 = flow-through, 2 = pipelined).
//     Read data is valid on DQ in cycle C(PL) and captured at its end.
//   - WL: write-data latency (0 = data with address, 2 = late-write/NoBL).
//     DQ is driven with OE in cycle C(WL). BW_n is presented with the address.
//   - Direction change waits until the opposite pipeline is empty, which
//     leaves at least one idle bus cycle (turnaround) between SRAM-driven and
//     controller-driven DQ.
//
// Responses: OKAY normally; BRESP=SLVERR if WLAST does not land on beat
// AWLEN+1 (extra beats after the last are dropped, not written). Exclusive
// accesses get OKAY, which AXI defines as "exclusive not supported/failed".
module axim_sync_sram #(
  parameter int IDW = 5,
  parameter int AW  = 32,
  parameter int DW  = 64,
  parameter int SAW = 17,    // SRAM word-address width
  parameter int PL  = 2,     // read latency, >= 1
  parameter int WL  = 0,     // write-data latency, >= 0
  parameter int RFD = 8,     // read-return FIFO depth, >= PL + 2 for full rate
  // derived (do not override)
  parameter int NB  = DW / 8
) (
  input  logic           clk,
  input  logic           rst_n,

  input  logic           s_awvalid,
  output logic           s_awready,
  input  logic [IDW-1:0] s_awid,
  input  logic [AW-1:0]  s_awaddr,
  input  logic [7:0]     s_awlen,
  input  logic [2:0]     s_awsize,
  input  logic [1:0]     s_awburst,
  input  logic           s_awlock,
  input  logic [2:0]     s_awprot,

  input  logic           s_wvalid,
  output logic           s_wready,
  input  logic [DW-1:0]  s_wdata,
  input  logic [NB-1:0]  s_wstrb,
  input  logic           s_wlast,

  output logic           s_bvalid,
  input  logic           s_bready,
  output logic [IDW-1:0] s_bid,
  output logic [1:0]     s_bresp,

  input  logic           s_arvalid,
  output logic           s_arready,
  input  logic [IDW-1:0] s_arid,
  input  logic [AW-1:0]  s_araddr,
  input  logic [7:0]     s_arlen,
  input  logic [2:0]     s_arsize,
  input  logic [1:0]     s_arburst,
  input  logic           s_arlock,
  input  logic [2:0]     s_arprot,

  output logic           s_rvalid,
  input  logic           s_rready,
  output logic [IDW-1:0] s_rid,
  output logic [DW-1:0]  s_rdata,
  output logic [1:0]     s_rresp,
  output logic           s_rlast,

  // External SRAM (DQ split for the pad ring: dq_o/dq_oe out, dq_i in)
  output logic           sram_ce_n,
  output logic           sram_we_n,
  output logic [NB-1:0]  sram_bw_n,
  output logic [SAW-1:0] sram_addr,
  output logic [DW-1:0]  sram_dq_o,
  output logic           sram_dq_oe,
  input  logic [DW-1:0]  sram_dq_i
);
  localparam int LB  = $clog2(NB);
  localparam int LAT = PL + 1;              // issue edge -> capture edge
  localparam int RCW = $clog2(RFD + 1);
  localparam logic [1:0] OKAY = 2'b00, SLVERR = 2'b10;
  localparam logic [1:0] B_FIXED = 2'b00, B_WRAP = 2'b10;

  typedef enum logic [1:0] {S_IDLE, S_WR, S_WRESP, S_RD} st_t;

  // unused AXI sideband
  logic unused;
  assign unused = ^{s_awlock, s_awprot, s_arlock, s_arprot};

  // ------------------------------------------------------------------------
  // Burst address helpers
  // ------------------------------------------------------------------------
  function automatic logic [AW-1:0] next_addr(input logic [AW-1:0] a,
                                              input logic [2:0]    sz,
                                              input logic [1:0]    bt,
                                              input logic [7:0]    ln);
    logic [AW-1:0] inc, al, wm;
    inc = AW'(1) << sz;
    al  = a & ~(inc - 1'b1);
    wm  = ((AW'(ln) + 1'b1) << sz) - 1'b1;
    case (bt)
      B_FIXED: return a;
      B_WRAP:  return (a & ~wm) | ((al + inc) & wm);
      default: return al + inc;           // INCR (and reserved)
    endcase
  endfunction

  // Byte lanes that are legal for a beat at address a with size sz.
  function automatic logic [NB-1:0] lane_mask(input logic [LB-1:0] a,
                                              input logic [2:0]    sz);
    logic [NB-1:0] m;
    int unsigned lo, clo, inc;
    inc = 1 << sz;
    lo  = int'(a);
    clo = lo & ~(inc - 1);
    for (int i = 0; i < NB; i++) m[i] = (i >= lo) && (i < clo + inc);
    return m;
  endfunction

  // ------------------------------------------------------------------------
  // State
  // ------------------------------------------------------------------------
  st_t            st;
  logic [AW-1:0]  a_addr;
  logic [7:0]     a_len, a_rem;
  logic [2:0]     a_size;
  logic [1:0]     a_burst;
  logic [IDW-1:0] a_id;
  logic           w_over, prio_rd;
  logic [1:0]     b_resp;

  // read pipeline (tag = {id, last})
  logic [LAT-1:0] rp_v;
  logic [IDW:0]   rp_tag [LAT];
  logic [RCW-1:0] rd_pend;
  // write-data pipeline
  logic [WL:0]    wp_v;
  logic [DW-1:0]  wp_d [WL+1];

  wire rd_inflight = |rp_v;
  wire wr_inflight = |wp_v;
  wire rd_ok = !wr_inflight;
  wire wr_ok = !rd_inflight;

  // ------------------------------------------------------------------------
  // AW/AR acceptance (alternate when both are pending)
  // ------------------------------------------------------------------------
  assign s_awready = (st == S_IDLE) && wr_ok && !(s_arvalid && rd_ok && prio_rd);
  assign s_arready = (st == S_IDLE) && rd_ok && !(s_awvalid && wr_ok && !prio_rd);
  wire aw_hs = s_awvalid && s_awready;
  wire ar_hs = s_arvalid && s_arready;

  // ------------------------------------------------------------------------
  // Write beats
  // ------------------------------------------------------------------------
  assign s_wready = (st == S_WR);
  wire           w_hs     = s_wvalid && s_wready;
  wire [NB-1:0]  strb_eff = s_wstrb & lane_mask(a_addr[LB-1:0], a_size);
  wire           wr_issue = w_hs && !w_over && (|strb_eff);

  assign s_bvalid = (st == S_WRESP);
  assign s_bid    = a_id;
  assign s_bresp  = b_resp;

  // ------------------------------------------------------------------------
  // Read beats
  // ------------------------------------------------------------------------
  logic           rf_empty;
  /* verilator lint_off UNUSEDSIGNAL */
  logic           rf_full;   // cannot fill: rd_pend credit limit
  logic [RCW-1:0] rf_cnt;
  /* verilator lint_on UNUSEDSIGNAL */
  logic [DW+IDW:0] rf_dout;
  wire  rd_issue = (st == S_RD) && (rd_pend < RCW'(RFD));
  wire  r_hs     = s_rvalid && s_rready;

  axim_xbar_fifo #(.W(DW + IDW + 1), .D(RFD)) u_rfifo (
    .clk, .rst_n,
    .push (rp_v[LAT-1]),
    .din  ({sram_dq_i, rp_tag[LAT-1]}),
    .pop  (r_hs),
    .dout (rf_dout),
    .empty(rf_empty), .full(rf_full), .count(rf_cnt)
  );

  assign s_rvalid = !rf_empty;
  assign {s_rdata, s_rid, s_rlast} = rf_dout;
  assign s_rresp  = OKAY;

  // ------------------------------------------------------------------------
  // SRAM pins
  // ------------------------------------------------------------------------
  assign sram_dq_o  = wp_d[WL];
  assign sram_dq_oe = wp_v[WL];

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      sram_ce_n <= 1'b1;
      sram_we_n <= 1'b1;
      sram_bw_n <= '1;
      sram_addr <= '0;
      wp_v      <= '0;
      rp_v      <= '0;
    end else begin
      sram_ce_n <= !(wr_issue || rd_issue);
      sram_we_n <= !wr_issue;
      sram_bw_n <= wr_issue ? ~strb_eff : '1;
      if (wr_issue || rd_issue) sram_addr <= a_addr[LB +: SAW];

      wp_v[0] <= wr_issue;
      rp_v[0] <= rd_issue;
      for (int k = 1; k <= WL; k++) wp_v[k] <= wp_v[k-1];
      for (int k = 1; k < LAT; k++) rp_v[k] <= rp_v[k-1];
    end
  end

  // data / tag pipelines (no reset needed)
  always_ff @(posedge clk) begin
    wp_d[0]   <= s_wdata;
    rp_tag[0] <= {a_id, (a_rem == 8'd0)};
    for (int k = 1; k <= WL; k++) wp_d[k]   <= wp_d[k-1];
    for (int k = 1; k < LAT; k++) rp_tag[k] <= rp_tag[k-1];
  end

  // ------------------------------------------------------------------------
  // Control FSM
  // ------------------------------------------------------------------------
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      st      <= S_IDLE;
      a_addr  <= '0;
      a_len   <= '0;
      a_rem   <= '0;
      a_size  <= '0;
      a_burst <= '0;
      a_id    <= '0;
      w_over  <= 1'b0;
      prio_rd <= 1'b0;
      b_resp  <= OKAY;
      rd_pend <= '0;
    end else begin
      rd_pend <= rd_pend + RCW'(rd_issue) - RCW'(r_hs);

      case (st)
        S_IDLE: begin
          if (aw_hs) begin
            st      <= S_WR;
            a_addr  <= s_awaddr;
            a_len   <= s_awlen;
            a_rem   <= s_awlen;
            a_size  <= s_awsize;
            a_burst <= s_awburst;
            a_id    <= s_awid;
            w_over  <= 1'b0;
            prio_rd <= 1'b1;
          end else if (ar_hs) begin
            st      <= S_RD;
            a_addr  <= s_araddr;
            a_len   <= s_arlen;
            a_rem   <= s_arlen;
            a_size  <= s_arsize;
            a_burst <= s_arburst;
            a_id    <= s_arid;
            prio_rd <= 1'b0;
          end
        end

        S_WR: begin
          if (w_hs) begin
            if (!w_over) begin
              a_addr <= next_addr(a_addr, a_size, a_burst, a_len);
              if (a_rem == 8'd0) w_over <= 1'b1;
              else               a_rem  <= a_rem - 1'b1;
            end
            if (s_wlast) begin
              st     <= S_WRESP;
              // OK only if WLAST is exactly beat AWLEN+1
              b_resp <= (!w_over && a_rem == 8'd0) ? OKAY : SLVERR;
            end
          end
        end

        S_WRESP: begin
          if (s_bready) st <= S_IDLE;
        end

        S_RD: begin
          if (rd_issue) begin
            a_addr <= next_addr(a_addr, a_size, a_burst, a_len);
            if (a_rem == 8'd0) st    <= S_IDLE;
            else               a_rem <= a_rem - 1'b1;
          end
        end

        default: st <= S_IDLE;
      endcase
    end
  end
endmodule
