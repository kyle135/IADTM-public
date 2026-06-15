//---------------------------------------------------------------------------------------
//  File:        z80_pc_control.sv
//  Module:      z80_pc_control
//  Description:
//      Phase-1 PC update helper for control-flow execution classes.
//---------------------------------------------------------------------------------------
`default_nettype none
import z80_pkg::*;
module z80_pc_control (
    input  wire [4:0]  i_exec,
    input  wire [15:0] i_pc,
    input  wire [7:0]  i_op_lo,
    input  wire [7:0]  i_op_hi,
    output logic       o_pc_we,
    output logic [15:0] o_pc_next
);

    always @* begin
        o_pc_we = 1'b0;
        o_pc_next = i_pc;

        case (i_exec)
            X_JP: begin
                o_pc_we = 1'b1;
                o_pc_next = {i_op_hi, i_op_lo};
            end

            X_JR: begin
                o_pc_we = 1'b1;
                o_pc_next = i_pc + {{8{i_op_lo[7]}}, i_op_lo};
            end

            default: begin
            end
        endcase
    end

endmodule : z80_pc_control
`default_nettype wire
