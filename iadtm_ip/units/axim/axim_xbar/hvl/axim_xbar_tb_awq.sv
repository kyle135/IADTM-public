// Test-only AW queue in front of a slave, so the fabric sees a slave that
// accepts several AWs before their W data (stresses W ordering).
module axim_xbar_tb_awq #(parameter int W = 8, parameter int D = 4) (
  input  logic         clk, rst_n,
  input  logic         in_valid,
  output logic         in_ready,
  input  logic [W-1:0] in_data,
  output logic         out_valid,
  input  logic         out_ready,
  output logic [W-1:0] out_data
);
  logic empty, full;
  logic [$clog2(D+1)-1:0] cnt;
  assign in_ready  = !full;
  assign out_valid = !empty;
  axim_xbar_fifo #(.W(W), .D(D)) u_f (.clk, .rst_n, .push(in_valid && in_ready), .din(in_data),
    .pop(out_valid && out_ready), .dout(out_data), .empty, .full, .count(cnt));
endmodule
