//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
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
    input  wire  [ 4:0] i_state,            // Current control state
    input  wire  [ 7:0] i_exec,             // Current execution class (7 bits)
    input  wire  [ 7:0] i_ir,               // Latched instruction opcode
    input  wire  [ 2:0] i_dst_sel,          // Latched destination select value
    input  wire  [ 2:0] i_src_sel,          // Latched source select value (for memory-read address generation)
    input  wire  [ 1:0] i_rrpair_sel,       // Latched register-pair selector
    input  wire  [15:0] i_pc,               // Latched program counter value (for instruction fetches and control-flow instructions)
    input  wire  [15:0] i_hl,               // Latched HL register value (for memory-read/write instructions with (HL) operand)
    input  wire  [15:0] i_de,               // Latched DE register value (for LDI/LDD/LDIR/LDDR write destination)
    input  wire  [15:0] i_idx_ea,           // Effective address for (HL)/(IX+d)/(IY+d) indirect; equals i_hl when no index prefix
    input  wire  [ 7:0] i_i,                // I register value (IM 2 table page)
    input  wire  [15:0] i_ix,               // IX register value
    input  wire  [15:0] i_iy,               // IY register value
    input  wire  [ 7:0] i_src_val,          // Latched source register value (for memory-write instructions with register source)
    input  wire  [ 7:0] i_op_lo,            // Latched low byte of instruction operand (for memory-read/write instructions with immediate 8-bit operand or 16-bit operand low byte)
    input  wire  [ 7:0] i_op_hi,            // Latched high byte of instruction operand (for memory-read/write instructions with 16-bit operand high byte)
    input  wire  [ 7:0] i_mem_wr_data,      // Latched data to be written to memory (for memory-write instructions with (HL) operand)
    input  wire  [ 7:0] i_dat,              // Latched data bus value (for I/O write instructions and memory-write instructions with immediate operand)
    input  wire         i_busrq_request,    // Current bus request condition (for bus acknowledge generation)
    input  wire         i_busak_hold,       // BUSAK held from previous cycle (for sustained bus acknowledge)
    input  wire  [15:0] i_sp,               // Stack pointer (for stack-access address generation)
    input  wire  [15:0] i_push_data,        // 16-bit data to push: return PC (CALL) or register pair (PUSH)
    input  wire  [15:0] i_bc,               // BC register pair (port address for IN r,(C) / OUT (C),r)
    input  wire  [ 7:0] i_r,                // Memory-refresh register (address presented on bus during RFSH T3-T4)
    input  wire  [ 1:0] i_tstate,           // Current T-state within M-cycle (0=T1 1=T2 2=T3 3=T4)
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
    // T2+ gate: bus strobes (MREQ/IORQ/RD/WR) are asserted starting at T2
    // T1 is address-setup only.  Address and write-data are driven every T-state.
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

        // BUSAK: Assert when BUSRQ is active OR when we're in BUSAK hold state.
        // Once asserted (after cycle completion), BUSAK is held until BUSRQ is released.
        if (i_busrq_request | i_busak_hold) begin
            o_busak_n = 1'b0;
            o_adr = 16'h0000;  // Zero address during BUSAK to release bus
        end else begin
            unique case (i_state)
                // ------------------------------------------------------------------
                // M1 opcode-fetch cycle (4 T-states)
                //   T1 (i_tstate=0): M1_N=0, address on bus, no MREQ yet
                //   T2 (i_tstate=1): M1_N=0, MREQ_N=0, RD_N=0 — data valid (WAIT sampled here)
                //   T3 (i_tstate=2): RFSH_N=0, MREQ_N=0 — refresh strobe; M1/RD deasserted
                //   T4 (i_tstate=3): RFSH_N=0, MREQ_N=0 — refresh continues; state advances
                // ------------------------------------------------------------------
                S_FETCH, S_PREFIX: begin
                    o_adr = i_pc;
                    case (i_tstate)
                        2'd0: begin  // T1
                            o_m1_n = 1'b0;
                        end
                        2'd1: begin  // T2
                            o_m1_n   = 1'b0;
                            o_mreq_n = 1'b0;
                            o_rd_n   = 1'b0;
                        end
                        default: begin  // T3, T4
                            o_mreq_n = 1'b0;
                            o_rfsh_n = 1'b0;
                        end
                    endcase
                end

                // Decode: the opcode fetch's T3, the refresh strobe, with the refresh address
                // {I, R} on the bus. R has already counted this M1 (at T2), so the refresh
                // shows the value before that increment, as on a Z80. S_INT_RFSH is the
                // interrupt acknowledge's (or NMI fetch's) T3-T4, S_RFSH a prefix M1's. T4 of an
                // M1 that ends in S_DECODE repeats the T3 outputs (z80.sv).
                S_DECODE, S_INT_RFSH, S_RFSH: begin
                    o_adr    = {i_i, i_r[7], i_r[6:0] - 7'd1};
                    o_mreq_n = 1'b0;
                    o_rfsh_n = 1'b0;
                end

                // ------------------------------------------------------------------
                // Operand-fetch cycles (3 T-states, M2/M3 memory read)
                //   T1: address setup; T2-T3: MREQ+RD
                // ------------------------------------------------------------------
                S_OP_FETCH1, S_OP_FETCH2, S_IDX_D, S_IDX_OP: begin
                    o_adr = i_pc;
                    if (i_tstate >= 2'd1) begin
                        o_mreq_n = 1'b0;
                        o_rd_n   = 1'b0;
                    end
                end

                // ------------------------------------------------------------------
                // Interrupt acknowledge: M1 with IORQ instead of MREQ. With the fetch's T1
                // before it, T2 and two automatic wait states (IORQ low from the first); the
                // device drives its vector while both are low, read as the second ends.
                // ------------------------------------------------------------------
                S_INT_ACK: begin
                    o_adr  = i_pc;
                    o_m1_n = 1'b0;
                    if (i_tstate >= 2'd1)
                        o_iorq_n = 1'b0;
                end

                // ------------------------------------------------------------------
                // Memory read (3 T-states)
                // ------------------------------------------------------------------
                S_MEM_RD: begin
                    // Address — same complex mux as before
                    o_adr = (i_exec == X_INT_IM2) ? {i_i, i_op_lo}
                          : (i_exec == X_LD_A_MEM_RR) ? (i_rrpair_sel[0] ? i_de : i_bc)
                          : (f_is_cb(i_exec) || (i_exec == X_RLD) || (i_exec == X_RRD) ||
                             f_is_block_cp(i_exec) || f_is_block_out(i_exec))
                                ? i_idx_ea
                          : ((i_exec == X_LD_A_MEM_HL) ||
                             (i_exec == X_LD_R_MEM_HL) ||
                             (i_exec == X_INC_MEM_HL) ||
                             (i_exec == X_DEC_MEM_HL) ||
                             (i_exec == X_LDI) || (i_exec == X_LDD) ||
                             (i_exec == X_LDIR) || (i_exec == X_LDDR) ||
                            (((i_exec == X_ADD_A_R) || (i_exec == X_SUB_R) ||
                              (i_exec == X_AND_R)   || (i_exec == X_XOR_R) ||
                              (i_exec == X_OR_R)    || (i_exec == X_CP_R)  ||
                              (i_exec == X_ADC_R)   || (i_exec == X_SBC_R)) &&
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
                    if (i_tstate >= 2'd1) begin
                        o_mreq_n = 1'b0;
                        o_rd_n   = 1'b0;
                    end
                end

                // ------------------------------------------------------------------
                // Memory write (3 T-states)
                // ------------------------------------------------------------------
                S_MEM_WR: begin
                    // Address selection
                    if (f_is_cb(i_exec) || (i_exec == X_RLD) || (i_exec == X_RRD) ||
                        f_is_block_in(i_exec))
                        o_adr = i_idx_ea;
                    else if (i_exec == X_LD_MEM_RR_A)
                        o_adr = i_rrpair_sel[0] ? i_de : i_bc;
                    else if ((i_exec == X_LD_MEM_HL_A) || (i_exec == X_LD_MEM_HL_IMM8) ||
                        (i_exec == X_INC_MEM_HL) || (i_exec == X_DEC_MEM_HL))
                        o_adr = i_idx_ea;
                    else if (i_exec == X_LD_MEM_NN_A)
                        o_adr = {i_op_hi, i_op_lo};
                    else if ((i_exec == X_LD_IDX_D_R) || (i_exec == X_LD_IDX_D_IMM8) ||
                             (i_exec == X_INC_IDX_D)  || (i_exec == X_DEC_IDX_D))
                        o_adr = i_idx_ea;
                    else if ((i_exec == X_LDI) || (i_exec == X_LDIR))
                        o_adr = i_de;
                    else if ((i_exec == X_LDD) || (i_exec == X_LDDR))
                        o_adr = i_de;
                    else
                        o_adr = i_pc;
                    // Data selection (driven all T-states)
                    o_dat = (f_is_cb(i_exec) || (i_exec == X_RLD) || (i_exec == X_RRD) ||
                             f_is_block_in(i_exec)) ? i_mem_wr_data
                            : ((i_exec == X_LD_MEM_HL_A) || (i_exec == X_LD_MEM_NN_A) ||
                               (i_exec == X_LD_MEM_RR_A)) ? i_src_val
                            : (i_exec == X_LD_MEM_HL_IMM8) ? i_op_lo
                            : ((i_exec == X_INC_MEM_HL) || (i_exec == X_DEC_MEM_HL) ||
                               (i_exec == X_INC_IDX_D)  || (i_exec == X_DEC_IDX_D)) ? i_mem_wr_data
                            : ((i_exec == X_LD_IDX_D_R)) ? i_src_val
                            : ((i_exec == X_LD_IDX_D_IMM8)) ? i_op_hi
                            : ((i_exec == X_LDI) || (i_exec == X_LDD) ||
                               (i_exec == X_LDIR) || (i_exec == X_LDDR)) ? i_mem_wr_data
                            : i_dat;
                    if (i_tstate >= 2'd1) begin
                        o_mreq_n = 1'b0;
                        o_wr_n   = 1'b0;
                    end
                end

                // ------------------------------------------------------------------
                // Stack write cycles (3 T-states each)
                // ------------------------------------------------------------------
                S_STACK_WR1: begin
                    if ((i_exec == X_LD_MEM_NN_A) && (i_ir == 8'h22)) begin
                        o_adr = {i_op_hi, i_op_lo};
                        o_dat = i_hl[7:0];
                    end else if ((i_exec == X_LD_MEM_NN_RR) ||
                                 (i_exec == X_LD_MEM_NN_IX) ||
                                 (i_exec == X_LD_MEM_NN_IY)) begin
                        o_adr = {i_op_hi, i_op_lo};
                        o_dat = i_push_data[7:0];
                    end else if ((i_exec == X_EX_SP_HL) || (i_exec == X_EX_SP_IX) || (i_exec == X_EX_SP_IY)) begin
                        o_adr = i_sp + 16'd1;
                        o_dat = i_push_data[15:8];
                    end else begin
                        o_adr = i_sp - 16'd1;
                        o_dat = i_push_data[15:8];
                    end
                    if (i_tstate >= 2'd1) begin
                        o_mreq_n = 1'b0;
                        o_wr_n   = 1'b0;
                    end
                end

                S_STACK_WR2: begin
                    if ((i_exec == X_LD_MEM_NN_A) && (i_ir == 8'h22)) begin
                        o_adr = {i_op_hi, i_op_lo} + 16'd1;
                        o_dat = i_hl[15:8];
                    end else if ((i_exec == X_LD_MEM_NN_RR) ||
                                 (i_exec == X_LD_MEM_NN_IX) ||
                                 (i_exec == X_LD_MEM_NN_IY)) begin
                        o_adr = {i_op_hi, i_op_lo} + 16'd1;
                        o_dat = i_push_data[15:8];
                    end else if ((i_exec == X_EX_SP_HL) || (i_exec == X_EX_SP_IX) || (i_exec == X_EX_SP_IY)) begin
                        o_adr = i_sp;
                        o_dat = i_push_data[7:0];
                    end else begin
                        o_adr = i_sp - 16'd2;
                        o_dat = i_push_data[7:0];
                    end
                    if (i_tstate >= 2'd1) begin
                        o_mreq_n = 1'b0;
                        o_wr_n   = 1'b0;
                    end
                end

                // ------------------------------------------------------------------
                // Stack read cycles (3 T-states each)
                // ------------------------------------------------------------------
                S_STACK_RD1: begin
                    o_adr = i_sp;
                    if (i_tstate >= 2'd1) begin
                        o_mreq_n = 1'b0;
                        o_rd_n   = 1'b0;
                    end
                end

                S_STACK_RD2: begin
                    if (i_exec == X_INT_IM2)
                        o_adr = {i_i, i_op_lo} + 16'd1;   // IM 2: the whole vector byte, as on a Z80
                    else if ((i_exec == X_LD_HL_MEM_NN) ||
                        (i_exec == X_LD_RR_MEM_NN) ||
                        (i_exec == X_LD_IX_MEM_NN) ||
                        (i_exec == X_LD_IY_MEM_NN))
                        o_adr = {i_op_hi, i_op_lo} + 16'd1;
                    else
                        o_adr = i_sp + 16'd1;
                    if (i_tstate >= 2'd1) begin
                        o_mreq_n = 1'b0;
                        o_rd_n   = 1'b0;
                    end
                end

                // ------------------------------------------------------------------
                // I/O cycles (4 T-states; 2 built-in wait states per Z80 spec)
                //   T1: address setup; T2-T4: IORQ + RD/WR
                // ------------------------------------------------------------------
                S_IO_RD: begin
                    o_adr = ((i_exec == X_IN_R_C) || f_is_block_in(i_exec)) ? i_bc
                                                                            : {i_src_val, i_op_lo};
                    if (i_tstate >= 2'd1) begin
                        o_iorq_n = 1'b0;
                        o_rd_n   = 1'b0;
                    end
                end

                S_IO_WR: begin
                    // Block output decrements B before B reaches the address bus.
                    o_adr = (i_exec == X_OUT_C_R)      ? i_bc
                          : f_is_block_out(i_exec)     ? (i_bc - 16'h0100)
                                                       : {i_src_val, i_op_lo};
                    o_dat = f_is_block_out(i_exec) ? i_mem_wr_data : i_src_val;
                    if (i_tstate >= 2'd1) begin
                        o_iorq_n = 1'b0;
                        o_wr_n   = 1'b0;
                    end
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
