// Author: Kyle D. Gilsdorf
module odd_counter #(parameter integer WIDTH = 8) (
    input  wire        clk,
    input  wire        rst_n,
    output reg  [WIDTH-1:0] count
);
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            count <= 1'b1;
        end else begin
            count <= count + 2'd2;
        end
    end
endmodule
