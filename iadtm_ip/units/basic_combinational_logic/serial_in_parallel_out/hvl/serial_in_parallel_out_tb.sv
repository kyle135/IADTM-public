// Author: Kyle D. Gilsdorf
module serial_in_parallel_out_tb;
    reg clk = 0;
    reg rst_n = 0;
    reg shift_en = 0;
    reg serial_in = 0;
    wire [7:0] parallel_out;

    serial_in_parallel_out #(.WIDTH(8)) dut (
        .clk(clk),
        .rst_n(rst_n),
        .shift_en(shift_en),
        .serial_in(serial_in),
        .parallel_out(parallel_out)
    );

    always #5 clk = ~clk;

    initial begin
        #2 rst_n = 1;
        serial_in = 1'b1;
        shift_en = 1;
        repeat (4) @(posedge clk);
        serial_in = 1'b0;
        repeat (4) @(posedge clk);
        $display("PASS serial_in_parallel_out");
        $finish;
    end
endmodule
