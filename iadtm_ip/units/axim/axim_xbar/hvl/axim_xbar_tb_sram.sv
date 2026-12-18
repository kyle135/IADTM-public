// Behavioral synchronous SRAM with byte-write enables.
//   PL = read latency (data valid in cycle C(PL) after the address cycle C0)
//   WL = write-data latency (data sampled at the end of cycle C(WL))
// Checks: DQ contention, missing turnaround cycle, write with no data
// driven, and write cycles with every BW_n high (should be suppressed).
module axim_xbar_tb_sram #(
  parameter int DW   = 64,
  parameter int SAW  = 17,
  parameter int PL   = 2,
  parameter int WL   = 0,
  parameter int SLV  = 0
) (
  input  logic              clk,
  input  logic              rst_n,
  input  logic              ce_n,
  input  logic              we_n,
  input  logic [DW/8-1:0]   bw_n,
  input  logic [SAW-1:0]    addr,
  input  logic [DW-1:0]     dq_ctrl,     // controller -> SRAM
  input  logic              dq_ctrl_oe,
  output logic [DW-1:0]     dq_sram,     // SRAM -> controller
  output int                errors,
  output int                n_wr,
  output int                n_rd,
  output int                n_partial
);
  import axim_xbar_hvl_pkg::*;
  localparam int NB = DW / 8;

  logic [DW-1:0] mem [2**SAW];

  // write pipeline (stage 1..WL)
  logic           wv  [WL+1];
  logic [SAW-1:0] wa  [WL+1];
  logic [NB-1:0]  wbw [WL+1];
  // read pipeline (stage 1..PL)
  logic           rv  [PL+1];
  logic [DW-1:0]  rd  [PL+1];

  logic drv, drv_d, oe_d;

  initial begin
    for (int i = 0; i < 2**SAW; i++) mem[i] = init_word(SLV, i);
    for (int k = 0; k <= WL; k++) wv[k] = 0;
    for (int k = 0; k <= PL; k++) rv[k] = 0;
    errors = 0; n_wr = 0; n_rd = 0; n_partial = 0;
    drv = 0; drv_d = 0; oe_d = 0;
    dq_sram = 64'hDEAD_BEEF_DEAD_BEEF;
  end

  task automatic do_write(input logic [SAW-1:0] a, input logic [NB-1:0] b);
    if (!dq_ctrl_oe) begin
      $display("[%0t] SRAM%0d ERROR: write data phase with DQ not driven", $time, SLV);
      errors++;
    end
    if (&b) begin
      $display("[%0t] SRAM%0d ERROR: write cycle with all BW_n high", $time, SLV);
      errors++;
    end
    if (b != '0) n_partial++;
    for (int i = 0; i < NB; i++)
      if (!b[i]) mem[a][8*i +: 8] = dq_ctrl[8*i +: 8];
    n_wr++;
  endtask

  always @(posedge clk) if (rst_n) begin
    logic          nv;
    logic [DW-1:0] nd;

    // bus checks on the cycle that just ended
    if (drv && dq_ctrl_oe) begin
      $display("[%0t] SRAM%0d ERROR: DQ contention", $time, SLV); errors++;
    end
    if ((drv_d && dq_ctrl_oe) || (oe_d && drv)) begin
      $display("[%0t] SRAM%0d ERROR: no turnaround cycle", $time, SLV); errors++;
    end
    drv_d <= drv;
    oe_d  <= dq_ctrl_oe;

    // write data phase
    if (WL == 0) begin
      if (!ce_n && !we_n) do_write(addr, bw_n);
    end else begin
      if (wv[WL]) do_write(wa[WL], wbw[WL]);
      for (int k = WL; k >= 2; k--) begin
        wv[k] = wv[k-1]; wa[k] = wa[k-1]; wbw[k] = wbw[k-1];
      end
      wv[1]  = !ce_n && !we_n;
      wa[1]  = addr;
      wbw[1] = bw_n;
    end

    // read
    for (int k = PL; k >= 2; k--) begin rv[k] = rv[k-1]; rd[k] = rd[k-1]; end
    rv[1] = !ce_n && we_n;
    rd[1] = mem[addr];
    if (rv[1]) n_rd++;
    nv = rv[PL];
    nd = rd[PL];
    drv     <= nv;
    dq_sram <= nv ? nd : 64'hDEAD_BEEF_DEAD_BEEF;
  end
endmodule
