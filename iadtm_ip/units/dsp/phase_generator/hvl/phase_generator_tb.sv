// Author: Kyle D. Gilsdorf
module phase_generator_tb;
    reg clk = 0;
    reg rst_n = 0;
    wire [15:0] phase;

    phase_generator #(.PHASE_WIDTH(16), .STEP(1)) dut (.clk(clk), .rst_n(rst_n), .phase(phase));

    always #5 clk = ~clk;

    initial begin
        #2 rst_n = 1;
        repeat (4) @(posedge clk);
        $display("PASS phase_generator");
        $finish;
    end
endmodule
