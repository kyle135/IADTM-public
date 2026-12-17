// Author: Kyle D. Gilsdorf
`default_nettype wire
module array_multiplier
#(
    parameter integer D = 32,
    parameter integer R = 2*D
) (
    input  wire [D-1:0] a,
    input  wire [D-1:0] b,
    input  wire         signed_unsigned,
    output wire [R-1:0] c
);

    function automatic [D-1:0] tc_abs;
        input [D-1:0] x;
        begin
            tc_abs = x[D-1] ? (~x + 1'b1) : x;
        end
    endfunction

    function automatic [R-1:0] mul_array_u;
        input [D-1:0] x;
        input [D-1:0] y;
        integer i;
        reg [R-1:0] sum;
        begin
            sum = {R{1'b0}};
            for (i = 0; i < D; i = i + 1) begin
                if (y[i]) begin
                    sum = sum + ({{(R-D){1'b0}}, x} << i);
                end
            end
            mul_array_u = sum;
        end
    endfunction

    wire [R-1:0] p_unsigned = mul_array_u(a, b);
    wire [R-1:0] p_signed_mag = mul_array_u(tc_abs(a), tc_abs(b));
    wire         p_signed_neg = a[D-1] ^ b[D-1];
    wire [R-1:0] p_signed = p_signed_neg ? (~p_signed_mag + 1'b1) : p_signed_mag;

    assign c = signed_unsigned ? p_signed : p_unsigned;

endmodule
`default_nettype wire