// Author: Kyle D. Gilsdorf
module parallel_in_serial_out #(parameter integer WIDTH = 8) (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        load,
    input  wire [WIDTH-1:0] parallel_in,
    output reg         serial_out
);
    reg [WIDTH-1:0] shift_reg;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            shift_reg <= {WIDTH{1'b0}};
            serial_out <= 1'b0;
        end else if (load) begin
            shift_reg <= parallel_in;
            serial_out <= parallel_in[0];
        end else begin
            serial_out <= shift_reg[0];
            shift_reg <= {1'b0, shift_reg[WIDTH-1:1]};
        end
    end
endmodule
