// Author: Kyle D. Gilsdorf
`default_nettype wire
module dadda_multiplier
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

    function automatic [R-1:0] mul_dadda_u;
        input [D-1:0] x;
        input [D-1:0] y;
        integer i;
        reg [R-1:0] pp;
        reg [R-1:0] sum;
        reg [R-1:0] carry;
        reg [R-1:0] s1;
        reg [R-1:0] c1;
        reg [R-1:0] s2;
        reg [R-1:0] c2;
        reg [R-1:0] pp1;
        begin
            sum = {R{1'b0}};
            carry = {R{1'b0}};

            for (i = 0; i < D; i = i + 2) begin
                pp = y[i] ? ({{(R-D){1'b0}}, x} << i) : {R{1'b0}};
                if (i + 1 < D)
                    pp1 = y[i+1] ? ({{(R-D){1'b0}}, x} << (i+1)) : {R{1'b0}};
                else
                    pp1 = {R{1'b0}};

                // Stage A compression (pp, pp1, carry).
                s1 = pp ^ pp1 ^ carry;
                c1 = ((pp & pp1) | (pp & carry) | (pp1 & carry)) << 1;

                // Stage B compression (sum, s1, c1).
                s2 = sum ^ s1 ^ c1;
                c2 = ((sum & s1) | (sum & c1) | (s1 & c1)) << 1;

                sum = s2;
                carry = c2;
            end

            sum = sum + carry;
            mul_dadda_u = sum;
        end
    endfunction

    wire [R-1:0] p_unsigned = mul_dadda_u(a, b);
    wire [R-1:0] p_signed_mag = mul_dadda_u(tc_abs(a), tc_abs(b));
    wire         p_signed_neg = a[D-1] ^ b[D-1];
    wire [R-1:0] p_signed = p_signed_neg ? (~p_signed_mag + 1'b1) : p_signed_mag;

    assign c = signed_unsigned ? p_signed : p_unsigned;

endmodule
`default_nettype wire