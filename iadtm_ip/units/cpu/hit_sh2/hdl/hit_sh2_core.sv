//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        hit_sh2_core.sv
//  Module:      hit_sh2_core
//  Description:
//      Hitachi SH-2 (SH7604) CPU core: the instruction set, the pipeline and the
//      exception sequences. hit_sh2.sv wraps it with the on-chip modules and the cache
//      (units/cpu/hit_sh2/doc/HIT_SH2_GATE2.md).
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
//      read data valid with ready; ready may come in the clock req is raised, as a
//      cache hit does). The address is the full 32 bits: the cache (hit_sh2_cache)
//      sits between this port and the pins and decodes A31-A29's areas. o_bus_ifetch
//      marks an instruction fetch, o_bus_tas TAS.B's read (which bypasses the cache).
//
//      Interrupts: i_irl is the level on IRL3-IRL0 (0 = none). When the CPU takes an
//      external interrupt with ICR.VECMD = 1 it raises o_iack with the level; the
//      system answers with i_ivec_ready and the vector number on i_ivec. The INTC
//      (hit_sh2_intc) gives ICR's NMIE and VECMD and the winning on-chip module
//      request; NMI wins, then IRL, then a module, an IRL winning a tie (HM 5.4).
//      A pulse on i_dmae (the DMAC's address error) is held until taken, as vector 10
//      at the next instruction boundary outside a delay slot, after a CPU address
//      error and before any interrupt (HM table 4.1); it also wakes SLEEP. o_nmi_ev
//      marks each NMI edge, which sets the DMAC's NMIF.
//
//      On-chip registers (H'FFFFFE00-FFFFFFFF): the MA stage's accesses that are not
//      address errors leave on the peripheral port (o_pb_*), with the external bus's
//      lanes and handshake; a module may hold i_pb_ready low (the DIVU while busy).
//
//      Pipeline (units/cpu/hit_sh2/doc/HIT_SH2_PIPELINE.md): the manual's five stages
//      IF, ID, EX, MA, WB, advancing together a slot at a time (SH-1/SH-2 Programming
//      Manual section 7). A slot runs its MA (a memory access, or a multiplier access
//      that waits until the multiplier is free), then its bus fetch (an instruction at
//      4n or a branch target; one at 4n+2 after its 4n comes from the longword already
//      fetched), or one extra state for a load-use split; in its last clock EX
//      executes, ID decodes and the stage registers advance. So a slot lasts MA states
//      plus IF states, as PM 7.4 says. The WB of a load is folded into its MA. EX reads
//      registers through a forward of the writes MA makes in the same clock (with
//      FAST = 1 not of load data, which then always splits the slot).
//
//      FAST = 1 also multiplies without the SH7604's waits: MUL.L and DMULx.L take one slot, and
//      r_mmbusy holds the next user back only until a MAC's sum is written.
//      FAST = 1 also fetches ahead: in a clock in which neither MA nor IF uses the bus port, the next
//      longword comes from the cache into a buffer, if it is there (o_bus_ahead; it never
//      goes to the bus). A slot with an MA then needs no extra state for its fetch. The
//      buffer is emptied by a branch and by a write to its longword.
//      DSHIFT = 1 adds two instructions of the SH-3, SHAD and SHLD (0100nnnnmmmm1100 and ...1101): Rn
//      shifted by as many places as Rm says, in one slot. The SH-2 has them as illegal.
//
//      ID issues an instruction as one micro-operation per slot for as many slots as
//      the manual stalls the next instruction's ID (TAS.B four, LDC.L three, ...), and
//      replaces it with the exception sequence of PM 7.7.7 for an illegal instruction,
//      TRAPA, an interrupt or an address error.
//
//      Register writes come from MA (two general register ports and the control
//      registers) and EX (one general register port, control registers); the trace
//      monitor prints MA's before EX's in a clock (ss/hvl/ss_sh2_trace_monitor.sv),
//      which is program order. Reset's loads of PC and R15 are not traced.
//  Date:        2026-12-13
//---------------------------------------------------------------------------------------
`default_nettype none
module hit_sh2_core
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter bit         SH1    = 1'b0,        // 1: SH-1 instruction set and timing
    parameter bit         FAST   = 1'b0,        // 1: shorter paths; a MAC right after a load of its pointer takes a state more
    parameter bit         DSHIFT = 1'b0         // 1: SHAD and SHLD, the SH-3's shifts by a register; 0: illegal, as on the SH-2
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
    output logic [31:0]   o_bus_adr,            // Byte address, all 32 bits
    output logic          o_bus_we,             // Write
    output logic [3:0]    o_bus_be,             // Byte enables, bit 3 = D31-D24
    output logic [31:0]   o_bus_wdat,           // Write data
    output logic          o_bus_ifetch,         // An instruction fetch
    output logic          o_bus_tas,            // TAS.B's read
    output logic          o_bus_ahead,          // FAST: no request; o_bus_adr is wanted soon, if it is in the cache
    input  wire           i_ahead_hit,          // ... it is, in this clock
    input  wire  [31:0]   i_ahead_rdat,         // ... its data
    input  wire           i_bus_ready,          // Cycle done
    input  wire  [31:0]   i_bus_rdat,           // Read data
    //------------------------------------------//---------------------------------------
    // Peripheral port (on-chip registers)      // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_pb_req,             // Access request (held until ready)
    output logic [8:0]    o_pb_adr,             // Address A8-A0 (H'FFFFFE00 + o_pb_adr)
    output logic          o_pb_we,              // Write
    output logic [3:0]    o_pb_be,              // Byte enables, bit 3 = D31-D24
    output logic [31:0]   o_pb_wdat,            // Write data, on its lanes
    input  wire           i_pb_ready,           // Access done (a write takes effect)
    input  wire  [31:0]   i_pb_rdat,            // Read data, on its lanes
    //------------------------------------------//---------------------------------------
    // Interrupt controller                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_nmie,               // ICR.NMIE: 1 = NMI on the rising edge
    input  wire           i_vecmd,              // ICR.VECMD: 1 = external IRL vector
    input  wire           i_mreq,               // An on-chip module requests
    input  wire  [3:0]    i_mlvl,               // ... at this level (1-15)
    input  wire  [7:0]    i_mvec,               // ... with this vector
    input  wire  [3:0]    i_msrc,               // ... from this source (trace only)
    input  wire           i_dmae,               // DMAC address error (a pulse; vector 10)
    output logic          o_nmi_ev,             // An NMI edge (sets DMAOR.NMIF)
    //------------------------------------------//---------------------------------------
    // Interrupts and pins                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [3:0]    i_irl,                // Interrupt level on IRL3-0 (0 none)
    output logic          o_iack,               // External vector fetch request
    output logic [3:0]    o_iack_lvl,           // Level being acknowledged
    input  wire           i_ivec_ready,         // Vector valid
    input  wire  [7:0]    i_ivec,               // Vector number
    input  wire           i_nmi,                // NMI pin (edge set by ICR.NMIE)
    //------------------------------------------//---------------------------------------
    // Debug                                    // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [31:0]   o_pc,                 // Program counter of the last executed
    output logic          o_retire              // One clock per executed instruction
);
    //-----------------------------------------------------------------------------------
    // Constants
    //-----------------------------------------------------------------------------------
    localparam logic [31:0] SR_MASK   = 32'h0000_03F3;
    localparam logic [7:0]  VEC_ILL   = 8'd4;
    localparam logic [7:0]  VEC_SLOT  = 8'd6;
    localparam logic [7:0]  VEC_ADR   = 8'd9;
    localparam logic [7:0]  VEC_NMI   = 8'd11;
    localparam logic [7:0]  VEC_DMAE  = 8'd10;
    localparam logic [2:0]  MM_W      = SH1 ? 3'd3 : 3'd2;   // MULS.W, MULU.W, MAC.W
    localparam logic [2:0]  MM_L      = 3'd4;                // MAC.L, MUL.L, DMULx.L
    // FAST: no longer than the multiplier needs. A MUL's product is written in its MA; a
    // MAC's accumulate comes one SH-2 clock later. And MUL.L and DMULx.L take one slot, as MULS.W
    localparam logic [2:0]  MM_FMUL   = 3'd1;
    localparam logic [2:0]  MM_FMAC   = 3'd2;
    localparam logic [3:0]  GAP_MUL   = FAST ? 4'd1 : 4'd2;

    // Exception sequences that replace an instruction in ID (PM 7.7.6-7.7.7)
    localparam logic [1:0]  SEQ_NONE  = 2'd0;
    localparam logic [1:0]  SEQ_TRAP  = 2'd1;   // TRAPA, illegal, slot illegal: 9 stages
    localparam logic [1:0]  SEQ_INT   = 2'd2;   // interrupt, address error: 10 stages
    localparam logic [3:0]  GAP_TRAP  = 4'd8;
    localparam logic [3:0]  GAP_INT   = 4'd9;

    // What an MA does
    typedef enum logic [3:0] {
        K_NONE,     // the stage is there (it splits a slot with a bus fetch), no access
        K_LD,       // load into a general register (and a post-increment on port 2)
        K_LDC,      // LDC.L/LDS.L: load into a control register, Rm += 4 on port 2
        K_RDT,      // TAS.B, x.B #imm,@(R0,GBR): read the byte for the second step
        K_ST,       // store
        K_MAC1,     // MAC: first operand, Rn += size
        K_MAC2,     // MAC: second operand, Rm += size, multiply and accumulate
        K_MUL,      // MULS.W MULU.W DMULS.L DMULU.L MUL.L: multiply
        K_LDSM,     // LDS Rm,MACH/MACL, CLRMAC: write MAC
        K_STSM,     // STS MACH/MACL,Rn: read MAC
        K_STSLM,    // STS.L MACH/MACL,@-Rn: store MAC
        K_RTE1,     // RTE: the PC from @R15
        K_RTE2,     // RTE: the SR from @(R15+4), R15 += 8
        K_PUSH,     // exception: push SR or PC
        K_VEC       // exception: (external vector fetch,) read the vector
    } mak_t;

    //-----------------------------------------------------------------------------------
    // Architectural state
    //-----------------------------------------------------------------------------------
    logic [31:0]  r_gpr [16];
    logic [31:0]  r_sr, r_gbr, r_vbr, r_mach, r_macl, r_pr;

    //-----------------------------------------------------------------------------------
    // Control state
    //-----------------------------------------------------------------------------------
    logic [1:0]   r_rst;                    // 0: read PC, 1: read SP, 2: run
    logic         r_mrst;                   // NMI low as reset ends: manual reset (HM 4.2)
    logic         r_ph;                     // slot phase: 0 MA, 1 IF (after the MA)
    // Fetch
    logic [31:0]  r_fpc;                    // next fetch address
    logic         r_ftgt;                   // it is a branch target (an IF)
    logic         r_fen;                    // fetching is on
    logic [31:0]  r_lw;                     // last longword fetched
    logic [29:0]  r_lwtag;                  // its address
    logic         r_bv;                     // fetch buffer: an instruction waiting for ID
    logic [15:0]  r_bir;
    logic [31:0]  r_bpc;
    logic         r_bflt;                   // its fetch faulted
    // ID
    logic         r_dv;                     // an instruction is in ID
    logic [15:0]  r_dir;
    logic [31:0]  r_dpc;
    logic         r_dflt;
    logic         r_dslot;                  // it is a delay slot
    logic         r_dwake;                  // a wake from SLEEP: take the interrupt
    logic [3:0]   r_dk;                     // the micro-operation ID issues next
    logic [3:0]   r_dgap;                   // slots the instruction holds ID
    logic [1:0]   r_dseq;                   // the exception sequence it became
    logic         r_direc;                  // its micro-operation 0 writes an I record
    logic         r_nxslot;                 // the next instruction into ID is a delay slot
    logic         r_iblk;                   // the last instruction blocks interrupts
    // EX (ID/EX register)
    logic         r_ev;
    logic [15:0]  r_eir;
    logic [31:0]  r_epc;
    logic [3:0]   r_ek;
    logic [1:0]   r_eseq;
    logic         r_eslot, r_eirec, r_eflt;
    logic [16:0]  r_euse, r_erd;            // registers used / read (16 = PR), load-use
    logic         r_eisld, r_emac;
    logic [4:0]   r_eldd;
    // MA (EX/MA register)
    logic         r_mv;                     // an MA is in this slot
    mak_t         r_mk;
    logic         r_mmem;                   // it is a bus access
    logic         r_mwe;
    logic [31:0]  r_madr;
    logic [1:0]   r_msz;
    logic [31:0]  r_mwd;
    logic         r_mflt;                   // misaligned: no bus cycle, reads 0
    logic         r_monc;                   // an on-chip register: no bus cycle
    logic         r_marr;                   // the cache's purge or array areas: no bus
    logic         r_mtas;                   // TAS.B's read
    logic [3:0]   r_mreg;                   // general register a load writes
    logic [2:0]   r_mctl;                   // control register (ctl code) LDC.L writes
    logic         r_mpst;                   // a second general register write
    logic [3:0]   r_mpidx;
    logic [31:0]  r_mpval;
    logic         r_mmult;                  // the MA uses the multiplier
    logic [2:0]   r_mmm;                    // mm cycles it starts
    logic [2:0]   r_mmop;                   // K_MUL: 0 MULS.W 1 MULU.W 2 DMULS 3 DMULU 4 MUL.L
    logic         r_mld;                    // a load: its register is r_mldr (load-use)
    logic [4:0]   r_mldr;
    logic [31:0]  r_mpc;                    // the instruction (trace)
    logic         r_miack;                  // K_VEC: the external vector fetch first
    // Multiplier and operands
    logic [2:0]   r_mmbusy;                 // mm states left, this one included
    logic [31:0]  r_maca;                   // MAC first operand
    logic [31:0]  r_macb;                   // MAC second operand, for the accumulate
    logic         r_macp;                   // a MAC's accumulate is due on the next i_ce
    logic [1:0]   r_macsz;                  // its size (1 MAC.W, 2 MAC.L)
    logic         r_macs;                   // its SR.S
    logic signed [32:0] r_mula, r_mulb;     // multiply operands
    logic [7:0]   r_tmp;                    // the byte TAS.B and x.B read
    // Branches, exceptions, interrupts
    logic [31:0]  r_stgt;                   // the delay slot's branch target
    logic         r_aerr;                   // a data address error is pending
    logic [7:0]   r_xvec;
    logic [31:0]  r_xpc;
    logic         r_xint, r_xnmi;
    logic         r_xmod;                   // the interrupt is an on-chip module's
    /* verilator lint_off UNUSEDSIGNAL */  // read by the trace monitor
    logic         r_xdma;                   // the exception is a DMA address error
    /* verilator lint_on UNUSEDSIGNAL */
    logic         r_dmae;                   // a DMA address error is pending
    logic [3:0]   r_xsrc;                   // ... which (hit_sh2_intc's numbering)
    logic [3:0]   r_xlvl;
    logic         r_nmip, r_nmiq;           // NMI pending, pin at the last i_ce
    // The pin is sampled on i_ce only, so with a fabric clock faster than the SH-2's
    // an edge is seen once, by the core and the DMAC alike.
    wire          w_nmi_edge = i_ce && (i_nmie ? (!r_nmiq && i_nmi) : (r_nmiq && !i_nmi));
    assign        o_nmi_ev   = i_rst_n && w_nmi_edge;
    logic         r_sleep;                  // SLEEP executed
    logic [31:0]  r_spc;                    // the PC after it

    //-----------------------------------------------------------------------------------
    // Clock-level control
    //-----------------------------------------------------------------------------------
    wire          w_run = (r_rst == 2'd2);
    logic         w_slot_end;               // this clock ends the slot
    logic         w_ma_done;                // the MA completes this clock
    logic         w_fetch;                  // this slot fetches
    logic         w_fbus;                   // ... with a bus cycle
    logic         w_ffault;                 // ... from an address that faults
    logic         w_lu;                     // load-use split

    //-----------------------------------------------------------------------------------
    // Register writes, by stage (also the trace ports)
    //-----------------------------------------------------------------------------------
    logic         m_g1_we, m_g2_we, e_g_we;
    logic [3:0]   m_g1_wi, m_g2_wi, e_g_wi;
    logic [31:0]  m_g1_wd, m_g2_wd, e_g_wd;
    logic [5:0]   m_ctl_we, e_ctl_we;       // SR GBR VBR MACH MACL PR (bit 5 = SR)
    logic [31:0]  m_ctl_wd [6];
    logic [31:0]  e_ctl_wd [6];
    logic         m_lh;                     // MACL before MACH (trace order)

    //-----------------------------------------------------------------------------------
    // Fetch: one instruction per slot when the buffer is empty
    //-----------------------------------------------------------------------------------
    // SLEEP is issued until the IF of the next instruction (PM figure 7.94): no fetch in
    // its EX slot
    wire          w_esleep = r_ev && r_ek == 0 && r_eir == 16'h001B;
    assign w_fetch  = w_run && r_fen && !r_bv && !r_sleep && !w_esleep;
    assign w_ffault = r_fpc[0] || (r_fpc[31:9] == 23'h7F_FFFF);
    // Fetched ahead (FAST): one longword, and the address of the one after r_fpc's
    logic         r_pv;                     // the buffer is full
    logic [29:0]  r_ptag;                   // ... its longword's address
    logic [31:0]  r_pw;                     // ... its data
    logic         r_nok;                    // r_nlw counts
    logic [29:0]  r_nlw;                    // r_fpc's longword + 1
    wire          w_fnew   = r_ftgt || !r_fpc[1] || (r_lwtag != r_fpc[31:2]);   // not in r_lw
    wire          w_phit   = FAST && r_pv && r_ptag == r_fpc[31:2];
    assign w_fbus   = w_fetch && !w_ffault && w_fnew && !w_phit;
    wire  [31:0]  w_fword = w_fbus ? i_bus_rdat : (w_fnew && w_phit) ? r_pw : r_lw;
    wire          w_pnext  = !w_fnew || w_phit;                 // r_fpc's is here: the one after it
    wire  [29:0]  w_padr   = w_pnext ? r_nlw : r_fpc[31:2];     // with a fetch on the bus: r_fpc's
    wire  [15:0]  w_fir   = w_ffault ? 16'h0009 : (r_fpc[1] ? w_fword[15:0] : w_fword[31:16]);

    //-----------------------------------------------------------------------------------
    // MA: data read, aligned and extended
    //-----------------------------------------------------------------------------------
    // A misaligned access does not reach the bus and reads 0 (sh2_ref.py VERIFY C).
    // On-chip registers (H'FFFFFE00 up) answer on the peripheral port.
    wire  [31:0]  w_rdat     = r_mflt ? 32'h0 : r_monc ? i_pb_rdat : i_bus_rdat;
    logic [31:0]  w_rd_u, w_rd_s;
    always_comb begin
        unique case (r_msz)
            2'd0: begin
                unique case (r_madr[1:0])
                    2'd0:    w_rd_u = {24'h0, w_rdat[31:24]};
                    2'd1:    w_rd_u = {24'h0, w_rdat[23:16]};
                    2'd2:    w_rd_u = {24'h0, w_rdat[15:8]};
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
    // Multiplier: one signed 33 x 33, from registers only. A MUL uses it in the MA that
    // starts it; a MAC in the SH-2 clock after its second operand's MA (r_macp), when
    // r_mmbusy (at least 2) keeps every other user of the multiplier and MACH/MACL
    // waiting, so the accumulate a clock later is not visible to software. The second
    // operand then comes from r_macb, not from the bus: the read data's path through
    // the cache and the peripheral bus does not reach the multiplier (D7: it made the
    // longest two-clock path on the ZedBoard).
    //-----------------------------------------------------------------------------------
    wire  signed [32:0] w_mul_a = r_macp ? {r_maca[31], r_maca} : r_mula;
    wire  signed [32:0] w_mul_b = r_macp ? {r_macb[31], r_macb} : r_mulb;
    wire  signed [65:0] w_mul_p = w_mul_a * w_mul_b;
    wire         [63:0] w_prod  = w_mul_p[63:0];

    // MAC accumulate (PM 6.28-6.31). MAC.W, S = 1: MACL saturates to 32 bits and MACH
    // is not written (the SH-1 sets MACH bit 0 on overflow, after MACL). MAC.L, S = 1:
    // the low 48 bits of MAC as a signed value plus the product, saturated to 48 bits.
    // The SH-1's MACH keeps 10 bits (sh1_mach). Returns {MACH written, overflow, MACH,
    // MACL}.
    function automatic logic [65:0] f_mac(input logic [63:0] prod, input logic [31:0] mach,
                                          input logic [31:0] macl, input logic [1:0] msz,
                                          input logic s);
        logic signed [65:0] acc, sum;
        logic signed [32:0] s32;
        logic        hwe, ovf;
        logic [31:0] h, l;
        acc = (msz == 2'd2 && s) ? {{18{mach[15]}}, mach[15:0], macl}
                                 : {{2{mach[31]}}, mach, macl};
        sum = acc + {{2{prod[63]}}, prod};
        hwe = 1'b1;
        ovf = 1'b0;
        h   = sum[63:32];
        l   = sum[31:0];
        if (msz == 2'd1) begin                                  // MAC.W
            if (s) begin                                        // S: 32-bit saturation
                s32 = {macl[31], macl} + prod[32:0];
                hwe = 1'b0;
                h   = mach;
                ovf = (s32[32] != s32[31]);
                if (ovf) l = s32[32] ? 32'h8000_0000 : 32'h7FFF_FFFF;
                else     l = s32[31:0];
            end else begin
                h   = sh1_mach(sum[63:32]);
            end
        end else if (s) begin                                   // MAC.L, S: 48 bits
            if (sum < -(66'sd1 <<< 47)) begin
                h = 32'hFFFF_8000;
                l = 32'h0000_0000;
            end else if (sum > ((66'sd1 <<< 47) - 66'sd1)) begin
                h = 32'h0000_7FFF;
                l = 32'hFFFF_FFFF;
            end
        end
        return {hwe, ovf, h, l};
    endfunction

    // The accumulate, written on the i_ce after the MAC's MA; the SH-1 sets MACH bit 0 on
    // overflow (MAC.W with S, where MACH is otherwise kept).
    wire  [65:0]  w_macq    = f_mac(w_prod, r_mach, r_macl, r_macsz, r_macs);
    wire          w_mac_hwe = w_macq[65];
    wire          w_mac_ovf = w_macq[64];
    wire  [31:0]  w_mac_h   = (SH1 && w_mac_ovf) ? (r_mach | 32'h1) : w_macq[63:32];
    wire  [31:0]  w_mac_l   = w_macq[31:0];

    //-----------------------------------------------------------------------------------
    // MA stage
    //-----------------------------------------------------------------------------------
    logic         ma_req, ma_redirect, ma_x, ma_s, ma_pb;
    logic [31:0]  ma_adr, ma_tgt;
    logic         ma_setmm;
    wire          w_mult_ok = !r_mmult || (r_mmbusy <= 3'd1);
    wire          w_ma_act  = w_run && !r_ph && r_mv;

    always_comb begin
        m_g1_we = 1'b0; m_g1_wi = r_mreg; m_g1_wd = w_rd_s;
        m_g2_we = 1'b0; m_g2_wi = r_mpidx; m_g2_wd = r_mpval;
        m_ctl_we = '0;  m_lh = 1'b0;
        m_ctl_wd = '{default: 32'd0};
        ma_req = 1'b0; ma_adr = r_madr; ma_redirect = 1'b0; ma_tgt = w_rdat;
        ma_x = 1'b0; ma_s = 1'b0; ma_pb = 1'b0; ma_setmm = 1'b0;
        w_ma_done = 1'b0;
        o_iack = 1'b0; o_iack_lvl = r_xlvl;
        if (r_mk == K_VEC) ma_adr = r_vbr + {22'h0, r_xvec, 2'b00};

        if (w_ma_act && w_mult_ok) begin
            if (r_mk == K_VEC && r_miack) begin
                o_iack = 1'b1;                                  // then the vector read
            end else if (r_mmem && !r_mflt && !r_monc) begin
                ma_req    = 1'b1;
                w_ma_done = i_bus_ready;
            end else if (r_mmem && !r_mflt) begin
                ma_pb     = 1'b1;                               // on-chip register
                w_ma_done = i_pb_ready;
            end else begin
                w_ma_done = 1'b1;
            end
        end

        if (w_ma_done) begin
            unique case (r_mk)
                K_LD: begin
                    m_g1_we = 1'b1;
                    m_g2_we = r_mpst;
                end
                K_LDC: begin
                    m_g2_we = 1'b1;
                    unique case (r_mctl)
                        3'b100:  begin m_ctl_we[5] = 1'b1; m_ctl_wd[5] = w_rdat & SR_MASK; end
                        3'b101:  begin m_ctl_we[4] = 1'b1; m_ctl_wd[4] = w_rdat; end
                        3'b110:  begin m_ctl_we[3] = 1'b1; m_ctl_wd[3] = w_rdat; end
                        3'b000:  begin m_ctl_we[2] = 1'b1; m_ctl_wd[2] = sh1_mach(w_rdat); end
                        3'b001:  begin m_ctl_we[1] = 1'b1; m_ctl_wd[1] = w_rdat; end
                        default: begin m_ctl_we[0] = 1'b1; m_ctl_wd[0] = w_rdat; end
                    endcase
                end
                K_ST, K_PUSH, K_STSLM: begin
                    ma_s   = !r_mflt && !r_monc && !r_marr;
                end
                K_MAC1: begin
                    m_g1_we = 1'b1; m_g1_wi = r_mpidx; m_g1_wd = r_mpval;
                end
                K_MAC2: begin                                   // MACH/MACL: r_macp
                    m_g1_we = 1'b1; m_g1_wi = r_mpidx; m_g1_wd = r_mpval;
                    ma_setmm = 1'b1;
                end
                K_MUL: begin
                    unique case (r_mmop)
                        3'd2, 3'd3: begin
                            m_ctl_we[2] = 1'b1; m_ctl_wd[2] = w_prod[63:32];
                            m_ctl_we[1] = 1'b1; m_ctl_wd[1] = w_prod[31:0];
                        end
                        default: begin m_ctl_we[1] = 1'b1; m_ctl_wd[1] = w_prod[31:0]; end
                    endcase
                    ma_setmm = 1'b1;
                end
                K_LDSM: begin                                   // r_mctl[1:0]: 1 MACH 2 MACL 3 both (CLRMAC)
                    m_ctl_we[2] = r_mctl[0]; m_ctl_wd[2] = sh1_mach(r_mwd);
                    m_ctl_we[1] = r_mctl[1]; m_ctl_wd[1] = r_mwd;
                end
                K_STSM: begin
                    m_g1_we = 1'b1; m_g1_wd = r_mctl[0] ? r_mach : r_macl;
                end
                K_RTE1: begin
                    ma_redirect = 1'b1;
                end
                K_RTE2: begin
                    m_ctl_we[5] = 1'b1; m_ctl_wd[5] = w_rdat & SR_MASK;
                    m_g2_we = 1'b1;
                end
                K_VEC: begin
                    ma_redirect = 1'b1;
                    ma_x        = 1'b1;
                end
                default: ;                                      // K_NONE, K_RDT
            endcase
        end
    end

    wire  [3:0]   w_mbe = be_of(r_msz, r_madr[1:0]);

    // Store data: MAC stores read MAC in MA
    wire  [31:0]  w_ma_wd = (r_mk == K_STSLM) ? (r_mctl[0] ? r_mach : r_macl) : r_mwd;
    wire  [31:0]  w_ma_lanes = wdat_of(r_msz, w_ma_wd);       // store data on its lanes

    //-----------------------------------------------------------------------------------
    // Register reads for EX, with this clock's MA writes forwarded
    //-----------------------------------------------------------------------------------
    // FAST: from registers alone. The kind of MA decides, not its end, since EX counts only
    // at the slot's end, when the MA is done; and load data is never forwarded, since w_lu
    // splits every slot whose EX would need it. So the cache isn't in EX's paths.
    wire          x_g2_we = w_ma_act && ((r_mk == K_LD && r_mpst) || r_mk == K_LDC || r_mk == K_RTE2);
    wire          x_g1_mp = r_mk == K_MAC1 || r_mk == K_MAC2;
    wire          x_g1_we = w_ma_act && (x_g1_mp || r_mk == K_STSM);
    wire  [3:0]   x_g1_wi = x_g1_mp ? r_mpidx : r_mreg;
    wire  [31:0]  x_g1_wd = x_g1_mp ? r_mpval : r_mctl[0] ? r_mach : r_macl;
    function automatic logic [31:0] rf(input logic [3:0] i);
        if (FAST) begin
            if (x_g2_we && r_mpidx == i) return r_mpval;
            if (x_g1_we && x_g1_wi == i) return x_g1_wd;
        end else begin
            if (m_g2_we && m_g2_wi == i) return m_g2_wd;
            if (m_g1_we && m_g1_wi == i) return m_g1_wd;
        end
        return r_gpr[i];
    endfunction

    //-----------------------------------------------------------------------------------
    // Load-use split (PM 7.5): the MA of a load in the slot of the next instruction's
    // EX that uses the loaded register, unless that one loads the same register without
    // reading it, or is a MAC (with FAST a MAC that uses the register splits it too: one
    // state more than the manual's)
    //-----------------------------------------------------------------------------------
    assign w_lu = r_mv && r_mld && r_ev && (r_ek == 4'd0) && (r_eseq == SEQ_NONE) &&
                  (r_emac ? FAST && (r_mldr == {1'b0, r_eir[11:8]} || r_mldr == {1'b0, r_eir[7:4]})
                          : r_euse[r_mldr]) &&
                  !(r_eisld && r_eldd == r_mldr && !r_erd[r_mldr]);

    //-----------------------------------------------------------------------------------
    // Slot end
    //-----------------------------------------------------------------------------------
    // w_fdo, the fetch's bus request, is the same on every fabric clock of an SH-2 clock:
    // it must not carry i_ce, which would start the cache, arbiter and MAC paths at a
    // register that toggles every clock and cost D7 its two clocks (multicycle 2).
    logic         w_fdo;                    // the fetch bus cycle is on this SH-2 clock
    always_comb begin
        w_slot_end = 1'b0;
        w_fdo      = 1'b0;
        if (w_run) begin
            if (!r_ph && r_mv) begin
                w_slot_end = i_ce && w_ma_done && !(w_fbus || w_lu);
            end else begin
                w_fdo      = w_fbus;
                w_slot_end = i_ce && (w_fbus ? i_bus_ready : 1'b1);
            end
        end
    end
    wire          w_ma_split = w_ma_done && !w_slot_end;   // MA done, the slot goes on

    //-----------------------------------------------------------------------------------
    // EX stage
    //-----------------------------------------------------------------------------------
    wire  [15:0]  ir     = r_eir;
    wire  [3:0]   f_n    = ir[11:8];
    wire  [3:0]   f_m    = ir[7:4];
    // always_comb, not continuous assigns: rf() reads the MA write ports and r_gpr,
    // which an assign is not sensitive to (only to rf's argument), so Questa kept a
    // stale value when a load's result arrived (ss_tb stored 0, VER-061).
    logic [31:0]  v_rn, v_rm, v_r0, v_r15;
    always_comb begin
        v_rn  = rf(f_n);
        v_rm  = rf(f_m);
        v_r0  = rf(4'd0);
        v_r15 = rf(4'd15);
    end
    wire  [31:0]  v_imm8 = {24'h0, ir[7:0]};
    wire  [31:0]  v_sim8 = {{24{ir[7]}}, ir[7:0]};
    wire  [31:0]  v_pc4  = r_epc + 32'd4;
    // PC-relative base: the instruction + 4, or in a delay slot the target + 2 (PM 6.33)
    wire  [31:0]  v_prel = r_eslot ? (r_stgt + 32'd2) : v_pc4;
    wire  [31:0]  v_pcl  = {v_prel[31:2], 2'b00};
    wire  [31:0]  v_bt8  = v_pc4 + {{23{ir[7]}}, ir[7:0], 1'b0};
    wire  [31:0]  v_bt12 = v_pc4 + {{19{ir[11]}}, ir[11:0], 1'b0};
    wire          v_t    = r_sr[0];
    wire  [31:0]  v_add  = v_rn + v_rm;
    wire  [31:0]  v_sub  = v_rn - v_rm;
    wire  [31:0]  v_xor  = v_rn ^ v_rm;
    wire  [32:0]  v_addc = {1'b0, v_rn} + {1'b0, v_rm} + {32'h0, v_t};
    wire  [32:0]  v_subc = {1'b0, v_rn} - {1'b0, v_rm} - {32'h0, v_t};
    wire  [32:0]  v_negc = 33'h0 - {1'b0, v_rm} - {32'h0, v_t};

    // DIV1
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

    // SHAD, SHLD: both ways are a shift right by 32 less Rm's low five bits, of Rn above zeros
    // (left) or of the bits that come in above Rn (right). One place first, then 31 less them.
    wire  [62:0]  w_dshx = v_rm[31] ? {{32{v_rn[31] && !ir[0]}}, v_rn[31:1]} : {v_rn, 31'h0};
    wire  [31:0]  w_dsh  = 32'(w_dshx >> ~v_rm[4:0]);

    // EX results
    logic         e_mv;                     // the micro-operation has an MA
    mak_t         e_mk;
    logic         e_mmem, e_mwe, e_mpst, e_mmult, e_mld;
    logic [31:0]  e_madr, e_mwd, e_mpval;
    logic [1:0]   e_msz;
    logic [3:0]   e_mreg, e_mpidx;
    logic [2:0]   e_mctl, e_mmm, e_mmop;
    logic [4:0]   e_mldr;
    logic         e_miack;
    logic         e_mul;                    // latch multiply operands
    logic signed [32:0] e_mula, e_mulb;
    logic         e_br;                     // redirect the fetch to e_tgt
    logic [31:0]  e_tgt;
    logic         e_squash;                 // discard ID and the fetch buffer
    logic         e_hold;                   // BT/S, BF/S taken: hold the slot in ID
    logic         e_stgt;                   // the next instruction is a slot with target e_tgt
    logic         e_sleep;

    always_comb begin
        logic [1:0] sz;
        e_g_we = 1'b0; e_g_wi = f_n; e_g_wd = '0;
        e_ctl_we = '0;
        e_ctl_wd = '{default: 32'd0};
        e_mv = 1'b0; e_mk = K_NONE; e_mmem = 1'b0; e_mwe = 1'b0; e_mpst = 1'b0;
        e_mmult = 1'b0; e_mld = 1'b0; e_madr = '0; e_mwd = '0; e_mpval = '0;
        e_msz = 2'd2; e_mreg = f_n; e_mpidx = f_n; e_mctl = '0; e_mmm = '0; e_mmop = '0;
        e_mldr = {1'b0, f_n}; e_miack = 1'b0;
        e_mul = 1'b0; e_mula = '0; e_mulb = '0;
        e_br = 1'b0; e_tgt = '0; e_squash = 1'b0; e_hold = 1'b0; e_stgt = 1'b0;
        e_sleep = 1'b0;
        sz = ir[1:0];

        if (r_ev && r_eseq == SEQ_TRAP) begin
            // TRAPA, illegal, slot illegal: EX EX MA MA MA EX EX (PM 7.7.6)
            unique case (r_ek)
                4'd1: begin e_mv = 1; e_mk = K_PUSH; e_mmem = 1; e_mwe = 1;
                            e_madr = v_r15 - 32'd4; e_mwd = r_sr; end
                4'd2: begin e_mv = 1; e_mk = K_PUSH; e_mmem = 1; e_mwe = 1;
                            e_madr = v_r15 - 32'd8; e_mwd = r_xpc; end
                4'd3: begin e_mv = 1; e_mk = K_VEC; e_mmem = 1; end
                4'd5: begin e_g_we = 1; e_g_wi = 4'd15; e_g_wd = v_r15 - 32'd8; end
                default: ;
            endcase
        end else if (r_ev && r_eseq == SEQ_INT) begin
            // Interrupt, address error: EX EX MA MA EX MA EX EX (PM 7.7.7)
            unique case (r_ek)
                4'd1: begin e_mv = 1; e_mk = K_PUSH; e_mmem = 1; e_mwe = 1;
                            e_madr = v_r15 - 32'd4; e_mwd = r_sr; end
                4'd2: begin e_mv = 1; e_mk = K_PUSH; e_mmem = 1; e_mwe = 1;
                            e_madr = v_r15 - 32'd8; e_mwd = r_xpc; end
                4'd4: begin e_mv = 1; e_mk = K_VEC; e_mmem = 1;
                            e_miack = r_xint && !r_xnmi && !r_xmod && i_vecmd; end
                4'd5: begin e_g_we = 1; e_g_wi = 4'd15; e_g_wd = v_r15 - 32'd8; end
                4'd6: if (r_xint) begin
                          e_ctl_we[5] = 1; e_ctl_wd[5] = {r_sr[31:8], r_xlvl, r_sr[3:0]};
                      end
                default: ;
            endcase
        end else if (r_ev) begin
            priority casez (ir)      // MOV Rm,Rn and MOVA before their groups
                //----------------------------------------------------------- data transfer
                16'b0110_????_????_0011: if (r_ek == 0) begin                // MOV Rm,Rn
                    e_g_we = 1; e_g_wd = v_rm; end
                16'b1110_????_????_????: if (r_ek == 0) begin                // MOV #imm,Rn
                    e_g_we = 1; e_g_wd = v_sim8; end
                16'b1001_????_????_????: if (r_ek == 0) begin                // MOV.W @(d,PC),Rn
                    e_mv = 1; e_mk = K_LD; e_mmem = 1; e_mld = 1; e_msz = 1;
                    e_madr = v_prel + {23'h0, ir[7:0], 1'b0}; end
                16'b1101_????_????_????: if (r_ek == 0) begin                // MOV.L @(d,PC),Rn
                    e_mv = 1; e_mk = K_LD; e_mmem = 1; e_mld = 1;
                    e_madr = v_pcl + {22'h0, ir[7:0], 2'b00}; end
                16'b1100_0111_????_????: if (r_ek == 0) begin                // MOVA
                    e_g_we = 1; e_g_wi = 0; e_g_wd = v_pcl + {22'h0, ir[7:0], 2'b00}; end
                16'b0110_????_????_00??: if (r_ek == 0) begin                // MOV.x @Rm,Rn
                    e_mv = 1; e_mk = K_LD; e_mmem = 1; e_mld = 1; e_msz = sz;
                    e_madr = v_rm; end
                16'b0010_????_????_00??: if (r_ek == 0) begin                // MOV.x Rm,@Rn
                    e_mv = 1; e_mk = K_ST; e_mmem = 1; e_mwe = 1; e_msz = sz;
                    e_madr = v_rn; e_mwd = v_rm; end
                16'b0010_????_????_01??: if (r_ek == 0) begin                // MOV.x Rm,@-Rn / DIV0S
                    if (sz != 2'b11) begin
                        e_mv = 1; e_mk = K_ST; e_mmem = 1; e_mwe = 1; e_msz = sz;
                        e_madr = v_rn - sz_bytes(sz); e_mwd = v_rm;
                        e_g_we = 1; e_g_wd = v_rn - sz_bytes(sz);
                    end else begin
                        e_ctl_we[5] = 1;
                        e_ctl_wd[5] = {r_sr[31:10], v_rm[31], v_rn[31], r_sr[7:1],
                                       v_rm[31] ^ v_rn[31]};
                    end
                end
                16'b0110_????_????_01??: if (r_ek == 0) begin                // MOV.x @Rm+,Rn / NOT
                    if (sz != 2'b11) begin
                        e_mv = 1; e_mk = K_LD; e_mmem = 1; e_mld = 1; e_msz = sz;
                        e_madr = v_rm;
                        e_mpst = (f_n != f_m); e_mpidx = f_m; e_mpval = v_rm + sz_bytes(sz);
                    end else begin
                        e_g_we = 1; e_g_wd = ~v_rm;
                    end
                end
                16'b0001_????_????_????: if (r_ek == 0) begin                // MOV.L Rm,@(d,Rn)
                    e_mv = 1; e_mk = K_ST; e_mmem = 1; e_mwe = 1;
                    e_madr = v_rn + {26'h0, ir[3:0], 2'b00}; e_mwd = v_rm; end
                16'b1000_0000_????_????: if (r_ek == 0) begin                // MOV.B R0,@(d,Rn)
                    e_mv = 1; e_mk = K_ST; e_mmem = 1; e_mwe = 1; e_msz = 0;
                    e_madr = v_rm + {28'h0, ir[3:0]}; e_mwd = v_r0; end
                16'b1000_0001_????_????: if (r_ek == 0) begin                // MOV.W R0,@(d,Rn)
                    e_mv = 1; e_mk = K_ST; e_mmem = 1; e_mwe = 1; e_msz = 1;
                    e_madr = v_rm + {27'h0, ir[3:0], 1'b0}; e_mwd = v_r0; end
                16'b0101_????_????_????: if (r_ek == 0) begin                // MOV.L @(d,Rm),Rn
                    e_mv = 1; e_mk = K_LD; e_mmem = 1; e_mld = 1;
                    e_madr = v_rm + {26'h0, ir[3:0], 2'b00}; end
                16'b1000_0100_????_????: if (r_ek == 0) begin                // MOV.B @(d,Rm),R0
                    e_mv = 1; e_mk = K_LD; e_mmem = 1; e_mld = 1; e_msz = 0;
                    e_mreg = 0; e_mldr = 0; e_madr = v_rm + {28'h0, ir[3:0]}; end
                16'b1000_0101_????_????: if (r_ek == 0) begin                // MOV.W @(d,Rm),R0
                    e_mv = 1; e_mk = K_LD; e_mmem = 1; e_mld = 1; e_msz = 1;
                    e_mreg = 0; e_mldr = 0; e_madr = v_rm + {27'h0, ir[3:0], 1'b0}; end
                16'b0000_????_????_01??: begin                               // MOV.x Rm,@(R0,Rn) / MUL.L
                    if (sz != 2'b11) begin
                        if (r_ek == 0) begin
                            e_mv = 1; e_mk = K_ST; e_mmem = 1; e_mwe = 1; e_msz = sz;
                            e_madr = v_rn + v_r0; e_mwd = v_rm;
                        end
                    end else begin                                          // MUL.L: MA MA
                        e_mv = 1;
                        if (r_ek == 0) begin
                            e_mul = 1; e_mula = {v_rn[31], v_rn}; e_mulb = {v_rm[31], v_rm};
                        end
                        if (FAST || r_ek != 0) begin
                            e_mk = K_MUL; e_mmult = 1; e_mmm = MM_L; e_mmop = 3'd4;
                        end
                    end
                end
                16'b0000_????_????_11??: begin                               // MOV.x @(R0,Rm),Rn / MAC.L
                    if (sz != 2'b11) begin
                        if (r_ek == 0) begin
                            e_mv = 1; e_mk = K_LD; e_mmem = 1; e_mld = 1; e_msz = sz;
                            e_madr = v_rm + v_r0;
                        end
                    end else if (r_ek == 0) begin                           // MAC.L
                        e_mv = 1; e_mk = K_MAC1; e_mmem = 1; e_msz = 2;
                        e_madr = v_rn; e_mpidx = f_n; e_mpval = v_rn + 32'd4;
                    end else begin
                        e_mv = 1; e_mk = K_MAC2; e_mmem = 1; e_msz = 2; e_mmult = 1;
                        e_mmm = MM_L; e_madr = v_rm; e_mpidx = f_m; e_mpval = v_rm + 32'd4;
                    end
                end
                16'b1100_00??_????_????: if (r_ek == 0) begin                // MOV.x R0,@(d,GBR)
                    e_mv = 1; e_mk = K_ST; e_mmem = 1; e_mwe = 1; e_msz = ir[9:8];
                    e_mwd = v_r0; e_madr = r_gbr + (v_imm8 << ir[9:8]); end
                16'b1100_01??_????_????: if (r_ek == 0) begin                // MOV.x @(d,GBR),R0
                    e_mv = 1; e_mk = K_LD; e_mmem = 1; e_mld = 1; e_msz = ir[9:8];
                    e_mreg = 0; e_mldr = 0; e_madr = r_gbr + (v_imm8 << ir[9:8]); end
                16'b0000_????_0010_1001: if (r_ek == 0) begin                // MOVT
                    e_g_we = 1; e_g_wd = {31'h0, v_t}; end
                16'b0110_????_????_1000: if (r_ek == 0) begin                // SWAP.B
                    e_g_we = 1; e_g_wd = {v_rm[31:16], v_rm[7:0], v_rm[15:8]}; end
                16'b0110_????_????_1001: if (r_ek == 0) begin                // SWAP.W
                    e_g_we = 1; e_g_wd = {v_rm[15:0], v_rm[31:16]}; end
                16'b0010_????_????_1101: if (r_ek == 0) begin                // XTRCT
                    e_g_we = 1; e_g_wd = {v_rm[15:0], v_rn[31:16]}; end
                //-------------------------------------------------------------- arithmetic
                16'b0011_????_????_1100: if (r_ek == 0) begin                // ADD
                    e_g_we = 1; e_g_wd = v_add; end
                16'b0111_????_????_????: if (r_ek == 0) begin                // ADD #imm
                    e_g_we = 1; e_g_wd = v_rn + v_sim8; end
                16'b0011_????_????_1110: if (r_ek == 0) begin                // ADDC
                    e_g_we = 1; e_g_wd = v_addc[31:0];
                    e_ctl_we[5] = 1; e_ctl_wd[5] = {r_sr[31:1], v_addc[32]}; end
                16'b0011_????_????_1111: if (r_ek == 0) begin                // ADDV
                    e_g_we = 1; e_g_wd = v_add; e_ctl_we[5] = 1;
                    e_ctl_wd[5] = {r_sr[31:1], (v_rn[31] == v_rm[31]) && (v_add[31] != v_rn[31])}; end
                16'b0011_????_????_1000: if (r_ek == 0) begin                // SUB
                    e_g_we = 1; e_g_wd = v_sub; end
                16'b0011_????_????_1010: if (r_ek == 0) begin                // SUBC
                    e_g_we = 1; e_g_wd = v_subc[31:0];
                    e_ctl_we[5] = 1; e_ctl_wd[5] = {r_sr[31:1], v_subc[32]}; end
                16'b0011_????_????_1011: if (r_ek == 0) begin                // SUBV
                    e_g_we = 1; e_g_wd = v_sub; e_ctl_we[5] = 1;
                    e_ctl_wd[5] = {r_sr[31:1], (v_rn[31] != v_rm[31]) && (v_sub[31] != v_rn[31])}; end
                16'b0110_????_????_1011: if (r_ek == 0) begin                // NEG
                    e_g_we = 1; e_g_wd = 32'h0 - v_rm; end
                16'b0110_????_????_1010: if (r_ek == 0) begin                // NEGC
                    e_g_we = 1; e_g_wd = v_negc[31:0];
                    e_ctl_we[5] = 1; e_ctl_wd[5] = {r_sr[31:1], v_negc[32]}; end
                16'b0011_????_????_0000: if (r_ek == 0) begin                // CMP/EQ
                    e_ctl_we[5] = 1; e_ctl_wd[5] = {r_sr[31:1], v_rn == v_rm}; end
                16'b0011_????_????_0010: if (r_ek == 0) begin                // CMP/HS
                    e_ctl_we[5] = 1; e_ctl_wd[5] = {r_sr[31:1], v_rn >= v_rm}; end
                16'b0011_????_????_0011: if (r_ek == 0) begin                // CMP/GE
                    e_ctl_we[5] = 1; e_ctl_wd[5] = {r_sr[31:1], $signed(v_rn) >= $signed(v_rm)}; end
                16'b0011_????_????_0110: if (r_ek == 0) begin                // CMP/HI
                    e_ctl_we[5] = 1; e_ctl_wd[5] = {r_sr[31:1], v_rn > v_rm}; end
                16'b0011_????_????_0111: if (r_ek == 0) begin                // CMP/GT
                    e_ctl_we[5] = 1; e_ctl_wd[5] = {r_sr[31:1], $signed(v_rn) > $signed(v_rm)}; end
                16'b0100_????_0001_0101: if (r_ek == 0) begin                // CMP/PL
                    e_ctl_we[5] = 1; e_ctl_wd[5] = {r_sr[31:1], $signed(v_rn) > 0}; end
                16'b0100_????_0001_0001: if (r_ek == 0) begin                // CMP/PZ
                    e_ctl_we[5] = 1; e_ctl_wd[5] = {r_sr[31:1], !v_rn[31]}; end
                16'b0010_????_????_1100: if (r_ek == 0) begin                // CMP/STR
                    e_ctl_we[5] = 1;
                    e_ctl_wd[5] = {r_sr[31:1], (v_xor[31:24] == 0) || (v_xor[23:16] == 0) ||
                                               (v_xor[15:8] == 0)  || (v_xor[7:0] == 0)}; end
                16'b1000_1000_????_????: if (r_ek == 0) begin                // CMP/EQ #imm,R0
                    e_ctl_we[5] = 1; e_ctl_wd[5] = {r_sr[31:1], v_r0 == v_sim8}; end
                16'b0000_0000_0001_1001: if (r_ek == 0) begin                // DIV0U
                    e_ctl_we[5] = 1; e_ctl_wd[5] = {r_sr[31:10], 2'b00, r_sr[7:1], 1'b0}; end
                16'b0011_????_????_0100: if (r_ek == 0) begin                // DIV1
                    e_g_we = 1; e_g_wd = w_div_rn; e_ctl_we[5] = 1;
                    e_ctl_wd[5] = {r_sr[31:9], w_div_q, r_sr[7:1], w_div_q == r_sr[9]}; end
                16'b0011_????_????_1101,                                     // DMULS.L
                16'b0011_????_????_0101: begin                               // DMULU.L: MA MA
                    e_mv = 1;
                    if (r_ek == 0) begin
                        e_mul = 1;
                        e_mula = {ir[3] & v_rn[31], v_rn};
                        e_mulb = {ir[3] & v_rm[31], v_rm};
                    end
                    if (FAST || r_ek != 0) begin
                        e_mk = K_MUL; e_mmult = 1; e_mmm = MM_L;
                        e_mmop = ir[3] ? 3'd2 : 3'd3;
                    end
                end
                16'b0100_????_0001_0000: if (r_ek == 0) begin                // DT
                    e_g_we = 1; e_g_wd = v_rn - 32'd1;
                    e_ctl_we[5] = 1; e_ctl_wd[5] = {r_sr[31:1], v_rn == 32'd1}; end
                16'b0110_????_????_1110: if (r_ek == 0) begin                // EXTS.B
                    e_g_we = 1; e_g_wd = {{24{v_rm[7]}}, v_rm[7:0]}; end
                16'b0110_????_????_1111: if (r_ek == 0) begin                // EXTS.W
                    e_g_we = 1; e_g_wd = {{16{v_rm[15]}}, v_rm[15:0]}; end
                16'b0110_????_????_1100: if (r_ek == 0) begin                // EXTU.B
                    e_g_we = 1; e_g_wd = {24'h0, v_rm[7:0]}; end
                16'b0110_????_????_1101: if (r_ek == 0) begin                // EXTU.W
                    e_g_we = 1; e_g_wd = {16'h0, v_rm[15:0]}; end
                16'b0100_????_????_1111: begin                               // MAC.W
                    if (r_ek == 0) begin
                        e_mv = 1; e_mk = K_MAC1; e_mmem = 1; e_msz = 1;
                        e_madr = v_rn; e_mpidx = f_n; e_mpval = v_rn + 32'd2;
                    end else begin
                        e_mv = 1; e_mk = K_MAC2; e_mmem = 1; e_msz = 1; e_mmult = 1;
                        e_mmm = MM_W; e_madr = v_rm; e_mpidx = f_m; e_mpval = v_rm + 32'd2;
                    end
                end
                16'b0010_????_????_1111,                                     // MULS.W
                16'b0010_????_????_1110: if (r_ek == 0) begin                // MULU.W
                    e_mv = 1; e_mk = K_MUL; e_mmult = 1; e_mmm = MM_W; e_mul = 1;
                    e_mmop = ir[0] ? 3'd0 : 3'd1;
                    e_mula = ir[0] ? {{17{v_rn[15]}}, v_rn[15:0]} : {17'h0, v_rn[15:0]};
                    e_mulb = ir[0] ? {{17{v_rm[15]}}, v_rm[15:0]} : {17'h0, v_rm[15:0]};
                end
                //------------------------------------------------------------------- logic
                16'b0010_????_????_1001: if (r_ek == 0) begin                // AND
                    e_g_we = 1; e_g_wd = v_rn & v_rm; end
                16'b0010_????_????_1011: if (r_ek == 0) begin                // OR
                    e_g_we = 1; e_g_wd = v_rn | v_rm; end
                16'b0010_????_????_1010: if (r_ek == 0) begin                // XOR
                    e_g_we = 1; e_g_wd = v_xor; end
                16'b0010_????_????_1000: if (r_ek == 0) begin                // TST
                    e_ctl_we[5] = 1; e_ctl_wd[5] = {r_sr[31:1], (v_rn & v_rm) == 0}; end
                16'b1100_10??_????_????: if (r_ek == 0) begin                // TST/AND/XOR/OR #imm,R0
                    if (ir[9:8] == 2'b00) begin
                        e_ctl_we[5] = 1; e_ctl_wd[5] = {r_sr[31:1], (v_r0 & v_imm8) == 0};
                    end else begin
                        e_g_we = 1; e_g_wi = 0;
                        unique case (ir[9:8])
                            2'b01:   e_g_wd = v_r0 & v_imm8;
                            2'b10:   e_g_wd = v_r0 ^ v_imm8;
                            default: e_g_wd = v_r0 | v_imm8;
                        endcase
                    end
                end
                16'b1100_11??_????_????: begin                               // x.B #imm,@(R0,GBR)
                    if (r_ek == 0) begin                                     // EX MA EX MA
                        e_mv = 1; e_mk = K_RDT; e_mmem = 1; e_msz = 0; e_madr = r_gbr + v_r0;
                    end else if (r_ek == 2) begin
                        e_mv = 1;
                        if (ir[9:8] == 2'b00) begin                         // TST.B: no write
                            e_ctl_we[5] = 1;
                            e_ctl_wd[5] = {r_sr[31:1], (r_tmp & ir[7:0]) == 8'h0};
                        end else begin
                            e_mk = K_ST; e_mmem = 1; e_mwe = 1; e_msz = 0;
                            e_madr = r_gbr + v_r0;
                            unique case (ir[9:8])
                                2'b01:   e_mwd = {24'h0, r_tmp & ir[7:0]};
                                2'b10:   e_mwd = {24'h0, r_tmp ^ ir[7:0]};
                                default: e_mwd = {24'h0, r_tmp | ir[7:0]};
                            endcase
                        end
                    end
                end
                16'b0100_????_0001_1011: begin                               // TAS.B
                    if (r_ek == 0) begin
                        e_mv = 1; e_mk = K_RDT; e_mmem = 1; e_msz = 0; e_madr = v_rn;
                    end else if (r_ek == 2) begin
                        e_ctl_we[5] = 1; e_ctl_wd[5] = {r_sr[31:1], r_tmp == 8'h00};
                        e_mv = 1; e_mk = K_ST; e_mmem = 1; e_mwe = 1; e_msz = 0;
                        e_madr = v_rn; e_mwd = {24'h0, r_tmp | 8'h80};
                    end
                end
                //------------------------------------------------------------------ shifts
                16'b0100_????_00?0_0?0?: if (r_ek == 0) begin                // SHLL SHLR ROTL ROTR
                    e_g_we = 1; e_ctl_we[5] = 1; e_ctl_wd[5] = r_sr;         // ROTCL ROTCR SHAL SHAR
                    unique case ({ir[5], ir[2], ir[0]})
                        3'b000, 3'b100: begin                                   // SHLL, SHAL
                            e_g_wd = {v_rn[30:0], 1'b0}; e_ctl_wd[5][0] = v_rn[31]; end
                        3'b001: begin                                           // SHLR
                            e_g_wd = {1'b0, v_rn[31:1]}; e_ctl_wd[5][0] = v_rn[0]; end
                        3'b101: begin                                           // SHAR
                            e_g_wd = {v_rn[31], v_rn[31:1]}; e_ctl_wd[5][0] = v_rn[0]; end
                        3'b010: begin                                           // ROTL
                            e_g_wd = {v_rn[30:0], v_rn[31]}; e_ctl_wd[5][0] = v_rn[31]; end
                        3'b011: begin                                           // ROTR
                            e_g_wd = {v_rn[0], v_rn[31:1]}; e_ctl_wd[5][0] = v_rn[0]; end
                        3'b110: begin                                           // ROTCL
                            e_g_wd = {v_rn[30:0], v_t}; e_ctl_wd[5][0] = v_rn[31]; end
                        default: begin                                          // ROTCR
                            e_g_wd = {v_t, v_rn[31:1]}; e_ctl_wd[5][0] = v_rn[0]; end
                    endcase
                end
                16'b0100_????_00??_100?: if (r_ek == 0) begin                // SHLL/SHLR 2 8 16
                    e_g_we = 1;
                    unique case (ir[5:4])
                        2'b00:   e_g_wd = ir[0] ? (v_rn >> 2)  : (v_rn << 2);
                        2'b01:   e_g_wd = ir[0] ? (v_rn >> 8)  : (v_rn << 8);
                        default: e_g_wd = ir[0] ? (v_rn >> 16) : (v_rn << 16);
                    endcase
                end
                16'b0100_????_????_110?: if (DSHIFT && r_ek == 0) begin      // SHAD, SHLD Rm,Rn: left by Rm's low five bits;
                    e_g_we = 1;                                              // Rm < 0: right by 32 less them, 1 to 32
                    e_g_wd = w_dsh;
                end
                //---------------------------------------------------------------- branches
                16'b1000_1???_????_????: if (r_ek == 0) begin                // BT BF BT/S BF/S
                    if (v_t == !ir[9]) begin                                 // taken
                        e_br = 1; e_tgt = v_bt8;
                        if (ir[10]) begin e_hold = 1; e_stgt = 1; end        // the slot runs
                        else        e_squash = 1;                            // two discarded
                    end
                end
                16'b1010_????_????_????: if (r_ek == 0) begin                // BRA
                    e_br = 1; e_tgt = v_bt12; e_stgt = 1; end
                16'b1011_????_????_????: if (r_ek == 0) begin                // BSR
                    e_br = 1; e_tgt = v_bt12; e_stgt = 1;
                    e_ctl_we[0] = 1; e_ctl_wd[0] = v_pc4; end
                16'b0000_????_00?0_0011: if (r_ek == 0) begin                // BSRF, BRAF
                    e_br = 1; e_tgt = v_pc4 + v_rn; e_stgt = 1;
                    if (!ir[5]) begin e_ctl_we[0] = 1; e_ctl_wd[0] = v_pc4; end
                end
                16'b0100_????_00?0_1011: if (r_ek == 0) begin                // JSR, JMP
                    e_br = 1; e_tgt = v_rn; e_stgt = 1;
                    if (!ir[5]) begin e_ctl_we[0] = 1; e_ctl_wd[0] = v_pc4; end
                end
                16'b0000_0000_0000_1011: if (r_ek == 0) begin                // RTS
                    e_br = 1; e_tgt = r_pr; e_stgt = 1; end
                16'b0000_0000_0010_1011: begin                               // RTE: EX MA MA
                    if (r_ek == 0) begin
                        e_mv = 1; e_mk = K_RTE1; e_mmem = 1; e_madr = v_r15;
                    end else if (r_ek == 1) begin
                        e_mv = 1; e_mk = K_RTE2; e_mmem = 1; e_madr = v_r15 + 32'd4;
                        e_mpst = 1; e_mpidx = 4'd15; e_mpval = v_r15 + 32'd8;
                    end
                end
                //---------------------------------------------------------- system control
                16'b0000_0000_00??_1000: if (r_ek == 0) begin                // CLRT SETT CLRMAC
                    if (ir[5]) begin
                        e_mv = 1; e_mk = K_LDSM; e_mmult = 1; e_mctl = 3'b011; e_mwd = '0;
                    end else begin
                        e_ctl_we[5] = 1; e_ctl_wd[5] = {r_sr[31:1], ir[4]};
                    end
                end
                16'b0000_0000_0001_1011: if (r_ek == 0) e_sleep = 1;         // SLEEP
                16'b0100_????_00??_1110: if (r_ek == 0) begin                // LDC Rm,SR/GBR/VBR
                    unique case (ir[5:4])
                        2'b00:   begin e_ctl_we[5] = 1; e_ctl_wd[5] = v_rn & SR_MASK; end
                        2'b01:   begin e_ctl_we[4] = 1; e_ctl_wd[4] = v_rn; end
                        default: begin e_ctl_we[3] = 1; e_ctl_wd[3] = v_rn; end
                    endcase
                end
                16'b0100_????_00??_1010: if (r_ek == 0) begin                // LDS Rm,MACH/MACL/PR
                    if (ir[5]) begin
                        e_ctl_we[0] = 1; e_ctl_wd[0] = v_rn;
                    end else begin
                        e_mv = 1; e_mk = K_LDSM; e_mmult = 1; e_mwd = v_rn;
                        e_mctl = ir[4] ? 3'b010 : 3'b001;
                    end
                end
                16'b0100_????_00??_0111,                                     // LDC.L @Rm+
                16'b0100_????_00??_0110: if (r_ek == 0) begin                // LDS.L @Rm+
                    e_mv = 1; e_mk = K_LDC; e_mmem = 1; e_madr = v_rn;
                    e_mctl = {ir[0], ir[5:4]};
                    e_mmult = !ir[0] && !ir[5];                              // to MACH/MACL
                    e_mld = !ir[0] && ir[5]; e_mldr = 5'd16;                 // to PR: a load
                    e_mpidx = f_n; e_mpval = v_rn + 32'd4;
                end
                16'b0000_????_00??_0010: if (r_ek == 0) begin                // STC SR/GBR/VBR,Rn
                    e_g_we = 1; e_g_wd = ctl_rd({1'b1, ir[5:4]}); end
                16'b0000_????_00??_1010: if (r_ek == 0) begin                // STS MACH/MACL/PR,Rn
                    if (ir[5]) begin
                        e_g_we = 1; e_g_wd = r_pr;
                    end else begin
                        e_mv = 1; e_mk = K_STSM; e_mmult = 1; e_mld = !FAST;   // FAST: forwarded from MACH, MACL
                        e_mctl = {2'b00, !ir[4]};
                    end
                end
                16'b0100_????_00??_0011,                                     // STC.L @-Rn
                16'b0100_????_00??_0010: if (r_ek == 0) begin                // STS.L @-Rn
                    e_g_we = 1; e_g_wd = v_rn - 32'd4;
                    e_mv = 1; e_mmem = 1; e_mwe = 1; e_madr = v_rn - 32'd4;
                    if (!ir[0] && !ir[5]) begin                              // MACH/MACL
                        e_mk = K_STSLM; e_mmult = 1; e_mctl = {2'b00, !ir[4]};
                    end else begin
                        e_mk = K_ST; e_mwd = ctl_rd({ir[0], ir[5:4]});
                    end
                end
                default: ;                                                   // NOP
            endcase
        end
    end

    // Data address error (HM 4.3.2): known in EX, taken by the next instruction to
    // reach ID (not a delay slot). Besides a misaligned access, HM table 4.6 makes these
    // on-chip accesses errors: a longword in H'FFFFFE00-FFFFFEFF, a byte in
    // H'FFFFFF00-FFFFFFFF, and TAS.B anywhere on chip (its read and its write: one error)
    // On the SH-2 the cache's areas add two (table 4.6): PC-relative addressing into the purge or
    // address array areas, and TAS.B into those or the data array area.
    wire          e_onc  = e_madr[31:9] == 23'h7F_FFFF;
    wire          e_ins  = r_eseq == SEQ_NONE;     // an instruction, not an exception
    wire          e_tas  = e_ins && ir[15:12] == 4'b0100 && ir[7:0] == 8'h1B;
    wire          e_pcr  = e_ins && (ir[15:12] == 4'b1001 || ir[15:12] == 4'b1101);
    wire  [2:0]   e_area = e_madr[31:29];
    wire          e_parr = e_area == 3'b010 || e_area == 3'b011;   // purge, address array
    wire          e_mflt = e_mmem && ((e_msz == 2'd1 && e_madr[0]) ||
                                      (e_msz == 2'd2 && e_madr[1:0] != 2'b00) ||
                                      (e_onc && e_msz == 2'd2 && !e_madr[8]) ||
                                      (e_onc && e_msz == 2'd0 && (e_madr[8] || e_tas)) ||
                                      (!SH1 && e_pcr && e_parr) ||
                                      (!SH1 && e_tas && (e_parr || e_area == 3'b110)));
    wire          e_aerr = e_mv && e_mflt;

    //-----------------------------------------------------------------------------------
    // ID: decode for the issue
    //-----------------------------------------------------------------------------------
    typedef struct packed {
        logic        ill;       // not an instruction (for this CPU)
        logic        br;        // changes the PC: slot illegal in a delay slot
        logic        trapa;
        logic        dly;       // a delayed branch (its next instruction is a slot)
        logic        noint;     // no interrupt right after it
        logic [3:0]  gap;       // slots it holds ID
        logic        isld;      // a load: its register in WB
        logic [4:0]  ldd;       // that register (16 = PR)
        logic [16:0] use_;      // registers it uses (16 = PR)
        logic [16:0] rd;        // of a load: the registers it reads
        logic        mac;       // MAC.W, MAC.L
    } dec_t;

    function automatic dec_t decode(input logic [15:0] o);
        dec_t        d;
        logic        hn, hm, r0;
        d = '0;
        d.gap = 4'd1;
        d.ill = 1'b1;
        hn = 1'b0; hm = 1'b0; r0 = 1'b0;
        unique case (o[15:12])
            4'h0: begin
                hn = 1'b1;
                hm = (o[3:2] == 2'b01) || (o[3:2] == 2'b11);
                r0 = (o[3:0] inside {4'h4, 4'h5, 4'h6, 4'hC, 4'hD, 4'hE});
                unique casez (o[7:0])
                    8'b????_0100, 8'b????_0101, 8'b????_0110: d.ill = 1'b0;     // MOV.x Rm,@(R0,Rn)
                    8'b????_1100, 8'b????_1101, 8'b????_1110: d.ill = 1'b0;     // MOV.x @(R0,Rm),Rn
                    8'b????_0111: begin d.ill = SH1; d.gap = GAP_MUL; end       // MUL.L
                    8'b????_1111: begin d.ill = SH1; d.gap = 4'd2; d.mac = 1; end // MAC.L
                    8'b0000_0010, 8'b0001_0010, 8'b0010_0010,                   // STC
                    8'b0000_1010, 8'b0001_1010, 8'b0010_1010:                   // STS
                        begin d.ill = 1'b0; d.noint = 1'b1; end
                    8'b0010_1001: d.ill = 1'b0;                                 // MOVT
                    8'b0000_0011, 8'b0010_0011: begin                          // BSRF BRAF
                        d.ill = SH1; d.br = 1; d.dly = 1; d.gap = 4'd2; end
                    8'b0000_1000, 8'b0001_1000, 8'b0010_1000,                   // CLRT SETT CLRMAC
                    8'b0000_1001, 8'b0001_1001, 8'b0001_1011:                   // NOP DIV0U SLEEP
                        if (o[11:8] == 4'h0) begin d.ill = 1'b0; hn = 1'b0; end
                    8'b0000_1011: if (o[11:8] == 4'h0) begin                    // RTS
                        d.ill = 1'b0; hn = 1'b0; d.br = 1; d.dly = 1; d.gap = 4'd2;
                        d.use_[16] = 1'b1; end
                    8'b0010_1011: if (o[11:8] == 4'h0) begin                    // RTE
                        d.ill = 1'b0; hn = 1'b0; d.br = 1; d.dly = 1; d.gap = 4'd4;
                        d.use_[15] = 1'b1; end
                    default: ;
                endcase
                if (o[7:0] == 8'h2A || (o[7:0] == 8'h03)) d.use_[16] = 1'b1; // STS PR, BSRF
                if (o[3:0] inside {4'hC, 4'hD, 4'hE} && !d.ill) begin
                    d.isld = 1'b1; d.ldd = {1'b0, o[11:8]};
                    d.rd[{1'b0, o[7:4]}] = 1'b1; d.rd[0] = 1'b1;
                end
            end
            4'h1: begin d.ill = 1'b0; hn = 1; hm = 1; end                     // MOV.L Rm,@(d,Rn)
            4'h2: begin
                hn = 1; hm = 1;
                d.ill = (o[3:0] == 4'h3);
                if (o[3:0] == 4'hF || o[3:0] == 4'hE) d.ill = 1'b0;               // MULS.W MULU.W
            end
            4'h3: begin
                hn = 1; hm = 1;
                d.ill = (o[3:0] == 4'h1) || (o[3:0] == 4'h9) ||
                        (SH1 && (o[3:0] == 4'h5 || o[3:0] == 4'hD));
                if (o[3:0] == 4'h5 || o[3:0] == 4'hD) d.gap = GAP_MUL;               // DMULx.L
            end
            4'h4: begin
                hn = 1;
                if (o[3:0] == 4'hF) begin                                       // MAC.W
                    d.ill = 1'b0; hm = 1; d.gap = 4'd2; d.mac = 1'b1;
                end else if (o[3:1] == 3'b110) begin                            // SHAD SHLD
                    d.ill = !DSHIFT || SH1; hm = DSHIFT && !SH1;
                end else begin
                    unique casez (o[7:0])
                        8'b0000_0000, 8'b0000_0001, 8'b0000_0100, 8'b0000_0101,
                        8'b0000_1000, 8'b0000_1001, 8'b0001_0001, 8'b0001_0101,
                        8'b0001_1000, 8'b0001_1001, 8'b0010_0000, 8'b0010_0001,
                        8'b0010_0100, 8'b0010_0101, 8'b0010_1000, 8'b0010_1001:
                            d.ill = 1'b0;                                       // shifts, CMP/PZ/PL
                        8'b0001_0000: d.ill = SH1;                              // DT
                        8'b0001_1011: begin d.ill = 1'b0; d.gap = 4'd4; end     // TAS.B
                        8'b0000_1011, 8'b0010_1011: begin                       // JSR JMP
                            d.ill = 1'b0; d.br = 1; d.dly = 1; d.gap = 4'd2;
                            if (!o[5]) d.use_[16] = 1'b1; end
                        8'b00??_1110: if (o[5:4] != 2'b11) begin                // LDC Rm
                            d.ill = 1'b0; d.noint = 1'b1; end
                        8'b00??_1010: if (o[5:4] != 2'b11) begin                // LDS Rm
                            d.ill = 1'b0; d.noint = 1'b1;
                            if (o[5]) d.use_[16] = 1'b1; end
                        8'b00??_0111: if (o[5:4] != 2'b11) begin                // LDC.L
                            d.ill = 1'b0; d.noint = 1'b1; d.gap = 4'd3; end
                        8'b00??_0110: if (o[5:4] != 2'b11) begin                // LDS.L
                            d.ill = 1'b0; d.noint = 1'b1;
                            if (o[5]) begin d.isld = 1'b1; d.ldd = 5'd16;
                                            d.rd[{1'b0, o[11:8]}] = 1'b1; end
                        end
                        8'b00??_0011: if (o[5:4] != 2'b11) begin                // STC.L
                            d.ill = 1'b0; d.noint = 1'b1; d.gap = 4'd2; end
                        8'b00??_0010: if (o[5:4] != 2'b11) begin                // STS.L
                            d.ill = 1'b0; d.noint = 1'b1;
                            if (o[5]) d.use_[16] = 1'b1; end
                        default: ;
                    endcase
                end
            end
            4'h5: begin d.ill = 1'b0; hn = 1; hm = 1;                         // MOV.L @(d,Rm),Rn
                        d.isld = 1'b1; d.ldd = {1'b0, o[11:8]}; d.rd[{1'b0, o[7:4]}] = 1'b1; end
            4'h6: begin d.ill = 1'b0; hn = 1; hm = 1;
                        if (o[3:0] inside {4'h0, 4'h1, 4'h2, 4'h4, 4'h5, 4'h6}) begin
                            d.isld = 1'b1; d.ldd = {1'b0, o[11:8]}; d.rd[{1'b0, o[7:4]}] = 1'b1;
                        end
                  end
            4'h7, 4'hE: begin d.ill = 1'b0; hn = 1; end
            4'h9, 4'hD: begin d.ill = 1'b0; hn = 1;
                              d.isld = 1'b1; d.ldd = {1'b0, o[11:8]}; end
            4'h8: begin
                unique case (o[11:8])
                    4'h0, 4'h1: begin d.ill = 1'b0; r0 = 1; d.use_[{1'b0, o[7:4]}] = 1'b1; end
                    4'h4, 4'h5: begin d.ill = 1'b0; r0 = 1; d.use_[{1'b0, o[7:4]}] = 1'b1;
                                      d.isld = 1'b1; d.ldd = 5'd0; d.rd[{1'b0, o[7:4]}] = 1'b1; end
                    4'h8:       begin d.ill = 1'b0; r0 = 1; end
                    4'h9, 4'hB: begin d.ill = 1'b0; d.br = 1; end           // BT BF
                    4'hD, 4'hF: begin d.ill = SH1; d.br = 1; end            // BT/S BF/S
                    default: ;
                endcase
            end
            4'hA: begin d.ill = 1'b0; d.br = 1; d.dly = 1; d.gap = 4'd2; end  // BRA
            4'hB: begin d.ill = 1'b0; d.br = 1; d.dly = 1; d.gap = 4'd2;      // BSR
                        d.use_[16] = 1'b1; end
            4'hC: begin
                d.ill = 1'b0;
                if (o[11:8] == 4'h3) begin d.br = 1; d.trapa = 1; d.use_[15] = 1'b1; end
                else r0 = 1;
                if (o[11:8] inside {4'hC, 4'hD, 4'hE, 4'hF}) d.gap = 4'd3;      // x.B #imm,@(R0,GBR)
                if (o[11:8] inside {4'h4, 4'h5, 4'h6}) begin d.isld = 1'b1; d.ldd = 5'd0; end
            end
            default: ;                                                          // 1111
        endcase
        if (hn) d.use_[{1'b0, o[11:8]}] = 1'b1;
        if (hm) d.use_[{1'b0, o[7:4]}]  = 1'b1;
        if (r0) d.use_[0]       = 1'b1;
        if (d.ill) d.gap = 4'd1;
        return d;
    endfunction

    wire  dec_t   w_dd   = decode(r_dir);
    // Interrupt requests (HM 5.4): NMI, then IRL or a module by level, IRL on a tie
    wire          w_irl_ok = i_irl > r_sr[7:4];
    wire          w_mod_ok = i_mreq && (i_mlvl > r_sr[7:4]);
    wire          w_use_mod = w_mod_ok && (!w_irl_ok || i_mlvl > i_irl);
    wire          w_irq  = r_nmip || w_irl_ok || w_mod_ok;

    //-----------------------------------------------------------------------------------
    // Trace ports (read by ss/hvl/ss_sh2_trace_monitor.sv), and timing
    //-----------------------------------------------------------------------------------
    wire          w_ex_go     = w_slot_end && r_ev;
    wire          w_tri       = w_ex_go && r_ek == 4'd0 && r_eirec;
    wire          w_tri_fault = r_eflt;
    wire  [31:0]  w_tri_pc    = r_epc;
    wire  [15:0]  w_tri_ir    = r_eir;
    wire  [31:0]  w_trm_pc    = r_mpc;
    wire          w_trm_g1_we = w_run && i_ce && m_g1_we;
    wire  [3:0]   w_trm_g1_wi = m_g1_wi;
    wire  [31:0]  w_trm_g1_wd = m_g1_wd;
    // A MAC's MACH/MACL writes are traced at its MA, as the reference model has them,
    // though the registers take them on the next i_ce (r_macp). Only the bench reads
    // this, so synthesis drops its multiplier.
    logic [5:0]   t_ctl_we;
    logic [31:0]  t_ctl_wd [6];
    logic         t_lh;
    always_comb begin
        logic [65:0] q;
        logic [63:0] p;
        t_ctl_we = m_ctl_we;
        t_ctl_wd = m_ctl_wd;
        t_lh     = m_lh;
        p = 64'($signed(r_maca) * $signed(w_rd_s));
        q = f_mac(p, r_mach, r_macl, r_msz, r_sr[1]);
        if (w_ma_done && r_mk == K_MAC2) begin
            t_ctl_we[1] = 1'b1; t_ctl_wd[1] = q[31:0];
            t_ctl_we[2] = q[65]; t_ctl_wd[2] = q[63:32];
            if (SH1 && q[64]) begin                             // MACH bit 0, after MACL
                t_ctl_we[2] = 1'b1; t_ctl_wd[2] = r_mach | 32'h1; t_lh = 1'b1;
            end
        end
    end
    wire  [5:0]   w_trm_ctl_we = {6{w_run && i_ce}} & t_ctl_we;
`ifndef SYNTHESIS
    // Self-check: the accumulate written on r_macp is what the trace gave at the MA.
    logic [31:0] t_mach_q, t_macl_q;
    logic        t_mach_we_q;
    always @(posedge i_clk) if (i_rst_n && i_ce) begin
        if (w_ma_done && r_mk == K_MAC2) begin
            t_macl_q <= t_ctl_wd[1]; t_mach_q <= t_ctl_wd[2]; t_mach_we_q <= t_ctl_we[2];
        end
        if (r_macp && (w_mac_l != t_macl_q ||
                       (w_mac_hwe || (SH1 && w_mac_ovf)) != t_mach_we_q ||
                       (t_mach_we_q && w_mac_h != t_mach_q)))
            $error("hit_sh2_core: MAC accumulate %08x_%08x differs from the trace's %08x_%08x",
                   w_mac_h, w_mac_l, t_mach_q, t_macl_q);
    end
