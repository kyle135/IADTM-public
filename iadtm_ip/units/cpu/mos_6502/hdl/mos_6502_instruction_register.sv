//------------------------------------------------------------------------------
// Module: mos_6502_instruction_register
// Description: Latches current opcode.
//------------------------------------------------------------------------------
`default_nettype wire
module mos_6502_instruction_register
#(
    parameter int D = 8
) (
    input  wire         i_clk,
    input  wire         i_rst_n,
    input  wire         i_load,
    input  wire [D-1:0] i_data,
    output reg  [D-1:0] o_opcode,
    output reg          o_ir_valid
);

    always @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n) begin
            o_opcode   <= '0;
            o_ir_valid <= 1'b0;
        end else if (i_load) begin
            o_opcode   <= i_data;
            o_ir_valid <= 1'b1;
        end

endmodule : mos_6502_instruction_register
`default_nettype wire
