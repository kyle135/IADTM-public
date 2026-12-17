// Author: Kyle D. Gilsdorf
module encoder_tb;
    reg [7:0] in = 8'h00;
    wire [2:0] code;
    wire valid;

    encoder #(.WIDTH(8)) dut (.in(in), .code(code), .valid(valid));

    initial begin
        in = 8'h04;
        #1;
        if (valid && code == 3'd2) begin
            $display("PASS encoder");
        end else begin
            $display("FAIL encoder");
        end
        $finish;
    end
endmodule
