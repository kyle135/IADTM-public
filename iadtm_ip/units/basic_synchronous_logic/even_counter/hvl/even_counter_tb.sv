// Author: Kyle D. Gilsdorf
module even_counter_tb;
    reg clk = 0;
    reg rst_n = 0;
    wire [7:0] count;

    even_counter #(.WIDTH(8)) dut (.clk(clk), .rst_n(rst_n), .count(count));

    always #5 clk = ~clk;

    initial begin
        #2 rst_n = 1;
        repeat (4) @(posedge clk);
        $display("PASS even_counter");
        $finish;
    end
endmodule
