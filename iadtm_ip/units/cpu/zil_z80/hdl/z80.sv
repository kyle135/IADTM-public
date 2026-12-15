//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        z80.sv
//  Module:      z80
//  Description:
//      Minimal synthesizable top-level shell for a Z80-compatible CPU core.
//      This exposes the external bus and control pins so the internal fetch,
//      decode, execute, and bus-sequencing blocks can be wired in incrementally.
//
//  Date:        2026-06-15
//---------------------------------------------------------------------------------------
`default_nettype none
import z80_pkg::*;
module z80
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer A = 16,                   // Address bus width in bits
    parameter integer D = 8                     // Data bus width in bits
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_clk,                 // System clock
    input  wire          i_rst_n,                // Active-low asynchronous reset
    input  wire          i_ce,                  // Clock enable; state changes only when high
    //------------------------------------------//---------------------------------------
    // External control inputs                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_wait_n,              // Active-low wait request
    input  wire          i_int_n,               // Active-low maskable interrupt request
    input  wire          i_nmi_n,               // Active-low non-maskable interrupt request
    input  wire          i_busrq_n,             // Active-low bus request
    //------------------------------------------//---------------------------------------
    // External data bus                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [D-1:0] i_dat,                 // Read data bus
    output logic [D-1:0] o_dat,                 // Write data bus
    output logic [A-1:0] o_adr,                 // Address bus
    //------------------------------------------//---------------------------------------
    // External control outputs                 // Descriptions
    //------------------------------------------//---------------------------------------
    output logic         o_m1_n,                // Machine cycle 1 (active-low)
    output logic         o_mreq_n,              // Memory request (active-low)
    output logic         o_iorq_n,              // I/O request (active-low)
    output logic         o_rd_n,                // Read strobe (active-low)
    output logic         o_wr_n,                // Write strobe (active-low)
    output logic         o_rfsh_n,              // Refresh strobe (active-low)
    output logic         o_halt_n,              // HALT status (active-low)
    output logic         o_busak_n              // Bus acknowledge (active-low)
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------

    z80_state_t  r_state_q;                     // Current control state
    z80_state_t  r_state_next;                  // Next control state
    logic [A-1:0] r_pc_q;                       // Program counter
    logic [A-1:0] r_pc_next;                    // Next program counter value
    logic [D-1:0] r_ir_q;                       // Latched opcode
    logic [D-1:0] r_ir_next;                    // Next opcode value
    logic [D-1:0] r_prefix_q;                   // Latched prefix byte
    logic [D-1:0] r_prefix_next;                // Next prefix byte value

    // UM0080 timing governor. The datapath finishes most instructions in fewer T-states
    // than a Z80: the opcode fetch is 4T but the bus cycles that follow are not padded with
    // the Z80's internal cycles. r_tcnt_q counts the T-states of the current instruction
    // (wait states excluded); when it ends early, S_PAD holds the next fetch back until the
    // instruction has taken its UM0080 total, so every instruction is exact from M1 to M1.
    logic         r_im0_q;                      // IM 0: running the instruction the device put on the bus
    logic         r_im0_next;
    logic [5:0]   r_tcnt_q;                     // T-states so far in this instruction
    logic [5:0]   r_tcnt_next;
    logic [4:0]   r_tgt_q;                      // UM0080 total, condition false / no repeat
    logic         r_taken_q;                    // Branch taken, CALL/RET cc true
    logic         w_taken_now;
    logic         w_block_repeat;               // Block instruction repeats (PC -= 2)
    logic [5:0]   w_tgt;                        // Total for the instruction now running
    logic [2:0]   w_tgt_extra;                  // T-states added when taken or repeating

    // Bus-cycle placement. A Z80 runs an instruction's internal T-states at fixed points
    // between its bus cycles (PUSH: a 5-T M1; CALL: 1 T after the high operand byte;
    // LD A,(IX+d): 5 T after the displacement). r_cs_q is the T-state the current bus cycle
    // started on, r_base_q its length on the bus, r_k_q its number in the instruction (the
    // first M1 is 0) and w_ext_k the internal T-states a Z80 runs after it. The next bus
    // cycle waits in S_PAD until r_cs_q + r_base_q + w_ext_k, then goes on (r_resume_q).
    // Internal T-states after the last bus cycle are the S_PAD before the next fetch.
    z80_state_t   r_resume_q;                   // State after S_PAD or S_RFSH
    z80_state_t   r_resume_next;
    logic [5:0]   r_cs_q;                       // T-state the current bus cycle started on
    logic [2:0]   r_base_q;                     // Its length on the bus: M1 4, read/write 3, I/O 4, acknowledge 6
    logic [2:0]   r_k_q;                        // Its number in the instruction
    logic [17:0]  r_ext_q;                      // Internal T-states after bus cycle k, at [3k +: 3]
    logic [17:0]  w_ext_all;
    logic [2:0]   w_ext_k;
    logic [5:0]   w_cyc_end;                    // T-state the next bus cycle starts on
    logic         w_bus_enter;                  // The next T-state starts a bus cycle (not the next fetch)
    // Tail: a T-state that repeats the bus outputs of the one before it. An M1 ending in
    // S_DECODE (its T3, the refresh) has its T4 so; an operand read followed by S_EXEC ends
    // after T2 (the byte is taken there, as for an opcode) and S_EXEC is its T3; the memory
    // write of INI/IND and the port write of OUTI/OUTD end a T-state early and S_LDI_WB is
    // their last. The datapath's extra state then costs no time on the bus.
    logic         w_op_to_exec;                 // Operand read followed by S_EXEC
    logic         w_short;                      // This bus cycle ends a T-state early
    logic         w_tail_next;
    logic         r_tail_q;
    logic [15:0]  r_tail_adr;
    logic [7:0]   r_tail_dat;
    logic [5:0]   r_tail_ctl;                   // {M1, MREQ, IORQ, RD, WR, RFSH}
    logic         r_nmi_take_q;                 // NMI seen at T1 of this fetch: it is the NMI's M1
    logic         w_nmi_take;

    // Internal T-states after bus cycle k (packed at [3k +: 3]) where they come before a
    // later bus cycle, counted from the opcode's M1 (k = 0). Internal T-states after the
    // last bus cycle (INC rr, ADD HL,rr, JR, LDIR's repeat ...) are in the total instead.
    function automatic logic [17:0] f_ext_main(input logic [7:0] op);
        f_ext_main = '0;
        case (op)
            8'hC5, 8'hD5, 8'hE5, 8'hF5,                                     // PUSH: 5-T M1
            8'hC7, 8'hCF, 8'hD7, 8'hDF, 8'hE7, 8'hEF, 8'hF7, 8'hFF,         // RST
            8'hC0, 8'hC8, 8'hD0, 8'hD8, 8'hE0, 8'hE8, 8'hF0, 8'hF8,         // RET cc
            8'h10:                                                          // DJNZ
                f_ext_main[0 +: 3] = 3'd1;
            8'h34, 8'h35:                                                   // INC/DEC (HL): read, 1, write
                f_ext_main[3 +: 3] = 3'd1;
            8'hCD, 8'hC4, 8'hCC, 8'hD4, 8'hDC, 8'hE4, 8'hEC, 8'hF4, 8'hFC,  // CALL: high byte, 1, push
            8'hE3:                                                          // EX (SP),HL: (SP+1), 1, writes
                f_ext_main[6 +: 3] = 3'd1;
            default: ;
        endcase
    endfunction

    // The same from the first M1 of a prefixed instruction (prefix and decode as f_t_insn)
    function automatic logic [17:0] f_ext(input logic [7:0] pfx, input logic idx, input logic [7:0] op);
        f_ext = '0;
        if (pfx == 8'hCB) begin
            if (idx) begin                                                  // DD CB d op: op, 2, (IX+d), 1, write
                f_ext[9 +: 3]  = 3'd2;
                f_ext[12 +: 3] = 3'd1;
            end else if (op[2:0] == 3'd6)
                f_ext[6 +: 3] = 3'd1;                                       // CB op (HL): read, 1, write
        end else if (pfx == 8'hED)
            case (op)
                8'hA2, 8'hAA, 8'hB2, 8'hBA, 8'hA3, 8'hAB, 8'hB3, 8'hBB:     // INI ... OTDR: 5-T M1
                    f_ext[3 +: 3] = 3'd1;
                8'h67, 8'h6F:                                               // RRD, RLD: read, 4, write
                    f_ext[6 +: 3] = 3'd4;
                default: ;
            endcase
        else if ((pfx == 8'hDD) || (pfx == 8'hFD))
            case (op)
                8'h34, 8'h35: begin                                         // INC (IX+d): d, 5, read, 1, write
                    f_ext[6 +: 3] = 3'd5;
                    f_ext[9 +: 3] = 3'd1;
                end
                8'h36:                                                      // LD (IX+d),n: n, 2, write
                    f_ext[9 +: 3] = 3'd2;
                8'h46, 8'h4E, 8'h56, 8'h5E, 8'h66, 8'h6E, 8'h7E,
                8'h70, 8'h71, 8'h72, 8'h73, 8'h74, 8'h75, 8'h77,
                8'h86, 8'h8E, 8'h96, 8'h9E, 8'hA6, 8'hAE, 8'hB6, 8'hBE:     // (IX+d): d, 5, access
                    f_ext[6 +: 3] = 3'd5;
                default: f_ext = f_ext_main(op) << 3;                       // One M1 later (no part-select of a call: Questa 2021.1 vopt crashes on it)
            endcase
        else
            f_ext = f_ext_main(op);
    endfunction

    // States a bus cycle starts in (S_FETCH is the next instruction; S_INT_ACK goes on
    // from the fetch's T1)
    function automatic logic f_is_bus(input z80_state_t st);
        case (st)
            S_PREFIX, S_IDX_D, S_IDX_OP, S_OP_FETCH1, S_OP_FETCH2, S_MEM_RD, S_MEM_WR,
            S_STACK_WR1, S_STACK_WR2, S_STACK_RD1, S_STACK_RD2, S_IO_RD, S_IO_WR: f_is_bus = 1'b1;
            default:                                                          f_is_bus = 1'b0;
        endcase
    endfunction

    // Main table (no prefix); conditional entries are the condition-false totals.
    function automatic logic [4:0] f_t_main(input logic [7:0] op);
        if (op[7:6] == 2'b01)                               // LD r,r' / HALT
            f_t_main = (op == 8'h76) ? 5'd4 : ((op[2:0] == 3'd6) || (op[5:3] == 3'd6)) ? 5'd7 : 5'd4;
        else if (op[7:6] == 2'b10)                          // ALU A,r
            f_t_main = (op[2:0] == 3'd6) ? 5'd7 : 5'd4;
        else
            case (op)
                8'h03, 8'h0B, 8'h13, 8'h1B, 8'h23, 8'h2B, 8'h33, 8'h3B,
                8'hF9:                                            f_t_main = 5'd6;
                8'h02, 8'h06, 8'h0A, 8'h0E, 8'h12, 8'h16, 8'h1A, 8'h1E,
                8'h20, 8'h26, 8'h28, 8'h2E, 8'h30, 8'h38, 8'h3E,
                8'hC6, 8'hCE, 8'hD6, 8'hDE, 8'hE6, 8'hEE, 8'hF6, 8'hFE: f_t_main = 5'd7;
                8'h10:                                            f_t_main = 5'd8;
                8'h01, 8'h11, 8'h21, 8'h31, 8'h36,
                8'hC1, 8'hD1, 8'hE1, 8'hF1, 8'hC3, 8'hC9,
                8'hC2, 8'hCA, 8'hD2, 8'hDA, 8'hE2, 8'hEA, 8'hF2, 8'hFA,
                8'hC4, 8'hCC, 8'hD4, 8'hDC, 8'hE4, 8'hEC, 8'hF4, 8'hFC: f_t_main = 5'd10;
                8'h09, 8'h19, 8'h29, 8'h39, 8'h34, 8'h35,
                8'hC5, 8'hD5, 8'hE5, 8'hF5, 8'hD3, 8'hDB,
                8'hC7, 8'hCF, 8'hD7, 8'hDF, 8'hE7, 8'hEF, 8'hF7, 8'hFF: f_t_main = 5'd11;
                8'h18:                                            f_t_main = 5'd12;
                8'h32, 8'h3A:                                     f_t_main = 5'd13;
                8'h22, 8'h2A:                                     f_t_main = 5'd16;
                8'hCD:                                            f_t_main = 5'd17;
                8'hE3:                                            f_t_main = 5'd19;
                8'hC0, 8'hC8, 8'hD0, 8'hD8, 8'hE0, 8'hE8, 8'hF0, 8'hF8: f_t_main = 5'd5;
                default:                                          f_t_main = 5'd4;
            endcase
    endfunction

    // ED table; block instructions are the totals without a repeat.
    function automatic logic [4:0] f_t_ed(input logic [7:0] op);
        if (op[7:6] == 2'b01)
            case (op[2:0])
                3'd0, 3'd1: f_t_ed = 5'd12;                         // IN r,(C) / OUT (C),r
                3'd2:       f_t_ed = 5'd15;                         // SBC/ADC HL,rr
                3'd3:       f_t_ed = 5'd20;                         // LD (nn),rr / LD rr,(nn)
                3'd5:       f_t_ed = 5'd14;                         // RETN / RETI
                3'd7:       f_t_ed = (op[5:4] == 2'b10) ? 5'd18 :   // RRD / RLD
                                     (op[5:4] == 2'b11) ? 5'd8  : 5'd9; // LD I/R,A / LD A,I/R
                default:    f_t_ed = 5'd8;                          // NEG / IM
            endcase
        else if ((op[7:5] == 3'b101) && !op[2])
            f_t_ed = 5'd16;                                         // LDI CPI INI OUTI ...
        else
            f_t_ed = 5'd8;                                          // Two-byte NOP
    endfunction

    // Total for the instruction decoded from prefix and opcode (taken at S_DECODE).
    function automatic logic [4:0] f_t_insn(input logic [7:0] pfx, input logic idx, input logic [7:0] op);
        if (pfx == 8'hCB)
            f_t_insn = idx ? ((op[7:6] == 2'b01) ? 5'd20 : 5'd23) :      // DD/FD CB d op
                       (op[2:0] != 3'd6) ? 5'd8 : (op[7:6] == 2'b01) ? 5'd12 : 5'd15;
        else if (pfx == 8'hED)
            f_t_insn = f_t_ed(op);
        else if ((pfx == 8'hDD) || (pfx == 8'hFD))
            case (op)
                8'h34, 8'h35:                                     f_t_insn = 5'd23;
                8'h36, 8'h46, 8'h4E, 8'h56, 8'h5E, 8'h66, 8'h6E, 8'h7E,
                8'h70, 8'h71, 8'h72, 8'h73, 8'h74, 8'h75, 8'h77,
                8'h86, 8'h8E, 8'h96, 8'h9E, 8'hA6, 8'hAE, 8'hB6, 8'hBE: f_t_insn = 5'd19;
                default:                                          f_t_insn = f_t_main(op) + 5'd4;
            endcase
        else
            f_t_insn = f_t_main(op);
    endfunction
    logic [D-1:0] w_a_q;
    logic [D-1:0] w_f_q;
    logic [D-1:0] w_b_q;
    logic [D-1:0] w_c_q;
    logic [D-1:0] w_d_q;
    logic [D-1:0] w_e_q;
    logic [D-1:0] w_h_q;
    logic [D-1:0] w_l_q;
    logic [D-1:0] w_i_q;
    logic [D-1:0] w_r_q;
    logic [A-1:0] w_sp_q;
    logic         w_iff1_q;
    logic         w_iff2_q;
    logic [1:0]   w_im_q;
    logic [D-1:0] r_op_lo_q;
    logic [D-1:0] r_op_hi_q;
    logic [D-1:0] r_fetch_dat_q;    // Opcode byte sampled at M1 T2 (before refresh)
    logic [D-1:0] r_ld_lo_q;         // Latched low byte from S_MEM_RD for LD rr,(nn)
    logic [D-1:0] r_mem_wr_data_q;
    logic         r_ei_delay_q;      // One-instruction EI delay: INT blocked for one fetch after EI
    logic         r_nmi_prev_q;      // Previous NMI_N level for edge detection
    logic         r_nmi_edge_q;      // Latched NMI falling-edge flag (cleared when NMI is serviced)
    // T-state timing (OI-D1)
    logic [1:0]   r_tstate_q;        // T-state counter within current M-cycle (0=T1 1=T2 2=T3 3=T4)
    logic         w_tstate_last;     // High on the last T-state of the current M-cycle
    logic         w_ctrl_wait_stall; // Gate for control/writeback: !tstate_last | (T2 & WAIT)
    logic [D-1:0] w_ctrl_dat;        // i_dat pass-through
    z80_exec_t    r_exec_q;
    z80_exec_t    r_exec_next;
    logic [2:0]   r_dst_sel_q;
    logic [2:0]   r_src_sel_q;
    logic [1:0]   r_op_bytes_q;
    z80_rrpair_sel_t r_rrpair_sel_q;      // 16-bit register pair selector
    logic [2:0]   r_dst_sel_next;
    logic [2:0]   r_src_sel_next;
    logic [1:0]   r_op_bytes_next;
    z80_rrpair_sel_t r_rrpair_sel_next;    // Next register pair selector
    logic         w_wait_stall;                 // Wait-state request (active when low)
    logic [1:0]   w_wait_tstate;                // T-state that WAIT extends
    logic         w_int_request;                // Maskable interrupt request
    logic         w_nmi_request;                // Non-maskable interrupt request
    logic         w_irq_window;                 // Interrupts may be taken: not mid-fetch
    logic         w_busrq_request;              // Bus request request
    logic         r_busak_q;                    // Latched BUSAK state (held while BUSRQ asserted)
    logic [7:0]   w_src_val;
    logic [7:0]   w_alu_src;
    logic [7:0]   w_alu_dst;
    logic [7:0]   w_dst_val;
    logic [15:0]  w_hl;
    z80_exec_t    w_dec_exec;
    logic [2:0]   w_dec_dst_sel;
    logic [2:0]   w_dec_src_sel;
    logic [1:0]   w_dec_op_bytes;
    z80_rrpair_sel_t w_dec_rrpair_sel;     // Decoded register pair selector
    logic [4:0]   w_dec_next_state;
    // DD CB d op / FD CB d op always work on (IX+d)/(IY+d). With a register in op[2:0]
    // other than 6 (undocumented), a rotate, shift, SET or RES also copies its result to
    // that register (H and L mean H and L here, not IXH/IXL); BIT only tests.
    logic         w_is_ddcb;
    logic [2:0]   w_ddcb_dst_sel;
    logic [4:0]   w_ddcb_next_state;
    logic         r_cbcopy_en_q;
    logic [2:0]   r_cbcopy_sel_q;
    logic [4:0]   w_ctrl_state_next;
    z80_exec_t    w_ctrl_exec_next;
    logic [7:0]   w_ctrl_ir_next;
    logic [7:0]   w_ctrl_prefix_next;
    logic [15:0]  w_ctrl_pc_next;
    logic [2:0]   w_ctrl_dst_sel_next;
    logic [2:0]   w_ctrl_src_sel_next;
    logic [1:0]   w_ctrl_op_bytes_next;
    z80_rrpair_sel_t w_ctrl_rrpair_sel_next; // Control unit register pair selector
    logic [7:0]   w_bus_dat;
    logic [15:0]  w_bus_adr;
    logic         w_bus_m1_n;
    logic         w_bus_mreq_n;
    logic         w_bus_iorq_n;
    logic         w_bus_rd_n;
    logic         w_bus_wr_n;
    logic         w_bus_rfsh_n;
    logic         w_bus_halt_n;
    logic         w_bus_busak_n;
    logic [7:0]   w_alu_result;
    logic [15:0]  w_alu_result_16;        // 16-bit ALU result
    logic [7:0]   w_alu_flags;
    logic [7:0]   w_wb_flags;                   // ALU flags as written (BIT (IX+d): bits 5/3 from the address)
    // MEMPTR (WZ): the Z80's internal address latch. Only BIT n,(HL) exposes it (in flag
    // bits 5 and 3). Set as memptr_eng.txt (boo_boo, Vladimir Kladov) describes: 16-bit
    // loads and stores through (nn), LD A,(nn)/(rr) and LD (nn)/(rr),A, JP/CALL nn (taken
    // or not), taken JR/DJNZ, returns, RST, interrupts, EX (SP),rr, ADD/ADC/SBC HL/IX/IY,
    // RLD/RRD, the (IX+d)/(IY+d) forms, I/O, CPI/CPD and repeating LDIR/LDDR/CPIR/CPDR.
    // Others leave it unchanged.
    logic [15:0]  r_wz_q;
    logic         w_insn_end;
    logic         w_alu_write_a;
    logic         w_alu_write_flags;
    logic         w_alu_write_16;         // 16-bit result valid flag
    logic [15:0]  w_rr_pair;              // Currently selected 16-bit register pair
    logic [15:0]  w_push_data;            // 16-bit data to push on stack (rr pair or return PC)
    logic         w_rf_we_reg2;           // Second register write enable (for 16-bit pair low byte)
    logic [2:0]   w_rf_we_sel2;
    logic [7:0]   w_rf_we_data2;
    logic         w_pc_we;
    logic [15:0]  w_pc_exec_next;
    logic         w_rf_we_reg;
    logic [2:0]   w_rf_we_sel;
    logic [7:0]   w_rf_we_data;
    logic         w_rf_we_reg_m;          // with the DD CB register copy merged in
    logic [2:0]   w_rf_we_sel_m;
    logic [7:0]   w_rf_we_data_m;
    logic         w_rf_ex_af;
    logic         w_rf_exx;
    logic         w_rf_we_a;
    logic [7:0]   w_rf_a_data;
    logic         w_rf_we_f;
    logic [7:0]   w_rf_f_data;
    logic         w_rf_we_i;
    logic [7:0]   w_rf_i_data;
    logic         w_rf_we_r;
    logic [7:0]   w_rf_r_data;
    logic         w_rf_we_sp;
    logic [15:0]  w_rf_sp_data;
    logic         w_rf_we_iff1;
    logic         w_rf_iff1_data;
    logic         w_rf_we_iff2;
    logic         w_rf_iff2_data;
    logic         w_rf_we_im;
    logic [1:0]   w_rf_im_data;
    // IX / IY register wires
    logic [15:0]  w_ix_q;
    logic [15:0]  w_iy_q;
    logic         w_rf_we_ix;
    logic [15:0]  w_rf_ix_data;
    logic         w_rf_we_iy;
    logic [15:0]  w_rf_iy_data;
    logic         w_rf_we_hl;       // HL atomic write for LDI/LDD block ops
    logic [15:0]  w_rf_hl_data;
    // Index register select (set from prefix at S_DECODE)
    z80_idx_sel_t r_idx_sel_q;
    z80_idx_sel_t w_hl_idx;       // IX/IY when H/L mean IXH/IXL or IYH/IYL
    z80_idx_sel_t r_idx_sel_next;
    // Effective address for (HL) / (IX+d) / (IY+d) indirect addressing
    logic [15:0]  w_idx_ea;
    logic [15:0]  w_de;
    logic [15:0]  w_bc;

    assign w_wait_stall    = ~i_wait_n;
    assign w_busrq_request  = ~i_busrq_n;
    // INT: only active when IFF1=1 and not in the one-instruction EI grace period
    assign w_int_request    = ~i_int_n & w_iff1_q & ~r_ei_delay_q;
    // NMI: edge-triggered (falling edge latched into r_nmi_edge_q)
    assign w_nmi_request    = r_nmi_edge_q;

    // Interrupts are taken only at T1 of a fetch, before MREQ falls: one that arrives
    // later in the fetch waits for the next instruction, so a fetch already on the bus
    // always completes (it is never cut short while a device holds WAIT low). Outside
    // S_FETCH the window is open (HALT wakes on a request).
    assign w_irq_window = (r_state_q != S_FETCH) | (r_tstate_q == 2'd0);

    // T-state last: high on the final T-state of the current M-cycle.
    // For S_FETCH the interrupt-pending condition at T1 forces tstate_last high
    // so the CPU takes the interrupt there (before MREQ is ever asserted).
    always @* begin
        case (r_state_q)
            // The opcode fetch ends after T2: the decode and execute states that follow
            // are its T3 and T4 (refresh), so a simple instruction takes 4 T-states.
            // An NMI lets the fetch run on (it is the NMI's M1); INT ends it at T1.
            S_FETCH:                        w_tstate_last = (r_tstate_q == 2'd1) |
                                                            (w_irq_window & w_int_request & !w_nmi_take);
            S_PREFIX:                       w_tstate_last = (r_tstate_q == 2'd1);
            // Interrupt acknowledge: T1 is the fetch's T1; T2 and two automatic wait states
            // (IORQ from the first), the vector read as the second ends. T3-T4 refresh follows.
            S_INT_ACK:                      w_tstate_last = (r_tstate_q == 2'd2);
            S_INT_RFSH, S_RFSH:             w_tstate_last = (r_tstate_q == 2'd1);
            S_IDX_D, S_IDX_OP,
            S_MEM_RD,
            S_STACK_WR1, S_STACK_WR2,
            S_STACK_RD1, S_STACK_RD2:       w_tstate_last = (r_tstate_q == 2'd2);
            // Cycles with a tail (see w_short) end a T-state early
            S_OP_FETCH1, S_OP_FETCH2:       w_tstate_last = (r_tstate_q == (w_op_to_exec ? 2'd1 : 2'd2));
            S_MEM_WR:                       w_tstate_last = (r_tstate_q == (f_is_block_in(r_exec_q) ? 2'd1 : 2'd2));
            S_IO_RD:                        w_tstate_last = (r_tstate_q == 2'd3);
            S_IO_WR:                        w_tstate_last = (r_tstate_q == (f_is_block_out(r_exec_q) ? 2'd2 : 2'd3));
            default:                         w_tstate_last = 1'b1; // 1-cycle internal states
        endcase
    end
    // WAIT is sampled in T2, except in an interrupt acknowledge, where IORQ only falls in
    // the first automatic wait state: WAIT extends the second, which ends with the vector.
    // A refresh does not sample WAIT (2'd3: a T-state it never reaches).
    assign w_wait_tstate     = (r_state_q == S_INT_ACK) ? 2'd2 :
                               ((r_state_q == S_RFSH) || (r_state_q == S_INT_RFSH)) ? 2'd3 : 2'd1;
    assign w_short = (((r_state_q == S_OP_FETCH1) || (r_state_q == S_OP_FETCH2)) && w_op_to_exec) ||
                     ((r_state_q == S_MEM_WR) && f_is_block_in(r_exec_q)) ||
                     ((r_state_q == S_IO_WR) && f_is_block_out(r_exec_q));
    // NMI: taken at T1 of a fetch, which then completes as the NMI's M1
    assign w_nmi_take = (r_state_q == S_FETCH) &&
                        (((r_tstate_q == 2'd0) && w_nmi_request) || r_nmi_take_q);
    // Combined wait: prevent state advance at non-last T-states; also extend on WAIT
    assign w_ctrl_wait_stall = !w_tstate_last | (r_tstate_q == w_wait_tstate & w_wait_stall);
    // During S_FETCH/S_PREFIX the control unit decides decode when the M1 cycle ends
    // (T3/T4). At that point the external data bus is no longer guaranteed to hold
    // the opcode byte because M1 has moved into refresh. Use the value sampled at T2.
    assign w_ctrl_dat = i_dat;          // The fetch now ends at T2, with the opcode on the bus
    
    // BUSAK (Bus Acknowledge) protocol, as on the Z80: BUSRQ is sampled at the clock
    // enable that ends a machine cycle (the state advances there, WAIT included), and
    // BUSAK then asserts and holds until a clock enable sees BUSRQ released. The cycle
    // in progress always completes; while BUSAK is low every strobe is high and the
    // whole core is frozen (w_ce_core) at T1 of the next machine cycle, which runs
    // from its start once the bus comes back. (Before 2026-12-06 BUSAK asserted as
    // soon as BUSRQ fell and dropped the strobes mid-cycle, and the cycle was issued
    // again afterwards, so a device saw one access twice.)
    logic w_busak_next;
    logic w_ce_core;                                          // Core clock enable
    // A tail continues the bus cycle before it, so the bus is not given up in between.
    assign w_tail_next  = ((r_state_q == S_DECODE) && !w_is_ddcb) || (w_short && !w_ctrl_wait_stall);
    assign w_busak_next = w_busrq_request & (r_busak_q | (!w_ctrl_wait_stall & !w_tail_next));
    assign w_ce_core    = i_ce & !r_busak_q;
    
    assign w_hl = {w_h_q, w_l_q};
    assign w_de = {w_d_q, w_e_q};
    assign w_bc = {w_b_q, w_c_q};
    // Effective address: HL normally, IX+d or IY+d when indexed prefix active
    assign w_idx_ea = (r_idx_sel_q == IDX_IX) ? (w_ix_q + {{8{r_op_lo_q[7]}}, r_op_lo_q}) :
                      (r_idx_sel_q == IDX_IY) ? (w_iy_q + {{8{r_op_lo_q[7]}}, r_op_lo_q}) :
                      w_hl;
    // Select current 16-bit register pair for ALU operations
    // For ADD IX,rr / ADD IY,rr the rrpair_sel=HL (opcode[5:4]=2'b10 = DD 29/FD 29) means IX/IY
    assign w_rr_pair = (r_rrpair_sel_q == RRPAIR_BC) ? w_bc :
                       (r_rrpair_sel_q == RRPAIR_DE) ? w_de :
                       (r_rrpair_sel_q == RRPAIR_HL) ?
                           ((r_exec_q == X_ADD_IX_RR) ? w_ix_q :
                            (r_exec_q == X_ADD_IY_RR) ? w_iy_q :
                            w_hl) :
                       w_sp_q;  // RRPAIR_SP
    // For CB BIT/SET/RES: src_sel encodes the bit position (0-7), not a register index
    assign w_alu_src = ((r_exec_q == X_BIT) || (r_exec_q == X_SET) || (r_exec_q == X_RES)) ?
                                         {5'b0, r_src_sel_q} :
                                         (((r_exec_q == X_ADD_A_R) || (r_exec_q == X_SUB_R) ||
                                             (r_exec_q == X_AND_R) || (r_exec_q == X_XOR_R) ||
                                             (r_exec_q == X_OR_R) || (r_exec_q == X_CP_R) ||
                                             (r_exec_q == X_ADC_R) || (r_exec_q == X_SBC_R)) &&
                                            (r_src_sel_q == 3'd6) && (r_state_q == S_MEM_RD)) ? i_dat :
                                         // Block search compares A with the byte read from (HL)
                                         (f_is_block_cp(r_exec_q) && (r_state_q == S_MEM_RD)) ? i_dat :
                                         // Indexed ALU ops: source is the mem byte read via (IX/IY+d)
                                         ((r_exec_q == X_ADD_A_IDX_D) || (r_exec_q == X_ADC_A_IDX_D) ||
                                          (r_exec_q == X_SUB_IDX_D)   || (r_exec_q == X_SBC_A_IDX_D) ||
                                          (r_exec_q == X_AND_IDX_D)   || (r_exec_q == X_XOR_IDX_D)   ||
                                          (r_exec_q == X_OR_IDX_D)    || (r_exec_q == X_CP_IDX_D))
                                             ? ((r_state_q == S_MEM_RD) ? i_dat : w_src_val) :
                                         ((r_exec_q == X_ADD_A_IMM8) || (r_exec_q == X_SUB_IMM8) ||
                                            (r_exec_q == X_AND_IMM8) || (r_exec_q == X_XOR_IMM8) ||
                                            (r_exec_q == X_OR_IMM8) || (r_exec_q == X_CP_IMM8) ||
                                            (r_exec_q == X_ADC_IMM8) || (r_exec_q == X_SBC_IMM8)) ?
                                            r_op_lo_q :
                                         // LD A,I / LD A,R: source is I or R
                                         (r_exec_q == X_LD_A_I) ? w_i_q :
                                         (r_exec_q == X_LD_A_R) ? w_r_q :
                                         w_src_val;
    // Data to push: return address for CALL/INT/NMI; {A,F} for PUSH AF (rrpair=11); IX/IY for PUSH IX/IY; register pair otherwise
    assign w_push_data = (r_exec_q == X_CALL)         ? r_pc_q           :
                         (r_exec_q == X_CALL_CC)      ? r_pc_q           :
                         (r_exec_q == X_RST)          ? r_pc_q           :
                         f_is_int_ack(r_exec_q)       ? r_pc_q           :
                         (r_exec_q == X_INT_NMI)       ? r_pc_q           :
                         (r_exec_q == X_EX_SP_HL)     ? w_hl             :
                         (r_exec_q == X_PUSH_IX)      ? w_ix_q           :
                         (r_exec_q == X_EX_SP_IX)     ? w_ix_q           :
                         (r_exec_q == X_PUSH_IY)      ? w_iy_q           :
                         (r_exec_q == X_EX_SP_IY)     ? w_iy_q           :
                         (r_exec_q == X_LD_MEM_NN_IX) ? w_ix_q           :
                         (r_exec_q == X_LD_MEM_NN_IY) ? w_iy_q           :
                         (r_exec_q == X_LD_MEM_NN_RR) ? w_rr_pair        :
                         (r_rrpair_sel_q == RRPAIR_SP) ? {w_a_q, w_f_q} :
                         w_rr_pair;
    assign w_alu_dst = (((r_exec_q == X_INC_MEM_HL) || (r_exec_q == X_DEC_MEM_HL) ||
                          (r_exec_q == X_INC_IDX_D)  || (r_exec_q == X_DEC_IDX_D)  ||
                          (r_exec_q == X_RLD) || (r_exec_q == X_RRD) || f_is_cb(r_exec_q)) &&
                        (r_state_q == S_MEM_RD)) ? i_dat : w_dst_val;

    z80_instruction_decode u_instruction_decode (
        .i_opcode     ( r_ir_q           ),
        .i_prefix     ( r_prefix_q       ),
        .o_exec       ( w_dec_exec       ),
        .o_dst_sel    ( w_dec_dst_sel    ),
        .o_src_sel    ( w_dec_src_sel    ),
        .o_op_bytes   ( w_dec_op_bytes   ),
        .o_next_state ( w_dec_next_state ),
        .o_rrpair_sel ( w_dec_rrpair_sel )
    );

    // Undocumented DD/FD forms: in instructions with only register operands, H and L
    // stand for the high and low bytes of IX or IY (LD IXH,B, ADD A,IYL, INC IXH, ...).
    assign w_hl_idx = ((r_exec_q == X_LD_R_R) || (r_exec_q == X_LD_R_IMM8) ||
                       (r_exec_q == X_INC_R)  || (r_exec_q == X_DEC_R)     ||
                       (r_exec_q == X_ADD_A_R) || (r_exec_q == X_ADC_R)    ||
                       (r_exec_q == X_SUB_R)  || (r_exec_q == X_SBC_R)     ||
                       (r_exec_q == X_AND_R)  || (r_exec_q == X_XOR_R)     ||
                       (r_exec_q == X_OR_R)   || (r_exec_q == X_CP_R)) ? r_idx_sel_q : IDX_HL;

    z80_register_file u_register_file (
        .i_clk       ( i_clk          ),
        .i_rst_n      ( i_rst_n         ),
        .i_ce        ( w_ce_core      ),
        .i_ex_af     ( w_rf_ex_af     ),
        .i_exx       ( w_rf_exx       ),
        .i_read_sel_a( r_src_sel_q    ),
        .i_read_sel_b( r_dst_sel_q    ),
        .i_hl_idx    ( w_hl_idx       ),
        .o_read_a    ( w_src_val      ),
        .o_read_b    ( w_dst_val      ),
        .i_we_reg    ( w_rf_we_reg_m  ),
        .i_we_sel    ( w_rf_we_sel_m  ),
        .i_we_data   ( w_rf_we_data_m ),
        .i_we_a      ( w_rf_we_a      ),
        .i_a_data    ( w_rf_a_data    ),
        .i_we_f      ( w_rf_we_f      ),
        .i_f_data    ( w_rf_f_data    ),
        .i_we_i      ( w_rf_we_i      ),
        .i_i_data    ( w_rf_i_data    ),
        .i_we_r      ( w_rf_we_r      ),
        .i_r_data    ( w_rf_r_data    ),
        .i_we_sp     ( w_rf_we_sp     ),
        .i_sp_data   ( w_rf_sp_data   ),
        .i_we_iff1   ( w_rf_we_iff1   ),
        .i_iff1_data ( w_rf_iff1_data ),
        .i_we_iff2   ( w_rf_we_iff2   ),
        .i_iff2_data ( w_rf_iff2_data ),
        .i_we_im     ( w_rf_we_im     ),
        .i_im_data   ( w_rf_im_data   ),
        .i_we_reg2   ( w_rf_we_reg2   ),
        .i_we_sel2   ( w_rf_we_sel2   ),
        .i_we_data2  ( w_rf_we_data2  ),
        .i_we_ix     ( w_rf_we_ix     ),
        .i_ix_data   ( w_rf_ix_data   ),
        .i_we_iy     ( w_rf_we_iy     ),
        .i_iy_data   ( w_rf_iy_data   ),
        .i_we_hl     ( w_rf_we_hl     ),
        .i_hl_data   ( w_rf_hl_data   ),
        .o_a         ( w_a_q          ),
        .o_f         ( w_f_q          ),
        .o_b         ( w_b_q          ),
        .o_c         ( w_c_q          ),
        .o_d         ( w_d_q          ),
        .o_e         ( w_e_q          ),
        .o_h         ( w_h_q          ),
        .o_l         ( w_l_q          ),
        .o_i         ( w_i_q          ),
        .o_r         ( w_r_q          ),
        .o_sp        ( w_sp_q         ),
        .o_iff1      ( w_iff1_q       ),
        .o_iff2      ( w_iff2_q       ),
        .o_im        ( w_im_q         ),
        .o_ix        ( w_ix_q         ),
        .o_iy        ( w_iy_q         )
    );

    z80_control_unit u_control_unit (
        .i_state         ( r_state_q           ),
        .i_exec          ( r_exec_q            ),
        .i_ir            ( r_ir_q              ),
        .i_prefix        ( r_prefix_q          ),
        .i_pc            ( r_pc_q              ),
        .i_dat           ( w_ctrl_dat          ),
        .i_dst_sel       ( r_dst_sel_q         ),
        .i_src_sel       ( r_src_sel_q         ),
        .i_op_bytes      ( r_op_bytes_q        ),
        .i_rrpair_sel    ( r_rrpair_sel_q      ),
        .i_f             ( w_f_q               ),
        .i_im            ( w_im_q              ),
        .i_wait_stall    ( w_ctrl_wait_stall  ),
        .i_busrq_request ( r_busak_q           ),
        .i_int_request   ( w_int_request & w_irq_window & !w_nmi_take ),
        .i_nmi_request   ( (r_state_q == S_FETCH) ? w_nmi_take : (w_nmi_request & w_irq_window) ),
        .i_dec_exec      ( w_dec_exec          ),
        .i_dec_dst_sel   ( w_ddcb_dst_sel      ),
        .i_dec_src_sel   ( w_dec_src_sel       ),
        .i_dec_op_bytes  ( w_dec_op_bytes      ),
        .i_dec_next_state( w_ddcb_next_state   ),
        .o_state_next    ( w_ctrl_state_next   ),
        .o_exec_next     ( w_ctrl_exec_next    ),
        .o_ir_next       ( w_ctrl_ir_next      ),
        .o_prefix_next   ( w_ctrl_prefix_next  ),
        .o_pc_next       ( w_ctrl_pc_next      ),
        .o_dst_sel_next  ( w_ctrl_dst_sel_next ),
        .o_src_sel_next  ( w_ctrl_src_sel_next ),
        .o_op_bytes_next ( w_ctrl_op_bytes_next),
        .o_op_to_exec    ( w_op_to_exec        )
    );

    z80_bus_interface u_bus_interface (
        .i_tstate        ( r_tstate_q      ),
        .i_state         ( r_state_q       ),
        .i_exec          ( r_exec_q        ),
        .i_ir            ( r_ir_q          ),
        .i_dst_sel       ( r_dst_sel_q     ),
        .i_src_sel       ( r_src_sel_q     ),
        .i_rrpair_sel    ( r_rrpair_sel_q  ),
        .i_pc            ( r_pc_q          ),
        .i_hl            ( w_hl            ),
        .i_de            ( w_de            ),
        .i_idx_ea        ( w_idx_ea        ),
        .i_i             ( w_i_q           ),
        .i_ix            ( w_ix_q          ),
        .i_iy            ( w_iy_q          ),
        .i_src_val       ( w_src_val       ),
        .i_op_lo         ( r_op_lo_q       ),
        .i_op_hi         ( r_op_hi_q       ),
        .i_mem_wr_data   ( r_mem_wr_data_q ),
        .i_dat           ( i_dat           ),
        .i_busrq_request ( r_busak_q       ),
        .i_busak_hold    ( r_busak_q       ),
        .i_sp            ( w_sp_q          ),
        .i_push_data     ( w_push_data     ),
        .i_bc            ( w_bc            ),
        .i_r             ( w_r_q           ),
        .o_dat           ( w_bus_dat       ),
        .o_adr           ( w_bus_adr       ),
        .o_m1_n          ( w_bus_m1_n      ),
        .o_mreq_n        ( w_bus_mreq_n    ),
        .o_iorq_n        ( w_bus_iorq_n    ),
        .o_rd_n          ( w_bus_rd_n      ),
        .o_wr_n          ( w_bus_wr_n      ),
        .o_rfsh_n        ( w_bus_rfsh_n    ),
        .o_halt_n        ( w_bus_halt_n    ),
        .o_busak_n       ( w_bus_busak_n   )
    );

    z80_alu u_alu (
        .i_exec        ( r_exec_q          ),
        .i_a           ( w_a_q             ),
        .i_src         ( w_alu_src         ),
        .i_dst         ( w_alu_dst         ),
        .i_f           ( w_f_q             ),
        .i_iff2        ( w_iff2_q          ),
        .i_hl          ( w_hl              ),
        .i_ix          ( w_ix_q            ),
        .i_iy          ( w_iy_q            ),
        .i_rr          ( w_rr_pair         ),
        .o_result      ( w_alu_result      ),
        .o_result_16   ( w_alu_result_16   ),
        .o_flags       ( w_alu_flags       ),
        .o_write_a     ( w_alu_write_a     ),
        .o_write_flags ( w_alu_write_flags ),
        .o_write_16    ( w_alu_write_16    )
    );

    z80_pc_control u_pc_control (
        .i_exec    ( r_exec_q      ),
        .i_ir      ( r_ir_q        ),
        .i_hl      ( w_hl          ),
        .i_ix      ( w_ix_q        ),
        .i_iy      ( w_iy_q        ),
        .i_b       ( w_b_q         ),
        .i_f       ( w_f_q         ),
        .i_pc      ( r_pc_q        ),
        .i_op_lo   ( r_op_lo_q     ),
        .i_op_hi   ( r_op_hi_q     ),
        .o_pc_we   ( w_pc_we       ),
        .o_pc_next ( w_pc_exec_next)
    );

    z80_writeback_unit u_writeback_unit (
        .i_state         ( r_state_q         ),
        .i_exec          ( r_exec_q          ),
        .i_dst_sel       ( r_dst_sel_q       ),
        .i_src_sel       ( r_src_sel_q       ),
        .i_rrpair_sel    ( r_rrpair_sel_q    ),
        .i_src_val       ( w_src_val         ),
        .i_op_lo         ( r_op_lo_q         ),
        .i_op_hi         ( r_op_hi_q         ),
        .i_ld_lo         ( r_ld_lo_q         ),
        .i_mem_lo        ( r_op_lo_q         ),
        .i_alu_result    ( w_alu_result      ),
        .i_alu_result_16 ( w_alu_result_16   ),
        .i_alu_flags     ( w_wb_flags        ),
        .i_alu_write_a   ( w_alu_write_a     ),
        .i_alu_write_flags( w_alu_write_flags),
        .i_alu_write_16  ( w_alu_write_16    ),
        .i_wait_stall    ( w_ctrl_wait_stall ),
        .i_dat           ( i_dat             ),
        .i_a_q           ( w_a_q             ),
        .i_mem_wr_data   ( r_mem_wr_data_q   ),
        .i_f_q           ( w_f_q             ),
        .i_i_q           ( w_i_q             ),
        .i_r_q           ( w_r_q             ),
        .i_sp_q          ( w_sp_q            ),
        .i_hl_q          ( w_hl              ),
        .i_de_q          ( w_de              ),
        .i_bc_q          ( w_bc              ),
        .i_ix_q          ( w_ix_q            ),
        .i_iy_q          ( w_iy_q            ),
        .i_iff1_q        ( w_iff1_q          ),
        .i_iff2_q        ( w_iff2_q          ),
        .i_im_q          ( w_im_q            ),
        .o_rf_we_reg     ( w_rf_we_reg       ),
        .o_rf_we_sel     ( w_rf_we_sel       ),
        .o_rf_we_data    ( w_rf_we_data      ),
        .o_rf_ex_af      ( w_rf_ex_af        ),
        .o_rf_exx        ( w_rf_exx          ),
        .o_rf_we_a       ( w_rf_we_a         ),
        .o_rf_a_data     ( w_rf_a_data       ),
        .o_rf_we_f       ( w_rf_we_f         ),
        .o_rf_f_data     ( w_rf_f_data       ),
        .o_rf_we_i       ( w_rf_we_i         ),
        .o_rf_i_data     ( w_rf_i_data       ),
        .o_rf_we_r       ( w_rf_we_r         ),
        .o_rf_r_data     ( w_rf_r_data       ),
        .o_rf_we_sp      ( w_rf_we_sp        ),
        .o_rf_sp_data    ( w_rf_sp_data      ),
        .o_rf_we_iff1    ( w_rf_we_iff1      ),
        .o_rf_iff1_data  ( w_rf_iff1_data    ),
        .o_rf_we_iff2    ( w_rf_we_iff2      ),
        .o_rf_iff2_data  ( w_rf_iff2_data    ),
        .o_rf_we_im      ( w_rf_we_im        ),
        .o_rf_im_data    ( w_rf_im_data      ),
        .o_rf_we_ix      ( w_rf_we_ix        ),
        .o_rf_ix_data    ( w_rf_ix_data      ),
        .o_rf_we_iy      ( w_rf_we_iy        ),
        .o_rf_iy_data    ( w_rf_iy_data      ),
        .o_rf_we_hl      ( w_rf_we_hl        ),
        .o_rf_hl_data    ( w_rf_hl_data      ),
        .o_rf_we_reg2    ( w_rf_we_reg2      ),
        .o_rf_we_sel2    ( w_rf_we_sel2      ),
        .o_rf_we_data2   ( w_rf_we_data2     )
    );

    // LDIR/LDDR: after HL/BC writeback (S_LDI_WB), check if BC was != 1.
    // If so, PC -= 2 to re-execute the LDIR/LDDR from the ED prefix byte.
    // Check current BC BEFORE the BC-- write: if BC==1, after decrement BC=0, stop.
    // CPIR/CPDR also stop on a match; block I/O counts in B alone.
    assign w_block_repeat = (r_state_q == S_LDI_WB) && !w_ctrl_wait_stall &&
            (((r_exec_q == X_LDIR) && (w_bc != 16'd1)) ||
             ((r_exec_q == X_LDDR) && (w_bc != 16'd1)) ||
             (((r_exec_q == X_CPIR) || (r_exec_q == X_CPDR)) && (w_bc != 16'd1) && !w_f_q[6]) ||
             (((r_exec_q == X_INIR) || (r_exec_q == X_INDR) ||
               (r_exec_q == X_OTIR) || (r_exec_q == X_OTDR)) && (w_b_q != 8'd1)));

    // Taken: JR cc / DJNZ jump, CALL cc / RET cc condition true, or a block repeat.
    assign w_taken_now = r_taken_q | w_block_repeat |
            ((r_state_q == S_EXEC) && (((r_exec_q == X_JR_CC) || (r_exec_q == X_DJNZ)) && w_pc_we)) |
            ((r_state_q == S_EXEC) && ((r_exec_q == X_CALL_CC) || (r_exec_q == X_RET_CC)) &&
             f_cc_true(r_ir_q[5:3], w_f_q));
    always @* begin
        case (r_exec_q)
            X_JR_CC, X_DJNZ,
            X_LDIR, X_LDDR, X_CPIR, X_CPDR,
            X_INIR, X_INDR, X_OTIR, X_OTDR: w_tgt_extra = 3'd5;
            X_RET_CC:                       w_tgt_extra = 3'd6;
            X_CALL_CC:                      w_tgt_extra = 3'd7;
            default:                        w_tgt_extra = 3'd0;
        endcase
    end
    // Interrupt responses (counted from T1 of the fetch they replace): NMI 11,
    // IM 1 13, IM 2 19. IM 0 runs an instruction: its total + 2 (r_im0_q).
    assign w_tgt = (r_exec_q == X_INT_NMI)                            ? 6'd11 :
                   (r_exec_q == X_INT_IM1)                            ? 6'd13 :
                   (r_exec_q == X_INT_IM2)                            ? 6'd19 :
                   {1'b0, r_tgt_q} + (w_taken_now ? {3'b0, w_tgt_extra} : 6'd0) +
                   (r_im0_q ? 6'd2 : 6'd0);                    // IM 0: a 6-T-state acknowledge for the M1

    // Bus-cycle placement: where the next bus cycle starts (see r_cs_q). Interrupt
    // responses: the NMI's M1 and the acknowledge (IM 1, IM 2) have 1 more T-state.
    assign w_ext_all = (r_state_q == S_DECODE) ? f_ext(r_prefix_q, (r_idx_sel_q != IDX_HL), r_ir_q) : r_ext_q;
    assign w_ext_k   = (r_k_q > 3'd5) ? 3'd0 :
                       ((r_k_q == 3'd0) && (r_state_q != S_DECODE) &&
                        ((r_exec_q == X_INT_NMI) || (r_exec_q == X_INT_IM1) || (r_exec_q == X_INT_IM2))) ? 3'd1 :
                       w_ext_all[3 * r_k_q +: 3];
    assign w_cyc_end = r_cs_q + {3'b0, r_base_q} + {3'b0, w_ext_k};

    // BIT n,(IX+d) / (IY+d): flag bits 5 and 3 come from the high byte of the address
    // IX+d (the Z80's internal WZ register), not from the byte tested.
    // BIT n,(HL) takes them from MEMPTR's high byte.
    assign w_wb_flags = ((r_exec_q == X_BIT) && (r_idx_sel_q != IDX_HL))
                      ? {w_alu_flags[7:6], w_idx_ea[13], w_alu_flags[4], w_idx_ea[11], w_alu_flags[2:0]}
                      : ((r_exec_q == X_BIT) && (r_dst_sel_q == 3'd6))
                      ? {w_alu_flags[7:6], r_wz_q[13], w_alu_flags[4], r_wz_q[11], w_alu_flags[2:0]}
                      : w_alu_flags;
    // The clock an instruction ends on (the next fetch, or the timing pad, is next).
    assign w_insn_end = ((r_state_next == S_FETCH) || ((r_state_next == S_PAD) && (r_resume_next == S_FETCH))) &&
                        (r_state_q != S_FETCH) && (r_state_q != S_PAD) && (r_state_q != S_HALT);

    assign w_is_ddcb         = (r_prefix_q == 8'hCB) && (r_idx_sel_q != IDX_HL);
    assign w_ddcb_dst_sel    = w_is_ddcb ? 3'd6     : w_dec_dst_sel;
    assign w_ddcb_next_state = w_is_ddcb ? S_MEM_RD : w_dec_next_state;

    // The copy is written as the result goes to memory (the writeback unit does not use
    // its register port in S_MEM_WR).
    wire w_cbcopy_now = r_cbcopy_en_q && (r_state_q == S_MEM_WR) && !w_ctrl_wait_stall;
    assign w_rf_we_reg_m  = w_cbcopy_now | w_rf_we_reg;
    assign w_rf_we_sel_m  = w_cbcopy_now ? r_cbcopy_sel_q  : w_rf_we_sel;
    assign w_rf_we_data_m = w_cbcopy_now ? r_mem_wr_data_q : w_rf_we_data;

    always @* begin : Z80_CONTROL
        r_state_next = w_ctrl_state_next;
        r_pc_next = w_ctrl_pc_next;
        r_ir_next = w_ctrl_ir_next;
        r_prefix_next = w_ctrl_prefix_next;
        r_exec_next = w_ctrl_exec_next;
        r_dst_sel_next = w_ctrl_dst_sel_next;
        r_src_sel_next = w_ctrl_src_sel_next;
        r_op_bytes_next = w_ctrl_op_bytes_next;
        // rrpair_sel is decoded combinationally from the opcode; latch it when
        // transitioning through S_DECODE (where all other decoded fields are latched).
        // On all other states preserve the current value.
        r_rrpair_sel_next = (r_state_q == S_DECODE) ? w_dec_rrpair_sel : r_rrpair_sel_q;
        // Index register select: set from prefix at S_DECODE, cleared at S_FETCH.
        // DD CB and FD CB set it on leaving S_PREFIX, since the prefix then reads CB.
        r_idx_sel_next = (r_state_q == S_DECODE) ?
                             ((r_prefix_q == 8'hDD) ? IDX_IX :
                              (r_prefix_q == 8'hFD) ? IDX_IY :
                              (r_prefix_q == 8'hCB) ? r_idx_sel_q :
                              IDX_HL) :
                         (r_state_q == S_FETCH) ? IDX_HL :
                         ((r_state_q == S_PREFIX) && (w_ctrl_state_next == S_IDX_D)) ?
                             ((r_prefix_q == 8'hDD) ? IDX_IX : IDX_IY) :
                         r_idx_sel_q;
        if (w_block_repeat) begin
            r_pc_next = r_pc_q - 16'd2;
        end

        // Timing governor: an instruction that would start the next fetch before its
        // UM0080 total goes through S_PAD first. HALT is not padded (it is 4T already).
        r_tcnt_next = r_tcnt_q + 6'd1;
        // Interrupt acknowledge. IM 0 with an unprefixed instruction on the bus runs it: the
        // byte becomes the opcode and decode follows (decode and the first execute state are
        // the acknowledge's T3-T4, as for a fetch); its operand bytes come from memory read
        // cycles the device answers, with the PC left at the interrupted address. IM 0 with
        // a prefix byte (CB, DD, ED, FD) refreshes in S_INT_RFSH and then fetches the rest
        // of the opcode in normal M1 cycles (S_PREFIX), again at the interrupted address,
        // which the device answers. Zilog says only that later bytes come by "a normal memory
        // read sequence"; an M1 fetch for a prefix's opcode byte is an assumption, not
        // measured on a Z80. IM 1 and IM 2 refresh in S_INT_RFSH, then push the PC.
        r_im0_next = (r_state_q == S_FETCH) ? 1'b0 : r_im0_q;
        if ((r_state_q == S_INT_ACK) && !w_ctrl_wait_stall) begin
            if (r_exec_q == X_INT_IM0) begin
                r_im0_next = 1'b1;
                if ((i_dat == 8'hCB) || (i_dat == 8'hDD) || (i_dat == 8'hED) || (i_dat == 8'hFD)) begin
                    r_prefix_next = i_dat;
                    r_state_next  = S_INT_RFSH;
                end else begin
                    r_ir_next     = i_dat;
                    r_prefix_next = 8'h00;
                    r_state_next  = S_DECODE;
                end
            end else
                r_state_next  = S_INT_RFSH;
        end
        if (r_state_q == S_INT_RFSH)
            r_state_next = !w_tstate_last ? S_INT_RFSH : r_im0_q ? S_PREFIX : S_STACK_WR1;
        // IM 0: no PC increment for the further opcode bytes, displacement or operands
        if (r_im0_q && ((r_state_q == S_PREFIX) || (r_state_q == S_IDX_D) || (r_state_q == S_IDX_OP) ||
                        (r_state_q == S_OP_FETCH1) || (r_state_q == S_OP_FETCH2)))
            r_pc_next = r_pc_q;

        // NMI: the fetch has run as the NMI's M1 (its byte is ignored); refresh, then push.
        r_resume_next = r_resume_q;
        if ((r_state_q == S_FETCH) && !w_ctrl_wait_stall && (w_ctrl_state_next == S_STACK_WR1))
            r_state_next = S_INT_RFSH;
        // A prefix's M1 refreshes (S_RFSH) before the next opcode byte or the displacement.
        if (((r_state_q == S_FETCH) || (r_state_q == S_PREFIX)) && !w_ctrl_wait_stall &&
            ((w_ctrl_state_next == S_PREFIX) || (w_ctrl_state_next == S_IDX_D))) begin
            r_state_next  = S_RFSH;
            r_resume_next = w_ctrl_state_next;
        end
        if (r_state_q == S_RFSH)
            r_state_next = !w_tstate_last ? S_RFSH : r_resume_q;

        // Bus-cycle placement: S_PAD holds the next fetch back to the instruction's total
        // and any other bus cycle back to the T-state a Z80 starts it on.
        if (r_state_q == S_PAD) begin
            if (r_resume_q == S_FETCH)
                r_state_next = (r_tcnt_q + 6'd1 >= w_tgt) ? S_FETCH : S_PAD;
            else
                r_state_next = (r_tcnt_q + 6'd1 >= w_cyc_end) ? r_resume_q : S_PAD;
        end else if ((r_state_next == S_FETCH) && (r_state_q != S_FETCH) &&
                     (r_state_q != S_HALT) && (r_tcnt_q + 6'd1 < w_tgt)) begin
            r_state_next  = S_PAD;
            r_resume_next = S_FETCH;
        end else if (f_is_bus(r_state_next) && !w_ctrl_wait_stall && (r_tcnt_q + 6'd1 < w_cyc_end)) begin
            r_resume_next = r_state_next;
            r_state_next  = S_PAD;
        end
        w_bus_enter = f_is_bus(r_state_next) && ((r_state_q == S_PAD) || !w_ctrl_wait_stall);
        if ((r_tstate_q == w_wait_tstate) && w_wait_stall)
            r_tcnt_next = r_tcnt_q;                         // Wait states are not counted
        else if ((r_state_next == S_FETCH) && (r_state_q != S_FETCH))
            r_tcnt_next = 6'd0;                             // Next instruction starts
        else if ((r_state_q == S_PREFIX) && (w_ctrl_state_next == S_PREFIX) && !w_ctrl_wait_stall)
            r_tcnt_next = r_tcnt_q - 6'd3;                  // DD/FD chain: the earlier prefix was a 4T instruction

        o_dat = r_tail_q ? r_tail_dat : w_bus_dat;
        o_adr = r_tail_q ? r_tail_adr : w_bus_adr;
        {o_m1_n, o_mreq_n, o_iorq_n, o_rd_n, o_wr_n, o_rfsh_n} = r_tail_q ? r_tail_ctl :
            {w_bus_m1_n, w_bus_mreq_n, w_bus_iorq_n, w_bus_rd_n, w_bus_wr_n, w_bus_rfsh_n};
        // DD CB d op decodes after a memory read, not an M1: no refresh there.
        if ((r_state_q == S_DECODE) && w_is_ddcb) begin
            o_adr = r_pc_q;
            {o_m1_n, o_mreq_n, o_iorq_n, o_rd_n, o_wr_n, o_rfsh_n} = 6'b111111;
        end
        o_halt_n = w_bus_halt_n;
        o_busak_n = w_bus_busak_n;

    end

    always_ff @(posedge i_clk, negedge i_rst_n) begin : Z80_TOP_LEVEL
        if (!i_rst_n) begin
            r_state_q <= S_FETCH;
            r_pc_q <= '0;
            r_ir_q <= '0;
            r_prefix_q <= '0;
            r_op_lo_q <= '0;
            r_op_hi_q <= '0;
            r_fetch_dat_q <= '0;
            r_ld_lo_q <= '0;
            r_mem_wr_data_q <= '0;
            r_exec_q <= X_NOP;
            r_dst_sel_q <= 3'd0;
            r_src_sel_q <= 3'd0;
            r_op_bytes_q <= 2'd0;
            r_rrpair_sel_q <= RRPAIR_BC;
            r_idx_sel_q <= IDX_HL;
            r_ei_delay_q <= 1'b0;
            r_nmi_prev_q <= 1'b1;
            r_nmi_edge_q <= 1'b0;
            r_tstate_q   <= 2'd0;
            r_tcnt_q     <= 6'd0;
            r_wz_q       <= 16'd0;
            r_im0_q      <= 1'b0;
            r_cbcopy_en_q  <= 1'b0;
            r_cbcopy_sel_q <= 3'd0;
            r_tgt_q      <= 5'd4;
            r_taken_q    <= 1'b0;
            r_resume_q   <= S_FETCH;
            r_cs_q       <= 6'd0;
            r_base_q     <= 3'd4;
            r_k_q        <= 3'd0;
            r_ext_q      <= '0;
            r_tail_q     <= 1'b0;
            r_tail_adr   <= '0;
            r_tail_dat   <= '0;
            r_tail_ctl   <= '1;
            r_nmi_take_q <= 1'b0;
        end else if (w_ce_core) begin
            r_tcnt_q <= r_tcnt_next;
            // Bus-cycle placement bookkeeping (see r_cs_q)
            r_resume_q <= r_resume_next;
            if (r_state_q == S_FETCH)
                r_ext_q <= '0;
            else if (r_state_q == S_DECODE)
                r_ext_q <= w_ext_all;
            if ((r_state_next == S_FETCH) && (r_state_q != S_FETCH)) begin
                r_cs_q <= 6'd0; r_k_q <= 3'd0; r_base_q <= 3'd4;
            end else if ((r_state_q == S_FETCH) && (r_state_next == S_INT_ACK))
                r_base_q <= 3'd6;                           // T1, T2, two wait states, T3, T4
            else if ((r_state_q == S_PREFIX) && (w_ctrl_state_next == S_PREFIX) && !w_ctrl_wait_stall) begin
                r_cs_q <= 6'd0; r_k_q <= 3'd0;              // DD/FD chain: this prefix starts the instruction
            end else if (w_bus_enter) begin
                r_cs_q   <= r_tcnt_q + 6'd1;
                r_k_q    <= r_k_q + 3'd1;
                r_base_q <= ((r_state_next == S_PREFIX) || (r_state_next == S_IO_RD) ||
                             (r_state_next == S_IO_WR)) ? 3'd4 : 3'd3;
            end
            r_tail_q <= w_tail_next;
            if (w_tail_next) begin
                r_tail_adr <= w_bus_adr;
                r_tail_dat <= w_bus_dat;
                r_tail_ctl <= {w_bus_m1_n, w_bus_mreq_n, w_bus_iorq_n, w_bus_rd_n, w_bus_wr_n, w_bus_rfsh_n};
            end
            r_nmi_take_q <= w_nmi_take && (r_state_next == S_FETCH);
            // MEMPTR updates
            if ((r_state_q == S_EXEC) && ((r_exec_q == X_ADD_HL_RR) || (r_exec_q == X_ADC_HL_RR) ||
                                          (r_exec_q == X_SBC_HL_RR)))
                r_wz_q <= w_hl + 16'd1;
            else if ((r_state_q == S_EXEC) && (r_exec_q == X_ADD_IX_RR))
                r_wz_q <= w_ix_q + 16'd1;
            else if ((r_state_q == S_EXEC) && (r_exec_q == X_ADD_IY_RR))
                r_wz_q <= w_iy_q + 16'd1;
            else if ((r_state_q == S_EXEC) && ((r_exec_q == X_JR) || (r_exec_q == X_JR_CC) ||
                                               (r_exec_q == X_DJNZ)) && w_pc_we)
                r_wz_q <= w_pc_exec_next;               // a jump taken: its target
            else if (((r_state_q == S_MEM_RD) || (r_state_q == S_MEM_WR)) && (r_idx_sel_q != IDX_HL) &&
                     !w_ctrl_wait_stall)
                r_wz_q <= w_idx_ea;
            // A return, RST or interrupt: the address it jumps to (as the PC, below)
            else if ((r_state_q == S_STACK_RD2) && !w_ctrl_wait_stall &&
                     ((r_exec_q == X_RET) || (r_exec_q == X_RET_CC) || (r_exec_q == X_RETI) ||
                      (r_exec_q == X_RETN) || (r_exec_q == X_INT_IM2)))
                r_wz_q <= {i_dat, (r_exec_q == X_INT_IM2) ? r_ld_lo_q : r_op_lo_q};
            else if ((r_state_q == S_STACK_WR2) && !w_ctrl_wait_stall && (r_exec_q == X_RST))
                r_wz_q <= {10'b0, r_ir_q[5:3], 3'b0};
            else if ((r_state_q == S_STACK_WR2) && !w_ctrl_wait_stall && (r_exec_q == X_INT_IM1))
                r_wz_q <= 16'h0038;
            else if ((r_state_q == S_STACK_WR2) && !w_ctrl_wait_stall && (r_exec_q == X_INT_NMI))
                r_wz_q <= 16'h0066;
            // I/O: the port address + 1 (IND, OUTD: - 1). INI puts BC on the bus before B
            // counts down and OUTI after, as MEMPTR takes it. OUT (n),A: {A, n + 1}.
            else if (((r_state_q == S_IO_RD) || (r_state_q == S_IO_WR)) && !w_ctrl_wait_stall) begin
                if ((r_exec_q == X_IND) || (r_exec_q == X_INDR) ||
                    (r_exec_q == X_OUTD) || (r_exec_q == X_OTDR))
                    r_wz_q <= w_bus_adr - 16'd1;
                else if (r_exec_q == X_OUT)
                    r_wz_q <= {w_bus_adr[15:8], w_bus_adr[7:0] + 8'd1};
                else
                    r_wz_q <= w_bus_adr + 16'd1;
            end
            else if (w_insn_end) begin
                unique case (r_exec_q)
                    X_LD_RR_MEM_NN, X_LD_MEM_NN_RR, X_LD_HL_MEM_NN, X_LD_IX_MEM_NN, X_LD_IY_MEM_NN,
                    X_LD_MEM_NN_IX, X_LD_MEM_NN_IY, X_LD_A_MEM_NN:
                        r_wz_q <= {r_op_hi_q, r_op_lo_q} + 16'd1;
                    X_LD_MEM_NN_A:
                        r_wz_q <= {w_a_q, r_op_lo_q + 8'd1};
                    X_JP, X_JP_CC, X_CALL, X_CALL_CC:
                        r_wz_q <= {r_op_hi_q, r_op_lo_q};
                    X_RLD, X_RRD: r_wz_q <= w_hl + 16'd1;
                    X_EX_SP_HL, X_EX_SP_IX, X_EX_SP_IY:
                        r_wz_q <= {r_op_hi_q, r_op_lo_q};      // the value from the stack
                    X_LD_A_MEM_RR:
                        r_wz_q <= w_rr_pair + 16'd1;
                    X_LD_MEM_RR_A: begin
                        logic [15:0] v_rr1;
                        v_rr1 = w_rr_pair + 16'd1;
                        r_wz_q <= {w_a_q, v_rr1[7:0]};
                    end
                    // A repeat: the instruction's address + 1 (the PC goes back to it)
                    X_LDIR, X_LDDR:
                        if (w_block_repeat) r_wz_q <= r_pc_q - 16'd1;
                    X_CPI:  r_wz_q <= r_wz_q + 16'd1;
                    X_CPD:  r_wz_q <= r_wz_q - 16'd1;
                    X_CPIR: r_wz_q <= w_block_repeat ? r_pc_q - 16'd1 : r_wz_q + 16'd1;
                    X_CPDR: r_wz_q <= w_block_repeat ? r_pc_q - 16'd1 : r_wz_q - 16'd1;
                    default: ;
                endcase
            end
            r_im0_q  <= r_im0_next;
            if (r_state_q == S_DECODE) begin
                r_tgt_q        <= f_t_insn(r_prefix_q, (r_idx_sel_q != IDX_HL), r_ir_q);
                r_cbcopy_en_q  <= w_is_ddcb && (r_ir_q[2:0] != 3'd6) && (r_ir_q[7:6] != 2'b01);
                r_cbcopy_sel_q <= r_ir_q[2:0];
            end
            if (r_state_q == S_FETCH)
                r_taken_q <= 1'b0;
            else if (w_taken_now)
                r_taken_q <= 1'b1;
            r_state_q <= r_state_next;
            r_pc_q <= r_pc_next;
            r_ir_q <= r_ir_next;
            r_prefix_q <= r_prefix_next;
            r_exec_q <= r_exec_next;
            r_dst_sel_q <= r_dst_sel_next;
            r_src_sel_q <= r_src_sel_next;
            r_op_bytes_q <= r_op_bytes_next;
            r_rrpair_sel_q <= r_rrpair_sel_next;
            r_idx_sel_q <= r_idx_sel_next;

            // Sample opcode during M1 T2 (or held T2 while WAIT is asserted) so
            // decode uses valid data instead of refresh/open-bus values.
            if (((r_state_q == S_FETCH) || (r_state_q == S_PREFIX)) &&
                (r_tstate_q == 2'd1) && !w_wait_stall)
                r_fetch_dat_q <= i_dat;

            // Operand low byte; S_IDX_D holds a displacement and S_INT_ACK an interrupt vector.
            if (((r_state_q == S_OP_FETCH1) || (r_state_q == S_IDX_D) ||
                 (r_state_q == S_INT_ACK)) && !w_ctrl_wait_stall)
                r_op_lo_q <= i_dat;

            if ((r_state_q == S_OP_FETCH2) && !w_ctrl_wait_stall)
                r_op_hi_q <= i_dat;

            // Stack pop: latch low byte (at SP) during first read cycle
            if ((r_state_q == S_STACK_RD1) && !w_ctrl_wait_stall)
                r_op_lo_q <= i_dat;

            // LD rr,(nn) read sequence:
            // S_MEM_RD:     read from nn (low byte) → latch into r_ld_lo_q
            // S_STACK_RD2:  read from nn+1 (high byte) → use i_dat directly at writeback
            if ((r_state_q == S_MEM_RD) && !w_ctrl_wait_stall &&
                ((r_exec_q == X_LD_RR_MEM_NN) ||
                 (r_exec_q == X_LD_HL_MEM_NN) ||
                 (r_exec_q == X_LD_IX_MEM_NN) ||
                 (r_exec_q == X_LD_IY_MEM_NN) ||
                 (r_exec_q == X_INT_IM2)))
                r_ld_lo_q <= i_dat;

            // EX (SP),rr: hold the high byte for writeback after the stack writes.
            if ((r_state_q == S_STACK_RD2) && !w_ctrl_wait_stall &&
                ((r_exec_q == X_EX_SP_HL) || (r_exec_q == X_EX_SP_IX) || (r_exec_q == X_EX_SP_IY)))
                r_op_hi_q <= i_dat;

            // MEM_RD latch for (HL)/(IX+d) block read (LDI/LDD: keep byte for write)
            if ((r_state_q == S_MEM_RD) && !w_ctrl_wait_stall &&
                ((r_exec_q == X_INC_MEM_HL) || (r_exec_q == X_DEC_MEM_HL) ||
                 (r_exec_q == X_INC_IDX_D)  || (r_exec_q == X_DEC_IDX_D)  ||
                 (r_exec_q == X_LDI) || (r_exec_q == X_LDD) ||
                 (r_exec_q == X_LDIR) || (r_exec_q == X_LDDR) ||
                 (r_exec_q == X_RLD) || (r_exec_q == X_RRD) ||
                 f_is_cb(r_exec_q) || f_is_block_out(r_exec_q)))
                r_mem_wr_data_q <= (((r_exec_q == X_INC_MEM_HL) ||
                                     (r_exec_q == X_INC_IDX_D))) ? w_alu_result :
                                   (((r_exec_q == X_DEC_MEM_HL) ||
                                     (r_exec_q == X_DEC_IDX_D))) ? w_alu_result :
                                   f_is_cb(r_exec_q)             ? w_alu_result :
                                   (r_exec_q == X_RLD)           ? {i_dat[3:0], w_a_q[3:0]} :
                                   (r_exec_q == X_RRD)           ? {w_a_q[3:0], i_dat[7:4]} :
                                   i_dat;  // LDI/LDD and block output: pass the source byte through

            // Block input: hold the port byte for the memory write that follows.
            if ((r_state_q == S_IO_RD) && !w_ctrl_wait_stall && f_is_block_in(r_exec_q))
                r_mem_wr_data_q <= i_dat;

            if (r_state_q == S_EXEC) begin
                unique case (r_exec_q)
                    X_NOP: begin
                    end

                    X_HALT: begin
                    end

                    X_LD_R_R: begin
                    end

                    X_LD_R_IMM8: begin
                    end

                    X_ADD_A_R, X_SUB_R, X_AND_R, X_XOR_R, X_OR_R: begin
                    end

                    X_CP_R: begin
                    end

                    X_INC_R, X_DEC_R: begin
                    end

                    X_JP, X_JR, X_JP_CC, X_JR_CC, X_JP_HL, X_DJNZ,
                    X_JP_IX, X_JP_IY: begin
                        if (w_pc_we)
                            r_pc_q <= w_pc_exec_next;
                    end

                    default: begin
                    end
                endcase
            end

            // CALL: after both stack writes, jump PC to call target {op_hi, op_lo}
            if ((r_state_q == S_STACK_WR2) && !w_ctrl_wait_stall &&
                ((r_exec_q == X_CALL) || (r_exec_q == X_CALL_CC)))
                r_pc_q <= {r_op_hi_q, r_op_lo_q};

            // RST: after stack push, jump to the page-zero vector in the opcode
            if ((r_state_q == S_STACK_WR2) && !w_ctrl_wait_stall && (r_exec_q == X_RST))
                r_pc_q <= {10'b0, r_ir_q[5:3], 3'b0};

            // INT (IM2): jump through the vector table once both bytes are read
            if ((r_state_q == S_STACK_RD2) && !w_ctrl_wait_stall && (r_exec_q == X_INT_IM2))
                r_pc_q <= {i_dat, r_ld_lo_q};

            // INT (IM1): after stack push, jump to fixed vector 0x0038
            if ((r_state_q == S_STACK_WR2) && !w_ctrl_wait_stall && (r_exec_q == X_INT_IM1))
                r_pc_q <= 16'h0038;

            // NMI: after stack push, jump to fixed vector 0x0066
            if ((r_state_q == S_STACK_WR2) && !w_ctrl_wait_stall && (r_exec_q == X_INT_NMI))
                r_pc_q <= 16'h0066;

            // RET / RETI / RETN: after both stack reads, restore PC from {high_byte_on_bus, latched_low_byte}
            if ((r_state_q == S_STACK_RD2) && !w_ctrl_wait_stall &&
                ((r_exec_q == X_RET) || (r_exec_q == X_RET_CC) ||
                 (r_exec_q == X_RETI) || (r_exec_q == X_RETN)))
                r_pc_q <= {i_dat, r_op_lo_q};

            // EI delay: set for one instruction grace period after EI
            if ((r_state_q == S_EXEC) && !w_ctrl_wait_stall && (r_exec_q == X_EI))
                r_ei_delay_q <= 1'b1;
            else if ((r_state_q == S_FETCH) && !w_ctrl_wait_stall)
                r_ei_delay_q <= 1'b0;

            // NMI edge detection: latch falling edge of NMI_N
            r_nmi_prev_q <= i_nmi_n;
            if (r_nmi_prev_q && !i_nmi_n)  // falling edge
                r_nmi_edge_q <= 1'b1;
            else if ((r_state_q == S_STACK_WR2) && !w_ctrl_wait_stall && (r_exec_q == X_INT_NMI))
                r_nmi_edge_q <= 1'b0;  // clear when NMI is serviced

            // T-state counter: hold on WAIT, else reset at end of M-cycle, else advance.
            // WAIT comes first: the opcode fetch now ends in T2, the T-state WAIT extends.
            if (r_tstate_q == w_wait_tstate && w_wait_stall)
                r_tstate_q <= r_tstate_q;  // WAIT: hold (T2; T3 in an interrupt acknowledge)
            else if (w_tstate_last)
                r_tstate_q <= 2'd0;
            else
                r_tstate_q <= r_tstate_q + 2'd1;
        end
    end : Z80_TOP_LEVEL

    // BUSAK runs on the clock enable itself, so it can release a frozen core.
    always_ff @(posedge i_clk, negedge i_rst_n) begin : Z80_BUSAK
        if (!i_rst_n)
            r_busak_q <= 1'b0;
        else if (i_ce)
            r_busak_q <= w_busak_next;
    end : Z80_BUSAK

endmodule : z80
`default_nettype wire
