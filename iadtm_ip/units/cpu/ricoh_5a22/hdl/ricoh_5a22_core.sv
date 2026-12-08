//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ricoh_5a22_core.sv
//  Module:      ricoh_5a22_core
//  Description:
//      Gate 5 65C816 core. Runs the 6502 instruction set plus the 65C02 additions
//      in emulation mode (E=1), and enters native mode with XCE. In native mode
//      REP/SEP select 8- or 16-bit accumulator and index registers: immediates,
//      loads/stores, read-modify-write, and PHA/PHX/PHY/PLA/PLX/PLY become two-byte
//      operations (16-bit RMW writes the high byte first, as the hardware does).
//      Gate 5 added the 65C816 addressing modes (24-bit absolute long and long,X;
//      [dp] and [dp],Y; sr,S and (sr,S),Y), a relocatable direct page (D loaded by
//      TCD/PLD, stored by TDC/PHD), BRL, and the long jumps JML/JSL/RTL; Gate 6 the
//      remaining 65C816-only instructions (PEA/PEI/PER, PHB/PHK/PLB, TCS/TSC,
//      TXY/TYX, XBA, MVN/MVP, STP, WDM).
//      Gate 7A adds interrupts: /NMI (falling edge), /IRQ (level, masked by P.I),
//      BRK/COP, and /ABORT, each with the emulation (3-byte) or native (4-byte, PBR
//      first) frame and the matching vector; RTI pulls the native frame; WAI waits for
//      an interrupt line; MVN/MVP can be interrupted between bytes and resume. A taken
//      interrupt always clears PBR and sets I/clears D. /ABORT restores PC, S, and P to
//      their instruction-start values and discards the instruction's register results;
//      bus writes already issued are not undone.
//      Integrates the register file, instruction register, decoder, and ALU under a
//      multi-state control FSM with one bus access per bus cycle. Not yet
//      cycle-exact against the WDC cycle tables (Gate 7B).
//
//      Opcodes that need later-gate behavior are decoded for their correct length
//      and then executed as NOPs until their gate lands:
//        COP, MVN/MVP, PEA/PEI/PER, PHB/PHK/PLB, STP/WAI/WDM, TCS/TSC, TXY/TYX, XBA.
//      BRK/RTI use the emulation-mode stack frame and vector in both modes until
//      Gate 7. IRQ/NMI/ABORT are not sampled yet (Gate 7).
//
//  Date:        2026-10-07
//---------------------------------------------------------------------------------------
`default_nettype none
module ricoh_5a22_core
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_clk,                 // CPU bus clock
    input  wire          i_rst_n,                // Active-low asynchronous reset
    input  wire          i_ready,               // Bus cycle may complete (RDY & BE)
    input  wire          i_irq_n,               // [/IRQ] Level-sensitive, masked by P.I
    input  wire          i_nmi_n,               // [/NMI] Falling-edge sensitive
    input  wire          i_abort_n,             // [/ABORT] Aborts the instruction in progress
    //------------------------------------------//---------------------------------------
    // Bus                                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [7:0]   i_dat,                 // Read data
    output logic [7:0]   o_dat,                 // Write data
    output logic [23:0]  o_adr,                 // Bank:offset address
    output logic         o_rd_wr_n,             // Read (1) / write (0)
    output logic         o_vda,                 // Valid data address
    output logic         o_vpa,                 // Valid program address
    output logic         o_vp_n,                // Vector pull (active low)
    output logic         o_ml_n,                // Memory lock (active low)
    output logic         o_mx,                  // M (clock low) / X (clock high) status
    output logic         o_e                    // Emulation-mode status
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
`include "ricoh_5a22_defs.svh"

    localparam logic [4:0] S_IDLE   = 5'd0;     // Post-reset idle
    localparam logic [4:0] S_RST_LO = 5'd1;     // Read reset vector low byte
    localparam logic [4:0] S_RST_HI = 5'd2;     // Read reset vector high byte
    localparam logic [4:0] S_FETCH  = 5'd3;     // Opcode fetch
    localparam logic [4:0] S_OPR    = 5'd4;     // Operand byte fetch
    localparam logic [4:0] S_EA     = 5'd5;     // Effective-address generation
    localparam logic [4:0] S_PTR_LO = 5'd6;     // Indirect pointer low byte
    localparam logic [4:0] S_PTR_HI = 5'd7;     // Indirect pointer high byte
    localparam logic [4:0] S_EA2    = 5'd8;     // Effective address from pointer
    localparam logic [4:0] S_RD     = 5'd9;     // Data read
    localparam logic [4:0] S_EXEC   = 5'd10;    // ALU / register / PC update
    localparam logic [4:0] S_WR     = 5'd11;    // Data write
    localparam logic [4:0] S_PUSH   = 5'd12;    // Stack push (sequenced by r_cnt)
    localparam logic [4:0] S_PULL   = 5'd13;    // Single stack pull
    localparam logic [4:0] S_RET    = 5'd14;    // RTS / RTI stack pulls (sequenced by r_cnt)
    localparam logic [4:0] S_VEC_LO = 5'd15;    // Interrupt vector low byte
    localparam logic [4:0] S_VEC_HI = 5'd16;    // Interrupt vector high byte
    localparam logic [4:0] S_PTR_BK = 5'd17;    // Indirect pointer bank byte (24-bit pointers)
    localparam logic [4:0] S_MV_RD  = 5'd18;    // Block move: read source byte
    localparam logic [4:0] S_MV_WR  = 5'd19;    // Block move: write destination byte, update registers
    localparam logic [4:0] S_STOP   = 5'd20;    // STP: halted until reset
    localparam logic [4:0] S_WAIT   = 5'd21;    // WAI: waiting for an interrupt line
    localparam logic [4:0] S_DP_PEN = 5'd22;    // Direct-page misalignment penalty cycle
    localparam logic [4:0] S_BR_PEN = 5'd23;    // Taken 8-bit branch page-cross cycle
    localparam logic [4:0] S_INT    = 5'd24;    // Internal cycle (no bus access)
    localparam logic [4:0] S_INT2   = 5'd25;    // Two internal cycles
    localparam logic [4:0] S_RET_IO = 5'd26;    // RTS trailing internal cycle

    localparam logic [2:0] DST_NONE = 3'd0;     // No register result
    localparam logic [2:0] DST_C    = 3'd1;     // Accumulator
    localparam logic [2:0] DST_X    = 3'd2;     // X register
    localparam logic [2:0] DST_Y    = 3'd3;     // Y register
    localparam logic [2:0] DST_S    = 3'd4;     // Stack pointer
    localparam logic [2:0] DST_MEM  = 3'd5;     // Memory (via S_WR)
    localparam logic [2:0] DST_D    = 3'd6;     // Direct-page register
    localparam logic [2:0] DST_DBR  = 3'd7;     // Data bank register

    // Interrupt vector kinds
    localparam logic [2:0] VK_COP   = 3'd0;
    localparam logic [2:0] VK_BRK   = 3'd1;
    localparam logic [2:0] VK_ABORT = 3'd2;
    localparam logic [2:0] VK_NMI   = 3'd3;
    localparam logic [2:0] VK_IRQ   = 3'd4;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic [4:0]  r_state;                       // FSM state
    logic [1:0]  r_cnt;                         // Operand / stack sequence counter
    logic [23:0] r_opr;                         // Fetched operand bytes (little endian)
    logic [23:0] r_ea;                          // Effective (or pointer) address
    logic [15:0] r_tmp;                         // Pointer / vector scratch
    logic [7:0]  r_tmpb;                        // Bank byte of a 24-bit pointer
    logic [15:0] r_data;                        // Data read from memory or stack
    logic [15:0] r_wr;                          // ALU result held for the write cycle
    logic        r_hw;                          // Interrupt frame/vector sequence in progress
    logic [2:0]  r_vk;                          // Vector kind of a hardware interrupt
    logic [15:0] r_ipc;                         // Address of the instruction in progress
    logic [15:0] r_s0;                          // S at the start of the instruction
    logic [7:0]  r_p0;                          // P at the start of the instruction
    logic        r_nmi_q;                       // Previous /NMI sample
    logic        r_nmi_pend;                    // NMI edge latched, not yet taken

    // Register file connections
    logic [1:0]  we_c, we_x, we_y, we_s, we_d, we_pc;
    logic        we_dbr, we_pbr, we_p, we_e;
    logic [15:0] c_in, x_in, y_in, s_in, d_in, pc_in;
    logic [7:0]  dbr_in, pbr_in, p_in;
    logic        e_in;
    logic [15:0] reg_c, reg_x, reg_y, reg_s, reg_d, reg_pc;
    logic [7:0]  reg_dbr, reg_pbr, reg_p;
    logic        reg_e;

    // Instruction register and decoder
    logic [7:0]  r_ir;
    logic        w_ir_valid;
    logic [7:0]  w_dec_opcode;
    logic        w_acc8, w_idx8;
    logic [6:0]  dec_mn;
    logic [4:0]  dec_am;
    logic [2:0]  dec_wsel;
    logic [1:0]  dec_opb;
    logic [2:0]  dec_len;
    logic        dec_rd, dec_wr, dec_rmw, dec_br, dec_jmp, dec_call, dec_ret, dec_trap;
    logic        dec_push, dec_pull, dec_dp;
    logic [2:0]  w_nopr;                        // Operand bytes to fetch
    logic [4:0]  w_disp;                        // State after operands are fetched

    // ALU
    logic [3:0]  x_alu_op;
    logic [15:0] x_a, x_b;
    logic [15:0] alu_y;
    logic        alu_n, alu_v, alu_z, alu_c;
    logic        w_wide;

    // Execute decode
    logic [2:0]  x_dest;
    logic [3:0]  x_fmask;                       // {N, V, Z, C} commit mask
    logic        x_p_we;
    logic [7:0]  x_p_val;
    logic        x_xce;                         // Exchange carry and emulation flags
    logic        x_xba;                         // Exchange the accumulator bytes
    logic        x_branch;
    logic        x_brl;                         // BRL: 16-bit relative branch
    logic        x_jump;
    logic [15:0] w_operand;
    logic        w_is_imm;
    logic [7:0]  w_fl_bits;
    logic [7:0]  w_fl_mask;

    // Address generation
    logic        w_dp_wrap;
    logic [15:0] w_dp_ea, w_dpx_ea, w_dpy_ea;
    logic [23:0] w_ea_next, w_ea2, w_ptr_hi_adr, w_ptr_bk_adr;
    logic        w_ea_indirect, w_ptr_dp, w_ptr3, w_is_store;
    logic [15:0] w_pc_inc, w_pc_m1, w_s_inc, w_s_dec;
    logic        w_stk_nowrap;                  // Emulation-mode stack access leaves page 1
    logic [15:0] w_stk_push_adr, w_stk_pull_adr;
    logic        w_ptr_hi_wrap;                 // Pointer high byte wraps within its page
    logic [15:0] w_branch_target;
    logic        w_branch_page_cross;
    logic [15:0] w_per_ea;                      // PER: next-instruction address plus the 16-bit offset
    logic [7:0]  w_pull_mask;
    logic [7:0]  w_push_data;
    logic        w_push_last;
    logic [7:0]  w_wr_data;
    logic [15:0] w_st_val;                      // Value written by the current store/RMW
    logic [23:0] w_ea_hi;                       // Address of the high byte of a 16-bit datum
    logic        w_dp_direct;                   // dp, dp,X, dp,Y, sr,S: high byte wraps within bank 0
    logic        w_wr_hi;                       // Current write cycle carries the high byte
    logic        w_abort_ok;                    // State in which /ABORT is honored
    logic        w_abort_take;                  // Abort the instruction in progress this cycle
    logic        w_hw_take;                     // NMI/IRQ taken at this instruction boundary
    logic        w_preempt;                     // This cycle starts an interrupt frame
    logic        w_nmi_req;                     // An /NMI edge is pending
    logic        w_i_mask;                      // I flag as seen by the /IRQ sample
    logic        r_i_pre;                       // I flag before the previous instruction
    logic        r_i_dly;                       // Previous instruction was CLI, SEI or PLP
    logic        w_int_seq;                     // The push sequence is an interrupt frame
    logic        w_wake;                        // WAI: an interrupt line is active
    logic [2:0]  w_step;                        // Frame step: 0 PBR, 1 PCH, 2 PCL, 3 P
    logic [7:0]  w_p_push;                      // P as pushed by an interrupt frame
    logic [7:0]  w_int_data;                    // Interrupt frame byte for the current step
    logic [2:0]  w_vk;                          // Vector kind in use
    logic [15:0] w_vec;                         // Vector address (bank 0)
    logic        w_ret_last;                    // Final pull of RTS/RTL/RTI
    logic        w_ret_hi_save;                 // RTL/native RTI latches the PC high byte
    logic        w_unused;
    logic [23:0] w_opr_now;       // Operand bytes including the byte arriving in S_OPR
    logic [15:0] w_data_now;      // Read data including the byte arriving in S_RD
    logic        w_abs_direct;    // Absolute-family mode that skips S_EA
    logic        w_abs_pen;       // Indexed absolute access that needs the internal cycle
    logic        w_dpiy_pen;      // (dp),Y access that needs the internal cycle
    logic        w_fold_imm;      // Immediate instruction executes in its last operand cycle
    logic        w_fold_rd;       // Memory-read instruction executes in its last read cycle
    logic        w_exec_now;      // Execute the register update in this cycle
    logic        w_fold_pull;     // Pulls execute in their last stack read cycle
    logic        w_fold_jmp;      // JMP/JML load the PC in their last operand or pointer cycle
    logic [15:0] w_tmp_now;       // Pointer word including the byte arriving in S_PTR_HI
    logic [7:0]  w_tmpb_now;      // Pointer bank including the byte arriving in S_PTR_BK

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic: decode support
    //-----------------------------------------------------------------------------------
    assign w_acc8       = reg_e | reg_p[5];
    assign w_idx8       = reg_e | reg_p[4];
    assign w_dec_opcode = (r_state == S_FETCH) ? i_dat : r_ir;   // Decode the byte arriving on the bus
    assign w_nopr       = dec_len - 3'd1;
    assign w_is_store   = dec_wr && !dec_rmw;
    assign w_pc_inc     = reg_pc + 16'd1;
    assign w_pc_m1      = reg_pc - 16'd1;
    assign w_branch_target = reg_pc + {{8{r_opr[7]}}, r_opr[7:0]};
    assign w_branch_page_cross = (w_branch_target[15:8] != reg_pc[15:8]);
    assign w_per_ea     = reg_pc + r_opr[15:0];
    assign w_s_inc      = reg_e ? {8'h01, reg_s[7:0] + 8'h01} : (reg_s + 16'd1);
    assign w_s_dec      = reg_e ? {8'h01, reg_s[7:0] - 8'h01} : (reg_s - 16'd1);
    assign w_pull_mask  = reg_e ? 8'h30 : 8'h00;                  // M/X read as 1 in emulation mode
    // The 65816-only stack instructions address outside page 1 in emulation mode, counting from
    // S at the start of the instruction; S itself still keeps its high byte at $01.
    assign w_stk_nowrap = reg_e && !w_int_seq
                       && (dec_mn == MN_PEA || dec_mn == MN_PEI || dec_mn == MN_PER
                           || dec_mn == MN_PHD || dec_mn == MN_PLD || dec_mn == MN_PLB
                           || dec_mn == MN_JSL || dec_mn == MN_RTL
                           || (dec_mn == MN_JSR && dec_am == AM_ABSIX));
    assign w_stk_push_adr = w_stk_nowrap ? (r_s0 - {14'd0, r_cnt}) : reg_s;
    // RTL's r_cnt starts at 1, the pulls' at 0.
    assign w_stk_pull_adr = w_stk_nowrap
                          ? (r_s0 + {14'd0, r_cnt} + ((r_state == S_PULL) ? 16'd1 : 16'd0))
                          : w_s_inc;

    always_comb begin : DISPATCH
        if (dec_mn == MN_PEI)          w_disp = S_EA;
        else if (dec_mn == MN_STP)     w_disp = S_STOP;
        else if (dec_mn == MN_WAI)     w_disp = S_WAIT;
        else if (dec_mn == MN_MVN || dec_mn == MN_MVP) w_disp = S_MV_RD;
        else if (dec_trap)             w_disp = S_PUSH;
        else if (dec_push)             w_disp = (dec_mn == MN_PEA) ? S_PUSH : S_INT;
        else if (dec_pull)             w_disp = S_INT2;
        else if (dec_ret)              w_disp = S_INT2;
        else if (dec_call)             w_disp = (dec_am == AM_ABSIX) ? S_EA : S_INT;
        else if (dec_mn == MN_XBA)     w_disp = S_INT;
        else if (dec_jmp)              w_disp = (dec_am == AM_ABS || dec_am == AM_ABSL) ? S_EXEC : S_EA;
        else if (dec_am[4])            w_disp = S_EA;
        else                           w_disp = S_EXEC;
    end : DISPATCH

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic: address generation
    //-----------------------------------------------------------------------------------
    always_comb begin : OPR_NOW
        w_opr_now = r_opr;
        if (r_state == S_OPR) begin
            case (r_cnt)
                2'd0:    w_opr_now[7:0]   = i_dat;
                2'd1:    w_opr_now[15:8]  = i_dat;
                default: w_opr_now[23:16] = i_dat;
            endcase
        end
    end : OPR_NOW

    assign w_dp_wrap = reg_e && (reg_d[7:0] == 8'h00);            // Page-wrapped direct page
    assign w_dp_ea   = reg_d + {8'h00, w_opr_now[7:0]};
    assign w_dpx_ea  = w_dp_wrap ? {reg_d[15:8], w_opr_now[7:0] + reg_x[7:0]}
                                 : (reg_d + {8'h00, w_opr_now[7:0]} + reg_x);
    assign w_dpy_ea  = w_dp_wrap ? {reg_d[15:8], w_opr_now[7:0] + reg_y[7:0]}
                                 : (reg_d + {8'h00, w_opr_now[7:0]} + reg_y);

    always_comb begin : EA_NEXT
        case (dec_am)
            AM_DP:     w_ea_next = {8'h00, w_dp_ea};
            AM_DPX:    w_ea_next = {8'h00, w_dpx_ea};
            AM_DPY:    w_ea_next = {8'h00, w_dpy_ea};
            AM_DPI:    w_ea_next = {8'h00, w_dp_ea};
            AM_DPIY:   w_ea_next = {8'h00, w_dp_ea};
            AM_DPIX:   w_ea_next = {8'h00, w_dpx_ea};
            AM_ABS:    w_ea_next = {reg_dbr, w_opr_now[15:0]};
            AM_ABSX:   w_ea_next = {reg_dbr, w_opr_now[15:0]} + {8'h00, reg_x};
            AM_ABSY:   w_ea_next = {reg_dbr, w_opr_now[15:0]} + {8'h00, reg_y};
            AM_ABSI:   w_ea_next = {8'h00, w_opr_now[15:0]};
            AM_ABSIX:  w_ea_next = {reg_pbr, w_opr_now[15:0] + reg_x};
            AM_DPIL:   w_ea_next = {8'h00, w_dp_ea};
            AM_DPILY:  w_ea_next = {8'h00, w_dp_ea};
            AM_ABSIL:  w_ea_next = {8'h00, w_opr_now[15:0]};
            AM_ABSL:   w_ea_next = w_opr_now;
            AM_ABSLX:  w_ea_next = w_opr_now + {8'h00, reg_x};
            AM_SR:     w_ea_next = {8'h00, reg_s + {8'h00, w_opr_now[7:0]}};
            AM_SRIY:   w_ea_next = {8'h00, reg_s + {8'h00, w_opr_now[7:0]}};
            AM_STK_DPI: w_ea_next = {8'h00, w_dp_ea};
            default:   w_ea_next = {reg_dbr, w_opr_now[15:0]};
        endcase
    end : EA_NEXT

    assign w_abs_direct = (w_disp == S_EA) && !dec_jmp && !dec_call
                       && (dec_am == AM_ABS || dec_am == AM_ABSL || dec_am == AM_ABSLX
                           || dec_am == AM_ABSX || dec_am == AM_ABSY);
    assign w_abs_pen    = (dec_am == AM_ABSX || dec_am == AM_ABSY)
                       && (w_is_store || dec_rmw || !w_idx8
                           || ({1'b0, w_opr_now[7:0]} + {1'b0, (dec_am == AM_ABSX) ? reg_x[7:0] : reg_y[7:0]}) >= 9'h100);
    assign w_dpiy_pen   = w_is_store || dec_rmw || !w_idx8
                       || ({1'b0, r_tmp[7:0]} + {1'b0, reg_y[7:0]}) >= 9'h100;

    assign w_ea_indirect = (dec_am == AM_DPI) || (dec_am == AM_DPIX) || (dec_am == AM_DPIY)
                        || (dec_am == AM_ABSI) || (dec_am == AM_ABSIX) || (dec_am == AM_DPIL)
                        || (dec_am == AM_DPILY) || (dec_am == AM_ABSIL) || (dec_am == AM_SRIY);
    assign w_ptr3        = (dec_am == AM_DPIL) || (dec_am == AM_DPILY) || (dec_am == AM_ABSIL);

    always_comb begin : EA_FROM_POINTER
        case (dec_am)
            AM_DPIY, AM_SRIY: w_ea2 = {reg_dbr, r_tmp} + {8'h00, reg_y};
            AM_DPIL:          w_ea2 = {r_tmpb, r_tmp};
            AM_DPILY:         w_ea2 = {r_tmpb, r_tmp} + {8'h00, reg_y};
            default:          w_ea2 = {reg_dbr, r_tmp};
        endcase
    end : EA_FROM_POINTER

    // In emulation mode (dp) and (dp),Y pointers wrap within the page when D[7:0]=0, and the
    // (dp,X) high byte always does. Long pointers [dp], [dp],Y never do; all wrap in bank 0.
    assign w_ptr_dp      = (dec_am == AM_DPI) || (dec_am == AM_DPIY);
    assign w_ptr_hi_wrap = (w_ptr_dp && w_dp_wrap) || (reg_e && dec_am == AM_DPIX);
    assign w_ptr_hi_adr  = w_ptr_hi_wrap ? {r_ea[23:8], r_ea[7:0] + 8'h01}
                                         : {r_ea[23:16], r_ea[15:0] + 16'h0001};
    assign w_ptr_bk_adr  = {w_ptr_hi_adr[23:16], w_ptr_hi_adr[15:0] + 16'h0001};

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic: execute decode
    //-----------------------------------------------------------------------------------
    assign w_is_imm  = (dec_am == AM_IMM_M) || (dec_am == AM_IMM_X) || (dec_am == AM_IMM_8);
    assign w_data_now = (r_state == S_RD || r_state == S_PULL) ? (w_wide ? {i_dat, r_data[7:0]} : {8'h00, i_dat}) : r_data;
    assign w_operand  = (dec_am == AM_ACC) ? reg_c : (w_is_imm ? w_opr_now[15:0] : w_data_now);

    always_comb begin : OPERAND_WIDTH
        case (dec_wsel)
            W_M:     w_wide = !w_acc8;
            W_X:     w_wide = !w_idx8;
            W_16:    w_wide = 1'b1;
            default: w_wide = 1'b0;
        endcase
    end : OPERAND_WIDTH

    always_comb begin : EXEC_DECODE
        x_alu_op = ALU_PASS;
        x_a      = reg_c;
        x_b      = w_operand;
        x_dest   = DST_NONE;
        x_fmask  = 4'b0000;
        x_p_we   = 1'b0;
        x_p_val  = reg_p;
        x_xce    = 1'b0;
        x_xba    = 1'b0;
        x_branch = 1'b0;
        x_brl    = 1'b0;
        x_jump   = 1'b0;
        case (dec_mn)
            MN_ADC: begin x_alu_op = ALU_ADC; x_dest = DST_C; x_fmask = 4'b1111; end
            MN_SBC: begin x_alu_op = ALU_SBC; x_dest = DST_C; x_fmask = 4'b1111; end
            MN_AND: begin x_alu_op = ALU_AND; x_dest = DST_C; x_fmask = 4'b1010; end
            MN_ORA: begin x_alu_op = ALU_ORA; x_dest = DST_C; x_fmask = 4'b1010; end
            MN_EOR: begin x_alu_op = ALU_EOR; x_dest = DST_C; x_fmask = 4'b1010; end
            MN_CMP: begin x_alu_op = ALU_CMP; x_fmask = 4'b1011; end
            MN_CPX: begin x_alu_op = ALU_CMP; x_a = reg_x; x_fmask = 4'b1011; end
            MN_CPY: begin x_alu_op = ALU_CMP; x_a = reg_y; x_fmask = 4'b1011; end
            MN_BIT: begin x_alu_op = ALU_BIT; x_fmask = w_is_imm ? 4'b0010 : 4'b1110; end
            MN_LDA: begin x_dest = DST_C; x_fmask = 4'b1010; end
            MN_LDX: begin x_dest = DST_X; x_fmask = 4'b1010; end
            MN_LDY: begin x_dest = DST_Y; x_fmask = 4'b1010; end
            MN_ASL: begin x_alu_op = ALU_ASL; x_dest = (dec_am == AM_ACC) ? DST_C : DST_MEM; x_fmask = 4'b1011; end
            MN_LSR: begin x_alu_op = ALU_LSR; x_dest = (dec_am == AM_ACC) ? DST_C : DST_MEM; x_fmask = 4'b1011; end
            MN_ROL: begin x_alu_op = ALU_ROL; x_dest = (dec_am == AM_ACC) ? DST_C : DST_MEM; x_fmask = 4'b1011; end
            MN_ROR: begin x_alu_op = ALU_ROR; x_dest = (dec_am == AM_ACC) ? DST_C : DST_MEM; x_fmask = 4'b1011; end
            MN_INC: begin x_alu_op = ALU_INC; x_dest = (dec_am == AM_ACC) ? DST_C : DST_MEM; x_fmask = 4'b1010; end
            MN_DEC: begin x_alu_op = ALU_DEC; x_dest = (dec_am == AM_ACC) ? DST_C : DST_MEM; x_fmask = 4'b1010; end
            MN_TSB: begin x_alu_op = ALU_TSB; x_dest = DST_MEM; x_fmask = 4'b0010; end
            MN_TRB: begin x_alu_op = ALU_TRB; x_dest = DST_MEM; x_fmask = 4'b0010; end
            MN_INX: begin x_alu_op = ALU_INC; x_b = reg_x; x_dest = DST_X; x_fmask = 4'b1010; end
            MN_INY: begin x_alu_op = ALU_INC; x_b = reg_y; x_dest = DST_Y; x_fmask = 4'b1010; end
            MN_DEX: begin x_alu_op = ALU_DEC; x_b = reg_x; x_dest = DST_X; x_fmask = 4'b1010; end
            MN_DEY: begin x_alu_op = ALU_DEC; x_b = reg_y; x_dest = DST_Y; x_fmask = 4'b1010; end
            MN_TAX: begin x_b = reg_c; x_dest = DST_X; x_fmask = 4'b1010; end
            MN_TAY: begin x_b = reg_c; x_dest = DST_Y; x_fmask = 4'b1010; end
            MN_TXA: begin x_b = reg_x; x_dest = DST_C; x_fmask = 4'b1010; end
            MN_TYA: begin x_b = reg_y; x_dest = DST_C; x_fmask = 4'b1010; end
            MN_TSX: begin x_b = reg_s; x_dest = DST_X; x_fmask = 4'b1010; end
            MN_TXS: begin x_b = reg_x; x_dest = DST_S; end
            MN_TCS: begin x_b = reg_c; x_dest = DST_S; end
            MN_TSC: begin x_b = reg_s; x_dest = DST_C; x_fmask = 4'b1010; end
            MN_TXY: begin x_b = reg_x; x_dest = DST_Y; x_fmask = 4'b1010; end
            MN_TYX: begin x_b = reg_y; x_dest = DST_X; x_fmask = 4'b1010; end
            MN_XBA: begin
                x_b     = {reg_c[7:0], reg_c[15:8]};
                x_dest  = DST_C;
                x_xba   = 1'b1;
                x_fmask = 4'b1010;                          // N/Z from the new low byte
            end
            MN_PLB: begin x_dest = DST_DBR; x_fmask = 4'b1010; end
            MN_TCD: begin x_b = reg_c; x_dest = DST_D; x_fmask = 4'b1010; end
            MN_TDC: begin x_b = reg_d; x_dest = DST_C; x_fmask = 4'b1010; end
            MN_PLD: begin x_dest = DST_D; x_fmask = 4'b1010; end
            MN_PLA: begin x_dest = DST_C; x_fmask = 4'b1010; end
            MN_PLX: begin x_dest = DST_X; x_fmask = 4'b1010; end
            MN_PLY: begin x_dest = DST_Y; x_fmask = 4'b1010; end
            MN_PLP: begin x_p_we = 1'b1; x_p_val = w_data_now[7:0] | w_pull_mask; end
            MN_CLC: begin x_p_we = 1'b1; x_p_val = reg_p & ~8'h01; end
            MN_SEC: begin x_p_we = 1'b1; x_p_val = reg_p |  8'h01; end
            MN_CLI: begin x_p_we = 1'b1; x_p_val = reg_p & ~8'h04; end
            MN_SEI: begin x_p_we = 1'b1; x_p_val = reg_p |  8'h04; end
            MN_CLD: begin x_p_we = 1'b1; x_p_val = reg_p & ~8'h08; end
            MN_SED: begin x_p_we = 1'b1; x_p_val = reg_p |  8'h08; end
            MN_CLV: begin x_p_we = 1'b1; x_p_val = reg_p & ~8'h40; end
            MN_REP: begin x_p_we = 1'b1; x_p_val = (reg_p & ~w_opr_now[7:0]) | w_pull_mask; end
            MN_SEP: begin x_p_we = 1'b1; x_p_val = reg_p | w_opr_now[7:0]; end
            MN_XCE: begin
                x_p_we  = 1'b1;
                x_xce   = 1'b1;
                x_p_val = {reg_p[7:6], reg_p[5] | reg_p[0], reg_p[4] | reg_p[0], reg_p[3:1], reg_e};
            end
            MN_BPL: x_branch = !reg_p[7];
            MN_BMI: x_branch =  reg_p[7];
            MN_BVC: x_branch = !reg_p[6];
            MN_BVS: x_branch =  reg_p[6];
            MN_BCC: x_branch = !reg_p[0];
            MN_BCS: x_branch =  reg_p[0];
            MN_BNE: x_branch = !reg_p[1];
            MN_BEQ: x_branch =  reg_p[1];
            MN_BRA: x_branch = 1'b1;
            MN_BRL: x_brl    = 1'b1;
            MN_JMP: x_jump   = 1'b1;
            MN_JML: x_jump   = 1'b1;
            default: ;
        endcase
    end : EXEC_DECODE

    assign w_fl_bits = {alu_n, alu_v, 4'b0000, alu_z, alu_c};
    assign w_fl_mask = {x_fmask[3], x_fmask[2], 4'b0000, x_fmask[1], x_fmask[0]};

    // An instruction with no write-back to memory and no PC change updates its registers in
    // the same cycle as its last operand or data byte arrives, as the 65C816 does, so the next
    // opcode fetch follows that cycle directly.
    assign w_fold_imm = (r_state == S_OPR) && w_is_imm && (w_disp == S_EXEC)
                     && ({1'b0, r_cnt} + 3'd1 == w_nopr)
                     && !x_branch && !x_brl && !x_jump && (x_dest != DST_MEM);
    assign w_fold_rd  = (r_state == S_RD) && !(w_wide && r_cnt == 2'd0) && !dec_rmw
                     && !x_branch && !x_brl && !x_jump && (x_dest != DST_MEM)
                     && (dec_mn != MN_PEI);
    assign w_tmp_now  = (r_state == S_PTR_HI) ? {i_dat, r_tmp[7:0]} : r_tmp;
    assign w_tmpb_now = (r_state == S_PTR_BK) ? i_dat : r_tmpb;
    assign w_fold_jmp = x_jump
                     && (((r_state == S_OPR) && ({1'b0, r_cnt} + 3'd1 == w_nopr) && (w_disp == S_EXEC))
                         || ((r_state == S_PTR_HI) && !w_ptr3)
                         || (r_state == S_PTR_BK));
    assign w_fold_pull = (r_state == S_PULL) && !r_hw && !(w_wide && r_cnt == 2'd0);
    assign w_exec_now = (r_state == S_EXEC) || w_fold_imm || w_fold_rd || w_fold_jmp || w_fold_pull;

    //-----------------------------------------------------------------------------------
    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic: interrupts
    //-----------------------------------------------------------------------------------
    // /ABORT is honored in every instruction cycle except the interrupt sequences themselves.
    always_comb begin : ABORT_WINDOW
        case (r_state)
            S_FETCH, S_OPR, S_EA, S_PTR_LO, S_PTR_HI, S_PTR_BK, S_EA2, S_RD, S_EXEC, S_WR,
            S_INT, S_INT2, S_RET_IO,
            S_PUSH, S_PULL, S_RET, S_MV_RD, S_MV_WR: w_abort_ok = 1'b1;
            default:                                  w_abort_ok = 1'b0;
        endcase
    end : ABORT_WINDOW

    assign w_int_seq    = r_hw || dec_trap;
    assign w_abort_take = !i_abort_n && i_ready && w_abort_ok && !(r_state == S_PUSH && w_int_seq);
    // CLI, SEI and PLP change the I flag after the interrupt sample of the next boundary.
    assign w_nmi_req    = r_nmi_pend || (r_nmi_q && !i_nmi_n);   // Latched or just-seen edge
    assign w_i_mask     = r_i_dly ? r_i_pre : reg_p[2];
    assign w_hw_take    = i_ready && (r_state == S_FETCH) && !w_abort_take
                       && (w_nmi_req || (!i_irq_n && !w_i_mask));
    assign w_preempt    = w_abort_take || w_hw_take;
    assign w_wake       = w_nmi_req || !i_irq_n;

    // Frame order is PBR, PCH, PCL, P; emulation mode omits PBR.
    assign w_step     = reg_e ? ({1'b0, r_cnt} + 3'd1) : {1'b0, r_cnt};
    assign w_p_push   = reg_e ? {reg_p[7:6], 1'b1, !r_hw, reg_p[3:0]} : reg_p;   // B=1 only for BRK/COP
    assign w_int_data = (w_step == 3'd0) ? reg_pbr
                      : (w_step == 3'd1) ? reg_pc[15:8]
                      : (w_step == 3'd2) ? reg_pc[7:0] : w_p_push;

    assign w_vk = r_hw ? r_vk : ((dec_mn == MN_COP) ? VK_COP : VK_BRK);

    always_comb begin : VECTOR_ADDRESS
        case (w_vk)
            VK_COP:   w_vec = reg_e ? 16'hFFF4 : 16'hFFE4;
            VK_BRK:   w_vec = reg_e ? 16'hFFFE : 16'hFFE6;
            VK_ABORT: w_vec = reg_e ? 16'hFFF8 : 16'hFFE8;
            VK_NMI:   w_vec = reg_e ? 16'hFFFA : 16'hFFEA;
            default:  w_vec = reg_e ? 16'hFFFE : 16'hFFEE;   // IRQ
        endcase
    end : VECTOR_ADDRESS

    // RTS/RTL pull the return address; RTI pulls P first and, in native mode, PBR last.
    assign w_ret_last    = (dec_mn == MN_RTL || (dec_mn == MN_RTI && !reg_e)) ? (r_cnt == 2'd3)
                                                                              : (r_cnt == 2'd2);
    assign w_ret_hi_save = (r_cnt == 2'd2) && (dec_mn == MN_RTL || (dec_mn == MN_RTI && !reg_e));

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic: stack and store data
    //-----------------------------------------------------------------------------------
    always_comb begin : PUSH_DATA
        if (w_int_seq) begin
            w_push_data = w_int_data;
        end
        else begin
            case (dec_mn)
                MN_PHA:  w_push_data = (w_wide && r_cnt == 2'd0) ? reg_c[15:8] : reg_c[7:0];
                MN_PHX:  w_push_data = (w_wide && r_cnt == 2'd0) ? reg_x[15:8] : reg_x[7:0];
                MN_PHY:  w_push_data = (w_wide && r_cnt == 2'd0) ? reg_y[15:8] : reg_y[7:0];
                MN_PHP:  w_push_data = reg_p;
                MN_PHD:  w_push_data = (r_cnt == 2'd0) ? reg_d[15:8] : reg_d[7:0];
                MN_PHB:  w_push_data = reg_dbr;
                MN_PHK:  w_push_data = reg_pbr;
                MN_PEA:  w_push_data = (r_cnt == 2'd0) ? r_opr[15:8] : r_opr[7:0];
                MN_PER:  w_push_data = (r_cnt == 2'd0) ? w_per_ea[15:8] : w_per_ea[7:0];
                MN_PEI:  w_push_data = (r_cnt == 2'd0) ? r_data[15:8] : r_data[7:0];
                MN_JSR:  w_push_data = (r_cnt == 2'd0) ? w_pc_m1[15:8] : w_pc_m1[7:0];
                MN_JSL:  w_push_data = (r_cnt == 2'd0) ? reg_pbr
                                     : (r_cnt == 2'd1) ? w_pc_m1[15:8] : w_pc_m1[7:0];
                default: w_push_data = 8'h00;
            endcase
        end
    end : PUSH_DATA

    always_comb begin : PUSH_LAST
        if (w_int_seq) begin
            w_push_last = (w_step == 3'd3);
        end
        else begin
            case (dec_mn)
                MN_JSR:  w_push_last = (r_cnt == 2'd1);
                MN_JSL:  w_push_last = (r_cnt == 2'd2);
                MN_PHD:  w_push_last = (r_cnt == 2'd1);
                MN_PEA, MN_PER, MN_PEI: w_push_last = (r_cnt == 2'd1);
                MN_PHA, MN_PHX, MN_PHY: w_push_last = !w_wide || (r_cnt == 2'd1);
                default: w_push_last = 1'b1;
            endcase
        end
    end : PUSH_LAST

    // 16-bit data goes low byte first, except RMW which writes the high byte first.
    always_comb begin : STORE_DATA
        case (dec_mn)
            MN_STA:  w_st_val = reg_c;
            MN_STX:  w_st_val = reg_x;
            MN_STY:  w_st_val = reg_y;
            MN_STZ:  w_st_val = 16'h0000;
            default: w_st_val = r_wr;
        endcase
    end : STORE_DATA

    // dp, dp,X, dp,Y and sr,S address bank 0; the high byte of a 16-bit datum wraps within it.
    assign w_dp_direct = (dec_am == AM_DP) || (dec_am == AM_DPX) || (dec_am == AM_DPY)
                      || (dec_am == AM_SR) || (dec_am == AM_STK_DPI);
    assign w_ea_hi     = w_dp_direct ? {r_ea[23:16], r_ea[15:0] + 16'h0001} : (r_ea + 24'd1);
    assign w_wr_hi     = w_wide && (dec_rmw ? (r_cnt == 2'd0) : (r_cnt == 2'd1));
    assign w_wr_data   = w_wr_hi ? w_st_val[15:8] : w_st_val[7:0];

    //-----------------------------------------------------------------------------------
    // Combinational logic: bus outputs
    //-----------------------------------------------------------------------------------
    always_comb begin : BUS_OUT
        o_adr     = {reg_pbr, reg_pc};
        o_dat     = 8'h00;
        o_rd_wr_n = 1'b1;
        o_vda     = 1'b0;
        o_vpa     = 1'b0;
        o_vp_n    = 1'b1;
        o_ml_n    = 1'b1;
        case (r_state)
            S_RST_LO: begin o_adr = 24'h00FFFC; o_vda = 1'b1; o_vp_n = 1'b0; end
            S_RST_HI: begin o_adr = 24'h00FFFD; o_vda = 1'b1; o_vp_n = 1'b0; end
            S_FETCH:  begin o_vda = 1'b1; o_vpa = 1'b1; end
            S_OPR:    begin o_vpa = 1'b1; end
            S_PTR_LO: begin o_adr = r_ea;         o_vda = 1'b1; end
            S_PTR_HI: begin o_adr = w_ptr_hi_adr; o_vda = 1'b1; end
            S_PTR_BK: begin o_adr = w_ptr_bk_adr; o_vda = 1'b1; end
            S_MV_RD:  begin o_adr = {r_opr[15:8], reg_x}; o_vda = 1'b1; end
            S_MV_WR:  begin
                o_adr     = {r_opr[7:0], reg_y};
                o_dat     = r_data[7:0];
                o_rd_wr_n = 1'b0;
                o_vda     = 1'b1;
            end
            S_RD: begin
                o_adr  = (r_cnt == 2'd1) ? w_ea_hi : r_ea;
                o_vda  = 1'b1;
                o_ml_n = !dec_rmw;
            end
            S_WR: begin
                o_adr     = w_wr_hi ? w_ea_hi : r_ea;
                o_dat     = w_wr_data;
                o_rd_wr_n = 1'b0;
                o_vda     = 1'b1;
                o_ml_n    = !dec_rmw;
            end
            S_EXEC: o_ml_n = !(dec_rmw && x_dest == DST_MEM);
            S_PUSH: begin
                o_adr     = {8'h00, w_stk_push_adr};
                o_dat     = w_push_data;
                o_rd_wr_n = 1'b0;
                o_vda     = 1'b1;
            end
            S_PULL, S_RET: begin o_adr = {8'h00, w_stk_pull_adr}; o_vda = 1'b1; end
            S_VEC_LO: begin o_adr = {8'h00, w_vec};          o_vda = 1'b1; o_vp_n = 1'b0; end
            S_VEC_HI: begin o_adr = {8'h00, w_vec + 16'd1};  o_vda = 1'b1; o_vp_n = 1'b0; end
            default: ;
        endcase
        o_e  = reg_e;
        o_mx = i_clk ? reg_p[4] : reg_p[5];
    end : BUS_OUT

    //-----------------------------------------------------------------------------------
    // Combinational logic: register-file write requests
    //-----------------------------------------------------------------------------------
    always_comb begin : REG_WRITE
        we_c   = 2'b00;
        we_x   = 2'b00;
        we_y   = 2'b00;
        we_s   = 2'b00;
        we_d   = 2'b00;
        we_pc  = 2'b00;
        we_dbr = 1'b0;
        we_pbr = 1'b0;
        we_p   = 1'b0;
        we_e   = 1'b0;
        c_in   = alu_y;
        x_in   = alu_y;
        y_in   = alu_y;
        s_in   = w_s_dec;
        d_in   = 16'h0000;
        pc_in  = w_pc_inc;
        dbr_in = 8'h00;
        pbr_in = 8'h00;
        p_in   = reg_p;
        e_in   = reg_e;
        if (w_abort_take) begin
            // No register of the aborted instruction changes; PC, S, and P go back to their start values.
            if (r_state != S_FETCH) begin
                we_pc = 2'b11;
                pc_in = r_ipc;
                we_s  = 2'b11;
                s_in  = r_s0;
                we_p  = 1'b1;
                p_in  = r_p0;
            end
        end
        else if (w_hw_take) begin
            // PC stays on the instruction that was about to be fetched.
        end
        else if (i_ready) begin
            case (r_state)
                S_RST_HI: begin
                    we_pc = 2'b11;
                    pc_in = {i_dat, r_tmp[7:0]};
                end
                S_FETCH, S_OPR: we_pc = 2'b11;
                S_PUSH: begin
                    we_s = 2'b11;
                    if (w_push_last && !w_int_seq && dec_mn == MN_JSR) begin
                        we_pc = 2'b11;
                        pc_in = (dec_am == AM_ABSIX) ? r_tmp : r_opr[15:0];
                    end
                    if (w_push_last && !w_int_seq && dec_mn == MN_JSL) begin
                        we_pc  = 2'b11;
                        pc_in  = r_opr[15:0];
                        we_pbr = 1'b1;
                        pbr_in = r_opr[23:16];
                    end
                    if (w_push_last && w_int_seq) begin
                        we_p   = 1'b1;
                        p_in   = (reg_p | 8'h04) & ~8'h08;   // Set I, clear D
                        we_pbr = 1'b1;
                        pbr_in = 8'h00;                      // Vectors live in bank 0
                    end
                end
                S_PULL: begin
                    we_s = 2'b11;
                    s_in = w_s_inc;
                end
                S_RET: begin
                    we_s = 2'b11;
                    s_in = w_s_inc;
                    if (r_cnt == 2'd0) begin
                        we_p = 1'b1;
                        p_in = i_dat | w_pull_mask;
                        if (p_in[4]) begin                  // X=1 zeroes the index high bytes
                            we_x = 2'b10;
                            x_in = 16'h0000;
                            we_y = 2'b10;
                            y_in = 16'h0000;
                        end
                    end
                    if (w_ret_last) begin
                        we_pc = 2'b11;
                        if (dec_mn == MN_RTS) begin
                            pc_in = {i_dat, r_tmp[7:0]} + 16'd1;
                        end
                        else if (dec_mn == MN_RTL) begin
                            pc_in  = r_tmp + 16'd1;
                            we_pbr = 1'b1;
                            pbr_in = i_dat;
                        end
                        else if (!reg_e) begin              // Native RTI: PBR is pulled last
                            pc_in  = r_tmp;
                            we_pbr = 1'b1;
                            pbr_in = i_dat;
                        end
                        else begin
                            pc_in = {i_dat, r_tmp[7:0]};
                        end
                    end
                end
                S_MV_WR: begin
                    // The instruction re-fetches until C wraps to $FFFF; each pass moves one byte.
                    we_dbr = 1'b1;
                    dbr_in = r_opr[7:0];
                    we_x   = w_idx8 ? 2'b01 : 2'b11;
                    we_y   = w_idx8 ? 2'b01 : 2'b11;
                    x_in   = (dec_mn == MN_MVN) ? reg_x + 16'd1 : reg_x - 16'd1;
                    y_in   = (dec_mn == MN_MVN) ? reg_y + 16'd1 : reg_y - 16'd1;
                    we_c   = 2'b11;
                    c_in   = reg_c - 16'd1;
                    if (reg_c != 16'h0000) begin
                        we_pc = 2'b11;
                        pc_in = reg_pc - 16'd3;
                    end
                end
                S_VEC_HI: begin
                    we_pc = 2'b11;
                    pc_in = {i_dat, r_tmp[7:0]};
                end
                default: ;
            endcase
            if (w_exec_now) begin
            case (x_dest)
                DST_C: begin
                    we_c = w_wide ? 2'b11 : 2'b01;
                    if (x_xba) begin
                        we_c = 2'b11;
                        c_in = {reg_c[7:0], reg_c[15:8]};
                    end
                end
                DST_X:   we_x = w_wide ? 2'b11 : 2'b01;
                DST_Y:   we_y = w_wide ? 2'b11 : 2'b01;
                DST_S: begin
                    we_s = 2'b11;
                    s_in = alu_y;
                end
                DST_D: begin
                    we_d = 2'b11;
                    d_in = alu_y;
                end
                DST_DBR: begin
                    we_dbr = 1'b1;
                    dbr_in = alu_y[7:0];
                end
                default: ;
            endcase
            if (x_p_we) begin
                we_p = 1'b1;
                p_in = x_p_val;
                if (x_p_val[4]) begin               // X=1 zeroes the index high bytes
                    we_x = 2'b10;
                    x_in = 16'h0000;
                    we_y = 2'b10;
                    y_in = 16'h0000;
                end
            end
            else if (x_fmask != 4'b0000) begin
                we_p = 1'b1;
                p_in = (reg_p & ~w_fl_mask) | (w_fl_bits & w_fl_mask);
            end
            if (x_xce) begin
                we_e = 1'b1;
                e_in = reg_p[0];
                if (reg_p[0]) begin                 // Entering emulation: S high byte becomes $01
                    we_s = 2'b10;
                    s_in = 16'h0100;
                end
            end
            if (x_branch) begin
                we_pc = 2'b11;
                pc_in = w_branch_target;
            end
            if (x_brl) begin
                we_pc = 2'b11;
                pc_in = reg_pc + r_opr[15:0];
            end
            if (x_jump) begin
                we_pc = 2'b11;
                pc_in = (dec_am == AM_ABS || dec_am == AM_ABSL) ? w_opr_now[15:0] : w_tmp_now;
                if (dec_mn == MN_JML) begin
                    we_pbr = 1'b1;
                    pbr_in = (dec_am == AM_ABSL) ? w_opr_now[23:16] : w_tmpb_now;
                end
            end
            end
        end
    end : REG_WRITE

    //-----------------------------------------------------------------------------------
    // Sequential logic: FSM and scratch registers
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk, negedge i_rst_n) begin : CORE_STATE
        if (!i_rst_n) begin
            r_state <= S_IDLE;
            r_cnt   <= 2'd0;
            r_opr   <= 24'h000000;
            r_ea    <= 24'h000000;
            r_tmp   <= 16'h0000;
            r_tmpb  <= 8'h00;
            r_data  <= 16'h0000;
            r_wr    <= 16'h0000;
            r_hw    <= 1'b0;
            r_vk    <= VK_IRQ;
            r_ipc   <= 16'h0000;
            r_s0    <= 16'h0000;
            r_p0    <= 8'h00;
        end
        else if (i_ready) begin
            case (r_state)
                S_IDLE:   r_state <= S_RST_LO;
                S_RST_LO: begin
                    r_tmp[7:0] <= i_dat;
                    r_state    <= S_RST_HI;
                end
                S_RST_HI: r_state <= S_FETCH;
                S_FETCH: begin
                    r_opr   <= 24'h000000;
                    r_ipc   <= reg_pc;
                    r_s0    <= reg_s;
                    r_p0    <= reg_p;
                    r_cnt   <= (dec_mn == MN_RTS || dec_mn == MN_RTL) ? 2'd1 : 2'd0;
                    r_state <= (w_nopr != 3'd0) ? S_OPR : w_disp;
                end
                S_OPR: begin
                    case (r_cnt)
                        2'd0:    r_opr[7:0]   <= i_dat;
                        2'd1:    r_opr[15:8]  <= i_dat;
                        default: r_opr[23:16] <= i_dat;
                    endcase
                    if ({1'b0, r_cnt} + 3'd1 == w_nopr) begin
                        r_cnt   <= 2'd0;
                        if (dec_br && !x_branch && !x_brl) begin
                            r_state <= S_FETCH;
                        end else if (dec_am == AM_DPI || dec_am == AM_DPIY
                                     || dec_am == AM_DPIL || dec_am == AM_DPILY) begin
                            r_ea    <= {8'h00, reg_d + {8'h00, i_dat}};
                            r_state <= (reg_d[7:0] == 8'h00) ? S_PTR_LO : S_DP_PEN;
                        end else if (dec_am == AM_DP && reg_d[7:0] == 8'h00) begin
                            r_ea    <= {8'h00, reg_d + {8'h00, i_dat}};
                            r_state <= w_is_store ? S_WR : S_RD;
                        end else if (dec_mn == MN_PEI) begin
                            r_ea    <= {8'h00, reg_d + {8'h00, i_dat}};
                            r_state <= (reg_d[7:0] == 8'h00) ? S_RD : S_DP_PEN;
                        end else if (dec_jmp && (dec_am == AM_ABSI || dec_am == AM_ABSIL)) begin
                            r_ea    <= w_ea_next;
                            r_state <= S_PTR_LO;
                        end else if (w_fold_jmp) begin
                            r_state <= S_FETCH;
                        end else if (w_abs_direct) begin
                            r_ea    <= w_ea_next;
                            r_state <= w_abs_pen ? S_EA : (w_is_store ? S_WR : S_RD);
                        end else if (w_fold_imm) begin
                            r_state <= S_FETCH;
                        end else begin
                            r_state <= w_disp;
                        end
                    end
                    else begin
                        r_cnt <= r_cnt + 2'd1;
                    end
                end
                S_EA: begin
                    r_ea    <= w_ea_next;
                    if (dec_dp && dec_am != AM_DP && reg_d[7:0] != 8'h00)
                        r_state <= S_DP_PEN;
                    else
                        r_state <= w_ea_indirect ? S_PTR_LO : (w_is_store ? S_WR : S_RD);
                end
                S_DP_PEN: begin
                    r_state <= w_ea_indirect ? S_PTR_LO : (w_is_store ? S_WR : S_RD);
                end
                S_PTR_LO: begin
                    r_tmp[7:0] <= i_dat;
                    r_state    <= S_PTR_HI;
                end
                S_PTR_HI: begin
                    r_tmp[15:8] <= i_dat;
                    if (w_ptr3)        r_state <= S_PTR_BK;
                    else if (dec_jmp)  r_state <= S_FETCH;
                    else if (dec_call) r_state <= S_PUSH;
                    else if (dec_am == AM_DPI || dec_am == AM_DPIX) begin
                        r_ea    <= {reg_dbr, i_dat, r_tmp[7:0]};
                        r_state <= w_is_store ? S_WR : S_RD;
                    end
                    else if (dec_am == AM_DPIY) begin
                        r_ea    <= {reg_dbr, i_dat, r_tmp[7:0]} + {8'h00, reg_y};
                        r_state <= w_dpiy_pen ? S_EA2 : S_RD;
                    end
                    else               r_state <= S_EA2;
                end
                S_PTR_BK: begin
                    r_tmpb  <= i_dat;
                    if (dec_jmp) begin
                        r_state <= S_FETCH;
                    end else begin
                        r_ea    <= (dec_am == AM_DPILY) ? ({i_dat, r_tmp} + {8'h00, reg_y})
                                                        : {i_dat, r_tmp};
                        r_state <= w_is_store ? S_WR : S_RD;
                    end
                end
                S_EA2: begin
                    r_ea    <= w_ea2;
                    r_state <= w_is_store ? S_WR : S_RD;
                end
                S_RD: begin
                    if (r_cnt == 2'd0) r_data      <= {8'h00, i_dat};
                    else               r_data[15:8] <= i_dat;
                    if (w_wide && r_cnt == 2'd0) begin
                        r_cnt <= 2'd1;
                    end
                    else begin
                        r_cnt   <= 2'd0;
                        r_state <= w_fold_rd ? S_FETCH : ((dec_mn == MN_PEI) ? S_PUSH : S_EXEC);
                    end
                end
                S_EXEC: begin
                    r_wr    <= alu_y;
                    if (x_branch && w_branch_page_cross && reg_e)   // Page-cross cycle: emulation mode only
                        r_state <= S_BR_PEN;
                    else
                        r_state <= (dec_mn == MN_PEI) ? S_PUSH : ((x_dest == DST_MEM) ? S_WR : S_FETCH);
                end
                S_BR_PEN: r_state <= S_FETCH;
                S_WR: begin
                    if (w_wide && r_cnt == 2'd0) begin
                        r_cnt <= 2'd1;
                    end
                    else begin
                        r_cnt   <= 2'd0;
                        r_state <= S_FETCH;
                    end
                end
                S_PUSH: begin
                    if (w_push_last) begin
                        r_cnt   <= 2'd0;
                        r_state <= w_int_seq ? S_VEC_LO : S_FETCH;
                    end
                    else begin
                        r_cnt <= r_cnt + 2'd1;
                    end
                end
                S_PULL: begin
                    if (r_cnt == 2'd0) r_data      <= {8'h00, i_dat};
                    else               r_data[15:8] <= i_dat;
                    if (w_wide && r_cnt == 2'd0) begin
                        r_cnt <= 2'd1;
                    end
                    else begin
                        r_cnt   <= 2'd0;
                        r_state <= S_FETCH;
                    end
                end
                S_RET: begin
                    if (r_cnt == 2'd1) r_tmp[7:0]  <= i_dat;
                    if (w_ret_hi_save) r_tmp[15:8] <= i_dat;
                    if (w_ret_last) begin
                        r_cnt   <= 2'd0;
                        r_state <= (dec_mn == MN_RTS) ? S_RET_IO : S_FETCH;
                    end
                    else begin
                        r_cnt <= r_cnt + 2'd1;
                    end
                end
                S_VEC_LO: begin
                    r_tmp[7:0] <= i_dat;
                    r_state    <= S_VEC_HI;
                end
                S_MV_RD: begin
                    r_data[7:0] <= i_dat;
                    r_state     <= S_MV_WR;
                end
                S_MV_WR:  r_state <= S_INT2;
                S_RET_IO: r_state <= S_FETCH;
                S_INT2:   r_state <= S_INT;
                S_INT: begin
                    if (r_hw)                        r_state <= S_PUSH;
                    else if (dec_pull)               r_state <= S_PULL;
                    else if (dec_ret)                r_state <= S_RET;
                    else if (dec_push || dec_call)   r_state <= S_PUSH;
                    else if (dec_mn == MN_XBA)       r_state <= S_EXEC;
                    else                             r_state <= S_FETCH;
                end
                S_STOP:   r_state <= S_STOP;
                S_WAIT:   if (w_wake) r_state <= S_FETCH;
                S_VEC_HI: begin
                    r_hw    <= 1'b0;
                    r_state <= S_FETCH;
                end
                default:  r_state <= S_FETCH;
            endcase
            if (w_preempt) begin                     // Start an interrupt frame instead of this cycle's step
                r_state <= S_INT;
                r_cnt   <= 2'd0;
                r_hw    <= 1'b1;
                r_vk    <= w_abort_take ? VK_ABORT : (w_nmi_req ? VK_NMI : VK_IRQ);
            end
        end
    end : CORE_STATE

    always_ff @(posedge i_clk, negedge i_rst_n) begin : I_SAMPLE
        if (!i_rst_n) begin
            r_i_pre <= 1'b1;
            r_i_dly <= 1'b0;
        end
        else if (i_ready && r_state == S_FETCH) begin
            r_i_pre <= reg_p[2];
            r_i_dly <= !w_preempt && (i_dat == 8'h58 || i_dat == 8'h78 || i_dat == 8'h28);
        end
    end : I_SAMPLE

    // /NMI is edge-triggered: a falling edge latches a request until it is taken.
    always_ff @(posedge i_clk, negedge i_rst_n) begin : NMI_EDGE
        if (!i_rst_n) begin
            r_nmi_q    <= 1'b1;
            r_nmi_pend <= 1'b0;
        end
        else begin
            r_nmi_q <= i_nmi_n;
            if (w_hw_take && w_nmi_req)    r_nmi_pend <= 1'b0;
            else if (r_nmi_q && !i_nmi_n)  r_nmi_pend <= 1'b1;
        end
    end : NMI_EDGE

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    ricoh_5a22_register_file u_register_file (
        .i_clk    (i_clk),    .i_rst_n  (i_rst_n),
        .i_we_c   (we_c),     .i_c      (c_in),
        .i_we_x   (we_x),     .i_x      (x_in),
        .i_we_y   (we_y),     .i_y      (y_in),
        .i_we_s   (we_s),     .i_s      (s_in),
        .i_we_d   (we_d),     .i_d      (d_in),
        .i_we_dbr (we_dbr),   .i_dbr    (dbr_in),
        .i_we_pbr (we_pbr),   .i_pbr    (pbr_in),
        .i_we_pc  (we_pc),    .i_pc     (pc_in),
        .i_we_p   (we_p),     .i_p      (p_in),
        .i_we_e   (we_e),     .i_e      (e_in),
        .o_c      (reg_c),    .o_x      (reg_x),
        .o_y      (reg_y),    .o_s      (reg_s),
        .o_d      (reg_d),    .o_dbr    (reg_dbr),
        .o_pbr    (reg_pbr),  .o_pc     (reg_pc),
        .o_p      (reg_p),    .o_e      (reg_e)
    );

    ricoh_5a22_instruction_register u_instruction_register (
        .i_clk      (i_clk),
        .i_rst_n    (i_rst_n),
        .i_load     (r_state == S_FETCH && i_ready && !w_preempt),
        .i_data     (i_dat),
        .o_opcode   (r_ir),
        .o_ir_valid (w_ir_valid)
    );

    ricoh_5a22_decoder u_decoder (
        .i_opcode    (w_dec_opcode),
        .i_acc8      (w_acc8),
        .i_idx8      (w_idx8),
        .o_mnemonic  (dec_mn),
        .o_addr_mode (dec_am),
        .o_width_sel (dec_wsel),
        .o_op_bytes  (dec_opb),
        .o_len       (dec_len),
        .o_mem_read  (dec_rd),
        .o_mem_write (dec_wr),
        .o_rmw       (dec_rmw),
        .o_branch    (dec_br),
        .o_jump      (dec_jmp),
        .o_call      (dec_call),
        .o_return    (dec_ret),
        .o_trap      (dec_trap),
        .o_push      (dec_push),
        .o_pull      (dec_pull),
        .o_uses_dp   (dec_dp)
    );

    ricoh_5a22_alu u_alu (
        .i_op   (x_alu_op),
        .i_a    (x_a),
        .i_b    (x_b),
        .i_c    (reg_p[0]),
        .i_d    (reg_p[3]),
        .i_wide (w_wide),
        .o_y    (alu_y),
        .o_n    (alu_n),
        .o_v    (alu_v),
        .o_z    (alu_z),
        .o_c    (alu_c)
    );

    // Fields not consumed by the core.
    assign w_unused = &{1'b0, w_ir_valid, dec_opb, dec_br, dec_dp, dec_rd};

endmodule : ricoh_5a22_core
`default_nettype wire
