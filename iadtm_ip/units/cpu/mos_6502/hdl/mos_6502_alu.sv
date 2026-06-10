//------------------------------------------------------------------------------
// Module: mos_6502_alu
// Description: 8-bit ALU stub with NZCV outputs.
//------------------------------------------------------------------------------
`default_nettype wire
module mos_6502_alu
#(
    parameter int D = 8
) (
    input  wire [D-1:0] i_a,
    input  wire [D-1:0] i_b,
    input  wire         i_carry,
    input  wire [3:0]   i_op,
    output reg  [D-1:0] o_y,
    output wire         o_n,
    output wire         o_z,
    output reg          o_c,
    output reg          o_v
);

    reg [D:0] sum_ext;

    always @* begin
        o_y     = i_a;
        o_c     = 1'b0;
        o_v     = 1'b0;
        sum_ext = '0;

        case (i_op)
            4'h0: begin // pass A
                o_y = i_a;
            end
            4'h1: begin // ADC-style add (binary only placeholder)
                sum_ext = {1'b0, i_a} + {1'b0, i_b} + D'(i_carry);
                o_y     = sum_ext[D-1:0];
                o_c     = sum_ext[D];
                o_v     = (~(i_a[D-1] ^ i_b[D-1])) & (i_a[D-1] ^ o_y[D-1]);
            end
            4'h2: begin // SBC-style subtract placeholder
                sum_ext = {1'b0, i_a} - {1'b0, i_b} - D'(~i_carry);
                o_y     = sum_ext[D-1:0];
                o_c     = ~sum_ext[D];
                o_v     = (i_a[D-1] ^ i_b[D-1]) & (i_a[D-1] ^ o_y[D-1]);
            end
            4'h3: o_y = i_a & i_b;
            4'h4: o_y = i_a | i_b;
            4'h5: o_y = i_a ^ i_b;
            4'h6: o_y = i_b;
            default: begin
                o_y = i_a;
            end
        endcase
    end

    assign o_n = o_y[D-1];
    assign o_z = (o_y == '0);

endmodule : mos_6502_alu
`default_nettype wire
