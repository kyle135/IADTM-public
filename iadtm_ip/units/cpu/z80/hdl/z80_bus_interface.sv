//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        z80_bus_interface.sv
//  Module:      z80_bus_interface
//  Description:
//      Maps control state to external Z80 bus pins.
//---------------------------------------------------------------------------------------
`default_nettype none
import z80_pkg::*;
module z80_bus_interface
(   //--------------------------------------//-------------------------------------------
    // External bus interface signals       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire  [ 3:0] i_state,            // Current control state
    input  wire  [ 6:0] i_exec,             // Current execution class (7 bits)
    input  wire  [ 7:0] i_ir,               // Latched instruction opcode
    input  wire  [ 2:0] i_dst_sel,          // Latched destination select value
    input  wire  [ 2:0] i_src_sel,          // Latched source select value (for memory-read address generation)
    input  wire  [ 1:0] i_rrpair_sel,       // Latched register-pair selector
    input  wire  [15:0] i_pc,               // Latched program counter value (for instruction fetches and control-flow instructions)
    input  wire  [15:0] i_hl,               // Latched HL register value (for memory-read/write instructions with (HL) operand)
    input  wire  [15:0] i_de,               // Latched DE register value (for LDI/LDD/LDIR/LDDR write destination)
    input  wire  [15:0] i_idx_ea,           // Effective address for (HL)/(IX+d)/(IY+d) indirect; equals i_hl when no index prefix
    input  wire  [15:0] i_ix,               // IX register value
    input  wire  [15:0] i_iy,               // IY register value
    input  wire  [ 7:0] i_src_val,          // Latched source register value (for memory-write instructions with register source)
    input  wire  [ 7:0] i_op_lo,            // Latched low byte of instruction operand (for memory-read/write instructions with immediate 8-bit operand or 16-bit operand low byte)
    input  wire  [ 7:0] i_op_hi,            // Latched high byte of instruction operand (for memory-read/write instructions with 16-bit operand high byte)
    input  wire  [ 7:0] i_mem_wr_data,      // Latched data to be written to memory (for memory-write instructions with (HL) operand)
    input  wire  [ 7:0] i_dat,              // Latched data bus value (for I/O write instructions and memory-write instructions with immediate operand)
    input  wire         i_busrq_request,    // Current bus request condition (for bus acknowledge generation)
    input  wire  [15:0] i_sp,               // Stack pointer (for stack-access address generation)
    input  wire  [15:0] i_push_data,        // 16-bit data to push: return PC (CALL) or register pair (PUSH)
    input  wire  [15:0] i_bc,               // BC register pair (port address for IN r,(C) / OUT (C),r)
    //--------------------------------------//-------------------------------------------
    // Output bus control signals           // Descriptions
    //--------------------------------------//-------------------------------------------
    output logic [ 7:0] o_dat,              // Data bus output value (for memory-write instructions with immediate operand or register source, and I/O write instructions)
    output logic [15:0] o_adr,              // Address bus output value (for instruction fetches, memory-read/write instructions, and I/O instructions)
    output logic        o_m1_n,             // M1# control signal (active low, for instruction fetches)
    output logic        o_mreq_n,           // MREQ# control signal (active low, for memory access)
    output logic        o_iorq_n,           // IORQ# control signal (active low, for I/O access)
    output logic        o_rd_n,             // RD# control signal (active low, for read operations)
    output logic        o_wr_n,             // WR# control signal (active low, for write operations)
    output logic        o_rfsh_n,           // RFSH# control signal (active low, for refresh operations)
    output logic        o_halt_n,           // HALT# control signal (active low, for halt state)
    output logic        o_busak_n           // BUSAK# control signal (active low, for bus acknowledge)
);


    //-----------------------------------------------------------------------------------
    // Contiuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    always @* begin
        o_dat = 8'h00;
        o_adr = i_pc;
        o_m1_n = 1'b1;
        o_mreq_n = 1'b1;
        o_iorq_n = 1'b1;
        o_rd_n = 1'b1;
        o_wr_n = 1'b1;
        o_rfsh_n = 1'b1;
        o_halt_n = 1'b1;
        o_busak_n = 1'b1;

        if (i_busrq_request) begin
            o_busak_n = 1'b0;
            o_adr = 16'h0000;
        end else begin
            unique case (i_state)
                S_FETCH, S_PREFIX: begin
                    o_m1_n = 1'b0;
                    o_mreq_n = 1'b0;
                    o_rd_n = 1'b0;
                    o_rfsh_n = 1'b0;
                    o_adr = i_pc;
                end

                S_OP_FETCH1, S_OP_FETCH2: begin
                    o_mreq_n = 1'b0;
                    o_rd_n = 1'b0;
                    o_adr = i_pc;
                end

                S_MEM_RD: begin
                    o_mreq_n = 1'b0;
                    o_rd_n = 1'b0;
                    // For (IX/IY+d) indexed ops the effective address is pre-computed in i_idx_ea.
                    // For LDI/LDD/LDIR/LDDR the source is always (HL) = i_hl.
                    o_adr = ((i_exec == X_LD_A_MEM_HL) ||
                             (i_exec == X_LD_R_MEM_HL) ||
                             (i_exec == X_INC_MEM_HL) ||
                             (i_exec == X_DEC_MEM_HL) ||
                             (i_exec == X_LDI) || (i_exec == X_LDD) ||
                             (i_exec == X_LDIR) || (i_exec == X_LDDR) ||
                            (((i_exec == X_ADD_A_R) || (i_exec == X_SUB_R) ||
                              (i_exec == X_AND_R)   || (i_exec == X_XOR_R) ||
                              (i_exec == X_OR_R)    || (i_exec == X_CP_R)) &&
                              (i_src_sel == 3'd6)))
                                ? i_idx_ea
                          : ((i_exec == X_INC_IDX_D) || (i_exec == X_DEC_IDX_D) ||
                             (i_exec == X_LD_R_IDX_D) ||
                             (i_exec == X_ADD_A_IDX_D) || (i_exec == X_ADC_A_IDX_D) ||
                             (i_exec == X_SUB_IDX_D)   || (i_exec == X_SBC_A_IDX_D) ||
                             (i_exec == X_AND_IDX_D)   || (i_exec == X_XOR_IDX_D)   ||
                             (i_exec == X_OR_IDX_D)    || (i_exec == X_CP_IDX_D))
                                ? i_idx_ea
                          : ((i_exec == X_LD_A_MEM_NN) || (i_exec == X_LD_HL_MEM_NN) ||
                             (i_exec == X_LD_RR_MEM_NN) ||
                             (i_exec == X_LD_IX_MEM_NN) || (i_exec == X_LD_IY_MEM_NN))
                                ? {i_op_hi, i_op_lo}
                          : i_pc;
                end

                S_MEM_WR: begin
                    o_mreq_n = 1'b0;
                    o_wr_n = 1'b0;
                    // Address selection
                    if ((i_exec == X_LD_MEM_HL_A) || (i_exec == X_LD_MEM_HL_IMM8) ||
                        (i_exec == X_INC_MEM_HL) || (i_exec == X_DEC_MEM_HL))
                        o_adr = i_idx_ea;  // (HL) or (IX+d)/(IY+d)
                    else if (i_exec == X_LD_MEM_NN_A)
                        o_adr = {i_op_hi, i_op_lo};
                    else if ((i_exec == X_LD_IDX_D_R) || (i_exec == X_LD_IDX_D_IMM8) ||
                             (i_exec == X_INC_IDX_D)  || (i_exec == X_DEC_IDX_D))
                        o_adr = i_idx_ea;  // (IX/IY+d)
                    else if ((i_exec == X_LDI) || (i_exec == X_LDIR))
                        o_adr = i_de;      // LDI/LDIR: write to (DE)
                    else if ((i_exec == X_LDD) || (i_exec == X_LDDR))
                        o_adr = i_de;      // LDD/LDDR: write to (DE)
                    else
                        o_adr = i_pc;
                    // Data selection
                    o_dat = ((i_exec == X_LD_MEM_HL_A) || (i_exec == X_LD_MEM_NN_A)) ? i_src_val
                            : (i_exec == X_LD_MEM_HL_IMM8) ? i_op_lo
                            : ((i_exec == X_INC_MEM_HL) || (i_exec == X_DEC_MEM_HL) ||
                               (i_exec == X_INC_IDX_D)  || (i_exec == X_DEC_IDX_D)) ? i_mem_wr_data
                            : ((i_exec == X_LD_IDX_D_R)) ? i_src_val
                            : ((i_exec == X_LD_IDX_D_IMM8)) ? i_op_hi  // immediate is in op_hi for 2-byte (disp+imm)
                            : ((i_exec == X_LDI) || (i_exec == X_LDD) ||
                               (i_exec == X_LDIR) || (i_exec == X_LDDR)) ? i_mem_wr_data
                            : i_dat;
                end

                S_STACK_WR1: begin
                    o_mreq_n = 1'b0;
                    o_wr_n   = 1'b0;
                    if ((i_exec == X_LD_MEM_NN_A) && (i_ir == 8'h22)) begin
                        // LD (nn),HL cycle 1: write low byte to nn
                        o_adr = {i_op_hi, i_op_lo};
                        o_dat = i_hl[7:0];
                    end else if ((i_exec == X_LD_MEM_NN_RR) ||
                                 (i_exec == X_LD_MEM_NN_IX) ||
                                 (i_exec == X_LD_MEM_NN_IY)) begin
                        // ED LD (nn),rr cycle 1: write low byte to nn
                        o_adr = {i_op_hi, i_op_lo};
                        o_dat = i_push_data[7:0];  // low byte of the register pair
                    end else begin
                        // Push high byte to (SP-1)
                        o_adr = i_sp - 16'd1;
                        o_dat = i_push_data[15:8];
                    end
                end

                S_STACK_WR2: begin
                    o_mreq_n = 1'b0;
                    o_wr_n   = 1'b0;
                    if ((i_exec == X_LD_MEM_NN_A) && (i_ir == 8'h22)) begin
                        // LD (nn),HL cycle 2: write high byte to nn+1
                        o_adr = {i_op_hi, i_op_lo} + 16'd1;
                        o_dat = i_hl[15:8];
                    end else if ((i_exec == X_LD_MEM_NN_RR) ||
                                 (i_exec == X_LD_MEM_NN_IX) ||
                                 (i_exec == X_LD_MEM_NN_IY)) begin
                        // ED LD (nn),rr cycle 2: write high byte to nn+1
                        o_adr = {i_op_hi, i_op_lo} + 16'd1;
                        o_dat = i_push_data[15:8];  // high byte
                    end else begin
                        // Push low byte to (SP-2)
                        o_adr = i_sp - 16'd2;
                        o_dat = i_push_data[7:0];
                    end
                end

                S_STACK_RD1: begin
                    o_mreq_n = 1'b0;
                    o_rd_n   = 1'b0;
                    // Read low byte from (SP)
                    o_adr = i_sp;
                end

                S_STACK_RD2: begin
                    o_mreq_n = 1'b0;
                    o_rd_n   = 1'b0;
                    if ((i_exec == X_LD_HL_MEM_NN) ||
                        (i_exec == X_LD_RR_MEM_NN) ||
                        (i_exec == X_LD_IX_MEM_NN) ||
                        (i_exec == X_LD_IY_MEM_NN))
                        // LD HL/rr/IX/IY,(nn): read high byte from nn+1
                        o_adr = {i_op_hi, i_op_lo} + 16'd1;
                    else
                        // Read high byte from (SP+1)
                        o_adr = i_sp + 16'd1;
                end

                S_IO_RD: begin
                    o_iorq_n = 1'b0;
                    o_rd_n = 1'b0;
                    // IN r,(C): port address is BC
                    o_adr = (i_exec == X_IN_R_C) ? i_bc : i_pc;
                end

                S_IO_WR: begin
                    o_iorq_n = 1'b0;
                    o_wr_n = 1'b0;
                    // OUT (C),r: port address is BC, data is source register
                    o_adr = (i_exec == X_OUT_C_R) ? i_bc : i_pc;
                    o_dat = (i_exec == X_OUT_C_R) ? i_src_val : i_dat;
                end

                S_HALT: begin
                    o_halt_n = 1'b0;
                    o_adr = i_pc;
                end

                S_LDI_WB: begin
                    // No bus activity during block-op writeback cycle
                end

                default: begin
                end
            endcase
        end
    end

endmodule : z80_bus_interface
`default_nettype wire
