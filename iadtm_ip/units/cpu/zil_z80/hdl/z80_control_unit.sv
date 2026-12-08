//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        z80_control_unit.sv
//  Module:      z80_control_unit
//  Description:
//      Phase-1 control sequencing for Z80 scaffold. Computes next-state and
//      next-latched control/context values.
//---------------------------------------------------------------------------------------
`default_nettype none
import z80_pkg::*;
module z80_control_unit
(
    input  wire  [ 4:0] i_state,            // Current control state
    input  wire  [ 7:0] i_exec,             // Current execution class
    input  wire  [ 7:0] i_ir,               // Latched instruction register value
    input  wire  [ 7:0] i_prefix,           // Latched prefix register value
    input  wire  [15:0] i_pc,               // Latched program counter value
    input  wire  [ 7:0] i_dat,              // Latched data bus value
    input  wire  [ 2:0] i_dst_sel,          // Latched destination select value
    input  wire  [ 2:0] i_src_sel,          // Latched source select value 
    input  wire  [ 1:0] i_op_bytes,         // Latched operand byte count
    input  wire  [ 1:0] i_rrpair_sel,       // Latched register-pair selector
    input  wire  [ 7:0] i_f,                // Flags, for conditional return and call
    input  wire  [ 1:0] i_im,               // Interrupt mode
    input  wire         i_wait_stall,       // Current wait/stall condition
    input  wire         i_busrq_request,    // Current bus request condition
    input  wire         i_int_request,      // Current interrupt request condition
    input  wire         i_nmi_request,      // Output control and context values for next cycle
    input  wire  [ 7:0] i_dec_exec,         // Decode execution class
    input  wire  [ 2:0] i_dec_dst_sel,      // Phase-1 decode destination select
    input  wire  [ 2:0] i_dec_src_sel,      // Phase-1 decode source select
    input  wire  [ 1:0] i_dec_op_bytes,     // Phase-1 decode operand byte count
    input  wire  [ 4:0] i_dec_next_state,   // Decode next state
    //--------------------------------------//-------------------------------------------
    // 
    //--------------------------------------//-------------------------------------------
    output logic [ 4:0] o_state_next,       // Next control state
    output logic [ 7:0] o_exec_next,        // Next execution class
    output logic [ 7:0] o_ir_next,          // Next instruction register value
    output logic [ 7:0] o_prefix_next,      // Next prefix register value (for prefix opcode chaining)
    output logic [15:0] o_pc_next,          // Next program counter value (for control-flow instructions)
    output logic [ 2:0] o_dst_sel_next,     // Next destination select value
    output logic [ 2:0] o_src_sel_next,     // Next source select value (for operand fetches and control-flow instructions)
    output logic [ 1:0] o_op_bytes_next     // Next operand byte count (for operand fetches)
);

    //-----------------------------------------------------------------------------------
    // Internal signals
    //-----------------------------------------------------------------------------------
    logic w_is_prefix_opcode;

    //-----------------------------------------------------------------------------------
    // Contiuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    assign w_is_prefix_opcode = (i_dat == 8'hDD) || (i_dat == 8'hFD) ||
                                (i_dat == 8'hED) || (i_dat == 8'hCB);

    always @* begin
        o_state_next = i_state;
        o_exec_next = i_exec;
        o_ir_next = i_ir;
        o_prefix_next = i_prefix;
        o_pc_next = i_pc;
        o_dst_sel_next = i_dst_sel;
        o_src_sel_next = i_src_sel;
        o_op_bytes_next = i_op_bytes;

        if (!i_busrq_request) begin
            unique case (i_state)
                S_FETCH: begin
                    if (!i_wait_stall) begin
                        // NMI has highest priority; maskable INT second.
                        // i_int_request is pre-gated (IFF1 && !EI_delay) in z80.sv.
                        if (i_nmi_request) begin
                            o_exec_next  = X_INT_NMI;
                            o_state_next = S_STACK_WR1;  // Push PC, then jump 0x0066
                            // PC not incremented: return address = interrupted fetch address
                        end else if (i_int_request) begin
                            o_exec_next  = (i_im == 2'd2) ? X_INT_IM2 :
                                           (i_im == 2'd0) ? X_INT_IM0 : X_INT_IM1;
                            o_state_next = S_INT_ACK;    // Acknowledge, push PC, then jump
                        end else begin
                            o_ir_next = i_dat;
                            o_pc_next = i_pc + 16'd1;
                            if (w_is_prefix_opcode) begin
                                o_prefix_next = i_dat;
                                o_state_next = S_PREFIX;
                            end else begin
                                o_prefix_next = 8'h00;
                                o_state_next = S_DECODE;
                            end
                        end
                    end
                end

                S_PREFIX: begin
                    if (!i_wait_stall) begin
                        o_ir_next = i_dat;
                        o_pc_next = i_pc + 16'd1;
                        if ((i_dat == 8'hCB) && ((i_prefix == 8'hDD) || (i_prefix == 8'hFD))) begin
                            // DD CB d op / FD CB d op: the displacement comes before the opcode.
                            o_prefix_next = 8'hCB;
                            o_state_next = S_IDX_D;
                        end else if (w_is_prefix_opcode && ((i_prefix == 8'hDD) || (i_prefix == 8'hFD))) begin
                            // Only DD and FD chain. After CB or ED the next byte is always
                            // the opcode, even when its value is CB, DD, ED or FD.
                            o_prefix_next = i_dat;
                            o_state_next = S_PREFIX;
                        end else begin
                            // Keep the previously latched prefix so S_DECODE can
                            // decode the just-fetched opcode in prefixed context.
                            o_prefix_next = i_prefix;
                            o_state_next = S_DECODE;
                        end
                    end
                end

                S_IDX_D: begin
                    if (!i_wait_stall) begin
                        o_pc_next = i_pc + 16'd1;
                        o_state_next = S_IDX_OP;
                    end
                end

                S_IDX_OP: begin
                    if (!i_wait_stall) begin
                        o_ir_next = i_dat;
                        o_pc_next = i_pc + 16'd1;
                        o_state_next = S_DECODE;
                    end
                end

                S_INT_ACK: begin
                    if (!i_wait_stall)
                        o_state_next = S_STACK_WR1;
                end

                S_DECODE: begin
                    o_exec_next = i_dec_exec;
                    o_dst_sel_next = i_dec_dst_sel;
                    o_src_sel_next = i_dec_src_sel;
                    o_op_bytes_next = i_dec_op_bytes;
                    // Prefix has now been consumed by decode for this opcode.
                    o_prefix_next = 8'h00;
                    o_state_next = i_dec_next_state;
                end

                S_EXEC: begin
                    if (i_exec == X_HALT)
                        o_state_next = S_HALT;
                    else if ((i_exec == X_PUSH_RR) || (i_exec == X_CALL) ||
                             (i_exec == X_PUSH_IX)  || (i_exec == X_PUSH_IY) ||
                             (i_exec == X_RST) ||
                             ((i_exec == X_CALL_CC) && f_cc_true(i_ir[5:3], i_f)))
                        o_state_next = S_STACK_WR1;   // Multi-cycle stack push
                    else if ((i_exec == X_POP_RR)  || (i_exec == X_RET)  ||
                             (i_exec == X_RETI)     || (i_exec == X_RETN) ||
                             (i_exec == X_POP_IX)   || (i_exec == X_POP_IY) ||
                             (i_exec == X_EX_SP_HL) || (i_exec == X_EX_SP_IX) ||
                             (i_exec == X_EX_SP_IY) ||
                             ((i_exec == X_RET_CC) && f_cc_true(i_ir[5:3], i_f)))
                        o_state_next = S_STACK_RD1;   // Multi-cycle stack pop
                    else if ((i_exec == X_LDI) || (i_exec == X_LDD) ||
                             (i_exec == X_LDIR) || (i_exec == X_LDDR) ||
                             f_is_block_cp(i_exec) || f_is_block_out(i_exec))
                        o_state_next = S_MEM_RD;      // Block ops: read source (HL) first
                    else if ((i_exec == X_IN_R_C) || (i_exec == X_IN) || f_is_block_in(i_exec))
                        o_state_next = S_IO_RD;       // IN r,(C): I/O read cycle
                    else if ((i_exec == X_OUT_C_R) || (i_exec == X_OUT))
                        o_state_next = S_IO_WR;       // OUT (C),r: I/O write cycle
                    else
                        o_state_next = S_FETCH;
                    o_prefix_next = 8'h00;
                end

                S_OP_FETCH1: begin
                    if (!i_wait_stall) begin
                        o_pc_next = i_pc + 16'd1;
                        if (i_op_bytes == 2'd2)
                            o_state_next = S_OP_FETCH2;
                        else if (i_exec == X_LD_MEM_HL_IMM8)
                            o_state_next = S_MEM_WR;
                        // Displacement ops: after fetching displacement → memory access
                        else if ((i_exec == X_LD_R_IDX_D)   ||
                                 (i_exec == X_INC_IDX_D)     ||
                                 (i_exec == X_DEC_IDX_D)     ||
                                 (i_exec == X_ADD_A_IDX_D)   ||
                                 (i_exec == X_ADC_A_IDX_D)   ||
                                 (i_exec == X_SUB_IDX_D)     ||
                                 (i_exec == X_SBC_A_IDX_D)   ||
                                 (i_exec == X_AND_IDX_D)     ||
                                 (i_exec == X_XOR_IDX_D)     ||
                                 (i_exec == X_OR_IDX_D)      ||
                                 (i_exec == X_CP_IDX_D))
                            o_state_next = S_MEM_RD;
                        else if (i_exec == X_LD_IDX_D_R)
                            o_state_next = S_MEM_WR;
                        else
                            o_state_next = S_EXEC;
                    end
                end

                S_OP_FETCH2: begin
                    if (!i_wait_stall) begin
                        o_pc_next = i_pc + 16'd1;
                        if ((i_exec == X_LD_A_MEM_NN) || (i_exec == X_LD_HL_MEM_NN) ||
                            (i_exec == X_LD_RR_MEM_NN))
                            o_state_next = S_MEM_RD;
                        else if (i_exec == X_LD_MEM_NN_A) begin
                            if (i_ir == 8'h22)
                                o_state_next = S_STACK_WR1;
                            else
                                o_state_next = S_MEM_WR;
                        end else if ((i_exec == X_LD_MEM_NN_RR) ||
                                     (i_exec == X_LD_MEM_NN_IX) ||
                                     (i_exec == X_LD_MEM_NN_IY))
                            o_state_next = S_STACK_WR1;  // 2-byte write via stack write states
                        else if (i_exec == X_LD_IDX_D_IMM8)
                            o_state_next = S_MEM_WR;
                        else if ((i_exec == X_LD_IX_MEM_NN) || (i_exec == X_LD_IY_MEM_NN))
                            o_state_next = S_MEM_RD;
                        else if ((i_exec == X_LD_RR_IMM16) || (i_exec == X_CALL))
                            o_state_next = S_EXEC;
                        else
                            o_state_next = S_EXEC;
                    end
                end

                S_MEM_RD: begin
                    if (!i_wait_stall) begin
                        if ((i_exec == X_LD_HL_MEM_NN) ||
                            (i_exec == X_LD_RR_MEM_NN) ||
                            (i_exec == X_LD_IX_MEM_NN) ||
                            (i_exec == X_LD_IY_MEM_NN) || (i_exec == X_INT_IM2))
                            o_state_next = S_STACK_RD2;
                        else if ((i_exec == X_INC_MEM_HL) || (i_exec == X_DEC_MEM_HL) ||
                                 (i_exec == X_INC_IDX_D)  || (i_exec == X_DEC_IDX_D)  ||
                                 (i_exec == X_LDI) || (i_exec == X_LDD) ||
                                 (i_exec == X_LDIR) || (i_exec == X_LDDR) ||
                                 (i_exec == X_RLD) || (i_exec == X_RRD) ||
                                 (f_is_cb(i_exec) && (i_exec != X_BIT)))
                            o_state_next = S_MEM_WR;
                        else if (f_is_block_cp(i_exec))
                            o_state_next = S_LDI_WB;
                        else if (f_is_block_out(i_exec))
                            o_state_next = S_IO_WR;
                        else
                            o_state_next = S_FETCH;
                    end
                end

                S_MEM_WR: begin
                    if (!i_wait_stall) begin
                        if ((i_exec == X_LDI) || (i_exec == X_LDD) ||
                            (i_exec == X_LDIR) || (i_exec == X_LDDR) ||
                            f_is_block_in(i_exec))
                            o_state_next = S_LDI_WB;  // Block-op writeback state
                        else
                            o_state_next = S_FETCH;
                    end
                end

                S_LDI_WB: begin
                    // HL±1 and BC-- written by writeback; go back to FETCH
                    // LDIR/LDDR PC-repeat handled in z80.sv Z80_CONTROL
                    if (!i_wait_stall)
                        o_state_next = S_FETCH;
                end

                S_IO_RD: begin
                    if (!i_wait_stall)
                        o_state_next = f_is_block_in(i_exec) ? S_MEM_WR : S_FETCH;
                end

                S_IO_WR: begin
                    if (!i_wait_stall)
                        o_state_next = f_is_block_out(i_exec) ? S_LDI_WB : S_FETCH;
                end

                S_STACK_WR1: begin
                    // Write high byte to (SP-1); address driven by bus_interface
                    if (!i_wait_stall)
                        o_state_next = S_STACK_WR2;
                end

                S_STACK_WR2: begin
                    // Write low byte to (SP-2); writeback updates SP to SP-2
                    if (!i_wait_stall) begin
                        o_state_next = (i_exec == X_INT_IM2) ? S_MEM_RD : S_FETCH;
                        o_prefix_next = 8'h00;
                    end
                end

                S_STACK_RD1: begin
                    // Read low byte from (SP); latch into r_op_lo_q via z80.sv
                    if (!i_wait_stall)
                        o_state_next = S_STACK_RD2;
                end

                S_STACK_RD2: begin
                    // Read high byte from (SP+1); writeback updates SP to SP+2
                    if (!i_wait_stall)
                        o_state_next = ((i_exec == X_EX_SP_HL) || (i_exec == X_EX_SP_IX) ||
                                        (i_exec == X_EX_SP_IY)) ? S_STACK_WR1 : S_FETCH;
                end

                S_HALT: begin
                    if (i_nmi_request || i_int_request) begin
                        o_prefix_next = 8'h00;
                        o_state_next = S_FETCH;
                    end
                end

                default: begin
                    o_state_next = S_FETCH;
                end
            endcase
        end
    end

endmodule : z80_control_unit
`default_nettype wire
