module vectoring #(parameter integer WIDTH = 8) (
    input  wire [WIDTH-1:0] a,
    input  wire [WIDTH-1:0] b,
    input  wire [WIDTH-1:0] c,
    input  wire [WIDTH-1:0] d,
    output reg  [WIDTH+1:0] sum
);
    always @(*) begin
        sum = {2'b00, a} + {2'b00, b} + {2'b00, c} + {2'b00, d};
    end
endmodule
