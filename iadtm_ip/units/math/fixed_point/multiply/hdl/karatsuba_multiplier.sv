// Author: Kyle D. Gilsdorf
`default_nettype wire
module karatsuba_multiplier
#(
    parameter integer D = 32,
    parameter integer R = 2*D
) (
    input  wire [D-1:0] a,
    input  wire [D-1:0] b,
    input  wire         signed_unsigned,
    output wire [R-1:0] c
);

    localparam integer M = D/2;
    localparam integer H = D-M;

    function automatic [D-1:0] tc_abs;
        input [D-1:0] x;
        begin
            tc_abs = x[D-1] ? (~x + 1'b1) : x;
        end
    endfunction

    function automatic [R:0] mul_shift_add_w;
        input [R:0] x;
        input [R:0] y;
        input integer w;
        integer i;
        reg [R:0] acc;
        reg [R:0] x_ext;
        begin
            acc = {(R+1){1'b0}};
            x_ext = x;
            for (i = 0; i < w; i = i + 1) begin
                if (y[i]) begin
                    acc = acc + x_ext;
                end
                x_ext = x_ext << 1;
            end
            mul_shift_add_w = acc;
        end
    endfunction

    function automatic [R-1:0] mul_karatsuba_u;
        input [D-1:0] x;
        input [D-1:0] y;
        reg [R:0] a0;
        reg [R:0] a1;
        reg [R:0] b0;
        reg [R:0] b1;
        reg [R:0] z0;
        reg [R:0] z1;
        reg [R:0] z2;
        reg [R:0] sa;
        reg [R:0] sb;
        reg [R:0] mid;
        reg [R:0] res;
        begin
            a0 = {(R+1){1'b0}};
            a1 = {(R+1){1'b0}};
            b0 = {(R+1){1'b0}};
            b1 = {(R+1){1'b0}};

            if (M > 0) begin
                a0[M-1:0] = x[M-1:0];
                b0[M-1:0] = y[M-1:0];
            end
            a1[H-1:0] = x[D-1:M];
            b1[H-1:0] = y[D-1:M];

            z0 = mul_shift_add_w(a0, b0, (M > 0) ? M : 1);
            z2 = mul_shift_add_w(a1, b1, H);

            sa = a0 + a1;
            sb = b0 + b1;
            z1 = mul_shift_add_w(sa, sb, H + 1);

            mid = z1 - z2 - z0;
            res = (z2 << (2*M)) + (mid << M) + z0;

            mul_karatsuba_u = res[R-1:0];
        end
    endfunction

    wire [R-1:0] p_unsigned = mul_karatsuba_u(a, b);
    wire [R-1:0] p_signed_mag = mul_karatsuba_u(tc_abs(a), tc_abs(b));
    wire         p_signed_neg = a[D-1] ^ b[D-1];
    wire [R-1:0] p_signed = p_signed_neg ? (~p_signed_mag + 1'b1) : p_signed_mag;

    assign c = signed_unsigned ? p_signed : p_unsigned;

endmodule
`default_nettype wire