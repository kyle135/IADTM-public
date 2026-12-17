// Author: Kyle D. Gilsdorf
`default_nettype wire
module behavioral_multiply
#(
    parameter integer D = 32,
    parameter integer R = 2*D
) (
    input  wire [D-1:0] a,
    input  wire [D-1:0] b,
    input  wire         signed_unsigned,
    output wire [R-1:0] c
);

    wire signed [R-1:0] prod_s = $signed(a) * $signed(b);
    wire        [R-1:0] prod_u = a * b;

    assign c = signed_unsigned ? prod_s : prod_u;

endmodule
`default_nettype wire