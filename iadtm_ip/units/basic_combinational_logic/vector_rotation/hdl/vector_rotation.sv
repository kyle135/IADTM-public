module vector_rotation #(parameter integer WIDTH = 8) (
    input  wire [WIDTH-1:0] vector_in,
    input  wire [1:0]       direction,
    input  wire [2:0]       shift_amount,
    output reg  [WIDTH-1:0] vector_out
);
    integer shift;

    always @(*) begin
        vector_out = vector_in;
        shift = shift_amount % WIDTH;
        if (shift == 0) begin
            vector_out = vector_in;
        end else if (direction == 1'b0) begin
            vector_out = (vector_in << shift) | (vector_in >> (WIDTH - shift));
        end else begin
            vector_out = (vector_in >> shift) | (vector_in << (WIDTH - shift));
        end
    end
endmodule
