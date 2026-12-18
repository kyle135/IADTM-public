// FEAT-046: default slave for unmapped addresses.
// Writes: accepts AW, sinks W through WLAST, returns BRESP=DECERR.
// Reads:  accepts AR, returns ARLEN+1 beats of RRESP=DECERR, RDATA=0.
// READY never depends on VALID.
module axim_xbar_decerr #(
  parameter int IDW = 4,
  parameter int DW  = 64
) (
  input  logic           clk,
  input  logic           rst_n,
  input  logic           awvalid,
  output logic           awready,
  input  logic [IDW-1:0] awid,
  input  logic           wvalid,
  output logic           wready,
  input  logic           wlast,
  output logic           bvalid,
  input  logic           bready,
  output logic [IDW-1:0] bid,
  output logic [1:0]     bresp,
  input  logic           arvalid,
  output logic           arready,
  input  logic [IDW-1:0] arid,
  input  logic [7:0]     arlen,
  output logic           rvalid,
  input  logic           rready,
  output logic [IDW-1:0] rid,
  output logic [DW-1:0]  rdata,
  output logic [1:0]     rresp,
  output logic           rlast
);
  localparam logic [1:0] DECERR = 2'b11;

  logic       wbusy, rbusy;
  logic [7:0] rcnt;

  assign awready = !wbusy && !bvalid;
  assign wready  = wbusy;
  assign bresp   = DECERR;

  assign arready = !rbusy;
  assign rvalid  = rbusy;
  assign rdata   = '0;
  assign rresp   = DECERR;
  assign rlast   = (rcnt == 8'd0);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      wbusy  <= 1'b0;
      bvalid <= 1'b0;
      bid    <= '0;
      rbusy  <= 1'b0;
      rcnt   <= '0;
      rid    <= '0;
    end else begin
      if (awvalid && awready) begin
        wbusy <= 1'b1;
        bid   <= awid;
      end
      if (wvalid && wready && wlast) begin
        wbusy  <= 1'b0;
        bvalid <= 1'b1;
      end
      if (bvalid && bready) bvalid <= 1'b0;

      if (arvalid && arready) begin
        rbusy <= 1'b1;
        rid   <= arid;
        rcnt  <= arlen;
      end else if (rvalid && rready) begin
        if (rlast) rbusy <= 1'b0;
        else       rcnt  <= rcnt - 1'b1;
      end
    end
  end
endmodule
