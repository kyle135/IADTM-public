// AXI handshake rule: once VALID is high it stays high, with a stable
// payload, until READY.
module axim_xbar_tb_stab #(
  parameter int    W    = 8,
  parameter string NAME = "ch"
) (
  input logic         clk,
  input logic         rst_n,
  input logic         valid,
  input logic         ready,
  input logic [W-1:0] payload,
  output int          errors
);
  logic         pend;
  logic [W-1:0] held;
  initial begin errors = 0; pend = 0; end
  always @(posedge clk) begin
    if (rst_n) begin
      if (pend) begin
        if (!valid) begin
          $display("[%0t] PROTO ERROR %s: VALID dropped before READY", $time, NAME); errors++;
        end else if (payload != held) begin
          $display("[%0t] PROTO ERROR %s: payload changed while waiting", $time, NAME); errors++;
        end
      end
      pend <= valid && !ready;
      held <= payload;
    end
  end
endmodule
