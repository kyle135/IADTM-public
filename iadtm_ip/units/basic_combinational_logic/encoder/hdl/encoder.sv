// Author: Kyle D. Gilsdorf
module encoder #(parameter integer WIDTH = 8) (
    input  wire [WIDTH-1:0] in,
    output reg  [$clog2(WIDTH)-1:0] code,
    output reg                      valid
);
    integer i;

    always @(*) begin
        code = 0;
        valid = 1'b0;
        for (i = 0; i < WIDTH; i = i + 1) begin
            if (in[i]) begin
                code = i[$clog2(WIDTH)-1:0];
                valid = 1'b1;
            end
        end
    end
endmodule
