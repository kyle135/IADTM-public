// Author: Kyle D. Gilsdorf
module decoder #(parameter integer INPUT_WIDTH = 3) (
    input  wire [INPUT_WIDTH-1:0] address,
    output reg  [(1<<INPUT_WIDTH)-1:0] out
);
    always @(*) begin
        out = {((1<<INPUT_WIDTH)){1'b0}};
        out[address] = 1'b1;
    end
endmodule
