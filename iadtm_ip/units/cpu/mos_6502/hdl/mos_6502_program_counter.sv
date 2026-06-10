//------------------------------------------------------------------------------
// Module: mos_6502_program_counter
// Description: Program counter stub for 6502 core.
//------------------------------------------------------------------------------
`default_nettype wire
module mos_6502_program_counter
#(
    parameter int A = 16
) (
    input  wire         i_clk,
    input  wire         i_rst_n,
    input  wire         i_inc,
    input  wire         i_load,
    input  wire [A-1:0] i_next_pc,
    output reg  [A-1:0] o_pc
);

    always @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n)
            o_pc <= A'(16'hFFFC);
        else if (i_load)
            o_pc <= i_next_pc;
        else if (i_inc)
            o_pc <= o_pc + A'(16'd1);

endmodule : mos_6502_program_counter
`default_nettype wire
