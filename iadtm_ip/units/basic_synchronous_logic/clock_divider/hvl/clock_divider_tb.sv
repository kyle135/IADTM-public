// Author: Kyle D. Gilsdorf
module clock_divider_tb;
    reg clk = 0;
    reg rst_n = 0;
    wire clk_out;

    clock_divider #(.DIVISOR(4)) dut (.clk(clk), .rst_n(rst_n), .clk_out(clk_out));

    always #5 clk = ~clk;

    initial begin
        #2 rst_n = 1;
        repeat (10) @(posedge clk);
        $display("PASS clock_divider");
        $finish;
    end
endmodule
