// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  File:        z80_pc_control.sv
//  Module:      z80_pc_control
//  Description:
//      Phase-1 PC update helper for control-flow execution classes.
//---------------------------------------------------------------------------------------
`default_nettype none
import z80_pkg::*;
module z80_pc_control
(
    input  wire  [ 7:0] i_exec,              // Execution class from instruction decode (7 bits)
    input  wire  [ 7:0] i_ir,                // Latched instruction opcode
    input  wire  [15:0] i_hl,                // Current HL register value (for JP (HL))
    input  wire  [15:0] i_ix,                // Current IX register value (for JP (IX))
    input  wire  [15:0] i_iy,                // Current IY register value (for JP (IY))
    input  wire  [ 7:0] i_b,                 // Current B register value (for DJNZ)
    input  wire  [ 7:0] i_f,                 // Current F register value (for conditional jumps)
    input  wire  [15:0] i_pc,                // Current PC value (for relative jumps)
    input  wire  [ 7:0] i_op_lo,             // Low byte of current instruction operand (for relative jumps and absolute jump address)
    input  wire  [ 7:0] i_op_hi,             // High byte of current instruction operand (for absolute jump address)
    output logic        o_pc_we,             // PC write enable for control-flow instructions
    output logic [15:0] o_pc_next           // Next PC value for control-flow instructions
);

    //-----------------------------------------------------------------------------------
    // Intenral signals
    //-----------------------------------------------------------------------------------
    logic w_cond_true;

    //-----------------------------------------------------------------------------------
    // Contiuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    always @* begin
        w_cond_true = 1'b0;

        // JR cc encodes its four conditions in two bits; JP cc encodes all eight in three.
        w_cond_true = (i_exec == X_JR_CC) ? f_cc_true({1'b0, i_ir[4:3]}, i_f)
                                          : f_cc_true(i_ir[5:3], i_f);
    end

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

            X_DJNZ: begin
                if (i_b != 8'h01) begin
                    o_pc_we = 1'b1;
                    o_pc_next = i_pc + {{8{i_op_lo[7]}}, i_op_lo};
                end
            end

            X_JP_HL: begin
                o_pc_we = 1'b1;
                o_pc_next = i_hl;
            end

            X_JP_IX: begin
                o_pc_we = 1'b1;
                o_pc_next = i_ix;
            end

            X_JP_IY: begin
                o_pc_we = 1'b1;
                o_pc_next = i_iy;
            end

            X_JP_CC: begin
                if (w_cond_true) begin
                    o_pc_we = 1'b1;
                    o_pc_next = {i_op_hi, i_op_lo};
                end
            end

            X_JR_CC: begin
                if (w_cond_true) begin
                    o_pc_we = 1'b1;
                    o_pc_next = i_pc + {{8{i_op_lo[7]}}, i_op_lo};
                end
            end

            default: begin
            end
        endcase
    end

endmodule : z80_pc_control
`default_nettype wire
