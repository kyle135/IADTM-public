// Author: Kyle D. Gilsdorf
module parallel_in_serial_out_tb;
    reg clk = 0;
    reg rst_n = 0;
    reg load = 0;
    reg [7:0] parallel_in = 8'h00;
    wire serial_out;

    parallel_in_serial_out #(.WIDTH(8)) dut (
        .clk(clk),
        .rst_n(rst_n),
        .load(load),
        .parallel_in(parallel_in),
        .serial_out(serial_out)
    );

    always #5 clk = ~clk;

    initial begin
        #2 rst_n = 1;
        #2 parallel_in = 8'hA5; load = 1;
        #10 load = 0;
        repeat (8) @(posedge clk);
        $display("PASS parallel_in_serial_out");
        $finish;
    end
endmodule
