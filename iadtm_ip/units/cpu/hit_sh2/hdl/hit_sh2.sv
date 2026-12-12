//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        hit_sh2.sv
//  Module:      hit_sh2
//  Description:
//      Hitachi SH-2 (SH7604) CPU: the core, its 4 KB cache and its on-chip modules
//      (DIVU, FRT, WDT, DMAC, INTC, BSC, SCI, UBC). The cache and modules arrive at
//      Saturn Gate 2; this is the Gate 1 core.
//
//      SH1 = 1 gives the SH-1 instruction set, which is the SH-2's minus DMULS.L,
//      DMULU.L, MUL.L, MAC.L, DT, BF/S, BT/S, BRAF and BSRF (each raises the illegal
//      instruction exception, or the slot-illegal one in a delay slot), with the SH-1's
//      16x16 multiplier and its multiply and MAC cycle counts. It covers the core
//      only: the SH7604 cache and modules stay as they are, and an SH7034's on-chip
//      ROM, RAM and peripherals are not part of this unit.
//
//      External bus: one cycle at a time on the req/ready handshake used across the
//      Saturn core (hold req and the address, write and byte enables until ready;
//      read data valid with ready). o_bus_burst marks the four longword reads of a
//      cache line fill. A26-A0 only: A31-A27 select the cache areas inside the CPU.
//
//      Interrupts: i_irl is the level on IRL3-IRL0 (0 = none). When the CPU takes an
//      external interrupt it raises o_iack with the level; the system answers with
//      i_ivec_ready and the vector number on i_ivec (external vector fetch).
//
//      Gate 1 core: multi-cycle, one instruction at a time. Each instruction is
//      fetched (a longword read kept in a one-entry buffer, so the second instruction
//      of a pair costs no bus cycle; any store empties it), executed in one clock,
//      then given the bus cycles it needs. This is the instruction-correctness core
//      checked against sw/tools/sh2_ref.py; the five-stage pipeline with the
//      manual's cycle counts replaces the sequencing later in Gate 1.
//
//      Register writes go through one register-file port (w_gpr_*) and the control
//      register strobes (w_sr_we, w_gbr_we, ...). An instruction that writes several
//      registers writes them in the order sh2_ref.py does, so the Saturn trace
//      monitor (ss/hvl/ss_sh2_trace_monitor.sv) can print them as they happen: within
//      one clock the order is the general register, then SR, GBR, VBR, MACH, MACL, PR.
//      Reset's loads of PC and R15 do not use the port and are not traced.
//  Date:        2026-12-12
//---------------------------------------------------------------------------------------
`default_nettype none
module hit_sh2
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter bit         MASTER = 1'b1,        // Reset as master (MD5 pin): 1 master
    parameter bit         SH1    = 1'b0         // 1: SH-1 instruction set and timing
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Fabric clock
    input  wire           i_ce,                 // CPU clock enable (one per SH-2 clock)
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // External bus                             // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_bus_req,            // Cycle request
    output logic [26:0]   o_bus_adr,            // Byte address, A26-A0
    output logic          o_bus_we,             // Write
    output logic [3:0]    o_bus_be,             // Byte enables, bit 3 = D31-D24
    output logic [31:0]   o_bus_wdat,           // Write data
    output logic          o_bus_burst,          // Part of a cache line fill
    input  wire           i_bus_ready,          // Cycle done
    input  wire  [31:0]   i_bus_rdat,           // Read data
    //------------------------------------------//---------------------------------------
    // Interrupts and pins                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [3:0]    i_irl,                // Interrupt level on IRL3-0 (0 none)
    output logic          o_iack,               // External vector fetch request
    output logic [3:0]    o_iack_lvl,           // Level being acknowledged
    input  wire           i_ivec_ready,         // Vector valid
    input  wire  [7:0]    i_ivec,               // Vector number
    input  wire           i_nmi,                // NMI pin (edge set by ICR.NMIE)
    input  wire           i_fti,                // FRT input capture pin (MINIT/SINIT)
    //------------------------------------------//---------------------------------------
    // Debug                                    // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [31:0]   o_pc,                 // Program counter of the last retired
    output logic          o_retire              // One clock per retired instruction
);
    //-----------------------------------------------------------------------------------
    // Constants
    //-----------------------------------------------------------------------------------
    localparam logic [31:0] SR_MASK   = 32'h0000_03F3;
    localparam logic [7:0]  VEC_ILL   = 8'd4;
    localparam logic [7:0]  VEC_SLOT  = 8'd6;
    localparam logic [7:0]  VEC_ADR   = 8'd9;
    localparam logic [7:0]  VEC_NMI   = 8'd11;

    typedef enum logic [3:0] {
        S_RST0,     // read the reset PC (address 0)
        S_RST1,     // read the reset SP (address 4)
        S_FETCH,    // fetch the instruction at PC (or take an interrupt)
        S_EXEC,     // execute: one clock, then a bus cycle, POST or the next fetch
        S_RD,       // data read, then the continuation in r_k
        S_WR,       // data write, then the continuation in r_k
        S_POST,     // one register write after a load (post-increment, LDC.L, RTE)
        S_MAC2,     // MAC.W/MAC.L: start the second operand read
        S_EXC0,     // exception: push SR
        S_EXC1,     // exception: push PC
        S_EXC2,     // exception: R15 -= 8 (and SR.I for an interrupt)
        S_EXC3,     // exception: read the vector
        S_IACK,     // external interrupt: vector fetch from the system
        S_SLEEP,    // SLEEP: wait for an interrupt
        S_MACH1     // SH-1 MAC.W, S = 1, overflow: MACH bit 0 (after MACL)
    } state_t;

    typedef enum logic [3:0] {
        K_LD,       // load into a general register
        K_LDC,      // LDC.L/LDS.L: load into a control register, then POST Rm += 4
        K_ST,       // store, then an optional general register write (pre-decrement)
        K_TAS,      // TAS.B: read, set T, write with bit 7 set
        K_RMW,      // AND.B/OR.B/XOR.B #imm,@(R0,GBR): read, write
        K_TSTB,     // TST.B #imm,@(R0,GBR): read, set T
        K_MAC1,     // MAC: first operand, Rn += size
        K_MAC2,     // MAC: second operand, Rm += size, MACH/MACL
        K_RTE1,     // RTE: the PC from @R15
        K_RTE2      // RTE: the SR from @(R15+4), then POST R15 += 8
    } cont_t;

    //-----------------------------------------------------------------------------------
    // Architectural state
    //-----------------------------------------------------------------------------------
    logic [31:0]  r_gpr [16];
    logic [31:0]  r_sr, r_gbr, r_vbr, r_mach, r_macl, r_pr, r_pc;

    //-----------------------------------------------------------------------------------
    // Sequencer state (r_*) and its next values (n_*)
    //-----------------------------------------------------------------------------------
    state_t       r_state,    n_state;
    logic [15:0]  r_ir,       n_ir;         // instruction being executed
    logic [31:0]  r_fbuf,     n_fbuf;       // fetch buffer: one longword
    logic [29:0]  r_ftag,     n_ftag;       // its address, PC[31:2]
    logic         r_fval,     n_fval;
    logic         r_slot,     n_slot;       // the instruction at PC is a delay slot
    logic [31:0]  r_stgt,     n_stgt;       // its branch's target
    logic [31:0]  r_madr,     n_madr;       // data access address
    logic [1:0]   r_msz,      n_msz;        // data access size: 0 byte, 1 word, 2 long
    logic [31:0]  r_mwd,      n_mwd;        // data to write
    cont_t        r_k,        n_k;          // what to do with the access
    logic [3:0]   r_kreg,     n_kreg;       // the general register a load writes
    logic [2:0]   r_kctl,     n_kctl;       // the control register LDC.L/LDS.L writes
    logic         r_pst,      n_pst;        // a register write follows the access
    logic [3:0]   r_pidx,     n_pidx;       // that register
    logic [31:0]  r_pval,     n_pval;       // and its value
    logic         r_pbr,      n_pbr;        // the instruction is a delayed branch (RTE)
    logic [31:0]  r_ptgt,     n_ptgt;       // its target
    logic [31:0]  r_maca,     n_maca;       // MAC first operand
    logic [7:0]   r_xvec,     n_xvec;       // exception vector
    logic [31:0]  r_xpc,      n_xpc;        // PC pushed
    logic         r_xint,     n_xint;       // it is an interrupt: set SR.I
    logic [3:0]   r_xlvl,     n_xlvl;       // the interrupt level
    logic         r_xnmi,     n_xnmi;       // it is the NMI
    logic         r_iblk,     n_iblk;       // the last instruction blocks interrupts
    logic         r_nmip,     n_nmip;       // NMI pending
    logic         r_nmiq;                   // NMI pin, last clock
    logic         r_mflt,     n_mflt;       // the access in S_RD/S_WR is misaligned
    logic         r_aerr,     n_aerr;       // an address error is pending
    logic         r_onc,      n_onc;        // the access is to an on-chip register
    logic         r_nmie;                   // ICR.NMIE: 1 = NMI on the rising edge
    logic         r_vecmd;                  // ICR.VECMD: 1 = IRL vector from outside

    //-----------------------------------------------------------------------------------
    // Write ports (read by the trace monitor)
    //-----------------------------------------------------------------------------------
    logic         w_adv;                    // the state advances this clock
    logic         w_gpr_we;
    logic [3:0]   w_gpr_wi;
    logic [31:0]  w_gpr_wd;
    logic         w_sr_we, w_gbr_we, w_vbr_we, w_mach_we, w_macl_we, w_pr_we;
    logic [31:0]  w_sr_wd, w_gbr_wd, w_vbr_wd, w_mach_wd, w_macl_wd, w_pr_wd;
    logic         w_tr_i;                   // an instruction executes (or faults)
    logic         w_tr_ifault;              // its fetch faulted (odd PC)
    logic         w_tr_x;                   // an exception is taken (SR pushed)
    logic         w_tr_s;                   // a store completes
    logic         w_fin;                    // an instruction retires
    logic         w_sleeping;               // in SLEEP
    // Timing (read by the trace bench's +TIMING records): an instruction's EX ends
    wire          w_tm_ex = w_adv && w_tr_i;
    wire  [31:0]  w_tm_pc = r_pc;

    //-----------------------------------------------------------------------------------
    // Trace ports (read by ss/hvl/ss_sh2_trace_monitor.sv), each an event in the clock
    // it is high. Register writes are reported by pipeline stage: within a clock the
    // monitor prints the MA stage's (GPR 1, control, GPR 2), then EX's (GPR, control).
    // This sequencer keeps sh2_ref.py's order on its own, so all its writes are EX's.
    //-----------------------------------------------------------------------------------
    wire          w_tri       = w_adv && w_tr_i;
    wire          w_tri_fault = w_tr_ifault;
    wire  [31:0]  w_tri_pc    = r_pc;
    wire  [15:0]  w_tri_ir    = r_ir;
    wire  [31:0]  w_trm_pc    = r_pc;
    wire          w_trm_g1_we = 1'b0;
    wire  [3:0]   w_trm_g1_wi = 4'd0;
    wire  [31:0]  w_trm_g1_wd = 32'd0;
    wire  [5:0]   w_trm_ctl_we = 6'd0;
    /* verilator lint_off UNUSEDSIGNAL */  // the control-write arrays are read by the bench
    wire  [31:0]  w_trm_ctl_wd [6];
    /* verilator lint_on UNUSEDSIGNAL */
    wire          w_trm_lh    = 1'b0;
    wire          w_trm_g2_we = 1'b0;
    wire  [3:0]   w_trm_g2_wi = 4'd0;
    wire  [31:0]  w_trm_g2_wd = 32'd0;
    wire  [31:0]  w_tre_pc    = r_pc;
    wire          w_tre_g_we  = w_adv && w_gpr_we;
    wire  [3:0]   w_tre_g_wi  = w_gpr_wi;
    wire  [31:0]  w_tre_g_wd  = w_gpr_wd;
    wire  [5:0]   w_tre_ctl_we = {6{w_adv}} & {w_sr_we, w_gbr_we, w_vbr_we,
                                               w_mach_we, w_macl_we, w_pr_we};
    /* verilator lint_off UNUSEDSIGNAL */
    wire  [31:0]  w_tre_ctl_wd [6];
    /* verilator lint_on UNUSEDSIGNAL */
    wire          w_trs       = w_adv && w_tr_s && i_bus_ready;
    wire  [31:0]  w_trs_pc    = r_pc;
    wire          w_trx       = w_adv && w_tr_x;
    assign w_trm_ctl_wd = '{default: 32'd0};
    assign w_tre_ctl_wd = '{w_pr_wd, w_macl_wd, w_mach_wd, w_vbr_wd, w_gbr_wd, w_sr_wd};

    //-----------------------------------------------------------------------------------
    // Decode fields and operands
    //-----------------------------------------------------------------------------------
    wire  [3:0]   f_n    = r_ir[11:8];
    wire  [3:0]   f_m    = r_ir[7:4];
    wire  [31:0]  v_rn   = r_gpr[f_n];
    wire  [31:0]  v_rm   = r_gpr[f_m];
    wire  [31:0]  v_r0   = r_gpr[0];
    wire  [31:0]  v_r15  = r_gpr[15];
    wire  [31:0]  v_imm8 = {24'h0, r_ir[7:0]};
    wire  [31:0]  v_sim8 = {{24{r_ir[7]}}, r_ir[7:0]};
    wire  [31:0]  v_pc2  = r_pc + 32'd2;
    wire  [31:0]  v_pc4  = r_pc + 32'd4;
    // PC-relative base: the instruction + 4, or in a delay slot the target + 2 (PM 6.33)
    wire  [31:0]  v_prel = r_slot ? (r_stgt + 32'd2) : v_pc4;
    wire  [31:0]  v_pcl  = {v_prel[31:2], 2'b00};
    wire  [31:0]  v_bt8  = v_pc4 + {{23{r_ir[7]}}, r_ir[7:0], 1'b0};
    wire  [31:0]  v_bt12 = v_pc4 + {{19{r_ir[11]}}, r_ir[11:0], 1'b0};
    wire          v_t    = r_sr[0];
    wire  [31:0]  v_add  = v_rn + v_rm;
    wire  [31:0]  v_sub  = v_rn - v_rm;
    wire  [31:0]  v_xor  = v_rn ^ v_rm;
    wire  [32:0]  v_addc = {1'b0, v_rn} + {1'b0, v_rm} + {32'h0, v_t};
    wire  [32:0]  v_subc = {1'b0, v_rn} - {1'b0, v_rm} - {32'h0, v_t};
    wire  [32:0]  v_negc = 33'h0 - {1'b0, v_rm} - {32'h0, v_t};

    //-----------------------------------------------------------------------------------
    // Bus read data, aligned and extended
    //-----------------------------------------------------------------------------------
    logic [31:0]  w_rd_u;                   // zero-extended
    logic [31:0]  w_rd_s;                   // sign-extended
    // A misaligned access does not reach the bus and reads 0 (sh2_ref.py VERIFY C:
    // the data is undefined in HM 4.3.2)
    // On-chip registers (H'FFFFFE00 up) answer inside the CPU. Gate 1 has ICR only
    // (H'FFFFFEE0: NMIL = the NMI pin, NMIE, VECMD); the other modules, and the rest
    // of the INTC, read 0 and ignore writes until Gate 2.
    wire  [15:0]  w_icr  = {i_nmi, 6'h0, r_nmie, 7'h0, r_vecmd};
    wire  [31:0]  w_onc_rdat = (r_madr[31:2] == 30'h3FFF_FFB8) ? {w_icr, 16'h0} : 32'h0;
    wire  [31:0]  w_rdat = r_mflt ? 32'h0 : r_onc ? w_onc_rdat : i_bus_rdat;
    always_comb begin
        unique case (r_msz)
            2'd0: begin
                unique case (r_madr[1:0])
                    2'd0: w_rd_u = {24'h0, w_rdat[31:24]};
                    2'd1: w_rd_u = {24'h0, w_rdat[23:16]};
                    2'd2: w_rd_u = {24'h0, w_rdat[15:8]};
                    default: w_rd_u = {24'h0, w_rdat[7:0]};
                endcase
                w_rd_s = {{24{w_rd_u[7]}}, w_rd_u[7:0]};
            end
            2'd1: begin
                w_rd_u = r_madr[1] ? {16'h0, w_rdat[15:0]} : {16'h0, w_rdat[31:16]};
                w_rd_s = {{16{w_rd_u[15]}}, w_rd_u[15:0]};
            end
            default: begin
                w_rd_u = w_rdat;
                w_rd_s = w_rdat;
            end
        endcase
    end

    //-----------------------------------------------------------------------------------
    // Multiplier: one signed 33 x 33, shared by MUL/MULS/MULU/DMULS/DMULU and MAC
    //-----------------------------------------------------------------------------------
    logic signed [32:0] w_mul_a, w_mul_b;
    wire  signed [65:0] w_mul_p = w_mul_a * w_mul_b;
    wire         [63:0] w_prod  = w_mul_p[63:0];

    always_comb begin
        if (r_state == S_RD) begin                              // MAC: both operands signed
            w_mul_a = {r_maca[31], r_maca};
            w_mul_b = {w_rd_s[31], w_rd_s};
        end else begin
            unique casez (r_ir[3:0])
                4'b1111: begin                                  // MULS.W (0010....1111)
                    w_mul_a = {{17{v_rn[15]}}, v_rn[15:0]};
                    w_mul_b = {{17{v_rm[15]}}, v_rm[15:0]};
                end
                4'b1110: begin                                  // MULU.W
                    w_mul_a = {17'h0, v_rn[15:0]};
                    w_mul_b = {17'h0, v_rm[15:0]};
                end
                4'b0101: begin                                  // DMULU.L
                    w_mul_a = {1'b0, v_rn};
                    w_mul_b = {1'b0, v_rm};
                end
                default: begin                                  // DMULS.L, MUL.L
                    w_mul_a = {v_rn[31], v_rn};
                    w_mul_b = {v_rm[31], v_rm};
                end
            endcase
        end
    end

    // MAC accumulate (second operand cycle)
    // PM 6.28-6.31. MAC.W, S = 1: MACL saturates to 32 bits and MACH is not written
    // (the SH-1 sets MACH bit 0 on overflow, in S_MACH1). MAC.L, S = 1: the low 48 bits
    // of MAC as a signed value plus the product, saturated to 48 bits. The SH-1's MACH
    // keeps 10 bits (sh1_mach).
    logic [31:0]  w_mac_h, w_mac_l;
    logic         w_mac_hwe;
    logic         w_mac_ovf;                // MAC.W, S = 1 saturated
    always_comb begin
        logic signed [65:0] acc, sum;
        logic signed [32:0] s32;
        s32       = '0;
        acc       = (r_msz == 2'd2 && r_sr[1]) ? {{18{r_mach[15]}}, r_mach[15:0], r_macl}
                                               : {{2{r_mach[31]}}, r_mach, r_macl};
        sum       = acc + {{2{w_prod[63]}}, w_prod};
        w_mac_hwe = 1'b1;
        w_mac_ovf = 1'b0;
        w_mac_h   = sum[63:32];
        w_mac_l   = sum[31:0];
        if (r_msz == 2'd1) begin                                // MAC.W
            if (r_sr[1]) begin                                  // S: 32-bit saturation
                s32       = {r_macl[31], r_macl} + w_prod[32:0];
                w_mac_hwe = 1'b0;
                w_mac_h   = r_mach;
                w_mac_ovf = (s32[32] != s32[31]);
                if (w_mac_ovf)
                    w_mac_l = s32[32] ? 32'h8000_0000 : 32'h7FFF_FFFF;
                else
                    w_mac_l = s32[31:0];
            end else begin
                w_mac_h   = sh1_mach(sum[63:32]);
            end
        end else if (r_sr[1]) begin                             // MAC.L, S: 48 bits
            if (sum < -(66'sd1 <<< 47)) begin
                w_mac_h = 32'hFFFF_8000;
                w_mac_l = 32'h0000_0000;
            end else if (sum > ((66'sd1 <<< 47) - 66'sd1)) begin
                w_mac_h = 32'h0000_7FFF;
                w_mac_l = 32'hFFFF_FFFF;
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // DIV1
    //-----------------------------------------------------------------------------------
    logic [31:0]  w_div_rn;
    logic         w_div_q;
    always_comb begin
        logic [31:0] sh;
        logic        tmp1;
        sh = {v_rn[30:0], v_t};
        if (r_sr[8] == r_sr[9]) begin
            w_div_rn = sh - v_rm;
            tmp1     = w_div_rn > sh;
        end else begin
            w_div_rn = sh + v_rm;
            tmp1     = w_div_rn < sh;
        end
        w_div_q = v_rn[31] ^ tmp1 ^ r_sr[9];
    end

    //-----------------------------------------------------------------------------------
    // Interrupt request
    //-----------------------------------------------------------------------------------
    wire          w_irq    = r_nmip || (i_irl > r_sr[7:4]);
    wire          w_int_ok = !r_slot && !r_iblk;

    //-----------------------------------------------------------------------------------
    // Sequencer
    //-----------------------------------------------------------------------------------
    // Flags set by the state's actions, then acted on in one place
    logic         a_mem, a_mwe, a_fin, a_dly, a_exc, a_ill, a_br, a_sleep, a_xint, a_xnmi;
    logic [31:0]  a_madr, a_mwd, a_next, a_tgt, a_xpc;
    logic [1:0]   a_msz;
    logic [7:0]   a_xvec;
    logic [3:0]   a_xlvl;

    always_comb begin
        // Defaults: hold
        n_state = r_state;  n_ir   = r_ir;    n_fbuf = r_fbuf;  n_ftag = r_ftag;
        n_fval  = r_fval;   n_slot = r_slot;  n_stgt = r_stgt;
        n_madr  = r_madr;   n_msz  = r_msz;   n_mwd  = r_mwd;   n_k    = r_k;
        n_kreg  = r_kreg;   n_kctl = r_kctl;  n_pst  = r_pst;   n_pidx = r_pidx;
        n_pval  = r_pval;   n_pbr  = r_pbr;   n_ptgt = r_ptgt;  n_maca = r_maca;
        n_xvec  = r_xvec;   n_xpc  = r_xpc;   n_xint = r_xint;  n_xlvl = r_xlvl;
        n_xnmi  = r_xnmi;
        n_iblk  = r_iblk;   n_nmip = r_nmip || (r_nmie ? (!r_nmiq && i_nmi) : (r_nmiq && !i_nmi));
        n_mflt  = r_mflt;   n_aerr = r_aerr;   n_onc  = r_onc;

        w_gpr_we = 1'b0; w_gpr_wi = '0; w_gpr_wd = '0;
        w_sr_we  = 1'b0; w_sr_wd  = r_sr;
        w_gbr_we = 1'b0; w_gbr_wd = '0;
        w_vbr_we = 1'b0; w_vbr_wd = '0;
        w_mach_we = 1'b0; w_mach_wd = '0;
        w_macl_we = 1'b0; w_macl_wd = '0;
        w_pr_we  = 1'b0; w_pr_wd  = '0;
        w_tr_i = 1'b0; w_tr_ifault = 1'b0; w_tr_x = 1'b0; w_tr_s = 1'b0; w_fin = 1'b0;

        a_mem = 1'b0; a_mwe = 1'b0; a_madr = '0; a_msz = 2'd2; a_mwd = '0;
        a_fin = 1'b0; a_dly = 1'b0; a_next = v_pc2; a_tgt = '0; a_sleep = 1'b0;
        a_exc = 1'b0; a_xvec = '0; a_xpc = '0; a_xint = 1'b0; a_xlvl = '0; a_xnmi = 1'b0;
        a_ill = 1'b1; a_br = 1'b0;

        o_bus_req = 1'b0; o_bus_we = 1'b0; o_bus_adr = '0; o_bus_be = 4'hF;
        o_bus_wdat = '0;
        o_iack = 1'b0; o_iack_lvl = r_xlvl;
        w_adv = i_ce;

        unique case (r_state)
            //---------------------------------------------------------------------------
            S_RST0, S_RST1: begin
                o_bus_req = i_rst_n;                    // nothing while reset is held
                o_bus_adr = (r_state == S_RST0) ? 27'h0 : 27'h4;
                w_adv     = i_bus_ready;
                n_state   = (r_state == S_RST0) ? S_RST1 : S_FETCH;
            end
            //---------------------------------------------------------------------------
            S_FETCH: begin
                if (w_irq && w_int_ok) begin
                    if (r_nmip) begin
                        n_nmip = 1'b0;
                        a_exc = 1'b1; a_xvec = VEC_NMI; a_xpc = r_pc;
                        a_xint = 1'b1; a_xlvl = 4'd15; a_xnmi = 1'b1;
                    end else if (!r_vecmd) begin                // auto vector (HM table 5.3)
                        a_exc = 1; a_xvec = 8'd64 + {5'h0, i_irl[3:1]}; a_xpc = r_pc;
                        a_xint = 1'b1; a_xlvl = i_irl;
                    end else begin                              // external vector fetch
                        n_xlvl  = i_irl;
                        n_xpc   = r_pc;
                        n_state = S_IACK;
                    end
                end else if (r_pc[0] || r_pc[31:9] == 23'h7F_FFFF) begin  // odd, on-chip
                    w_tr_i = 1'b1; w_tr_ifault = 1'b1;
                    a_exc = 1'b1; a_xvec = VEC_ADR; a_xpc = r_pc;
                end else if (r_fval && r_ftag == r_pc[31:2]) begin
                    n_ir    = r_pc[1] ? r_fbuf[15:0] : r_fbuf[31:16];
                    n_state = S_EXEC;
                end else begin
                    o_bus_req = 1'b1;
                    o_bus_adr = {r_pc[26:2], 2'b00};
                    w_adv     = i_bus_ready;
                    n_fbuf    = i_bus_rdat;
                    n_ftag    = r_pc[31:2];
                    n_fval    = 1'b1;
                    n_ir      = r_pc[1] ? i_bus_rdat[15:0] : i_bus_rdat[31:16];
                    n_state   = S_EXEC;
                end
            end
            //---------------------------------------------------------------------------
            S_IACK: begin
                o_iack = 1'b1;
                w_adv  = i_ivec_ready;
                a_exc = 1'b1; a_xvec = i_ivec; a_xpc = r_xpc;
                a_xint = 1'b1; a_xlvl = r_xlvl;
            end
            //---------------------------------------------------------------------------
            S_SLEEP: begin
                if (w_irq) begin
                    if (r_nmip) begin
                        n_nmip = 1'b0;
                        a_exc = 1'b1; a_xvec = VEC_NMI; a_xpc = r_pc;
                        a_xint = 1'b1; a_xlvl = 4'd15; a_xnmi = 1'b1;
                    end else if (!r_vecmd) begin                // auto vector (HM table 5.3)
                        a_exc = 1; a_xvec = 8'd64 + {5'h0, i_irl[3:1]}; a_xpc = r_pc;
                        a_xint = 1'b1; a_xlvl = i_irl;
                    end else begin                              // external vector fetch
                        n_xlvl  = i_irl;
                        n_xpc   = r_pc;
                        n_state = S_IACK;
                    end
                end
            end
            //---------------------------------------------------------------------------
            S_EXEC: begin
                w_tr_i = 1'b1;
                n_iblk = 1'b0;
                n_pst  = 1'b0;
                n_pbr  = 1'b0;
                priority casez (r_ir)      // MOV Rm,Rn and MOVA before their groups
                    //------------------------------------------------------- data transfer
                    16'b0110_????_????_0011: begin a_ill = 0; a_fin = 1;          // MOV Rm,Rn
                        w_gpr_we = 1; w_gpr_wi = f_n; w_gpr_wd = v_rm; end
                    16'b1110_????_????_????: begin a_ill = 0; a_fin = 1;          // MOV #imm,Rn
                        w_gpr_we = 1; w_gpr_wi = f_n; w_gpr_wd = v_sim8; end
                    16'b1001_????_????_????: begin a_ill = 0; a_mem = 1;          // MOV.W @(d,PC),Rn
                        a_madr = v_prel + {23'h0, r_ir[7:0], 1'b0}; a_msz = 1;
                        n_k = K_LD; n_kreg = f_n; end
                    16'b1101_????_????_????: begin a_ill = 0; a_mem = 1;          // MOV.L @(d,PC),Rn
                        a_madr = v_pcl + {22'h0, r_ir[7:0], 2'b00}; a_msz = 2;
                        n_k = K_LD; n_kreg = f_n; end
                    16'b1100_0111_????_????: begin a_ill = 0; a_fin = 1;          // MOVA
                        w_gpr_we = 1; w_gpr_wi = 0;
                        w_gpr_wd = v_pcl + {22'h0, r_ir[7:0], 2'b00}; end
                    16'b0110_????_????_00??: begin a_ill = 0; a_mem = 1;          // MOV.x @Rm,Rn
                        a_madr = v_rm; a_msz = r_ir[1:0];
                        n_k = K_LD; n_kreg = f_n; end
                    16'b0010_????_????_00??: begin                               // MOV.x Rm,@Rn
                        if (r_ir[1:0] != 2'b11) begin a_ill = 0; a_mem = 1; a_mwe = 1;
                            a_madr = v_rn; a_msz = r_ir[1:0]; a_mwd = v_rm;
                            n_k = K_ST;
                        end
                    end
                    16'b0010_????_????_01??: begin                               // MOV.x Rm,@-Rn
                        if (r_ir[1:0] != 2'b11) begin a_ill = 0; a_mem = 1; a_mwe = 1;
                            a_madr = v_rn - sz_bytes(r_ir[1:0]); a_msz = r_ir[1:0];
                            a_mwd = v_rm; n_k = K_ST;
                            n_pst = 1; n_pidx = f_n; n_pval = v_rn - sz_bytes(r_ir[1:0]);
                        end else begin a_ill = 0; a_fin = 1;                     // DIV0S
                            w_sr_we = 1;
                            w_sr_wd = {r_sr[31:10], v_rm[31], v_rn[31], r_sr[7:1],
                                       v_rm[31] ^ v_rn[31]};
                        end
                    end
                    16'b0110_????_????_01??: begin                               // MOV.x @Rm+,Rn / NOT
                        if (r_ir[1:0] != 2'b11) begin a_ill = 0; a_mem = 1;
                            a_madr = v_rm; a_msz = r_ir[1:0];
                            n_k = K_LD; n_kreg = f_n;
                            n_pst = (f_n != f_m); n_pidx = f_m;
                            n_pval = v_rm + sz_bytes(r_ir[1:0]);
                        end else begin a_ill = 0; a_fin = 1;                     // NOT
                            w_gpr_we = 1; w_gpr_wi = f_n; w_gpr_wd = ~v_rm;
                        end
                    end
                    16'b0001_????_????_????: begin a_ill = 0; a_mem = 1; a_mwe = 1; // MOV.L Rm,@(d,Rn)
                        a_madr = v_rn + {26'h0, r_ir[3:0], 2'b00}; a_mwd = v_rm;
                        n_k = K_ST; end
                    16'b1000_0000_????_????: begin a_ill = 0; a_mem = 1; a_mwe = 1; // MOV.B R0,@(d,Rn)
                        a_madr = v_rm + {28'h0, r_ir[3:0]}; a_msz = 0; a_mwd = v_r0;
                        n_k = K_ST; end
                    16'b1000_0001_????_????: begin a_ill = 0; a_mem = 1; a_mwe = 1; // MOV.W R0,@(d,Rn)
                        a_madr = v_rm + {27'h0, r_ir[3:0], 1'b0}; a_msz = 1; a_mwd = v_r0;
                        n_k = K_ST; end
                    16'b0101_????_????_????: begin a_ill = 0; a_mem = 1;          // MOV.L @(d,Rm),Rn
                        a_madr = v_rm + {26'h0, r_ir[3:0], 2'b00};
                        n_k = K_LD; n_kreg = f_n; end
                    16'b1000_0100_????_????: begin a_ill = 0; a_mem = 1;          // MOV.B @(d,Rm),R0
                        a_madr = v_rm + {28'h0, r_ir[3:0]}; a_msz = 0;
                        n_k = K_LD; n_kreg = 0; end
                    16'b1000_0101_????_????: begin a_ill = 0; a_mem = 1;          // MOV.W @(d,Rm),R0
                        a_madr = v_rm + {27'h0, r_ir[3:0], 1'b0}; a_msz = 1;
                        n_k = K_LD; n_kreg = 0; end
                    16'b0000_????_????_01??: begin                               // MOV.x Rm,@(R0,Rn) / MUL.L
                        if (r_ir[1:0] != 2'b11) begin a_ill = 0; a_mem = 1; a_mwe = 1;
                            a_madr = v_rn + v_r0; a_msz = r_ir[1:0]; a_mwd = v_rm;
                            n_k = K_ST;
                        end else if (!SH1) begin a_ill = 0; a_fin = 1;           // MUL.L
                            w_macl_we = 1; w_macl_wd = w_prod[31:0];
                        end
                    end
                    16'b0000_????_????_11??: begin                               // MOV.x @(R0,Rm),Rn / MAC.L
                        if (r_ir[1:0] != 2'b11) begin a_ill = 0; a_mem = 1;
                            a_madr = v_rm + v_r0; a_msz = r_ir[1:0];
                            n_k = K_LD; n_kreg = f_n;
                        end else if (!SH1) begin a_ill = 0; a_mem = 1;          // MAC.L
                            a_madr = v_rn; a_msz = 2; n_k = K_MAC1;
                        end
                    end
                    16'b1100_00??_????_????: begin                               // MOV.x R0,@(d,GBR)
                        if (r_ir[9:8] != 2'b11) begin a_ill = 0; a_mem = 1; a_mwe = 1;
                            a_msz = r_ir[9:8]; a_mwd = v_r0; n_k = K_ST;
                            a_madr = r_gbr + (v_imm8 << r_ir[9:8]);
                        end else begin a_ill = 0; a_br = 1;                      // TRAPA
                            a_exc = 1; a_xvec = r_ir[7:0]; a_xpc = v_pc2;
                        end
                    end
                    16'b1100_01??_????_????: begin                               // MOV.x @(d,GBR),R0
                        if (r_ir[9:8] != 2'b11) begin a_ill = 0; a_mem = 1;
                            a_msz = r_ir[9:8]; n_k = K_LD; n_kreg = 0;
                            a_madr = r_gbr + (v_imm8 << r_ir[9:8]);
                        end
                        // 11000111: MOVA, above
                    end
                    16'b0000_????_0010_1001: begin a_ill = 0; a_fin = 1;          // MOVT
                        w_gpr_we = 1; w_gpr_wi = f_n; w_gpr_wd = {31'h0, v_t}; end
                    16'b0110_????_????_1000: begin a_ill = 0; a_fin = 1;          // SWAP.B
                        w_gpr_we = 1; w_gpr_wi = f_n;
                        w_gpr_wd = {v_rm[31:16], v_rm[7:0], v_rm[15:8]}; end
                    16'b0110_????_????_1001: begin a_ill = 0; a_fin = 1;          // SWAP.W
                        w_gpr_we = 1; w_gpr_wi = f_n;
                        w_gpr_wd = {v_rm[15:0], v_rm[31:16]}; end
                    16'b0010_????_????_1101: begin a_ill = 0; a_fin = 1;          // XTRCT
                        w_gpr_we = 1; w_gpr_wi = f_n;
                        w_gpr_wd = {v_rm[15:0], v_rn[31:16]}; end
                    //---------------------------------------------------------- arithmetic
                    16'b0011_????_????_1100: begin a_ill = 0; a_fin = 1;          // ADD
                        w_gpr_we = 1; w_gpr_wi = f_n; w_gpr_wd = v_add; end
                    16'b0111_????_????_????: begin a_ill = 0; a_fin = 1;          // ADD #imm
                        w_gpr_we = 1; w_gpr_wi = f_n; w_gpr_wd = v_rn + v_sim8; end
                    16'b0011_????_????_1110: begin a_ill = 0; a_fin = 1;          // ADDC
                        w_gpr_we = 1; w_gpr_wi = f_n; w_gpr_wd = v_addc[31:0];
                        w_sr_we = 1; w_sr_wd = {r_sr[31:1], v_addc[32]}; end
                    16'b0011_????_????_1111: begin a_ill = 0; a_fin = 1;          // ADDV
                        w_gpr_we = 1; w_gpr_wi = f_n; w_gpr_wd = v_add;
                        w_sr_we = 1;
                        w_sr_wd = {r_sr[31:1], (v_rn[31] == v_rm[31]) && (v_add[31] != v_rn[31])}; end
                    16'b0011_????_????_1000: begin a_ill = 0; a_fin = 1;          // SUB
                        w_gpr_we = 1; w_gpr_wi = f_n; w_gpr_wd = v_sub; end
                    16'b0011_????_????_1010: begin a_ill = 0; a_fin = 1;          // SUBC
                        w_gpr_we = 1; w_gpr_wi = f_n; w_gpr_wd = v_subc[31:0];
                        w_sr_we = 1; w_sr_wd = {r_sr[31:1], v_subc[32]}; end
                    16'b0011_????_????_1011: begin a_ill = 0; a_fin = 1;          // SUBV
                        w_gpr_we = 1; w_gpr_wi = f_n; w_gpr_wd = v_sub;
                        w_sr_we = 1;
                        w_sr_wd = {r_sr[31:1], (v_rn[31] != v_rm[31]) && (v_sub[31] != v_rn[31])}; end
                    16'b0110_????_????_1011: begin a_ill = 0; a_fin = 1;          // NEG
                        w_gpr_we = 1; w_gpr_wi = f_n; w_gpr_wd = 32'h0 - v_rm; end
                    16'b0110_????_????_1010: begin a_ill = 0; a_fin = 1;          // NEGC
                        w_gpr_we = 1; w_gpr_wi = f_n; w_gpr_wd = v_negc[31:0];
                        w_sr_we = 1; w_sr_wd = {r_sr[31:1], v_negc[32]}; end
                    16'b0011_????_????_0000: begin a_ill = 0; a_fin = 1;          // CMP/EQ
                        w_sr_we = 1; w_sr_wd = {r_sr[31:1], v_rn == v_rm}; end
                    16'b0011_????_????_0010: begin a_ill = 0; a_fin = 1;          // CMP/HS
                        w_sr_we = 1; w_sr_wd = {r_sr[31:1], v_rn >= v_rm}; end
                    16'b0011_????_????_0011: begin a_ill = 0; a_fin = 1;          // CMP/GE
                        w_sr_we = 1; w_sr_wd = {r_sr[31:1], $signed(v_rn) >= $signed(v_rm)}; end
                    16'b0011_????_????_0110: begin a_ill = 0; a_fin = 1;          // CMP/HI
                        w_sr_we = 1; w_sr_wd = {r_sr[31:1], v_rn > v_rm}; end
                    16'b0011_????_????_0111: begin a_ill = 0; a_fin = 1;          // CMP/GT
                        w_sr_we = 1; w_sr_wd = {r_sr[31:1], $signed(v_rn) > $signed(v_rm)}; end
                    16'b0100_????_0001_0101: begin a_ill = 0; a_fin = 1;          // CMP/PL
                        w_sr_we = 1; w_sr_wd = {r_sr[31:1], $signed(v_rn) > 0}; end
                    16'b0100_????_0001_0001: begin a_ill = 0; a_fin = 1;          // CMP/PZ
                        w_sr_we = 1; w_sr_wd = {r_sr[31:1], !v_rn[31]}; end
                    16'b0010_????_????_1100: begin a_ill = 0; a_fin = 1;          // CMP/STR
                        w_sr_we = 1;
                        w_sr_wd = {r_sr[31:1], (v_xor[31:24] == 0) || (v_xor[23:16] == 0) ||
                                               (v_xor[15:8] == 0)  || (v_xor[7:0] == 0)}; end
                    16'b1000_1000_????_????: begin a_ill = 0; a_fin = 1;          // CMP/EQ #imm,R0
                        w_sr_we = 1; w_sr_wd = {r_sr[31:1], v_r0 == v_sim8}; end
                    16'b0000_0000_0001_1001: begin a_ill = 0; a_fin = 1;          // DIV0U
                        w_sr_we = 1; w_sr_wd = {r_sr[31:10], 2'b00, r_sr[7:1], 1'b0}; end
                    16'b0011_????_????_0100: begin a_ill = 0; a_fin = 1;          // DIV1
                        w_gpr_we = 1; w_gpr_wi = f_n; w_gpr_wd = w_div_rn;
                        w_sr_we = 1;
                        w_sr_wd = {r_sr[31:9], w_div_q, r_sr[7:1], w_div_q == r_sr[9]}; end
                    16'b0011_????_????_1101,                                      // DMULS.L
                    16'b0011_????_????_0101: begin                                // DMULU.L
                        if (!SH1) begin a_ill = 0; a_fin = 1;
                            w_mach_we = 1; w_mach_wd = w_prod[63:32];
                            w_macl_we = 1; w_macl_wd = w_prod[31:0];
                        end
                    end
                    16'b0100_????_0001_0000: begin                                // DT
                        if (!SH1) begin a_ill = 0; a_fin = 1;
                            w_gpr_we = 1; w_gpr_wi = f_n; w_gpr_wd = v_rn - 32'd1;
                            w_sr_we = 1; w_sr_wd = {r_sr[31:1], v_rn == 32'd1};
                        end
                    end
                    16'b0110_????_????_1110: begin a_ill = 0; a_fin = 1;          // EXTS.B
                        w_gpr_we = 1; w_gpr_wi = f_n; w_gpr_wd = {{24{v_rm[7]}}, v_rm[7:0]}; end
                    16'b0110_????_????_1111: begin a_ill = 0; a_fin = 1;          // EXTS.W
                        w_gpr_we = 1; w_gpr_wi = f_n; w_gpr_wd = {{16{v_rm[15]}}, v_rm[15:0]}; end
                    16'b0110_????_????_1100: begin a_ill = 0; a_fin = 1;          // EXTU.B
                        w_gpr_we = 1; w_gpr_wi = f_n; w_gpr_wd = {24'h0, v_rm[7:0]}; end
                    16'b0110_????_????_1101: begin a_ill = 0; a_fin = 1;          // EXTU.W
                        w_gpr_we = 1; w_gpr_wi = f_n; w_gpr_wd = {16'h0, v_rm[15:0]}; end
                    16'b0100_????_????_1111: begin a_ill = 0; a_mem = 1;          // MAC.W
                        a_madr = v_rn; a_msz = 1; n_k = K_MAC1; end
                    16'b0010_????_????_1111,                                      // MULS.W
                    16'b0010_????_????_1110: begin a_ill = 0; a_fin = 1;          // MULU.W
                        w_macl_we = 1; w_macl_wd = w_prod[31:0]; end
                    //--------------------------------------------------------------- logic
                    16'b0010_????_????_1001: begin a_ill = 0; a_fin = 1;          // AND
                        w_gpr_we = 1; w_gpr_wi = f_n; w_gpr_wd = v_rn & v_rm; end
                    16'b0010_????_????_1011: begin a_ill = 0; a_fin = 1;          // OR
                        w_gpr_we = 1; w_gpr_wi = f_n; w_gpr_wd = v_rn | v_rm; end
                    16'b0010_????_????_1010: begin a_ill = 0; a_fin = 1;          // XOR
                        w_gpr_we = 1; w_gpr_wi = f_n; w_gpr_wd = v_xor; end
                    16'b0010_????_????_1000: begin a_ill = 0; a_fin = 1;          // TST
                        w_sr_we = 1; w_sr_wd = {r_sr[31:1], (v_rn & v_rm) == 0}; end
                    16'b1100_10??_????_????: begin a_ill = 0; a_fin = 1;          // TST/AND/XOR/OR #imm,R0
                        if (r_ir[9:8] == 2'b00) begin
                            w_sr_we = 1; w_sr_wd = {r_sr[31:1], (v_r0 & v_imm8) == 0};
                        end else begin
                            w_gpr_we = 1; w_gpr_wi = 0;
                            unique case (r_ir[9:8])
                                2'b01:   w_gpr_wd = v_r0 & v_imm8;
                                2'b10:   w_gpr_wd = v_r0 ^ v_imm8;
                                default: w_gpr_wd = v_r0 | v_imm8;
                            endcase
                        end
                    end
                    16'b1100_11??_????_????: begin a_ill = 0; a_mem = 1;          // x.B #imm,@(R0,GBR)
                        a_madr = r_gbr + v_r0; a_msz = 0;
                        n_k = (r_ir[9:8] == 2'b00) ? K_TSTB : K_RMW; end
                    16'b0100_????_0001_1011: begin a_ill = 0; a_mem = 1;          // TAS.B
                        a_madr = v_rn; a_msz = 0; n_k = K_TAS; end
                    //-------------------------------------------------------------- shifts
                    16'b0100_????_00?0_0?0?: begin a_ill = 0; a_fin = 1;          // SHLL SHLR ROTL ROTR
                        w_gpr_we = 1; w_gpr_wi = f_n; w_sr_we = 1;              // ROTCL ROTCR SHAL SHAR
                        unique case ({r_ir[5], r_ir[2], r_ir[0]})
                            3'b000, 3'b100: begin                               // SHLL, SHAL
                                w_gpr_wd = {v_rn[30:0], 1'b0}; w_sr_wd[0] = v_rn[31]; end
                            3'b001: begin                                       // SHLR
                                w_gpr_wd = {1'b0, v_rn[31:1]}; w_sr_wd[0] = v_rn[0]; end
                            3'b101: begin                                       // SHAR
                                w_gpr_wd = {v_rn[31], v_rn[31:1]}; w_sr_wd[0] = v_rn[0]; end
                            3'b010: begin                                       // ROTL
                                w_gpr_wd = {v_rn[30:0], v_rn[31]}; w_sr_wd[0] = v_rn[31]; end
                            3'b011: begin                                       // ROTR
                                w_gpr_wd = {v_rn[0], v_rn[31:1]}; w_sr_wd[0] = v_rn[0]; end
                            3'b110: begin                                       // ROTCL
                                w_gpr_wd = {v_rn[30:0], v_t}; w_sr_wd[0] = v_rn[31]; end
                            default: begin                                      // ROTCR
                                w_gpr_wd = {v_t, v_rn[31:1]}; w_sr_wd[0] = v_rn[0]; end
                        endcase
                    end
                    16'b0100_????_00??_100?: begin a_ill = 0; a_fin = 1;          // SHLL/SHLR 2 8 16
                        w_gpr_we = 1; w_gpr_wi = f_n;
                        unique case (r_ir[5:4])
                            2'b00:   w_gpr_wd = r_ir[0] ? (v_rn >> 2)  : (v_rn << 2);
                            2'b01:   w_gpr_wd = r_ir[0] ? (v_rn >> 8)  : (v_rn << 8);
                            2'b10:   w_gpr_wd = r_ir[0] ? (v_rn >> 16) : (v_rn << 16);
                            default: begin a_ill = 1; a_fin = 0; w_gpr_we = 0; end
                        endcase
                    end
                    //------------------------------------------------------------ branches
                    16'b1000_1?01_????_????: begin a_ill = 0; a_br = 1; a_fin = 1;  // BT, BT/S
                        if (r_ir[10] && SH1) a_ill = 1;
                        else if (v_t) begin
                            if (r_ir[10]) begin a_dly = 1; a_tgt = v_bt8; end
                            else a_next = v_bt8;
                        end
                    end
                    16'b1000_1?11_????_????: begin a_ill = 0; a_br = 1; a_fin = 1;  // BF, BF/S
                        if (r_ir[10] && SH1) a_ill = 1;
                        else if (!v_t) begin
                            if (r_ir[10]) begin a_dly = 1; a_tgt = v_bt8; end
                            else a_next = v_bt8;
                        end
                    end
                    16'b1010_????_????_????: begin a_ill = 0; a_br = 1; a_fin = 1;  // BRA
                        a_dly = 1; a_tgt = v_bt12; end
                    16'b1011_????_????_????: begin a_ill = 0; a_br = 1; a_fin = 1;  // BSR
                        a_dly = 1; a_tgt = v_bt12;
                        w_pr_we = 1; w_pr_wd = v_pc4; end
                    16'b0000_????_00?0_0011: begin                                  // BSRF, BRAF
                        if (!SH1) begin a_ill = 0; a_br = 1; a_fin = 1;
                            a_dly = 1; a_tgt = v_pc4 + v_rn;
                            if (!r_ir[5]) begin w_pr_we = 1; w_pr_wd = v_pc4; end
                        end
                    end
                    16'b0100_????_00?0_1011: begin a_ill = 0; a_br = 1; a_fin = 1;  // JSR, JMP
                        a_dly = 1; a_tgt = v_rn;
                        if (!r_ir[5]) begin w_pr_we = 1; w_pr_wd = v_pc4; end
                    end
                    16'b0000_0000_0000_1011: begin a_ill = 0; a_br = 1; a_fin = 1;  // RTS
                        a_dly = 1; a_tgt = r_pr; end
                    16'b0000_0000_0010_1011: begin a_ill = 0; a_br = 1; a_mem = 1;  // RTE
                        a_madr = v_r15; a_msz = 2; n_k = K_RTE1;
                        n_pst = 1; n_pidx = 4'd15; n_pval = v_r15 + 32'd8; end
                    //------------------------------------------------------ system control
                    16'b0000_0000_00??_1000: begin                                // CLRT SETT CLRMAC
                        if (r_ir[5:4] != 2'b11) begin a_ill = 0; a_fin = 1;
                            if (r_ir[5]) begin
                                w_mach_we = 1; w_mach_wd = 0;
                                w_macl_we = 1; w_macl_wd = 0;
                            end else begin
                                w_sr_we = 1; w_sr_wd = {r_sr[31:1], r_ir[4]};
                            end
                        end
                    end
                    16'b0000_0000_0000_1001: begin a_ill = 0; a_fin = 1; end        // NOP
                    16'b0000_0000_0001_1011: begin a_ill = 0; a_fin = 1;            // SLEEP
                        a_sleep = 1; end
                    16'b0100_????_00??_1110,                                      // LDC Rm,SR/GBR/VBR
                    16'b0100_????_00??_1010: begin                                // LDS Rm,MACH/MACL/PR
                        if (r_ir[5:4] != 2'b11) begin a_ill = 0; a_fin = 1; n_iblk = 1;
                            unique case ({r_ir[2], r_ir[5:4]})
                                3'b100: begin w_sr_we = 1; w_sr_wd = v_rn & SR_MASK; end
                                3'b101: begin w_gbr_we = 1; w_gbr_wd = v_rn; end
                                3'b110: begin w_vbr_we = 1; w_vbr_wd = v_rn; end
                                3'b000: begin w_mach_we = 1; w_mach_wd = sh1_mach(v_rn); end
                                3'b001: begin w_macl_we = 1; w_macl_wd = v_rn; end
                                default: begin w_pr_we = 1; w_pr_wd = v_rn; end
                            endcase
                        end
                    end
                    16'b0100_????_00??_0111,                                      // LDC.L @Rm+
                    16'b0100_????_00??_0110: begin                                // LDS.L @Rm+
                        if (r_ir[5:4] != 2'b11) begin a_ill = 0; a_mem = 1; n_iblk = 1;
                            a_madr = v_rn; a_msz = 2; n_k = K_LDC;
                            n_kctl = {r_ir[0], r_ir[5:4]};
                            n_pst = 1; n_pidx = f_n; n_pval = v_rn + 32'd4;
                        end
                    end
                    16'b0000_????_00??_0010,                                      // STC SR/GBR/VBR,Rn
                    16'b0000_????_00??_1010: begin                                // STS MACH/MACL/PR,Rn
                        if (r_ir[5:4] != 2'b11) begin a_ill = 0; a_fin = 1; n_iblk = 1;
                            w_gpr_we = 1; w_gpr_wi = f_n;
                            w_gpr_wd = ctl_rd({!r_ir[3], r_ir[5:4]});
                        end
                    end
                    16'b0100_????_00??_0011,                                      // STC.L @-Rn
                    16'b0100_????_00??_0010: begin                                // STS.L @-Rn
                        if (r_ir[5:4] != 2'b11) begin a_ill = 0; a_mem = 1; a_mwe = 1;
                            n_iblk = 1;
                            a_madr = v_rn - 32'd4; a_msz = 2; n_k = K_ST;
                            a_mwd = ctl_rd({r_ir[0], r_ir[5:4]});
                            n_pst = 1; n_pidx = f_n; n_pval = v_rn - 32'd4;
                        end
                    end
                    default: ;                                                    // illegal
                endcase

                // Illegal, or a branch in a delay slot: undo everything and trap
                if (a_ill || (r_slot && a_br)) begin
                    w_gpr_we = 0; w_sr_we = 0; w_gbr_we = 0; w_vbr_we = 0;
                    w_mach_we = 0; w_macl_we = 0; w_pr_we = 0;
                    a_mem = 0; a_fin = 0; a_sleep = 0;
                    a_exc = 1;
                    a_xvec = r_slot ? VEC_SLOT : VEC_ILL;
                    a_xpc  = r_slot ? r_stgt : r_pc;      // HM 4.5.3, table 4.11
                    n_iblk = 0;
                end
            end
            //---------------------------------------------------------------------------
            S_RD: begin
                o_bus_req = !r_mflt && !r_onc;
                o_bus_adr = r_madr[26:0];
                o_bus_be  = be_of(r_msz, r_madr[1:0]);
                w_adv     = (r_mflt || r_onc) ? i_ce : i_bus_ready;
                unique case (r_k)
                    K_LD: begin
                        w_gpr_we = 1; w_gpr_wi = r_kreg; w_gpr_wd = w_rd_s;
                        if (r_pst) n_state = S_POST; else a_fin = 1;
                    end
                    K_LDC: begin
                        unique case (r_kctl)
                            3'b100: begin w_sr_we = 1; w_sr_wd = w_rdat & SR_MASK; end
                            3'b101: begin w_gbr_we = 1; w_gbr_wd = w_rdat; end
                            3'b110: begin w_vbr_we = 1; w_vbr_wd = w_rdat; end
                            3'b000: begin w_mach_we = 1; w_mach_wd = sh1_mach(w_rdat); end
                            3'b001: begin w_macl_we = 1; w_macl_wd = w_rdat; end
                            default: begin w_pr_we = 1; w_pr_wd = w_rdat; end
                        endcase
                        n_state = S_POST;
                    end
                    K_TAS: begin
                        w_sr_we = 1; w_sr_wd = {r_sr[31:1], w_rd_u[7:0] == 8'h00};
                        a_mem = 1; a_mwe = 1; a_madr = r_madr; a_msz = 0;
                        a_mwd = w_rd_u | 32'h80; n_k = K_ST;
                    end
                    K_RMW: begin
                        a_mem = 1; a_mwe = 1; a_madr = r_madr; a_msz = 0; n_k = K_ST;
                        unique case (r_ir[9:8])
                            2'b01:   a_mwd = w_rd_u & v_imm8;
                            2'b10:   a_mwd = w_rd_u ^ v_imm8;
                            default: a_mwd = w_rd_u | v_imm8;
                        endcase
                    end
                    K_TSTB: begin
                        w_sr_we = 1; w_sr_wd = {r_sr[31:1], (w_rd_u & v_imm8) == 0};
                        a_fin = 1;
                    end
                    K_MAC1: begin
                        n_maca  = w_rd_s;
                        w_gpr_we = 1; w_gpr_wi = f_n;
                        w_gpr_wd = v_rn + sz_bytes(r_msz);
                        n_state = S_MAC2;
                    end
                    K_MAC2: begin
                        w_gpr_we = 1; w_gpr_wi = f_m;
                        w_gpr_wd = v_rm + sz_bytes(r_msz);
                        w_mach_we = w_mac_hwe; w_mach_wd = w_mac_h;
                        w_macl_we = 1;         w_macl_wd = w_mac_l;
                        if (SH1 && w_mac_ovf) n_state = S_MACH1;
                        else                  a_fin = 1;
                    end
                    K_RTE1: begin
                        n_ptgt = w_rdat;
                        a_mem = 1; a_madr = r_madr + 32'd4; a_msz = 2; n_k = K_RTE2;
                    end
                    K_RTE2: begin
                        w_sr_we = 1; w_sr_wd = w_rdat & SR_MASK;
                        n_pbr   = 1'b1;
                        n_state = S_POST;
                    end
                    default: a_fin = 1;
                endcase
            end
            //---------------------------------------------------------------------------
            S_WR: begin
                o_bus_req  = !r_mflt && !r_onc;
                o_bus_we   = 1'b1;
                o_bus_adr  = r_madr[26:0];
                o_bus_be   = be_of(r_msz, r_madr[1:0]);
                o_bus_wdat = r_mwd;
                w_adv      = (r_mflt || r_onc) ? i_ce : i_bus_ready;
                w_tr_s     = !r_mflt && !r_onc;
                n_fval     = r_fval && (r_mflt || r_onc);
                if (r_pst) begin w_gpr_we = 1; w_gpr_wi = r_pidx; w_gpr_wd = r_pval; end
                a_fin = 1;
            end
            //---------------------------------------------------------------------------
            S_POST: begin
                w_gpr_we = 1; w_gpr_wi = r_pidx; w_gpr_wd = r_pval;
                a_fin = 1;
                a_dly = r_pbr; a_tgt = r_ptgt;
            end
            //---------------------------------------------------------------------------
            S_MACH1: begin
                w_mach_we = 1; w_mach_wd = r_mach | 32'h1;
                a_fin = 1;
            end
            S_MAC2: begin
                a_mem = 1; a_madr = v_rm; a_msz = r_msz; n_k = K_MAC2;
            end
            //---------------------------------------------------------------------------
            S_EXC0, S_EXC1: begin
                o_bus_req  = 1'b1;
                o_bus_we   = 1'b1;
                o_bus_adr  = (r_state == S_EXC0) ? (v_r15[26:0] - 27'd4) : (v_r15[26:0] - 27'd8);
                o_bus_wdat = (r_state == S_EXC0) ? r_sr : r_xpc;
                w_adv      = i_bus_ready;
                w_tr_s     = 1'b1;
                w_tr_x     = (r_state == S_EXC0);
                n_fval     = 1'b0;
                n_state    = (r_state == S_EXC0) ? S_EXC1 : S_EXC2;
            end
            S_EXC2: begin
                w_gpr_we = 1; w_gpr_wi = 4'd15; w_gpr_wd = v_r15 - 32'd8;
                if (r_xint) begin w_sr_we = 1; w_sr_wd = {r_sr[31:8], r_xlvl, r_sr[3:0]}; end
                n_state = S_EXC3;
            end
            S_EXC3: begin
                o_bus_req = 1'b1;
                o_bus_adr = r_vbr[26:0] + {17'h0, r_xvec, 2'b00};
                w_adv     = i_bus_ready;
                n_state   = S_FETCH;
            end
            default: n_state = S_RST0;
        endcase

        //-------------------------------------------------------------------------------
        // Act on the flags
        //-------------------------------------------------------------------------------
        // A misaligned data access is an address error, but the instruction completes
        // (it reads 0, its write does nothing) and the exception follows it, or follows
        // the delay slot of a delayed branch, pushing the next PC (HM 4.3.2, 4.6.1)
        if (a_mem && !a_exc) begin
            n_state = a_mwe ? S_WR : S_RD;
            n_madr  = a_madr;
            n_msz   = a_msz;
            n_mwd   = wdat_of(a_msz, a_mwd);
            n_mflt  = (a_msz == 2'd1 && a_madr[0]) || (a_msz == 2'd2 && a_madr[1:0] != 2'b00);
            if (n_mflt) n_aerr = 1'b1;
            n_onc   = (a_madr[31:9] == 23'h7F_FFFF);
        end
        if (a_fin && !a_exc && r_aerr && !a_dly) begin
            a_exc = 1; a_xvec = VEC_ADR; a_xpc = r_slot ? r_stgt : a_next;
            w_fin = 1'b1;
        end
        if (a_exc) begin
            n_state = S_EXC0;
            n_xvec  = a_xvec;
            n_xpc   = a_xpc;
            n_xint  = a_xint;
            n_xnmi  = a_xnmi;
            n_xlvl  = a_xlvl;
            n_slot  = 1'b0;
            n_pst   = 1'b0;
            n_aerr  = 1'b0;
            n_mflt  = 1'b0;
            n_onc   = 1'b0;
            n_iblk  = 1'b0;
        end else if (a_fin) begin
            w_fin = 1'b1;
            if (a_dly) begin
                n_slot = 1'b1; n_stgt = a_tgt;
            end else begin
                n_slot = 1'b0;
            end
            n_state = a_sleep ? S_SLEEP : S_FETCH;
        end
    end

    // Address of the next instruction once this one retires
    logic [31:0]  w_next_pc;
    always_comb begin
        if (a_dly)       w_next_pc = v_pc2;                     // the delay slot
        else if (r_slot) w_next_pc = r_stgt;                    // the slot's branch target
        else             w_next_pc = a_next;
    end

    assign w_sleeping  = (r_state == S_SLEEP);
    assign o_bus_burst = 1'b0;

    //-----------------------------------------------------------------------------------
    // Registers
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin
        r_nmiq   <= i_nmi;
        o_retire <= 1'b0;
        if (!i_rst_n) begin
            r_state <= S_RST0;
            for (int i = 0; i < 16; i++) r_gpr[i] <= '0;
            r_sr  <= 32'h0000_00F0;
            r_gbr <= '0; r_vbr <= '0; r_mach <= '0; r_macl <= '0; r_pr <= '0; r_pc <= '0;
            r_ir  <= '0; r_fbuf <= '0; r_ftag <= '0; r_fval <= 1'b0;
            r_slot <= 1'b0; r_stgt <= '0;
            r_madr <= '0; r_msz <= '0; r_mwd <= '0; r_k <= K_LD;
            r_kreg <= '0; r_kctl <= '0; r_pst <= 1'b0; r_pidx <= '0; r_pval <= '0;
            r_pbr <= 1'b0; r_ptgt <= '0; r_maca <= '0;
            r_xvec <= '0; r_xpc <= '0; r_xint <= 1'b0; r_xlvl <= '0; r_xnmi <= 1'b0;
            r_iblk <= 1'b0; r_nmip <= 1'b0; r_mflt <= 1'b0; r_aerr <= 1'b0; r_onc <= 1'b0;
            r_nmie <= 1'b0; r_vecmd <= 1'b0;
            o_pc  <= '0;
        end else begin
            r_nmip <= n_nmip;
            if (w_adv) begin
                r_state <= n_state; r_ir   <= n_ir;   r_fbuf <= n_fbuf; r_ftag <= n_ftag;
                r_fval  <= n_fval;  r_slot <= n_slot; r_stgt <= n_stgt;
                r_madr  <= n_madr;  r_msz  <= n_msz;  r_mwd  <= n_mwd;  r_k    <= n_k;
                r_kreg  <= n_kreg;  r_kctl <= n_kctl; r_pst  <= n_pst;  r_pidx <= n_pidx;
                r_pval  <= n_pval;  r_pbr  <= n_pbr;  r_ptgt <= n_ptgt; r_maca <= n_maca;
                r_xvec  <= n_xvec;  r_xpc  <= n_xpc;  r_xint <= n_xint; r_xlvl <= n_xlvl; r_xnmi <= n_xnmi;
                r_iblk  <= n_iblk;  r_mflt <= n_mflt; r_aerr <= n_aerr; r_onc <= n_onc;
                // ICR write (byte lanes 3 and 2 of the longword at H'FFFFFEE0)
                if (r_state == S_WR && r_onc && !r_mflt && r_madr[31:2] == 30'h3FFF_FFB8) begin
                    if (o_bus_be[3]) r_nmie  <= r_mwd[24];
                    if (o_bus_be[2]) r_vecmd <= r_mwd[16];
                end
                if (w_gpr_we)  r_gpr[w_gpr_wi] <= w_gpr_wd;
                if (w_sr_we)   r_sr   <= w_sr_wd & SR_MASK;
                if (w_gbr_we)  r_gbr  <= w_gbr_wd;
                if (w_vbr_we)  r_vbr  <= w_vbr_wd;
                if (w_mach_we) r_mach <= w_mach_wd;
                if (w_macl_we) r_macl <= w_macl_wd;
                if (w_pr_we)   r_pr   <= w_pr_wd;
                // PC
                if (r_state == S_RST0 || r_state == S_EXC3) r_pc <= i_bus_rdat;
                if (r_state == S_RST1) r_gpr[15] <= i_bus_rdat;
                if (w_fin) begin
                    r_pc     <= w_next_pc;
                    o_pc     <= r_pc;
                    o_retire <= 1'b1;
                end
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // Helpers
    //-----------------------------------------------------------------------------------
    function automatic logic [31:0] sz_bytes(input logic [1:0] sz);
        return (sz == 2'd0) ? 32'd1 : (sz == 2'd1) ? 32'd2 : 32'd4;
    endfunction

    function automatic logic [3:0] be_of(input logic [1:0] sz, input logic [1:0] a);
        unique case (sz)
            2'd0:    return 4'b1000 >> a;
            2'd1:    return a[1] ? 4'b0011 : 4'b1100;
            default: return 4'b1111;
        endcase
    endfunction

    function automatic logic [31:0] wdat_of(input logic [1:0] sz, input logic [31:0] d);
        unique case (sz)
            2'd0:    return {4{d[7:0]}};
            2'd1:    return {2{d[15:0]}};
            default: return d;
        endcase
    endfunction

    // The SH-1's MACH keeps bits 9-0 and copies bit 9 into bits 31-10 (PM 6.28, 6.31)
    function automatic logic [31:0] sh1_mach(input logic [31:0] v);
        return SH1 ? {{22{v[9]}}, v[9:0]} : v;
    endfunction

    // Control registers by code: {is_SR_GBR_VBR, index}
    function automatic logic [31:0] ctl_rd(input logic [2:0] c);
        unique case (c)
            3'b100:  return r_sr;
            3'b101:  return r_gbr;
            3'b110:  return r_vbr;
            3'b000:  return r_mach;
            3'b001:  return r_macl;
            default: return r_pr;
        endcase
    endfunction

    wire unused = &{1'b0, i_fti, MASTER, w_sleeping, w_tr_i, w_tr_ifault, w_tr_x, w_tr_s,
                    w_tm_ex, w_tm_pc, w_tri, w_tri_fault, w_tri_pc, w_tri_ir, w_trm_pc,
                    w_trm_g1_we, w_trm_g1_wi, w_trm_g1_wd, w_trm_ctl_we, w_trm_lh,
                    w_trm_g2_we, w_trm_g2_wi, w_trm_g2_wd, w_tre_pc, w_tre_g_we,
                    w_tre_g_wi, w_tre_g_wd, w_tre_ctl_we, w_trs, w_trs_pc, w_trx,
                    w_mul_p[65:64]};
endmodule
`default_nettype wire
