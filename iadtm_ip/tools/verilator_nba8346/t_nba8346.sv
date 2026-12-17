// Author: Kyle D. Gilsdorf
// Self-checking reproducer for verilator#8346: in a process with timing controls, the
// last of two NBAs to one variable in a time step must win (IEEE 1800-2017 4.9.3).
`timescale 1ns/1ps
module t;
  logic clk = 1'b0;
  always #5 clk = ~clk;

  logic       x = 1'b1;        // scalar             -> ShadowVarMasked
  logic [7:0] v = 8'hFF;       // packed, bit selects -> ShadowVarMasked
  logic [3:0] a [4];           // unpacked element    -> ValueQueuePartial/Whole
  logic       f = 1'b1;        // written from a fork branch
  logic       y = 1'b1;        // written from an always block with timing controls
  logic [3:0] b [4];           // unpacked element, suspendable but no loop -> ValueQueue
  int         s = 0;           // int, non-loop, two sites in one step
  string      str = "init";    // string                -> FlagUnique (unchanged)

  localparam logic [1:6] EXPECT = 6'b100001;
  int n = 0, errors = 0;

  initial for (int i = 0; i < 4; i++) begin a[i] = 4'hF; b[i] = 4'hF; end

  always @(posedge clk) begin
    n = n + 1;
    if (n >= 1 && n <= 6) begin
      if (x !== EXPECT[n]) begin $display("%%Error: edge %0d x=%b exp %b", n, x, EXPECT[n]); errors++; end
      if (v[3] !== EXPECT[n] || v[4] !== EXPECT[n] || v[7:5] !== 3'b111 || v[2:0] !== 3'b111) begin
        $display("%%Error: edge %0d v=%b", n, v); errors++;
      end
      if (a[2] !== (EXPECT[n] ? 4'hF : 4'h0) || a[1] !== 4'hF) begin
        $display("%%Error: edge %0d a[2]=%h a[1]=%h", n, a[2], a[1]); errors++;
      end
      if (f !== EXPECT[n]) begin $display("%%Error: edge %0d f=%b exp %b", n, f, EXPECT[n]); errors++; end
      if (b[3] !== (EXPECT[n] ? 4'hF : 4'h0) || b[0] !== 4'hF) begin
        $display("%%Error: edge %0d b[3]=%h b[0]=%h", n, b[3], b[0]); errors++;
      end
      if (y !== EXPECT[n]) begin $display("%%Error: edge %0d y=%b exp %b", n, y, EXPECT[n]); errors++; end
      if (s !== (EXPECT[n] ? 0 : 7)) begin $display("%%Error: edge %0d s=%0d", n, s); errors++; end
    end
  end

  initial begin
    @(posedge clk);
    repeat (4) begin
      x <= 1'b0;  v[3] <= 1'b0;  v[4] <= 1'b0;  a[2] <= 4'h0;  s <= 7;
      @(posedge clk);
      x <= 1'b1;  v[4:3] <= 2'b11;  a[2] <= 4'hF;  s <= 0;
    end
  end

  initial begin
    fork
      begin
        @(posedge clk);
        repeat (4) begin
          f <= 1'b0;
          @(posedge clk);
          f <= 1'b1;
        end
      end
    join_none
  end

  int k = 0;
  always begin
    if (k == 0) @(posedge clk);
    if (k < 4) begin
      y <= 1'b0;  b[3] <= 4'h0;
      @(posedge clk);
      y <= 1'b1;  b[3] <= 4'hF;
      k++;
    end else @(posedge clk);
  end

  // Unchanged scheme (FlagUnique): just make sure strings still commit
  initial begin
    @(posedge clk);
    str <= "one";
    @(posedge clk);
    if (str != "one") begin $display("%%Error: str=%s", str); errors++; end
  end

  initial begin
    repeat (7) @(posedge clk);
    #1;
    if (errors == 0) $write("*-* All Finished *-*\n");
    else $display("%%Error: %0d mismatches", errors);
    $finish;
  end
endmodule
