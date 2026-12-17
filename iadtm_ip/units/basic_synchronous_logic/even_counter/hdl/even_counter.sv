// Author: Kyle D. Gilsdorf
module even_counter #(parameter integer WIDTH = 8) (
    input  wire        clk,
    input  wire        rst_n,
    output reg  [WIDTH-1:0] count
);
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            count <= {WIDTH{1'b0}};
        end else begin
            count <= count + 2'd2;
        end
    end
endmodule
