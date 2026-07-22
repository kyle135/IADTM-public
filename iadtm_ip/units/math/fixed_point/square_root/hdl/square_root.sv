module square_root #(parameter integer WIDTH = 8) (
    input  wire [WIDTH-1:0] value,
    output wire [($clog2(WIDTH)+1)-1:0] root
);
    integer i;
    reg [($clog2(WIDTH)+1)-1:0] r;

    always @(*) begin
        r = 0;
        for (i = 0; i < 16; i = i + 1) begin
            if ((r + 1) * (r + 1) <= value) begin
                r = r + 1;
            end
        end
    end

    assign root = r;
endmodule
