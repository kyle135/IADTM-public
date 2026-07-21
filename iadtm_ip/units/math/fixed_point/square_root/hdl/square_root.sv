module square_root #(parameter integer WIDTH = 8) (
    input  wire [WIDTH-1:0] value,
    output reg  [($clog2(WIDTH)+1)-1:0] root
);
    integer i;

    always @(*) begin
        root = 0;
        for (i = 0; i < 16; i = i + 1) begin
            if ((root + 1) * (root + 1) <= value) begin
                root = root + 1;
            end
        end
    end
endmodule
