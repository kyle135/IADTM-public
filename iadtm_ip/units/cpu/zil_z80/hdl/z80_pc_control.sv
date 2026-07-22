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
    input  wire  [ 6:0] i_exec,              // Execution class from instruction decode (7 bits)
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

        case (i_ir)
            8'h20: w_cond_true = ~i_f[6]; // JR NZ,e
            8'h28: w_cond_true =  i_f[6]; // JR Z,e
            8'h30: w_cond_true = ~i_f[0]; // JR NC,e
            8'h38: w_cond_true =  i_f[0]; // JR C,e

            8'hC2: w_cond_true = ~i_f[6]; // JP NZ,nn
            8'hCA: w_cond_true =  i_f[6]; // JP Z,nn
            8'hD2: w_cond_true = ~i_f[0]; // JP NC,nn
            8'hDA: w_cond_true =  i_f[0]; // JP C,nn
            8'hE2: w_cond_true = ~i_f[2]; // JP PO,nn
            8'hEA: w_cond_true =  i_f[2]; // JP PE,nn
            8'hF2: w_cond_true = ~i_f[7]; // JP P,nn
            8'hFA: w_cond_true =  i_f[7]; // JP M,nn

            default: begin
            end
        endcase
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

            X_RST: begin
                // RST encodes target address in opcode bits [5:3]
                // Target = (opcode[5:3] << 3) = one of: 0x00, 0x08, 0x10, 0x18, 0x20, 0x28, 0x30, 0x38
                o_pc_we = 1'b1;
                o_pc_next = {10'b0, i_ir[5:3], 3'b0};
            end

            default: begin
            end
        endcase
    end

endmodule : z80_pc_control
`default_nettype wire
