// Author: Kyle D. Gilsdorf
`default_nettype wire
module booth_multiplier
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

    function automatic [R-1:0] mul_booth_u;
        input [D-1:0] x;
        input [D-1:0] y;
        integer i;
        reg [D+1:0] y_ext;
        reg signed [R+1:0] acc;
        reg signed [R+1:0] x_ext;
        begin
            y_ext = {1'b0, y, 1'b0};
            acc = {(R+2){1'b0}};
            x_ext = $signed({2'b00, {{(R-D){1'b0}}, x}});
            for (i = 0; i <= D; i = i + 1) begin
                case ({y_ext[i+1], y_ext[i]})
                    2'b01: acc = acc + (x_ext <<< i);
                    2'b10: acc = acc - (x_ext <<< i);
                    default: acc = acc;
                endcase
            end
            mul_booth_u = acc[R-1:0];
        end
    endfunction

    wire [R-1:0] p_unsigned = mul_booth_u(a, b);
    wire [R-1:0] p_signed_mag = mul_booth_u(tc_abs(a), tc_abs(b));
    wire         p_signed_neg = a[D-1] ^ b[D-1];
    wire [R-1:0] p_signed = p_signed_neg ? (~p_signed_mag + 1'b1) : p_signed_mag;

    assign c = signed_unsigned ? p_signed : p_unsigned;

endmodule
`default_nettype wire