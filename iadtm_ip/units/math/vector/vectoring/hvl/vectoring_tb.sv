module vectoring_tb;
    reg [7:0] a = 8'd1;
    reg [7:0] b = 8'd2;
    reg [7:0] c = 8'd3;
    reg [7:0] d = 8'd4;
    wire [9:0] sum;

    vectoring #(.WIDTH(8)) dut (.a(a), .b(b), .c(c), .d(d), .sum(sum));

    initial begin
        a = 8'd1;
        b = 8'd2;
        c = 8'd3;
        d = 8'd4;
        #1;
        $display("vectoring sum=%0d", sum);
        if (sum == 10'd10) begin
            $display("PASS vectoring");
        end else begin
            $display("FAIL vectoring");
        end
        $finish;
    end
endmodule
