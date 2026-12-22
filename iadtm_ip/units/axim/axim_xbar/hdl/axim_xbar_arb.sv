// FEAT-046: round-robin arbiter with grant lock.
// Once a grant is presented downstream and not yet accepted (any && !hs), the
// grant is frozen so the AXI VALID/payload stay stable until the handshake,
// even if a higher-priority requester appears.
module axim_xbar_arb #(
  parameter int N  = 2,
  parameter int IW = (N > 1) ? $clog2(N) : 1    // derived (do not override)
) (
  input  logic          clk,
  input  logic          rst_n,
  input  logic [N-1:0]  req,
  input  logic          hs,       // granted request accepted this cycle
  output logic          any,
  output logic [IW-1:0] gnt_idx
);
  logic          locked;
  logic [IW-1:0] lock_idx, ptr;
  logic [IW-1:0] rr_idx;
  logic          rr_any;

  always_comb begin
    rr_any = 1'b0;
    rr_idx = '0;
    for (int i = 0; i < N; i++) begin
      logic [IW-1:0] j;
      j = IW'((int'(ptr) + i) % N);
      if (!rr_any && req[j]) begin
        rr_any = 1'b1;
        rr_idx = j;
      end
    end
  end

  assign any     = locked ? 1'b1     : rr_any;
  assign gnt_idx = locked ? lock_idx : rr_idx;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      locked   <= 1'b0;
      lock_idx <= '0;
      ptr      <= '0;
    end else if (hs) begin
      locked <= 1'b0;
      ptr    <= (gnt_idx == IW'(N - 1)) ? '0 : gnt_idx + 1'b1;
    end else if (any) begin
      locked   <= 1'b1;
      lock_idx <= gnt_idx;
    end
  end
endmodule
