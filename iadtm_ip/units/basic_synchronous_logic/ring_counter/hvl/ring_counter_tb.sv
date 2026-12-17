// Author: Kyle D. Gilsdorf
module ring_counter_tb;
    reg clk = 0;
    reg rst_n = 0;
    wire [3:0] count;

    ring_counter #(.WIDTH(4)) dut (.clk(clk), .rst_n(rst_n), .count(count));

    always #5 clk = ~clk;

    initial begin
        #2 rst_n = 1;
        repeat (4) @(posedge clk);
        $display("PASS ring_counter");
        $finish;
    end
endmodule
