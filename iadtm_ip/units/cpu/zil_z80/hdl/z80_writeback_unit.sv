//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        z80_writeback_unit.sv
//  Module:      z80_writeback_unit
//  Description:
//      Phase-1 writeback policy for register file updates from execute and
//      memory-read completion points. Includes stack (PUSH/POP/CALL/RET) writeback.
//
//  Date:        2026-06-15
//---------------------------------------------------------------------------------------
`default_nettype none
import z80_pkg::*;

module z80_writeback_unit (
    input  wire [4:0]  i_state,
    input  wire [7:0]  i_exec,
    input  wire [2:0]  i_dst_sel,
    input  wire [2:0]  i_src_sel,
    input  wire [1:0]  i_rrpair_sel,
    input  wire [7:0]  i_src_val,
    input  wire [7:0]  i_op_lo,
    input  wire [7:0]  i_op_hi,
    input  wire [7:0]  i_ld_lo,         // Latched low byte from S_MEM_RD (for LD rr,(nn))
    input  wire [7:0]  i_mem_lo,         // Latched low byte from S_STACK_RD1 (for POP)
    input  wire [7:0]  i_alu_result,
    input  wire [15:0] i_alu_result_16,
    input  wire [7:0]  i_alu_flags,
    input  wire        i_alu_write_a,
    input  wire        i_alu_write_flags,
    input  wire        i_alu_write_16,
    input  wire        i_wait_stall,
    input  wire [7:0]  i_dat,
    input  wire [7:0]  i_a_q,
    input  wire [7:0]  i_mem_wr_data,   // byte a block transfer writes (LDI/LDD flag bits 5/3)
    input  wire [7:0]  i_f_q,
    input  wire [7:0]  i_i_q,
    input  wire [7:0]  i_r_q,
    input  wire [15:0] i_sp_q,
    input  wire [15:0] i_hl_q,     // HL for LDI/LDD/LDIR/LDDR HL update
    input  wire [15:0] i_de_q,     // DE for LDI/LDD/LDIR/LDDR DE update
    input  wire [15:0] i_bc_q,     // BC for LDI/LDD/LDIR/LDDR BC decrement
    input  wire [15:0] i_ix_q,     // IX for PUSH IX / POP IX writeback
    input  wire [15:0] i_iy_q,     // IY for PUSH IY / POP IY writeback
    input  wire        i_iff1_q,
    input  wire        i_iff2_q,
    input  wire [1:0]  i_im_q,
    output logic       o_rf_we_reg,
    output logic [2:0] o_rf_we_sel,
    output logic [7:0] o_rf_we_data,
    output logic       o_rf_ex_af,        // Swap AF with AF'
    output logic       o_rf_exx,          // Swap BC, DE and HL with the shadow set
    output logic       o_rf_we_a,
    output logic [7:0] o_rf_a_data,
    output logic       o_rf_we_f,
    output logic [7:0] o_rf_f_data,
    output logic       o_rf_we_i,
    output logic [7:0] o_rf_i_data,
    output logic       o_rf_we_r,
    output logic [7:0] o_rf_r_data,
    output logic       o_rf_we_sp,
    output logic [15:0] o_rf_sp_data,
    output logic       o_rf_we_iff1,
    output logic       o_rf_iff1_data,
    output logic       o_rf_we_iff2,
    output logic       o_rf_iff2_data,
    output logic       o_rf_we_im,
    output logic [1:0] o_rf_im_data,
    output logic       o_rf_we_ix,        // IX write enable
    output logic [15:0] o_rf_ix_data,     // IX write data
    output logic       o_rf_we_iy,        // IY write enable
    output logic [15:0] o_rf_iy_data,     // IY write data
    output logic       o_rf_we_hl,        // HL atomic write enable (LDI/LDD block ops)
    output logic [15:0] o_rf_hl_data,     // HL write data
    output logic       o_rf_we_reg2,
    output logic [2:0] o_rf_we_sel2,
    output logic [7:0] o_rf_we_data2
);

    wire [7:0] v_ldi_n = i_a_q + i_mem_wr_data;   // LDI/LDD: A + the byte moved


    // Intermediate wires for block-op address arithmetic
    logic [15:0] v_hl_inc, v_hl_dec, v_de_inc, v_de_dec, v_bc_dec;
    assign v_hl_inc = i_hl_q + 16'd1;
    assign v_hl_dec = i_hl_q - 16'd1;
    assign v_de_inc = i_de_q + 16'd1;
    assign v_de_dec = i_de_q - 16'd1;
    assign v_bc_dec = i_bc_q - 16'd1;

    always @* begin
        o_rf_we_reg   = 1'b0;
        o_rf_we_sel   = 3'd0;
        o_rf_we_data  = 8'h00;
        o_rf_ex_af    = 1'b0;
        o_rf_exx      = 1'b0;
        o_rf_we_a     = 1'b0;
        o_rf_a_data   = i_a_q;
        o_rf_we_f     = 1'b0;
        o_rf_f_data   = i_f_q;
        o_rf_we_i     = 1'b0;
        o_rf_i_data   = i_i_q;
        // R increments once per M1 opcode-fetch cycle (S_FETCH and S_PREFIX).
        // With T-state gating, !i_wait_stall is true only at the last T-state
        // of those states, so R increments exactly once per M1 cycle.
        o_rf_we_r    = ((i_state == S_FETCH) || (i_state == S_PREFIX)) && !i_wait_stall;
        // Bit 7 holds; only LD R,A changes it.
        o_rf_r_data  = {i_r_q[7], i_r_q[6:0] + 7'd1};
        o_rf_we_sp    = 1'b0;
        o_rf_sp_data  = i_sp_q;
        o_rf_we_iff1  = 1'b0;
        o_rf_iff1_data = i_iff1_q;
        o_rf_we_iff2  = 1'b0;
        o_rf_iff2_data = i_iff2_q;
        o_rf_we_im    = 1'b0;
        o_rf_im_data  = i_im_q;
        o_rf_we_ix    = 1'b0;
        o_rf_ix_data  = i_ix_q;
        o_rf_we_iy    = 1'b0;
        o_rf_iy_data  = i_iy_q;
        o_rf_we_hl    = 1'b0;
        o_rf_hl_data  = 16'h0000;
        o_rf_we_reg2  = 1'b0;
        o_rf_we_sel2  = 3'd0;
        o_rf_we_data2 = 8'h00;

        if ((i_state == S_MEM_RD) && !i_wait_stall &&
            ((i_exec == X_LD_A_MEM_HL) || (i_exec == X_LD_A_MEM_NN) || (i_exec == X_LD_A_MEM_RR))) begin
            o_rf_we_a   = 1'b1;
            o_rf_a_data = i_dat;
        end

        if ((i_state == S_MEM_RD) && !i_wait_stall && (i_exec == X_LD_R_MEM_HL)) begin
            o_rf_we_reg  = 1'b1;
            o_rf_we_sel  = i_dst_sel;
            o_rf_we_data = i_dat;
        end

        // LD r,(IX/IY+d): writeback i_dat to dst_sel after memory read
        if ((i_state == S_MEM_RD) && !i_wait_stall && (i_exec == X_LD_R_IDX_D)) begin
            o_rf_we_reg  = 1'b1;
            o_rf_we_sel  = i_dst_sel;
            o_rf_we_data = i_dat;
        end

        // Indexed ALU ops: A and F written at MEM_RD completion
        if ((i_state == S_MEM_RD) && !i_wait_stall &&
            ((i_exec == X_ADD_A_IDX_D) || (i_exec == X_ADC_A_IDX_D) ||
             (i_exec == X_SUB_IDX_D)   || (i_exec == X_SBC_A_IDX_D) ||
             (i_exec == X_AND_IDX_D)   || (i_exec == X_XOR_IDX_D)   ||
             (i_exec == X_OR_IDX_D)    || (i_exec == X_CP_IDX_D))) begin
            if (i_alu_write_a) begin
                o_rf_we_a   = 1'b1;
                o_rf_a_data = i_alu_result;
            end
            if (i_alu_write_flags) begin
                o_rf_we_f   = 1'b1;
                o_rf_f_data = i_alu_flags;
            end
        end

        // Read-modify-write, BIT, digit rotate and block search: result flags from the read.
        if ((i_state == S_MEM_RD) && !i_wait_stall &&
            ((i_exec == X_INC_MEM_HL) || (i_exec == X_DEC_MEM_HL) ||
             (i_exec == X_INC_IDX_D)  || (i_exec == X_DEC_IDX_D)  ||
             (i_exec == X_RLD) || (i_exec == X_RRD) ||
             f_is_cb(i_exec) || f_is_block_cp(i_exec))) begin
            if (i_alu_write_a) begin
                o_rf_we_a   = 1'b1;
                o_rf_a_data = i_alu_result;
            end
            if (i_alu_write_flags) begin
                o_rf_we_f   = 1'b1;
                o_rf_f_data = i_alu_flags;
                if (f_is_block_cp(i_exec))
                    o_rf_f_data[2] = (v_bc_dec != 16'd0);
            end
        end

        // IN A,(n): no flags change
        if ((i_state == S_IO_RD) && !i_wait_stall && (i_exec == X_IN)) begin
            o_rf_we_a   = 1'b1;
            o_rf_a_data = i_dat;
        end

        // IN r,(C): latch i_dat into destination register at IO_RD completion
        if ((i_state == S_IO_RD) && !i_wait_stall && (i_exec == X_IN_R_C)) begin
            o_rf_we_reg  = 1'b1;
            o_rf_we_sel  = i_dst_sel;
            o_rf_we_data = i_dat;
            // Flags: S, Z, H=0, P (parity), N=0, C preserved
            o_rf_we_f    = 1'b1;
            o_rf_f_data[7] = i_dat[7];
            o_rf_f_data[6] = (i_dat == 8'h00);
            o_rf_f_data[5] = i_dat[5];
            o_rf_f_data[4] = 1'b0;
            o_rf_f_data[3] = i_dat[3];
            o_rf_f_data[2] = ~^i_dat;  // parity even
            o_rf_f_data[1] = 1'b0;
            o_rf_f_data[0] = i_f_q[0];  // C preserved
        end

        if ((i_state == S_MEM_RD) && !i_wait_stall && (i_src_sel == 3'd6)) begin
            case (i_exec)
                X_ADD_A_R, X_ADC_R, X_SUB_R, X_SBC_R, X_AND_R, X_XOR_R, X_OR_R: begin
                    if (i_alu_write_a) begin
                        o_rf_we_a   = 1'b1;
                        o_rf_a_data = i_alu_result;
                    end
                    if (i_alu_write_flags) begin
                        o_rf_we_f   = 1'b1;
                        o_rf_f_data = i_alu_flags;
                    end
                end
                X_CP_R: begin
                    if (i_alu_write_flags) begin
                        o_rf_we_f   = 1'b1;
                        o_rf_f_data = i_alu_flags;
                    end
                end
                X_INC_MEM_HL, X_DEC_MEM_HL: begin
                    if (i_alu_write_flags) begin
                        o_rf_we_f   = 1'b1;
                        o_rf_f_data = i_alu_flags;
                    end
                end
                default: begin end
            endcase
        end

        if (i_state == S_EXEC) begin
            case (i_exec)
                X_LD_R_R: begin
                    o_rf_we_reg  = 1'b1;
                    o_rf_we_sel  = i_dst_sel;
                    o_rf_we_data = i_src_val;
                end

                X_LD_R_IMM8: begin
                    o_rf_we_reg  = 1'b1;
                    o_rf_we_sel  = i_dst_sel;
                    o_rf_we_data = i_op_lo;
                end

                X_LD_RR_IMM16: begin
                    case (i_rrpair_sel)
                        2'b00: begin
                            o_rf_we_reg  = 1'b1; o_rf_we_sel  = REG_B; o_rf_we_data  = i_op_hi;
                            o_rf_we_reg2 = 1'b1; o_rf_we_sel2 = REG_C; o_rf_we_data2 = i_op_lo;
                        end
                        2'b01: begin
                            o_rf_we_reg  = 1'b1; o_rf_we_sel  = REG_D; o_rf_we_data  = i_op_hi;
                            o_rf_we_reg2 = 1'b1; o_rf_we_sel2 = REG_E; o_rf_we_data2 = i_op_lo;
                        end
                        2'b10: begin
                            o_rf_we_reg  = 1'b1; o_rf_we_sel  = REG_H; o_rf_we_data  = i_op_hi;
                            o_rf_we_reg2 = 1'b1; o_rf_we_sel2 = REG_L; o_rf_we_data2 = i_op_lo;
                        end
                        2'b11: begin
                            o_rf_we_sp = 1'b1; o_rf_sp_data = {i_op_hi, i_op_lo};
                        end
                    endcase
                end

                X_INC_RR: begin
                    if (i_alu_write_16) begin
                        case (i_rrpair_sel)
                            RRPAIR_BC: begin
                                o_rf_we_reg  = 1'b1; o_rf_we_sel  = REG_B; o_rf_we_data  = i_alu_result_16[15:8];
                                o_rf_we_reg2 = 1'b1; o_rf_we_sel2 = REG_C; o_rf_we_data2 = i_alu_result_16[7:0];
                            end
                            RRPAIR_DE: begin
                                o_rf_we_reg  = 1'b1; o_rf_we_sel  = REG_D; o_rf_we_data  = i_alu_result_16[15:8];
                                o_rf_we_reg2 = 1'b1; o_rf_we_sel2 = REG_E; o_rf_we_data2 = i_alu_result_16[7:0];
                            end
                            RRPAIR_HL: begin
                                o_rf_we_reg  = 1'b1; o_rf_we_sel  = REG_H; o_rf_we_data  = i_alu_result_16[15:8];
                                o_rf_we_reg2 = 1'b1; o_rf_we_sel2 = REG_L; o_rf_we_data2 = i_alu_result_16[7:0];
                            end
                            RRPAIR_SP: begin o_rf_we_sp = 1'b1; o_rf_sp_data = i_alu_result_16; end
                        endcase
                    end
                end

                X_DEC_RR: begin
                    if (i_alu_write_16) begin
                        case (i_rrpair_sel)
                            RRPAIR_BC: begin
                                o_rf_we_reg  = 1'b1; o_rf_we_sel  = REG_B; o_rf_we_data  = i_alu_result_16[15:8];
                                o_rf_we_reg2 = 1'b1; o_rf_we_sel2 = REG_C; o_rf_we_data2 = i_alu_result_16[7:0];
                            end
                            RRPAIR_DE: begin
                                o_rf_we_reg  = 1'b1; o_rf_we_sel  = REG_D; o_rf_we_data  = i_alu_result_16[15:8];
                                o_rf_we_reg2 = 1'b1; o_rf_we_sel2 = REG_E; o_rf_we_data2 = i_alu_result_16[7:0];
                            end
                            RRPAIR_HL: begin
                                o_rf_we_reg  = 1'b1; o_rf_we_sel  = REG_H; o_rf_we_data  = i_alu_result_16[15:8];
                                o_rf_we_reg2 = 1'b1; o_rf_we_sel2 = REG_L; o_rf_we_data2 = i_alu_result_16[7:0];
                            end
                            RRPAIR_SP: begin o_rf_we_sp = 1'b1; o_rf_sp_data = i_alu_result_16; end
                        endcase
                    end
                end

                X_ADD_HL_RR: begin
                    if (i_alu_write_16) begin
                        o_rf_we_reg  = 1'b1; o_rf_we_sel  = REG_H; o_rf_we_data  = i_alu_result_16[15:8];
                        o_rf_we_reg2 = 1'b1; o_rf_we_sel2 = REG_L; o_rf_we_data2 = i_alu_result_16[7:0];
                        if (i_alu_write_flags) begin
                            o_rf_we_f = 1'b1; o_rf_f_data = i_alu_flags;
                        end
                    end
                end

                X_LD_SP_HL: begin
                    if (i_alu_write_16) begin
                        o_rf_we_sp   = 1'b1;
                        o_rf_sp_data = i_alu_result_16;
                    end
                end

                X_LD_SP_IX: begin
                    if (i_alu_write_16) begin
                        o_rf_we_sp   = 1'b1;
                        o_rf_sp_data = i_alu_result_16;
                    end
                end

                X_LD_SP_IY: begin
                    if (i_alu_write_16) begin
                        o_rf_we_sp   = 1'b1;
                        o_rf_sp_data = i_alu_result_16;
                    end
                end

                X_DJNZ: begin
                    o_rf_we_reg  = 1'b1;
                    o_rf_we_sel  = REG_B;
                    o_rf_we_data = i_src_val - 8'd1;
                end

                X_INC_R, X_DEC_R: begin
                    o_rf_we_reg  = 1'b1;
                    o_rf_we_sel  = i_dst_sel;
                    o_rf_we_data = i_alu_result;
                    if (i_alu_write_flags) begin
                        o_rf_we_f   = 1'b1;
                        o_rf_f_data = i_alu_flags;
                    end
                end

                X_RLC_R, X_RRC_R, X_RL_R, X_RR_R,
                X_SLA_R, X_SRA_R, X_SLL_R, X_SRL_R,
                X_SLA, X_SRA, X_SRL: begin
                    if (i_dst_sel != REG_HL) begin
                        o_rf_we_reg  = 1'b1;
                        o_rf_we_sel  = i_dst_sel;
                        o_rf_we_data = i_alu_result;
                    end
                    if (i_alu_write_flags) begin
                        o_rf_we_f   = 1'b1;
                        o_rf_f_data = i_alu_flags;
                    end
                end

                X_BIT: begin
                    if (i_alu_write_flags) begin
                        o_rf_we_f   = 1'b1;
                        o_rf_f_data = i_alu_flags;
                    end
                end

                X_SET: begin
                    if (i_dst_sel != REG_HL) begin
                        o_rf_we_reg  = 1'b1;
                        o_rf_we_sel  = i_dst_sel;
                        o_rf_we_data = i_alu_result;
                    end
                end

                X_RES: begin
                    if (i_dst_sel != REG_HL) begin
                        o_rf_we_reg  = 1'b1;
                        o_rf_we_sel  = i_dst_sel;
                        o_rf_we_data = i_alu_result;
                    end
                end

                X_PUSH_RR, X_POP_RR, X_CALL, X_RET,
                X_PUSH_IX, X_PUSH_IY, X_POP_IX, X_POP_IY: begin
                    // Register updates handled in S_STACK_WR2 / S_STACK_RD2 blocks below
                end

                X_LD_HL_MEM_NN,
                X_LD_RR_MEM_NN,
                X_LD_IX_MEM_NN, X_LD_IY_MEM_NN: begin
                    // Register updates handled in S_STACK_RD2 block below
                end

                // ---------------------------------------------------------------
                // DD/FD IX/IY non-displacement ops
                // ---------------------------------------------------------------
                X_LD_IX_IMM16: begin
                    o_rf_we_ix   = 1'b1;
                    o_rf_ix_data = {i_op_hi, i_op_lo};
                end
                X_LD_IY_IMM16: begin
                    o_rf_we_iy   = 1'b1;
                    o_rf_iy_data = {i_op_hi, i_op_lo};
                end
                X_INC_IX: begin
                    if (i_alu_write_16) begin o_rf_we_ix = 1'b1; o_rf_ix_data = i_alu_result_16; end
                end
                X_DEC_IX: begin
                    if (i_alu_write_16) begin o_rf_we_ix = 1'b1; o_rf_ix_data = i_alu_result_16; end
                end
                X_INC_IY: begin
                    if (i_alu_write_16) begin o_rf_we_iy = 1'b1; o_rf_iy_data = i_alu_result_16; end
                end
                X_DEC_IY: begin
                    if (i_alu_write_16) begin o_rf_we_iy = 1'b1; o_rf_iy_data = i_alu_result_16; end
                end
                X_ADD_IX_RR: begin
                    if (i_alu_write_16) begin o_rf_we_ix = 1'b1; o_rf_ix_data = i_alu_result_16; end
                    if (i_alu_write_flags) begin o_rf_we_f = 1'b1; o_rf_f_data = i_alu_flags; end
                end
                X_ADD_IY_RR: begin
                    if (i_alu_write_16) begin o_rf_we_iy = 1'b1; o_rf_iy_data = i_alu_result_16; end
                    if (i_alu_write_flags) begin o_rf_we_f = 1'b1; o_rf_f_data = i_alu_flags; end
                end
                // ---------------------------------------------------------------
                // ED prefix ops
                // ---------------------------------------------------------------
                X_NEG: begin
                    if (i_alu_write_a)     begin o_rf_we_a = 1'b1; o_rf_a_data = i_alu_result; end
                    if (i_alu_write_flags) begin o_rf_we_f = 1'b1; o_rf_f_data = i_alu_flags;  end
                end
                X_LD_I_A: begin o_rf_we_i = 1'b1; o_rf_i_data = i_a_q; end
                X_LD_R_A: begin o_rf_we_r = 1'b1; o_rf_r_data = i_a_q; end
                X_EX_DE_HL: begin
                    o_rf_we_hl   = 1'b1; o_rf_hl_data = i_de_q;
                    o_rf_we_reg  = 1'b1; o_rf_we_sel  = REG_D; o_rf_we_data  = i_hl_q[15:8];
                    o_rf_we_reg2 = 1'b1; o_rf_we_sel2 = REG_E; o_rf_we_data2 = i_hl_q[7:0];
                end
                X_EX_AF: o_rf_ex_af = 1'b1;
                X_EXX:   o_rf_exx   = 1'b1;
                X_LD_A_I: begin
                    if (i_alu_write_a)     begin o_rf_we_a = 1'b1; o_rf_a_data = i_alu_result; end
                    if (i_alu_write_flags) begin o_rf_we_f = 1'b1; o_rf_f_data = i_alu_flags;  end
                end
                X_LD_A_R: begin
                    if (i_alu_write_a)     begin o_rf_we_a = 1'b1; o_rf_a_data = i_alu_result; end
                    if (i_alu_write_flags) begin o_rf_we_f = 1'b1; o_rf_f_data = i_alu_flags;  end
                end
                X_ADC_HL_RR: begin
                    if (i_alu_write_16) begin
                        o_rf_we_reg  = 1'b1; o_rf_we_sel  = REG_H; o_rf_we_data  = i_alu_result_16[15:8];
                        o_rf_we_reg2 = 1'b1; o_rf_we_sel2 = REG_L; o_rf_we_data2 = i_alu_result_16[7:0];
                    end
                    if (i_alu_write_flags) begin o_rf_we_f = 1'b1; o_rf_f_data = i_alu_flags; end
                end
                X_SBC_HL_RR: begin
                    if (i_alu_write_16) begin
                        o_rf_we_reg  = 1'b1; o_rf_we_sel  = REG_H; o_rf_we_data  = i_alu_result_16[15:8];
                        o_rf_we_reg2 = 1'b1; o_rf_we_sel2 = REG_L; o_rf_we_data2 = i_alu_result_16[7:0];
                    end
                    if (i_alu_write_flags) begin o_rf_we_f = 1'b1; o_rf_f_data = i_alu_flags; end
                end
                X_IM: begin
                    o_rf_we_im   = 1'b1;
                    o_rf_im_data = i_src_sel[1:0];  // src_sel encodes mode (0/1/2)
                end
                X_EI: begin
                    // Enable interrupts; actual gate opens after the NEXT instruction
                    // (EI delay enforced in z80.sv via r_ei_delay_q)
                    o_rf_we_iff1 = 1'b1; o_rf_iff1_data = 1'b1;
                    o_rf_we_iff2 = 1'b1; o_rf_iff2_data = 1'b1;
                end
                X_DI: begin
                    // Disable interrupts immediately
                    o_rf_we_iff1 = 1'b1; o_rf_iff1_data = 1'b0;
                    o_rf_we_iff2 = 1'b1; o_rf_iff2_data = 1'b0;
                end
                // RETI/RETN: PC and SP handled in S_STACK_RD2 block; nothing at S_EXEC
                X_RETI, X_RETN: begin end
                X_LD_MEM_NN_RR, X_LD_MEM_NN_IX, X_LD_MEM_NN_IY: begin
                    // Writeback complete via S_STACK_WR1/2; no register update needed here
                end
                // LD r,(IX/IY+d): writeback handled via S_MEM_RD i_dat path above
                X_LD_R_IDX_D: begin end
                // ALU ops with (IX/IY+d): A and F written in S_MEM_RD via i_alu_write_a path
                X_ADD_A_IDX_D, X_ADC_A_IDX_D, X_SUB_IDX_D, X_SBC_A_IDX_D,
                X_AND_IDX_D, X_XOR_IDX_D, X_OR_IDX_D: begin end
                X_CP_IDX_D: begin end

                default: begin
                    if (i_alu_write_a) begin
                        o_rf_we_a   = 1'b1;
                        o_rf_a_data = i_alu_result;
                    end
                    if (i_alu_write_flags) begin
                        o_rf_we_f   = 1'b1;
                        o_rf_f_data = i_alu_flags;
                    end
                end
            endcase
        end

        // Maskable INT: clear IFF1 and IFF2 as the acknowledge ends (in IM 0 the instruction
        // on the bus need not push anything)
        if ((i_state == S_INT_ACK) && !i_wait_stall && f_is_int_ack(i_exec)) begin
            o_rf_we_iff1 = 1'b1; o_rf_iff1_data = 1'b0;
            o_rf_we_iff2 = 1'b1; o_rf_iff2_data = 1'b0;
        end

        // Stack write completion (PUSH/CALL/LD(nn)IX/IY): SP -= 2 for stack pushes
        if ((i_state == S_STACK_WR2) && !i_wait_stall) begin
            if ((i_exec == X_PUSH_RR)  || (i_exec == X_CALL)    ||
                (i_exec == X_PUSH_IX)  || (i_exec == X_PUSH_IY) ||
                (i_exec == X_CALL_CC)  || (i_exec == X_RST)     ||
                f_is_int_ack(i_exec)   || (i_exec == X_INT_NMI)) begin
                o_rf_we_sp   = 1'b1;
                o_rf_sp_data = i_sp_q - 16'd2;
            end
            // EX (SP),rr: the bytes read from the stack go to the register once written back
            if (i_exec == X_EX_SP_HL) begin
                o_rf_we_hl = 1'b1; o_rf_hl_data = {i_op_hi, i_op_lo};
            end
            if (i_exec == X_EX_SP_IX) begin
                o_rf_we_ix = 1'b1; o_rf_ix_data = {i_op_hi, i_op_lo};
            end
            if (i_exec == X_EX_SP_IY) begin
                o_rf_we_iy = 1'b1; o_rf_iy_data = {i_op_hi, i_op_lo};
            end
            // NMI: save IFF1 into IFF2, clear IFF1 (RETN restores via IFF1←IFF2)
            if (i_exec == X_INT_NMI) begin
                o_rf_we_iff1 = 1'b1; o_rf_iff1_data = 1'b0;
                o_rf_we_iff2 = 1'b1; o_rf_iff2_data = i_iff1_q;
            end
        end

        // LDI/LDD/LDIR/LDDR: update DE and set flags at S_MEM_WR
        if ((i_state == S_MEM_WR) && !i_wait_stall) begin
            if ((i_exec == X_LDI) || (i_exec == X_LDIR)) begin
                // Write DE++
                o_rf_we_reg  = 1'b1; o_rf_we_sel  = REG_D; o_rf_we_data  = v_de_inc[15:8];
                o_rf_we_reg2 = 1'b1; o_rf_we_sel2 = REG_E; o_rf_we_data2 = v_de_inc[7:0];
                // Flags: P/V set if BC-1 != 0, H=0, N=0
                o_rf_we_f      = 1'b1;
                o_rf_f_data    = i_f_q;
                o_rf_f_data[2] = (v_bc_dec != 16'd0);
                o_rf_f_data[4] = 1'b0;
                o_rf_f_data[1] = 1'b0;
                // Undocumented: bits 5 and 3 are bits 1 and 3 of A + the byte moved.
                o_rf_f_data[5] = v_ldi_n[1];
                o_rf_f_data[3] = v_ldi_n[3];
            end else if ((i_exec == X_LDD) || (i_exec == X_LDDR)) begin
                // Write DE--
                o_rf_we_reg  = 1'b1; o_rf_we_sel  = REG_D; o_rf_we_data  = v_de_dec[15:8];
                o_rf_we_reg2 = 1'b1; o_rf_we_sel2 = REG_E; o_rf_we_data2 = v_de_dec[7:0];
                o_rf_we_f      = 1'b1;
                o_rf_f_data    = i_f_q;
                o_rf_f_data[2] = (v_bc_dec != 16'd0);
                o_rf_f_data[4] = 1'b0;
                o_rf_f_data[1] = 1'b0;
                // Undocumented: bits 5 and 3 are bits 1 and 3 of A + the byte moved.
                o_rf_f_data[5] = v_ldi_n[1];
                o_rf_f_data[3] = v_ldi_n[3];
            end
        end

        // S_LDI_WB: write HL±1 and BC-- for block move ops
        if ((i_state == S_LDI_WB) && !i_wait_stall) begin
            o_rf_we_hl   = 1'b1;
            o_rf_hl_data = f_block_inc(i_exec) ? v_hl_inc : v_hl_dec;
            if (f_is_block_in(i_exec) || f_is_block_out(i_exec)) begin
                // Block I/O counts in B alone: Z when B reaches 0, N set.
                o_rf_we_reg    = 1'b1; o_rf_we_sel = REG_B; o_rf_we_data = i_bc_q[15:8] - 8'd1;
                o_rf_we_f      = 1'b1;
                o_rf_f_data    = i_f_q;
                o_rf_f_data[6] = (i_bc_q[15:8] == 8'd1);
                o_rf_f_data[1] = 1'b1;
            end else begin
                // BC-- for block move and search
                o_rf_we_reg  = 1'b1; o_rf_we_sel  = REG_B; o_rf_we_data  = v_bc_dec[15:8];
                o_rf_we_reg2 = 1'b1; o_rf_we_sel2 = REG_C; o_rf_we_data2 = v_bc_dec[7:0];
            end
        end

        // Stack read completion (POP/RET/POP IX/IY): SP += 2; write register pair for POP
        // i_dat   = high byte currently on bus (from SP+1, during S_STACK_RD2)
        // i_op_lo = low byte latched from S_STACK_RD1 (from SP) / i_mem_lo
        if ((i_state == S_STACK_RD2) && !i_wait_stall) begin
            if ((i_exec == X_POP_RR)  || (i_exec == X_RET)  || (i_exec == X_RET_CC) ||
                (i_exec == X_RETI)    || (i_exec == X_RETN)  ||
                (i_exec == X_POP_IX)  || (i_exec == X_POP_IY)) begin
                o_rf_we_sp   = 1'b1;
                o_rf_sp_data = i_sp_q + 16'd2;
            end
            // RETI/RETN: restore IFF1 from saved IFF2
            if ((i_exec == X_RETI) || (i_exec == X_RETN)) begin
                o_rf_we_iff1 = 1'b1; o_rf_iff1_data = i_iff2_q;
            end
            if (i_exec == X_LD_HL_MEM_NN) begin
                o_rf_we_reg  = 1'b1; o_rf_we_sel  = REG_H; o_rf_we_data  = i_dat;
                o_rf_we_reg2 = 1'b1; o_rf_we_sel2 = REG_L; o_rf_we_data2 = i_ld_lo;
            end
            if (i_exec == X_LD_RR_MEM_NN) begin
                // ED LD rr,(nn): high byte in i_dat (from S_STACK_RD2), low byte in i_ld_lo (from S_MEM_RD)
                case (i_rrpair_sel)
                    2'd0: begin  // LD BC,(nn)
                        o_rf_we_reg  = 1'b1; o_rf_we_sel  = REG_B; o_rf_we_data  = i_dat;
                        o_rf_we_reg2 = 1'b1; o_rf_we_sel2 = REG_C; o_rf_we_data2 = i_ld_lo;
                    end
                    2'd1: begin  // LD DE,(nn)
                        o_rf_we_reg  = 1'b1; o_rf_we_sel  = REG_D; o_rf_we_data  = i_dat;
                        o_rf_we_reg2 = 1'b1; o_rf_we_sel2 = REG_E; o_rf_we_data2 = i_ld_lo;
                    end
                    2'd2: begin  // LD HL,(nn)
                        o_rf_we_reg  = 1'b1; o_rf_we_sel  = REG_H; o_rf_we_data  = i_dat;
                        o_rf_we_reg2 = 1'b1; o_rf_we_sel2 = REG_L; o_rf_we_data2 = i_ld_lo;
                    end
                    2'd3: begin  // LD SP,(nn)
                        o_rf_we_sp = 1'b1; o_rf_sp_data = {i_dat, i_ld_lo};
                    end
                endcase
            end
            if (i_exec == X_LD_IX_MEM_NN) begin
                // DD 2A: high byte in i_dat (from S_STACK_RD2), low byte in i_ld_lo (from S_MEM_RD)
                o_rf_we_ix   = 1'b1;
                o_rf_ix_data = {i_dat, i_ld_lo};
            end
            if (i_exec == X_LD_IY_MEM_NN) begin
                // FD 2A: high byte in i_dat (from S_STACK_RD2), low byte in i_ld_lo (from S_MEM_RD)
                o_rf_we_iy   = 1'b1;
                o_rf_iy_data = {i_dat, i_ld_lo};
            end
            if (i_exec == X_POP_IX) begin
                // POP IX: high=i_dat, low=i_mem_lo (= r_op_lo_q from S_STACK_RD1)
                o_rf_we_ix   = 1'b1;
                o_rf_ix_data = {i_dat, i_mem_lo};
            end
            if (i_exec == X_POP_IY) begin
                o_rf_we_iy   = 1'b1;
                o_rf_iy_data = {i_dat, i_mem_lo};
            end
            if (i_exec == X_POP_RR) begin
                case (i_rrpair_sel)
                    2'd0: begin  // POP BC
                        o_rf_we_reg  = 1'b1; o_rf_we_sel  = REG_B; o_rf_we_data  = i_dat;
                        o_rf_we_reg2 = 1'b1; o_rf_we_sel2 = REG_C; o_rf_we_data2 = i_op_lo;
                    end
                    2'd1: begin  // POP DE
                        o_rf_we_reg  = 1'b1; o_rf_we_sel  = REG_D; o_rf_we_data  = i_dat;
                        o_rf_we_reg2 = 1'b1; o_rf_we_sel2 = REG_E; o_rf_we_data2 = i_op_lo;
                    end
                    2'd2: begin  // POP HL
                        o_rf_we_reg  = 1'b1; o_rf_we_sel  = REG_H; o_rf_we_data  = i_dat;
                        o_rf_we_reg2 = 1'b1; o_rf_we_sel2 = REG_L; o_rf_we_data2 = i_op_lo;
                    end
                    2'd3: begin  // POP AF
                        o_rf_we_a = 1'b1; o_rf_a_data = i_dat;
                        o_rf_we_f = 1'b1; o_rf_f_data = i_op_lo;
                    end
                endcase
            end
            // X_RET: PC restored in z80.sv; only SP needs updating here
        end
    end

endmodule : z80_writeback_unit
`default_nettype wire
