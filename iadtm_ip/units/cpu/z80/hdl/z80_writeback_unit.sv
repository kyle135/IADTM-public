//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        z80_writeback_unit.sv
//  Module:      z80_writeback_unit
//  Description:
//      Phase-1 writeback policy for register file updates from execute and
//      memory-read completion points.
//
//  Date:        2026-06-15
//---------------------------------------------------------------------------------------
`default_nettype none
import z80_pkg::*;

module z80_writeback_unit (
    input  wire [3:0]  i_state,
    input  wire [5:0]  i_exec,             // 6-bit execution class
    input  wire [2:0]  i_dst_sel,
    input  wire [2:0]  i_src_sel,
    input  wire [1:0]  i_rrpair_sel,       // 16-bit register pair selector
    input  wire [7:0]  i_src_val,
    input  wire [7:0]  i_op_lo,
    input  wire [7:0]  i_op_hi,            // High byte of operand (for 16-bit immediates)
    input  wire [7:0]  i_alu_result,
    input  wire [15:0] i_alu_result_16,    // 16-bit ALU result
    input  wire [7:0]  i_alu_flags,
    input  wire        i_alu_write_a,
    input  wire        i_alu_write_flags,
    input  wire        i_alu_write_16,     // 16-bit result valid flag
    input  wire        i_wait_stall,
    input  wire [7:0]  i_dat,
    input  wire [7:0]  i_a_q,
    input  wire [7:0]  i_f_q,
    input  wire [7:0]  i_i_q,
    input  wire [7:0]  i_r_q,
    input  wire [15:0] i_sp_q,
    input  wire        i_iff1_q,
    input  wire        i_iff2_q,
    input  wire [1:0]  i_im_q,
    output logic       o_rf_we_reg,
    output logic [2:0] o_rf_we_sel,
    output logic [7:0] o_rf_we_data,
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
    output logic [1:0] o_rf_im_data
);

    always @* begin
        o_rf_we_reg = 1'b0;
        o_rf_we_sel = 3'd0;
        o_rf_we_data = 8'h00;
        o_rf_we_a = 1'b0;
        o_rf_a_data = i_a_q;
        o_rf_we_f = 1'b0;
        o_rf_f_data = i_f_q;
        o_rf_we_i = 1'b0;
        o_rf_i_data = i_i_q;
        o_rf_we_r = 1'b1;
        o_rf_r_data = i_r_q + 8'd1;
        o_rf_we_sp = 1'b0;
        o_rf_sp_data = i_sp_q;
        o_rf_we_iff1 = 1'b0;
        o_rf_iff1_data = i_iff1_q;
        o_rf_we_iff2 = 1'b0;
        o_rf_iff2_data = i_iff2_q;
        o_rf_we_im = 1'b0;
        o_rf_im_data = i_im_q;

        if ((i_state == S_MEM_RD) && !i_wait_stall &&
            ((i_exec == X_LD_A_MEM_HL) || (i_exec == X_LD_A_MEM_NN))) begin
            o_rf_we_a = 1'b1;
            o_rf_a_data = i_dat;
        end

        if ((i_state == S_MEM_RD) && !i_wait_stall && (i_exec == X_LD_R_MEM_HL)) begin
            o_rf_we_reg = 1'b1;
            o_rf_we_sel = i_dst_sel;
            o_rf_we_data = i_dat;
        end

        if ((i_state == S_MEM_RD) && !i_wait_stall && (i_src_sel == 3'd6)) begin
            case (i_exec)
                X_ADD_A_R,
                X_SUB_R,
                X_AND_R,
                X_XOR_R,
                X_OR_R: begin
                    if (i_alu_write_a) begin
                        o_rf_we_a = 1'b1;
                        o_rf_a_data = i_alu_result;
                    end

                    if (i_alu_write_flags) begin
                        o_rf_we_f = 1'b1;
                        o_rf_f_data = i_alu_flags;
                    end
                end

                X_CP_R: begin
                    if (i_alu_write_flags) begin
                        o_rf_we_f = 1'b1;
                        o_rf_f_data = i_alu_flags;
                    end
                end

                X_INC_MEM_HL,
                X_DEC_MEM_HL: begin
                    if (i_alu_write_flags) begin
                        o_rf_we_f = 1'b1;
                        o_rf_f_data = i_alu_flags;
                    end
                end

                default: begin
                end
            endcase
        end

        if (i_state == S_EXEC) begin
            case (i_exec)
                X_LD_R_R: begin
                    o_rf_we_reg = 1'b1;
                    o_rf_we_sel = i_dst_sel;
                    o_rf_we_data = i_src_val;
                end

                X_LD_R_IMM8: begin
                    o_rf_we_reg = 1'b1;
                    o_rf_we_sel = i_dst_sel;
                    o_rf_we_data = i_op_lo;
                end

                X_LD_RR_IMM16: begin
                    // Load 16-bit immediate into register pair (low byte written here, high byte next cycle)
                    case (i_rrpair_sel)
                        2'b00: begin o_rf_we_reg = 1'b1; o_rf_we_sel = REG_C; o_rf_we_data = i_op_lo; end  // BC
                        2'b01: begin o_rf_we_reg = 1'b1; o_rf_we_sel = REG_E; o_rf_we_data = i_op_lo; end  // DE
                        2'b10: begin o_rf_we_reg = 1'b1; o_rf_we_sel = REG_L; o_rf_we_data = i_op_lo; end  // HL
                        2'b11: begin o_rf_we_sp = 1'b1; o_rf_sp_data = {i_op_hi, i_op_lo}; end              // SP (both bytes at once)
                    endcase
                end

                X_INC_RR: begin
                    // 16-bit increment: write result to register pair
                    if (i_alu_write_16) begin
                        case (i_rrpair_sel)
                            RRPAIR_BC: begin
                                o_rf_we_reg = 1'b1;
                                o_rf_we_sel = REG_B;
                                o_rf_we_data = i_alu_result_16[15:8];  // High byte to B
                                // Low byte (C) would need second write in real impl
                            end
                            RRPAIR_DE: begin
                                o_rf_we_reg = 1'b1;
                                o_rf_we_sel = REG_D;
                                o_rf_we_data = i_alu_result_16[15:8];  // High byte to D
                            end
                            RRPAIR_HL: begin
                                o_rf_we_reg = 1'b1;
                                o_rf_we_sel = REG_H;
                                o_rf_we_data = i_alu_result_16[15:8];  // High byte to H
                            end
                            RRPAIR_SP: begin
                                o_rf_we_sp = 1'b1;
                                o_rf_sp_data = i_alu_result_16;  // Full 16-bit SP
                            end
                        endcase
                    end
                end

                X_DEC_RR: begin
                    // 16-bit decrement: write result to register pair
                    if (i_alu_write_16) begin
                        case (i_rrpair_sel)
                            RRPAIR_BC: begin
                                o_rf_we_reg = 1'b1;
                                o_rf_we_sel = REG_B;
                                o_rf_we_data = i_alu_result_16[15:8];  // High byte to B
                            end
                            RRPAIR_DE: begin
                                o_rf_we_reg = 1'b1;
                                o_rf_we_sel = REG_D;
                                o_rf_we_data = i_alu_result_16[15:8];  // High byte to D
                            end
                            RRPAIR_HL: begin
                                o_rf_we_reg = 1'b1;
                                o_rf_we_sel = REG_H;
                                o_rf_we_data = i_alu_result_16[15:8];  // High byte to H
                            end
                            RRPAIR_SP: begin
                                o_rf_we_sp = 1'b1;
                                o_rf_sp_data = i_alu_result_16;  // Full 16-bit SP
                            end
                        endcase
                    end
                end

                X_ADD_HL_RR: begin
                    // 16-bit addition: HL = HL + rr
                    if (i_alu_write_16) begin
                        o_rf_we_reg = 1'b1;
                        o_rf_we_sel = REG_H;
                        o_rf_we_data = i_alu_result_16[15:8];  // High byte to H
                        // Low byte (L) would need second write in real impl
                        if (i_alu_write_flags) begin
                            o_rf_we_f = 1'b1;
                            o_rf_f_data = i_alu_flags;
                        end
                    end
                end

                X_LD_SP_HL: begin
                    // Load SP from HL
                    if (i_alu_write_16) begin
                        o_rf_we_sp = 1'b1;
                        o_rf_sp_data = i_alu_result_16;
                    end
                end

                X_DJNZ: begin
                    o_rf_we_reg = 1'b1;
                    o_rf_we_sel = REG_B;
                    o_rf_we_data = i_src_val - 8'd1;
                end

                X_INC_R,
                X_DEC_R: begin
                    o_rf_we_reg = 1'b1;
                    o_rf_we_sel = i_dst_sel;
                    o_rf_we_data = i_alu_result;
                    if (i_alu_write_flags) begin
                        o_rf_we_f = 1'b1;
                        o_rf_f_data = i_alu_flags;
                    end
                end

                // CB-prefix rotate/shift operations
                X_RLC_R, X_RRC_R, X_RL_R, X_RR_R,
                X_SLA_R, X_SRA_R, X_SRL_R,
                X_SLA, X_SRA, X_SRL: begin
                    // For registers (not (HL)), write result back
                    if (i_dst_sel != REG_HL) begin
                        o_rf_we_reg = 1'b1;
                        o_rf_we_sel = i_dst_sel;
                        o_rf_we_data = i_alu_result;
                    end
                    // For (HL), would require memory write (deferred)
                    if (i_alu_write_flags) begin
                        o_rf_we_f = 1'b1;
                        o_rf_f_data = i_alu_flags;
                    end
                end

                // CB-prefix bit operations
                X_BIT: begin
                    // BIT only affects flags, doesn't write register
                    if (i_alu_write_flags) begin
                        o_rf_we_f = 1'b1;
                        o_rf_f_data = i_alu_flags;
                    end
                end

                X_SET: begin
                    // SET writes result to register or memory
                    if (i_dst_sel != REG_HL) begin
                        o_rf_we_reg = 1'b1;
                        o_rf_we_sel = i_dst_sel;
                        o_rf_we_data = i_alu_result;
                    end
                    // For (HL), would require memory write (deferred)
                end

                X_RES: begin
                    // RES writes result to register or memory
                    if (i_dst_sel != REG_HL) begin
                        o_rf_we_reg = 1'b1;
                        o_rf_we_sel = i_dst_sel;
                        o_rf_we_data = i_alu_result;
                    end
                    // For (HL), would require memory write (deferred)
                end

                // Stack and control operations (stubs for now)
                X_PUSH_RR, X_POP_RR, X_CALL, X_RET: begin
                    // Full multi-cycle stack management deferred to next phase
                    o_rf_we_sp = 1'b1;
                    o_rf_sp_data = i_sp_q;  // No-op for now
                end

                default: begin
                    if (i_alu_write_a) begin
                        o_rf_we_a = 1'b1;
                        o_rf_a_data = i_alu_result;
                    end

                    if (i_alu_write_flags) begin
                        o_rf_we_f = 1'b1;
                        o_rf_f_data = i_alu_flags;
                    end
                end
            endcase
        end
    end

endmodule : z80_writeback_unit
`default_nettype wire
