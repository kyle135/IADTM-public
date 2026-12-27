//---------------------------------------------------------------------------------------
// Licensing:       Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//                  SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:         It's All Digital To Me
// Author:          Kyle D. Gilsdorf
// Module Name:     coprocessor_0
// Description:     MIPS32 System Control Coprocessor (CP0).
//
//                  Implements a sparse register file addressed by the composite
//                  {rd[4:0], sel[2:0]} pair from the MFC0/MTC0 instruction word.
//                  Per MIPS32 PRA §6.1, unimplemented (rd, sel) pairs read as zero
//                  and ignore writes — they DO NOT raise Reserved Instruction; that
//                  exception is reserved for unimplemented opcodes only.
//
//                  TLB operations are signalled via cp0_tlbop:
//                    3'b000  no TLB operation
//                    3'b001  TLBWI — write the TLB entry at Index
//                    3'b010  TLBWR — write the TLB entry at Random
//                    3'b011  TLBR  — read the entry at Index into EntryHi/EntryLo0/EntryLo1/PageMask
//                    3'b100  TLBP  — probe the TLB with EntryHi; the result goes to Index
//
//                  The tlb_we / tlb_index / tlb_entry_* outputs are consumed by the
//                  mmu instances in the top-level CPU module.
//
//                  Per-core parameterization:
//                    CORE_ID is tied to the read-only EBase[CPUNum] field. Linux SMP
//                    boot code reads this to identify which physical core it runs on,
//                    so the value MUST be unique across all four mips32_1 instances
//                    in the quad-core SoC.
//
//                  Completion roadmap:
//                  1) Implement architectural semantics for Status/Cause/EPC.
//                  2) Add exception-event write path with priority over MTC0.
//                  3) Add eret support hooks and control outputs.
//                  4) Add optional Count/Compare timer interrupt behavior.
//                  5) Apply per-register read-only/write-mask policy.
//
//                  Revision History:
//                    v1.0  2018-XX-XX  KDG  Initial release, flat 32-entry MIPS32r1
//                                           register file, rd-only addressing.
//                    v2.0  2026-05-06  KDG  Migrated to MIPS32r2 {rd, sel} addressing.
//                                           Added sparse case-decode register file with
//                                           named struct fields. Added CORE_ID parameter
//                                           wired to read-only EBase[CPUNum] for SMP.
//                                           Required for quad-core mips32_1 SoC target.
//                    v2.1  2026-11-19  KDG  BUG-043: Status.ERL = 1 at reset; ErrorEPC
//                                           {30,0}; ERET returns to ErrorEPC while ERL is
//                                           set; o_status_erl tells the MMUs to leave
//                                           kuseg unmapped while ERL is set.
//                    v2.2  2026-11-21  KDG  FEAT-026: performance counters PerfCtl0/PerfCnt0
//                                           {25,0}/{25,1} and PerfCtl1/PerfCnt1 {25,2}/{25,3};
//                                           Cause.PCI and IP7 on counter bit 31 with IE.
//                    v2.3  2026-11-21  KDG  FEAT-044: PRId {15,0}, Config {16,0} (K0 writable,
//                                           o_kseg0_cacheable) and Config1 {16,1}.
//                    v2.4  2026-11-24  KDG  BUG-055: exc_ce writes Cause.CE on entry;
//                                           o_user_mode and o_status_cu for Coprocessor
//                                           Unusable and user-mode address errors.
//                    v2.5  2026-12-05  KDG  cpu/fpu_integration: Status.FR is writable
//                                           when FPU = 1 (reads 0 without one);
//                                           o_status_fr selects CP1's FPR mode.
//                    v2.6  2026-12-08  KDG  FEAT-051 step 2: Config.AR = 1 (Release 2).
//                    v2.7  2026-12-11  KDG  FEAT-051 step 3: 4KEc TLB registers. Index and
//                                           Random/Wired in the low clog2(N) bits; EntryLo0/1
//                                           (PFN[25:6], C, D, V, G); Context {4,0}; PageMask
//                                           {5,0}; EntryHi VPN2[31:13], ASID[7:0]. TLB
//                                           exceptions load EntryHi.VPN2 and Context.BadVPN2;
//                                           a Machine Check sets Status.TS. Random is read-only
//                                           and a write to Wired resets it to N-1.
//                    v2.8  2026-12-14  KDG  FEAT-051 step 4: vectored interrupts. IntCtl IPTI = IPPCI
//                                           = 7 (read-only), VS[9:5] writable; Config1.M = 1,
//                                           Config2 = 0x8000_0000, Config3.VInt = 1. With IV, BEV = 0
//                                           and VS != 0 an interrupt vectors to 0x200 + VN*VS*32.
//                                           NMI and soft reset (exc_nmi, exc_soft_reset): vector
//                                           0xBFC0_0000, ErrorEPC, Status BEV/TS/SR/NMI/ERL; SR and
//                                           NMI are clear-only from software.
//                    v2.9  2026-12-14  KDG  FEAT-051 step 4: shadow register sets (SHADOW_SETS = 1,
//                                           2 or 4). SRSCtl {12,2} (HSS, ESS, PSS, CSS) and SRSMap
//                                           {12,3}; an exception with EXL, ERL and BEV clear moves
//                                           CSS to PSS and selects ESS, or SRSMap[VN] for a vectored
//                                           interrupt; ERET with ERL clear and BEV = 0 restores CSS
//                                           from PSS. o_srs_css / o_srs_pss tell the register file.
//                    v2.10 2026-12-16  KDG  FEAT-051 step 4: the EIC option (EIC_ENABLE, default 0)
//                                           sets Config3.VEIC. With IV, VS != 0 and BEV = 0, hw_irq
//                                           is the controller's RIPL: an interrupt is pending when
//                                           RIPL > Status.IPL, it vectors to 0x200 + RIPL*VS*32 and
//                                           runs in shadow set eic_ss (SRSCtl.EICSS). IP1, IP0, TI
//                                           and PCI go out on o_eic_local; o_eic_ack marks the take.
//                    v2.11 2026-12-16  KDG  FEAT-051 step 5: HWREna {7,0}, bits [3:0] writable (RDHWR
//                                           CPUNum, SYNCI_Step, CC, CCRes in user mode); o_hwrena.
//                    v2.12 2026-12-16  KDG  FEAT-051 step 5: LLAddr {17,0} reads {4'b0, ll_paddr[31:4]}
//                                           (the 4KEc's format), read-only.
//                    v2.13 2026-12-16  KDG  FEAT-051 step 5: one Watch pair. WatchLo {18,0} (VAddr[31:3],
//                                           I, R, W); WatchHi {19,0} (G, ASID, Mask[11:3]; I/R/W
//                                           status set by watch_hit, cleared by writing 1).
//                                           watch_defer sets Cause.WP; o_watch_deferred asks for
//                                           the deferred exception. Config1.WR = 1.
//                    v2.14 2026-12-16  KDG  FEAT-051 step 8: parameter BIG_ENDIAN sets Config.BE.
//                    v2.15 2026-12-16  KDG  FEAT-051 step 9: EJTAG debug mode (parameter EJTAG):
//                                           Debug {23,0}, DEPC {24,0}, DESAVE {31,0}; debug
//                                           exception entry (exc_ejtag) and debug mode
//                                           exceptions to 0xBFC0_0480; DERET (deret_req);
//                                           Config1.EP = EJTAG.
//---------------------------------------------------------------------------------------
import coprocessor_0_hdl_pkg::*;
`default_nettype wire
module coprocessor_0
#(  //------------------------------------------//------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//------------------------------------
    parameter int          D       = 32,         // Data width of CP0 registers
    parameter int          O       = 8,          // Composite address width: {rd[4:0], sel[2:0]}
    parameter int          N       = 16,         // TLB entry count (must match mmu parameter)
    parameter bit          PIPELINED_READ = 1'b0, // Register the read mux for timing closure
    parameter int unsigned CORE_ID = 0,          // This core's CPUNum (0..3 for quad-core)
    parameter logic [31:0] PRID    = CP0_PRID_VALUE, // PRId {15,0} read value (FEAT-044)
    parameter logic [8:0]  ICACHE_CFG = 9'd0,    // Config1 {IS, IL, IA} of the I-cache; 0 = none
    parameter logic [8:0]  DCACHE_CFG = 9'd0,    // Config1 {DS, DL, DA} of the D-cache; 0 = none
    parameter bit          FPU     = 1'b1,       // Config1.FP: CP1 is present
    parameter bit          COP2    = 1'b0,       // Config1.C2: the CP2 port is present
    parameter int          SHADOW_SETS = 1,      // GPR sets: 1 (none), 2 or 4 (SRSCtl.HSS = SHADOW_SETS - 1)
    parameter bit          EIC_ENABLE  = 1'b0,   // Config3.VEIC: an external interrupt controller drives hw_irq
    parameter bit          BIG_ENDIAN  = 1'b0,   // Config.BE: the core's data lanes are big-endian (FEAT-051 step 8)
    parameter bit          EJTAG       = 1'b0,   // EJTAG debug mode: Debug, DEPC, DESAVE, Config1.EP (FEAT-051 step 9)
    parameter bit          SMALL_PAGES = 1'b0,   // 1 KB pages: PageGrain.ESP, Config3.SP (FEAT-051 step 12)
    parameter bit          DCR         = 1'b0,   // With EJTAG: dseg and the DCR are built (Debug.NoDCR = 0, LSNM R/W; FEAT-086)
    parameter bit          MIPS16      = 1'b0,   // Config1.CA: the MIPS16e ASE (FEAT-051 step 10)
    parameter bit          FAST_ADD    = 1'b0    // 1: prefix adders (alu_fast_add) for the performance counters and vectors
)  (//------------------------------------------//------------------------------------
    // Global Signals                           //
    //------------------------------------------//------------------------------------
    input  wire          i_clk,                    // Clock signal
    input  wire          i_rst_n,                   // Active-low reset
    //------------------------------------------//------------------------------------
    // Coprocessor 0 Register Interface         // Descriptions
    //------------------------------------------//------------------------------------
    input  wire          cp0_en,                 // COP0 instruction in EX stage
    input  wire          cp0_we,                 // MTC0 write enable
    input  wire  [O-1:0] cp0_addr,               // Composite address {i_instr[15:11], i_instr[2:0]}
    input  wire  [O-1:0] cp0_raddr,              // Read address from the preceding pipeline stage
    input  wire  [D-1:0] cp0_wdata,              // Write data (GPR[rt])
    output logic [D-1:0] cp0_rdata,              // Read data (for MFC0)
    output logic         cp0_ready,              // Always 1 (single-cycle access)
    output logic         cp0_usable,             // Always 1 (kernel mode assumed for now)
    //-------------------------------------------//------------------------------------
    // TLB Operation                             // Descriptions
    //-------------------------------------------//--------------------------------------
    input  wire  [  2:0] cp0_tlbop,              // 001=TLBWI 010=TLBWR 011=TLBR 100=TLBP
    // Hardware Interrupt Lines                   // Descriptions
    //-------------------------------------------//--------------------------------------
    input  wire  [  5:0] hw_irq,                 // HW5..HW0 → Cause.IP[7:2] (level-sensitive)
    input  wire  [  7:0] perf_event,             // Performance-counter events this cycle, by event number (FEAT-026)
    output logic         interrupt_pending,      // Enabled interrupt is pending and can be taken
    //-------------------------------------------//--------------------------------------
    // Exception Entry / Exit Interface          // Descriptions
    //-------------------------------------------//--------------------------------------
    // exception_req is asserted for exactly one clock by the pipeline's priority
    // encoder when a synchronous exception is committed at the EX stage. When
    // active, it overrides any in-flight MTC0 and triggers an architectural
    // update of EPC / Cause.ExcCode / Cause.BD / BadVAddr / Status.EXL.
    input  wire          exception_req,          // [I][1] Commit an exception this cycle
    input  wire  [  4:0] exc_code,               // [I][5] Cause.ExcCode value to install
    input  wire  [  1:0] exc_ce,                 // [I][2] Cause.CE: the coprocessor a CpU names (BUG-055)
    input  wire  [D-1:0] exc_epc,                // [I][D] PC of offending instr (or branch if BD)
    input  wire          exc_bd,                 // [I][1] Offending instr is in a branch delay slot
    input  wire          exc_bad_vaddr_we,       // [I][1] Capture exc_bad_vaddr into BadVAddr
    input  wire  [D-1:0] exc_bad_vaddr,          // [I][D] Faulting virtual address
    input  wire          exc_tlb_refill,         // [I][1] TLB miss → use refill (0x000) offset
    input  wire          exc_nmi,                // [I][1] The exception is an NMI (FEAT-051 step 4)
    input  wire          exc_soft_reset,         // [I][1] The exception is a soft reset (FEAT-051 step 4)
    input  wire          eret_req,               // [I][1] ERET instruction commits this cycle
    // EJTAG debug mode (FEAT-051 step 9); tie 0 without EJTAG
    input  wire          exc_ejtag,              // [I][1] With exception_req: a debug exception (DSS, DBp, DINT, DIB, DDBL, DDBS)
    input  wire  [  5:0] exc_ejtag_cause,        // [I][6] {DINT, DIB, DDBS, DDBL, DBp, DSS} (Debug[5:0]): which one
    input  wire          deret_req,              // [I][1] DERET commits this cycle (Debug.DM is set)
    output logic         o_debug_dm,             // [O][1] Debug.DM: the core is in debug mode
    output logic         o_debug_sst,            // [O][1] Debug.SSt: single-step is on
    output logic         o_debug_lsnm,           // [O][1] Debug.LSNM: dseg loads/stores go to main memory (with DCR)
    input  wire          i_probtrap,             // [I][1] ECR.ProbTrap: debug exceptions vector to 0xFF20_0200 (FEAT-086)
    output logic [D-1:0] exception_vector,       // [O][D] Target PC for exception / ERET
    output logic         exception_taken,        // [O][1] One-clock pulse: redirect PC now
    input  wire [31:0]   tlb_read_entry_hi,      // [I][32] MMU readback for TLBR → EntryHi
    input  wire [31:0]   tlb_read_entry_lo0,     // [I][32] MMU readback for TLBR → EntryLo0
    input  wire [31:0]   tlb_read_entry_lo1,     // [I][32] MMU readback for TLBR → EntryLo1
    input  wire [31:0]   tlb_read_page_mask,     // [I][32] MMU readback for TLBR → PageMask
    input  wire          tlb_probe_hit,          // [I][1] MMU probe hit flag for TLBP
    input  wire [ 4:0]   tlb_probe_index,        // [I][5] MMU probe index for TLBP
    //-------------------------------------------//--------------------------------------
    // TLB Management Outputs → mmu instances    // Descriptions
    //-------------------------------------------//--------------------------------------
    output logic         tlb_we,                 // Write-enable pulse to both MMUs
    output logic [  4:0] tlb_index,              // TLB entry index to write
    output logic [31:0]  tlb_entry_hi,           // CP0.EntryHi  (VPN2, ASID)
    output logic [31:0]  tlb_entry_lo0,          // CP0.EntryLo0 (even page: PFN, C, D, V, G)
    output logic [31:0]  tlb_entry_lo1,          // CP0.EntryLo1 (odd page)
    output logic [31:0]  tlb_page_mask,          // CP0.PageMask (Mask[28:13])
    output logic [  7:0] tlb_asid,               // Current ASID (EntryHi[7:0])
    output logic         o_asid_we,              // The ASID is written at this clock edge (MTC0 EntryHi, TLBR)
    output wire f_ok,
    output logic [  7:0] o_asid_d,               // ...with this value
    output logic         o_esp,                  // PageGrain.ESP: 1 KB pages (0 without SMALL_PAGES)
    output logic         o_status_erl,           // Status.ERL: kuseg unmapped and uncached
    output logic         o_kseg0_cacheable,      // Config.K0 != 2: kseg0 is cacheable (FEAT-044)
    output logic         o_user_mode,            // KSU = user with EXL and ERL clear (BUG-055)
    output logic [  2:0] o_status_cu,            // Status.CU2, CU1, CU0: coprocessors usable (BUG-055)
    output logic         o_status_fr,            // Status.FR: CP1 64-bit FPR mode (0 without an FPU)
    output logic [  1:0] o_srs_css,              // SRSCtl.CSS: the GPR set instructions use
    output logic [  1:0] o_srs_pss,              // SRSCtl.PSS: the set RDPGPR / WRPGPR reach
    // External interrupt controller (EIC_ENABLE; the 4KEc's SI_EISS, SI_SWInt, SI_TimerInt, SI_PCInt)
    input  wire  [  3:0] eic_ss,                 // Shadow set for the interrupt RIPL names (SRSCtl.EICSS)
    output logic [  3:0] o_eic_local,            // {PCI, TI, IP1, IP0}: requests the controller prioritizes; 0 without EIC
    output logic         o_eic_ack,              // One clock: the core takes the interrupt RIPL presents
    output logic [  3:0] o_hwrena,               // HWREna[3:0]: RDHWR 0-3 allowed in user mode (FEAT-051 step 5)
    input  wire  [ 31:0] ll_paddr,               // Physical address of the last LL (FEAT-051 step 5) → LLAddr
    // Watch (FEAT-051 step 5): the core compares; CP0 holds the registers and the status
    output logic [ 31:0] o_watchlo,              // WatchLo: VAddr[31:3], I, R, W
    output logic [ 31:0] o_watchhi,              // WatchHi: G [30], ASID [23:16], Mask [11:3], status [2:0]
    output logic         o_exl_or_erl,           // Status.EXL or ERL: a watch match is deferred
    output logic         o_watch_deferred,       // Cause.WP with EXL and ERL clear: take the deferred Watch
    input  wire  [  2:0] watch_hit,              // {I, R, W}: a match this cycle (taken or deferred) → WatchHi status
    input  wire          watch_defer             // A match deferred this cycle → Cause.WP
);

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------
    // TLB entry count - 1 (Config1.MMUSize-1, and Random's reset and wrap value)
    localparam logic [5:0] TLB_N_MINUS_1 = N[5:0] - 6'd1;
    // Index, Random and Wired use the low TLB_IW bits (4 for the 4KEc's 16 entries)
    localparam int TLB_IW = (N <= 2) ? 1 : (N <= 4) ? 2 : (N <= 8) ? 3 : (N <= 16) ? 4 : 5;
    localparam logic [TLB_IW-1:0] RANDOM_TOP = TLB_N_MINUS_1[TLB_IW-1:0];
    // Software-writable bits of the TLB registers (MIPS32 PRA 9.x, 4KEc datasheet)
    localparam logic [D-1:0] INDEX_WMASK    = (32'd1 << TLB_IW) - 32'd1; // Index[TLB_IW-1:0]; P is read-only
    localparam logic [D-1:0] CONTEXT_WMASK  = 32'hFF80_0000;   // PTEBase[31:23]; BadVPN2 is hardware-written
    // PageGrain.ESP (FEAT-051 step 12) opens the fields of 1 KB pages. With ESP clear they
    // read 0 and ignore writes; clearing ESP clears them.
    logic r_esp;
    wire  w_esp = SMALL_PAGES && r_esp;
    wire [D-1:0] ENTRYLO_WMASK  = {4'd0, {2{w_esp}}, 26'h3FF_FFFF};            // PFN[25:6] or [27:6], C[5:3], D, V, G
    wire [D-1:0] PAGEMASK_WMASK = {3'd0, 16'hFFFF, {2{w_esp}}, 11'd0};         // Mask[28:13], MaskX[12:11]
    wire [D-1:0] ENTRYHI_WMASK  = {19'h7FFFF, {2{w_esp}}, 3'd0, 8'hFF};        // VPN2[31:13], VPN2X[12:11], ASID[7:0]
    wire w_mtc0_pagegrain = SMALL_PAGES && cp0_en && cp0_we && !exception_req && (cp0_addr == {5'd5, 3'd1});
    always_ff @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n)              r_esp <= 1'b0;
        else if (w_mtc0_pagegrain) r_esp <= cp0_wdata[28];
    assign o_esp = w_esp;
    // Shadow register sets (FEAT-051 step 4): the set-number bits that exist
    localparam logic [1:0] SRS_MASK = (SHADOW_SETS >= 4) ? 2'd3 : ((SHADOW_SETS == 2) ? 2'd1 : 2'd0);
    localparam logic [3:0] SRS_HSS  = 4'(SHADOW_SETS - 1);
    localparam bit         SRS_ON   = (SHADOW_SETS > 1);
    localparam logic [2:0] TLBOP_NONE = 3'b000;
    localparam logic [2:0] TLBOP_WI   = 3'b001;
    localparam logic [2:0] TLBOP_WR   = 3'b010;
    localparam logic [2:0] TLBOP_R    = 3'b011;
    localparam logic [2:0] TLBOP_P    = 3'b100;

    // Composite-address shorthand: build an 8-bit literal from rd and sel
    `define CP0(rd, sel) {5'd``rd, 3'd``sel}

    //-----------------------------------------------------------------------------------
    // CP0 Register Map (MIPS32r2 — sparse, only implemented slots)
    //-----------------------------------------------------------------------------------
    // ┌──────┬─────┬───────────┬────────────────────────────────────────────────────┐
    // │ Reg  │ Sel │ Name      │ Function                                           │
    // ├──────┼─────┼───────────┼────────────────────────────────────────────────────┤
    // │   0  │  0  │ Index     │ TLB entry index for TLBWI/TLBR                     │
    // │   1  │  0  │ Random    │ Pseudo-random TLB index for TLBWR (HW-decremented) │
    // │   2  │  0  │ EntryLo0  │ Even page of a TLB entry: PFN, C, D, V, G          │
    // │   3  │  0  │ EntryLo1  │ Odd page of a TLB entry                            │
    // │   4  │  0  │ Context   │ PTEBase[31:23], BadVPN2[22:4] (HW on TLB faults)   │
    // │   5  │  0  │ PageMask  │ Page size of the entry TLBWI/TLBWR writes          │
    // │   5  │  1  │ PageGrain │ ESP: 1 KB pages (SMALL_PAGES; reads 0 without)     │
    // │   6  │  0  │ Wired     │ Lower bound of Random — locks down N entries       │
    // │   9  │  0  │ Count     │ Free-running cycle counter (HW-incremented)        │
    // │  10  │  0  │ EntryHi   │ TLB entry tag — VPN2, ASID (the current ASID)      │
    // │  11  │  0  │ Compare   │ Timer-interrupt comparator                         │
    // │  12  │  0  │ Status    │ Processor status and mode control                  │
    // │  12  │  1  │ IntCtl    │ Interrupt control (vectored interrupts)            │
    // │  12  │  2  │ SRSCtl    │ Shadow sets: HSS, ESS, PSS, CSS                    │
    // │  12  │  3  │ SRSMap    │ Shadow set for each vectored interrupt             │
    // │  13  │  0  │ Cause     │ Cause of last exception (HW-driven)                │
    // │  14  │  0  │ EPC       │ Exception program counter                          │
    // │  15  │  0  │ PRId      │ Processor ID (read-only, PRID parameter)           │
    // │  15  │  1  │ EBase     │ Exception base + CPUNum (CPUNum is HW-tied)        │
    // │  16  │  0  │ Config    │ M, BE, AT, AR, MT (read-only); K0 writable         │
    // │  16  │  1  │ Config1   │ TLB size, caches, PC, FP (read-only)               │
    // │  25  │ 0,2 │ PerfCtl   │ Counter control: Event[10:5], IE, U, S, K, EXL     │
    // │  25  │ 1,3 │ PerfCnt   │ Event counters (HW-incremented)                    │
    // │  30  │  0  │ ErrorEPC  │ Return PC for ERET while Status.ERL is set         │
    // └──────┴─────┴───────────┴────────────────────────────────────────────────────┘
    //
    // Storage uses named fields rather than a flat 256-entry array so that:
    //   (a) per-register write masks and HW-tied bits are explicit
    //   (b) synthesis prunes only the bits that are actually unused
    //   (c) waveform debugging shows readable signal names instead of array indices
    //-----------------------------------------------------------------------------------
    typedef struct packed {
        logic [D-1:0] r_index;       // {0,  0}
        logic [D-1:0] r_random;      // {1,  0}  HW-decremented every cycle
        logic [D-1:0] r_entrylo0;    // {2,  0}
        logic [D-1:0] r_entrylo1;    // {3,  0}
        logic [D-1:0] r_context;     // {4,  0}  BadVPN2 HW-captured on TLB exceptions
        logic [D-1:0] r_pagemask;    // {5,  0}
        logic [D-1:0] r_wired;       // {6,  0}
        logic [D-1:0] r_badvaddr;    // {8,  0}  HW-captured on AdEL/AdES/TLB exceptions
        logic [D-1:0] r_count;       // {9,  0}  HW-incremented every cycle
        logic [D-1:0] r_entryhi;     // {10, 0}
        logic [D-1:0] r_compare;     // {11, 0}
        logic [D-1:0] r_status;      // {12, 0}
        logic [D-1:0] r_intctl;      // {12, 1}
        logic [D-1:0] r_cause;       // {13, 0}
        logic [D-1:0] r_epc;         // {14, 0}
        logic [D-1:0] r_ebase;       // {15, 1}  CPUNum field is HW-tied (read-only)
        logic [D-1:0] r_errorepc;    // {30, 0}  ERET target while Status.ERL is set
        logic [10:0]  r_perfctl0;    // {25, 0}  Event[10:5], IE, U, S, K, EXL (M reads 1)
        logic [D-1:0] r_perfcnt0;    // {25, 1}
        logic [10:0]  r_perfctl1;    // {25, 2}  (M reads 0: the last pair)
        logic [D-1:0] r_perfcnt1;    // {25, 3}
        logic [2:0]   r_config_k0;   // {16, 0}  Config.K0, the kseg0 cache policy
        logic [1:0]   r_srs_ess;     // {12, 2}  SRSCtl.ESS: set an exception switches to
        logic [1:0]   r_srs_pss;     // {12, 2}  SRSCtl.PSS: the set before the last switch
        logic [1:0]   r_srs_css;     // {12, 2}  SRSCtl.CSS: the current set (read-only)
        logic [15:0]  r_srsmap;      // {12, 3}  SSV7..SSV0, two bits each
    } cp0_regfile_t;

    cp0_regfile_t r_cp0;             // Architectural register state
    wire [O-1:0] cp0_read_addr = PIPELINED_READ ? cp0_raddr : cp0_addr;
    logic [D-1:0] cp0_rdata_comb;
    logic [D-1:0] cp0_rdata_next;
    logic [D-1:0] cp0_rdata_q;
    logic [TLB_IW-1:0] random_next;

    assign cp0_rdata = PIPELINED_READ ? cp0_rdata_q : cp0_rdata_comb;

    //-----------------------------------------------------------------------------------
    // EBase Read-Only Field Composition
    // Per MIPS32r2 PRA §9.42: bit 31 = 1 (constant), bit 30 = 0 (constant),
    // bits [29:12] are SW-writable Exception Base, bits [11:10] = 0, bits [9:0] = CPUNum.
    // CPUNum reflects the per-core CORE_ID parameter and IS NOT writable from MTC0.
    //-----------------------------------------------------------------------------------
    logic [17:0] w_ebase_sw;         // Software-writable upper portion of EBase
    logic [D-1:0] w_ebase_read;      // Composed read value of EBase
    logic         w_mtc0_write_count;// MTC0 write targeting Count this cycle
    logic         w_mtc0_write_compare;// MTC0 write targeting Compare this cycle
    logic [5:0]   w_ip_hw;           // Cause.IP[7:2]: hw_irq with the timer and counter interrupts merged into IP7
    logic         w_pci;             // Cause.PCI: a counter with IE has bit 31 set
    logic         w_eic_mode;        // EIC interrupt mode: VEIC, IV, VS != 0 and BEV = 0
    logic [1:0]   w_eicss;           // eic_ss masked to the sets built: the set an EIC interrupt takes
    logic [5:0]   r_eic_ripl;        // Cause.RIPL in EIC mode: the level of the last EIC interrupt taken
    logic [1:0]   r_eic_ss;          // SRSCtl.EICSS: the set of the last EIC interrupt taken

    assign w_ebase_sw   = r_cp0.r_ebase[29:12];
    assign w_ebase_read = {2'b10, w_ebase_sw, 2'b00, CORE_ID[9:0]};
    assign w_mtc0_write_count = cp0_en && cp0_we && (cp0_addr == `CP0(9, 0));
    assign w_mtc0_write_compare = cp0_en && cp0_we && !exception_req && (cp0_addr == `CP0(11, 0));
    // EIC mode (MIPS32 PRA 6.1.1.3): hw_irq is the encoded RIPL; it decides pending and the
    // vector. Cause.RIPL and SRSCtl.EICSS are loaded when the core takes an EIC interrupt and
    // hold until the next one, so a handler reads the level it serves even after the
    // acknowledge has moved the controller on. The timer and counter interrupts go to the
    // controller instead of into IP7.
    assign w_eic_mode = EIC_ENABLE && r_cp0.r_cause[CP0_CAUSE_IV_BIT] && !r_cp0.r_status[CP0_STATUS_BEV_BIT]
                        && (r_cp0.r_intctl[CP0_INTCTL_VS_MSB:CP0_INTCTL_VS_LSB] != 5'd0);
    assign w_eicss = EIC_ENABLE ? (eic_ss[1:0] & SRS_MASK) : 2'd0;
    assign w_ip_hw = w_eic_mode ? r_eic_ripl
                                : {hw_irq[5] | r_cp0.r_cause[CP0_CAUSE_TI_BIT] | w_pci, hw_irq[4:0]};

    //-----------------------------------------------------------------------------------
    // TLB registers (FEAT-051 step 3). wmerge keeps the bits software cannot write.
    // A write to Wired sets Random to N-1 (MIPS32 PRA 9.6); Random itself is read-only
    // and counts down from N-1 to Wired, one step a cycle. A TLB Refill, TLB Invalid or
    // TLB Modified exception loads EntryHi.VPN2 and Context.BadVPN2 from the faulting
    // address (BadVAddr[31:13]); EntryHi.ASID is left alone.
    //-----------------------------------------------------------------------------------
    function automatic logic [D-1:0] wmerge(input logic [D-1:0] old, input logic [D-1:0] wd,
                                            input logic [D-1:0] m);
        return (wd & m) | (old & ~m);
    endfunction
    // Status (FEAT-051 step 4): software can clear SR and NMI but not set them; FR is
    // writable only with an FPU (FIR.F64 = 1), without one it reads 0.
    function automatic logic [D-1:0] status_wmerge(input logic [D-1:0] old, input logic [D-1:0] wd);
        logic [D-1:0] v;
        v = wd;
        v[CP0_STATUS_FR_BIT]  = FPU & wd[CP0_STATUS_FR_BIT];
        v[CP0_STATUS_SR_BIT]  = old[CP0_STATUS_SR_BIT]  & wd[CP0_STATUS_SR_BIT];
        v[CP0_STATUS_NMI_BIT] = old[CP0_STATUS_NMI_BIT] & wd[CP0_STATUS_NMI_BIT];
        return v;
    endfunction
    // SRSCtl and SRSMap (FEAT-051 step 4). A set number keeps the bits SHADOW_SETS needs.
    function automatic logic [D-1:0] srsctl_compose(input logic [1:0] ess, input logic [1:0] pss,
                                                    input logic [1:0] css, input logic [1:0] eicss);
        return {2'b00, SRS_HSS, 4'd0, 2'b00, eicss, 2'b00, 2'b00, ess, 2'b00,
                2'b00, pss, 2'b00, 2'b00, css};
    endfunction
    function automatic logic [D-1:0] srsmap_compose(input logic [15:0] m);
        logic [D-1:0] v;
        v = '0;
        for (int i = 0; i < 8; i++)
            v[4*i +: 2] = m[2*i +: 2];
        return v;
    endfunction
    function automatic logic [15:0] srsmap_wmask(input logic [D-1:0] wd);
        logic [15:0] m;
        for (int i = 0; i < 8; i++)
            m[2*i +: 2] = wd[4*i +: 2] & SRS_MASK;
        return m;
    endfunction
    // NMI and soft reset (MIPS32 PRA Vol III 6.2.2-6.2.3) come through exception_req with
    // exc_nmi or exc_soft_reset set: they write ErrorEPC and Status, not EPC, Cause or EXL
    wire w_exc_reset_kind = exc_nmi || exc_soft_reset;
    logic         w_srs_switch;        // This exception changes the shadow set
    logic [1:0]   w_srs_new;           // The set the handler runs in
    wire w_mtc0_commit = cp0_en && cp0_we && !exception_req && !eret_req;
    wire w_mtc0_wired  = w_mtc0_commit && (cp0_addr == `CP0(6, 0));
    // HWREna (FEAT-051 step 5): which RDHWR registers user mode may read; reset 0
    logic [3:0] r_hwrena;
    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n)
            r_hwrena <= 4'd0;
        else if (w_mtc0_commit && (cp0_addr == `CP0(7, 0)))
            r_hwrena <= cp0_wdata[3:0];
    end
    assign o_hwrena = r_hwrena;

    // Watch (FEAT-051 step 5, MIPS32 PRA WatchLo/WatchHi; one pair). WatchHi's status bits
    // [2:0] are set by a match and cleared by writing 1 to them; M [31] is 0 (no more pairs).
    localparam logic [31:0] WATCHHI_WMASK = 32'h40FF_0FF8;   // G, ASID, Mask
    logic [31:0] r_watchlo, r_watchhi;
    wire  w_mtc0_watchhi = w_mtc0_commit && (cp0_addr == `CP0(19, 0));
    function automatic logic [31:0] watchhi_wmerge(input logic [31:0] old, input logic [31:0] wd);
        return (wd & WATCHHI_WMASK) | {29'd0, old[2:0] & ~wd[2:0]};
    endfunction
    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_watchlo <= 32'd0;
            r_watchhi <= 32'd0;
        end else begin
            if (w_mtc0_commit && (cp0_addr == `CP0(18, 0)))
                r_watchlo <= cp0_wdata;
            r_watchhi <= (w_mtc0_watchhi ? watchhi_wmerge(r_watchhi, cp0_wdata) : r_watchhi)
                       | {29'd0, watch_hit};
        end
    end
    assign o_watchlo        = r_watchlo;
    assign o_watchhi        = r_watchhi;
    assign o_exl_or_erl     = r_cp0.r_status[CP0_STATUS_EXL_BIT] || r_cp0.r_status[CP0_STATUS_ERL_BIT];
    wire w_exc_tlb     = exception_req && exc_bad_vaddr_we
                         && ((exc_code == CP0_EXC_MOD) || (exc_code == CP0_EXC_TLBL)
                             || (exc_code == CP0_EXC_TLBS));
    wire [D-1:0] w_index_probe = {!tlb_probe_hit, {(D-6){1'b0}}, tlb_probe_index} & (INDEX_WMASK | 32'h8000_0000);

    //-----------------------------------------------------------------------------------
    // EJTAG debug mode (FEAT-051 step 9; EJTAG specification 2.6, the processor side).
    // Debug exceptions vector to 0xBFC0_0480, or with the probe's ProbTrap (i_probtrap,
    // FEAT-086) to 0xFF20_0200 in dmseg.
    //   Debug {23,0}: DBD[31], DM[30], NoDCR[29] = !DCR, LSNM[28] (R/W with DCR), CountDM[25]
    //                 (R/W, reset 1), Ver[17:15] = 2 (EJTAG 2.6), DExcCode[14:10], NoSSt[9] = 0,
    //                 SSt[8] (R/W), DINT[5], DIB[4], DDBS[3], DDBL[2], DBp[1], DSS[0].
    //                 Software writes only LSNM, CountDM and SSt.
    //   With DCR (FEAT-086) the core also builds dseg, the DCR and the hardware breakpoints
    //   (mips32_1_ejtag); their debug exceptions set DIB, DDBL or DDBS.
    //   DEPC {24,0}: the PC a debug exception was taken at (the branch when DBD = 1); DERET
    //                 returns to it. DESAVE {31,0}: a scratch register for the handler.
    // A debug exception (exc_ejtag: single step, SDBBP, DINT) taken outside debug mode
    // loads DEPC, Debug.DBD and the DSS/DBp/DINT bits and sets DM; nothing else changes
    // (not EPC, Cause, Status or BadVAddr). Any exception taken in debug mode is a debug
    // mode exception: Debug.DExcCode takes its ExcCode, the handler restarts at the vector,
    // and nothing else changes. In debug mode the core is in kernel mode, takes no
    // interrupt or deferred Watch, and Count runs only while CountDM = 1. A soft reset
    // leaves debug mode and returns Debug to its reset value.
    //-----------------------------------------------------------------------------------
    localparam logic [31:0] DEBUG_VECTOR = 32'hBFC0_0480;
    logic        r_dbg_dbd, r_dbg_dm, r_dbg_countdm, r_dbg_sst, r_dbg_lsnm;
    logic [5:0]  r_dbg_cause;          // Debug[5:0]: {DINT, DIB, DDBS, DDBL, DBp, DSS}
    logic [4:0]  r_dbg_dexccode;
    logic [31:0] r_depc, r_desave;
    wire w_dm           = EJTAG && r_dbg_dm;
    assign o_watch_deferred = r_cp0.r_cause[CP0_CAUSE_WP_BIT] && !o_exl_or_erl && !w_dm;
    wire w_exc_dbg_entry = EJTAG && exception_req && exc_ejtag && !w_exc_reset_kind && !w_dm;
    wire w_exc_dbg_mode  = EJTAG && exception_req && !w_exc_reset_kind && w_dm;
    wire w_exc_ejtag_any = w_exc_dbg_entry || w_exc_dbg_mode;
    // An exception that takes the general path (EPC, Cause, EXL)
    wire w_exc_general   = exception_req && !w_exc_reset_kind && !w_exc_ejtag_any;
    wire w_deret        = EJTAG && deret_req && !exception_req && w_dm;
    function automatic logic [31:0] debug_compose(input logic lsnm, input logic countdm, input logic sst);
        return {r_dbg_dbd, w_dm, !DCR /* NoDCR */, DCR && lsnm, 1'b0, 1'b0, countdm, 7'd0,
                3'd2 /* Ver */, r_dbg_dexccode, 1'b0 /* NoSSt */, sst, 2'b00,
                r_dbg_cause};
    endfunction
    wire w_mtc0_debug = EJTAG && w_mtc0_commit && (cp0_addr == `CP0(23, 0));
    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            {r_dbg_dbd, r_dbg_dm, r_dbg_sst, r_dbg_lsnm, r_dbg_cause} <= '0;
            r_dbg_countdm  <= 1'b1;
            r_dbg_dexccode <= 5'd0;
            r_depc         <= 32'd0;
            r_desave       <= 32'd0;
        end else if (EJTAG) begin
            if (exception_req && exc_soft_reset) begin
                {r_dbg_dbd, r_dbg_dm, r_dbg_sst, r_dbg_lsnm, r_dbg_cause} <= '0;
                r_dbg_countdm <= 1'b1;
            end else if (w_exc_dbg_entry) begin
                r_depc    <= exc_epc;
                r_dbg_dbd <= exc_bd;
                r_dbg_dm  <= 1'b1;
                r_dbg_cause <= exc_ejtag_cause;
            end else if (w_exc_dbg_mode) begin
                r_dbg_dexccode <= exc_code;
            end else if (w_deret) begin
                r_dbg_dm <= 1'b0;
            end else begin
                if (w_mtc0_debug) begin
                    r_dbg_lsnm    <= DCR && cp0_wdata[28];
                    r_dbg_countdm <= cp0_wdata[25];
                    r_dbg_sst     <= cp0_wdata[8];
                end
                if (w_mtc0_commit && (cp0_addr == `CP0(24, 0))) r_depc   <= cp0_wdata;
                if (w_mtc0_commit && (cp0_addr == `CP0(31, 0))) r_desave <= cp0_wdata;
            end
        end
    end
    assign o_debug_dm  = w_dm;
    assign o_debug_sst = EJTAG && r_dbg_sst;
    assign o_debug_lsnm = EJTAG && DCR && r_dbg_lsnm;

    //-----------------------------------------------------------------------------------
    // Config and Config1 (FEAT-044, MIPS32 PRA §9.30-9.31). Only Config.K0 is writable.
    //   Config:  M=1 (Config1 follows), BE=BIG_ENDIAN (FEAT-051 step 8), AT=0 (MIPS32), AR=1
    //            (Release 2, FEAT-051 step 2), MT=1 (TLB), VI=0.
    //   Config1: M=1 (Config2 follows, FEAT-051 step 4), MMUSize-1 = N-1, the I- and D-cache geometry from ICACHE_CFG and
    //            DCACHE_CFG (the core has no caches itself; the SoC that adds them says
    //            so), C2=COP2, MD=0, PC=1 (FEAT-026 counters), WR=1, CA=MIPS16, EP=EJTAG, FP=FPU.
    //-----------------------------------------------------------------------------------
    function automatic logic [D-1:0] config_compose(input logic [2:0] k0);
        return {1'b1, 15'd0, BIG_ENDIAN, 2'd0, 3'd1, 3'd1, 3'd0, 1'b0, k0};
    endfunction
    localparam logic [D-1:0] CONFIG1_VALUE = {1'b1, TLB_N_MINUS_1, ICACHE_CFG, DCACHE_CFG,
                                              COP2, 1'b0, 1'b1, 1'b1 /* WR */, MIPS16 /* CA */, EJTAG /* EP */, FPU};

    //-----------------------------------------------------------------------------------
    // Performance counters (FEAT-026, MIPS32 PRA PerfCtl/PerfCnt). PerfCtl:
    //   [10:5] Event  0 cycles, 1 instructions completed, 2 EX stall cycles, 3 cycles with
    //                 no instruction in EX, 4-7 perf_event[7:4] from the core's surroundings
    //                 (mips32_1x4: I-cache fills, D-cache load misses, D-cache load hits,
    //                 snoop invalidations); events 8-63 count nothing.
    //   [4] IE   interrupt (Cause.PCI, merged into IP7 with the timer) while PerfCnt[31] = 1
    //   [3] U, [2] S, [1] K: count in user, supervisor or kernel mode with EXL = ERL = 0
    //   [0] EXL  count while Status.EXL = 1 and ERL = 0. Nothing counts while ERL = 1.
    // A counter read returns the value the counter holds from the next cycle, like Count.
    //-----------------------------------------------------------------------------------
    localparam int PC_EXL = 0, PC_K = 1, PC_S = 2, PC_U = 3, PC_IE = 4;
    function automatic logic perf_count_en(input logic [10:0] ctl, input logic [D-1:0] st,
                                           input logic [7:0] ev);
        logic mode;
        if (st[CP0_STATUS_ERL_BIT])      mode = 1'b0;
        else if (st[CP0_STATUS_EXL_BIT]) mode = ctl[PC_EXL];
        else case (st[CP0_STATUS_KSU_MSB:CP0_STATUS_KSU_LSB])
            2'd0:    mode = ctl[PC_K];
            2'd1:    mode = ctl[PC_S];
            2'd2:    mode = ctl[PC_U];
            default: mode = 1'b0;
        endcase
        return mode && (ctl[10:8] == 3'd0) && ev[ctl[7:5]];
    endfunction
    wire          w_mtc0_perfcnt0 = cp0_en && cp0_we && !exception_req && (cp0_addr == `CP0(25, 1));
    wire          w_mtc0_perfcnt1 = cp0_en && cp0_we && !exception_req && (cp0_addr == `CP0(25, 3));
    wire          w_perf_en0 = perf_count_en(r_cp0.r_perfctl0, r_cp0.r_status, perf_event);
    wire          w_perf_en1 = perf_count_en(r_cp0.r_perfctl1, r_cp0.r_status, perf_event);
    wire [D-1:0]  w_perfcnt0_inc, w_perfcnt1_inc;
    generate
        if (FAST_ADD) begin : g_fast_perf
            // The events come late in the clock, so they choose between a counter and its
            // successor, ready early, instead of entering the carry chain
            wire [D-1:0] w_plus0, w_plus1;
            alu_fast_add #(.D(D)) u_perf0_add
            (   .i_a(r_cp0.r_perfcnt0), .i_b({D{1'b0}}), .i_carry(1'b1), .o_sum(w_plus0), .o_carry());
            alu_fast_add #(.D(D)) u_perf1_add
            (   .i_a(r_cp0.r_perfcnt1), .i_b({D{1'b0}}), .i_carry(1'b1), .o_sum(w_plus1), .o_carry());
            assign w_perfcnt0_inc = w_perf_en0 ? w_plus0 : r_cp0.r_perfcnt0;
            assign w_perfcnt1_inc = w_perf_en1 ? w_plus1 : r_cp0.r_perfcnt1;
        end
        else begin : g_perf
            assign w_perfcnt0_inc = r_cp0.r_perfcnt0 + {{(D-1){1'b0}}, w_perf_en0};
            assign w_perfcnt1_inc = r_cp0.r_perfcnt1 + {{(D-1){1'b0}}, w_perf_en1};
        end
    endgenerate
    wire [D-1:0]  w_perfcnt0_next = w_mtc0_perfcnt0 ? cp0_wdata : w_perfcnt0_inc;
    wire [D-1:0]  w_perfcnt1_next = w_mtc0_perfcnt1 ? cp0_wdata : w_perfcnt1_inc;
    assign        w_pci = (r_cp0.r_perfctl0[PC_IE] & r_cp0.r_perfcnt0[D-1])
                        | (r_cp0.r_perfctl1[PC_IE] & r_cp0.r_perfcnt1[D-1]);

    //-----------------------------------------------------------------------------------
    // Register Write and Random Counter
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            // Zero all architectural state, then apply reset-value overrides
            r_cp0           <= '0;
            // Random initialises to N-1 so TLBWR starts at the top of the wired range
            r_cp0.r_random[TLB_IW-1:0] <= RANDOM_TOP;
            // Status.BEV = 1 and Status.ERL = 1 at reset (MIPS32 PRA §5.2.1): boot
            // vectors live in the BFC0_0xxx region, and kuseg is unmapped and uncached
            // until software clears ERL. ErrorEPC holds the restart PC on real silicon;
            // after a power-on reset it is unpredictable, so it resets to 0 here.
            r_cp0.r_status[CP0_STATUS_BEV_BIT] <= 1'b1;
            r_cp0.r_status[CP0_STATUS_ERL_BIT] <= 1'b1;
            r_cp0.r_config_k0 <= CP0_CONFIG_K0_RESET;
            cp0_ready  <= 1'b1;
            cp0_usable <= 1'b1;
        end else begin
            cp0_ready  <= 1'b1;
            cp0_usable <= 1'b1;

            //---------------------------------------------------------------------------
            // Exception entry (highest priority — overrides any in-flight MTC0)
            // Per MIPS32r2 PRA §6.3:
            //   EPC      ← PC of offending instr; if BD slot, ← PC of preceding branch
            //   Cause.BD ← exc_bd
            //   Cause.ExcCode ← exc_code
            //   BadVAddr ← exc_bad_vaddr  (only for AdEL/AdES/TLB-class — gated by WE)
            //   Status.EXL ← 1
            // EPC and Cause.BD are not updated if Status.EXL was already set (nested
            // exception while EXL=1 retains the original EPC/BD).
            //---------------------------------------------------------------------------
            //---------------------------------------------------------------------------
            // NMI / soft reset (FEAT-051 step 4): ErrorEPC ← restart PC (the branch when in
            // a delay slot); Status BEV ← 1, TS ← 0, SR ← soft reset, NMI ← NMI, ERL ← 1.
            // A soft reset also returns Config.K0 to its reset value and clears the
            // counters' IE (Config1-3 are constants here).
            //---------------------------------------------------------------------------
            if (exception_req && w_exc_reset_kind) begin
                r_cp0.r_errorepc <= exc_epc;
                r_cp0.r_status[CP0_STATUS_BEV_BIT] <= 1'b1;
                r_cp0.r_status[CP0_STATUS_TS_BIT]  <= 1'b0;
                r_cp0.r_status[CP0_STATUS_SR_BIT]  <= exc_soft_reset;
                r_cp0.r_status[CP0_STATUS_NMI_BIT] <= !exc_soft_reset;
                r_cp0.r_status[CP0_STATUS_ERL_BIT] <= 1'b1;
                if (exc_soft_reset) begin
                    r_cp0.r_config_k0  <= CP0_CONFIG_K0_RESET;
                    r_cp0.r_perfctl0[4] <= 1'b0;
                    r_cp0.r_perfctl1[4] <= 1'b0;
                    // Shadow sets as after a hard reset: the boot code runs in set 0
                    r_cp0.r_srs_ess <= 2'd0;
                    r_cp0.r_srs_pss <= 2'd0;
                    r_cp0.r_srs_css <= 2'd0;
                    r_cp0.r_srsmap  <= 16'd0;
                end
            end
            // A debug exception or a debug mode exception changes only the EJTAG registers
            else if (w_exc_ejtag_any) begin
            end
            else if (exception_req) begin
                if (!r_cp0.r_status[CP0_STATUS_EXL_BIT]) begin
                    r_cp0.r_epc                  <= exc_epc;
                    r_cp0.r_cause[CP0_CAUSE_BD_BIT] <= exc_bd;
                end
                // Shadow sets (MIPS32 PRA 6.1.2.1): with EXL, ERL and BEV clear the set in
                // use becomes PSS and the handler runs in ESS, or in SRSMap[VN] when the
                // interrupt is vectored
                if (w_srs_switch) begin
                    r_cp0.r_srs_pss <= r_cp0.r_srs_css;
                    r_cp0.r_srs_css <= w_srs_new;
                end
                r_cp0.r_cause[CP0_CAUSE_EXCCODE_MSB:CP0_CAUSE_EXCCODE_LSB] <= exc_code;
                r_cp0.r_cause[29:28] <= exc_ce;      // CE: meaningful for Coprocessor Unusable
                r_cp0.r_status[CP0_STATUS_EXL_BIT] <= 1'b1;
                if (exc_bad_vaddr_we)
                    r_cp0.r_badvaddr <= exc_bad_vaddr;
                // TLB exceptions: the refill handler finds the page from EntryHi/Context
                if (w_exc_tlb) begin
                    r_cp0.r_entryhi[31:13] <= exc_bad_vaddr[31:13];
                    if (w_esp) r_cp0.r_entryhi[12:11] <= exc_bad_vaddr[12:11];   // VPN2X
                    r_cp0.r_context[22:4]  <= exc_bad_vaddr[31:13];
                end
                // Machine Check (a TLB write would make two entries match): Status.TS
                if (exc_code == CP0_EXC_MCHECK)
                    r_cp0.r_status[CP0_STATUS_TS_BIT] <= 1'b1;
            end
            //---------------------------------------------------------------------------
            // ERET — clears Status.ERL when it is set, otherwise Status.EXL.  Writes no
            // register; the controller redirects the PC to ErrorEPC (ERL set) or EPC
            // via exception_vector / exception_taken combinationally below.
            //---------------------------------------------------------------------------
            else if (w_deret) begin
            end
            else if (eret_req) begin
                if (r_cp0.r_status[CP0_STATUS_ERL_BIT])
                    r_cp0.r_status[CP0_STATUS_ERL_BIT] <= 1'b0;
                else begin
                    r_cp0.r_status[CP0_STATUS_EXL_BIT] <= 1'b0;
                    // Back to the set the exception left (MIPS32 PRA, ERET)
                    if (SRS_ON && !r_cp0.r_status[CP0_STATUS_BEV_BIT])
                        r_cp0.r_srs_css <= r_cp0.r_srs_pss;
                end
            end

            //---------------------------------------------------------------------------
            // MTC0 register write — sparse case decode over implemented {rd, sel}
            // Unimplemented slots silently absorb the write per MIPS32 PRA §6.1.
            // Exception entry takes priority over MTC0 in the same cycle (the EX-stage
            // priority encoder guarantees they are mutually exclusive in practice, but
            // belt-and-braces here keeps the precedence explicit).
            //---------------------------------------------------------------------------
            else if (cp0_en && cp0_we) begin
                case (cp0_addr)
                    `CP0(0,  0): r_cp0.r_index    <= wmerge(r_cp0.r_index, cp0_wdata, INDEX_WMASK);
                    // Random {1,0} is read-only: the write is ignored
                    `CP0(2,  0): r_cp0.r_entrylo0 <= cp0_wdata & ENTRYLO_WMASK;
                    `CP0(3,  0): r_cp0.r_entrylo1 <= cp0_wdata & ENTRYLO_WMASK;
                    `CP0(4,  0): r_cp0.r_context  <= wmerge(r_cp0.r_context, cp0_wdata, CONTEXT_WMASK);
                    `CP0(5,  0): r_cp0.r_pagemask <= cp0_wdata & PAGEMASK_WMASK;
                    // PageGrain: ESP is r_esp above; cleared, it takes the 1 KB fields with it
                    `CP0(5,  1): if (SMALL_PAGES && !cp0_wdata[28]) begin
                        r_cp0.r_entryhi[12:11]  <= 2'd0;
                        r_cp0.r_pagemask[12:11] <= 2'd0;
                        r_cp0.r_entrylo0[27:26] <= 2'd0;
                        r_cp0.r_entrylo1[27:26] <= 2'd0;
                    end
                    `CP0(6,  0): r_cp0.r_wired    <= cp0_wdata & INDEX_WMASK;   // Random ← N-1 below
                    `CP0(8,  0): r_cp0.r_badvaddr <= cp0_wdata;  // SW-writable (debug); HW also captures
                    `CP0(9,  0): r_cp0.r_count    <= cp0_wdata;
                    `CP0(10, 0): r_cp0.r_entryhi  <= cp0_wdata & ENTRYHI_WMASK;
                    `CP0(11, 0): r_cp0.r_compare  <= cp0_wdata;
                    // FR is writable only with an FPU (FIR.F64 = 1); without one it reads 0
                    `CP0(12, 0): r_cp0.r_status   <= status_wmerge(r_cp0.r_status, cp0_wdata);
                    `CP0(12, 1): r_cp0.r_intctl   <= cp0_wdata & CP0_INTCTL_WMASK;
                    // SRSCtl: ESS and PSS are writable, HSS and CSS read-only
                    `CP0(12, 2): begin
                        r_cp0.r_srs_ess <= cp0_wdata[CP0_SRSCTL_ESS_LSB +: 2] & SRS_MASK;
                        r_cp0.r_srs_pss <= cp0_wdata[CP0_SRSCTL_PSS_LSB +: 2] & SRS_MASK;
                    end
                    `CP0(12, 3): r_cp0.r_srsmap   <= srsmap_wmask(cp0_wdata);
                    // IP[7:2] are hardware-driven (hw_irq); only IP[1:0] and other fields are SW-writable
                    `CP0(13, 0): begin
                        r_cp0.r_cause[31]    <= cp0_wdata[31];    // BD
                        r_cp0.r_cause[29:16] <= cp0_wdata[29:16]; // CE, DC, PCI, IV, WP (SW-writable); TI is hw-managed
                        r_cp0.r_cause[ 9: 0] <= cp0_wdata[ 9: 0]; // IP[1:0] + ExcCode (SW-writable)
                        // bits [15:10] = IP[7:2] are hw-driven; write-ignored here
                    end
                    `CP0(14, 0): r_cp0.r_epc      <= cp0_wdata;
                    // EBase: only bits [29:12] are software-writable
                    `CP0(15, 1): r_cp0.r_ebase[29:12] <= cp0_wdata[29:12];
                    // Config: only K0 is writable; PRId and Config1 are read-only
                    `CP0(16, 0): r_cp0.r_config_k0 <= cp0_wdata[2:0];
                    `CP0(30, 0): r_cp0.r_errorepc <= cp0_wdata;
                    `CP0(25, 0): r_cp0.r_perfctl0 <= cp0_wdata[10:0];
                    `CP0(25, 2): r_cp0.r_perfctl1 <= cp0_wdata[10:0];
                    // PerfCnt0/1 are written below (w_perfcnt*_next), with counting
                    default:     /* unimplemented — write-ignored */ ;
                endcase
            end
            else if (cp0_en && !cp0_we) begin
                if (cp0_tlbop == TLBOP_R) begin
                    // TLBR: copy the indexed TLB entry into EntryHi/EntryLo0/EntryLo1/PageMask
                    r_cp0.r_entryhi  <= tlb_read_entry_hi;
                    r_cp0.r_entrylo0 <= tlb_read_entry_lo0;
                    r_cp0.r_entrylo1 <= tlb_read_entry_lo1;
                    r_cp0.r_pagemask <= tlb_read_page_mask;
                end else if (cp0_tlbop == TLBOP_P) begin
                    // TLBP: Index.P = no match; Index = the matching entry
                    r_cp0.r_index <= w_index_probe;
                end
            end

            //---------------------------------------------------------------------------
            // Free-running Count register. A same-cycle MTC0 Count write wins so
            // software can explicitly seed/set Count deterministically.
            //---------------------------------------------------------------------------
            if (!w_mtc0_write_count && !(w_dm && !r_dbg_countdm))
                r_cp0.r_count <= r_cp0.r_count + {{(D-1){1'b0}}, 1'b1};

            // Performance counters: an MTC0 write wins over that cycle's event
            r_cp0.r_perfcnt0 <= w_perfcnt0_next;
            r_cp0.r_perfcnt1 <= w_perfcnt1_next;

            //---------------------------------------------------------------------------
            // Timer interrupt: Cause.TI sets when Count == Compare and is cleared by an
            // MTC0 write to Compare (MIPS32r2 PRA §9.19).  TI is merged into IP7.
            //---------------------------------------------------------------------------
            if (w_mtc0_write_compare)
                r_cp0.r_cause[CP0_CAUSE_TI_BIT] <= 1'b0;
            else if (r_cp0.r_count == r_cp0.r_compare)
                r_cp0.r_cause[CP0_CAUSE_TI_BIT] <= 1'b1;

            // Watch (FEAT-051 step 5): a match deferred by EXL or ERL sets Cause.WP; software
            // clears it (in the Watch handler, or the deferred exception repeats)
            if (watch_defer)
                r_cp0.r_cause[CP0_CAUSE_WP_BIT] <= 1'b1;

            //---------------------------------------------------------------------------
            // Random auto-decrement, wrapping at the Wired boundary; N-1 after a Wired write
            //---------------------------------------------------------------------------
            r_cp0.r_random[TLB_IW-1:0] <= random_next;
        end
    end

    //-----------------------------------------------------------------------------------
    // MFC0 Read Mux — sparse case decode, default reads as zero.
    //-----------------------------------------------------------------------------------
    always_comb begin
        case (cp0_read_addr)
            `CP0(0,  0): cp0_rdata_comb = r_cp0.r_index;
            `CP0(1,  0): cp0_rdata_comb = r_cp0.r_random;
            `CP0(2,  0): cp0_rdata_comb = r_cp0.r_entrylo0;
            `CP0(3,  0): cp0_rdata_comb = r_cp0.r_entrylo1;
            `CP0(4,  0): cp0_rdata_comb = r_cp0.r_context;
            `CP0(5,  0): cp0_rdata_comb = r_cp0.r_pagemask;
            `CP0(5,  1): cp0_rdata_comb = {3'd0, w_esp, 28'd0};      // PageGrain: ESP only
            `CP0(6,  0): cp0_rdata_comb = r_cp0.r_wired;
            `CP0(7,  0): cp0_rdata_comb = {28'd0, r_hwrena};
            `CP0(17, 0): cp0_rdata_comb = {4'd0, ll_paddr[31:4]};  // LLAddr: read-only
            `CP0(18, 0): cp0_rdata_comb = r_watchlo;
            `CP0(19, 0): cp0_rdata_comb = r_watchhi;
            `CP0(8,  0): cp0_rdata_comb = r_cp0.r_badvaddr;
            `CP0(9,  0): cp0_rdata_comb = r_cp0.r_count;
            `CP0(10, 0): cp0_rdata_comb = r_cp0.r_entryhi;
            `CP0(11, 0): cp0_rdata_comb = r_cp0.r_compare;
            `CP0(12, 0): cp0_rdata_comb = r_cp0.r_status;
            `CP0(12, 1): cp0_rdata_comb = CP0_INTCTL_RO | r_cp0.r_intctl;
            `CP0(12, 2): cp0_rdata_comb = srsctl_compose(r_cp0.r_srs_ess, r_cp0.r_srs_pss, r_cp0.r_srs_css, r_eic_ss);
            `CP0(12, 3): cp0_rdata_comb = srsmap_compose(r_cp0.r_srsmap);
            // Overlay hw_irq onto Cause.IP[7:2] (bits [15:10]) on every MFC0 read
            `CP0(13, 0): cp0_rdata_comb = {r_cp0.r_cause[31:27], w_pci, r_cp0.r_cause[25:16], w_ip_hw, r_cp0.r_cause[9:0]};
            `CP0(14, 0): cp0_rdata_comb = r_cp0.r_epc;
            `CP0(15, 0): cp0_rdata_comb = PRID;
            `CP0(15, 1): cp0_rdata_comb = w_ebase_read;
            `CP0(16, 0): cp0_rdata_comb = config_compose(r_cp0.r_config_k0);
            `CP0(16, 1): cp0_rdata_comb = CONFIG1_VALUE;
            `CP0(16, 2): cp0_rdata_comb = CP0_CONFIG2_VALUE;
            `CP0(16, 3): cp0_rdata_comb = CP0_CONFIG3_VALUE | (EIC_ENABLE ? CP0_CONFIG3_VEIC : 32'd0)
                                        | (SMALL_PAGES ? CP0_CONFIG3_SP : 32'd0);
            `CP0(30, 0): cp0_rdata_comb = r_cp0.r_errorepc;
            `CP0(23, 0): cp0_rdata_comb = EJTAG ? debug_compose(r_dbg_lsnm, r_dbg_countdm, r_dbg_sst) : 32'd0;
            `CP0(24, 0): cp0_rdata_comb = EJTAG ? r_depc   : 32'd0;
            `CP0(31, 0): cp0_rdata_comb = EJTAG ? r_desave : 32'd0;
            `CP0(25, 0): cp0_rdata_comb = {1'b1, 20'd0, r_cp0.r_perfctl0};
            `CP0(25, 1): cp0_rdata_comb = r_cp0.r_perfcnt0;
            `CP0(25, 2): cp0_rdata_comb = {1'b0, 20'd0, r_cp0.r_perfctl1};
            `CP0(25, 3): cp0_rdata_comb = r_cp0.r_perfcnt1;
            default:     cp0_rdata_comb = '0;
        endcase
    end

    always_comb begin
        random_next = (w_mtc0_wired || (r_cp0.r_random[TLB_IW-1:0] <= r_cp0.r_wired[TLB_IW-1:0]))
                    ? RANDOM_TOP : r_cp0.r_random[TLB_IW-1:0] - 1'b1;
        cp0_rdata_next = cp0_rdata_comb;

        if (cp0_en && cp0_we && (cp0_addr == cp0_read_addr)) begin
            case (cp0_addr)
                `CP0(8,  0),
                `CP0(9,  0), `CP0(11, 0),
                `CP0(14, 0), `CP0(30, 0): cp0_rdata_next = cp0_wdata;
                `CP0(12, 0): cp0_rdata_next = status_wmerge(r_cp0.r_status, cp0_wdata);
                `CP0(12, 1): cp0_rdata_next = CP0_INTCTL_RO | (cp0_wdata & CP0_INTCTL_WMASK);
                `CP0(12, 2): cp0_rdata_next = srsctl_compose(cp0_wdata[CP0_SRSCTL_ESS_LSB +: 2] & SRS_MASK,
                                                             cp0_wdata[CP0_SRSCTL_PSS_LSB +: 2] & SRS_MASK,
                                                             r_cp0.r_srs_css, r_eic_ss);
                `CP0(12, 3): cp0_rdata_next = srsmap_compose(srsmap_wmask(cp0_wdata));
                `CP0(0,  0): cp0_rdata_next = wmerge(r_cp0.r_index, cp0_wdata, INDEX_WMASK);
                `CP0(2,  0), `CP0(3,  0): cp0_rdata_next = cp0_wdata & ENTRYLO_WMASK;
                `CP0(4,  0): cp0_rdata_next = wmerge(r_cp0.r_context, cp0_wdata, CONTEXT_WMASK);
                `CP0(5,  0): cp0_rdata_next = cp0_wdata & PAGEMASK_WMASK;
                `CP0(5,  1): cp0_rdata_next = {3'd0, SMALL_PAGES && cp0_wdata[28], 28'd0};
                `CP0(6,  0): cp0_rdata_next = cp0_wdata & INDEX_WMASK;
                `CP0(7,  0): cp0_rdata_next = {28'd0, cp0_wdata[3:0]};
                `CP0(18, 0): cp0_rdata_next = cp0_wdata;
                `CP0(19, 0): cp0_rdata_next = watchhi_wmerge(r_watchhi, cp0_wdata);
                `CP0(10, 0): cp0_rdata_next = cp0_wdata & ENTRYHI_WMASK;
                `CP0(13, 0):
                    cp0_rdata_next = {cp0_wdata[31], r_cp0.r_cause[CP0_CAUSE_TI_BIT], cp0_wdata[29:27], w_pci,
                                      cp0_wdata[25:16], w_ip_hw, cp0_wdata[9:0]};
                `CP0(25, 0): cp0_rdata_next = {1'b1, 20'd0, cp0_wdata[10:0]};
                `CP0(25, 2): cp0_rdata_next = {1'b0, 20'd0, cp0_wdata[10:0]};
                `CP0(15, 1):
                    cp0_rdata_next = {2'b10, cp0_wdata[29:12], 2'b00, CORE_ID[9:0]};
                `CP0(16, 0): cp0_rdata_next = config_compose(cp0_wdata[2:0]);
                `CP0(23, 0): if (EJTAG) cp0_rdata_next = debug_compose(cp0_wdata[28], cp0_wdata[25], cp0_wdata[8]);
                `CP0(24, 0), `CP0(31, 0): if (EJTAG) cp0_rdata_next = cp0_wdata;
                default: ;
            endcase
        end else if (cp0_en && !cp0_we) begin
            if ((cp0_tlbop == TLBOP_R) && (cp0_read_addr == `CP0(2, 0)))
                cp0_rdata_next = tlb_read_entry_lo0;
            else if ((cp0_tlbop == TLBOP_R) && (cp0_read_addr == `CP0(3, 0)))
                cp0_rdata_next = tlb_read_entry_lo1;
            else if ((cp0_tlbop == TLBOP_R) && (cp0_read_addr == `CP0(5, 0)))
                cp0_rdata_next = tlb_read_page_mask;
            else if ((cp0_tlbop == TLBOP_R) && (cp0_read_addr == `CP0(10, 0)))
                cp0_rdata_next = tlb_read_entry_hi;
            else if ((cp0_tlbop == TLBOP_P) && (cp0_read_addr == `CP0(0, 0)))
                cp0_rdata_next = w_index_probe;
        end

        if ((cp0_read_addr == `CP0(9, 0)) && !w_mtc0_write_count)
            cp0_rdata_next = r_cp0.r_count + {{(D-1){1'b0}}, !(w_dm && !r_dbg_countdm)};
        if (cp0_read_addr == `CP0(1, 0))
            cp0_rdata_next = {{(D-TLB_IW){1'b0}}, random_next};
        if (cp0_read_addr == `CP0(25, 1)) cp0_rdata_next = w_perfcnt0_next;
        if (cp0_read_addr == `CP0(25, 3)) cp0_rdata_next = w_perfcnt1_next;
    end

    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n)
            cp0_rdata_q <= '0;
        else
            cp0_rdata_q <= cp0_rdata_next;
    end

    // EIC (FEAT-051 step 4): the level and set of the EIC interrupt last taken
    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_eic_ripl <= 6'd0;
            r_eic_ss   <= 2'd0;
        end else if (o_eic_ack) begin
            r_eic_ripl <= hw_irq;
            r_eic_ss   <= w_eicss;
        end
    end

    //-----------------------------------------------------------------------------------
    // Exception Vector Composition (MIPS32r2 PRA §6.4)
    //
    //   Status.BEV = 1 (boot vectors active):
    //     TLB refill →  0xBFC0_0200
    //     General    →  0xBFC0_0380
    //     Interrupt  →  0xBFC0_0400   (if Cause.IV=1, else general path)
    //   Status.BEV = 0 (normal vectors, base from EBase):
    //     base = { w_ebase_sw, 12'h000 }   (EBase[31:12] | 2'b10 prefix; reset = 0x8000_0000)
    //     TLB refill →  base + 0x000
    //     General    →  base + 0x180
    //     Interrupt  →  base + 0x200      (if Cause.IV=1, else general path)
    //                   +  VN * (IntCtl.VS << 5)   when VS != 0 (vectored interrupts,
    //                   FEAT-051 step 4). VN is the highest pending and enabled line:
    //                   IP7 (HW5) = 7 ... IP2 (HW0) = 2, IP1 = 1, IP0 = 0. BEV = 1 keeps
    //                   the single interrupt vector whatever VS holds.
    //                   In EIC mode VN is the controller's RIPL (hw_irq, 0..63) instead.
    //
    // For ERET, the vector is ErrorEPC while Status.ERL is set, else EPC.  Exception requests take priority over ERET
    // (mutually exclusive in practice but explicit here).
    //-----------------------------------------------------------------------------------
    logic [15:0]  w_exc_offset;        // 0x200 + 63 * 0x3E0 = 0xF620 fits in 16 bits
    logic [D-1:0] w_exc_base;          // Declared before its use as a port connection below, where a
                                       // later declaration would make an implicit 1-bit net
    wire  [D-1:0] w_exc_vector;        // w_exc_base + w_exc_offset
    generate
        if (FAST_ADD) begin : g_fast_vector
            alu_fast_add #(.D(D)) u_vector_add
            (   .i_a(w_exc_base), .i_b({{(D-16){1'b0}}, w_exc_offset}), .i_carry(1'b0), .o_sum(w_exc_vector), .o_carry());
        end
        else begin : g_vector
            assign w_exc_vector = w_exc_base + {{(D-16){1'b0}}, w_exc_offset};
        end
    endgenerate
    logic [5:0]   w_vec_num;
    logic [7:0]   w_vec_lines;
    logic         w_use_iv;
    logic [7:0]   w_pending_ip;

    always_comb begin
        w_pending_ip = {w_ip_hw, r_cp0.r_cause[9:8]};
        // EIC mode: Status[15:10] is IPL, and the controller's request is taken when RIPL > IPL
        interrupt_pending = r_cp0.r_status[CP0_STATUS_IE_BIT] && !w_dm
                            && !r_cp0.r_status[CP0_STATUS_EXL_BIT]
                            && !r_cp0.r_status[CP0_STATUS_ERL_BIT]
                            && (w_eic_mode ? (hw_irq > r_cp0.r_status[CP0_STATUS_IM_MSB:CP0_STATUS_IM_LSB+2])
                                           : (|(w_pending_ip & r_cp0.r_status[CP0_STATUS_IM_MSB:CP0_STATUS_IM_LSB])));

        w_use_iv = r_cp0.r_cause[CP0_CAUSE_IV_BIT] && (exc_code == CP0_EXC_INT);
        // Vector number: priority encoder over the pending and enabled lines, IP7 first
        w_vec_lines = w_pending_ip & r_cp0.r_status[CP0_STATUS_IM_MSB:CP0_STATUS_IM_LSB];
        w_vec_num = 6'd0;
        for (int i = 0; i < 8; i++)
            if (w_vec_lines[i])
                w_vec_num = 6'(i);
        if (w_eic_mode)
            w_vec_num = hw_irq;
        // The refill vector applies only when the miss occurs with Status.EXL clear;
        // a miss inside an exception handler uses the general vector.
        if (exc_tlb_refill && !r_cp0.r_status[CP0_STATUS_EXL_BIT])
            w_exc_offset = {4'd0, CP0_OFFSET_TLBREFILL};
        else if (w_use_iv && !r_cp0.r_status[CP0_STATUS_BEV_BIT])
            w_exc_offset = {4'd0, CP0_OFFSET_INTERRUPT}
                         + ({10'd0, w_vec_num} * {6'd0, r_cp0.r_intctl[CP0_INTCTL_VS_MSB:CP0_INTCTL_VS_LSB], 5'd0});
        else if (w_use_iv)
            w_exc_offset = {4'd0, CP0_OFFSET_INTERRUPT};
        else
            w_exc_offset = {4'd0, CP0_OFFSET_GENERAL};

        // Shadow sets: the handler's set is SRSMap[VN] for a vectored interrupt (IV, BEV = 0,
        // VS != 0), else ESS. Nothing changes with EXL, ERL or BEV set, or without sets.
        // In EIC mode the controller names the set (eic_ss, SRSCtl.EICSS) and SRSMap is unused.
        if (w_use_iv && w_eic_mode)
            w_srs_new = w_eicss;
        else if (w_use_iv && !r_cp0.r_status[CP0_STATUS_BEV_BIT]
                 && (r_cp0.r_intctl[CP0_INTCTL_VS_MSB:CP0_INTCTL_VS_LSB] != 5'd0))
            w_srs_new = r_cp0.r_srsmap[2*w_vec_num[2:0] +: 2];
        else
            w_srs_new = r_cp0.r_srs_ess;
        w_srs_switch = SRS_ON && !r_cp0.r_status[CP0_STATUS_EXL_BIT]
                     && !r_cp0.r_status[CP0_STATUS_ERL_BIT] && !r_cp0.r_status[CP0_STATUS_BEV_BIT];

        if (r_cp0.r_status[CP0_STATUS_BEV_BIT])
            w_exc_base = CP0_BEV_VECTOR_BASE;
        else
            // EBase[31] is constant 1 per spec; CORE_ID lives in [9:0] and is not
            // part of the vector base.  We zero [11:0] before adding the offset.
            w_exc_base = {2'b10, w_ebase_sw, 12'h000};

        if (exception_req && w_exc_reset_kind)
            exception_vector = CP0_RESET_VECTOR;
        else if (w_exc_ejtag_any)
            exception_vector = i_probtrap ? 32'hFF20_0200 : DEBUG_VECTOR;
        else if (exception_req)
            exception_vector = w_exc_vector;
        else if (w_deret)
            exception_vector = r_depc;
        else if (eret_req)
            exception_vector = r_cp0.r_status[CP0_STATUS_ERL_BIT] ? r_cp0.r_errorepc
                                                                  : r_cp0.r_epc;
        else
            exception_vector = '0;

        exception_taken = exception_req | eret_req | w_deret;
    end

    //-----------------------------------------------------------------------------------
    // TLB Management Outputs
    // tlb_we is combinational so the mmu sees it as a one-cycle write pulse aligned
    // with the EX stage.  tlb_entry_hi/lo are the committed register values — by the
    // time TLBWI/TLBWR reaches EX, the preceding MTC0s have already written the regs.
    //-----------------------------------------------------------------------------------
    always_comb begin
        tlb_we       = cp0_en && ((cp0_tlbop == TLBOP_WI) || (cp0_tlbop == TLBOP_WR));
        tlb_entry_hi  = r_cp0.r_entryhi;
        tlb_entry_lo0 = r_cp0.r_entrylo0;
        tlb_entry_lo1 = r_cp0.r_entrylo1;
        tlb_page_mask = r_cp0.r_pagemask;
        tlb_asid      = r_cp0.r_entryhi[7:0];
        // For the MMUs' registered ASID matches (ASID_PIPE). o_asid_we has the priorities of
        // the register write above and comes late; o_asid_d does not wait for it
        o_asid_d      = cp0_we ? cp0_wdata[7:0] : tlb_read_entry_hi[7:0];
        o_asid_we     = cp0_en && !exception_req && !w_exc_ejtag_any && !w_deret && !eret_req
                        && (cp0_we ? (cp0_addr == `CP0(10, 0)) : (cp0_tlbop == TLBOP_R));
        o_status_erl = r_cp0.r_status[CP0_STATUS_ERL_BIT];
        o_kseg0_cacheable = (r_cp0.r_config_k0 != CP0_CONFIG_K0_UNCACHED);
        // User mode (MIPS32 PRA 3.3): KSU = 10 with EXL and ERL clear. Supervisor mode is
        // not implemented, so KSU = 01 is kernel.
        o_user_mode = !w_dm && (r_cp0.r_status[CP0_STATUS_KSU_MSB:CP0_STATUS_KSU_LSB] == 2'b10)
                      && !r_cp0.r_status[CP0_STATUS_EXL_BIT] && !r_cp0.r_status[CP0_STATUS_ERL_BIT];
        o_status_cu = r_cp0.r_status[30:28];
        o_status_fr = r_cp0.r_status[CP0_STATUS_FR_BIT];
        o_srs_css   = r_cp0.r_srs_css;
        o_srs_pss   = r_cp0.r_srs_pss;
        // EIC: the core's own interrupt sources go to the controller, and the take is acknowledged
        o_eic_local = EIC_ENABLE ? {w_pci, r_cp0.r_cause[CP0_CAUSE_TI_BIT], r_cp0.r_cause[9:8]} : 4'd0;
        o_eic_ack   = EIC_ENABLE && w_exc_general && w_use_iv && w_eic_mode;

        // TLBWR writes the entry at Random; TLBWI, TLBR (and the write check) use Index
        if (cp0_tlbop == TLBOP_WR)
            tlb_index = r_cp0.r_random[4:0];            // TLBWR
        else
            tlb_index = r_cp0.r_index[4:0];             // TLBWI, TLBR
    end

    `undef CP0

`ifndef SYNTHESIS
    //-----------------------------------------------------------------------------------
    // SVA — Exception and TLB-operation hardening checks
    //-----------------------------------------------------------------------------------
    property p_exception_sets_exl;
        @(posedge i_clk) disable iff (!i_rst_n)
        (w_exc_general) |=> r_cp0.r_status[CP0_STATUS_EXL_BIT];
    endproperty
    a_exception_sets_exl: assert property (p_exception_sets_exl)
        else $error("coprocessor_0: exception_req did not set Status.EXL");

    property p_exception_latches_exc_code;
        @(posedge i_clk) disable iff (!i_rst_n)
        (w_exc_general)
            |=> (r_cp0.r_cause[CP0_CAUSE_EXCCODE_MSB:CP0_CAUSE_EXCCODE_LSB] == $past(exc_code));
    endproperty
    a_exception_latches_exc_code: assert property (p_exception_latches_exc_code)
        else $error("coprocessor_0: Cause.ExcCode mismatch after exception_req");

    property p_exception_latches_epc_when_exl_clear;
        @(posedge i_clk) disable iff (!i_rst_n)
        (w_exc_general && !$past(r_cp0.r_status[CP0_STATUS_EXL_BIT]))
            |=> (r_cp0.r_epc == $past(exc_epc));
    endproperty
    a_exception_latches_epc_when_exl_clear: assert property (p_exception_latches_epc_when_exl_clear)
        else $error("coprocessor_0: EPC not updated on first-level exception");

    // NMI / soft reset: ErrorEPC, ERL and the reset vector (FEAT-051 step 4)
    property p_reset_kind_entry;
        @(posedge i_clk) disable iff (!i_rst_n)
        (exception_req && w_exc_reset_kind)
            |-> (exception_vector == CP0_RESET_VECTOR)
            ##1 (r_cp0.r_errorepc == $past(exc_epc)) && r_cp0.r_status[CP0_STATUS_ERL_BIT]
                && r_cp0.r_status[CP0_STATUS_BEV_BIT]
                && (r_cp0.r_status[CP0_STATUS_SR_BIT] == $past(exc_soft_reset))
                && (r_cp0.r_status[CP0_STATUS_NMI_BIT] == !$past(exc_soft_reset));
    endproperty
    a_reset_kind_entry: assert property (p_reset_kind_entry)
        else $error("coprocessor_0: NMI / soft reset entry wrong (vector, ErrorEPC or Status)");

    // Shadow sets (FEAT-051 step 4): entry with EXL, ERL and BEV clear switches the set,
    // ERET with ERL and BEV clear switches back, and no set number exceeds HSS
    property p_srs_entry;
        @(posedge i_clk) disable iff (!i_rst_n)
        (w_exc_general && w_srs_switch)
            |=> (r_cp0.r_srs_css == $past(w_srs_new)) && (r_cp0.r_srs_pss == $past(r_cp0.r_srs_css));
    endproperty
    a_srs_entry: assert property (p_srs_entry)
        else $error("coprocessor_0: shadow set not switched on exception entry");

    property p_srs_eret;
        @(posedge i_clk) disable iff (!i_rst_n)
        (eret_req && !exception_req && SRS_ON && !r_cp0.r_status[CP0_STATUS_ERL_BIT]
         && !r_cp0.r_status[CP0_STATUS_BEV_BIT])
            |=> (r_cp0.r_srs_css == $past(r_cp0.r_srs_pss));
    endproperty
    a_srs_eret: assert property (p_srs_eret)
        else $error("coprocessor_0: ERET did not restore SRSCtl.CSS from PSS");

    property p_srs_in_range;
        @(posedge i_clk) disable iff (!i_rst_n)
        ((r_cp0.r_srs_css & ~SRS_MASK) == 2'd0) && ((r_cp0.r_srs_pss & ~SRS_MASK) == 2'd0);
    endproperty
    a_srs_in_range: assert property (p_srs_in_range)
        else $error("coprocessor_0: a shadow set number exceeds SRSCtl.HSS");

    // EIC (FEAT-051 step 4): without EIC_ENABLE nothing goes out and nothing is acknowledged;
    // a taken EIC interrupt vectors by RIPL
    property p_eic_off;
        @(posedge i_clk) disable iff (!i_rst_n)
        !EIC_ENABLE |-> (!w_eic_mode && !o_eic_ack && (o_eic_local == 4'd0));
    endproperty
    a_eic_off: assert property (p_eic_off)
        else $error("coprocessor_0: EIC signals active with EIC_ENABLE = 0");

    property p_eic_vector;
        @(posedge i_clk) disable iff (!i_rst_n)
        o_eic_ack |-> (exception_vector == w_exc_base + {20'd0, CP0_OFFSET_INTERRUPT}
                       + {16'd0, {10'd0, hw_irq} * {6'd0, r_cp0.r_intctl[CP0_INTCTL_VS_MSB:CP0_INTCTL_VS_LSB], 5'd0}});
    endproperty
    a_eic_vector: assert property (p_eic_vector)
        else $error("coprocessor_0: EIC interrupt vector is not 0x200 + RIPL * VS * 32");

    property p_exception_latches_badvaddr_when_enabled;
        @(posedge i_clk) disable iff (!i_rst_n)
        (w_exc_general && exc_bad_vaddr_we) |=> (r_cp0.r_badvaddr == $past(exc_bad_vaddr));
    endproperty
    a_exception_latches_badvaddr_when_enabled: assert property (p_exception_latches_badvaddr_when_enabled)
        else $error("coprocessor_0: BadVAddr mismatch after exception capture");

    property p_eret_clears_erl;
        @(posedge i_clk) disable iff (!i_rst_n)
        (eret_req && !exception_req && $past(r_cp0.r_status[CP0_STATUS_ERL_BIT]))
            |=> !r_cp0.r_status[CP0_STATUS_ERL_BIT];
    endproperty
    a_eret_clears_erl: assert property (p_eret_clears_erl)
        else $error("coprocessor_0: ERET did not clear Status.ERL");

    property p_eret_vector_follows_erl;
        @(posedge i_clk) disable iff (!i_rst_n)
        (eret_req && !exception_req)
            |-> (exception_vector == (r_cp0.r_status[CP0_STATUS_ERL_BIT] ? r_cp0.r_errorepc
                                                                         : r_cp0.r_epc));
    endproperty
    a_eret_vector_follows_erl: assert property (p_eret_vector_follows_erl)
        else $error("coprocessor_0: ERET target is not ErrorEPC (ERL set) or EPC (ERL clear)");

    property p_eret_clears_exl;
        @(posedge i_clk) disable iff (!i_rst_n)
        (eret_req && !exception_req && !$past(r_cp0.r_status[CP0_STATUS_ERL_BIT]))
            |=> !r_cp0.r_status[CP0_STATUS_EXL_BIT];
    endproperty
    a_eret_clears_exl: assert property (p_eret_clears_exl)
        else $error("coprocessor_0: ERET did not clear Status.EXL");

    property p_tlbr_updates_entry_regs;
        @(posedge i_clk) disable iff (!i_rst_n)
        (cp0_en && !cp0_we && !exception_req && (cp0_tlbop == TLBOP_R))
            |=> ((r_cp0.r_entryhi == $past(tlb_read_entry_hi))
                 && (r_cp0.r_entrylo0 == $past(tlb_read_entry_lo0))
                 && (r_cp0.r_entrylo1 == $past(tlb_read_entry_lo1))
                 && (r_cp0.r_pagemask == $past(tlb_read_page_mask)));
    endproperty
    a_tlbr_updates_entry_regs: assert property (p_tlbr_updates_entry_regs)
        else $error("coprocessor_0: TLBR did not latch MMU readback entry");

    property p_tlbp_updates_index;
        @(posedge i_clk) disable iff (!i_rst_n)
        (cp0_en && !cp0_we && !exception_req && (cp0_tlbop == TLBOP_P))
            |=> ((r_cp0.r_index[31] == !$past(tlb_probe_hit))
                 && (r_cp0.r_index[TLB_IW-1:0] == $past(tlb_probe_index[TLB_IW-1:0])));
    endproperty
    a_tlbp_updates_index: assert property (p_tlbp_updates_index)
        else $error("coprocessor_0: TLBP did not update Index.P/index field correctly");

    property p_interrupt_pending_formula;
        @(posedge i_clk) disable iff (!i_rst_n)
        (interrupt_pending
            == (r_cp0.r_status[CP0_STATUS_IE_BIT]
                && !w_dm                                   // none in debug mode (FEAT-051 step 9)
                && !r_cp0.r_status[CP0_STATUS_EXL_BIT]
                && !r_cp0.r_status[CP0_STATUS_ERL_BIT]
                && (w_eic_mode
                    ? (hw_irq > r_cp0.r_status[CP0_STATUS_IM_MSB:CP0_STATUS_IM_LSB+2])
                    : (|(({w_ip_hw, r_cp0.r_cause[9:8]})
                         & r_cp0.r_status[CP0_STATUS_IM_MSB:CP0_STATUS_IM_LSB])))));
    endproperty
    a_interrupt_pending_formula: assert property (p_interrupt_pending_formula)
        else $error("coprocessor_0: interrupt_pending formula mismatch");

    property p_cp0_ready_always_high;
        @(posedge i_clk) disable iff (!i_rst_n)
        cp0_ready;
    endproperty
    a_cp0_ready_always_high: assert property (p_cp0_ready_always_high)
        else $error("coprocessor_0: cp0_ready deasserted but stub contract requires always-ready");

    //-----------------------------------------------------------------------------------
    // SVA — EBase[CPUNum] read-only smoke test
    // Per MIPS32r2 PRA §9.42, EBase[9:0] = CPUNum is hardware-tied and read-only.
    // The DUT composes the read value from CORE_ID, so any MFC0 of EBase that
    // returns a different value in [9:0] indicates either a wiring regression
    // (missing CORE_ID propagation) or an accidental write path through MTC0.
    // The check fires on every MFC0 to EBase, so a CORE_ID mismatch in the SoC
    // wrapper will trip immediately on the first read.
    //-----------------------------------------------------------------------------------
    property p_ebase_cpunum_readonly;
        @(posedge i_clk) disable iff (!i_rst_n)
        (cp0_en && !cp0_we && cp0_addr == CP0_EBASE)
            |-> (cp0_rdata[9:0] == CORE_ID[9:0]);
    endproperty
    a_ebase_cpunum_readonly: assert property (p_ebase_cpunum_readonly)
        else $error("coprocessor_0: EBase[CPUNum]=%0h, expected CORE_ID=%0h",
                    cp0_rdata[9:0], CORE_ID[9:0]);
`endif


    reg [7:0] f_sh; always_ff @(posedge i_clk or negedge i_rst_n) if (!i_rst_n) f_sh <= 8'd0; else if (o_asid_we) f_sh <= o_asid_d;
    assign f_ok = (f_sh == tlb_asid);
endmodule : coprocessor_0
`default_nettype wire