`endif
    /* verilator lint_off UNUSEDSIGNAL */  // the control-write arrays are read by the bench
    wire  [31:0]  w_trm_ctl_wd [6];
    wire  [31:0]  w_tre_ctl_wd [6];
    /* verilator lint_on UNUSEDSIGNAL */
    wire          w_trm_lh    = t_lh;
    wire          w_trm_g2_we = w_run && i_ce && m_g2_we;
    wire  [3:0]   w_trm_g2_wi = m_g2_wi;
    wire  [31:0]  w_trm_g2_wd = m_g2_wd;
    wire  [31:0]  w_tre_pc    = r_epc;
    wire          w_tre_g_we  = w_ex_go && e_g_we;
    wire  [3:0]   w_tre_g_wi  = e_g_wi;
    wire  [31:0]  w_tre_g_wd  = e_g_wd;
    wire  [5:0]   w_tre_ctl_we = {6{w_ex_go}} & e_ctl_we;
    wire          w_trs       = w_run && i_ce && ma_s;
    wire  [31:0]  w_trs_pc    = r_mpc;
    wire          w_trx       = w_run && i_ce && ma_x;
    wire          w_tm_ex     = w_tri;
    wire  [31:0]  w_tm_pc     = r_epc;
    wire          w_sleeping  = r_sleep && !r_mv && !r_ev;
    // V: an on-chip register read (address, size, the value zero-extended)
    wire          w_trv       = w_run && i_ce && w_ma_done && ma_pb && !r_mwe;
    wire  [31:0]  w_trv_adr   = r_madr;
    wire  [1:0]   w_trv_sz    = r_msz;
    wire  [31:0]  w_trv_val   = w_rd_u;
    assign w_trm_ctl_wd = t_ctl_wd;
    assign w_tre_ctl_wd = e_ctl_wd;

    //-----------------------------------------------------------------------------------
    // Bus
    //-----------------------------------------------------------------------------------
    always_comb begin
        o_bus_req = 1'b0; o_bus_we = 1'b0; o_bus_adr = '0; o_bus_be = 4'hF; o_bus_wdat = '0;
        o_bus_ifetch = 1'b0; o_bus_tas = 1'b0;
        if (r_rst != 2'd2) begin
            o_bus_req = i_rst_n;                                    // nothing while reset is held
            o_bus_adr = {28'h0, r_mrst, r_rst == 2'd1, 2'b00};    // vectors 0 and 1, or 2 and 3
        end else if (ma_req) begin
            o_bus_req  = 1'b1;
            o_bus_we   = r_mwe;
            o_bus_adr  = ma_adr;
            o_bus_be   = be_of(r_msz, ma_adr[1:0]);
            o_bus_wdat = w_ma_lanes;
            o_bus_tas  = r_mtas;
        end else if (w_fdo) begin
            o_bus_req    = 1'b1;
            o_bus_adr    = {FAST ? w_padr : r_fpc[31:2], 2'b00};
            o_bus_ifetch = 1'b1;
        end else if (FAST) begin
            o_bus_adr    = {w_padr, 2'b00};
        end
    end
    assign o_bus_ahead = FAST && w_run && !ma_req && !w_fdo && !r_sleep &&
                         (!w_pnext || (r_nok && !(r_pv && r_ptag == r_nlw)));
    // What is in the buffer and not yet used stays
    wire          w_pkeep = w_fnew && w_phit && !(w_slot_end && w_fetch);

    // Peripheral port: the MA's on-chip access
    assign o_pb_req  = ma_pb;
    assign o_pb_adr  = r_madr[8:0];
    assign o_pb_we   = r_mwe;
    assign o_pb_be   = w_mbe;
    assign o_pb_wdat = w_ma_lanes;

    //-----------------------------------------------------------------------------------
    // ID issue (at the slot end)
    //-----------------------------------------------------------------------------------
    // The instruction in ID is replaced by an exception sequence on its first slot
    logic         i_go;                     // ID issues a micro-operation this slot
    logic         i_start;                  // ... its first
    logic [1:0]   i_seq;                    // the sequence it starts (or SEQ_NONE)
    logic [7:0]   i_xvec;
    logic [31:0]  i_xpc;
    logic         i_xint, i_xnmi, i_xmod, i_xdma, i_irec, i_takenmi;
    logic [3:0]   i_xlvl;
    logic [3:0]   i_gap;
    logic         i_last;                   // the micro-operation it issues is its last
    always_comb begin
        i_go    = r_dv && !e_squash && !e_hold && !e_sleep;
        i_start = i_go && r_dk == 4'd0 && r_dseq == SEQ_NONE;
        i_seq   = SEQ_NONE; i_xvec = '0; i_xpc = r_dpc; i_xint = 1'b0; i_xnmi = 1'b0;
        i_xmod  = 1'b0; i_xdma = 1'b0;
        i_xlvl  = '0; i_irec = 1'b1; i_takenmi = 1'b0;
        i_gap   = w_dd.gap;
        if (i_start) begin
            if ((r_aerr || (w_ex_go && e_aerr)) && !r_dslot) begin
                i_seq = SEQ_INT; i_xvec = VEC_ADR; i_irec = 1'b0;
            end else if (r_dmae && !r_dslot) begin
                // DMA address error (HM table 4.1: after the CPU's, before interrupts)
                i_seq = SEQ_INT; i_xvec = VEC_DMAE; i_irec = 1'b0; i_xdma = 1'b1;
            end else if (w_irq && (r_dwake || (!r_dslot && !r_iblk))) begin
                i_seq = SEQ_INT; i_irec = 1'b0; i_xint = 1'b1;
                if (r_nmip) begin
                    i_xvec = VEC_NMI; i_xnmi = 1'b1; i_xlvl = 4'd15; i_takenmi = 1'b1;
                end else if (w_use_mod) begin
                    i_xvec = i_mvec; i_xmod = 1'b1; i_xlvl = i_mlvl;  // its VCR (HM 5.3)
                end else begin
                    i_xvec = 8'd64 + {5'h0, i_irl[3:1]};              // auto vector (HM 5.3)
                    i_xlvl = i_irl;
                end
            end else if (r_dflt) begin
                i_seq = SEQ_INT; i_xvec = VEC_ADR;                    // I record "----"
            end else if (r_dslot && (w_dd.ill || w_dd.br)) begin
                i_seq = SEQ_TRAP; i_xvec = VEC_SLOT; i_xpc = r_stgt;  // HM 4.5.3, table 4.11
            end else if (w_dd.ill) begin
                i_seq = SEQ_TRAP; i_xvec = VEC_ILL;
            end else if (w_dd.trapa) begin
                i_seq = SEQ_TRAP; i_xvec = r_dir[7:0]; i_xpc = r_dpc + 32'd2;
            end
            if (i_seq == SEQ_TRAP) i_gap = GAP_TRAP;
            if (i_seq == SEQ_INT)  i_gap = GAP_INT;
        end else begin
            i_irec = r_direc;
            i_gap  = r_dgap;
        end
        i_last = i_go && (r_dk + 4'd1 >= i_gap);
    end
    wire  [1:0]   i_eseq = i_start ? i_seq : r_dseq;
    // Fetch control during an exception sequence: TRAP-like fetch the instruction after
    // next (overrun) then stop, an interrupt stops at once; both fetch the handler in
    // the slot of their last EX
    wire  [3:0]   i_k    = i_start ? 4'd0 : r_dk;
    wire          i_fstop  = i_go && ((i_eseq == SEQ_INT && i_k == 4'd0) ||
                                      (i_eseq == SEQ_TRAP && i_k == 4'd1));
    wire          i_fflush = i_go && (i_eseq == SEQ_TRAP && i_k == 4'd0);
    wire          i_fresume = i_go && ((i_eseq == SEQ_INT && i_k == 4'd7) ||
                                       (i_eseq == SEQ_TRAP && i_k == 4'd6));

    //-----------------------------------------------------------------------------------
    // Registers
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin
        if (i_ce) r_nmiq <= i_nmi;
        o_retire <= 1'b0;
        if (!i_rst_n) begin
            r_rst <= 2'd0; r_ph <= 1'b0; r_mrst <= !i_nmi;
            for (int i = 0; i < 16; i++) r_gpr[i] <= '0;
            r_sr  <= 32'h0000_00F0;
            r_gbr <= '0; r_vbr <= '0; r_mach <= '0; r_macl <= '0; r_pr <= '0;
            r_fpc <= '0; r_ftgt <= 1'b1; r_fen <= 1'b1; r_lw <= '0; r_lwtag <= '1;
            r_pv <= 1'b0; r_ptag <= '0; r_pw <= '0; r_nok <= 1'b0; r_nlw <= '0;
            r_bv <= 1'b0; r_bir <= '0; r_bpc <= '0; r_bflt <= 1'b0;
            r_dv <= 1'b0; r_dir <= '0; r_dpc <= '0; r_dflt <= 1'b0; r_dslot <= 1'b0;
            r_dwake <= 1'b0; r_dk <= '0; r_dgap <= 4'd1; r_dseq <= SEQ_NONE; r_direc <= 1'b0;
            r_nxslot <= 1'b0; r_iblk <= 1'b0;
            r_ev <= 1'b0; r_eir <= '0; r_epc <= '0; r_ek <= '0; r_eseq <= SEQ_NONE;
            r_eslot <= 1'b0; r_eirec <= 1'b0; r_eflt <= 1'b0; r_euse <= '0; r_erd <= '0;
            r_eisld <= 1'b0; r_emac <= 1'b0; r_eldd <= '0;
            r_mv <= 1'b0; r_mk <= K_NONE; r_mmem <= 1'b0; r_mwe <= 1'b0; r_madr <= '0;
            r_msz <= '0; r_mwd <= '0; r_mflt <= 1'b0; r_monc <= 1'b0; r_mreg <= '0;
            r_marr <= 1'b0; r_mtas <= 1'b0;
            r_mctl <= '0; r_mpst <= 1'b0; r_mpidx <= '0; r_mpval <= '0; r_mmult <= 1'b0;
            r_mmm <= '0; r_mmop <= '0; r_mld <= 1'b0; r_mldr <= '0; r_mpc <= '0;
            r_miack <= 1'b0;
            r_mmbusy <= '0; r_maca <= '0; r_mula <= '0; r_mulb <= '0; r_tmp <= '0;
            r_macb <= '0; r_macp <= 1'b0; r_macsz <= '0; r_macs <= 1'b0;
            r_stgt <= '0; r_aerr <= 1'b0;
            r_xvec <= '0; r_xpc <= '0; r_xint <= 1'b0; r_xnmi <= 1'b0; r_xlvl <= '0;
            r_xmod <= 1'b0; r_xsrc <= '0; r_xdma <= 1'b0; r_dmae <= 1'b0;
            r_nmip <= 1'b0; r_sleep <= 1'b0; r_spc <= '0;
            o_pc <= '0;
        end else begin
            if (w_nmi_edge) r_nmip <= 1'b1;
            if (i_ce) begin
                //-------------------------------------------------------------- reset
                if (r_rst == 2'd0 && i_bus_ready) begin r_fpc <= i_bus_rdat; r_rst <= 2'd1; end
                if (r_rst == 2'd1 && i_bus_ready) begin r_gpr[15] <= i_bus_rdat; r_rst <= 2'd2; end

                if (r_mmbusy != 3'd0) r_mmbusy <= r_mmbusy - 3'd1;

                //-------------------------------------- fetched ahead (a branch, below, empties it)
                if (FAST && w_run) begin
                    if (o_bus_ahead && i_ahead_hit && !w_pkeep) begin
                        r_pv <= 1'b1; r_ptag <= w_padr; r_pw <= i_ahead_rdat;
                    end
                    if (ma_req && r_mwe && ma_adr[28:2] == r_ptag[26:0]) r_pv <= 1'b0;
                    if (w_slot_end && w_fetch && r_fpc[1]) r_nlw <= r_nlw + 30'd1;
                    else if (!r_nok) begin r_nlw <= r_fpc[31:2] + 30'd1; r_nok <= 1'b1; end
                end

                // A MAC's accumulate, one SH-2 clock after its MA (see the multiplier)
                r_macp <= 1'b0;
                if (r_macp) begin
                    r_macl <= w_mac_l;
                    if (w_mac_hwe || (SH1 && w_mac_ovf)) r_mach <= w_mac_h;
                end

                //------------------------------------------------------------- MA side
                if (w_ma_act && w_mult_ok && r_mk == K_VEC && r_miack && i_ivec_ready) begin
                    r_miack <= 1'b0;                        // external vector fetched
                    r_xvec  <= i_ivec;
                end
                if (w_ma_done) begin
                    if (m_g1_we) r_gpr[m_g1_wi] <= m_g1_wd;
                    if (m_g2_we) r_gpr[m_g2_wi] <= m_g2_wd;
                    if (m_ctl_we[5]) r_sr   <= m_ctl_wd[5] & SR_MASK;
                    if (m_ctl_we[4]) r_gbr  <= m_ctl_wd[4];
                    if (m_ctl_we[3]) r_vbr  <= m_ctl_wd[3];
                    if (m_ctl_we[2]) r_mach <= m_ctl_wd[2];
                    if (m_ctl_we[1]) r_macl <= m_ctl_wd[1];
                    if (m_ctl_we[0]) r_pr   <= m_ctl_wd[0];
                    if (ma_setmm) r_mmbusy <= !FAST ? r_mmm : (r_mk == K_MUL) ? MM_FMUL : MM_FMAC;
                    if (r_mk == K_RDT) r_tmp <= w_rd_u[7:0];
                    if (r_mk == K_MAC1) r_maca <= w_rd_s;
                    if (r_mk == K_MAC2) begin
                        r_macb <= w_rd_s; r_macp <= 1'b1; r_macsz <= r_msz; r_macs <= r_sr[1];
                    end
                    if (ma_redirect) begin
                        r_fpc <= ma_tgt; r_ftgt <= 1'b1; r_pv <= 1'b0; r_nok <= 1'b0;
                        if (r_mk == K_RTE1) r_stgt <= ma_tgt;
                    end
                end
                if (w_ma_split) r_ph <= 1'b1;

                //------------------------------------------------------------- slot end
                if (w_slot_end) begin
                    r_ph <= 1'b0;
                    // EX
                    if (r_ev) begin
                        if (e_g_we) r_gpr[e_g_wi] <= e_g_wd;
                        if (e_ctl_we[5]) r_sr  <= e_ctl_wd[5] & SR_MASK;
                        if (e_ctl_we[4]) r_gbr <= e_ctl_wd[4];
                        if (e_ctl_we[3]) r_vbr <= e_ctl_wd[3];
                        if (e_ctl_we[0]) r_pr  <= e_ctl_wd[0];
                        if (e_mul) begin r_mula <= e_mula; r_mulb <= e_mulb; end
                        if (e_aerr) r_aerr <= 1'b1;
                        if (w_tri) begin o_pc <= r_epc; o_retire <= 1'b1; end
                    end
                    // EX -> MA
                    r_mv <= r_ev && e_mv; r_mk <= e_mk; r_mmem <= e_mmem; r_mwe <= e_mwe;
                    r_madr <= e_madr; r_msz <= e_msz; r_mwd <= e_mwd;
                    r_mflt <= e_mflt; r_monc <= e_mmem && (e_madr[31:9] == 23'h7F_FFFF);
                    r_marr <= !SH1 && (e_parr || e_area == 3'b110);
                    r_mtas <= e_tas && e_mk == K_RDT;
                    r_mreg <= e_mreg; r_mctl <= e_mctl; r_mpst <= e_mpst;
                    r_mpidx <= e_mpidx; r_mpval <= e_mpval; r_mmult <= e_mmult;
                    r_mmm <= e_mmm; r_mmop <= e_mmop; r_mld <= r_ev && e_mld;
                    r_mldr <= e_mldr; r_mpc <= r_epc; r_miack <= e_miack;

                    // Fetch buffer and ID, then the fetch
                    begin
                        logic        fv;            // what was fetched this slot
                        logic [15:0] fir;
                        logic [31:0] fpc;
                        logic        fflt;
                        logic        take;          // ID takes a new instruction
                        fv = w_fetch; fir = w_fir; fpc = r_fpc; fflt = w_ffault;
                        if (w_fetch) begin
                            r_fpc  <= r_fpc + 32'd2;
                            r_ftgt <= 1'b0;
                            if (w_fbus || (w_fnew && w_phit)) begin r_lw <= w_fword; r_lwtag <= r_fpc[31:2]; end
                        end

                        // ID issues to EX
                        r_ev <= i_go;
                        r_eir <= r_dir; r_epc <= r_dpc; r_ek <= i_k; r_eseq <= i_eseq;
                        r_eslot <= r_dslot; r_eirec <= i_irec; r_eflt <= r_dflt;
                        r_euse <= w_dd.use_; r_erd <= w_dd.rd; r_eisld <= w_dd.isld;
                        r_emac <= w_dd.mac; r_eldd <= w_dd.ldd;
                        if (i_go) begin
                            r_dk <= r_dk + 4'd1;
                            if (i_start) begin
                                r_dseq <= i_seq; r_dgap <= i_gap; r_direc <= i_irec;
                                r_dk <= 4'd1;
                                if (i_seq != SEQ_NONE) begin
                                    r_xvec <= i_xvec; r_xpc <= i_xpc; r_xint <= i_xint;
                                    r_xnmi <= i_xnmi; r_xlvl <= i_xlvl;
                                    r_xmod <= i_xmod; r_xsrc <= i_msrc; r_xdma <= i_xdma;
                                    if (i_xdma) r_dmae <= 1'b0;
                                    if (i_takenmi) r_nmip <= 1'b0;
                                    if (i_xvec == VEC_ADR && !r_dflt && !i_xint) r_aerr <= 1'b0;
                                    if (r_dwake) r_dwake <= 1'b0;
                                end else begin
                                    r_iblk <= w_dd.noint;
                                    if (w_dd.dly && !r_dslot) r_nxslot <= 1'b1;
                                end
                                if (i_seq != SEQ_NONE) r_iblk <= 1'b0;
                            end
                        end
                        if (i_fflush) begin fv = 1'b0; end
                        if (i_fstop) begin fv = 1'b0; r_fen <= 1'b0; end
                        if (i_fresume) r_fen <= 1'b1;

                        take = !r_dv || i_last;
                        if (e_squash || e_sleep) begin
                            r_dv <= 1'b0; r_bv <= 1'b0;
                        end else if (e_hold) begin
                            r_dslot <= 1'b1;            // BT/S, BF/S: the slot waits a slot
                            r_bv <= 1'b0;               // the next one is discarded
                        end else if (take) begin
                            r_dk <= 4'd0; r_dseq <= SEQ_NONE;
                            if (r_bv) begin
                                r_dv <= 1'b1; r_dir <= r_bir; r_dpc <= r_bpc; r_dflt <= r_bflt;
                                r_bv <= 1'b0;
                            end else begin
                                r_dv <= fv; r_dir <= fir; r_dpc <= fpc; r_dflt <= fflt;
                                fv = 1'b0;
                            end
                            r_dslot  <= r_nxslot || (i_go && i_start && i_seq == SEQ_NONE &&
                                                     w_dd.dly && !r_dslot);
                            r_nxslot <= 1'b0;
                            if (r_bv && fv) begin r_bv <= 1'b1; r_bir <= fir; r_bpc <= fpc; r_bflt <= fflt; end
                        end else if (fv) begin
                            r_bv <= 1'b1; r_bir <= fir; r_bpc <= fpc; r_bflt <= fflt;
                        end
                        if (i_fflush || i_fstop) r_bv <= 1'b0;
                    end

                    // Branches
                    if (r_ev && e_br) begin
                        r_fpc <= e_tgt; r_ftgt <= 1'b1; r_pv <= 1'b0; r_nok <= 1'b0;
                        if (e_stgt) r_stgt <= e_tgt;
                    end
                    if (r_ev && e_sleep) begin
                        r_sleep <= 1'b1; r_spc <= r_epc + 32'd2; r_fen <= 1'b0;
                    end
                end

                // Sleep: an interrupt or a DMA address error wakes the CPU into its exception sequence
                if (r_sleep && !r_mv && !r_ev && (w_irq || r_dmae)) begin
                    r_sleep <= 1'b0;
                    r_dv <= 1'b1; r_dir <= 16'h0009; r_dpc <= r_spc; r_dflt <= 1'b0;
                    r_dslot <= 1'b0; r_dwake <= 1'b1; r_dk <= '0; r_dseq <= SEQ_NONE;
                end
            end
            if (i_dmae) r_dmae <= 1'b1;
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

    wire unused = &{1'b0, w_sleeping, r_xsrc, w_trv, w_trv_adr, w_trv_sz, w_trv_val, w_tri, w_tri_fault, w_tri_pc, w_tri_ir,
                    w_trm_pc, w_trm_g1_we, w_trm_g1_wi, w_trm_g1_wd, w_trm_ctl_we, w_trm_lh,
                    w_trm_g2_we, w_trm_g2_wi, w_trm_g2_wd, w_tre_pc, w_tre_g_we, w_tre_g_wi,
                    w_tre_g_wd, w_tre_ctl_we, w_trs, i_ahead_hit, i_ahead_rdat, w_trs_pc, w_trx, w_tm_ex, w_tm_pc,
                    w_mul_p[65:64], w_rd_u[31:8], ma_adr[31:27],
                    1'b0};
endmodule
`default_nettype wire
