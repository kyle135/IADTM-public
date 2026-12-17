// Author: Kyle D. Gilsdorf
module decoder_tb;
    reg [2:0] address = 3'd0;
    wire [7:0] out;

    decoder #(.INPUT_WIDTH(3)) dut (.address(address), .out(out));

    initial begin
        address = 3'd5;
        #1;
        if (out == 8'b00100000) begin
            $display("PASS decoder");
        end else begin
            $display("FAIL decoder");
        end
        $finish;
    end
endmodule
