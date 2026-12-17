// Author: Kyle D. Gilsdorf
module clock_divider #(parameter integer DIVISOR = 4) (
    input  wire        clk,
    input  wire        rst_n,
    output reg         clk_out
);
    reg [$clog2(DIVISOR)-1:0] counter;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            counter <= 0;
            clk_out <= 1'b0;
        end else if (counter == DIVISOR - 1) begin
            counter <= 0;
            clk_out <= ~clk_out;
        end else begin
            counter <= counter + 1'b1;
        end
    end
endmodule
