


module Coprocessor0_tb;
    
    // Parameters
    parameter CLK_PERIOD = 10;
    parameter RESET_CYCLES = 2;

    // Clock and Reset
    logic clk;
    logic reset_n;

    // Instantiate the DUT
    Coprocessor0 dut (
        .clk(clk),
        .reset_n(reset_n)
        // Connect other ports as needed
    );

    // Clock generation
    initial begin
        clk = 0;
        forever #(CLK_PERIOD / 2) clk = ~clk;
    end

    // Reset generation
    initial begin
        reset_n = 0;
        repeat (RESET_CYCLES) @(posedge clk);
        reset_n = 1;
    end

    // Test sequence
    initial begin
        // Wait for reset deassertion
        @(negedge reset_n);
        @(posedge reset_n);

        // Add your test sequences here
        // Example: Write to a CP0 register, read back, check values, etc.

        // Finish simulation after some time
        #1000;
        $finish;
    end
endmodule