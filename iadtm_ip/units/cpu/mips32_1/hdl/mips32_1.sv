//---------------------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Author:       Kyle D. Gilsdorf
// Design Name:  MIPS32 Integer CPU — Single-Issue In-Order Pipeline
// Module Name:  mips32_1
// Description:
//   Top-level integration of the MIPS32 integer pipeline, memory sub-system,
//   and coprocessors.  Implements a 5-stage pipeline with a branch delay slot,
//   EX→RD forwarding, a software-managed TLB (via CP0), and a floating-point
//   register file (CP1 FPR + control registers).
//
// ── Pipeline Stage Diagram ───────────────────────────────────────────────────
//
//   Virtual PC
//       │
//       ▼
//   ┌──────────┐     ┌──────────────┐
//   │ u_immu   │────►│instruction_  │  IF / IF-stage
//   │ (IMMU)   │phys │memory        │  (u_instruction_memory)
//   └──────────┘  PC └──────────────┘
//       ▲                  │ if_instruction[31:0]
//       │                  │ if_instruction_valid
//       │                  │ if_program_counter (virtual)
//       │                  ▼
//   ┌───────────────────────────────────────────────────────────┐
//   │ u_program_counter                                         │  PC update
//   │   branch/jump target computed in RD; PC held on AHB stall │
//   └───────────────────────────────────────────────────────────┘
//                          │
//                          ▼
//   ┌───────────────────────────────────────────────────────────┐
//   │ u_instruction_decoder                                     │  ID-stage
//   │   Decodes opcode → a/b/c addresses, immediate, jump/branch│
//   │   Drives if_stall / if_flush to upstream IF stage         │
//   └───────────────────────────────────────────────────────────┘
//                          │ id_* signals
//                          ▼
//   ┌──────────────────────────────────────────────────────────┐
//   │ u_registers                                              │  RD-stage
//   │   Register file read (id_a/b/c_adr → rd_a/b/c_dat)       │
//   │   Write-before-read bypass for WB→RD (distance=2) hazard │
//   └──────────────────────────────────────────────────────────┘
//           │                   ▲
//           │ rd_* signals      │ wb_* signals (write-back)
//           ▼                   │
//   ┌──────────────────────────────────────────────────────────┐
//   │ EX-stage (inline logic + sub-unit outputs)               │  EX-stage
//   │                                                          │
//   │  EX→RD forwarding (distance=1 RAW hazard):               │
//   │   ex_c_dat ──► fwd_a_dat / fwd_b_dat                     │
//   │                                                          │
//   │  ┌─────────┐  ALU result (ex_c_dat)                      │
//   │  │ u_alu   │──────────────────────────────────────────►  │
//   │  └─────────┘                                             │
//   │  ┌──────────────┐  CP0 read data (cp0_rdata)             │
//   │  │ u_coprocessor│──────────────────────────────────────► │
//   │  │     _0       │  TLB management (tlb_we/index/hi/lo)   │
//   │  └──────────────┘                                        │
//   │  ┌──────────────┐  CP1 FPR read (cp1_rdata)              │
//   │  │ u_coprocessor│  CP1 ctrl read (cp1_ctrl_rdata)        │
//   │  │     _1       │──────────────────────────────────────► │
//   │  └──────────────┘                                        │
//   └──────────────────────────────────────────────────────────┘
//           │
//           │ memory_address (virtual)
//           ▼
//   ┌──────────┐     ┌──────────────┐
//   │ u_dmmu   │────►│ u_data_memory│  MEM-stage
//   │ (DMMU)   │phys └──────────────┘  (u_data_memory)
//   └──────────┘
//           │
//           │ memory_read_data / ex_c_dat / cp0_rdata / cp1_*_rdata
//           ▼
//   ┌──────────────────────────────────────────────────────────┐
//   │ WB mux (combinational, no pipeline register)             │  WB-stage
//   │   loads    → memory_read_data                            │
//   │   MFC0     → cp0_rdata                                   │
//   │   MFC1/CFC1→ cp1_rdata / cp1_ctrl_rdata                  │
//   │   ALU/other→ ex_c_dat                                    │
//   │   Result   → wb_c_dat → u_registers write port           │
//   └──────────────────────────────────────────────────────────┘
//
//
// ── Memory / Address-Translation Map ────────────────────────────────────────
//
//   Virtual Address [31:0]
//   ┌──────────────────────────────────────────────────┐
//   │ vaddr[31:29] │ Segment  │ Translation            │
//   ├──────────────┼──────────┼────────────────────────┤
//   │ 3'b000-011   │ kuseg    │ TLB lookup (ASID-keyed │
//   │ 3'b100       │ kseg0    │ Direct: paddr={0,v[30:0│
//   │ 3'b101       │ kseg1    │ Direct: paddr={0,0,0,v[│
//   │ 3'b110       │ sseg     │ TLB lookup             │
//   │ 3'b111       │ kseg3    │ TLB lookup             │
//   └──────────────────────────────────────────────────┘
//
//   While CP0 Status.ERL is set (it is at reset), kuseg is unmapped and
//   uncached: paddr = vaddr, with no TLB lookup.
//
//   Both u_immu and u_dmmu hold copies of one MIPS32 Release 2 (4KEc) TLB: 16
//   dual entries (even/odd page pairs, PageMask 4 KB-256 MB, C field, 8-bit ASID),
//   written in lockstep by TLBWI / TLBWR through u_coprocessor_0. A write lands
//   only when the instruction commits (tlb_we_commit); one that would make two
//   entries match raises a Machine Check (exc_mcheck, ExcCode 24) instead.
//
//
// ── Coprocessor Integration ──────────────────────────────────────────────────
//
//   Instruction  │ Opcode / rs    │ Operation
//   ─────────────┼────────────────┼───────────────────────────────────────────
//   MTC0         │ COP0, rs=00100 │ GPR[rt] → CP0 register[rd, sel]
//   MFC0         │ COP0, rs=00000 │ CP0 register[rd, sel] → GPR[rt]  (1-cycle)
//   TLBWI        │ COP0, CO, func=000010 │ Write TLB[Index]
//   TLBWR        │ COP0, CO, func=000110 │ Write TLB[Random]
//   TLBR / TLBP  │ COP0, CO, func=000001 / 001000 │ Read TLB[Index] / probe EntryHi
//   MTC1         │ COP1, rs=00100 │ GPR[rt] → FPR[fs]
//   MFC1         │ COP1, rs=00000 │ FPR[fs] → GPR[rt]  (1-cycle read)
//   CTC1         │ COP1, rs=00110 │ GPR[rt] → CP1 ctrl reg[fs] (FCSR only)
//   CFC1         │ COP1, rs=00010 │ CP1 ctrl reg[fs] → GPR[rt] (FIR or FCSR)
//   MFC2 / CFC2  │ COP2, rs=00000 / 00010 │ CP2 data / control reg[rd] → GPR[rt]
//   MTC2 / CTC2  │ COP2, rs=00100 / 00110 │ GPR[rt] → CP2 data / control reg[rd]
//   BC2F/T(L)    │ COP2, rs=01000 │ branch on i_cop2_cond[cc] (cc = rt[4:2])
//   COP2 command │ COP2, rs=1xxxx │ instr[24:0] → o_cop2_cmd, o_cop2_cmd_valid
//   LWC2 / SWC2  │ op 110010 / 111010 │ memory ↔ CP2 data reg[rt]
//   The CP2 port (COP2_ENABLE = 1, the 4KEc's CP2 interface) needs Status.CU2; without
//   COP2_ENABLE every COP2 encoding raises Coprocessor Unusable (CE = 2).
//
//   CP0 addressing (MIPS32r2):  {rd[4:0], sel[2:0]} — 8 bits total.
//   CP1 addressing:             fs[4:0] only — 5 bits, no sel field on FPRs.
//
//
// ── Completion Roadmap ───────────────────────────────────────────────────────
//   · [DONE] Exception dispatch: i/d_tlb_miss, i/d_tlb_invalid, d_tlb_modified, SYSCALL/BREAK,
//     timer/HW interrupts and ERET drive CP0 Cause/BadVAddr/EPC and redirect the PC.
//   · [DONE] TLBR / TLBP instructions in CP0; the 4KEc TLB formats (FEAT-051 step 3).
//   · [DONE] CP1 FP arithmetic pipeline (ADD.S/SUB.S/MUL.S/DIV.S/C.cond.S).
//   · [DONE] CP1 LWC1/SWC1 load-store path and BC1T/BC1F branch decode.
//   · [DONE] cp1_fp_except → CP0.Cause.FPE exception dispatch (enabled FP exceptions on
//     the op's last EX cycle, and Unimplemented Operation; BUG-066).
//   · Load-use stall for MFC0/MFC1 (currently relies on software NOP padding).
//   · Privileged-mode gating via CP0 Status (KSU, CU0/CU1 bits).
//   · [DONE] MFHC1 / MTHC1 upper-32-bit access path in CP1 (fpr_hi bank).
//
//
// ── Revision History ─────────────────────────────────────────────────────────
//   v1.0  2018-XX-XX  KDG  Initial release. Five-stage pipeline, MIPS32r1
//                          flat 32-entry CP0 register file (rd-only addressing).
//   v2.0  2026-05-06  KDG  Migrated CP0 addressing to MIPS32r2 {rd, sel}
//                          composite (8 bits). Added local parameter OC=8 to
//                          decouple CP0 address width from GPR address width.
//                          Split rd_cp_adr into rd_cp0_adr (8b) and rd_cp1_adr
//                          (5b) so CP1 — which has no sel field — keeps its
//                          original width. Added CORE_ID propagation to CP0
//                          for per-core EBase[CPUNum] in the quad-core SoC.
//---------------------------------------------------------------------------------------
import mips32_1_hdl_pkg::*;
import coprocessor_0_hdl_pkg::CP0_EXC_ADEL,
       coprocessor_0_hdl_pkg::CP0_EXC_IBE,
       coprocessor_0_hdl_pkg::CP0_EXC_DBE,
    coprocessor_0_hdl_pkg::CP0_EXC_INT,
    coprocessor_0_hdl_pkg::CP0_EXC_MOD,
    coprocessor_0_hdl_pkg::CP0_EXC_TLBL,
    coprocessor_0_hdl_pkg::CP0_EXC_TLBS,
       coprocessor_0_hdl_pkg::CP0_EXC_ADES,
       coprocessor_0_hdl_pkg::CP0_EXC_SYS,
    coprocessor_0_hdl_pkg::CP0_EXC_BP,
    coprocessor_0_hdl_pkg::CP0_EXC_RI,
    coprocessor_0_hdl_pkg::CP0_EXC_OV,
    coprocessor_0_hdl_pkg::CP0_EXC_TRAP,
    coprocessor_0_hdl_pkg::CP0_EXC_FPE,
    coprocessor_0_hdl_pkg::CP0_EXC_MCHECK,
    coprocessor_0_hdl_pkg::CP0_EXC_WATCH,
    coprocessor_0_hdl_pkg::CP0_EXC_CPU;
`default_nettype wire
import math_common_pkg::clog2;
module mips32_1
#(  //---------------------------------//------------------------------------------------
    // Parameter(s)                    // Description(s)
    //---------------------------------//------------------------------------------------
    parameter int       A = 32,        // Bit-Width of Address bus
    parameter int       D = 32,        // Bit-Width of Data busses
    parameter int       I = 16,        // Bit-Width of Immediate field
    parameter int       T = 26,        // Bit-Width of Target field
    parameter int       R = 32,        // General Purpose Register Count (removable param)
    parameter int       O = clog2(R), // Register Address bus width in bits.
    parameter int       N = 16,        // TLB entry count (must match memory_management_unit/coprocessor_0)
    parameter int       CORE_ID = 0,   // Per-core CPUNum for EBase — must be unique across SoC instances
    parameter bit       LINE_PORT = 1'b0, // 1: an I-cache answers the o_iline_* line port (FEAT-039)
    parameter int       POSTED_STORES = 0, // R3000A mode only: 1 a store leaves EX into a two-entry
                                           // buffer; 2 and address phases overlap a posted
                                           // store's data phase (doc/MIPS32_1_LOAD_STORE_PLAN.md)
    parameter bit       LOAD_SLOT = 1'b0,  // R3000A mode only: 1 a GPR load leaves EX in its address
                                           // phase and its value lands later; an instruction that
                                           // reads it waits in RD (doc/MIPS32_1_LOAD_STORE_PLAN.md)
    parameter bit       NEXT_LINE = 1'b1, // 1: with LINE_PORT, look the next line up early (two fetch line buffers)
    parameter logic [8:0] ICACHE_CFG = 9'd0, // Config1 {IS, IL, IA} of the I-cache outside the core; 0 = none (FEAT-044)
    parameter logic [8:0] DCACHE_CFG = 9'd0, // Config1 {DS, DL, DA} of the D-cache outside the core; 0 = none
    parameter bit       FPU_ENABLE = 1'b1, // 0: no CP1 (FPU); CP1 encodings raise Coprocessor Unusable
                                          //    (CE = 1), Config1.FP = 0, and synthesis drops u_coprocessor_1
    parameter bit       COP2_ENABLE = 1'b0,// 1: the CP2 port is live (Config1.C2 = 1); 0: COP2 encodings
                                          //    raise Coprocessor Unusable (CE = 2), the port is idle
    parameter bit       R3000A = 1'b0,     // 1: R3000A mode (FEAT-051 step 6, doc/MIPS32_1_4KEC_R3000A_MAP.md
                                          //    section 3): MIPS I only, R3000 COP0 with RFE, load delay
                                          //    slot, cache isolation, no TLB. Needs FPU_ENABLE = 0
    parameter logic [31:0] R3000A_PRID = 32'h0000_0230, // PRId in the R3000A mode (R3000A Rev 3.0)
    parameter bit       TLB_ENABLE = 1'b0, // R3000A mode only: 1 builds the R3000's 64-entry TLB
                                          //    (memory_management_unit_r3000), its COP0 registers
                                          //    and TLBR/TLBWI/TLBWR/TLBP; 0 (the PS1) maps nothing
    parameter bit       BC0_ENABLE = 1'b0, // R3000A mode only: 1: BC0F and BC0T branch on "write buffer empty"
                                           //    (CpCond0 as the SGI IP4 wires it); 0 (the PS1): Reserved Instruction
    parameter bit       FPA_R2010 = 1'b0,  // R3000A mode only, with FPU_ENABLE = 1: the FPA is an R2010
                                           //    (FCR0, last-result latch), not an R3010
    parameter bit       FP_CMP_STAGE = 1'b0, // 1: C.cond, ABS and NEG take two clocks in EX, not one, for a
                                           //    faster clock. Ignored without an FPU
    parameter bit       R3K_CACHES = 1'b0, // R3000A mode only, with LINE_PORT = 1, WRITE_STROBES = 1
                                           //    and POSTED_STORES = 0: r3000_caches is on the bus
                                           //    ports. Accesses with SR.IsC set go out to it, and
                                           //    SR.CM and SR.PE report from it
    parameter int       SHADOW_SETS = 1,   // GPR shadow register sets: 1 (none), 2 or 4 (FEAT-051
                                          //    step 4; SRSCtl, SRSMap, RDPGPR/WRPGPR). The R3000A
                                          //    mode has one set whatever this says
    parameter bit       EIC_ENABLE = 1'b0, // 1: an external interrupt controller drives hw_irq as
                                          //    the encoded RIPL in EIC mode (Config3.VEIC; FEAT-051
                                          //    step 4). Ignored in the R3000A mode
    parameter bit       WRITE_STROBES = 1'b0,// 1: SWL/SWR go out on d_* as one word beat with
                                          //    d_HWSTRB naming its bytes (the completer has
                                          //    byte enables); 0: as AHB-Lite beats, d_HWSTRB
                                          //    then matching each beat's HSIZE/HADDR
    parameter bit       BIG_ENDIAN = 1'b0, // 1: big-endian (BE-32, word-invariant) data byte
                                          //    lanes and Config.BE = 1 (FEAT-051 step 8);
                                          //    d_HADDR[1:0] is the lane address (byte XOR 3,
                                          //    halfword XOR 2). Instruction words are unchanged
    parameter bit       EJTAG = 1'b0,      // 1: EJTAG debug mode, the processor side (FEAT-051
                                          //    step 9): SDBBP, DERET, single step, the dint
                                          //    input, Debug/DEPC/DESAVE, vector 0xBFC0_0480.
                                          //    Ignored in the R3000A mode
    parameter bit       MIPS16 = 1'b0,     // 1: the MIPS16e ASE (FEAT-051 step 10): the ISA mode
                                          //    bit, JALX, and 16-bit instructions expanded to
                                          //    MIPS32 ahead of decode; Config1.CA = 1. Ignored
                                          //    in the R3000A mode
    parameter bit       MULTIPLY_PIPE = 1'b0,// 1: a multiply or multiply-accumulate takes four clocks
                                          //    in EX (alu_multiply), for a faster clock; 0: one
    parameter bit       ADDRESS_PIPE = 1'b0,// 1: a load or store spends its first clock in EX on the
                                          //    data TLB alone and goes out from registers in the next
                                          //    (an SC one later still, its link compare registered
                                          //    too), for a faster clock. Ignored in the R3000A mode
    parameter bit       TLB_WRITE_PIPE = 1'b0, // 1: a TLBWI or TLBWR spends its first clock in EX on
                                          //    the check for a duplicate entry, for a faster clock.
                                          //    Ignored in the R3000A mode
    parameter bit       FAST_ADD = 1'b0,  // 1: prefix adders (alu_fast_add) for the ALU, addresses,
                                          //    branch targets, traps, vectors and performance
                                          //    counters, for an area-driven ASIC synthesis; same
                                          //    results and clocks
    parameter bit       SMALL_PAGES = 1'b0,// 1: 1 KB TLB pages (FEAT-051 step 12): PageGrain.ESP,
                                          //    Config3.SP = 1. Ignored in the R3000A mode
    parameter int       EJTAG_IBRK = 4,    // With EJTAG: hardware instruction breakpoints, 0, 2
                                          //    or 4 (FEAT-086; drseg IBS/IBAn/IBMn/IBASIDn/IBCn)
    parameter int       EJTAG_DBRK = 2,    // With EJTAG: hardware data breakpoints, 0, 1 or 2
                                          //    (FEAT-086; drseg DBS/DBAn/DBMn/DBASIDn/DBCn/DBVn)
    parameter logic [31:0] EJTAG_IDCODE = 32'h0000_1001 // With EJTAG: the TAP's IDCODE (Version,
                                          //    PartNumber, ManufID; bit 0 reads 1)
)  (//---------------------------------//------------------------------------------------
    // Global Signals                  // Description(s)
    //---------------------------------//------------------------------------------------
    input  wire         i_clk,           // Core Clock
    input  wire         i_rst_n,          // Asynchronous Reset, Synchronous Set (Active-Low)
    input  wire         ll_invalidate,   // Shared-path store completion invalidates LL reservation
    // --------------------------------//------------------------------------------------
    // AHB-Lite instruction Interface  // Descriptions(s)
    // --------------------------------//------------------------------------------------
    output wire         i_HSEL,        // AHB Select
    output wire         i_HWRITE,      // AHB Write Enable
    output wire [  1:0] i_HTRANS,      // AHB Transfer Type
    output wire [  2:0] i_HSIZE,       // AHB Burst Size
    output wire [  3:0] i_HPROT,       // AHB Protection
    output wire [A-1:0] i_HADDR,       // AHB Address
    output wire [D-1:0] i_HWDATA,      // AHB Write Data
    input  wire [D-1:0] i_HRDATA,      // AHB Read Data
    input  wire         i_HREADY,      // AHB Ready
    input  wire         i_HRESP,       // AHB Error, sampled with i_HREADY: IBE (R3000A mode; tie 0 if unused)
    //---------------------------------//------------------------------------------------
    // AHB-Lite Data Memory Interface  // Description(s)
    //---------------------------------//------------------------------------------------
    output wire         d_HSEL,        // AHB Select
    output wire         d_HWRITE,      // AHB Write Enable
    output wire [  1:0] d_HTRANS,      // AHB Transfer Type
    output wire [  2:0] d_HSIZE,       // AHB Burst Size
    output wire [  3:0] d_HPROT,       // AHB Protection
    output wire [A-1:0] d_HADDR,       // AHB Address
    output wire [D-1:0] d_HWDATA,      // AHB Write Data
    output wire [D/8-1:0] d_HWSTRB,    // AHB5 Write Strobes (byte lanes of d_HWDATA written)
    input  wire [D-1:0] d_HRDATA,      // AHB Read Data
    input  wire         d_HREADY,      // AHB Ready
    input  wire         d_HRESP,       // AHB Error, sampled with d_HREADY: DBE (R3000A mode; tie 0 if unused)
    //---------------------------------//------------------------------------------------
    // Hardware Interrupt Lines        // Descriptions
    //---------------------------------//------------------------------------------------
    input  wire [  5:0] hw_irq,        // HW interrupt lines HW5..HW0 → CP0.Cause.IP[7:2]
    input  wire [  3:0] perf_ext,      // Performance-counter events 4-7 from outside the core (tie 0 if none; FEAT-026)
    input  wire         nmi,           // Non-maskable interrupt: a rising edge requests one (the 4KEc's SI_NMI; FEAT-051 step 4). Tie 0 if unused; ignored in the R3000A mode
    input  wire         soft_reset,    // Soft reset: a rising edge requests one (FEAT-051 step 4). Tie 0 if unused; ignored in the R3000A mode
    input  wire         dint,          // Debug interrupt: a rising edge outside debug mode requests one (the 4KEc's EJ_DINT; FEAT-051 step 9). Tie 0 if unused; ignored without EJTAG
    input  wire [  3:0] eic_ss,        // EIC: shadow set for the interrupt hw_irq presents (the 4KEc's SI_EISS). Tie 0 without EIC_ENABLE
    output wire [  3:0] eic_local,     // EIC: {PCI, TI, IP1, IP0}, the core's own requests, for the controller to prioritize; 0 without EIC_ENABLE
    output wire         eic_ack,       // EIC: one clock when the core takes the interrupt hw_irq presents; 0 without EIC_ENABLE
    //---------------------------------//------------------------------------------------
    // Cache Maintenance               // Descriptions
    //---------------------------------//------------------------------------------------
    output logic        o_store_pending,    // A posted store has not reached the bus's data phase end: a fetch from memory must wait (0 without POSTED_STORES)
    output logic        o_icache_invalidate,// One-cycle pulse: a CACHE I-invalidate or SYNCI committed
    output logic        o_dcache_invalidate,// One-cycle pulse: a CACHE D-invalidate committed
    //---------------------------------//------------------------------------------------
    // I-cache Line Port (FEAT-039)    // Descriptions (tie the inputs to 0 when LINE_PORT = 0)
    //---------------------------------//------------------------------------------------
    output logic        o_iline_req,         // Look up the line at o_iline_addr this cycle
    output logic [A-1:0] o_iline_addr,       // Physical line address
    output logic        o_iline_cacheable,   // That fetch is cacheable
    input  wire         i_iline_hit,         // Next cycle: the I-cache holds the line...
    input  wire  [4*D-1:0] i_iline_data,     // ...and these are its four words (word 0 low)
    //---------------------------------//------------------------------------------------
    // Coprocessor 2 Port              // Descriptions (tie the inputs to 0 when COP2_ENABLE = 0)
    //---------------------------------//------------------------------------------------
    output logic [  4:0] o_cop2_reg_adr, // Register number: rd (moves) or rt (LWC2/SWC2)
    output logic         o_cop2_cn,      // 0 = data register, 1 = control register (CFC2/CTC2)
    output logic         o_cop2_wr,      // Write strobe: MTC2/CTC2 commits, or LWC2's data arrives
    output logic         o_cop2_rd,      // Read strobe: MFC2/CFC2 or SWC2 in EX
    output logic [D-1:0] o_cop2_wdat,    // Write data
    input  wire  [D-1:0] i_cop2_rdat,    // Read data for o_cop2_reg_adr/o_cop2_cn (combinational)
    output logic [ 24:0] o_cop2_cmd,     // COP2 command field (instr[24:0])
    output logic         o_cop2_cmd_valid,// Command issue strobe (the command commits)
    input  wire          i_cop2_busy,    // CP2 busy: a CP2 instruction waits in EX
    input  wire  [  7:0] i_cop2_cond,    // Condition codes for BC2F/BC2T
    //---------------------------------//------------------------------------------------
    // Cache Isolation (R3000A mode)   // Descriptions (0 when R3000A = 0)
    //---------------------------------//------------------------------------------------
    output logic         o_isc_store,    // A store with SR.IsC set committed (it reached no bus)
    output logic [A-1:0] o_isc_addr,     // ...its physical address (selects the I-cache line)
    //---------------------------------//------------------------------------------------
    // R3000 caches (R3K_CACHES)       // Descriptions (to and from r3000_caches; tie the
    //                                 //  inputs to 0 when R3K_CACHES = 0)
    //---------------------------------//------------------------------------------------
    output logic         o_cache_isolate,// SR.IsC: loads and stores stay in the cache
    output logic         o_cache_swap,   // SR.SwC: the I-cache and the D-cache change places
    output logic         o_cache_pz,     // SR.PZ: store zero parity
    input  wire          i_cache_cm_we,  // A load looked its cache up...
    input  wire          i_cache_cm,     // ...and missed: SR.CM
    input  wire          i_cache_perr,   // Cache parity error: sets SR.PE
    //---------------------------------//------------------------------------------------
    // Power                           // Descriptions
    //---------------------------------//------------------------------------------------
    output logic         o_sleep,        // WAIT holds the core until an enabled interrupt (FEAT-051)
    //---------------------------------//------------------------------------------------
    // EJTAG TAP (FEAT-086)            // Descriptions (with EJTAG; tie ej_trst_n low and the
    //                                 //  other inputs low when unused)
    //---------------------------------//------------------------------------------------
    input  wire          ej_tck,         // EJ_TCK: test clock, independent of i_clk
    input  wire          ej_tms,         // EJ_TMS: sampled on the rising edge of ej_tck
    input  wire          ej_tdi,         // EJ_TDI: sampled on the rising edge of ej_tck
    input  wire          ej_trst_n,      // EJ_TRST_N: asynchronous TAP reset; low when no probe
    output wire          ej_tdo,         // EJ_TDO: changes on the falling edge of ej_tck
    output wire          ej_tdo_oe,      // EJ_TDO is driven (Shift-IR, Shift-DR); else tristate
    output wire          ej_prrst,       // ECR.PrRst (ej_tck domain): the probe asks for a reset
    output wire          ej_perrst       // ECR.PerRst (ej_tck domain): peripheral reset
);

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------
    // CP0 address width: 8 bits = {rd[4:0], sel[2:0]} per MIPS32r2 PRA §6.1.
    // GPR / FPR / CP1-control addressing remain at O=5 bits (no sel field on those).
    // Defined locally rather than as a module parameter because the value is fixed
    // by the ISA and should never be overridden at instantiation time.
    localparam int OC = 8;

    //-----------------------------------------------------------------------------------
    // Local net declarations
    //-----------------------------------------------------------------------------------
    // Pipeline Control                 //------------------------------------------------
    wire          if_stall;             // instruction Fetch Pipeline Stall
    wire          if_flush;             // instruction Fetch Pipeline Flush
    wire          rd_stall;             // Register Data Phase Stall
    wire          rd_flush;             // Register Data Phase Flush
    wire          ex_stall;             // EX Stage Stall (driven by hazard/memory logic)
    wire          rd_side_stall;        // RD does not move: EX stalls, or RD waits (sl_hold, fcc_hold)
    wire          sl_hold;              // LOAD_SLOT: RD waits for the load slot (EX takes a bubble)
    wire          fcc_hold;             // BC1F/BC1T in RD waits for the condition (EX takes a bubble)
    // The load slot (LOAD_SLOT, R3000A mode): one GPR load that has left EX     //---------
    wire          sl_launch;            // EX's load goes out as the slot's and leaves EX
    wire          sl_done;              // The slot's data phase ends...
    wire [D-1:0]  sl_data;              // ...with this value (extended or merged)
    wire          sl_ok;                // The slot can take EX's load
    reg           sl_v;                 // A load is in the slot (outstanding, or not yet written)
    reg           sl_got;               // Its value has arrived (sl_dat)
    reg           sl_seen;              // ...one clock ago: RD's operand registers have taken it
    reg           sl_ds;                // Its delay slot has not left RD yet
    reg           sl_dsx;               // Its delay slot is in EX
    reg  [4:0]    sl_adr;               // Its destination (never $0)
    reg  [D-1:0]  sl_dat;               // Its value once arrived
    wire          sl_land;              // It is written into the register file this cycle
    wire          sl_cnl;               // Its delay slot, in EX, is a load to the same register: cancelled
    wire          sl_land_ok;           // It could be (nothing else writes, the delay slot has left RD)
    wire          sl_byp_v;             // RD's operand reads see its value...
    wire [D-1:0]  sl_byp_dat;           // ...this one
    wire          sl_ex_merge;          // An LWL/LWR in its delay slot, in EX, takes its value as it arrives
    wire          ex_flush;             // EX Stage Flush (driven by hazard/branch logic)
    // instruction Memory               //------------------------------------------------
    wire          if_instruction_valid; // instruction Valid
    wire [D-1:0]  if_instruction;       // instruction
    // Program counter                  //------------------------------------------------
    wire [ A-1:0] if_program_counter;   // Program counter (virtual)
    // instruction Decoder              //------------------------------------------------
    wire [D-1:0] id_instruction;        // instruction
    wire         id_instruction_valid;  // instruction Valid
    wire [O-1:0] id_a_adr;              // GPR A Address
    wire [O-1:0] id_b_adr;              // GPR B Address
    wire [O-1:0] id_c_adr;              // GPR C Address
    wire [I-1:0] id_immediate;          // Immediate Value
    wire [A-1:0] id_program_counter;    // Program counter
    wire         id_zero;               // zero Flag
    wire         id_jump;               // jump Flag
    wire [T-1:0] id_target;             // Target address for jumps
    wire         id_branch;             // branch Flag
    //                                  //-----------------------------------------------
    wire [D-1:0] rd_instruction;        // instruction (a bubble while sl_hold)
    wire [D-1:0] rd_instruction_q;      // the instruction RD holds
    wire         rd_instruction_valid_q;
    wire [D-1:0] rd_instruction_raw;    // instruction as fetched (R3000A trace; assigned below)
    wire [D-1:0] if_instruction_raw;    // fetched word, NOP on a fetch fault (assigned below)
    wire         rd_instruction_valid;  // instruction Valid
    wire [O-1:0] rd_a_adr;              // GPR A Address
    wire [O-1:0] rd_b_adr;              // GPR B Address
    wire [O-1:0] rd_c_adr;              // GPR C Address ($0 while sl_hold: EX's bubble writes nothing)
    wire [O-1:0] rd_c_adr_q;            // the one RD holds
    wire [I-1:0] rd_immediate;          // Immediate Value
    wire [A-1:0] rd_program_counter;    // Program counter
    wire         rd_zero;               // zero Flag
    wire         rd_jump;               // jump Flag
    wire [T-1:0] rd_target;             // Target address for jumps
    wire         rd_branch;             // branch Flag
    wire [D-1:0] rd_a_dat;              // First alu operand
    wire [D-1:0] rd_b_dat;              // Second alu Operand
    wire [D-1:0] rd_c_dat;              // Third alu Operand
    wire [D-1:0] rd_h_dat;              // Register Hi
    wire [D-1:0] rd_l_dat;              // Register Lo
    // Execute Stage                    //------------------------------------------------
    wire [O-1:0] ex_c_adr;              // GPR c register write back address.
    wire [D-1:0] ex_c_dat;              // GPR c register write back data.
    wire         ex_c_val;              // GPR c register write back enable.
    wire [D-1:0] ex_h_dat;              // GPR h register write back data.
    wire         ex_h_val;              // GPR h register write back enable.
    wire [D-1:0] ex_l_dat;              // GPR l register write back data
    wire         ex_l_val;              // GPR l register write back enable
    wire         ex_o_val;              // GPR OverFlow flag
    wire         ex_z_val;              // GPR zero flag
    // Memory Stage                     //------------------------------------------------
    wire [  5:0] memory_op_code;        // instruction opcode for memory unit
    wire [  2:0] memory_op_class;       // ...decoded: {SC, aligned word, halfword}
    wire [A-1:0] memory_address;        // Memory virtual address
    wire [A-1:0] memory_phys_address;   // Memory physical address (after MMU)
    wire [D-1:0] memory_write_data;     // Memory Write Data (GPR[rt])
    wire [D-1:0] memory_reg_data;       // Current register value for LWL/LWR merge
    wire         memory_read;           // Memory Read Enable
    wire         memory_write;          // Memory Write Enable
    wire [D-1:0] memory_read_data;      // Memory Read Data
    wire         memory_stall;          // Memory Stall Signal (data_memory's, or xl_hold)
    wire         dm_stall;              // data_memory: its transaction is in progress
    wire         xl_hold;               // The load or store in EX waits for its translation (ADDRESS_PIPE)
    wire         tw_hold;               // The TLB write in EX waits for its check (TLB_WRITE_PIPE)
    wire         sb_hold;               // The instruction in EX waits for the posted stores
    wire         sb_done;               // A posted store's data phase ends
    wire [A-1:0] sb_done_addr;          // ... at this address
    wire         memory_align_fault;    // Alignment exception
    wire         memory_sc_fail;        // Store-Conditional failure
    // Coprocessor Interface            //------------------------------------------------
    // CP0 and CP1 use different address widths post-r2 migration:
    //   CP0: 8-bit  {rd, sel}  — Release 2 reused 8 opcode bits for sel
    //   CP1: 5-bit  fs only    — FPRs are flat 32-entry, no sel field
    wire          rd_is_cop0;           // RD-stage instruction is COP0
    wire          rd_is_cop1;           // RD-stage instruction is COP1
    wire          rd_is_mfc0;           // RD-stage instruction is MFC0
    wire          rd_is_mtc0;           // RD-stage instruction is MTC0
    wire          rd_is_mfc1;           // RD-stage instruction is MFC1
    wire          rd_is_mtc1;           // RD-stage instruction is MTC1
    wire [O-1:0]  rd_cp_gpr_adr;        // GPR rt field — 5 bits (writeback dest for MFC*)
    wire [OC-1:0] rd_cp0_adr;           // CP0 {rd, sel} composite — 8 bits per MIPS32r2
    wire [O-1:0]  rd_cp1_adr;           // CP1 fs field — 5 bits (FPR or ctrl reg)

    reg           ex_cp0_en;            // EX: CP0 instruction enable
    reg           ex_cp0_we;            // EX: CP0 register write enable (MTC0)
    reg  [OC-1:0] ex_cp0_adr;           // EX: CP0 {rd, sel} composite — 8 bits
    reg  [D-1:0]  ex_cp0_wdata;         // EX: CP0 write data
    reg           ex_cp0_mfc;           // EX: MFC0 — drives WB mux select
    reg  [  2:0]  ex_cp0_tlbop;         // EX: TLB op (001=TLBWI,010=TLBWR,011=TLBR,100=TLBP)

    reg           ex_cp1_en;            // EX: CP1 instruction enable
    reg           ex_cp1_we;            // EX: FPR low-half write enable (MTC1)
    reg           ex_cp1_hi_we;         // EX: FPR upper-half write enable (MTHC1)
    reg           ex_cp1_hi_read;       // EX: FPR upper-half read select (MFHC1)
    reg  [O-1:0]  ex_cp1_adr;           // EX: FPR address — 5 bits
    reg  [D-1:0]  ex_cp1_wdata;         // EX: FPR write data
    reg           ex_cp1_mfc;           // EX: MFC1/MFHC1 — drives WB mux select
    reg           ex_cp1_lwc1;          // EX: LWC1 in flight (memory -> CP1 low half)
    reg           ex_cp1_swc1;          // EX: SWC1 in flight (CP1 low half -> memory)

    reg           ex_cp1_ctrl_we;       // EX: CP1 ctrl reg write enable (CTC1)
    reg  [O-1:0]  ex_cp1_ctrl_adr;      // EX: CP1 ctrl reg address — 5 bits
    reg  [D-1:0]  ex_cp1_ctrl_wdata;    // EX: CP1 ctrl reg write data
    reg           ex_cp1_ctrl_mfc;      // EX: CFC1 — drives WB mux select

    reg  [O-1:0]  ex_cp_gpr_adr;        // EX: GPR destination for MFC*/CFC1 writeback

    reg           ex_cop2_mf;           // EX: MFC2 or CFC2
    reg           ex_cop2_mt;           // EX: MTC2 or CTC2
    reg           ex_cop2_cmd;          // EX: COP2 command
    reg           ex_cop2_lwc2;         // EX: LWC2
    reg           ex_cop2_swc2;         // EX: SWC2
    reg           ex_cop2_cn;           // EX: control register (CFC2/CTC2)
    reg  [  4:0]  ex_cop2_adr;          // EX: CP2 register number
    reg  [D-1:0]  ex_cop2_wdata;        // EX: MTC2/CTC2 data (GPR[rt], forwarded)
    reg  [ 24:0]  ex_cop2_cmdf;         // EX: command field
    wire          fpr_hold;             // An MFC1 or SWC1 waits in EX to read its FPR again (READ_STAGE)
    wire          cop2_hold;            // A CP2 instruction waits in EX while CP2 is busy
    //                                  //-----------------------------------------------
    reg           ex_fp_en;              // FP arithmetic instruction enable
    reg  [3:0]    ex_fp_op;              // FP operation code (see coprocessor_1.sv FP_* table)
    reg  [O-1:0]  ex_fp_fs;              // Source FPR fs
    reg  [O-1:0]  ex_fp_ft;              // Source FPR ft
    reg  [O-1:0]  ex_fp_fd;              // Dest FPR fd
    reg  [2:0]    ex_fp_cc;              // Condition code index (C.cond.S)
    reg  [3:0]    ex_fp_cond;            // Condition type (C.cond.S func[3:0])
    reg           ex_fp_fmt_d;           // R3000A: double operands (fmt D)
    reg           ex_fp_res_d;           // R3000A: double result
    //                                  //-----------------------------------------------
    wire [D-1:0] cp0_rdata;             // CP0 read data → WB mux
    wire         cp0_ready;             // CP0 result ready
    wire         cp0_usable;            // CP0 available
    wire         cp0_interrupt_pending; // CP0 has a pending, enabled HW/SW interrupt
    wire [D-1:0] cp1_rdata;             // CP1 FPR read data → WB mux
    wire         cp1_rd_wait;           // It is being read again (READ_STAGE)
    wire         cp1_ready;             // CP1 result ready
    wire         cp1_hold;              // CP1: hold the FP arithmetic op in EX
    reg          ex_first;              // EX holds an instruction in its first EX cycle
    wire         cp1_usable;            // CP1 available (Status.CU1)
    wire [D-1:0] cp1_ctrl_rdata;        // CP1 ctrl reg read data → WB mux
    wire [7:0]   cp1_fcc;               // FCC[7:0] consumed by BC1T/BC1F branch decode
    wire         cp1_fp_except;         // Enabled FP exception → CP0.Cause.FPE dispatch
    wire         wb_from_cp0;           // WB mux: source is CP0
    wire         wb_from_cp1;           // WB mux: source is CP1 (FPR or ctrl)
    // TLB management                   //-----------------------------------------------
    wire         tlb_we;                // CP0 → MMU: TLBWI/TLBWR in EX
    wire         tlb_we_commit;         // → MMU: ...and it commits (no exception, not held)
    wire [  4:0] tlb_index;             // CP0 → MMU: entry index to write or read
    wire [31:0]  tlb_entry_hi;          // CP0 → MMU: EntryHi value
    wire [31:0]  tlb_entry_lo0;         // CP0 → MMU: EntryLo0 value (even page)
    wire [31:0]  tlb_entry_lo1;         // CP0 → MMU: EntryLo1 value (odd page)
    wire [31:0]  tlb_page_mask;         // CP0 → MMU: PageMask value
    wire [  7:0] tlb_asid;              // CP0 → MMU: current ASID
    wire         tlb_asid_we;           // CP0 → MMU: the ASID changes at this clock edge
    wire [7:0]   tlb_asid_d;            // ...to this value
    wire         tlb_esp;               // CP0 → MMU: PageGrain.ESP (1 KB pages)
    wire         tlb_wdup;              // MMU: the TLB write would make two entries match
    wire         cp0_status_erl;        // CP0 → MMU: Status.ERL (kuseg unmapped)
    wire         cp0_kseg0_cacheable;   // CP0 → MMU: Config.K0 != 2 (FEAT-044)
    wire         cp0_user_mode;         // CP0 → MMU/decode: user mode (BUG-055)
    wire [  2:0] cp0_status_cu;         // CP0 → decode: Status.CU2, CU1, CU0 (BUG-055)
    wire         cp0_status_fr;         // CP0 → CP1: Status.FR (FPR mode for MTHC1/MFHC1)
    // Shadow register sets (FEAT-051 step 4). SRS_N is the number built: one in the R3000A mode.
    localparam int SRS_N = R3000A ? 1 : SHADOW_SETS;
    wire [1:0]   srs_css;               // CP0 SRSCtl.CSS: the set every operand read and write uses
    wire [1:0]   srs_pss;               // CP0 SRSCtl.PSS: the set RDPGPR reads and WRPGPR writes
    wire [3:0]   cp0_hwrena;            // CP0 HWREna[3:0]: RDHWR registers user mode may read (FEAT-051 step 5)
    reg  [A-1:0] r_ll_paddr;            // Physical address of the last LL → CP0 LLAddr (FEAT-051 step 5)
    wire [31:0]  cp0_watchlo;           // CP0 WatchLo: VAddr[31:3], I, R, W (FEAT-051 step 5)
    wire [31:0]  cp0_watchhi;           // CP0 WatchHi: G, ASID, Mask[11:3], status
    wire         cp0_exl_or_erl;        // Status.EXL or ERL: a watch match is deferred
    wire         cp0_watch_deferred;    // Cause.WP with EXL and ERL clear
    wire         cp0_debug_dm;          // CP0 Debug.DM: debug mode (FEAT-051 step 9)
    wire         cp0_debug_sst;         // CP0 Debug.SSt: single step
    wire         cp0_debug_lsnm;        // CP0 Debug.LSNM: dseg loads/stores go to memory (FEAT-086)
    wire         ej_dcr_inte;           // DCR.INTE: interrupts allowed outside debug mode (1 without EJTAG)
    wire         ej_dcr_nmie;           // DCR.NMIE: NMI allowed outside debug mode
    wire         ej_ib_brk;             // an instruction breakpoint with BE matches the instruction in EX
    wire [31:0]  ej_dr_rdata;           // drseg read data
    logic        exc_dib;               // debug instruction break taken (FEAT-086)
    wire         ej_db_brk;             // a data breakpoint with BE matches the load or store in EX
    logic        exc_ddb;               // debug data break taken: DDBL (load) or DDBS (store)
    wire         memory_load_done;      // data_memory: a load's read returned (holdoff cycle)
    // EJTAG probe side (FEAT-086 11c): dmseg answered inside the core
    wire         ej_probtrap, ej_brk, ej_fetch_once, ej_boot_once;
    wire         ej_im_block, ej_im_own, ej_im_hready, ej_dm_block, ej_dm_own, ej_dm_hready;
    wire [31:0]  ej_pa_rdata;
    wire         m_i_HSEL, m_i_HREADY, m_d_HSEL, m_d_HREADY;
    wire [1:0]   m_i_HTRANS, m_d_HTRANS;
    wire [D-1:0] m_i_HRDATA, m_d_HRDATA;
    wire [31:0]  memory_load_bus;       // data_memory: the bus word it read
    localparam bit EJ = EJTAG && !R3000A; // EJTAG debug mode is built
    localparam bit M16 = MIPS16 && !R3000A; // MIPS16e is built (FEAT-051 step 10)
    localparam bit APIPE = ADDRESS_PIPE && !R3000A; // The data translation is registered
    localparam bit TWPIPE = TLB_WRITE_PIPE && !R3000A; // The TLB write check is registered
    reg          r_isa16;               // ISA mode of the fetch PC: 1 = MIPS16e
    reg          ex_is16;               // EX-stage instruction came from MIPS16e mode
    reg          ex_m16_cont;           // EX holds a SAVE/RESTORE micro-op after the first
    wire         m16_sq_hold;           // the SAVE/RESTORE sequencer holds instruction_memory
    wire         im_stall = if_stall || m16_sq_hold;   // instruction_memory and fetch-tag stall
    reg  [A-1:0] ex_prev_pc;            // Address of the last valid instruction to leave EX (the branch, for a delay slot)
    logic        exc_watch;             // Watch taken: a fetch, load or store match, or the deferred one (FEAT-051 step 5)
    logic        exc_wdef;              // The deferred Watch (Cause.WP), taken as an interrupt would be
    wire [D-1:0] srs_rdata;             // u_registers: GPR[rt] in set PSS, for RDPGPR in EX
    wire [1:0]   rf_c_set;              // Set the GPR write goes to: PSS for WRPGPR, else CSS
    wire         i_addr_error;          // IMMU: user-mode fetch from a kernel address
    wire         d_addr_error;          // DMMU: user-mode access to a kernel address
    // MMU translation results          //-----------------------------------------------
    wire [A-1:0] if_phys_pc;            // Physical PC → instruction_memory
    wire         i_paddr_valid;         // IMMU translation valid
    wire         if_phys_cacheable;     // IMMU: fetch address is cacheable → HPROT[3]
    wire         i_tlb_miss;            // Instruction TLB miss (future: exception handler)
    wire         i_tlb_invalid;         // Instruction TLB invalid
    wire [A-1:0] d_phys_addr;           // Physical data address → data_memory
    wire         d_paddr_valid;         // DMMU translation valid
    wire         memory_phys_cacheable; // DMMU: data address is cacheable → HPROT[3]
    wire         d_tlb_miss;            // Data TLB miss
    wire         d_tlb_invalid;         // Data TLB invalid
    wire         d_tlb_modified;        // Data TLB modified (store to clean page)
    wire         if_pc_hold;            // instruction_memory → program_counter: hold PC
    wire         pc_redirect_fire;      // Taken branch/jump: load the PC with pc_redirect_target
    wire [A-1:0] pc_redirect_target;
    wire [A-1:0] pc_branch_target;      // Target of the RD-stage branch/jump
    wire [A-1:0] pc_branch_target_pc;   // program_counter's target; MIPS16e and JALX targets replace it
    wire         fe_flush;              // Flush of the IF/ID boundary (exceptions only)
    wire         rd_kill;               // Squash the wrong-path instruction entering RD
    wire         tlb_re;                // CP0 TLBR request to MMUs
    wire         tlb_probe;             // CP0 TLBP request to MMUs
    wire [31:0]  tlb_read_entry_hi;     // MMU readback of TLB entry-hi at tlb_index
    wire [31:0]  tlb_read_entry_lo0;    // MMU readback of the even page at tlb_index
    wire [31:0]  tlb_read_entry_lo1;    // MMU readback of the odd page at tlb_index
    wire [31:0]  tlb_read_page_mask;    // MMU readback of the page mask at tlb_index
    wire         tlb_probe_hit;         // MMU probe found a matching entry
    wire         i_tlb_multi;           // R3000A TLB: the fetch lookup matched two entries
    wire         d_tlb_multi;           // R3000A TLB: the data lookup matched two entries
    wire [  5:0] r3k_probe_index;       // R3000A TLB: TLBP's entry
    wire [ 31:0] r3k_entry_hi;          // R3000A TLB: CP0 EntryHi
    wire [ 31:0] r3k_entry_lo;          // R3000A TLB: CP0 EntryLo
    wire [  5:0] r3k_index;             // R3000A TLB: CP0 Index
    wire [  5:0] r3k_random;            // R3000A TLB: CP0 Random
    wire [  4:0] tlb_probe_index;       // MMU probe matched index
    // Write Back Stage                 //-----------------------------------------------
    wire [O-1:0] wb_c_adr;              // Next GPR C Register Address
    wire [D-1:0] wb_c_dat;              // Next GPR C Register Data
    wire         wb_c_val;              // Next GPR C Register Write Enable
    wire [  3:0] wb_c_sel;              // Byte Selects for register writes.
    wire [D-1:0] wb_h_dat;              // Special Purpose Register Hi Data
    wire         wb_h_val;              // Special Purpose Register Hi Valid
    wire [D-1:0] wb_l_dat;              // Special Purpose Register Lo Data
    wire         wb_l_val;              // Special Purpose Register Lo Valid
    // EX-Stage Memory Pipeline Regs    //-----------------------------------------------
    reg  [  5:0] ex_mem_op_code;        // EX: memory opcode
    reg  [  2:0] ex_mem_op_class;       // EX: the same decoded: {SC, aligned word, halfword}
    reg  [A-1:0] ex_mem_address;        // EX: effective address (GPR[rs] + sign_ext(offset))
    reg  [D-1:0] ex_mem_write_data;     // EX: store data (GPR[rt])
    reg  [D-1:0] ex_mem_reg_data;       // EX: current register value for LWL/LWR merge
    reg          ex_mem_read;           // EX: load enable
    reg          ex_mem_write;          // EX: store enable
    reg  [O-1:0] ex_mem_c_adr;          // EX: destination register for loads (rt)
    reg          ex_lui;                // EX: LUI in flight
    reg  [O-1:0] ex_lui_adr;            // EX: LUI destination register (rt)
    reg  [D-1:0] ex_lui_dat;            // EX: LUI result {imm, 16'h0000}
    // Branch Delay Slot Tracking       //-----------------------------------------------
    localparam logic [1:0] DS_IDLE  = 2'b00;
    localparam logic [1:0] DS_DELAY = 2'b01;
    localparam logic [1:0] DS_FLUSH = 2'b10;
    localparam logic [1:0] DS_WAIT  = 2'b11;
    reg  [1:0]   delay_slot_state;      // Delay-slot FSM state
    reg          delay_slot_active;     // Delay slot instruction is in RD stage
    reg  [A-1:0] pending_target;        // Target of a taken branch whose delay slot is not fetched yet
    // Exception Pipeline State         //-----------------------------------------------
    reg  [A-1:0] ex_pc;                 // PC of the instruction currently in EX (for EPC)
    reg          ex_in_delay_slot;      // EX-stage instruction is the delay slot of a taken branch
    reg          ex_syscall;            // EX-stage instruction is SYSCALL
    reg          ex_break;              // EX-stage instruction is BREAK
    reg          ex_div;                // EX-stage instruction is DIV or DIVU
    reg          ex_div_signed;         // ...and it is DIV
    reg  [D-1:0] ex_div_a;              // DIV/DIVU dividend, GPR[rs] (forwarded); a multiply's too
    reg  [D-1:0] ex_div_b;              // DIV/DIVU divisor, GPR[rt] (forwarded)
    wire         w_div_done;            // alu_divide: quotient and remainder valid
    wire [D-1:0] w_div_quotient;        // alu_divide: Lo
    wire [D-1:0] w_div_remainder;       // alu_divide: Hi
    wire         w_div_busy;            // alu_divide: divide loaded or iterating
    wire         w_div_hold;            // Hold EX and RD until the divide in EX is done
    wire         w_div_hilo_wr;         // The divide in EX writes Hi and Lo this cycle
    reg          ex_mul;                // EX-stage instruction is a multiply (MULTIPLY_PIPE = 1)
    reg          ex_mul_c;              // ...and it is MUL: the product goes to GPR[rd], not Hi/Lo
    reg          ex_mul_signed;         // ...with signed operands
    reg          ex_mul_acc;            // ...and it is MADD, MADDU, MSUB or MSUBU
    reg          ex_mul_sub;            // ...and it is MSUB or MSUBU
    reg  [2*D-1:0] ex_mul_hilo;         // MADD/MSUB accumulator, {Hi, Lo} (forwarded)
    wire         w_mul_done;            // alu_multiply: result valid
    wire [2*D-1:0] w_mul_result;        // alu_multiply: {Hi, Lo}
    wire         w_mul_hold;            // Hold EX and RD until the multiply in EX is done
    wire         w_mul_hilo_wr;         // The multiply in EX writes Hi and Lo this cycle
    wire         ex_hold;               // EX instruction not finished: memory access, divide, multiply
    wire [7:0]   w_perf_event;          // CP0 performance-counter events this cycle (FEAT-026)
    reg          ex_eret;               // EX-stage instruction is ERET
    reg          ex_deret;              // EX-stage instruction is DERET (EJTAG)
    reg          ex_sdbbp;              // EX-stage instruction is SDBBP (EJTAG)
    reg          ex_icache_inval;       // EX-stage instruction is SYNCI or a CACHE I-cache invalidate
    reg          ex_dcache_inval;       // EX-stage instruction is a CACHE D-cache invalidate
    reg          id_ifault;             // ID: fetch of this instruction hit an IMMU miss/invalid entry
    reg          id_ifault_refill;      // ID: ...and it was a miss (TLB refill vector)
    reg          rd_ifault;             // RD: same tags, one stage later
    reg          rd_ifault_refill;
    reg          ex_ifault;             // EX: instruction fetch TLB fault commits with this slot
    reg          ex_ifault_refill;
    reg          id_ifault_adel;        // ID: the fetch is an address error (misaligned PC, or a
    reg          rd_ifault_adel;        //     kernel address in user mode), not a TLB fault
    reg          ex_ifault_adel;
    reg          id_imulti, rd_imulti;  // R3000A TLB: the fetch matched two entries
    reg          ex_imulti;             //     (sets SR.TS when the instruction executes)
    reg          ex_cpu_unusable;       // EX: Coprocessor Unusable (BUG-055)
    reg  [  1:0] ex_cpu_ce;             // EX: ...for this coprocessor (Cause.CE)
    reg          nt_wait;               // a branch not taken left RD before its delay slot was fetched
    reg          nt_annul;              //   and it was a branch-likely: annul the slot
    reg          nt_slot;               // RD holds the delay slot of a branch not taken
    reg          ex_trap;               // EX-stage instruction raised a trap condition
    reg          ex_reserved_instr;     // EX-stage instruction is reserved/unimplemented
    reg          ex_valid;              // EX holds an instruction, not a bubble
    wire         alu_c_val;             // ALU output: GPR c write enable, before ex_alu_stale
    wire         alu_h_val;             // ALU output: Hi write enable, before ex_alu_stale
    wire         alu_l_val;             // ALU output: Lo write enable, before ex_alu_stale
    reg          ex_alu_stale;          // ALU output is not from the instruction in EX
    // Exception Controller Outputs     //-----------------------------------------------
    wire         exception_req;         // Priority-encoded exception commit pulse
    wire [  4:0] exc_code;              // Cause.ExcCode value
    wire [A-1:0] exc_epc;               // EPC value (with delay-slot correction)
    wire         exc_bd;                // Cause.BD value
    wire [  1:0] exc_ce;                // Cause.CE value (Coprocessor Unusable only)
    wire         exc_bad_vaddr_we;      // BadVAddr capture enable
    wire [A-1:0] exc_bad_vaddr;         // BadVAddr value
    wire         exc_tlb_refill;        // The exception taken is a TLB refill (refill vector)
    wire         eret_req;              // ERET commit pulse
    wire [A-1:0] exception_vector;      // CP0 → PC: exception target
    wire         exception_taken;       // CP0 → PC: redirect pulse
    // R3000A mode                      //-----------------------------------------------
    wire         cp0_status_swc;        // CP0: SR.SwC (R3000A mode; 0 otherwise)
    wire         cp0_status_pz;         // CP0: SR.PZ (R3000A mode; 0 otherwise)
    wire         if_instruction_error;  // The fetched word's read ended in a bus error
    reg          id_ibe, rd_ibe, ex_ibe; // ...one, two and three stages later (R3000A mode)
    wire         memory_bus_error;      // The load or store in EX ended in a bus error
    wire         cp0_status_isc;        // CP0 → EX: SR.IsC (R3000A mode; 0 otherwise)
    wire         r3k_ip5_enabled;       // CP0 → EX: SR.IEc and SR.IM5 (R3000A mode; 0 otherwise)
    wire         cp1_fpa_int;           // CP1 → CP0: R3010 FPA interrupt line (Int(3) = IP5)
    wire [D-1:0] dbg_bpc, dbg_bpcm;     // CP0 → EX: BPC, BPCM (R3000A mode; 0 otherwise)
    wire [D-1:0] dbg_bda, dbg_bdam;     // CP0 → EX: BDA, BDAM
    wire [D-1:0] dbg_dcic;              // CP0 → EX: DCIC
    wire [  5:0] dbg_status_set;        // EX → CP0: DCIC bits 5-0 to set
    wire         exc_debug;             // The exception is a COP0 breakpoint (debug vector)
    reg          ex_bt;                 // EX: in the delay slot of a taken branch (Cause.BT)
    reg  [A-1:0] r3k_tar;               // Target of the last taken branch (TAR)
    reg          ex_rfe;                // EX: RFE (R3000A mode)
    reg          ex_wait;               // EX: WAIT (Release 2)
    reg          ex_mfmc0;              // EX: DI or EI (Release 2)
    reg          ex_rdpgpr;             // EX: RDPGPR rd, rt (Release 2, FEAT-051 step 4)
    reg          ex_rdhwr;              // EX: RDHWR rt, rd (FEAT-051 step 5)
    reg  [1:0]   ex_hwr_sel;            // EX: RDHWR's register, 0-3
    reg          ex_wrpgpr;             // EX: WRPGPR rd, rt
    reg  [O-1:0] ex_pgpr_rd;            // EX: rd of RDPGPR / WRPGPR, the register written
    reg          ex_mfmc0_sc;           // EX: 1 = EI, 0 = DI
    reg          pending_hb;            // The jump held in DS_WAIT is JR.HB or JALR.HB
    wire         wait_hold;             // WAIT holds EX until an enabled interrupt is pending
    reg  [D-1:0] ex_instruction;        // EX: the instruction word (trace only)
    // Register-file write port: the WB mux above, or in the R3000A mode a load-class
    // result written one instruction late (the load delay slot)
    wire [O-1:0] rf_c_adr;              // GPR write address
    wire [D-1:0] rf_c_dat;              // GPR write data
    wire         rf_c_val;              // GPR write enable
    wire         rf_c_ld;               // The write is a load-class result (R3000A: not forwarded)
    reg          r3k_hold_v;            // R3000A: a result that the load now in EX cancels (BUG-103)
    reg          r3k_pend_v;            // R3000A: a load-class result waits for its delay slot...
    reg  [O-1:0] r3k_pend_adr;          // ...to leave RD (none was in RD when it completed)
    reg  [D-1:0] r3k_pend_dat;
    wire [A-1:0] im_line_base;          // instruction_memory: the buffered (or refilling) line
    wire [A-1:0] im_line_base2;         // ...and the second buffer's (the same line without NEXT_LINE)
    wire         im_invalidate;         // Drop the fetch line buffer

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------

    // ── EX→RD forwarding ───────────────────────────────────────────────────────────────
    // Resolves the 1-instruction-distance RAW hazard: the instruction in EX (ex_c_*)
    // writes a GPR that the instruction in RD (rd_a_adr / rd_b_adr) reads this cycle.
    // When detected, steer the EX result directly to the ALU/memory/PC inputs instead
    // of the stale register-file value held in rd_a_dat / rd_b_dat.
    //
    // The 2-instruction-distance RAW hazard is resolved separately by the
    // write-before-read bypass inside registers.sv READ_BLOCK (wb_c_dat is forwarded
    // on the same clock edge that the dependent instruction reads the register file).
    wire         ex_fwd_a;             // EX→RD forward enable for operand A
    wire         ex_fwd_b;             // EX→RD forward enable for operand B
    wire         wb_fwd_a;             // WB→RD forward enable for operand A
    wire         wb_fwd_b;             // WB→RD forward enable for operand B
    wire [D-1:0] fwd_a_dat;            // Forwarded operand A (ALU, PC jump target, mem base)
    reg          rd_s_opa_v;           // MIPS16e ADDIUPC/LWPC in RD: operand A is rd_s_opa
    reg  [A-1:0] rd_s_opa;
    // Driven further down, declared here because Questa wants a declaration before any use
    reg          rd_s_is16, rd_s_ri, rd_s_cont;   // MIPS16e sidebands in RD
    reg  [A-1:0] rd_s_ipc;
    wire         rd_is_rdhwr;          // RDHWR in RD
    wire         if_dec_valid;         // the decoder takes the fetched word
    wire         dbg_pre;              // a debug exception taken before the instruction in EX
    wire [D-1:0] fwd_b_dat;            // Forwarded operand B (ALU, mem store data)
    wire         ex_fwd_h;             // EX→RD forward enable for Hi
    wire         ex_fwd_l;             // EX→RD forward enable for Lo
    wire [D-1:0] fwd_h_dat;            // Forwarded Hi to ALU
    wire [D-1:0] fwd_l_dat;            // Forwarded Lo to ALU
    wire         r3k_ex_ld;            // R3000A mode: EX holds a load-class instruction
    wire [O-1:0] fw_c_adr;             // The WB result as RD's forwarding sees it (rf_c_*, but
    wire [D-1:0] fw_c_dat;             // not waiting for this cycle's exceptions)
    wire         fw_c_val;
    wire         r3k_trace_val;        // Trace tap: the register write EX makes (wb_c_*)
    wire         r3k_ld_direct;        // R3000A: a load-class result completes in EX with its
                                       // delay slot in RD (wb_c_*; written unless cancelled)

    // In the R3000A mode the instruction in RD behind a load-class instruction (a load,
    // MFC0, MFC2 or CFC2) is its delay slot, which reads the old value: no forwarding.
    assign ex_fwd_a  = ex_c_val && !r3k_ex_ld && (ex_c_adr != {O{1'b0}}) && (ex_c_adr == rd_a_adr);
    assign ex_fwd_b  = ex_c_val && !r3k_ex_ld && (ex_c_adr != {O{1'b0}}) && (ex_c_adr == rd_b_adr);
    // WB steering hardens load-use when a load returns after multi-cycle AHB wait states.
    // registers.sv write-before-read handles many cases, but explicit WB muxing here ensures
    // RD-stage ALU/branch/memory-address logic sees the freshest value this cycle.
    // In the R3000A mode a load-class result (rf_c_ld) is not forwarded: the instruction in
    // RD when it is written is the load's delay slot, which reads the old value.
    // A WRPGPR whose PSS is not CSS writes a register RD cannot see: no forwarding.
    // fw_c_*, not rf_c_*: an exception in EX flushes the instruction in RD, so its operands do
    // not matter then, and an exception is known too late in the clock to choose them.
    wire   wb_fwd_set = (rf_c_set == srs_css);
    assign wb_fwd_a  = fw_c_val && wb_fwd_set && (fw_c_adr != {O{1'b0}}) && (fw_c_adr == rd_a_adr);
    assign wb_fwd_b  = fw_c_val && wb_fwd_set && (fw_c_adr != {O{1'b0}}) && (fw_c_adr == rd_b_adr);
    // MIPS16e ADDIUPC/LWPC: operand A is the PC (their rs is $0, so nothing forwards)
    assign fwd_a_dat = (M16 && rd_s_opa_v) ? rd_s_opa
                     : ex_fwd_a ? ex_c_dat : (wb_fwd_a ? fw_c_dat : rd_a_dat);
    assign fwd_b_dat = ex_fwd_b ? ex_c_dat : (wb_fwd_b ? fw_c_dat : rd_b_dat);

    assign ex_fwd_h  = ex_h_val;
    assign ex_fwd_l  = ex_l_val;
    // A divide finishing in EX writes Hi/Lo this cycle, like an ALU result.
    wire   div_fwd   = ex_div && w_div_done;    // w_div_hilo_wr, exceptions aside (as fw_c_*)
    wire   mul_fwd   = ex_mul && w_mul_done && !ex_mul_c;   // and so does a multiply (MULTIPLY_PIPE)
    assign fwd_h_dat = div_fwd ? w_div_remainder
                     : mul_fwd ? w_mul_result[2*D-1:D]
                     : (ex_fwd_h ? ex_h_dat : rd_h_dat);
    assign fwd_l_dat = div_fwd ? w_div_quotient
                     : mul_fwd ? w_mul_result[D-1:0]
                     : (ex_fwd_l ? ex_l_dat : rd_l_dat);

    // ── Branch condition ────────────────────────────────────────────────────────────────
    // Evaluate the branch-taken condition for the instruction in the RD stage.
    // Uses forwarded operands so a RAW hazard immediately before a branch does not cause
    // the comparator to see stale values.
    //
    // REGIMM (op=6'b000001) encodes multiple branch variants in the rt field [20:16]:
    //   rt[0]=0 → BLTZ/BLTZL/BLTZAL/BLTZALL  (branch if rs <  0)
    //   rt[0]=1 → BGEZ/BGEZL/BGEZAL/BGEZALL  (branch if rs >= 0)
    // COP1 BC1T/BC1F (op=010001, rs=01000, bit17=0):
    //   bit16 selects T/F, bits[20:18] select FCC[cc].
    // The condition is FCSR's, written as a C.cond or CTC1 leaves EX. MIPS32 lets the branch
    // follow at once, so it waits in RD while one is in EX (rev 7.95). The R3000A mode does
    // not wait: MIPS I asks for an instruction in between. The instruction word stays as it
    // is, since a BC1 that is not valid does nothing in EX.
    assign fcc_hold = FPU_ENABLE && !R3000A && rd_instruction_valid_q
                      && (rd_instruction_q[31:21] == {COP1, 5'b01000})
                      && ((ex_fp_en && (ex_fp_op == 4'h4)) || ex_cp1_ctrl_we);   // 4: C.cond (rd_fp_op)
    logic rd_branch_zero;

    // ── RD-stage memory decode ─────────────────────────────────────────────────────────
    // Opcode of the instruction currently in the RD stage.
    wire [5:0] rd_op = rd_instruction[31:26];

    // Coprocessor move decode (MFC/MTC subset for integration)
    wire [4:0] rd_cop_rs = rd_instruction[25:21];
    assign rd_is_cop0    = rd_instruction_valid && (rd_op == COP0);
    assign rd_is_cop1    = rd_instruction_valid && (rd_op == COP1);
    assign rd_is_mfc0    = rd_is_cop0 && (rd_cop_rs == 5'b00000);
    assign rd_is_mtc0    = rd_is_cop0 && (rd_cop_rs == 5'b00100);
    assign rd_is_mfc1    = rd_is_cop1 && (rd_cop_rs == 5'b00000);
    assign rd_is_mtc1    = rd_is_cop1 && (rd_cop_rs == 5'b00100);
    // COP2 (the CP2 port). Usability (COP2_ENABLE, Status.CU2) is applied with the other
    // Coprocessor Unusable checks below.
    wire rd_is_cop2     = rd_instruction_valid && (rd_op == COP2);
    wire rd_is_mfc2     = rd_is_cop2 && (rd_cop_rs == 5'b00000);
    wire rd_is_cfc2     = rd_is_cop2 && (rd_cop_rs == 5'b00010);
    wire rd_is_mtc2     = rd_is_cop2 && (rd_cop_rs == 5'b00100);
    wire rd_is_ctc2     = rd_is_cop2 && (rd_cop_rs == 5'b00110);
    wire rd_is_bc2      = rd_is_cop2 && (rd_cop_rs == 5'b01000);
    wire rd_is_cop2_cmd = rd_is_cop2 && rd_cop_rs[4];
    wire rd_is_lwc2     = rd_instruction_valid && (rd_op == LWC2);
    wire rd_is_swc2     = rd_instruction_valid && (rd_op == SWC2);
    // MFHC1/MTHC1 (rs=00011/00111) target CP1's upper 32-bit lane.
    // CP1 exposes this through a dedicated fpr_hi bank, selected by
    // ex_cp1_hi_read / ex_cp1_hi_we in EX.
    // R3000A mode (the R3010): no MFHC1/MTHC1, and BC1 is BC1F/BC1T on the one condition
    // bit (rt = 0 or 1); any other rt is an Unimplemented operation (rd_fp_op_r3k).
    wire rd_is_cfc1_c    = rd_is_cop1 && (rd_cop_rs == 5'b00010);
    wire rd_is_ctc1_c    = rd_is_cop1 && (rd_cop_rs == 5'b00110);
    wire rd_is_mfhc1     = !R3000A && rd_is_cop1 && (rd_cop_rs == 5'b00011);
    wire rd_is_mthc1     = !R3000A && rd_is_cop1 && (rd_cop_rs == 5'b00111);
    wire rd_is_bc1       = rd_is_cop1 && (rd_cop_rs == 5'b01000)
                         && (R3000A ? (rd_instruction[20:17] == 4'd0) : (rd_instruction[17] == 1'b0));
    wire rd_bc1_tf       = rd_instruction[16];
    wire [2:0] rd_bc1_cc = R3000A ? 3'd0 : rd_instruction[20:18];
    // BC2F/BC2T(L): only when CP2 is usable (otherwise the instruction raises CpU in EX)
    wire rd_bc2_ok       = rd_is_bc2 && COP2_ENABLE && cp0_status_cu[2];
    wire [2:0] rd_bc2_cc = rd_instruction[20:18];
    // BC0F/BC0T (BC0_ENABLE, R3000A mode): the CpCond0 pin, which R2000/R3000 boards such as
    // the SGI IP4 wire to "write buffer empty"
    wire rd_is_bc0       = R3000A && BC0_ENABLE && rd_is_cop0 && (rd_instruction[25:17] == 9'b01000_0000);
    wire rd_branch_any   = rd_branch || rd_is_bc0 || rd_is_bc1 || rd_bc2_ok;

    always_comb begin
        if (rd_is_bc0)
            rd_branch_zero = (rd_instruction[16] == !o_store_pending);
        else if (rd_is_bc1)
            rd_branch_zero = rd_bc1_tf ? cp1_fcc[rd_bc1_cc] : ~cp1_fcc[rd_bc1_cc];
        else if (rd_bc2_ok)
            rd_branch_zero = rd_instruction[16] ? i_cop2_cond[rd_bc2_cc] : ~i_cop2_cond[rd_bc2_cc];
        else begin
            case (rd_instruction[31:26])
                BEQ,  BEQL:  rd_branch_zero = (fwd_a_dat == fwd_b_dat);
                BNE,  BNEL:  rd_branch_zero = (fwd_a_dat != fwd_b_dat);
                BLEZ, BLEZL: rd_branch_zero = ($signed(fwd_a_dat) <= 0);
                BGTZ, BGTZL: rd_branch_zero = ($signed(fwd_a_dat) >  0);
                REGIMM:      rd_branch_zero = rd_instruction[16] ? ($signed(fwd_a_dat) >= 0)
                                                                  : ($signed(fwd_a_dat) <  0);
                default:     rd_branch_zero = 1'b0;
            endcase
        end
    end

    // ── CP0/CP1 address-field extraction ───────────────────────────────────────────────
    // CP0 uses the 8-bit MIPS32r2 {rd, sel} composite — Release 2 reclaimed bits [2:0]
    // from the previously-reserved opcode space to expand the CP0 register file from
    // 32 to 256 architectural slots.  CP1 was never extended this way: FPRs are
    // addressed by the 5-bit fs field alone, and CFC1/CTC1 control registers occupy
    // a small handful of fixed indices (FIR=0, FCSR=31, etc.) in the same fs space.
    //
    // MFHC1 / MTHC1 (rs == 5'b00011 / 5'b00111) are decoded above and carried
    // through EX as cp1_hi_read / cp1_hi_we controls.
    assign rd_cp_gpr_adr = rd_instruction[20:16];                        // rt — GPR target/source
    assign rd_cp0_adr    = rd_is_rdhwr ? {5'd9, 3'd0}                    // RDHWR: Count, for CC
                                       : {rd_instruction[15:11], rd_instruction[2:0]}; // {rd, sel} — 8 bits
    assign rd_cp1_adr    = rd_instruction[15:11];                        // fs — 5 bits

    wire rd_is_cfc1 = rd_is_cfc1_c;                           // CFC1: read CP1 ctrl reg → GPR
    wire rd_is_ctc1 = rd_is_ctc1_c;                           // CTC1: write GPR → CP1 ctrl reg
    wire rd_is_lwc1 = rd_instruction_valid && (rd_op == LWC1);
    wire rd_is_swc1 = rd_instruction_valid && (rd_op == SWC1);
    wire rd_is_lui  = rd_instruction_valid && (rd_op == LUI);

    // CO-format COP1: source-format is encoded in rs.
    //   rs=5'b10000 = fmt S (single)  — ADD/SUB/MUL/DIV/SQRT/ABS/NEG/MOV/CVT.W.S, C.cond.S
    //   rs=5'b10100 = fmt W (word)    — CVT.S.W only (no other word-source ops here)
    wire rd_is_fpop_s = rd_is_cop1 && (rd_cop_rs == 5'b10000);
    wire rd_is_fpop_w = rd_is_cop1 && (rd_cop_rs == 5'b10100);
    wire rd_is_fpop_d = rd_is_cop1 && (rd_cop_rs == 5'b10001);   // fmt D (R3000A mode only)
    // R3000A mode: every COP1 encoding that is not a move or BC1F/BC1T reaches CP1 as an
    // operation, so the ones the R3010 lacks become Unimplemented there (Cause.E).
    wire rd_is_fpop   = R3000A ? (rd_is_cop1 && !rd_is_mfc1 && !rd_is_mtc1 && !rd_is_cfc1_c
                                  && !rd_is_ctc1_c && !rd_is_bc1)
                               : (rd_is_fpop_s || rd_is_fpop_w);
    wire [5:0] rd_fp_func = rd_instruction[5:0];
    // ROUND/TRUNC/CEIL/FLOOR.W.S (funct 0x0C-0x0F) are FP_RND_WS: CVT.W.S rounded in
    // funct[1:0] (RN, RZ, RP, RM) instead of FCSR.RM; CP1 reads funct[3:0] on
    // cp1_fp_cond. MOVF/MOVT.S, MOVZ.S and MOVN.S (funct 0x11-0x13) are FP_MOVC: MOV.S
    // that writes only when FCC[cc] = tf, GPR[rt] = 0 or GPR[rt] != 0 (GPR[rt] reaches
    // CP1 forwarded, on cp1_wdata). Any other funct in either format (CVT.D.S, RECIP,
    // RSQRT, and every W-format funct but CVT.S.W) is FP_UNIMP: CP1 sets
    // FCSR.Cause.E and raises FPE (Unimplemented Operation) without writing FPR[fd].
    // Before BUG-066 these fell through to ADD.S and wrote fs + ft to fd.
    // R3000A mode: the R3010's operations: ADD, SUB, MUL, DIV, ABS, MOV, NEG and C.cond
    // in S and D; CVT.S.D, CVT.S.W, CVT.D.S, CVT.D.W, CVT.W.S and CVT.W.D. An operation
    // names even FPRs only (IDT: "odd FPR register numbers are invalid"; a double is the
    // pair n, n+1); an odd fs, ft or fd it uses is Unimplemented, as is every other
    // encoding (the L format, MIPS II and later functs, BC1 with rt > 1, MFHC1/MTHC1 and
    // the other rs values). rd_fp_fmt_d marks double operands, rd_fp_res_d a double
    // result; CVT.S.D and CVT.D.S are FP_CVT_FF (4'hE), CVT.D.W is FP_CVT_SW with a
    // double result and CVT.W.D FP_CVT_WS with a double operand.
    wire rd_is_fpop_sd = rd_is_fpop_s || rd_is_fpop_d;
    wire [3:0] rd_fp_r3k_op =
        rd_is_fpop_w ? ((rd_fp_func[5:1] == 5'b10000) ? 4'hA : 4'hB) :  // CVT.S.W, CVT.D.W
        !rd_is_fpop_sd                              ? 4'hB :
        (rd_fp_func[5:2] == 4'b0000)                ? {2'b00, rd_fp_func[1:0]} : // ADD/SUB/MUL/DIV
        (rd_fp_func == 6'b000101)                   ? 4'h6 :  // ABS.fmt
        (rd_fp_func == 6'b000110)                   ? 4'h8 :  // MOV.fmt
        (rd_fp_func == 6'b000111)                   ? 4'h7 :  // NEG.fmt
        (rd_fp_func == 6'b100100)                   ? 4'h9 :  // CVT.W.fmt
        (rd_fp_func == {5'b10000, rd_is_fpop_s})    ? 4'hE :  // CVT.S.D, CVT.D.S
        (rd_fp_func[5:4] == 2'b11)                  ? 4'h4 :  // C.cond.fmt
        4'hB;
    wire rd_fp_fmt_d = R3000A && rd_is_fpop_d;
    wire rd_fp_res_d = R3000A && (rd_is_fpop_d ? ((rd_fp_r3k_op <= 4'h3) || (rd_fp_r3k_op == 4'h6) ||
                                                  (rd_fp_r3k_op == 4'h7) || (rd_fp_r3k_op == 4'h8))
                                               : (rd_fp_func == 6'b100001));   // CVT.D.S, CVT.D.W
    wire rd_fp_r3k_odd =
        (rd_fp_r3k_op == 4'h4) ? (rd_instruction[11] | rd_instruction[16])            // fs, ft
      : (rd_fp_r3k_op <= 4'h3) ? (rd_instruction[11] | rd_instruction[16] | rd_instruction[6])
      : (rd_fp_r3k_op == 4'hB) ? 1'b0
      :                          (rd_instruction[11] | rd_instruction[6]);           // fs, fd
    wire [3:0] rd_fp_op_r2 =
        rd_is_fpop_w ? ((rd_fp_func == 6'b100000) ? 4'hA       // CVT.S.W → FP_CVT_SW
                                                  : 4'hB) :    // other W  → FP_UNIMP
        // The remaining decode lines are S-fmt (rd_is_fpop_s).
        (rd_fp_func == 6'b000000)                   ? 4'h0 :  // ADD.S  → FP_ADD
        (rd_fp_func == 6'b000001)                   ? 4'h1 :  // SUB.S  → FP_SUB
        (rd_fp_func == 6'b000010)                   ? 4'h2 :  // MUL.S  → FP_MUL
        (rd_fp_func == 6'b000011)                   ? 4'h3 :  // DIV.S  → FP_DIV
        (rd_fp_func == 6'b000100)                   ? 4'h5 :  // SQRT.S → FP_SQRT
        (rd_fp_func == 6'b000101)                   ? 4'h6 :  // ABS.S  → FP_ABS
        (rd_fp_func == 6'b000110)                   ? 4'h8 :  // MOV.S  → FP_MOV
        (rd_fp_func == 6'b000111)                   ? 4'h7 :  // NEG.S  → FP_NEG
        (rd_fp_func == 6'b100100)                   ? 4'h9 :  // CVT.W.S → FP_CVT_WS
        (rd_fp_func[5:2] == 4'b0011)                ? 4'hC :  // ROUND/TRUNC/CEIL/FLOOR.W.S → FP_RND_WS
        ((rd_fp_func == 6'b010001) && !rd_instruction[17]) ||  // MOVF/MOVT.S (ft[1] = 0)
        (rd_fp_func == 6'b010010) ||                           // MOVZ.S
        (rd_fp_func == 6'b010011)                   ? 4'hD :  // MOVN.S → FP_MOVC
        (rd_fp_func[5:4] == 2'b11)                  ? 4'h4 :  // C.cond.S → FP_CMP
        4'hB;                                                 // other S  → FP_UNIMP
    wire [3:0] rd_fp_op = R3000A ? (rd_fp_r3k_odd ? 4'hB : rd_fp_r3k_op) : rd_fp_op_r2;
    wire [O-1:0] rd_fp_fs   = rd_instruction[15:11];  // fs: first source FPR
    wire [O-1:0] rd_fp_ft   = rd_instruction[20:16];  // ft: second source FPR
    wire [O-1:0] rd_fp_fd   = rd_instruction[10:6];   // fd: dest FPR (arithmetic)
    wire [  2:0] rd_fp_cc   = R3000A ? 3'd0 : rd_instruction[10:8]; // cc (C.cond.S); FCC0 only on the R3010
    wire [  3:0] rd_fp_cond = rd_fp_func[3:0];        // cond: condition type (C.cond.S)

    // CO-format COP0 instructions (opcode=COP0, rs=5'b10000) carry TLB operations
    // in the function field.  Decode here in RD so the result can be registered into EX.
    // R3000A (TLB_ENABLE): any rs with bit 4 set is the CO format, as RFE's decode
    wire rd_is_cop0_co = (!R3000A || TLB_ENABLE) && rd_is_cop0
                         && (R3000A ? rd_cop_rs[4] : (rd_cop_rs == 5'b10000));
    localparam logic [2:0] TLBOP_NONE = 3'b000;
    localparam logic [2:0] TLBOP_WI   = 3'b001;
    localparam logic [2:0] TLBOP_WR   = 3'b010;
    localparam logic [2:0] TLBOP_R    = 3'b011;
    localparam logic [2:0] TLBOP_P    = 3'b100;
    wire [2:0] rd_cp0_tlbop =
        (rd_is_cop0_co && (rd_instruction[5:0] == 6'b000010)) ? TLBOP_WI :  // TLBWI
        (rd_is_cop0_co && (rd_instruction[5:0] == 6'b000110)) ? TLBOP_WR :  // TLBWR
        (rd_is_cop0_co && (rd_instruction[5:0] == 6'b000001)) ? TLBOP_R  :  // TLBR
        (rd_is_cop0_co && (rd_instruction[5:0] == 6'b001000)) ? TLBOP_P  :  // TLBP
        TLBOP_NONE;

    // Trap compares: rs < rt or, for the REGIMM forms, rs < the sign-extended immediate
    wire [D-1:0] rd_trap_imm = {{(D-16){rd_instruction[15]}}, rd_instruction[15:0]};
    wire         rd_trap_lt, rd_trap_ltu, rd_trap_i_lt, rd_trap_i_ltu;
    generate
        if (FAST_ADD) begin : g_fast_trap
            // One subtraction for both forms: no carry out when rs is less, unsigned. A signed
            // compare differs from it only when the signs do
            wire [D-1:0] w_b = (rd_op == REGIMM) ? rd_trap_imm : fwd_b_dat;
            wire         w_ge;
            alu_fast_add #(.D(D)) u_trap_subtract
            (   .i_a(fwd_a_dat), .i_b(~w_b), .i_carry(1'b1), .o_sum(), .o_carry(w_ge));
            assign rd_trap_ltu   = !w_ge;
            assign rd_trap_lt    = !w_ge ^ fwd_a_dat[D-1] ^ w_b[D-1];
            assign rd_trap_i_ltu = rd_trap_ltu;
            assign rd_trap_i_lt  = rd_trap_lt;
        end
        else begin : g_trap
            assign rd_trap_ltu   = (fwd_a_dat < fwd_b_dat);
            assign rd_trap_lt    = ($signed(fwd_a_dat) < $signed(fwd_b_dat));
            assign rd_trap_i_ltu = (fwd_a_dat < rd_trap_imm);
            assign rd_trap_i_lt  = ($signed(fwd_a_dat) < $signed(rd_trap_imm));
        end
    endgenerate

    // Trap-class decode (SPECIAL funct family).
    wire rd_is_trap_r = rd_instruction_valid
                        && (rd_op == SPECIAL)
                        && ((rd_instruction[5:0] == TGE)
                            || (rd_instruction[5:0] == TGEU)
                            || (rd_instruction[5:0] == TLT)
                            || (rd_instruction[5:0] == TLTU)
                            || (rd_instruction[5:0] == TEQ)
                            || (rd_instruction[5:0] == TNE));
    logic rd_trap_cond;
    always_comb begin
        case (rd_instruction[5:0])
            TGE:  rd_trap_cond = !rd_trap_lt;
            TGEU: rd_trap_cond = !rd_trap_ltu;
            TLT:  rd_trap_cond = rd_trap_lt;
            TLTU: rd_trap_cond = rd_trap_ltu;
            TEQ:  rd_trap_cond = (fwd_a_dat == fwd_b_dat);
            TNE:  rd_trap_cond = (fwd_a_dat != fwd_b_dat);
            default: rd_trap_cond = 1'b0;
        endcase
    end

    // Trap-immediate decode (REGIMM rt = TGEI 01000, TGEIU 01001, TLTI 01010, TLTIU
    // 01011, TEQI 01100, TNEI 01110), against the sign-extended immediate; the unsigned
    // forms compare it unsigned (BUG-054).
    wire rd_is_trap_i = rd_instruction_valid && (rd_op == REGIMM)
                        && (rd_instruction[20:19] == 2'b01) && (rd_instruction[18:16] != 3'b101)
                        && (rd_instruction[18:16] != 3'b111);
    logic rd_trap_i_cond;
    always_comb begin
        case (rd_instruction[18:16])
            3'b000:  rd_trap_i_cond = !rd_trap_i_lt;                // TGEI
            3'b001:  rd_trap_i_cond = !rd_trap_i_ltu;               // TGEIU
            3'b010:  rd_trap_i_cond = rd_trap_i_lt;                 // TLTI
            3'b011:  rd_trap_i_cond = rd_trap_i_ltu;                // TLTIU
            3'b100:  rd_trap_i_cond = (fwd_a_dat == rd_trap_imm);   // TEQI
            3'b110:  rd_trap_i_cond = (fwd_a_dat != rd_trap_imm);   // TNEI
            default: rd_trap_i_cond = 1'b0;
        endcase
    end

    // Coprocessor Unusable (BUG-055, MIPS32 PRA 5.2.21). CP0 instructions and CACHE need
    // Status.CU0 in user mode; every CP1 encoding (COP1, LWC1/SWC1/LDC1/SDC1, COP1X, MOVCI)
    // needs Status.CU1; every CP2 encoding needs COP2_ENABLE and Status.CU2 (CE = 2). Status
    // is read as the instruction leaves RD, so the instruction right after an MTC0 to
    // Status still sees the old value (one instruction of hazard). CpU takes precedence
    // over Reserved Instruction, and its instruction makes no access and changes nothing.
    // R3000A mode (MIPS I): CU0 covers COP0 only (CACHE is Reserved Instruction); CU1 covers
    // COP1, LWC1 and SWC1, CU2 COP2, LWC2 and SWC2; COP3, LWC3 and SWC3 always raise CpU with
    // CE = 3 (there is no coprocessor 3). The MIPS32 encodings LDC1/SDC1/COP1X/MOVCI and
    // LDC2/SDC2 are Reserved Instruction there.
    // R3000A: MFC0/MTC0 with r16-r31 ("garbage", psx-spx) need no CU0 in user mode.
    wire rd_cop0_garbage = R3000A && (rd_op == COP0) && rd_instruction[15]
                         && ((rd_cop_rs == 5'b00000) || (rd_cop_rs == 5'b00100));
    wire rd_cu0_op = rd_instruction_valid && (((rd_op == COP0) && !rd_cop0_garbage)
                                              || ((rd_op == CACHE) && !R3000A));
    wire rd_cu1_op = rd_instruction_valid && ((rd_op == COP1) || (rd_op == LWC1) || (rd_op == SWC1)
                     || (!R3000A && ((rd_op == 6'h35) || (rd_op == 6'h3D) || (rd_op == 6'h13)
                                     || ((rd_op == SPECIAL) && (rd_instruction[5:0] == 6'h01)))));
    wire rd_cu2_op = rd_instruction_valid && ((rd_op == 6'h12) || (rd_op == 6'h32) || (rd_op == 6'h3A)
                     || (!R3000A && ((rd_op == 6'h36) || (rd_op == 6'h3E))));
    wire rd_cu3_op = R3000A && rd_instruction_valid
                     && ((rd_op == 6'h13) || (rd_op == 6'h33) || (rd_op == 6'h3B));
    wire rd_cpu_unusable = (rd_cu0_op && cp0_user_mode && !cp0_status_cu[0])
                         || (rd_cu1_op && (!cp0_status_cu[1] || !FPU_ENABLE))
                         || (rd_cu2_op && (!cp0_status_cu[2] || !COP2_ENABLE))
                         || rd_cu3_op;
    wire [1:0] rd_cpu_ce = rd_cu3_op ? 2'd3 : (rd_cu2_op ? 2'd2 : (rd_cu1_op ? 2'd1 : 2'd0));

    // ── MIPS32 Release 2 decode (FEAT-051 step 2; none of these exist in the R3000A mode) ──
    //   SPECIAL3: EXT (funct 000000), INS (000100), and BSHFL (100000) with rs = 0 and sa
    //             selecting WSBH (00010), SEB (10000) or SEH (11000). The ALU computes them.
    //   DI / EI : COP0 MFMC0 (rs = 01011) with rd = 12, sel = 0 and bit 5 = sc. rt gets
    //             Status and Status.IE gets sc, through the MFC0 and MTC0 paths.
    //   WAIT    : COP0 with CO (rs[4]) set and funct 100000; bits 24:6 are free.
    //   JR.HB / JALR.HB : JR/JALR with hint bit 10 set. EHB (SLL r0, r0, 3) needs nothing:
    //             the CP0 hazard here is one instruction (BUG-055), which EHB itself fills.
    //   RDHWR rt, rd (FEAT-051 step 5): SPECIAL3 funct 111011, rs = 0, bits 10:6 zero. rd 0
    //             CPUNum, 1 SYNCI_Step, 2 CC (Count), 3 CCRes; any other rd, or a register
    //             whose HWREna bit is clear in user mode without CU0, is Reserved Instruction.
    //             It writes rt through the MFC0 path; CC reads Count there ({9, 0}).
    assign rd_is_rdhwr = !R3000A && rd_instruction_valid && (rd_op == SPECIAL3_OP)
                          && (rd_instruction[5:0] == 6'b111011) && (rd_cop_rs == 5'b00000)
                          && (rd_instruction[10:6] == 5'd0);
    wire rd_rdhwr_ok   = rd_is_rdhwr && (rd_instruction[15:13] == 3'd0)
                          && (!cp0_user_mode || cp0_status_cu[0] || cp0_hwrena[rd_instruction[12:11]]);
    wire rd_is_special3_ok = rd_rdhwr_ok || !R3000A && rd_instruction_valid && (rd_op == SPECIAL3_OP)
                          && ((rd_instruction[5:0] == 6'b000000) || (rd_instruction[5:0] == 6'b000100)
                              || ((rd_instruction[5:0] == BSHFL_FUNC) && (rd_cop_rs == 5'b00000)
                                  && ((rd_instruction[10:6] == 5'b00010) || (rd_instruction[10:6] == 5'b10000)
                                      || (rd_instruction[10:6] == 5'b11000))));
    wire rd_is_mfmc0   = !R3000A && rd_is_cop0 && (rd_cop_rs == 5'b01011)
                          && (rd_instruction[15:11] == 5'd12) && (rd_instruction[10:6] == 5'd0)
                          && (rd_instruction[4:0] == 5'd0);
    wire rd_is_wait    = !R3000A && rd_is_cop0 && rd_cop_rs[4] && (rd_instruction[5:0] == 6'b100000);
    //   RDPGPR / WRPGPR (FEAT-051 step 4): COP0 rs = 01010 / 01110, bits 10:0 zero. RDPGPR
    //             writes rd (current set) with rt of set SRSCtl.PSS; WRPGPR writes rd of set
    //             PSS with rt (current set). Both write in EX through the WB mux; RDPGPR
    //             reads its source there too, through u_registers' ss_* port, so an MTC0 to
    //             SRSCtl just before it needs no hazard barrier.
    wire rd_is_rdpgpr  = !R3000A && rd_is_cop0 && (rd_cop_rs == 5'b01010) && (rd_instruction[10:0] == 11'd0);
    wire rd_is_wrpgpr  = !R3000A && rd_is_cop0 && (rd_cop_rs == 5'b01110) && (rd_instruction[10:0] == 11'd0);
    wire rd_jump_hb    = !R3000A && rd_instruction_valid && (rd_op == SPECIAL)
                          && ((rd_instruction[5:0] == JR_FUNC) || (rd_instruction[5:0] == JALR_FUNC))
                          && rd_instruction[10];

    // Reserved-instruction detect for unsupported opcode/funct patterns.
    logic rd_is_reserved_instr;
    always_comb begin
        rd_is_reserved_instr = 1'b0;
        if (rd_instruction_valid) begin
            case (rd_op)
                SPECIAL: begin
                    logic special_func_supported;
                    special_func_supported =
                        (rd_instruction[5:0] == SLL_FUNC)
                        || (rd_instruction[5:0] == SRL_FUNC)
                        || (rd_instruction[5:0] == SRA_FUNC)
                        || (rd_instruction[5:0] == SLLV_FUNC)
                        || (rd_instruction[5:0] == SRLV_FUNC)
                        || (rd_instruction[5:0] == SRAV_FUNC)
                        || (rd_instruction[5:0] == JR_FUNC)
                        || (rd_instruction[5:0] == JALR_FUNC)
                        || (rd_instruction[5:0] == MOVZ_FUNC)
                        || (rd_instruction[5:0] == MOVN_FUNC)
                        || (rd_instruction[5:0] == MFHI_FUNC)
                        || (rd_instruction[5:0] == MTHI_FUNC)
                        || (rd_instruction[5:0] == MFLO_FUNC)
                        || (rd_instruction[5:0] == MTLO_FUNC)
                        || (rd_instruction[5:0] == SYSCALL_FUNC)
                        || (rd_instruction[5:0] == BREAK_FUNC)
                        || (rd_instruction[5:0] == SYNC)
                        || (rd_instruction[5:0] == MULT_FUNC)
                        || (rd_instruction[5:0] == MULTU_FUNC)
                        || (rd_instruction[5:0] == DIV_FUNC)
                        || (rd_instruction[5:0] == DIVU_FUNC)
                        || (rd_instruction[5:0] == ADD_FUNC)
                        || (rd_instruction[5:0] == ADDU_FUNC)
                        || (rd_instruction[5:0] == SUB_FUNC)
                        || (rd_instruction[5:0] == SUBU_FUNC)
                        || (rd_instruction[5:0] == AND_FUNC)
                        || (rd_instruction[5:0] == OR_FUNC)
                        || (rd_instruction[5:0] == XOR_FUNC)
                        || (rd_instruction[5:0] == NOR_FUNC)
                        || (rd_instruction[5:0] == SLT_FUNC)
                        || (rd_instruction[5:0] == SLTU_FUNC)
                        || (rd_instruction[5:0] == TGE)
                        || (rd_instruction[5:0] == TGEU)
                        || (rd_instruction[5:0] == TLT)
                        || (rd_instruction[5:0] == TLTU)
                        || (rd_instruction[5:0] == TEQ)
                        || (rd_instruction[5:0] == TNE);
                    rd_is_reserved_instr = !special_func_supported;
                end
                // REGIMM: the branches (rt = x00xx), the trap-immediates and SYNCI
                // (rt = 11111); every other rt is reserved (BUG-054).
                REGIMM: rd_is_reserved_instr = !((rd_instruction[19:18] == 2'b00)
                                                 || rd_is_trap_i
                                                 || (rd_instruction[20:16] == 5'b11111));
                // SPECIAL2: MADD, MADDU, MUL, MSUB, MSUBU, CLZ, CLO, and SDBBP with EJTAG
                // (FEAT-051 step 9); without it SDBBP is reserved too (BUG-054).
                SPECIAL3_OP: rd_is_reserved_instr = !rd_is_special3_ok;  // Release 2 (FEAT-051)
                SPECIAL2: rd_is_reserved_instr = !((rd_instruction[5:0] == 6'h00)
                                                   || (rd_instruction[5:0] == 6'h01)
                                                   || (rd_instruction[5:0] == 6'h02)
                                                   || (rd_instruction[5:0] == 6'h04)
                                                   || (rd_instruction[5:0] == 6'h05)
                                                   || (rd_instruction[5:0] == 6'h20)
                                                   || (rd_instruction[5:0] == 6'h21)
                                                   || (EJ && (rd_instruction[5:0] == 6'h3F)));
                J, JAL,
                BEQ, BNE, BLEZ, BGTZ,
                ADDI, ADDIU, SLTI, SLTIU,
                ANDI, ORI, XORI, LUI,
                BEQL, BNEL, BLEZL, BGTZL,
                LB, LH, LW_OP, LWL, LWR, LBU, LHU,
                SB, SH, SWL, SW, SWR,
                LL, SC,
                LWC1, SWC1,
                LWC2, SWC2,
                CACHE,
                PREF: rd_is_reserved_instr = 1'b0; // PREF is a no-op: no load, ALU or exception
                COP0: begin
                    if ((rd_cop_rs == 5'b00000) || (rd_cop_rs == 5'b00100)) begin
                        rd_is_reserved_instr = 1'b0; // MFC0 / MTC0
                    end else if (rd_is_mfmc0 || rd_is_wait || rd_is_rdpgpr || rd_is_wrpgpr) begin
                        rd_is_reserved_instr = 1'b0; // DI / EI, WAIT, RDPGPR / WRPGPR (Release 2)
                    end else if (rd_cop_rs == 5'b10000) begin
                        case (rd_instruction[5:0])
                            6'b011111: rd_is_reserved_instr = !EJ;  // DERET (EJTAG; RI outside debug mode, in EX)
                            6'b011000, // ERET
                            6'b000001, // TLBR
                            6'b001000, // TLBP
                            6'b000010, // TLBWI
                            6'b000110: rd_is_reserved_instr = 1'b0; // TLBWR
                            default: rd_is_reserved_instr = 1'b1;
                        endcase
                    end else begin
                        rd_is_reserved_instr = 1'b1;
                    end
                end
                // COP2: MFC2, CFC2, MTC2, CTC2, BC2F/BC2T(L) and commands. MFHC2/MTHC2 are
                // reserved (the port is 32 bits wide).
                COP2: rd_is_reserved_instr = !(rd_is_mfc2 || rd_is_cfc2 || rd_is_mtc2 || rd_is_ctc2
                                               || rd_is_bc2 || rd_is_cop2_cmd);
                COP1: begin
                    if ((rd_cop_rs == 5'b00000) || (rd_cop_rs == 5'b00100)
                        || (rd_cop_rs == 5'b00011) || (rd_cop_rs == 5'b00111)
                        || (rd_cop_rs == 5'b00010) || (rd_cop_rs == 5'b00110)
                        || (rd_cop_rs == 5'b10000) || (rd_cop_rs == 5'b10100)
                        || ((rd_cop_rs == 5'b01000) && (rd_instruction[17] == 1'b0))) begin
                        rd_is_reserved_instr = 1'b0;
                    end else begin
                        rd_is_reserved_instr = 1'b1;
                    end
                end
                default: rd_is_reserved_instr = 1'b1;
            endcase
        end
    end

    // Reserved Instruction in the R3000A mode: the MIPS I integer ISA, the R3000 COP0
    // (MFC0, MTC0, RFE) and the COP2 forms above. Everything MIPS II or later is reserved:
    // branch-likely, traps, LL/SC, SYNC, MOVZ/MOVN, SPECIAL2, CACHE, PREF, ERET, the TLB
    // instructions (no TLB) and SPECIAL3. No REGIMM rt is reserved: r3k_canonical maps
    // each to BLTZ, BGEZ, BLTZAL or BGEZAL. COP1/COP3 and their
    // loads and stores raise Coprocessor Unusable instead (rd_cpu_unusable).
    logic rd_ri_r3k;
    always_comb begin
        rd_ri_r3k = 1'b0;
        if (rd_instruction_valid) begin
            case (rd_op)
                SPECIAL: begin
                    case (rd_instruction[5:0])
                        SLL_FUNC, SRL_FUNC, SRA_FUNC, SLLV_FUNC, SRLV_FUNC, SRAV_FUNC,
                        JR_FUNC, JALR_FUNC, SYSCALL_FUNC, BREAK_FUNC,
                        MFHI_FUNC, MTHI_FUNC, MFLO_FUNC, MTLO_FUNC,
                        MULT_FUNC, MULTU_FUNC, DIV_FUNC, DIVU_FUNC,
                        ADD_FUNC, ADDU_FUNC, SUB_FUNC, SUBU_FUNC,
                        AND_FUNC, OR_FUNC, XOR_FUNC, NOR_FUNC, SLT_FUNC, SLTU_FUNC:
                            rd_ri_r3k = 1'b0;
                        default: rd_ri_r3k = 1'b1;
                    endcase
                end
                REGIMM: rd_ri_r3k = 1'b0;   // every rt is a branch (made canonical in IF)
                J, JAL,
                BEQ, BNE, BLEZ, BGTZ,
                ADDI, ADDIU, SLTI, SLTIU,
                ANDI, ORI, XORI, LUI,
                LB, LH, LW_OP, LWL, LWR, LBU, LHU,
                SB, SH, SWL, SW, SWR,
                LWC2, SWC2,
                COP1, LWC1, SWC1,                       // Coprocessor Unusable (FPU_ENABLE = 0)
                6'h13, 6'h33, 6'h3B: rd_ri_r3k = 1'b0;  // COP3, LWC3, SWC3: Coprocessor Unusable
                COP0: rd_ri_r3k = !((rd_cop_rs == 5'b00000) || (rd_cop_rs == 5'b00100)
                                    || (rd_cop_rs[4] && (rd_instruction[5:0] == 6'b010000))
                                    || rd_is_bc0            // BC0F, BC0T (BC0_ENABLE)
                                    // TLB_ENABLE: TLBR, TLBWI, TLBWR, TLBP
                                    || (TLB_ENABLE && rd_cop_rs[4]
                                        && ((rd_instruction[5:0] == 6'b000001)
                                            || (rd_instruction[5:0] == 6'b000010)
                                            || (rd_instruction[5:0] == 6'b000110)
                                            || (rd_instruction[5:0] == 6'b001000))))
                                  // MFC0/MTC0 with r0-r2, r4 or r10 (no such register
                                  // without the TLB)
                                  || (!TLB_ENABLE
                                      && ((rd_cop_rs == 5'b00000) || (rd_cop_rs == 5'b00100))
                                      && ((rd_instruction[15:11] <= 5'd2)
                                          || (rd_instruction[15:11] == 5'd4)
                                          || (rd_instruction[15:11] == 5'd10)));
                COP2: rd_ri_r3k = !(rd_is_mfc2 || rd_is_cfc2 || rd_is_mtc2 || rd_is_ctc2
                                    || rd_is_bc2 || rd_is_cop2_cmd);
                default: rd_ri_r3k = 1'b1;
            endcase
        end
    end
    wire rd_reserved = R3000A ? rd_ri_r3k : (rd_is_reserved_instr || rd_s_ri);
    // RFE (R3000A mode): COP0 with rs[4] set and funct 010000
    wire rd_is_rfe = R3000A && rd_is_cop0 && rd_cop_rs[4] && (rd_instruction[5:0] == 6'b010000);

    // ── Exception-generating instruction decode (RD stage) ─────────────────────────────
    //   SYSCALL : SPECIAL  + func = 001100
    //   BREAK   : SPECIAL  + func = 001101
    //   ERET    : COP0     + rs   = 10000  + func = 011000  (CO format)
    // Pattern matches the rd_is_cop0/mfc0/etc. decodes above — kept here rather than
    // pipelined through instruction_decoder so that registers.sv (a verified module)
    // does not need new ports.  Validity gating by rd_instruction_valid means a
    // squashed slot (post-flush) never raises an exception.
    wire rd_is_syscall = rd_instruction_valid
                          && (rd_op == SPECIAL)
                          && (rd_instruction[5:0] == 6'b001100);
    wire rd_is_break   = rd_instruction_valid
                          && (rd_op == SPECIAL)
                          && (rd_instruction[5:0] == 6'b001101);
    // DIV/DIVU run in alu_divide while they hold EX; the pattern matches alu_multiply_divide.
    wire rd_is_div     = rd_instruction_valid
                          && (rd_op == SPECIAL)
                          && (rd_instruction[15:6] == 10'b0)
                          && ((rd_instruction[5:0] == DIV_FUNC)
                              || (rd_instruction[5:0] == DIVU_FUNC));
    // With MULTIPLY_PIPE the multiplies run in alu_multiply the same way. The SPECIAL2 forms are
    // reserved in the R3000A mode, whose exception drops them.
    wire rd_is_mult    = (rd_op == SPECIAL)
                          && ((rd_instruction[5:0] == MULT_FUNC)
                              || (rd_instruction[5:0] == MULTU_FUNC));
    wire rd_is_macc    = (rd_op == MADD_OP)
                          && ((rd_instruction[5:0] == MADD_FUNC) || (rd_instruction[5:0] == MADDU_FUNC)
                              || (rd_instruction[5:0] == MSUB_FUNC) || (rd_instruction[5:0] == MSUBU_FUNC));
    wire rd_is_mul_c   = (rd_op == MUL_OP) && (rd_instruction[5:0] == MUL_FUNC);
    wire rd_is_mul     = MULTIPLY_PIPE && rd_instruction_valid
                          && (rd_instruction[10:6] == 5'b0)
                          && (rd_is_mult || (!R3000A && (rd_is_macc || rd_is_mul_c)));
    wire rd_is_eret    = rd_instruction_valid
                          && (rd_op == COP0)
                          && (rd_cop_rs == 5'b10000)
                          && (rd_instruction[5:0] == 6'b011000);
    // EJTAG (FEAT-051 step 9): DERET is COP0 CO funct 011111, SDBBP is SPECIAL2 funct 111111
    wire rd_is_deret   = EJ && rd_instruction_valid
                          && (rd_op == COP0)
                          && (rd_cop_rs == 5'b10000)
                          && (rd_instruction[5:0] == 6'b011111);
    wire rd_is_sdbbp   = EJ && rd_instruction_valid
                          && (rd_op == SPECIAL2)
                          && (rd_instruction[5:0] == 6'b111111);

    // ── Cache maintenance decode (RD stage) ────────────────────────────────────────────
    //   SYNCI : REGIMM + rt = 11111.
    //   CACHE : op = 101111, rt[17:16] selects the cache, rt[20:18] the operation.
    // The external per-core caches can only clear every line. SYNCI and the I-cache
    // (rt[17:16] = 00) Index Invalidate, Index Store Tag and Hit Invalidate operations
    // clear the I-cache and the core's fetch line buffer. The D-cache (rt[17:16] = 01)
    // Index Writeback Invalidate, Index Store Tag, Hit Invalidate and Hit Writeback
    // Invalidate operations clear the D-cache; it is write-through, so nothing needs
    // writing back. Every other CACHE operation (Fill, Fetch-and-Lock, Hit Writeback,
    // and all T/S-cache operations) is a no-op. The address operand is not translated,
    // so these never take a TLB or address-error exception.
    // None of these exist in the R3000A mode (SYNCI and CACHE are reserved there).
    wire rd_is_synci = !R3000A && rd_instruction_valid && (rd_op == REGIMM)
                       && (rd_instruction[20:16] == 5'b11111);
    wire rd_is_cache_iinv = !R3000A && rd_instruction_valid && (rd_op == CACHE)
                       && (rd_instruction[17:16] == 2'b00)
                       && ((rd_instruction[20:18] == 3'b000)    // Index Invalidate
                        || (rd_instruction[20:18] == 3'b010)    // Index Store Tag
                        || (rd_instruction[20:18] == 3'b100));  // Hit Invalidate
    wire rd_is_cache_dinv = !R3000A && rd_instruction_valid && (rd_op == CACHE)
                       && (rd_instruction[17:16] == 2'b01)
                       && ((rd_instruction[20:18] == 3'b000)    // Index Writeback Invalidate
                        || (rd_instruction[20:18] == 3'b010)    // Index Store Tag
                        || (rd_instruction[20:18] == 3'b100)    // Hit Invalidate
                        || (rd_instruction[20:18] == 3'b101));  // Hit Writeback Invalidate

    // Load decode: I-type opcodes that initiate a data-memory read.
    wire rd_mem_read = rd_instruction_valid && (
        (rd_op == LB_OP)  || (rd_op == LBU_OP) ||
        (rd_op == LH_OP)  || (rd_op == LHU_OP) ||
        (rd_op == LW_OP)  || (rd_op == LWL_OP) ||
        (rd_op == LWR_OP) || (rd_op == LL_OP)  ||
        (rd_op == LWC1)   || (rd_op == LWC2));

    // Store decode: I-type opcodes that initiate a data-memory write.
    wire rd_mem_write = rd_instruction_valid && (
        (rd_op == SB_OP)  || (rd_op == SH_OP)  ||
        (rd_op == SW_OP)  || (rd_op == SWL_OP) ||
        (rd_op == SWR_OP) || (rd_op == SC_OP)  ||
        (rd_op == SWC1)   || (rd_op == SWC2));

    // Effective address: GPR[rs] + sign_extend(offset[15:0]).
    // Uses forwarded operand A so a load/store immediately after a producing instruction
    // computes the correct base address.
    wire [A-1:0] rd_mem_address;
    generate
        if (FAST_ADD) begin : g_fast_address
            alu_fast_add #(.D(A)) u_address_add
            (   .i_a(fwd_a_dat), .i_b({{16{rd_immediate[I-1]}}, rd_immediate}), .i_carry(1'b0),
                .o_sum(rd_mem_address), .o_carry());
        end
        else begin : g_address
            assign rd_mem_address = fwd_a_dat + {{16{rd_immediate[I-1]}}, rd_immediate};
        end
    endgenerate

    // LWL/LWR merge base. In the R3000A mode an LWL or LWR in the delay slot of a load to
    // its rt merges with that load's value (the hardware forwards it), though every other
    // read in the delay slot sees the old value.
    wire rd_is_lwlr = (rd_op == LWL_OP) || (rd_op == LWR_OP);
    wire [D-1:0] rd_merge_dat =
        (R3000A && rd_is_lwlr && r3k_ld_direct && (wb_c_adr != {O{1'b0}}) && (wb_c_adr == rd_b_adr))
            ? wb_c_dat
      : (R3000A && rd_is_lwlr && r3k_pend_v && (r3k_pend_adr != {O{1'b0}}) && (r3k_pend_adr == rd_b_adr))
            ? r3k_pend_dat
      // LOAD_SLOT: the delay slot of a slot load (still in RD) merges with its value
      // (held there until it has arrived: sl_hold)
      : (LOAD_SLOT && rd_is_lwlr && sl_v && sl_ds && (sl_adr != {O{1'b0}}) && (sl_adr == rd_b_adr)
         && sl_got)
            ? sl_dat
      : fwd_b_dat;
    // R3000A: reserved instructions make no access and change no coprocessor state
    wire rd_r3k_ri = R3000A && rd_ri_r3k;

    // The FPR an LWC1, SWC1 or a move to or from CP1 names
    wire [O-1:0] cp1_rd_adr_n = (rd_is_lwc1 || rd_is_swc1) ? rd_instruction[20:16] : rd_cp1_adr;

    // ── EX-stage memory pipeline register ──────────────────────────────────────────────
    // Captures the RD-stage memory decode one clock later so it aligns with the
    // ALU's registered EX outputs.  Held (not advanced) while data_memory is stalling.
    //
    // Note the asymmetric reset widths:
    //   ex_cp0_adr      → OC bits ({rd, sel} composite, MIPS32r2)
    //   ex_cp1_adr      → O  bits (fs only)
    //   ex_cp1_ctrl_adr → O  bits (fs only)
    //   ex_cp_gpr_adr   → O  bits (GPR rt)
    always @(posedge i_clk) begin
        if (!i_rst_n || ex_flush) begin
            ex_mem_op_code    <= 6'b0;
            ex_mem_op_class   <= 3'b0;
            ex_mem_address    <= {A{1'b0}};
            ex_mem_write_data <= {D{1'b0}};
            ex_mem_reg_data   <= {D{1'b0}};
            ex_mem_read       <= 1'b0;
            ex_mem_write      <= 1'b0;
            ex_mem_c_adr      <= {O{1'b0}};
            ex_lui            <= 1'b0;
            ex_lui_adr        <= {O{1'b0}};
            ex_lui_dat        <= {D{1'b0}};

            ex_cp0_en         <= 1'b0;
            ex_cp0_we         <= 1'b0;
            ex_cp0_adr        <= {OC{1'b0}};      // 8-bit reset width matches new {rd,sel}
            ex_cp0_wdata      <= {D{1'b0}};
            ex_cp0_mfc        <= 1'b0;
            ex_cp0_tlbop      <= TLBOP_NONE;

            ex_cp1_en         <= 1'b0;
            ex_cp1_we         <= 1'b0;
            ex_cp1_hi_we      <= 1'b0;
            ex_cp1_hi_read    <= 1'b0;
            ex_cp1_adr        <= {O{1'b0}};       // 5-bit fs field — unchanged
            ex_cp1_wdata      <= {D{1'b0}};
            ex_cp1_mfc        <= 1'b0;
            ex_cp1_lwc1       <= 1'b0;
            ex_cp1_swc1       <= 1'b0;

            ex_cp1_ctrl_we    <= 1'b0;
            ex_cp1_ctrl_adr   <= {O{1'b0}};       // 5-bit fs field — unchanged
            ex_cp1_ctrl_wdata <= {D{1'b0}};
            ex_cp1_ctrl_mfc   <= 1'b0;

            ex_cp_gpr_adr     <= {O{1'b0}};

            ex_cop2_mf        <= 1'b0;
            ex_cop2_mt        <= 1'b0;
            ex_cop2_cmd       <= 1'b0;
            ex_cop2_lwc2      <= 1'b0;
            ex_cop2_swc2      <= 1'b0;
            ex_cop2_cn        <= 1'b0;
            ex_cop2_adr       <= 5'd0;
            ex_cop2_wdata     <= {D{1'b0}};
            ex_cop2_cmdf      <= 25'd0;

            ex_fp_en          <= 1'b0;
            ex_fp_op          <= 4'b0;
            ex_fp_fs          <= {O{1'b0}};
            ex_fp_ft          <= {O{1'b0}};
            ex_fp_fd          <= {O{1'b0}};
            ex_fp_cc          <= 3'b0;
            ex_fp_cond        <= 4'b0;
            ex_fp_fmt_d       <= 1'b0;
            ex_fp_res_d       <= 1'b0;

            ex_pc             <= {A{1'b0}};
            ex_is16           <= 1'b0;
            ex_m16_cont       <= 1'b0;
            ex_in_delay_slot  <= 1'b0;
            ex_bt             <= 1'b0;
            ex_syscall        <= 1'b0;
            ex_break          <= 1'b0;
            ex_div            <= 1'b0;
            ex_div_signed     <= 1'b0;
            ex_div_a          <= {D{1'b0}};
            ex_div_b          <= {D{1'b0}};
            ex_mul            <= 1'b0;
            ex_mul_c          <= 1'b0;
            ex_mul_signed     <= 1'b0;
            ex_mul_acc        <= 1'b0;
            ex_mul_sub        <= 1'b0;
            ex_mul_hilo       <= {2*D{1'b0}};
            ex_eret           <= 1'b0;
            ex_deret          <= 1'b0;
            ex_sdbbp          <= 1'b0;
            ex_icache_inval   <= 1'b0;
            ex_dcache_inval   <= 1'b0;
            ex_trap           <= 1'b0;
            ex_reserved_instr <= 1'b0;
            ex_valid          <= 1'b0;
            ex_ifault         <= 1'b0;
            ex_ifault_refill  <= 1'b0;
            ex_ifault_adel    <= 1'b0;
            ex_imulti         <= 1'b0;
            ex_ibe            <= 1'b0;
            ex_cpu_unusable   <= 1'b0;
            ex_cpu_ce         <= 2'd0;
            ex_rfe            <= 1'b0;
            ex_wait           <= 1'b0;
            ex_mfmc0          <= 1'b0;
            ex_mfmc0_sc       <= 1'b0;
            ex_rdpgpr         <= 1'b0;
            ex_rdhwr          <= 1'b0;
            ex_hwr_sel        <= 2'd0;
            ex_wrpgpr         <= 1'b0;
            ex_pgpr_rd        <= {O{1'b0}};
            ex_instruction    <= {D{1'b0}};
        end
        else if (!ex_hold) begin
            ex_mem_op_code    <= rd_op;             //
            ex_mem_op_class   <= {rd_op == SC_OP,
                                  (rd_op == LW_OP) || (rd_op == SW_OP) || (rd_op == LL_OP) || (rd_op == SC_OP)
                                  || (rd_op == LWC1) || (rd_op == SWC1) || (rd_op == LWC2) || (rd_op == SWC2),
                                  (rd_op == LH_OP) || (rd_op == LHU_OP) || (rd_op == SH_OP)};
            ex_mem_address    <= rd_mem_address;    //
            ex_mem_write_data <= fwd_b_dat;         // GPR[rt] — store data (forwarded)
            ex_mem_reg_data   <= rd_merge_dat;      // GPR[rt] — LWL/LWR merge base (forwarded)
            ex_mem_read       <= rd_mem_read  && !rd_cpu_unusable && !rd_r3k_ri;
            ex_mem_write      <= rd_mem_write && !rd_cpu_unusable && !rd_r3k_ri;
            ex_mem_c_adr      <= rd_c_adr;          // destination register (rt for loads)
            ex_lui            <= rd_is_lui;
            ex_lui_adr        <= rd_c_adr;
            ex_lui_dat        <= {rd_immediate, 16'h0000};

            ex_cp0_en         <= rd_is_cop0 && !rd_is_bc0 && !rd_cpu_unusable && !rd_r3k_ri;
            ex_cp0_we         <= rd_is_mtc0 || rd_is_mfmc0;     // DI/EI write Status
            ex_cp0_adr        <= rd_cp0_adr;        // 8-bit {rd, sel} composite
            ex_cp0_wdata      <= fwd_b_dat;
            ex_cp0_mfc        <= rd_is_mfc0 || rd_is_mfmc0;     // DI/EI read Status into rt
            ex_cp0_tlbop      <= rd_cp0_tlbop;

            ex_cp1_en         <= rd_is_cop1  && !rd_cpu_unusable;
            ex_cp1_we         <= rd_is_mtc1  && !rd_cpu_unusable;
            ex_cp1_hi_we      <= rd_is_mthc1 && !rd_cpu_unusable;
            ex_cp1_hi_read    <= rd_is_mfhc1;
            ex_cp1_adr        <= cp1_rd_adr_n;
            ex_cp1_wdata      <= fwd_b_dat;
            ex_cp1_mfc        <= rd_is_mfc1 || rd_is_mfhc1;
            ex_cp1_lwc1       <= rd_is_lwc1 && !rd_cpu_unusable;
            ex_cp1_swc1       <= rd_is_swc1 && !rd_cpu_unusable;

            ex_cp1_ctrl_we    <= rd_is_ctc1 && !rd_cpu_unusable;
            ex_cp1_ctrl_adr   <= rd_cp1_adr;        // 5-bit fs field
            ex_cp1_ctrl_wdata <= fwd_b_dat;
            ex_cp1_ctrl_mfc   <= rd_is_cfc1;

            ex_cp_gpr_adr     <= rd_cp_gpr_adr;

            ex_cop2_mf        <= (rd_is_mfc2 || rd_is_cfc2) && !rd_cpu_unusable;
            ex_cop2_mt        <= (rd_is_mtc2 || rd_is_ctc2) && !rd_cpu_unusable;
            ex_cop2_cmd       <= rd_is_cop2_cmd && !rd_cpu_unusable;
            ex_cop2_lwc2      <= rd_is_lwc2 && !rd_cpu_unusable;
            ex_cop2_swc2      <= rd_is_swc2 && !rd_cpu_unusable;
            ex_cop2_cn        <= rd_is_cfc2 || rd_is_ctc2;
            ex_cop2_adr       <= (rd_is_lwc2 || rd_is_swc2) ? rd_instruction[20:16] : rd_instruction[15:11];
            ex_cop2_wdata     <= fwd_b_dat;
            ex_cop2_cmdf      <= rd_instruction[24:0];

            ex_fp_en          <= rd_is_fpop && !rd_cpu_unusable;
            ex_fp_op          <= rd_fp_op;
            ex_fp_fs          <= rd_fp_fs;
            ex_fp_ft          <= rd_fp_ft;
            ex_fp_fd          <= rd_fp_fd;
            ex_fp_cc          <= rd_fp_cc;
            ex_fp_cond        <= rd_fp_cond;
            ex_fp_fmt_d       <= rd_fp_fmt_d;
            ex_fp_res_d       <= rd_fp_res_d;

            // Exception-related capture — needed in EX for EPC computation and the
            // synchronous exception priority encoder.  `delay_slot_active` is the
            // RD-stage flag, so it correctly tags the instruction now entering EX
            // as a delay slot of a taken branch when set.
            ex_pc             <= rd_s_is16 ? rd_s_ipc                // MIPS16e: the instruction's own address
                                           : rd_program_counter - 32'd4; // the fetch PC runs one word ahead of the instruction it accompanies
            ex_is16           <= rd_s_is16;
            ex_m16_cont       <= rd_s_cont;
            ex_in_delay_slot  <= delay_slot_active || nt_slot;
            ex_bt             <= delay_slot_active;
            ex_syscall        <= rd_is_syscall;
            ex_break          <= rd_is_break;
            ex_div            <= rd_is_div;
            ex_div_signed     <= (rd_instruction[5:0] == DIV_FUNC);
            ex_div_a          <= fwd_a_dat;
            ex_div_b          <= fwd_b_dat;
            // A multiply takes its operands from ex_div_a and ex_div_b too
            ex_mul            <= rd_is_mul;
            ex_mul_c          <= rd_is_mul && rd_is_mul_c;
            ex_mul_signed     <= (rd_instruction[5:0] != MULTU_FUNC) && (rd_instruction[5:0] != MADDU_FUNC)
                                 && (rd_instruction[5:0] != MSUBU_FUNC);
            ex_mul_acc        <= rd_is_macc;
            ex_mul_sub        <= (rd_instruction[5:0] == MSUB_FUNC) || (rd_instruction[5:0] == MSUBU_FUNC);
            ex_mul_hilo       <= MULTIPLY_PIPE ? {fwd_h_dat, fwd_l_dat} : {2*D{1'b0}};
            ex_eret           <= rd_is_eret && !R3000A;
            ex_deret          <= rd_is_deret && !rd_cpu_unusable;
            ex_sdbbp          <= rd_is_sdbbp;
            ex_icache_inval   <= rd_is_synci || rd_is_cache_iinv;
            ex_dcache_inval   <= rd_is_cache_dinv;
            ex_trap           <= !R3000A && ((rd_is_trap_r && rd_trap_cond) || (rd_is_trap_i && rd_trap_i_cond));
            ex_reserved_instr <= rd_reserved && !rd_cpu_unusable;
            ex_valid          <= rd_instruction_valid;
            ex_ifault         <= rd_ifault        && rd_instruction_valid;
            ex_ifault_refill  <= rd_ifault_refill && rd_instruction_valid;
            ex_ifault_adel    <= rd_ifault_adel   && rd_instruction_valid;
            ex_imulti         <= rd_imulti        && rd_instruction_valid;
            ex_ibe            <= rd_ibe           && rd_instruction_valid;
            ex_cpu_unusable   <= rd_cpu_unusable;
            ex_cpu_ce         <= rd_cpu_ce;
            ex_rfe            <= rd_is_rfe && !rd_cpu_unusable;
            ex_wait           <= rd_is_wait && !rd_cpu_unusable;
            ex_mfmc0          <= rd_is_mfmc0 && !rd_cpu_unusable;
            ex_mfmc0_sc       <= rd_instruction[5];
            ex_rdpgpr         <= rd_is_rdpgpr && !rd_cpu_unusable;
            ex_rdhwr          <= rd_rdhwr_ok;
            ex_hwr_sel        <= rd_instruction[12:11];
            ex_wrpgpr         <= rd_is_wrpgpr && !rd_cpu_unusable;
            ex_pgpr_rd        <= rd_instruction[15:11];
            ex_instruction    <= rd_instruction_raw;
        end
        // LOAD_SLOT: an LWL/LWR in a slot load's delay slot, waiting in EX for the port,
        // merges with that load's value as it arrives
        else if (sl_ex_merge) begin
            ex_mem_reg_data   <= sl_data;
        end
    end

    // The fetched word, for the trace taps: the R3000A mode decodes a canonical copy
    // (r3k_canonical above), so the original travels beside it with the same stalls and
    // flushes as the ID (u_instruction_decoder) and RD (u_registers) registers.
    generate
        if (R3000A) begin : g_r3k_raw
            reg [D-1:0] r3k_raw_id, r3k_raw_rd;
            always @(posedge i_clk or negedge i_rst_n)
                if (!i_rst_n)          r3k_raw_id <= {D{1'b0}};
                else if (fe_flush)     r3k_raw_id <= {D{1'b0}};
                else if (!rd_stall)    r3k_raw_id <= if_instruction_raw;
            always @(posedge i_clk)
                if (!i_rst_n || ex_flush || rd_kill) r3k_raw_rd <= {D{1'b0}};
                else if (!rd_side_stall)             r3k_raw_rd <= r3k_raw_id;
            assign rd_instruction_raw = r3k_raw_rd;
        end else begin : g_raw
            assign rd_instruction_raw = rd_instruction;
        end
    endgenerate

    // ── Instruction-fetch TLB fault tagging ─────────────────────────────────────────────
    // instruction_memory registers its output, so the word for PC = X is delivered while
    // the PC already reads X+4.  The IMMU result is therefore sampled with the same hold
    // behaviour as the instruction register (every non-stalled cycle) and travels with
    // the word.  A faulted word is replaced with a NOP and the fault rides down the
    // pipeline (mirroring the ID/RD stall and flush controls) so it is raised in EX with
    // EPC = the faulting fetch address.  Wrong-path fetches squashed by a branch flush
    // never reach EX and so never fault.
    // A misaligned PC (a JR, JALR or ERET to one) and a user-mode fetch from a kernel
    // address are address errors (AdEL, BadVAddr = the PC) taken the same way (BUG-055).
    reg if_fault_q;
    reg if_fault_refill_q;
    reg if_fault_adel_q;
    reg if_multi_q;                    // R3000A TLB: the fetch matched two entries (SR.TS)
    // With MIPS16e the PC never has bit 0 set (it is the ISA mode); a MIPS32 fetch with bit 1
    // set is misaligned, a MIPS16e one is not.
    wire if_addr_fault = (M16 ? (!r_isa16 && if_program_counter[1]) : (if_program_counter[1:0] != 2'b00))
                         || i_addr_error;
    always @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            if_fault_q        <= 1'b0;
            if_fault_refill_q <= 1'b0;
            if_fault_adel_q   <= 1'b0;
            if_multi_q        <= 1'b0;
        end else if (!im_stall) begin
            if_fault_q        <= i_tlb_miss || i_tlb_invalid || if_addr_fault;
            if_fault_refill_q <= i_tlb_miss && !if_addr_fault;
            if_fault_adel_q   <= if_addr_fault;
            if_multi_q        <= i_tlb_multi && (if_program_counter[1:0] == 2'b00);
        end
    end

    wire if_fetch_fault        = if_instruction_valid && if_fault_q;
    assign if_instruction_raw = if_fetch_fault ? {D{1'b0}} : if_instruction;

    // R3000A mode: the R3000A ignores operand fields an instruction does not use (psx-spx,
    // "Illegal Opcodes": unused bits "do not necessarily trigger exceptions"), but this
    // core's decoders match some forms on the whole word (a MULT with rd != 0 did
    // nothing). So the word is made canonical once, before decode: those fields are
    // cleared, and a REGIMM's rt becomes {link, 000, rt[0]} with link = (rt[4:1] == 1000),
    // as the R3000A decodes every rt (DuckStation, cpu_core.cpp). ex_instruction still
    // carries the fetched word for the trace taps (r3k_raw_* below).
    function automatic logic [31:0] r3k_canonical(input logic [31:0] w);
        logic [31:0] c;
        c = w;
        case (w[31:26])
            SPECIAL: case (w[5:0])
                6'h00, 6'h02, 6'h03:         c[25:21] = 5'd0;     // SLL SRL SRA: rs
                6'h04, 6'h06, 6'h07:         c[10:6]  = 5'd0;     // SLLV SRLV SRAV: sa
                6'h08:                       c[20:6]  = 15'd0;    // JR: rt, rd, sa
                6'h09: begin                 c[20:16] = 5'd0;     // JALR: rt, sa
                                             c[10:6]  = 5'd0; end
                6'h10, 6'h12: begin          c[25:16] = 10'd0;    // MFHI MFLO: rs, rt, sa
                                             c[10:6]  = 5'd0; end
                6'h11, 6'h13:                c[20:6]  = 15'd0;    // MTHI MTLO: rt, rd, sa
                6'h18, 6'h19, 6'h1A, 6'h1B:  c[15:6]  = 10'd0;    // MULT(U) DIV(U): rd, sa
                6'h20, 6'h21, 6'h22, 6'h23, 6'h24, 6'h25, 6'h26, 6'h27,
                6'h2A, 6'h2B:                c[10:6]  = 5'd0;     // three-register ALU: sa
                default: ;                                        // SYSCALL/BREAK code; RI
            endcase
            REGIMM:     c[20:16] = {(w[20:17] == 4'b1000), 3'b000, w[16]};
            BLEZ, BGTZ: c[20:16] = 5'd0;                          // rt
            LUI:        c[25:21] = 5'd0;                          // rs
            COP0, COP2: if (!w[25] && !w[24] && !w[21])           // rs = 0, 2, 4, 6: MFCz CFCz MTCz CTCz
                            c[10:0] = 11'd0;
            default: ;
        endcase
        return c;
    endfunction
    wire [D-1:0] if_instruction_nullified = R3000A ? r3k_canonical(if_instruction_raw)
                                                   : if_instruction_raw;

    // ── MIPS16e (FEAT-051 step 10) ───────────────────────────────────────────────────────
    // The ISA mode is bit 0 of every jump target, of EPC and of ErrorEPC/DEPC: a redirect or
    // an exception loads it into r_isa16 and the PC takes the target with bit 0 cleared. In
    // MIPS16e mode the PC steps by 2 and each fetch delivers the word holding the halfword
    // at the PC; the expander below picks that halfword and turns each MIPS16e instruction
    // into the MIPS32 instruction that does the same, which the decoder and everything after
    // it run unchanged. What a MIPS32 word cannot say travels beside it to RD and EX:
    //   m16x.tgt   the absolute target of a MIPS16e branch or JAL/JALX (bit 0 = the mode after)
    //   m16x.compact  no delay slot (B, BEQZ, BNEZ, BTEQZ, BTNEZ, JRC, JALRC)
    //   m16x.link  the return address of JAL/JALX/JALR/JALRC (bit 0 = 1)
    //   m16x.ri    Reserved Instruction (an undefined encoding, or one not built yet)
    //   m16x.opa   operand A in place of GPR[rs] (ADDIUPC, LWPC: the PC, low 2 bits clear)
    //   m16x.dslot the instruction has a delay slot (JAL, JALX, JR, JALR)
    //   m16x.svrs  SAVE/RESTORE, with its fields in m16x.svp: a sequence of micro-ops below
    // A 32-bit MIPS16e instruction (JAL/JALX, or EXTEND and the instruction it extends) is
    // two fetches: the first half is held (m16_pend) and a bubble goes to ID; the second
    // completes it. The pair is joined only when the second halfword's address follows the
    // first's, so a first half left over from a wrong path is dropped.
    typedef struct packed {
        logic        s;                 // 1: SAVE, 0: RESTORE
        logic        ra, s0, s1;
        logic [2:0]  xs;                // xsregs: $18.., and $30 at 7
        logic [3:0]  aregs;             // arguments and static registers
        logic [10:0] fs;                // frame size in bytes
    } m16svp_t;
    typedef struct packed {
        logic [31:0] w;
        logic        ri;
        logic        compact;
        logic        tgt_v;
        logic [31:0] tgt;
        logic        link_v;
        logic [31:0] link;
        logic        opa_v;
        logic [31:0] opa;
        logic        dslot;
        logic        svrs;
        m16svp_t     svp;
    } m16x_t;
    // MIPS16e register field → GPR: 0, 1 are $16, $17; 2-7 are $2-$7
    function automatic logic [4:0] m16r(input logic [2:0] r);
        return (r[2:1] == 2'b00) ? {4'b1000, r[0]} : {2'b00, r};
    endfunction
    function automatic logic [31:0] m16_rt(input logic [4:0] rs, input logic [4:0] rt, input logic [4:0] rd,
                                           input logic [4:0] sa, input logic [5:0] f);
        return {6'd0, rs, rt, rd, sa, f};
    endfunction
    function automatic logic [31:0] m16_it(input logic [5:0] op, input logic [4:0] rs, input logic [4:0] rt,
                                           input logic [15:0] imm);
        return {op, rs, rt, imm};
    endfunction
    // An extended instruction: EXTEND (e) and the instruction it extends (i). The immediate is
    // {e[4:0], e[10:5], i[4:0]} (16 bits, not scaled), {e[3:0], e[10:4], i[3:0]} for RRI-A
    // ADDIU (15 bits), and e[10:6] is the shift amount of a shift.
    function automatic m16x_t m16_extended(input logic [15:0] e, input logic [15:0] i, input logic [31:0] pc);
        m16x_t       x;
        logic [4:0]  rx, ry;
        logic [15:0] imm;
        logic [31:0] nxt, br;
        x   = '0;
        rx  = m16r(i[10:8]);
        ry  = m16r(i[7:5]);
        imm = {e[4:0], e[10:5], i[4:0]};
        nxt = pc + 32'd4;
        br  = (nxt + {{15{imm[15]}}, imm, 1'b0}) | 32'd1;
        case (i[15:11])
            5'b00000: x.w = m16_it(6'h09, 5'd29, rx, imm);                     // ADDIU rx, sp, imm
            5'b00001: begin                                                    // ADDIUPC rx, imm
                x.w = m16_it(6'h09, 5'd0, rx, imm);
                x.opa_v = 1'b1; x.opa = {pc[31:2], 2'b00};
            end
            5'b00010: begin                                                    // B
                x.w = m16_it(6'h04, 5'd0, 5'd0, 16'd0);
                x.compact = 1'b1; x.tgt_v = 1'b1; x.tgt = br;
            end
            5'b00100, 5'b00101: begin                                          // BEQZ / BNEZ rx
                x.w = m16_it(i[11] ? 6'h05 : 6'h04, rx, 5'd0, 16'd0);
                x.compact = 1'b1; x.tgt_v = 1'b1; x.tgt = br;
            end
            5'b00110: case (i[1:0])                                            // SLL / SRL / SRA, sa = e[10:6]
                2'b00:   x.w = m16_rt(5'd0, ry, rx, e[10:6], 6'h00);
                2'b10:   x.w = m16_rt(5'd0, ry, rx, e[10:6], 6'h02);
                2'b11:   x.w = m16_rt(5'd0, ry, rx, e[10:6], 6'h03);
                default: x.ri = 1'b1;
            endcase
            5'b01000: if (!i[4]) x.w = m16_it(6'h09, rx, ry, {e[3], e[3:0], e[10:4], i[3:0]});  // ADDIU ry, rx, simm15
                      else       x.ri = 1'b1;
            5'b01001: x.w = m16_it(6'h09, rx, rx, imm);                        // ADDIU rx, imm
            5'b01010: x.w = m16_it(6'h0A, rx, 5'd24, imm);                     // SLTI  (sign-extended)
            5'b01011: x.w = m16_it(6'h0B, rx, 5'd24, imm);                     // SLTIU (sign-extended)
            5'b01100: case (i[10:8])                                           // I8
                3'b000, 3'b001: begin                                          // BTEQZ / BTNEZ
                    x.w = m16_it(i[8] ? 6'h05 : 6'h04, 5'd24, 5'd0, 16'd0);
                    x.compact = 1'b1; x.tgt_v = 1'b1; x.tgt = br;
                end
                3'b010:  x.w = m16_it(6'h2B, 5'd29, 5'd31, imm);               // SW ra, imm(sp)
                3'b011:  x.w = m16_it(6'h09, 5'd29, 5'd29, imm);               // ADJSP imm
                3'b100: begin                                                  // SAVE/RESTORE, extended
                    x.svrs = 1'b1;
                    x.svp  = '{s: i[7], ra: i[6], s0: i[5], s1: i[4], xs: e[10:8], aregs: e[3:0],
                               fs: {e[7:4], i[3:0], 3'b000}};
                    x.ri   = (e[3:0] == 4'hF);                                 // aregs 1111: reserved
                end
                default: x.ri = 1'b1;
            endcase
            5'b01101: x.w = m16_it(6'h0D, 5'd0, rx, imm);                      // LI   (zero-extended)
            5'b01110: x.w = m16_it(6'h0E, rx, 5'd24, imm);                     // CMPI (zero-extended)
            5'b10000: x.w = m16_it(6'h20, rx, ry, imm);                        // LB  ry, imm(rx)
            5'b10001: x.w = m16_it(6'h21, rx, ry, imm);                        // LH
            5'b10010: x.w = m16_it(6'h23, 5'd29, rx, imm);                     // LW rx, imm(sp)
            5'b10011: x.w = m16_it(6'h23, rx, ry, imm);                        // LW
            5'b10100: x.w = m16_it(6'h24, rx, ry, imm);                        // LBU
            5'b10101: x.w = m16_it(6'h25, rx, ry, imm);                        // LHU
            5'b10110: begin                                                    // LWPC rx, imm
                x.w = m16_it(6'h23, 5'd0, rx, imm);
                x.opa_v = 1'b1; x.opa = {pc[31:2], 2'b00};
            end
            5'b11000: x.w = m16_it(6'h28, rx, ry, imm);                        // SB
            5'b11001: x.w = m16_it(6'h29, rx, ry, imm);                        // SH
            5'b11010: x.w = m16_it(6'h2B, 5'd29, rx, imm);                     // SW rx, imm(sp)
            5'b11011: x.w = m16_it(6'h2B, rx, ry, imm);                        // SW
            default:  x.ri = 1'b1;          // RRR, RR, JAL, EXTEND and the MIPS64 opcodes take no EXTEND
        endcase
        return x;
    endfunction
    // Micro-op k of SAVE/RESTORE as a MIPS32 word, and whether it is the last. SAVE stores the
    // argument registers at sp+0, sp+4, ..., then, downward from sp, $31, $30 and $23..$18
    // (xsregs), $17, $16 and the static registers $7..$4, and moves sp down by the frame;
    // RESTORE loads the same registers (not the arguments) downward from sp + frame and moves
    // sp up. sp changes only in the last micro-op, so an exception part way through restarts
    // the instruction from the start with the same addresses.
    function automatic logic [32:0] m16_svrs_op(input m16svp_t p, input logic [4:0] k);
        logic [31:0] ops [19];
        logic [5:0]  op;
        int          n, off, args, ast;
        n  = 0;
        op = p.s ? 6'h2B : 6'h23;                                              // SW / LW
        case (p.aregs)
            4'd0:  begin args = 0; ast = 0; end
            4'd1:  begin args = 0; ast = 1; end
            4'd2:  begin args = 0; ast = 2; end
            4'd3:  begin args = 0; ast = 3; end
            4'd4:  begin args = 1; ast = 0; end
            4'd5:  begin args = 1; ast = 1; end
            4'd6:  begin args = 1; ast = 2; end
            4'd7:  begin args = 1; ast = 3; end
            4'd8:  begin args = 2; ast = 0; end
            4'd9:  begin args = 2; ast = 1; end
            4'd10: begin args = 2; ast = 2; end
            4'd11: begin args = 0; ast = 4; end
            4'd12: begin args = 3; ast = 0; end
            4'd13: begin args = 3; ast = 1; end
            4'd14: begin args = 4; ast = 0; end
            default: begin args = 0; ast = 0; end
        endcase
        for (int j = 0; j < 19; j++) ops[j] = 32'd0;
        if (p.s)
            for (int j = 0; j < 4; j++)
                if (j < args) begin
                    ops[n] = m16_it(6'h2B, 5'd29, 5'(4 + j), 16'(4 * j));
                    n++;
                end
        off = p.s ? 0 : int'(p.fs);
        if (p.ra) begin off -= 4; ops[n] = m16_it(op, 5'd29, 5'd31, 16'(off)); n++; end
        for (int t = 7; t >= 1; t--)
            if (int'(p.xs) >= t) begin
                off -= 4;
                ops[n] = m16_it(op, 5'd29, (t == 7) ? 5'd30 : 5'(17 + t), 16'(off));
                n++;
            end
        if (p.s1) begin off -= 4; ops[n] = m16_it(op, 5'd29, 5'd17, 16'(off)); n++; end
        if (p.s0) begin off -= 4; ops[n] = m16_it(op, 5'd29, 5'd16, 16'(off)); n++; end
        for (int t = 1; t <= 4; t++)
            if (ast >= t) begin
                off -= 4;
                ops[n] = m16_it(op, 5'd29, 5'(8 - t), 16'(off));
                n++;
            end
        ops[n] = m16_it(6'h09, 5'd29, 5'd29, p.s ? -(16'(p.fs)) : 16'(p.fs)); // ADDIU sp, sp, ∓frame
        return {ops[k], int'(k) == n};
    endfunction
    // pcrel: the base of a 16-bit ADDIUPC/LWPC (its own address, or the jump's in a delay slot)
    function automatic m16x_t m16_expand(input logic [15:0] h, input logic [15:0] h2, input logic is32,
                                         input logic [31:0] pc, input logic [31:0] pcrel);
        m16x_t       x;
        logic [4:0]  rx, ry, rz, sa;
        logic [31:0] nxt;
        x   = '0;
        rx  = m16r(h[10:8]);
        ry  = m16r(h[7:5]);
        rz  = m16r(h[4:2]);
        nxt = pc + (is32 ? 32'd4 : 32'd2);
        if (is32) begin
            if (h[15:11] == 5'b00011) begin                    // JAL / JALX target26 = {h[4:0], h[9:5], h2}
                x.w      = {6'h03, h[4:0], h[9:5], h2};        // JAL: links $31, has a delay slot
                x.tgt_v  = 1'b1;
                x.tgt    = {nxt[31:28], h[4:0], h[9:5], h2, 1'b0, !h[10]};  // JALX (h[10]) leaves MIPS16e
                x.link_v = 1'b1;
                x.link   = (pc + 32'd6) | 32'd1;               // past the 16-bit delay slot
                x.dslot  = 1'b1;
            end else
                x = m16_extended(h, h2, pc);                   // EXTEND
            return x;
        end
        case (h[15:11])
            5'b00001: begin                                                    // ADDIUPC rx, imm8<<2
                x.w = m16_it(6'h09, 5'd0, rx, {6'd0, h[7:0], 2'b00});
                x.opa_v = 1'b1; x.opa = {pcrel[31:2], 2'b00};
            end
            5'b10110: begin                                                    // LWPC rx, imm8<<2
                x.w = m16_it(6'h23, 5'd0, rx, {6'd0, h[7:0], 2'b00});
                x.opa_v = 1'b1; x.opa = {pcrel[31:2], 2'b00};
            end
            5'b00000: x.w = m16_it(6'h09, 5'd29, rx, {6'd0, h[7:0], 2'b00});    // ADDIU rx, sp, imm8<<2
            5'b00010: begin                                                    // B
                x.w = m16_it(6'h04, 5'd0, 5'd0, 16'd0);
                x.compact = 1'b1; x.tgt_v = 1'b1;
                x.tgt = (nxt + {{20{h[10]}}, h[10:0], 1'b0}) | 32'd1;
            end
            5'b00100, 5'b00101: begin                                          // BEQZ / BNEZ rx
                x.w = m16_it(h[11] ? 6'h05 : 6'h04, rx, 5'd0, 16'd0);
                x.compact = 1'b1; x.tgt_v = 1'b1;
                x.tgt = (nxt + {{23{h[7]}}, h[7:0], 1'b0}) | 32'd1;
            end
            5'b00110: begin                                                    // SLL / SRL / SRA rx, ry, sa
                sa = (h[4:2] == 3'd0) ? 5'd8 : {2'd0, h[4:2]};
                case (h[1:0])
                    2'b00:   x.w = m16_rt(5'd0, ry, rx, sa, 6'h00);
                    2'b10:   x.w = m16_rt(5'd0, ry, rx, sa, 6'h02);
                    2'b11:   x.w = m16_rt(5'd0, ry, rx, sa, 6'h03);
                    default: x.ri = 1'b1;                                      // DSLL (MIPS64)
                endcase
            end
            5'b01000: if (!h[4]) x.w = m16_it(6'h09, rx, ry, {{12{h[3]}}, h[3:0]});  // ADDIU ry, rx, simm4
                      else       x.ri = 1'b1;                                  // DADDIU
            5'b01001: x.w = m16_it(6'h09, rx, rx, {{8{h[7]}}, h[7:0]});        // ADDIU rx, simm8
            5'b01010: x.w = m16_it(6'h0A, rx, 5'd24, {8'd0, h[7:0]});          // SLTI  (T = rx < imm8)
            5'b01011: x.w = m16_it(6'h0B, rx, 5'd24, {8'd0, h[7:0]});          // SLTIU
            5'b01100: case (h[10:8])                                           // I8
                3'b000, 3'b001: begin                                          // BTEQZ / BTNEZ
                    x.w = m16_it(h[8] ? 6'h05 : 6'h04, 5'd24, 5'd0, 16'd0);
                    x.compact = 1'b1; x.tgt_v = 1'b1;
                    x.tgt = (nxt + {{23{h[7]}}, h[7:0], 1'b0}) | 32'd1;
                end
                3'b010:  x.w = m16_it(6'h2B, 5'd29, 5'd31, {6'd0, h[7:0], 2'b00});   // SW ra, imm8<<2(sp)
                3'b011:  x.w = m16_it(6'h09, 5'd29, 5'd29, {{5{h[7]}}, h[7:0], 3'b000}); // ADJSP
                3'b101:  x.w = m16_rt(m16r(h[2:0]), 5'd0, {h[4:3], h[7:5]}, 5'd0, 6'h21);  // MOV32R
                3'b111:  x.w = m16_rt(h[4:0], 5'd0, ry, 5'd0, 6'h21);                    // MOVR32
                3'b100: begin                                                  // SAVE/RESTORE
                    x.svrs = 1'b1;
                    x.svp  = '{s: h[7], ra: h[6], s0: h[5], s1: h[4], xs: 3'd0, aregs: 4'd0,
                               fs: (h[3:0] == 4'd0) ? 11'd128 : {4'd0, h[3:0], 3'b000}};
                end
                default: x.ri = 1'b1;                                          // MIPS64 (I8 110)
            endcase
            5'b01101: x.w = m16_it(6'h0D, 5'd0, rx, {8'd0, h[7:0]});           // LI  rx, imm8
            5'b01110: x.w = m16_it(6'h0E, rx, 5'd24, {8'd0, h[7:0]});          // CMPI (T = rx ^ imm8)
            5'b10000: x.w = m16_it(6'h20, rx, ry, {11'd0, h[4:0]});            // LB  ry, off5(rx)
            5'b10001: x.w = m16_it(6'h21, rx, ry, {10'd0, h[4:0], 1'b0});      // LH
            5'b10010: x.w = m16_it(6'h23, 5'd29, rx, {6'd0, h[7:0], 2'b00});   // LW rx, imm8<<2(sp)
            5'b10011: x.w = m16_it(6'h23, rx, ry, {9'd0, h[4:0], 2'b00});      // LW
            5'b10100: x.w = m16_it(6'h24, rx, ry, {11'd0, h[4:0]});            // LBU
            5'b10101: x.w = m16_it(6'h25, rx, ry, {10'd0, h[4:0], 1'b0});      // LHU
            5'b11000: x.w = m16_it(6'h28, rx, ry, {11'd0, h[4:0]});            // SB
            5'b11001: x.w = m16_it(6'h29, rx, ry, {10'd0, h[4:0], 1'b0});      // SH
            5'b11010: x.w = m16_it(6'h2B, 5'd29, rx, {6'd0, h[7:0], 2'b00});   // SW rx, imm8<<2(sp)
            5'b11011: x.w = m16_it(6'h2B, rx, ry, {9'd0, h[4:0], 2'b00});      // SW
            5'b11100: case (h[1:0])                                            // RRR
                2'b01:   x.w = m16_rt(rx, ry, rz, 5'd0, 6'h21);                // ADDU rz, rx, ry
                2'b11:   x.w = m16_rt(rx, ry, rz, 5'd0, 6'h23);                // SUBU
                default: x.ri = 1'b1;                                          // DADDU, DSUBU
            endcase
            5'b11101: case (h[4:0])                                            // RR
                5'b00000: case (h[7:5])                                        // {nd, l, ra}
                    3'b000, 3'b001, 3'b100, 3'b101: begin                      // JR(C) rx / ra
                        x.w = m16_rt(h[5] ? 5'd31 : rx, 5'd0, 5'd0, 5'd0, 6'h08);
                        x.compact = h[7];
                        x.dslot = !h[7];
                    end
                    3'b010, 3'b110: begin                                      // JALR(C) ra, rx
                        x.w = m16_rt(rx, 5'd0, 5'd31, 5'd0, 6'h09);
                        x.compact = h[7];
                        x.dslot = !h[7];
                        x.link_v = 1'b1;
                        x.link = (pc + (h[7] ? 32'd2 : 32'd4)) | 32'd1;
                    end
                    default: x.ri = 1'b1;
                endcase
                5'b00001: x.w = {6'h1C, 14'd0, h[10:5], 6'h3F};                // SDBBP code
                5'b00101: x.w = {6'h00, 14'd0, h[10:5], 6'h0D};                // BREAK code
                5'b00010: x.w = m16_rt(rx, ry, 5'd24, 5'd0, 6'h2A);            // SLT  (T = rx < ry)
                5'b00011: x.w = m16_rt(rx, ry, 5'd24, 5'd0, 6'h2B);            // SLTU
                5'b00100: x.w = m16_rt(rx, ry, ry, 5'd0, 6'h04);               // SLLV ry, rx
                5'b00110: x.w = m16_rt(rx, ry, ry, 5'd0, 6'h06);               // SRLV
                5'b00111: x.w = m16_rt(rx, ry, ry, 5'd0, 6'h07);               // SRAV
                5'b01010: x.w = m16_rt(rx, ry, 5'd24, 5'd0, 6'h26);            // CMP  (T = rx ^ ry)
                5'b01011: x.w = m16_rt(5'd0, ry, rx, 5'd0, 6'h23);             // NEG  rx = 0 - ry
                5'b01100: x.w = m16_rt(rx, ry, rx, 5'd0, 6'h24);               // AND  rx, ry
                5'b01101: x.w = m16_rt(rx, ry, rx, 5'd0, 6'h25);               // OR
                5'b01110: x.w = m16_rt(rx, ry, rx, 5'd0, 6'h26);               // XOR
                5'b01111: x.w = m16_rt(ry, 5'd0, rx, 5'd0, 6'h27);             // NOT  rx = ~ry
                5'b10000: x.w = m16_rt(5'd0, 5'd0, rx, 5'd0, 6'h10);           // MFHI
                5'b10010: x.w = m16_rt(5'd0, 5'd0, rx, 5'd0, 6'h12);           // MFLO
                5'b10001: case (h[7:5])                                        // CNVT
                    3'b000:  x.w = m16_it(6'h0C, rx, rx, 16'h00FF);            // ZEB
                    3'b001:  x.w = m16_it(6'h0C, rx, rx, 16'hFFFF);            // ZEH
                    3'b100:  x.w = {6'h1F, 5'd0, rx, rx, 5'b10000, 6'h20};     // SEB
                    3'b101:  x.w = {6'h1F, 5'd0, rx, rx, 5'b11000, 6'h20};     // SEH
                    default: x.ri = 1'b1;
                endcase
                5'b11000: x.w = m16_rt(rx, ry, 5'd0, 5'd0, 6'h18);             // MULT
                5'b11001: x.w = m16_rt(rx, ry, 5'd0, 5'd0, 6'h19);             // MULTU
                5'b11010: x.w = m16_rt(rx, ry, 5'd0, 5'd0, 6'h1A);             // DIV
                5'b11011: x.w = m16_rt(rx, ry, 5'd0, 5'd0, 6'h1B);             // DIVU
                default:  x.ri = 1'b1;
            endcase
            default: x.ri = 1'b1;           // the MIPS64 opcodes
        endcase
        return x;
    endfunction

    // Fetch tags: the address and mode of the word instruction_memory delivers, sampled
    // like if_fault_q so they travel with it
    reg [A-1:0] if_fpc_q;
    reg         if_isa_q;
    always @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n) begin
            if_fpc_q <= {A{1'b0}};
            if_isa_q <= 1'b0;
        end else if (!im_stall) begin
            if_fpc_q <= if_program_counter;
            if_isa_q <= r_isa16;
        end
    reg          m16_pend;              // the first half of a 32-bit MIPS16e instruction is held
    reg  [15:0]  m16_ph;
    reg  [A-1:0] m16_ppc;
    wire         m16_in    = M16 && if_isa_q && if_instruction_valid;
    wire [15:0]  m16_h     = (if_fpc_q[1] ^ BIG_ENDIAN) ? if_instruction_raw[31:16] : if_instruction_raw[15:0];
    wire         m16_pair  = m16_pend && (if_fpc_q == m16_ppc + 32'd2) && !if_fetch_fault;
    wire         m16_first = !m16_pair && !if_fetch_fault
                             && ((m16_h[15:11] == 5'b11110) || (m16_h[15:11] == 5'b00011));
    // A 16-bit ADDIUPC/LWPC in a delay slot takes the jump's address as its base. A jump
    // redirects only once its delay slot is in ID, so the flag is always that of the
    // instruction just before; after an exception the handler's MIPS32 code clears it.
    reg          m16_dsj;               // the last instruction delivered has a delay slot
    reg  [A-1:0] m16_jpc;               // ... and this address
    reg          m16_sq_busy;           // SAVE/RESTORE: micro-ops after the first are being sent
    m16x_t       m16x_c;
    assign       m16x_c    = m16_expand(m16_pair ? m16_ph : m16_h, m16_h, m16_pair,
                                        m16_pair ? m16_ppc : if_fpc_q, m16_dsj ? m16_jpc : if_fpc_q);
    wire [A-1:0] m16_ipc   = m16_pair ? m16_ppc : if_fpc_q;
    always @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n) begin
            m16_pend <= 1'b0;
            m16_ph   <= 16'd0;
            m16_ppc  <= {A{1'b0}};
        end else if (fe_flush) begin
            m16_pend <= 1'b0;
        end else if (!rd_stall && if_instruction_valid) begin
            m16_pend <= m16_in && m16_first;
            m16_ph   <= m16_h;
            m16_ppc  <= if_fpc_q;
        end
    always @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n) begin
            m16_dsj <= 1'b0;
            m16_jpc <= {A{1'b0}};
        end else if (!rd_stall && if_dec_valid) begin     // every instruction delivered rewrites it
            m16_dsj <= m16_in && !if_fetch_fault && m16x_c.dslot && !m16_sq_busy;
            m16_jpc <= m16_ipc;
        end
    // SAVE/RESTORE sequencer. The expander sends micro-op 0 as the instruction arrives and
    // holds instruction_memory (m16_sq_hold, as a stall would) while it sends the rest, one
    // each time ID takes one. Every micro-op carries the SAVE/RESTORE's address, so an
    // exception on any of them gives EPC = the instruction, which then runs again from
    // micro-op 0; the ones after micro-op 0 are marked (rd_s_cont) so a single step does
    // not stop inside. A redirect means the instruction is on a wrong path: the sequence
    // stops and the micro-op ID takes in that cycle is squashed like any wrong-path word.
    // In a delay slot SAVE/RESTORE is a Reserved Instruction.
    reg  [4:0]   m16_sq_k;
    m16svp_t     m16_sq_p;
    reg  [A-1:0] m16_sq_ipc;
    wire         m16_sq_new  = m16_in && !if_fetch_fault && !m16_first && !m16_sq_busy
                               && m16x_c.svrs && !m16x_c.ri && !m16_dsj;
    wire         m16_sq_on   = M16 && (m16_sq_busy || m16_sq_new);
    wire [4:0]   m16_sq_kc   = m16_sq_busy ? m16_sq_k : 5'd0;
    wire [32:0]  m16_sq_op   = m16_svrs_op(m16_sq_busy ? m16_sq_p : m16x_c.svp, m16_sq_kc);
    wire         m16_sq_last = m16_sq_op[0];
    assign       m16_sq_hold = m16_sq_on && !m16_sq_last && !pc_redirect_fire && !fe_flush;
    always @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n) begin
            m16_sq_busy <= 1'b0;
            m16_sq_k    <= 5'd0;
            m16_sq_p    <= '0;
            m16_sq_ipc  <= {A{1'b0}};
        end else if (fe_flush || pc_redirect_fire) begin
            m16_sq_busy <= 1'b0;
        end else if (!rd_stall && m16_sq_on && if_instruction_valid) begin   // ID took micro-op k
            m16_sq_busy <= !m16_sq_last;
            m16_sq_k    <= m16_sq_kc + 5'd1;
            if (!m16_sq_busy) begin
                m16_sq_p   <= m16x_c.svp;
                m16_sq_ipc <= m16_ipc;
            end
        end
    // MIPS32 JALX (with MIPS16e): JAL to the target, entering MIPS16e mode
    wire         m32_jalx  = M16 && !if_isa_q && (if_instruction_raw[31:26] == 6'h1D);
    // What the decoder sees, and what travels beside it
    wire         m16_ri_c     = m16x_c.ri || (m16x_c.svrs && m16_dsj);   // SAVE/RESTORE in a delay slot
    wire         m16_x_ok     = m16_in && !if_fetch_fault && !m16_sq_on; // the expander's sidebands apply
    wire [D-1:0] if_dec_word  = m16_sq_on ? m16_sq_op[32:1]
                              : m16_in ? ((m16_first || if_fetch_fault || m16_ri_c) ? {D{1'b0}} : m16x_c.w)
                              : m32_jalx ? {6'h03, if_instruction_raw[25:0]}
                              : if_instruction_nullified;
    assign       if_dec_valid = if_instruction_valid && !(m16_in && m16_first);
    wire         if_s_is16    = m16_in;
    wire         if_s_ri      = m16_x_ok && m16_ri_c;
    wire         if_s_compact = m16_x_ok && m16x_c.compact;
    wire         if_s_tgt_v   = m16_in ? (m16_x_ok && m16x_c.tgt_v) : m32_jalx;
    wire [A-1:0] if_s_tgt     = m16_in ? m16x_c.tgt
                              : {if_fpc_q[A-1:28] + 4'(if_fpc_q[27:2] == 26'h3FFFFFF), if_instruction_raw[25:0], 2'b01};
    wire         if_s_link_v  = m16_x_ok && m16x_c.link_v;
    wire [A-1:0] if_s_link    = m16x_c.link;
    wire [A-1:0] if_s_ipc     = m16_sq_busy ? m16_sq_ipc : m16_ipc;
    wire         if_s_opa_v   = m16_x_ok && m16x_c.opa_v;
    wire         if_s_cont    = m16_sq_busy;                     // a SAVE/RESTORE micro-op after the first
    wire [A-1:0] if_s_opa     = m16x_c.opa;
    // ID and RD copies, with the decoder's and the register file's stall and flush
    reg          id_s_is16, id_s_ri, id_s_compact, id_s_tgt_v, id_s_link_v, id_s_opa_v, id_s_cont;
    reg  [A-1:0] id_s_tgt, id_s_link, id_s_ipc, id_s_opa;
    reg          rd_s_compact, rd_s_tgt_v, rd_s_link_v;   // rd_s_is16, _ri, _cont and _ipc: declared above
    reg  [A-1:0] rd_s_tgt, rd_s_link;
    always @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n)
            {id_s_is16, id_s_ri, id_s_compact, id_s_tgt_v, id_s_link_v, id_s_opa_v, id_s_cont, id_s_tgt, id_s_link, id_s_ipc, id_s_opa} <= '0;
        else if (fe_flush)
            {id_s_is16, id_s_ri, id_s_compact, id_s_tgt_v, id_s_link_v, id_s_opa_v, id_s_cont} <= '0;
        else if (!rd_stall)
            {id_s_is16, id_s_ri, id_s_compact, id_s_tgt_v, id_s_link_v, id_s_opa_v, id_s_cont, id_s_tgt, id_s_link, id_s_ipc, id_s_opa}
                <= {if_s_is16 && if_dec_valid, if_s_ri && if_dec_valid, if_s_compact && if_dec_valid,
                    if_s_tgt_v && if_dec_valid, if_s_link_v && if_dec_valid, if_s_opa_v && if_dec_valid,
                    if_s_cont && if_dec_valid, if_s_tgt, if_s_link, if_s_ipc, if_s_opa};
    always @(posedge i_clk)
        if (!i_rst_n || ex_flush || rd_kill)
            {rd_s_is16, rd_s_ri, rd_s_compact, rd_s_tgt_v, rd_s_link_v, rd_s_opa_v, rd_s_cont} <= '0;
        else if (!rd_side_stall)
            {rd_s_is16, rd_s_ri, rd_s_compact, rd_s_tgt_v, rd_s_link_v, rd_s_opa_v, rd_s_cont, rd_s_tgt, rd_s_link, rd_s_ipc, rd_s_opa}
                <= {id_s_is16, id_s_ri, id_s_compact, id_s_tgt_v, id_s_link_v, id_s_opa_v, id_s_cont, id_s_tgt, id_s_link, id_s_ipc, id_s_opa};
    // ISA mode of the fetch PC
    always @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n)                r_isa16 <= 1'b0;
        else if (exception_taken)    r_isa16 <= M16 && exception_vector[0];
        else if (pc_redirect_fire)   r_isa16 <= M16 && pc_redirect_target[0];

    always @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            id_ifault        <= 1'b0;
            id_ifault_refill <= 1'b0;
            id_ifault_adel   <= 1'b0;
            id_imulti        <= 1'b0;
            id_ibe           <= 1'b0;
            rd_ibe           <= 1'b0;
            rd_ifault        <= 1'b0;
            rd_ifault_refill <= 1'b0;
            rd_ifault_adel   <= 1'b0;
            rd_imulti        <= 1'b0;
        end else begin
            if (fe_flush) begin
                id_ifault        <= 1'b0;
                id_ifault_refill <= 1'b0;
                id_ifault_adel   <= 1'b0;
                id_imulti        <= 1'b0;
                id_ibe           <= 1'b0;
            end else if (!rd_stall) begin
                id_ifault        <= if_fetch_fault;
                id_ifault_refill <= if_fetch_fault && if_fault_refill_q;
                id_ifault_adel   <= if_fetch_fault && if_fault_adel_q;
                id_imulti        <= if_instruction_valid && if_multi_q;
                id_ibe           <= R3000A && if_instruction_valid && if_instruction_error && !if_fault_q;
            end
            if (rd_flush) begin
                rd_ifault        <= 1'b0;
                rd_ifault_refill <= 1'b0;
                rd_ifault_adel   <= 1'b0;
                rd_imulti        <= 1'b0;
                rd_ibe           <= 1'b0;
            end else if (!rd_stall) begin
                rd_ifault        <= id_ifault;
                rd_ifault_refill <= id_ifault_refill;
                rd_ifault_adel   <= id_ifault_adel;
                rd_imulti        <= id_imulti;
                rd_ibe           <= id_ibe;
            end
        end
    end

    assign tlb_re    = ex_cp0_en && (ex_cp0_tlbop == TLBOP_R);
    assign tlb_probe = ex_cp0_en && (ex_cp0_tlbop == TLBOP_P);

    assign wb_from_cp0 = ex_cp0_mfc || ex_rdhwr;
    assign wb_from_cp1 = ex_cp1_mfc | ex_cp1_ctrl_mfc;
    wire wb_from_lui = ex_lui;
    // MFC2/CFC2 write once CP2 is not busy (the read data is valid then)
    wire wb_from_cop2 = ex_cop2_mf && !cop2_hold;

    // ── Memory interface connections ────────────────────────────────────────────────────
    assign memory_op_code    = ex_mem_op_code;
    assign memory_op_class   = ex_mem_op_class;
    assign memory_address    = ex_mem_address;    // virtual — fed to u_dmmu
    assign memory_write_data = (ex_cp1_swc1 && ex_mem_write) ? cp1_rdata
                             : (ex_cop2_swc2 && ex_mem_write) ? i_cop2_rdat : ex_mem_write_data;
    assign memory_reg_data   = sl_ex_merge ? sl_data : ex_mem_reg_data;   // LOAD_SLOT: the value arriving
    // A load or store whose translation fails (a TLB fault, or a kernel address in user
    // mode) raises its exception in EX and must not reach the bus: before BUG-055 it went
    // out to physical 0 (the DMMU's paddr for a failed translation).
    // An LWC2 or SWC2 starts its access only once CP2 is not busy.
    // ── COP0 breakpoints (R3000A mode; psx-spx "COP0 - Debug Registers") ─────────────────
    // DCIC.DE, a kind enable (PCE; DAE with DR or DW) and KD or UD (by bit 31 of the
    // address, not by SR.KUc) arm a compare: ((address ^ BPC) & BPCM) == 0 for the
    // instruction in EX, ((address ^ BDA) & BDAM) == 0 for its load or store; a zero mask
    // never matches. A match sets DCIC status bits; with DCIC.TR it also takes a Break
    // exception to the debug vector before the instruction acts: it makes no access
    // (memory_read/memory_write), and the rest is gated by exception_req as for any
    // exception. The compare uses the registers as they are while the instruction is in
    // EX, so an MTC0 to them acts from the next instruction on. An execution match beats
    // everything but an interrupt and a faulting fetch (which still sets the status); an
    // address error beats a data trap (the status is still set). The trace break (DCIC.TE,
    // psx-spx: "break on branch/jump/call/etc."; no source gives its timing, so this is a
    // stated choice): once the delay slot of a taken branch or jump leaves EX, the next
    // instruction to reach EX (the target) is a trace event. With DE, TE and KD or UD (by
    // bit 31 of the target) it sets DCIC.T and DB, and with TR it takes Break at the debug
    // vector before the target acts: EPC = the target, BD clear. Like an execution trap it
    // ranks below an interrupt (which drops the event) and a faulting fetch (which still
    // sets the status). Any exception drops a pending event, so a delay slot that faults
    // makes none. The jump redirection bits (12-13) do nothing.
    function automatic logic dbg_armed(input logic [31:0] dcic, input logic [31:0] addr,
                                       input logic [31:0] kind);
        logic [31:0] m;
        m = 32'h0080_0000 | kind | (addr[31] ? 32'h2000_0000 : 32'h4000_0000);
        return (dcic & m) == m;
    endfunction
    wire ex_dbg_pc_match = R3000A && ex_valid && (dbg_bpcm != {D{1'b0}})
                         && (((ex_pc ^ dbg_bpc) & dbg_bpcm) == {D{1'b0}})
                         && dbg_armed(dbg_dcic, ex_pc, 32'h0100_0000);
    wire ex_dbg_exec_trap = ex_dbg_pc_match && dbg_dcic[31] && !ex_ifault;
    reg  r3k_trace_pend;                // the instruction in EX follows a taken branch's slot
    always @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n)                       r3k_trace_pend <= 1'b0;
        else if (exception_taken)           r3k_trace_pend <= 1'b0;
        else if (ex_valid && !ex_hold && !exception_req)
                                            r3k_trace_pend <= ex_bt && ex_in_delay_slot;
    wire ex_dbg_trace_hit  = R3000A && ex_valid && r3k_trace_pend
                           && dbg_armed(dbg_dcic, ex_pc, 32'h1000_0000);
    wire ex_dbg_trace_trap = ex_dbg_trace_hit && dbg_dcic[31] && !ex_ifault;
    wire ex_dbg_d_match  = R3000A && !ex_dbg_exec_trap && !ex_dbg_trace_trap
                         && (dbg_bdam != {D{1'b0}})
                         && (((memory_address ^ dbg_bda) & dbg_bdam) == {D{1'b0}})
                         && ((ex_mem_read  && dbg_armed(dbg_dcic, memory_address, 32'h0600_0000))
                          || (ex_mem_write && dbg_armed(dbg_dcic, memory_address, 32'h0A00_0000)));
    // A misaligned load or store, from the op code rather than from data_memory's
    // alignment check, which needs memory_read/memory_write and so says nothing when the
    // access does not go out (a TLB miss, a data breakpoint). The data trap and the TLB
    // exceptions wait on it: an address error outranks both (MIPS32 PRA table 6.1; the
    // R3081 manual's table 6.7). The op codes are data_memory's alignment list.
    wire ex_misalign = APIPE ? ((ex_mem_op_class[0] && memory_address[0])
                                || (ex_mem_op_class[1] && (memory_address[1:0] != 2'b00)))
                     : (((ex_mem_op_code == LH_OP) || (ex_mem_op_code == LHU_OP)
                         || (ex_mem_op_code == SH_OP)) && memory_address[0])
                     || (((ex_mem_op_code == LW_OP) || (ex_mem_op_code == SW_OP)
                          || (ex_mem_op_code == LL_OP) || (ex_mem_op_code == SC_OP)
                          || (ex_mem_op_code == LWC1) || (ex_mem_op_code == SWC1)
                          || (ex_mem_op_code == LWC2) || (ex_mem_op_code == SWC2))
                         && (memory_address[1:0] != 2'b00));
    wire ex_dbg_data_trap = ex_dbg_d_match && dbg_dcic[31] && !ex_misalign && !d_addr_error;
    wire ex_dbg_trap      = ex_dbg_exec_trap || ex_dbg_trace_trap || ex_dbg_data_trap;
    // TAR: the target of the last taken branch. Its delay slot is in EX before another
    // branch can redirect (the next one waits in RD for EX to move), so it is the right
    // value while the slot is there.
    always @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n)              r3k_tar <= {A{1'b0}};
        else if (pc_redirect_fire) r3k_tar <= pc_redirect_target;

    // R3000A mode: with SR.IsC set a store (other than to kseg2) goes to the cache only. It
    // reaches no bus here; o_isc_store tells the cache outside the core when it commits.
    // With R3K_CACHES it goes out as any store does, and so does a load, whatever the
    // address: r3000_caches sees o_cache_isolate and keeps the access.
    wire ex_isc_store        = R3000A && cp0_status_isc && ex_mem_write && (memory_address[31:30] != 2'b11);
    // drseg (FEAT-086): in debug mode with Debug.LSNM = 0 a load or store to
    // 0xFF30_0000-0xFF3F_FFFF reaches the DCR and breakpoint registers in mips32_1_ejtag,
    // not the TLB or the bus. Word accesses only (others are undefined in EJTAG 2.6).
    wire ex_drseg            = EJ && cp0_debug_dm && !cp0_debug_lsnm && (ex_mem_read || ex_mem_write)
                               && (memory_address[31:20] == 12'hFF3);
    // What stops an access is listed here on its own, not taken from exc_watch, exc_dib and
    // exc_ddb: those wait for the exceptions that outrank them, and an interrupt, NMI, soft
    // reset, deferred Watch or Machine Check never meets a load or store (a_access_no_async).
    // Named here they would only lengthen the path to the bus.
    wire ex_access_stop;            // assigned with the exceptions below
    assign memory_read       = ex_mem_read  && d_paddr_valid && !cop2_hold && !ex_access_stop && !ex_drseg;
    assign memory_write      = ex_mem_write && d_paddr_valid && !cop2_hold && !fpr_hold && !(ex_isc_store && !R3K_CACHES)
                               && !ex_access_stop && !ex_drseg;
    // With ADDRESS_PIPE the opcode is decoded in RD (ex_mem_op_class): whether EX holds an SC
    // picks the value forwarded to RD, with the ALU or the branch behind it.
    wire ex_mem_sc = ex_mem_write && (APIPE ? ex_mem_op_class[2] : (ex_mem_op_code == SC_OP));
    // ── Registered data translation (ADDRESS_PIPE) ───────────────────────────────────────
    // Without it one clock holds the data TLB, the bus address, SC's link compare, the stall
    // and the result forwarded to RD's operands. With it a load or store is held in EX
    // (xl_hold) while the DMMU's answer goes into registers (g_mmu below), and only then
    // makes its access or takes its TLB or kernel-address exception. EX's address and the CP0
    // state do not change while it waits: an MTC0 or TLBWI ahead of it has left EX. An SC
    // waits one clock more, for data_memory to register whether its address is the linked one;
    // the link's valid bit is still read as the SC goes out. The exceptions that need no
    // translation (a misaligned address, Watch, a breakpoint) outrank the ones that do and are
    // taken in the first clock. drseg accesses are not translated and do not wait.
    reg    r_xl_v;                      // The registers hold the translation for EX's load or store
    reg    r_xl_sc;                     // ...and data_memory's link compare is for its address
    wire   xl_done = r_xl_v && (r_xl_sc || !ex_mem_sc);
    assign xl_hold = APIPE && (ex_mem_read || ex_mem_write) && !ex_drseg && !xl_done;
    always @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n) begin
            r_xl_v  <= 1'b0;
            r_xl_sc <= 1'b0;
        end else if (!APIPE || ex_flush || !ex_hold) begin
            r_xl_v  <= 1'b0;
            r_xl_sc <= 1'b0;
        end else begin
            r_xl_v  <= ex_mem_read || ex_mem_write;
            r_xl_sc <= r_xl_v;
        end
    assign memory_stall = dm_stall || xl_hold;
    // LLAddr (FEAT-051 step 5): the physical address of the most recent LL, taken as it
    // completes (whether or not it set the link). ERET clears the link (MIPS32 Vol. II
    // ERET: LLbit <- 0), through data_memory's ll_invalidate, so an SC after a return
    // from an exception fails; the R3000A mode has neither LL nor this ERET.
    // CP0 gets the value as of the next edge, so an MFC0 LLAddr right behind the LL (whose
    // pipelined CP0 read samples on the edge the LL completes) reads the new address.
    wire         ll_done    = memory_read && (ex_mem_op_code == LL_OP) && !memory_stall && !exception_req;
    wire [A-1:0] ll_paddr_n = ll_done ? memory_phys_address : r_ll_paddr;
    always @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n)
            r_ll_paddr <= {A{1'b0}};
        else
            r_ll_paddr <= ll_paddr_n;

    // ── WriteBack: MemToReg mux ─────────────────────────────────────────────────────────
    // Loads: write memory_read_data to the destination register (rt).
    // All other instructions: write the ALU result directly.
    // RDPGPR / WRPGPR write rd. RDPGPR's data is rt of set PSS (with one set, the rt read as
    // it left RD, held in ex_cp0_wdata); WRPGPR's is rt of the current set.
    wire wb_from_pgpr = ex_rdpgpr || ex_wrpgpr;
    wire [D-1:0] wb_pgpr_dat = (ex_rdpgpr && (SRS_N > 1)) ? srs_rdata : ex_cp0_wdata;
    assign wb_c_adr = wb_from_pgpr ? ex_pgpr_rd :
                      (wb_from_cp0 || wb_from_cp1 || wb_from_cop2) ? ex_cp_gpr_adr :
                      (wb_from_lui ? ex_lui_adr :
                      ((ex_mem_read || ex_mem_sc || ex_mul_c) ? ex_mem_c_adr : ex_c_adr));
    wire [D-1:0] cp1_wb_dat = ex_cp1_ctrl_mfc ? cp1_ctrl_rdata : cp1_rdata;
    // RDHWR (FEAT-051 step 5): CPUNum = CORE_ID, SYNCI_Step = the smaller line of the caches
    // built (0 with none), CC = Count (read through CP0), CCRes = 1 (Count counts every clock)
    localparam int ILINE_B = (ICACHE_CFG[5:3] != 3'd0) ? (2 << ICACHE_CFG[5:3]) : 0;
    localparam int DLINE_B = (DCACHE_CFG[5:3] != 3'd0) ? (2 << DCACHE_CFG[5:3]) : 0;
    // An int, cast where it is used: XST 14.7 (the ML505 build) rejects the function sv2v
    // makes for a D-wide cast inside a parameter expression
    localparam int HWR_SYNCI_STEP = (ILINE_B == 0) ? DLINE_B : (DLINE_B == 0) ? ILINE_B
                                    : ((ILINE_B < DLINE_B) ? ILINE_B : DLINE_B);
    wire [D-1:0] wb_hwr_dat = (ex_hwr_sel == 2'd0) ? D'(10'(CORE_ID)) :
                              (ex_hwr_sel == 2'd1) ? D'(HWR_SYNCI_STEP) :
                              (ex_hwr_sel == 2'd2) ? cp0_rdata : D'(1);
    assign wb_c_dat = wb_from_pgpr ? wb_pgpr_dat :
                      wb_from_cp0 ? (ex_rdhwr ? wb_hwr_dat : cp0_rdata) :
                      (wb_from_cp1 ? cp1_wb_dat :
                      (wb_from_cop2 ? i_cop2_rdat :
                      (wb_from_lui ? ex_lui_dat :
                      (ex_mem_read ? (ex_drseg ? ej_dr_rdata : memory_read_data) :
                      (ex_mem_sc ? {{(D-1){1'b0}}, ~memory_sc_fail} :
                      (ex_mul_c ? w_mul_result[D-1:0] : ex_c_dat))))));
    // The exception/ERET path squashes the EX-stage instruction.  ex_flush will clear
    // the pipeline regs on the NEXT edge, but this cycle's writeback decision is made
    // combinationally from the values they still hold — so we explicitly gate them
    // here to prevent (e.g.) an AdEL on a load from latching garbage into the GPR.
    // A load writes only as it leaves EX: while it waits on the bus memory_read_data is
    // not its value, and an EJTAG load value break (FEAT-086) taken as the read returns
    // must leave the register as it was. An SC waiting for its translation may still fault, so
    // it writes nothing yet either.
    wire   wb_c_load = ex_mem_read && !ex_cp1_lwc1 && !ex_cop2_lwc2;
    wire   wb_c_rest = wb_from_pgpr | wb_from_cp0 | wb_from_cp1 | wb_from_cop2 | wb_from_lui | ex_c_val
                       | (ex_mul_c && w_mul_done);             // MUL (MULTIPLY_PIPE)
    wire   wb_c_any  = wb_c_rest | (wb_c_load && !ex_hold) | (ex_mem_sc && !xl_hold);
    // With ADDRESS_PIPE forwarding does not wait for the hold: RD moves only when EX does, so
    // until then its operands do not matter, and the hold is known late (the Watch and
    // breakpoint compares gate the access, and the access makes the stall).
    wire   wb_c_fwd  = APIPE ? (wb_c_rest | wb_c_load | ex_mem_sc) : wb_c_any;
    assign wb_c_val = wb_c_any && !exception_taken && !fpr_hold;   // (an MFC1 waiting has the old value)
    // data_memory always returns sign/zero-extended, LSB-justified data:
    //   LB/LBU  → {{24{sign/0}}, byte}  in [7:0]  regardless of byte address
    //   LH/LHU  → {{16{sign/0}}, half}  in [15:0] regardless of halfword address
    //   LW/others → full 32-bit word
    // Writing all four bytes of that extended value is always correct for MIPS32
    // register writeback.  Address-based lane selection would write the wrong
    // lane for non-zero byte offsets.
    assign wb_c_sel = 4'hF;
    // Hi and Lo are squashed the same way: an interrupt taken on MADD or MSUB in EX runs it
    // again after ERET, so writing its result now would accumulate twice (BUG-035).
    // The ALU never writes Hi/Lo while a divide holds EX (its outputs are stale then),
    // so the divider's write does not collide with one. Nor does alu_multiply's (MULTIPLY_PIPE):
    // the ALU writes nothing for a multiply then.
    // Shadow sets: a write goes to the current set, or to PSS for WRPGPR (one set in R3000A mode)
    assign rf_c_set = (ex_wrpgpr && (SRS_N > 1)) ? srs_pss : srs_css;
`ifndef SYNTHESIS
    initial if ((POSTED_STORES != 0) && !R3000A)
        $fatal(1, "mips32_1: POSTED_STORES needs R3000A = 1 (SYNC, SYNCI, CACHE, LL, SC, ERET and WAIT do not wait for posted stores)");
    initial if (FPA_R2010 && (!R3000A || !FPU_ENABLE))
        $fatal(1, "mips32_1: FPA_R2010 needs R3000A = 1 and FPU_ENABLE = 1");
    initial if (R3K_CACHES && (!R3000A || !LINE_PORT || !WRITE_STROBES || (POSTED_STORES != 0)))
        $fatal(1, "mips32_1: R3K_CACHES needs R3000A = 1, LINE_PORT = 1, WRITE_STROBES = 1 and POSTED_STORES = 0");
    initial if (!((SHADOW_SETS == 1) || (SHADOW_SETS == 2) || (SHADOW_SETS == 4)))
        $fatal(1, "mips32_1: SHADOW_SETS must be 1, 2 or 4 (it is %0d)", SHADOW_SETS);
`endif

    // ── Register-file write port and the R3000A load delay slot ─────────────────────────
    // Default build: the WB mux above, unchanged (rf_c_* = wb_c_*).
    //
    // R3000A mode: a load-class result (a load, MFC0, MFC1, CFC1, MFC2 or CFC2) is not visible to the
    // next instruction, its delay slot, which reads the old value; the instruction after
    // that sees it. It is written once, as the instruction leaves EX:
    //   * The delay slot is in RD then (the usual case): the result is written at once.
    //     RD's operands were read before, and rf_c_ld keeps it out of RD's forwarding.
    //   * RD is empty (a bubble): the result waits in r3k_pend_* and is written as the
    //     next instruction (the delay slot) leaves RD. EX holds a bubble on that edge, so
    //     the write port is free; nothing reads r3k_pend_* but an LWL/LWR merge.
    //   * RD holds a load-class instruction to the same register: the result is cancelled, but
    //     only once that instruction completes. Until it leaves EX the result is kept in
    //     r3k_hold_*, and an exception there (a TLB miss on the second half of an LWR/LWL
    //     pair) writes it: the handler returns to that half, which merges with it (BUG-103).
    // A write by the delay slot to the same register comes later and wins, which cancels
    // the load as the R3000A does. An exception lets a waiting result land (an exception
    // in the delay slot does not undo the load). While a load waits on the bus its
    // destination is not written (wb_c_val waits for it to leave EX).
    generate
        if (R3000A) begin : g_r3k_ld
            wire ld_class  = wb_from_cp0 || wb_from_cp1 || wb_from_cop2
                             || (ex_mem_read && !ex_cop2_lwc2 && !ex_cp1_lwc1);
            // A load that goes out as the slot's (LOAD_SLOT) writes later, from the slot
            wire ld_done   = ld_class && !ex_hold && !exception_taken && !sl_launch;
            wire ld_direct = ld_done && rd_instruction_valid;
            wire ld_wait   = ld_done && !rd_instruction_valid;
            // The instruction leaving RD is itself load-class (a load, MFC0, MFC2 or CFC2)
            // writing rt: a load still in its delay slot to that register is cancelled
            // (its value never lands; DuckStation), and LWL/LWR have already merged it.
            wire rd_leaves = rd_instruction_valid && !rd_side_stall && !exception_taken;
            wire rd_ld     = (rd_op == LB_OP) || (rd_op == LH_OP) || (rd_op == LWL_OP)
                          || (rd_op == LW_OP) || (rd_op == LBU_OP) || (rd_op == LHU_OP)
                          || (rd_op == LWR_OP)
                          || (rd_is_cop0 && (rd_cop_rs == 5'b00000))
                          || rd_is_mfc2 || rd_is_cfc2;
            wire [O-1:0] rd_ld_dst = rd_instruction[20:16];
            wire pend_wr   = r3k_pend_v && ((rd_instruction_valid && !rd_side_stall) || exception_taken);
            wire pend_cncl = pend_wr && rd_leaves && rd_ld && (rd_ld_dst == r3k_pend_adr);
            wire drct_cncl = ld_direct && rd_ld && (rd_ld_dst == wb_c_adr);
            wire other_val = wb_c_val && !ld_class && (wb_c_adr != {O{1'b0}});   // a bubble writes $0
            wire pend_land = pend_wr && !pend_cncl;
            reg  [O-1:0] r3k_hold_adr;
            reg  [D-1:0] r3k_hold_dat;
            wire hold_land = r3k_hold_v && exception_taken;
            // The slot's value lands when the port is free: nothing in EX writes a GPR
            // (sl_land_ok), no load-class result completes, and its delay slot is not a load
            // to the same register, which cancels it (as the R3000A does).
            assign sl_land  = sl_land_ok && !ld_done && !sl_cnl;
            assign rf_c_val = sl_land || hold_land || pend_land || (ld_direct && !drct_cncl) || other_val;
            assign rf_c_adr = sl_land ? sl_adr : hold_land ? r3k_hold_adr : pend_land ? r3k_pend_adr : wb_c_adr;
            assign rf_c_dat = sl_land ? sl_dat : hold_land ? r3k_hold_dat : pend_land ? r3k_pend_dat : wb_c_dat;
            assign rf_c_ld  = pend_wr || ld_direct || sl_land || hold_land;
            // Only LUI's and the ALU's results are forwarded: never a load's data, and SC is a
            // Reserved Instruction here, which flushes RD. So no path runs from the TLB, through
            // SC's link compare, into the ALU. (While r3k_pend_v is set EX holds a bubble.)
            assign fw_c_val = (wb_from_lui || ex_c_val) && !ld_class;
            assign fw_c_adr = wb_c_adr;
            assign fw_c_dat = wb_from_lui ? ex_lui_dat : ex_c_dat;
            // Trace: a load-class write is logged when the instruction completes (even one
            // a later load cancels), as the reference model does, so the R records stay in
            // program order; the delayed register-file write itself is not logged.
            assign r3k_trace_val = ld_done || other_val;
            assign r3k_ex_ld = ld_class;
            assign r3k_ld_direct = ld_direct;
            always_ff @(posedge i_clk or negedge i_rst_n) begin : PEND
                if (!i_rst_n) begin
                    r3k_pend_v   <= 1'b0;
                    r3k_pend_adr <= {O{1'b0}};
                    r3k_pend_dat <= {D{1'b0}};
                end else begin
                    if (pend_wr) r3k_pend_v <= 1'b0;
                    if (ld_wait) begin
                        r3k_pend_v   <= 1'b1;
                        r3k_pend_adr <= wb_c_adr;
                        r3k_pend_dat <= wb_c_dat;
                    end
                end
            end : PEND
            // The first instruction to leave EX after the cancelled load is the one that cancels it
            always_ff @(posedge i_clk or negedge i_rst_n) begin : HOLD
                if (!i_rst_n) begin
                    r3k_hold_v   <= 1'b0;
                    r3k_hold_adr <= {O{1'b0}};
                    r3k_hold_dat <= {D{1'b0}};
                end else if (drct_cncl || (pend_cncl && !exception_taken)) begin
                    r3k_hold_v   <= 1'b1;
                    r3k_hold_adr <= drct_cncl ? wb_c_adr : r3k_pend_adr;
                    r3k_hold_dat <= drct_cncl ? wb_c_dat : r3k_pend_dat;
                end else if ((ex_valid && !ex_stall) || exception_taken) begin
                    r3k_hold_v   <= 1'b0;
                end
            end : HOLD
`ifndef SYNTHESIS
            always @(posedge i_clk) if (i_rst_n) begin
                if (pend_land && other_val)
                    $error("mips32_1: R3000A delayed load write collides with a write from EX");
                if (sl_land && (hold_land || pend_land || ld_direct || other_val))
                    $error("mips32_1: the load slot's write collides with another register write");
                if (ld_wait && r3k_pend_v && !pend_wr)
                    $error("mips32_1: R3000A load completed while an earlier one still waits");
            end
`endif
        end else begin : g_no_ld_delay
            assign rf_c_val = wb_c_val;
            assign rf_c_adr = wb_c_adr;
            assign rf_c_dat = wb_c_dat;
            assign rf_c_ld  = 1'b0;
            assign sl_land  = 1'b0;
            assign fw_c_val = wb_c_fwd;
            assign fw_c_adr = wb_c_adr;
            assign fw_c_dat = wb_c_dat;
            assign r3k_ex_ld = 1'b0;
            assign r3k_ld_direct = 1'b0;
            assign r3k_trace_val = wb_c_val;
            always_comb begin
                r3k_hold_v   = 1'b0;
                r3k_pend_v   = 1'b0;
                r3k_pend_adr = {O{1'b0}};
                r3k_pend_dat = {D{1'b0}};
            end
        end
    endgenerate

    // ── The load slot (LOAD_SLOT, R3000A mode) ───────────────────────────────────────────
    // A GPR load (LB, LBU, LH, LHU, LW, LWL, LWR) leaves EX as its address phase is taken
    // (data_memory's o_slot_launch); the pipeline goes on while its data phase runs. Its
    // value lands in the register file later, in program order with what it must follow:
    //   * Its delay slot reads the old value: the value is not written, and RD's operand
    //     reads do not see it, until the delay slot has left RD (sl_ds).
    //   * An instruction after the delay slot that reads the register waits in RD (sl_hold;
    //     EX takes a bubble) until the value arrives; RD's operand reads then take it from
    //     the slot (sl_byp_*), as it arrives and until it is written.
    //   * It is written when the register-file port is free (sl_land). A later write to
    //     the register first cancels it (the later one wins), and so does a load in its
    //     delay slot to the same register (the R3000A's rule, as the reference model).
    //   * An LWL/LWR in its delay slot merges with its value: in RD (rd_merge_dat), or in
    //     EX as it arrives (sl_ex_merge).
    // Interrupts are not taken at a load in EX (ex_async_ok), so a load that goes out
    // always completes; an exception later lets its value land, as on the R3000A. The bus
    // must not answer the slot's read with an error: it cannot be taken at the load any more.
    // One load at a time is in the slot: the next goes out as the slot's only when this one
    // lands in the same cycle, or its delay slot cancels it (sl_ok); otherwise as before.
    wire   sl_rd_moves = rd_instruction_valid_q && !rd_side_stall && !exception_taken;
    wire   sl_ex_wr    = wb_from_pgpr | wb_from_cp0 | wb_from_cp1 | wb_from_cop2 | wb_from_lui
                         | ex_mem_sc | ex_c_val;                 // decoded: no path from the bus
    wire   sl_ds_same  = sl_v && sl_dsx && (wb_c_adr == sl_adr);  // the delay slot (in EX) writes it
    // ...and is load-class (a load, MFC0, MFC2 or CFC2): the slot's load is cancelled. What
    // follows reads the register as it was before both; only an LWL/LWR merge takes its value.
    assign sl_cnl      = sl_ds_same && ((ex_mem_read && !ex_cp1_lwc1 && !ex_cop2_lwc2)
                                        || wb_from_cp0 || wb_from_cp1 || wb_from_cop2);
    wire   sl_acc      = LOAD_SLOT && sl_launch && !exception_taken;
    wire   sl_kill     = sl_v && rf_c_val && !sl_land && (rf_c_adr == sl_adr);
    wire   sl_ex_lwlr  = ex_mem_read && ((ex_mem_op_code == LWL_OP) || (ex_mem_op_code == LWR_OP));
    assign sl_land_ok  = LOAD_SLOT && sl_v && sl_got && !sl_ds && !sl_ex_wr && !r3k_pend_v && !r3k_hold_v;
    assign sl_ok       = LOAD_SLOT && !r3k_pend_v && (!sl_v || sl_land_ok || sl_ds_same);
    // The bypass takes the value only once it is in sl_dat (a register: no path from the bus
    // to RD's operand muxes), so a reader waits in RD until the clock after it arrives, when
    // its operand registers have taken it (sl_seen). An LWL/LWR in the delay slot, still in
    // RD, waits until it has arrived and merges with sl_dat (rd_merge_dat); its opcode comes
    // from the held word, not rd_op, which sl_hold masks.
    wire   rd_q_lwlr   = (rd_instruction_q[31:26] == LWL_OP) || (rd_instruction_q[31:26] == LWR_OP);
    assign sl_hold     = LOAD_SLOT && sl_v && !sl_cnl && rd_instruction_valid_q
                         && ((!sl_seen && !sl_ds && ((rd_a_adr == sl_adr) || (rd_b_adr == sl_adr)))
                          || (!sl_got && sl_ds && rd_q_lwlr && (rd_b_adr == sl_adr)));
    // The delay slot leaving RD may itself be a load-class write to the register: then the
    // instruction entering RD behind it does not see the slot's value either (sl_cnl next).
    // rd_op is not qualified by rd_instruction_valid_q here: sl_rd_moves, which is, gates it.
    wire   sl_rd_cnl   = ((rd_op == LB_OP) || (rd_op == LH_OP) || (rd_op == LWL_OP) || (rd_op == LW_OP)
                          || (rd_op == LBU_OP) || (rd_op == LHU_OP) || (rd_op == LWR_OP)
                          || (rd_is_cop0 && (rd_cop_rs == 5'b00000)) || rd_is_mfc2 || rd_is_cfc2)
                         && (rd_instruction[20:16] == sl_adr);
    assign sl_byp_v    = LOAD_SLOT && sl_v && !sl_cnl && sl_got
                         && (!sl_ds || (sl_rd_moves && !sl_rd_cnl));
    assign sl_byp_dat  = sl_dat;
    assign sl_ex_merge = LOAD_SLOT && sl_v && !sl_got && sl_done && sl_dsx && sl_ex_lwlr
                         && (wb_c_adr == sl_adr);
    assign rd_instruction       = sl_hold ? {D{1'b0}} : rd_instruction_q;
    assign rd_instruction_valid = rd_instruction_valid_q && !sl_hold && !fcc_hold;
    assign rd_c_adr             = sl_hold ? {O{1'b0}} : rd_c_adr_q;
    always_ff @(posedge i_clk or negedge i_rst_n) begin : p_load_slot
        if (!i_rst_n) begin
            sl_v   <= 1'b0;
            sl_got <= 1'b0;
            sl_seen <= 1'b0;
            sl_ds  <= 1'b0;
            sl_dsx <= 1'b0;
            sl_adr <= 5'd0;
            sl_dat <= {D{1'b0}};
        end else if (LOAD_SLOT) begin
            sl_seen <= sl_got;
            if (sl_done && sl_v && !sl_got) begin
                sl_got <= 1'b1;
                sl_dat <= sl_data;
            end
            // Dropped: written, overwritten, or its load-class delay slot completes (that one's
            // own write may be cancelled in turn, by a load in its delay slot)
            if (sl_land || sl_kill || (sl_cnl && !ex_stall && !exception_taken)) sl_v <= 1'b0;
            if (sl_ds && (sl_rd_moves || exception_taken)) sl_ds <= 1'b0;
            if (sl_ds && sl_rd_moves)              sl_dsx <= 1'b1;
            else if (!ex_stall || exception_taken) sl_dsx <= 1'b0;
            if (sl_acc) begin
                sl_v   <= (wb_c_adr != 5'd0);
                sl_got <= 1'b0;
                sl_seen <= 1'b0;
                sl_adr <= wb_c_adr;
                sl_ds  <= !(rd_instruction_valid_q && !rd_side_stall);
                sl_dsx <=   rd_instruction_valid_q && !rd_side_stall;
            end
        end
    end : p_load_slot
`ifndef SYNTHESIS
    initial if (LOAD_SLOT && !R3000A)
        $fatal(1, "mips32_1: LOAD_SLOT needs R3000A = 1");
    always @(posedge i_clk) if (i_rst_n && LOAD_SLOT) begin
        if (sl_launch && (exception_req || w_div_hold || cp1_hold || cop2_hold || wait_hold || sb_hold || w_mul_hold))
            $error("mips32_1: a load went out as the slot's while EX was held or excepted");
        if (sl_launch && sl_v && !sl_land && !sl_ds_same)
            $error("mips32_1: a load went out as the slot's while the slot was busy");
    end
`endif

`ifndef SYNTHESIS
    // Forwarding takes the register file's write, whenever no exception flushes RD (and, with
    // ADDRESS_PIPE, EX is not held)
    wire   dbg_rf_fwd = rf_c_val && !rf_c_ld && (rf_c_adr != {O{1'b0}});
    always @(posedge i_clk) if (i_rst_n && !exception_taken && !(APIPE && ex_hold)) begin
        if ((fw_c_val && (fw_c_adr != {O{1'b0}})) != dbg_rf_fwd)
            $error("mips32_1: RD forwarding and the register-file write disagree");
        else if (dbg_rf_fwd && ((fw_c_adr != rf_c_adr) || (fw_c_dat != rf_c_dat)))
            $error("mips32_1: RD forwards another value than the register file gets");
    end
`endif

    assign wb_h_dat = w_div_hilo_wr ? w_div_remainder
                    : w_mul_hilo_wr ? w_mul_result[2*D-1:D] : ex_h_dat;
    assign wb_h_val = (ex_h_val && !exception_taken) || w_div_hilo_wr || w_mul_hilo_wr;
    assign wb_l_dat = w_div_hilo_wr ? w_div_quotient
                    : w_mul_hilo_wr ? w_mul_result[D-1:0]   : ex_l_dat;
    assign wb_l_val = (ex_l_val && !exception_taken) || w_div_hilo_wr || w_mul_hilo_wr;

    // ── Branch Delay Slot Control ───────────────────────────────────────────────────────
    // Four-state FSM: IDLE -> DELAY -> FLUSH -> IDLE, with WAIT for a late delay slot.
    //   IDLE : wait for a taken branch/jump in RD. When the delay slot is already in ID the
    //          PC is redirected at once; the branch is only evaluated while the pipeline is
    //          not stalled, so a stalled branch redirects when the stall ends.
    //   WAIT : the delay slot has not been fetched yet (a line refill is in progress), so
    //          the branch has left RD. Its target is held until the delay slot reaches ID,
    //          then the PC is redirected exactly as in IDLE.
    //   DELAY: the delay slot is in RD. The instruction behind it, in ID, is on the wrong
    //          path: it is squashed as it leaves ID (rd_kill) once the delay slot moves on.
    //   FLUSH: the next wrong-path instruction, fetched before the redirect, is in ID: it is
    //          squashed too, and FLUSH waits out any stall in EX. The target is in IF by
    //          now and is never flushed.
    // The ALU registers whatever RD holds, so a wrong-path instruction must never reach RD;
    // squashing it at the RD input is the only point early enough.
    wire rd_take_branch_or_jump = ((rd_branch_any && rd_branch_zero) || rd_jump);

    wire ds_ready_c        = id_instruction_valid && !rd_side_stall;
    wire redirect_idle_c   = (delay_slot_state == DS_IDLE) && rd_take_branch_or_jump && ds_ready_c;
    wire redirect_wait_c   = (delay_slot_state == DS_WAIT) && ds_ready_c;
    assign pc_redirect_fire   = (redirect_idle_c || redirect_wait_c) && !exception_taken;
    assign pc_redirect_target = redirect_wait_c ? pending_target : pc_branch_target;
    assign pc_branch_target   = rd_s_tgt_v ? rd_s_tgt : pc_branch_target_pc;
    // JR.HB / JALR.HB (Release 2) clear instruction hazards: the fetch line buffer is keyed
    // by virtual address, so after a change to EntryHi.ASID, Status or the TLB it could
    // still hold words fetched under the old mapping. The jump drops it as it redirects,
    // and the target is fetched afresh (also when the PC already points at it).
    wire redirect_hb_c     = pc_redirect_fire && (redirect_wait_c ? pending_hb : rd_jump_hb);

    // Fetch around a taken branch (FEAT-039): no fetch in the redirect cycle unless the PC
    // is already the target (a branch to the next word after the delay slot), and no line
    // refill while a branch or jump may still redirect: one in ID, or a taken one in RD (or
    // held in WAIT) whose delay slot has not reached ID yet. instruction_memory defers only
    // once the delay slot itself has been fetched. Together they keep a wrong-path refill
    // from evicting the fetch line buffer; early restart's bubbles let the branch reach RD
    // before the PC passes its delay slot, hence the RD/WAIT terms.
    wire fetch_redirect_c = pc_redirect_fire && ((if_program_counter != pc_redirect_target) || redirect_hb_c);
    wire fetch_defer_c    = (id_instruction_valid && (id_branch || id_jump))
                         || ((((delay_slot_state == DS_IDLE) && rd_take_branch_or_jump)
                              || (delay_slot_state == DS_WAIT)) && !pc_redirect_fire);

    // Branches not taken (BUG-055). The delay slot of a branch that is not taken still
    // runs and is still a delay slot: if it faults, EPC is the branch and Cause.BD is set.
    // A branch-likely that is not taken annuls it: it is squashed as it enters RD, as a
    // wrong-path instruction is. The branch leaves RD when nothing stalls EX; its slot
    // enters RD on the same edge if it is in ID, or later (nt_wait) if it is still being
    // fetched. BC1FL/BC1TL are Reserved Instruction here, so no CP1 branch is likely.
    wire rd_likely_c    = !R3000A                                  // MIPS I has no branch-likely
                       && ((rd_op == BEQL) || (rd_op == BNEL) || (rd_op == BLEZL) || (rd_op == BGTZL)
                           || ((rd_op == REGIMM) && rd_instruction[17])
                           || (rd_bc2_ok && rd_instruction[17]));  // BC2FL/BC2TL
    wire rd_not_taken_c = rd_instruction_valid && rd_branch_any && !rd_branch_zero
                       && (delay_slot_state == DS_IDLE) && !rd_side_stall
                       && !rd_s_compact;                          // MIPS16e: no delay slot
    wire nt_slot_in_c   = id_instruction_valid && !rd_side_stall;
    // A MIPS16e compact branch or jump (no delay slot) annuls the instruction after it as
    // its redirect fires, so it never runs.
    reg  pending_compact;
    wire rd_annul       = (rd_not_taken_c && rd_likely_c && nt_slot_in_c)
                       || (nt_wait && nt_annul && nt_slot_in_c)
                       || (M16 && ((redirect_idle_c && rd_s_compact) || (redirect_wait_c && pending_compact)));
    always @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            nt_wait  <= 1'b0;
            nt_annul <= 1'b0;
            nt_slot  <= 1'b0;
        end else if (exception_taken) begin
            nt_wait  <= 1'b0;
            nt_annul <= 1'b0;
            nt_slot  <= 1'b0;
        end else begin
            if (nt_slot && !rd_side_stall) nt_slot <= 1'b0;   // the slot moves on to EX
            if (rd_not_taken_c) begin
                if (nt_slot_in_c) nt_slot <= !rd_likely_c;
                else begin
                    nt_wait  <= 1'b1;
                    nt_annul <= rd_likely_c;
                end
            end
            else if (nt_wait && nt_slot_in_c) begin
                nt_wait <= 1'b0;
                nt_slot <= !nt_annul;
            end
        end
    end

    always @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            delay_slot_state       <= DS_IDLE;
            delay_slot_active      <= 1'b0;
            pending_target         <= {A{1'b0}};
            pending_hb             <= 1'b0;
            pending_compact        <= 1'b0;
        end
        else if (exception_taken) begin
            // Exception/ERET redirect owns control flow; clear branch-delay bookkeeping.
            delay_slot_state       <= DS_IDLE;
            delay_slot_active      <= 1'b0;
        end
        else begin
            case (delay_slot_state)
                DS_IDLE: begin
                    delay_slot_active      <= 1'b0;
                    if (redirect_idle_c) begin
                        delay_slot_state       <= DS_DELAY;
                        delay_slot_active      <= 1'b1;
                    end
                    else if (rd_take_branch_or_jump && !rd_side_stall) begin
                        pending_target         <= pc_branch_target;
                        pending_compact        <= rd_s_compact;
                        pending_hb             <= rd_jump_hb;
                        delay_slot_state       <= DS_WAIT;
                    end
                end

                DS_WAIT: begin
                    if (redirect_wait_c) begin
                        delay_slot_state       <= DS_DELAY;
                        delay_slot_active      <= 1'b1;
                    end
                end

                DS_DELAY: begin
                    delay_slot_active      <= 1'b1;
                    if (!rd_side_stall) begin
                        delay_slot_state       <= DS_FLUSH;
                        delay_slot_active      <= 1'b0;
                    end
                end

                DS_FLUSH: begin
                    delay_slot_active      <= 1'b0;
                    if (!rd_side_stall) delay_slot_state <= DS_IDLE;
                end

                default: begin
                    delay_slot_state       <= DS_IDLE;
                    delay_slot_active      <= 1'b0;
                end
            endcase
        end
    end

    // ── Exception Priority Encoder (EX stage) ──────────────────────────────────────────
    // Implemented sources, highest priority first (MIPS32r2 PRA §6.3 ordering):
    //   INT, MOD, TLBS, TLBL, AdEL, AdES, SYSCALL, BREAK, OV, TRAP, FPE, RI.
    // Remaining exception work is concentrated in source-generation fidelity
    // (for example FPE producers) and CP0 TLBR/TLBP management behavior.
    //
    // Semantics:
    //   • exception_req fires for exactly the cycle the offending instruction is in EX
    //     and no prior exception is being handled in the same cycle (eret has its own
    //     pulse and is mutually exclusive — ERET cannot itself raise these exceptions).
    //   • EPC = ex_pc, or ex_pc - 4 when the offending instruction sits in a branch
    //     delay slot (the spec requires EPC to point at the branch in that case so
    //     ERET re-executes the branch and the delay slot together).
    //   • BadVAddr is captured for address-error exceptions only.
    logic        exc_int;
    logic        exc_nmi;               // NMI taken (FEAT-051 step 4)
    logic        exc_srst;              // soft reset taken (FEAT-051 step 4)
    logic        exc_tlbl;
    logic        exc_tlbs;
    logic        exc_mod;
    logic        exc_adel;
    logic        exc_ades;
    logic        exc_sys;
    logic        exc_bp;
    logic        exc_ov;
    logic        exc_trap;
    logic        exc_fpe;
    logic        exc_ri;
    logic        exc_cpu;
    logic        exc_mcheck;
    logic        exc_ibe, exc_dbe;      // bus errors (R3000A mode)

    // An interrupt needs a precise return address and nothing to undo. A bubble has no PC, and
    // a load or store may already be on the bus, where re-running it would repeat the access.
    // A divide would restart from the beginning, and an FP operation (held in EX like a
    // divide) would write its result twice. Such an interrupt waits for the next instruction
    // that is none of these. A multiply (MULTIPLY_PIPE) does take one: it is short, has written
    // nothing before its last clock, and starts again after ERET.
    // WAIT takes no interrupt itself: it leaves EX once one is pending, and the interrupt is
    // taken at the next instruction (EPC = the instruction after WAIT, MIPS32 Vol. II).
    wire   ex_async_ok = ex_valid && !ex_mem_read && !ex_mem_write
                         && !ex_div && !ex_fp_en && cp1_ready && !ex_wait;
    // R3000A mode: an interrupt does not take a COP2 command but the instruction after it. On
    // the R3000A the command still runs when the interrupt is taken at it, and the software
    // knows: the PS1's BIOS returns past a command it finds at EPC, so one killed here would
    // be lost. Waiting an instruction gives both sides the same: the command runs once.
    wire   r3k_cop2_wait = R3000A && COP2_ENABLE && ex_cop2_cmd;
    // Posted stores, one of which may be clearing an interrupt or setting the cache up: what
    // reads or changes the interrupt state (MFC0, MTC0, RFE) and an isolated store wait in EX
    // until the last data phase has ended, and one clock more for the interrupt line to
    // follow. So no interrupt is enabled before a store that came first has cleared it.
    reg    sb_pending_q;
    always_ff @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n) sb_pending_q <= 1'b0;
        else          sb_pending_q <= o_store_pending;
    assign sb_hold = (POSTED_STORES != 0) && ex_valid
                     && (o_store_pending || sb_pending_q)
                     && (ex_isc_store || ex_cp0_mfc || ex_rfe || (ex_cp0_en && ex_cp0_we));
    assign exc_int  = cp0_interrupt_pending && ex_async_ok && !r3k_cop2_wait && !dbg_pre && ej_dcr_inte;
    // NMI and soft reset (FEAT-051 step 4, MIPS32 PRA Vol III 6.2.2-6.2.3). A rising edge
    // of `nmi` or `soft_reset` leaves a request pending; it is taken where an interrupt
    // would be, whatever Status.IE, EXL, ERL and IM say, and ends WAIT. A soft reset
    // outranks an NMI and drops it. CP0 vectors both to 0xBFC0_0000 with ErrorEPC = the
    // restart PC. The R3000A has neither: the mode ignores both inputs. A line high as
    // reset ends is not an edge.
    reg    r_nmi_q, r_srst_q, r_nmi_pend, r_srst_pend;
    assign exc_srst = !R3000A && r_srst_pend && ex_async_ok;
    // EJTAG debug exceptions (FEAT-051 step 9, EJTAG 2.6). Priority: soft reset, single
    // step (DSS), DINT, then NMI and the interrupt; SDBBP (DBp) is taken at its
    // instruction like BREAK. None is taken in debug mode.
    //   DSS: with Debug.SSt set, once an instruction leaves EX outside debug mode (or an
    //   exception or ERET is taken there), the next instruction that is not a delay slot
    //   takes DSS before it executes: a branch steps together with its delay slot, and a
    //   stepped instruction that raises an exception stops at its handler's first
    //   instruction. DSS is decided as its instruction enters EX, so a load or store it
    //   stops makes no bus access.
    //   DINT: a rising edge of `dint` outside debug mode leaves a request pending; it is
    //   taken where an interrupt would be, whatever Status says, and ends WAIT.
    reg    r_dss_pend, r_dint_q, r_dint_pend;
    logic  exc_dss, exc_dint, exc_dbp, exc_ejtag;
    assign exc_dss   = EJ && cp0_debug_sst && !cp0_debug_dm && r_dss_pend && ex_valid
                       && !ex_in_delay_slot && !ex_m16_cont && !exc_srst;
    // EjtagBrk (FEAT-086 11c) is a debug interrupt too
    assign exc_dint  = EJ && (r_dint_pend || ej_brk) && !cp0_debug_dm && ex_async_ok && !exc_srst && !exc_dss;
    assign dbg_pre   = exc_dss || exc_dint;     // taken before the instruction in EX does anything
    always @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n) begin
            r_dss_pend  <= 1'b0;
            r_dint_q    <= 1'b1;
            r_dint_pend <= 1'b0;
        end else begin
            r_dss_pend  <= EJ && !cp0_debug_dm && !exc_ejtag && cp0_debug_sst
                           && (r_dss_pend || (ex_valid && !ex_hold && !exception_req) || exception_taken);
            r_dint_q    <= dint;
            r_dint_pend <= EJ && !cp0_debug_dm && !exc_dint
                           && (r_dint_pend || (dint && !r_dint_q));
        end
    assign exc_nmi  = !R3000A && r_nmi_pend && !r_srst_pend && ex_async_ok && !dbg_pre && !cp0_debug_dm
                      && ej_dcr_nmie;
    always @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n) begin
            r_nmi_q     <= 1'b1;
            r_srst_q    <= 1'b1;
            r_nmi_pend  <= 1'b0;
            r_srst_pend <= 1'b0;
        end else begin
            r_nmi_q     <= nmi;
            r_srst_q    <= soft_reset;
            r_srst_pend <= (r_srst_pend && !exc_srst) || (soft_reset && !r_srst_q);
            r_nmi_pend  <= (r_nmi_pend && !exc_nmi && !exc_srst) || (nmi && !r_nmi_q);
        end
    // Watch (FEAT-051 step 5, MIPS32 PRA WatchLo/WatchHi; one pair). An address matches
    // when bits 31:3 equal WatchLo.VAddr outside the bits WatchHi.Mask ignores (11:3), and
    // WatchHi.G is set or its ASID is EntryHi's. WatchLo.I compares the fetch (ex_pc), R a
    // load's and W a store's virtual address. Priority (PRA table 6.1): the fetch match is
    // below only the asynchronous ones (interrupt, NMI, soft reset, the deferred Watch) and
    // above a faulting fetch; the data match is below the instruction-validity exceptions
    // (CpU, Machine Check) and above the data address errors and TLB exceptions. A taken
    // Watch makes no access. With EXL or ERL set the match takes nothing: it sets Cause.WP,
    // and the Watch is taken as an interrupt would be once EXL and ERL are both clear,
    // until software clears WP. A match sets WatchHi's status bit whenever it is taken or
    // deferred; software clears them by writing 1.
    function automatic logic watch_addr_hit(input logic [31:0] lo, input logic [31:0] hi,
                                            input logic [31:0] va);
        return (((va[31:3] ^ lo[31:3]) & ~{20'd0, hi[11:3]}) == 29'd0)
               && (hi[30] || (hi[23:16] == tlb_asid));
    endfunction
    wire ex_watch_i_m  = !R3000A && ex_valid && !cp0_debug_dm && !dbg_pre && cp0_watchlo[2]
                       && watch_addr_hit(cp0_watchlo, cp0_watchhi, ex_pc);
    wire ex_watch_d_m  = !R3000A && ex_valid && !cp0_debug_dm && !dbg_pre
                       && ((ex_mem_read && cp0_watchlo[1]) || (ex_mem_write && cp0_watchlo[0]))
                       && watch_addr_hit(cp0_watchlo, cp0_watchhi, memory_address);
    wire exc_async     = exc_int || exc_nmi || exc_srst;
    assign exc_wdef    = !R3000A && cp0_watch_deferred && ex_async_ok && !exc_async && !dbg_pre;
    // Debug instruction break (FEAT-086): below the asynchronous exceptions and the
    // deferred Watch, above the fetch Watch and a faulting fetch (MIPS32 PRA table 6.1).
    // Its instruction does nothing.
    assign exc_dib     = EJ && ej_ib_brk && !exc_async && !exc_wdef && !dbg_pre;
    wire ex_watch_i    = ex_watch_i_m && !exc_async && !exc_wdef && !exc_dib;
    // Debug data break (FEAT-086), precise: below the execution exceptions (for a load or
    // store, CpU) and the fetch-side ones, above the data Watch, the address errors and
    // the TLB exceptions (the 4K manual's table 4-1). A store, or a load whose breakpoint
    // compares no value, is stopped before its bus access. A load that compares a value
    // reads first and takes DDBL in data_memory's holdoff cycle, the last before it would
    // write its register, where no other exception can arise.
    assign exc_ddb     = EJ && ej_db_brk && !exc_async && !exc_wdef && !dbg_pre && !exc_dib
                         && !(ex_watch_i && !cp0_exl_or_erl) && !ex_ifault && !exc_cpu;
    wire ex_watch_d    = ex_watch_d_m && !ex_watch_i && !exc_async && !exc_wdef && !exc_dib && !exc_ddb
                       && !exc_cpu && !exc_mcheck;
    assign exc_watch   = ((ex_watch_i || ex_watch_d) && !cp0_exl_or_erl) || exc_wdef;
    wire   watch_defer = (ex_watch_i || ex_watch_d) && cp0_exl_or_erl;
    // A load or store that stops before the bus (see memory_read): the instruction's own
    // breakpoints and Watch, then the ones on its data
    wire ex_stop_i = (EJ && ej_ib_brk) || (ex_watch_i_m && !cp0_exl_or_erl);
    wire ex_stop_d = (EJ && ej_db_brk && !ex_ifault && !exc_cpu)
                     || (ex_watch_d_m && !exc_cpu && !cp0_exl_or_erl);
    // With ADDRESS_PIPE the address compares are made in the clock that looks up the TLB, and the
    // bus sees their registered answer. What they compare does not change while the access
    // waits, with two exceptions. SWC2's data comes when CP2 is ready, so SWC2 takes the
    // answer of the same clock. A breakpoint on a load's value matches once the read is over,
    // when there is nothing left to stop. The exceptions themselves still use the compares
    // directly and are taken in the clock they always were: the first, before the access could
    // go out, so for all but SWC2 the register is a second safeguard.
    generate
        if (APIPE) begin : g_stop_pipe
            wire w_swc2 = COP2_ENABLE && ex_cop2_swc2;
            reg  r_stop;
            always @(posedge i_clk) r_stop <= ex_stop_i || (ex_stop_d && !w_swc2);
            assign ex_access_stop = dbg_pre || r_stop || (ex_stop_d && w_swc2);
        end else begin : g_no_stop_pipe
            assign ex_access_stop = ex_dbg_trap || dbg_pre || ex_stop_i || ex_stop_d;
        end
    endgenerate
`ifndef SYNTHESIS
    a_access_no_async: assert property (@(posedge i_clk) disable iff (!i_rst_n)
        (ex_mem_read || ex_mem_write) |-> (!exc_async && !exc_wdef && !exc_mcheck
            && ((APIPE && (!xl_done || ex_drseg || memory_load_done))
                || (ex_access_stop == (ex_dbg_trap || exc_watch || dbg_pre || exc_dib || exc_ddb)))))
        else $error("mips32_1: a load or store meets an exception that its bus access ignores");
`endif
    wire [2:0] watch_hit = {ex_watch_i, ex_watch_d && ex_mem_read, ex_watch_d && ex_mem_write};

    // DCIC status: an interrupt is taken before the instruction, which sets nothing then
    // (it runs again after RFE); the data compare needs a load or store, which takes no
    // interrupt.
    assign dbg_status_set = {ex_dbg_trace_hit && !exc_int,             // T
                             ex_dbg_d_match && ex_mem_write,           // W
                             ex_dbg_d_match && ex_mem_read,            // R
                             ex_dbg_d_match,                           // DA
                             ex_dbg_pc_match && !exc_int,              // PC
                             ((ex_dbg_pc_match || ex_dbg_trace_hit) && !exc_int)
                             || ex_dbg_d_match};                       // DB
    // A data address error outranks Mod, TLBL and TLBS (MIPS32 PRA table 6.1; the IDT
    // 79R3081 manual's table 6.7), so a misaligned access to an unmapped, invalid or
    // clean page is AdEL/AdES.
    wire   ex_d_tlb_ok = !ex_misalign && !ex_drseg;
    assign exc_tlbl = (ex_ifault && !ex_ifault_adel) || (ex_mem_read && ex_d_tlb_ok && (d_tlb_miss || d_tlb_invalid));
    assign exc_tlbs = ex_mem_write && ex_d_tlb_ok && (d_tlb_miss || d_tlb_invalid);
    assign exc_mod  = ex_mem_write && ex_d_tlb_ok && d_tlb_modified;
    assign exc_adel = (ex_ifault && ex_ifault_adel)
                      || (ex_mem_read && (memory_align_fault || d_addr_error || ex_misalign));
    // An isolated store (R3000A, SR.IsC) makes no data_memory access, so data_memory
    // checks no alignment for it; the R3000A checks the address ahead of the cache, so
    // a misaligned SH, SW or SWC2 still raises AdES here.
    wire ex_isc_misalign = ex_isc_store
                           && (((ex_mem_op_code == SH_OP) && memory_address[0])
                               || (((ex_mem_op_code == SW_OP) || (ex_mem_op_code == SWC2))
                                   && (memory_address[1:0] != 2'b00)));
    assign exc_ades = ex_mem_write && (memory_align_fault || d_addr_error || ex_isc_misalign
                                       || ex_misalign);
    assign exc_cpu  = ex_cpu_unusable;
    assign exc_sys  = ex_syscall;
    // SDBBP in debug mode is a debug mode exception with ExcCode Bp (Debug.DExcCode)
    assign exc_bp   = ex_break || (ex_sdbbp && cp0_debug_dm);
    assign exc_dbp  = ex_sdbbp && ex_valid && !cp0_debug_dm && !exc_async && !exc_watch && !dbg_pre
                      && !exc_dib;
    assign exc_ejtag = exc_dss || exc_dint || exc_dbp || exc_dib || exc_ddb;

    // EJTAG probe side (FEAT-086): drseg (the DCR and the hardware breakpoints). An
    // instruction is compared in EX outside debug mode (not a MIPS16e SAVE/RESTORE
    // micro-op after the first); its breakpoint status bits are set when it is taken by
    // DIB or by a later-priority exception, or leaves EX. One taken before it does
    // anything by an interrupt, NMI, soft reset, DSS, DINT or the deferred Watch sets none.
    wire ej_ib_eval   = ex_valid && !cp0_debug_dm && !ex_m16_cont;
    wire ej_ib_commit = !exc_async && !exc_wdef && !dbg_pre && (exception_req || !ex_hold);
    // A load or store is compared outside debug mode (each MIPS16e SAVE/RESTORE micro-op is
    // one). An instruction taken by DIB, CpU or a fetch exception makes no access.
    wire ej_db_eval   = ex_valid && !cp0_debug_dm && !ex_ifault;
    wire ej_db_commit = ej_ib_commit && !exc_dib && !exc_cpu;
    generate
        if (EJ) begin : g_ejtag
            mips32_1_ejtag
            #(  //----------------------------------------//---------------------------------
                .IBRK                ( EJTAG_IBRK          ), // Instruction breakpoints
                .DBRK                ( EJTAG_DBRK          ), // Data breakpoints
                .BIG_ENDIAN          ( BIG_ENDIAN          ), // DCR.ENM
                .IDCODE              ( EJTAG_IDCODE        ), // TAP IDCODE
                // IMPCODE: EJTAGver 2 (2.6), DINTsup, ASIDsize 2 (8 bits), MIPS16, NoDMA
                .IMPCODE             ( 32'h4140_4000 | (32'(MIPS16) << 16) ))
            u_ejtag                                       //---------------------------------
            (   //----------------------------------------//---------------------------------
                .i_clk               ( i_clk               ), // [I][1] Core clock
                .i_rst_n             ( i_rst_n             ), // [I][1] Active-low reset
                .i_srst              ( exc_srst            ), // [I][1] Soft reset taken
                .i_dr_rd             ( ex_drseg && ex_mem_read ), // [I][1] drseg load in EX
                .i_dr_wr             ( ex_drseg && ex_mem_write && ex_valid && !exception_req && !fpr_hold ), // [I][1] drseg store commits
                .i_dr_addr           ( memory_address[19:0] ), // [I][20] Offset in drseg
                .i_dr_wdata          ( memory_write_data   ), // [I][32] Store data
                .o_dr_rdata          ( ej_dr_rdata         ), // [O][32] Load data
                .i_nmi_pend          ( r_nmi_pend          ), // [I][1] DCR.NMIP
                .o_dcr_inte          ( ej_dcr_inte         ), // [O][1] DCR.INTE
                .o_dcr_nmie          ( ej_dcr_nmie         ), // [O][1] DCR.NMIE
                .o_dcr_sre           (                     ), // [O][1] DCR.SRE (not brought out yet)
                .i_ib_pc             ( {ex_pc[31:1], ex_is16} ), // [I][32] PC with the ISA mode in bit 0
                .i_asid              ( tlb_asid            ), // [I][8] EntryHi.ASID
                .i_ib_eval           ( ej_ib_eval          ), // [I][1] Compare the instruction in EX
                .i_ib_commit         ( ej_ib_commit        ), // [I][1] It is taken or leaves EX
                .o_ib_brk            ( ej_ib_brk           ), // [O][1] Take DIB
                .i_db_load           ( ej_db_eval && ex_mem_read  ), // [I][1] A load to compare
                .i_db_store          ( ej_db_eval && ex_mem_write && !fpr_hold ), // [I][1] A store to compare
                .i_db_op             ( memory_op_code      ), // [I][6] Its opcode (byte lanes)
                .i_db_va             ( memory_address      ), // [I][32] Its virtual address
                .i_db_wdata          ( memory_write_data   ), // [I][32] Store data (rt)
                .i_db_ld_done        ( memory_load_done    ), // [I][1] The load's read returned
                .i_db_rdata          ( memory_load_bus     ), // [I][32] The bus word it read
                .i_db_commit         ( ej_db_commit        ), // [I][1] It is taken or leaves EX
                .o_db_brk            ( ej_db_brk           ), // [O][1] Take DDBL/DDBS
                .i_tck               ( ej_tck              ), // [I][1] TAP
                .i_tms               ( ej_tms              ), // [I][1]
                .i_tdi               ( ej_tdi              ), // [I][1]
                .i_trst_n            ( ej_trst_n           ), // [I][1]
                .o_tdo               ( ej_tdo              ), // [O][1]
                .o_tdo_oe            ( ej_tdo_oe           ), // [O][1]
                .o_prrst             ( ej_prrst            ), // [O][1] ECR.PrRst
                .o_perrst            ( ej_perrst           ), // [O][1] ECR.PerRst
                .i_dm                ( cp0_debug_dm        ), // [I][1] Debug.DM
                .i_lsnm              ( cp0_debug_lsnm      ), // [I][1] Debug.LSNM
                .i_doze              ( wait_hold           ), // [I][1] ECR.Doze
                .o_proben            (                     ), // [O][1] ProbEn (DCR.PE, inside)
                .o_probtrap          ( ej_probtrap         ), // [O][1] Debug vector 0xFF20_0200
                .o_brk               ( ej_brk              ), // [O][1] EjtagBrk
                .i_brk_taken         ( exc_dint            ), // [I][1] The debug interrupt is taken
                .o_fetch_once        ( ej_boot_once        ), // [O][1] EJTAGBOOT: fetches answered NOP
                .i_im_hsel           ( m_i_HSEL            ), // [I][1] Fetch master address phase
                .i_im_htrans         ( m_i_HTRANS          ), // [I][2]
                .i_im_haddr          ( i_HADDR             ), // [I][32]
                .i_im_hready         ( i_HREADY            ), // [I][1] External HREADY
                .o_im_block          ( ej_im_block         ), // [O][1]
                .o_im_own            ( ej_im_own           ), // [O][1]
                .o_im_hready         ( ej_im_hready        ), // [O][1]
                .i_dm_hsel           ( m_d_HSEL            ), // [I][1] Data master address phase
                .i_dm_htrans         ( m_d_HTRANS          ), // [I][2]
                .i_dm_haddr          ( d_HADDR             ), // [I][32]
                .i_dm_hwrite         ( d_HWRITE            ), // [I][1]
                .i_dm_hsize          ( d_HSIZE             ), // [I][3]
                .i_dm_hwdata         ( d_HWDATA            ), // [I][32]
                .i_dm_hwstrb         ( d_HWSTRB            ), // [I][4]
                .i_dm_hready         ( d_HREADY            ), // [I][1] External HREADY
                .o_dm_block          ( ej_dm_block         ), // [O][1]
                .o_dm_own            ( ej_dm_own           ), // [O][1]
                .o_dm_hready         ( ej_dm_hready        ), // [O][1]
                .o_pa_rdata          ( ej_pa_rdata         )  // [O][32] HRDATA answered here
            );
            assign ej_fetch_once = ej_boot_once
                                   || (cp0_debug_dm && (if_program_counter[31:20] == 12'hFF2));
        end else begin : g_no_ejtag
            assign ej_dr_rdata = 32'd0;
            assign ej_dcr_inte = 1'b1;
            assign ej_dcr_nmie = 1'b1;
            assign ej_ib_brk   = 1'b0;
            assign ej_db_brk   = 1'b0;
            assign ej_tdo      = 1'b0;
            assign ej_tdo_oe   = 1'b0;
            assign ej_prrst    = 1'b0;
            assign ej_perrst   = 1'b0;
            assign ej_probtrap = 1'b0;
            assign ej_brk      = 1'b0;
            assign ej_fetch_once = 1'b0;
            assign ej_boot_once = 1'b0;
            assign ej_im_block = 1'b0;
            assign ej_im_own   = 1'b0;
            assign ej_im_hready = 1'b0;
            assign ej_dm_block = 1'b0;
            assign ej_dm_own   = 1'b0;
            assign ej_dm_hready = 1'b0;
            assign ej_pa_rdata = 32'd0;
        end
    endgenerate
    // While a load or store holds EX, the ALU's flag is that of the instruction waiting in RD:
    // it may overflow, but not yet (BUG-102)
    assign exc_ov   = ex_o_val && !ex_alu_stale;
    assign exc_trap = ex_trap;
    // R3000A mode: the R3010 signals a trap on its interrupt (Cause.IP5, interrupt input
    // 3), and the CPU takes it at the operation (EPC = it) as an interrupt when SR lets IP5
    // in (IEc and IM5). Otherwise the operation completes, writing nothing, and the
    // interrupt stays pending until software clears FCSR.Cause.
    assign exc_fpe  = cp1_fp_except && (!R3000A || r3k_ip5_enabled);
    // DERET outside debug mode is a Reserved Instruction (FEAT-051 step 9)
    assign exc_ri   = ex_reserved_instr || (ex_deret && !cp0_debug_dm);
    // Machine Check (FEAT-051 step 3): a TLBWI/TLBWR whose entry would match an address
    // another entry already matches. The write does not happen (tlb_we_commit).
    // With TLB_WRITE_PIPE the MMU answers one clock later. The CP0 registers and the TLB hold
    // still meanwhile: any MTC0 or TLB write ahead of this one has left EX.
    reg    r_tw_v;                      // tlb_wdup is for the TLB write in EX
    always_ff @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n) r_tw_v <= 1'b0;
        else          r_tw_v <= tw_hold && !ex_flush;
    assign tw_hold    = TWPIPE && ex_valid && tlb_we && !r_tw_v;
    assign exc_mcheck = ex_valid && tlb_we && !tw_hold && tlb_wdup;

    // Bus errors (R3000A mode). IBE: the word is a NOP that takes the exception in EX. DBE:
    // taken in data_memory's holdoff cycle, the last before a load writes its register or
    // the store leaves EX, where no other exception can arise, so it is precise (a posted
    // store's error is dropped). Neither loads BadVAddr.
    assign exc_ibe  = R3000A && ex_ibe;
    assign exc_dbe  = R3000A && memory_bus_error;

    assign exception_req    = exc_ibe | exc_dbe | exc_int | exc_nmi | exc_srst | exc_tlbl | exc_tlbs | exc_mod | exc_adel | exc_ades
                            | exc_sys | exc_bp | exc_ov | exc_trap | exc_fpe | exc_ri | exc_cpu
                            | exc_mcheck | ex_dbg_trap | exc_watch | exc_ejtag;
    // A COP0 breakpoint: an execution match is below only the interrupt (and a faulting
    // fetch, which ex_dbg_exec_trap excludes); a data match below the address errors
    // (ex_dbg_data_trap excludes them) and CpU (whose instruction makes no access).
    assign exc_debug        = !exc_int && (ex_dbg_exec_trap || ex_dbg_trace_trap
                                           || (ex_dbg_data_trap && !exc_cpu && !exc_adel && !exc_ades));
    // Coprocessor Unusable is an instruction-validity exception, below only the interrupt:
    // its instruction makes no access, so no data-side exception can come with it.
    assign exc_code         = exc_int  ? CP0_EXC_INT
                            : exc_watch ? CP0_EXC_WATCH
                            : exc_debug ? CP0_EXC_BP
                            : exc_cpu  ? CP0_EXC_CPU
                            : exc_mcheck ? CP0_EXC_MCHECK
                            : exc_adel ? CP0_EXC_ADEL
                            : exc_ades ? CP0_EXC_ADES
                            : exc_mod  ? CP0_EXC_MOD
                            : exc_tlbs ? CP0_EXC_TLBS
                            : exc_tlbl ? CP0_EXC_TLBL
                            : exc_sys  ? CP0_EXC_SYS
                            : exc_bp   ? CP0_EXC_BP
                            : exc_ov   ? CP0_EXC_OV
                            : exc_trap ? CP0_EXC_TRAP
                            : exc_fpe  ? (R3000A ? CP0_EXC_INT : CP0_EXC_FPE)
                            : exc_ri   ? CP0_EXC_RI
                            : exc_ibe  ? CP0_EXC_IBE
                            : exc_dbe  ? CP0_EXC_DBE
                            :            5'd0;
    assign exc_ce           = (exc_cpu && !exc_int && !exc_watch) ? ex_cpu_ce : 2'd0;
    assign exc_bd           = ex_in_delay_slot;
    // MIPS16e: a delay slot's EPC is its jump (ex_prev_pc; JAL is 4 bytes, JR 2), and bit 0
    // of EPC is the ISA mode
    // FAST_ADD: the 4 is taken off in three groups of ten bits, each borrowing when the ones
    // below it are all zero; one long borrow chain here was the slow corner's slowest path.
    wire         pc_z0 = (ex_pc[11:2] == 10'd0), pc_z1 = (ex_pc[21:12] == 10'd0);
    wire [A-1:0] pc_m4 = !FAST_ADD ? (ex_pc - 32'd4)
                       : {(pc_z0 && pc_z1) ? (ex_pc[31:22] - 10'd1) : ex_pc[31:22],
                          pc_z0 ? (ex_pc[21:12] - 10'd1) : ex_pc[21:12],
                          ex_pc[11:2] - 10'd1, ex_pc[1:0]};
    assign exc_epc          = (ex_in_delay_slot ? (ex_is16 ? ex_prev_pc : pc_m4) : ex_pc)
                              | {{(A-1){1'b0}}, ex_is16};
    always @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n)                 ex_prev_pc <= {A{1'b0}};
        else if (!ex_stall && ex_valid) ex_prev_pc <= ex_pc;
    assign exc_bad_vaddr    = ex_ifault ? ex_pc : ex_mem_address;
    assign exc_bad_vaddr_we = (exc_adel | exc_ades | exc_tlbl | exc_tlbs | exc_mod) && !exc_watch;
    // The refill offset only when the exception taken is the TLB miss itself: an
    // interrupt on a fetch that missed (its NOP takes interrupts) and an address error
    // that outranks a data miss use their own vectors.
    assign exc_tlb_refill   = ((exc_code == CP0_EXC_TLBL) || (exc_code == CP0_EXC_TLBS))
                              && (ex_ifault_refill
                                  || (d_tlb_miss && ex_d_tlb_ok && (ex_mem_read || ex_mem_write)));
    assign eret_req         = ex_eret && !exception_req;
    wire   deret_req        = ex_deret && cp0_debug_dm && !exception_req;
    // TLBWI/TLBWR write the TLB once, as they leave EX: not while EX is held (TLBWR's
    // Random moves every cycle), and not when an exception (an interrupt, a Machine
    // Check) takes the instruction.
    assign tlb_we_commit    = tlb_we && ex_valid && !ex_hold && !exception_req;
    // EX holds its registers through a memory stall, so the pulse waits for the cycle the
    // instruction leaves EX. An exception in that cycle (an interrupt) cancels it; the
    // instruction re-executes after the handler returns.
    assign o_icache_invalidate = ex_icache_inval && !exception_req && !memory_stall;
    assign o_dcache_invalidate = ex_dcache_inval && !exception_req && !memory_stall;

    // R3000A mode: an isolated store commits (it made no access, so nothing holds EX but a
    // CP2 wait). The fetch line buffer drops its line for it, and for a store by this core
    // to the line it holds or is refilling, so code written through kseg1 runs as written
    // (an I-cache outside the core keeps its own copy until it is invalidated).
    reg  r_swc_q;
    always_ff @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n) r_swc_q <= 1'b0;
        else          r_swc_q <= cp0_status_swc;
    wire ex_store_hits_line = R3000A && memory_write && !memory_stall && !exception_req
                            && ((memory_phys_address[A-1:4] == im_line_base[A-1:4])
                             || (memory_phys_address[A-1:4] == im_line_base2[A-1:4]));
    assign o_isc_store   = ex_isc_store && ex_valid && !ex_hold && !exception_req;
    assign o_isc_addr    = R3000A ? memory_phys_address : {A{1'b0}};
    // A posted store reaches memory after it left EX: the line may have been read since
    wire sb_hits_line    = sb_done && ((sb_done_addr[A-1:4] == im_line_base[A-1:4])
                                    || (sb_done_addr[A-1:4] == im_line_base2[A-1:4]));
    assign im_invalidate = o_icache_invalidate || o_isc_store || ex_store_hits_line || sb_hits_line
                           || redirect_hb_c
                           || exc_ibe                                  // the word is read again
                           || (R3K_CACHES && (cp0_status_swc != r_swc_q)); // fetches change cache
    assign o_cache_isolate = R3K_CACHES && cp0_status_isc;
    assign o_cache_swap    = R3K_CACHES && cp0_status_swc;
    assign o_cache_pz      = R3K_CACHES && cp0_status_pz;

    // ── Pipeline stall/flush ────────────────────────────────────────────────────────────
    // A divide holds EX the way a memory access does, from its first EX cycle until the
    // cycle alu_divide is done; Hi and Lo are written (and forwarded to RD) on that cycle.
    assign w_div_hold    = ex_div && !w_div_done;
    assign w_div_hilo_wr = ex_div && w_div_done && !exception_taken;
    // A multiply does the same for two clocks and writes on its third (MULTIPLY_PIPE = 1)
    assign w_mul_hold    = ex_mul && !w_mul_done;
    assign w_mul_hilo_wr = ex_mul && w_mul_done && !ex_mul_c && !exception_taken;
    assign cop2_hold     = COP2_ENABLE && i_cop2_busy
                         && (ex_cop2_mf || ex_cop2_mt || ex_cop2_cmd || ex_cop2_lwc2 || ex_cop2_swc2);
    // WAIT (Release 2) holds EX until an enabled interrupt is pending (Status.IE set, EXL
    // and ERL clear, and the line unmasked by IM). A masked interrupt does not end it.
    assign wait_hold     = ex_wait && !cp0_interrupt_pending
                           && !(!R3000A && (r_nmi_pend || r_srst_pend))    // NMI and soft reset end WAIT too
                           && !r_dint_pend                                  // and DINT (EJTAG)
                           && !(EJ && ej_brk && !cp0_debug_dm);             // and EjtagBrk
    assign o_sleep       = wait_hold;
    // FP_CMP_STAGE with ADDRESS_PIPE: an MFC1 or MFHC1 whose FPR the instruction ahead of it wrote
    // waits one clock to read it again. An SWC1 is in its translation clock then anyway,
    // but EJTAG's data breakpoints and registers want its data in that clock.
    assign fpr_hold      = cp1_rd_wait && (ex_cp1_mfc || EJ);
    assign ex_hold       = memory_stall | w_div_hold | w_mul_hold | cp1_hold | fpr_hold | cop2_hold | wait_hold | sb_hold | tw_hold;

    // ── Coprocessor 2 port ──────────────────────────────────────────────────────────────
    // A move to CP2 or a command acts in the cycle its instruction leaves EX without an
    // exception (an interrupt taken there kills it; it runs again after ERET; in the R3000A
    // mode none is taken at a command, see r3k_cop2_wait). LWC2 writes
    // in the cycle its data arrives. MFC2/CFC2 and SWC2 read o_cop2_reg_adr combinationally.
    wire ex_cop2_commit = ex_valid && !ex_hold && !exception_req;
    wire ex_lwc2_done   = ex_cop2_lwc2 && ex_mem_read && !memory_stall && !cop2_hold && !exception_req;
    assign o_cop2_reg_adr   = ex_cop2_adr;
    assign o_cop2_cn        = ex_cop2_cn;
    assign o_cop2_wr        = COP2_ENABLE && ((ex_cop2_mt && ex_cop2_commit) || ex_lwc2_done);
    assign o_cop2_rd        = COP2_ENABLE && (ex_cop2_mf || (ex_cop2_swc2 && ex_mem_write)) && !cop2_hold;
    assign o_cop2_wdat      = ex_cop2_lwc2 ? memory_read_data : ex_cop2_wdata;
    assign o_cop2_cmd       = ex_cop2_cmdf;
    assign o_cop2_cmd_valid = COP2_ENABLE && ex_cop2_cmd && ex_cop2_commit;

    // Performance-counter events (FEAT-026), by CP0 PerfCtl event number:
    //   0 every cycle, 1 an instruction leaves EX without an exception, 2 an instruction is
    //   held in EX (memory access, divide, FP), 3 EX holds no instruction, 4-7 perf_ext
    assign w_perf_event = {perf_ext, !ex_valid, ex_valid && ex_hold,
                           ex_valid && !ex_hold && !exception_req, 1'b1};
    assign ex_stall = ex_hold | ~cp1_ready;             // stall while AHB busy, a divide runs, or an FP op is held in EX
    assign rd_side_stall = ex_stall | sl_hold | fcc_hold;

    // EX advances on every edge without ex_hold, so the next cycle is the first EX cycle of
    // what it captured (CP1 issues an FP op only then).
    always_ff @(posedge i_clk) begin : EX_FIRST
        if (!i_rst_n)
            ex_first <= 1'b0;
        else
            ex_first <= !ex_hold || ex_flush;
    end : EX_FIRST
    // Full-pipeline flush on any exception or ERET so the wrong-path instructions in
    // IF/ID/RD/EX are squashed before the vector / EPC fetch lands.
    assign ex_flush = exception_taken;
    // Flush overrides stall in RD, so a wrong-path squash applies only while RD is moving
    // (DELAY) or holds a bubble (FLUSH, which also waits out a stall in EX).
    assign rd_kill  = ((delay_slot_state == DS_DELAY) && !rd_side_stall) || (delay_slot_state == DS_FLUSH)
                    || rd_annul;
    // A taken branch squashes wrong-path instructions at the RD input but never flushes the
    // fetch in IF, which already holds the target; only an exception flushes the front end.
    assign fe_flush = exception_taken;

    // The ALU's output registers have no stall: it computes from RD on every clock. Its output
    // belongs to EX only if the instruction it came from moved into EX, so it is stale in the
    // cycle after a stall or flush. Without this, an instruction held in RD behind a load or
    // store re-executes each cycle, forwarding its own result back into itself.
    always_ff @(posedge i_clk) begin : ALU_STALE
        if (!i_rst_n)
            ex_alu_stale <= 1'b0;
        else
            ex_alu_stale <= ex_stall | ex_flush;
    end : ALU_STALE
    assign ex_c_val = alu_c_val && !ex_alu_stale;
    assign ex_h_val = alu_h_val && !ex_alu_stale;
    assign ex_l_val = alu_l_val && !ex_alu_stale;

    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------
    instruction_memory
    #(  //--------------------------------------------//---------------------------------
        // Parameters                                 // Description(s)
        //--------------------------------------------//---------------------------------
        .A                   ( A                   ), // Address width in bits
        .D                   ( D                   ), // Data width in bits
        .LINE_PORT           ( LINE_PORT           ), // Line port to an I-cache
        .NEXT_LINE           ( NEXT_LINE           ), // Early lookup of the next line
        .UNCACHED_WORD       ( R3000A              ), // R3000A: uncached fetches read one word
        .FAST_ADD            ( FAST_ADD            )) // Prefix adders for the next line's address
    u_instruction_memory                              //---------------------------------
    (   //--------------------------------------------//---------------------------------
        // Global Signals                             // Direction, Size & Description(s)
        //--------------------------------------------//---------------------------------
        .i_clk                 ( i_clk                 ), // [I][1] Core Clock
        .i_rst_n                ( i_rst_n                ), // [I][1] Asynchronous Reset, Synchronous Set (Active-Low)
        //--------------------------------------------//---------------------------------
        // Pipeline Control                           // Direction, Size & Description(s)
        //--------------------------------------------//---------------------------------
        .Stall               ( im_stall            ), // [I][1] Stall the IF/ID Pipeline Register (or MIPS16e SAVE/RESTORE)
        .Flush               ( if_flush            ), // [I][1] Flush the IF/ID Pipeline Register
        .Invalidate          ( im_invalidate       ), // [I][1] CACHE/SYNCI (R3000A: a store to the line): drop the line buffer
        .Redirect            ( fetch_redirect_c    ), // [I][1] Taken branch/jump: no wrong-path fetch
        .Defer               ( fetch_defer_c       ), // [I][1] Hold a refill while ID's branch resolves
        .program_counter     ( if_phys_pc          ), // [I][A] Physical instruction Address (after IMMU)
        // The same bit for any fetch that translates (one that faults goes to physical 0, and
        // its word is dropped); from the PC it does not wait for the TLB
        .program_counter_buffer ( FAST_ADD ? if_program_counter[4] : if_phys_pc[4] ), // [I][1] Its line buffer
        .program_counter_cacheable ( if_phys_cacheable ), // [I][1] Fetch address is cacheable (HPROT[3])
        .program_counter_once ( ej_fetch_once      ), // [I][1] EJTAG dmseg/EJTAGBOOT: fetch every time
        //--------------------------------------------//---------------------------------
        // AHB-Lite instruction Interface             // Direction, Size & Description(s)
        //--------------------------------------------//---------------------------------
        .HSEL                ( m_i_HSEL            ), // [O][1] AHB Select (EJTAG may keep it off the bus)
        .HWRITE              ( i_HWRITE            ), // [O][1] AHB Write Enable
        .HTRANS              ( m_i_HTRANS          ), // [O][2] AHB Transfer Type
        .HSIZE               ( i_HSIZE             ), // [O][3] AHB Burst Size
        .HPROT               ( i_HPROT             ), // [O][4] AHB Protection
        .HADDR               ( i_HADDR             ), // [O][A] AHB Address
        .HWDATA              ( i_HWDATA            ), // [O][D] AHB Write Data
        .HRDATA              ( m_i_HRDATA          ), // [I][D] AHB Read Data (or the EJTAG probe's)
        .HREADY              ( m_i_HREADY          ), // [I][1] AHB Ready (or the EJTAG probe's)
        .HRESP               ( i_HRESP && !ej_im_own ), // [I][1] AHB Error
        //--------------------------------------------//---------------------------------
        // Outputs                                    // Direction, Size & Description(s)
        //--------------------------------------------//---------------------------------
        .instructionValid    ( if_instruction_valid), // [O][1] instruction Valid
        .instruction         ( if_instruction      ), // [O][D] instruction
        .instructionError    ( if_instruction_error ), // [O][1] Its read ended in a bus error
        .pc_hold             ( if_pc_hold          ), // [O][1] Hold PC while fetch in-flight
        .o_line_req          ( o_iline_req         ), // [O][1] Line port lookup
        .o_line_addr         ( o_iline_addr        ), // [O][A] Line address
        .o_line_cacheable    ( o_iline_cacheable   ), // [O][1] Fetch is cacheable
        .i_line_hit          ( i_iline_hit         ), // [I][1] Line port hit (next cycle)
        .i_line_data         ( i_iline_data        ), // [I][4D] Line port words
        .o_line_base         ( im_line_base        ), // [O][A] Buffered (or refilling) line address
        .o_line_base2        ( im_line_base2       ));// [O][A] The second buffer's line address

    program_counter
    #(  //--------------------------------------------//---------------------------------
        // Parameters                                 // Description(s)
        //--------------------------------------------//---------------------------------
        .A                   ( A                   ), // Address width in bits
        .FAST_ADD            ( FAST_ADD            )) // Prefix adder for the branch target
    u_program_counter                                 //---------------------------------
    (   //--------------------------------------------//---------------------------------
        // Global Signals                             // Direction, Size & Description(s)
        //--------------------------------------------//---------------------------------
        .i_clk                 ( i_clk                 ), // [I][1] Core Clock
        .i_rst_n                ( i_rst_n                ), // [I][1] Asynchronous Reset, Active-Low
        //--------------------------------------------//---------------------------------
        // Control Signals                            // Direction, Size & Description(s)
        //--------------------------------------------//---------------------------------
        .instruction         ( rd_instruction      ), // [I][A] RD-stage instruction (branch offset / jump target)
        .branch_pc           ( rd_program_counter  ), // [I][A] Fetch PC that accompanies the RD-stage instruction
        .jump                ( rd_jump             ), // [I][1] jump instruction Flag
        .redirect_fire       ( pc_redirect_fire    ), // [I][1] Taken branch/jump redirect (overrides stall)
        .redirect_target     ( M16 ? {pc_redirect_target[A-1:1], 1'b0} : pc_redirect_target ), // [I][A] Taken branch/jump target
        .jump_target         ( fwd_a_dat           ), // [I][A] Register-based jump target (JR/JALR: GPR[rs])
        .stall               ( if_pc_hold          ), // [I][1] Hold PC while fetch in-flight or stalled
        .half_step           ( M16 && r_isa16      ), // [I][1] MIPS16e mode: step 2
        .exception_taken     ( exception_taken     ), // [I][1] CP0 commands a PC redirect
        .exception_vector    ( M16 ? {exception_vector[A-1:1], 1'b0} : exception_vector ), // [I][A] Vector / EPC (bit 0 is the ISA mode)
        //--------------------------------------------//---------------------------------
        // Outputs                                    // Direction, Size & Description(s)
        //--------------------------------------------//---------------------------------
        .branch_target       ( pc_branch_target_pc ), // [O][A] Target of the RD-stage branch/jump
        .program_counter     ( if_program_counter  ));// [O][A] Virtual Program Counter

    instruction_decoder
    #(  //--------------------------------------------//---------------------------------
        // Parameters                                 // Description(s)
        //--------------------------------------------//---------------------------------
        .D                   ( D                   ), // Data path width in bits
        .A                   ( A                   ), // Address width in bits
        .I                   ( I                   ), // Immediate field width in bits
        .T                   ( T                   ), // Target field width in bits
        .R                   ( R                   ), // Number of GPR registers
        .O                   ( O                   )) // GPR address width in bits
    u_instruction_decoder                             //---------------------------------
    (   //--------------------------------------------//---------------------------------
        // Global Signals                             // Direction, Size & Description(s)
        //--------------------------------------------//---------------------------------
        .i_clk                 ( i_clk                 ), // [I][1] Core Clock
        .i_rst_n                ( i_rst_n                ), // [I][1] Asynchronous Reset, Synchronous Set (Active-Low)
        //--------------------------------------------//---------------------------------
        // Pipeline Control                           // Direction, Size & Description(s)
        //--------------------------------------------//---------------------------------
        .if_stall            ( if_stall            ), // [O][1] Stall the IF/ID Pipeline Register
        .if_flush            ( if_flush            ), // [O][1] Flush the IF/ID Pipeline Register
        .rd_stall            ( rd_stall            ), // [I][1] Stall the ID/RD Pipeline Register
        .rd_flush            ( fe_flush            ), // [I][1] Flush the IF/ID Pipeline Register
        //--------------------------------------------//---------------------------------
        // Inputs                                     // Direction, Size & Description(s)
        //--------------------------------------------//---------------------------------
        .if_instruction      ( if_dec_word         ), // [I][D] instruction (NOP on fetch fault; MIPS16e expanded)
        .if_instruction_valid( if_dec_valid        ), // [I][1] instruction Valid
        .if_program_counter  ( if_program_counter  ), // [I][A] Program counter
        //--------------------------------------------//---------------------------------
        // Decoded instruction Outputs                // Direction, Size & Description(s)
        //--------------------------------------------//---------------------------------
        .id_instruction      ( id_instruction      ), // [O][D] instruction
        .id_instruction_valid( id_instruction_valid), // [O][1] instruction Valid
        .id_a_adr            ( id_a_adr            ), // [O][O] GPR A Address
        .id_b_adr            ( id_b_adr            ), // [O][O] GPR B Address
        .id_c_adr            ( id_c_adr            ), // [O][O] GPR C Address
        .id_immediate        ( id_immediate        ), // [O][I] Immediate Value
        .id_program_counter  ( id_program_counter  ), // [O][A] Program counter
        .id_zero             ( id_zero             ), // [O][1] zero Flag
        .id_jump             ( id_jump             ), // [O][1] jump Flag
        .id_target           ( id_target           ), // [O][T] Target address for jumps
        .id_branch           ( id_branch           ));// [O][1] branch Flag

    registers
    #(  //--------------------------------------------//---------------------------------
        // Parameters                                 // Description(s)
        //--------------------------------------------//---------------------------------
        .D                   ( D                   ), // Data path width in bits
        .A                   ( A                   ), // Address width in bits
        .I                   ( I                   ), // Immediate field width in bits
        .T                   ( T                   ), // Target field width in bits
        .R                   ( R                   ), // Number of GPR registers
        .O                   ( O                   ), // GPR address width in bits
        .SETS                ( SRS_N               )) // Shadow register sets (FEAT-051 step 4)
    u_registers                                       //---------------------------------
    (   //--------------------------------------------//---------------------------------
        // Global Signals                             // Direction, Size & Description(s)
        //--------------------------------------------//---------------------------------
        .i_clk                 ( i_clk                 ), // [I][1] Core Clock
        .i_rst_n                ( i_rst_n                ), // [I][1] Asynchronous Reset, Synchronous Set (Active-Low)
        //--------------------------------------------//---------------------------------
        // Pipeline Control                           // Direction, Size & Description(s)
        //--------------------------------------------//---------------------------------
        .id_stall            ( rd_stall            ), // [O][1] Stall output to upstream (ID stage)
        .id_flush            ( rd_flush            ), // [O][1] Flush output to upstream (ID stage)
        .rd_stall            ( rd_side_stall       ), // [I][1] Stall from downstream (EX stage, or the load slot)
        .rd_flush            ( ex_flush | rd_kill  ), // [I][1] Flush RD: exception or wrong-path squash
        //--------------------------------------------//---------------------------------
        // Decoded instruction Inputs                 // Direction, Size & Description(s)
        //--------------------------------------------//---------------------------------
        .id_instruction      ( id_instruction      ), // [I][D] instruction
        .id_instruction_valid( id_instruction_valid), // [I][1] instruction Valid
        .id_a_adr            ( id_a_adr            ), // [I][O] GPR A Address
        .id_b_adr            ( id_b_adr            ), // [I][O] GPR B Address
        .id_c_adr            ( id_c_adr            ), // [I][O] GPR C Address
        .id_immediate        ( id_immediate        ), // [I][I] Immediate Value
        .id_program_counter  ( id_program_counter  ), // [I][A] Program counter
        .id_zero             ( id_zero             ), // [I][1] zero Flag
        .id_jump             ( id_jump             ), // [I][1] jump Flag
        .id_target           ( id_target           ), // [I][T] Target address for jumps
        .id_branch           ( id_branch           ), // [I][1] branch Flag
        //--------------------------------------------//---------------------------------
        // Decoded instruction Outputs                // Direction, Size & Description(s)
        //--------------------------------------------//---------------------------------
        .rd_instruction      ( rd_instruction_q    ), // [O][D] instruction
        .rd_instruction_valid( rd_instruction_valid_q), // [O][1] instruction Valid
        .rd_immediate        ( rd_immediate        ), // [O][I] Immediate Value
        .rd_program_counter  ( rd_program_counter  ), // [O][A] Program counter
        .rd_zero             ( rd_zero             ), // [O][1] zero Flag
        .rd_jump             ( rd_jump             ), // [O][1] jump Flag
        .rd_target           ( rd_target           ), // [O][T] Target address for jumps
        .rd_branch           ( rd_branch           ), // [O][1] branch Flag
        //--------------------------------------------//---------------------------------
        // registers for Execute Stage                // Direction, Size & Description(s)
        //--------------------------------------------//---------------------------------
        .rd_a_adr            ( rd_a_adr            ), // [O][O] GPR A Address
        .rd_a_dat            ( rd_a_dat            ), // [O][D] First alu operand
        .rd_b_adr            ( rd_b_adr            ), // [O][O] GPR B Address
        .rd_b_dat            ( rd_b_dat            ), // [O][D] Second alu Operand
        .rd_c_adr            ( rd_c_adr_q          ), // [O][O] GPR C Address
        .rd_c_dat            ( rd_c_dat            ), // [O][D] Third alu Operand
        .rd_h_dat            ( rd_h_dat            ), // [O][D] Register Hi
        .rd_l_dat            ( rd_l_dat            ), // [O][D] Register Lo
        //--------------------------------------------//---------------------------------
        // registers for Write Back Stage             // Direction, Size & Description(s)
        //--------------------------------------------//---------------------------------
        .wb_c_adr            ( rf_c_adr            ), // [I][O] GPR write address (WB mux, or a delayed load)
        .wb_c_dat            ( rf_c_dat            ), // [I][D] GPR write data
        .wb_c_val            ( rf_c_val            ), // [I][1] GPR write enable
        .wb_c_sel            ( wb_c_sel            ), // [I][4] Byte Selects for register writes.
        .wb_h_dat            ( wb_h_dat            ), // [I][D] General Purpose Register Hi Data
        .wb_h_val            ( wb_h_val            ), // [I][1] General Purpose Register Hi Valid
        .wb_l_dat            ( wb_l_dat            ), // [I][D] General Purpose Register Lo Data
        .wb_l_val            ( wb_l_val            ), // [I][1] General Purpose Register Lo Valid
        //--------------------------------------------//---------------------------------
        // Shadow register sets (FEAT-051 step 4)     // Direction, Size & Description(s)
        //--------------------------------------------//---------------------------------
        .rd_set              ( srs_css             ), // [I][2] Operand reads: SRSCtl.CSS
        .wb_c_set            ( rf_c_set            ), // [I][2] The write's set (PSS for WRPGPR)
        .ss_set              ( srs_pss             ), // [I][2] RDPGPR source set: SRSCtl.PSS
        .ss_adr              ( ex_cp_gpr_adr       ), // [I][O] RDPGPR source register (rt, in EX)
        .ss_dat              ( srs_rdata           ), // [O][D] GPR[PSS][rt]
        .sl_byp_v            ( sl_byp_v            ), // [I][1] LOAD_SLOT: a load's value reaches RD...
        .sl_byp_adr          ( sl_adr              ), // [I][O] ...for this register...
        .sl_byp_dat          ( sl_byp_dat          )); // [I][D] ...this value

    alu
    #(  //--------------------------------------------//---------------------------------
        // Parameters                                 // Description(s)
        //--------------------------------------------//---------------------------------
        .D                   ( D                   ), // Data path width in bits
        .A                   ( A                   ), // Address width in bits
        .I                   ( I                   ), // Immediate field width in bits
        .T                   ( T                   ), // Target field width in bits
        .R                   ( R                   ), // Number of GPR registers
        .O                   ( O                   ), // GPR address width in bits
        .MULTIPLY_PIPE       ( MULTIPLY_PIPE       ), // Multiplies are done by u_alu_multiply
        .FAST_ADD            ( FAST_ADD            ), // Prefix adders
        .R2                  ( !R3000A             )) // Release 2: ROTR/ROTRV, EXT/INS, SEB/SEH/WSBH
    u_alu                                             //---------------------------------
    (   //--------------------------------------------//---------------------------------
        // Global Signals                             // Direction, Size & Description(s)
        //--------------------------------------------//---------------------------------
        .i_clk                 ( i_clk                 ), // [I][1] Core Clock
        .i_rst_n                ( i_rst_n                ), // [I][1] Asynchronous Reset, Synchronous Set (Active-Low)
        //--------------------------------------------//---------------------------------
        // Decoded instruction Inputs                 // Direction, Size & Description(s)
        //--------------------------------------------//---------------------------------
        .rd_instruction      ( rd_instruction      ), // [I][D] instruction
        .rd_instruction_valid( rd_instruction_valid), // [I][1] instruction Valid
        .rd_immediate        ( rd_immediate        ), // [I][I] Immediate Value
        .rd_program_counter  ( rd_s_link_v ? (rd_s_link - 32'd4) : rd_program_counter ), // [I][A] Program counter (+4 = the link; MIPS16e gives its own)
        .rd_zero             ( rd_zero             ), // [I][1] zero Flag
        .rd_jump             ( rd_jump             ), // [I][1] jump Flag
        .rd_target           ( rd_target           ), // [I][T] Target address for jumps
        .rd_branch           ( rd_branch           ), // [I][1] branch Flag
        //--------------------------------------------//---------------------------------
        // registers for Execute Stage              // Direction, Size & Description(s)
        //--------------------------------------------//---------------------------------
        .rd_a_adr            ( rd_a_adr            ), // [I][O] GPR A Address
        .rd_a_dat            ( fwd_a_dat           ), // [I][D] Source register data (forwarded)
        .rd_b_adr            ( rd_b_adr            ), // [I][O] GPR B Address
        .rd_b_dat            ( fwd_b_dat           ), // [I][D] Source register data (forwarded)
        .rd_c_adr            ( rd_c_adr            ), // [I][O] GPR C Address
        .rd_c_dat            ( rd_c_dat            ), // [I][D] Destination register data
        .rd_h_dat            ( fwd_h_dat           ), // [I][D] General Purpose Register high data (forwarded)
        .rd_l_dat            ( fwd_l_dat           ), // [I][D] General Purpose Register low data (forwarded)
        //--------------------------------------------//---------------------------------
        // Write Interface for GPR                  // Direction, Size & Description(s)
        //--------------------------------------------//---------------------------------
        .ex_c_adr            ( ex_c_adr            ), // [O][O] Register write back address for GPR c
        .ex_c_dat            ( ex_c_dat            ), // [O][D] Register write back data for GPR c
        .ex_c_val            ( alu_c_val           ), // [O][1] Register write back is valid for GPR c
        .ex_h_dat            ( ex_h_dat            ), // [O][D] Register write back data for General Purpose Register high data
        .ex_h_val            ( alu_h_val           ), // [O][1] Register write back is valid for General Purpose Register high data
        .ex_l_dat            ( ex_l_dat            ), // [O][D] Register write back data for General Purpose Register low data
        .ex_l_val            ( alu_l_val           ), // [O][1] Register write back is valid for General Purpose Register low data
        .ex_o_val            ( ex_o_val            ), // [O][1] OverFlow
        .ex_z_val            ( ex_z_val            ));// [O][1] zero

    alu_divide
    #(  //--------------------------------------------//---------------------------------
        // Parameters                                 // Descriptions
        //--------------------------------------------//---------------------------------
        .D                   ( D                   ), // Data path width in bits
        .FAST_ADD            ( FAST_ADD            )) // Prefix adders
    u_alu_divide                                      //---------------------------------
    (   //--------------------------------------------//---------------------------------
        // Clocks and resets                          // Direction, Size & Description(s)
        //--------------------------------------------//---------------------------------
        .i_clk               ( i_clk               ), // [I][1] Core clock
        .i_rst_n             ( i_rst_n             ), // [I][1] Active-low synchronous reset
        //--------------------------------------------//---------------------------------
        // Control                                    // Direction, Size & Description(s)
        //--------------------------------------------//---------------------------------
        .i_start             ( ex_div              ), // [I][1] DIV/DIVU in EX (ignored if busy)
        .i_abort             ( exception_taken     ), // [I][1] EX flushed: drop the divide
        .i_signed            ( ex_div_signed       ), // [I][1] DIV (1) or DIVU (0)
        .i_dividend          ( ex_div_a            ), // [I][D] GPR[rs]
        .i_divisor           ( ex_div_b            ), // [I][D] GPR[rt]
        //--------------------------------------------//---------------------------------
        // Result                                     // Direction, Size & Description(s)
        //--------------------------------------------//---------------------------------
        .o_busy              ( w_div_busy          ), // [O][1] Divide in progress
        .o_done              ( w_div_done          ), // [O][1] Result valid this cycle
        .o_quotient          ( w_div_quotient      ), // [O][D] Lo
        .o_remainder         ( w_div_remainder     ));// [O][D] Hi

    generate
    if (MULTIPLY_PIPE) begin : g_multiply
        alu_multiply
        #(  //----------------------------------------//---------------------------------
            // Parameters                             // Description(s)
            //----------------------------------------//---------------------------------
            .D               ( D                   )) // Data path width in bits
        u_alu_multiply                                //---------------------------------
        (   //----------------------------------------//---------------------------------
            // Clocks, resets and control             // Direction, Size & Description(s)
            //----------------------------------------//---------------------------------
            .i_clk           ( i_clk               ), // [I][1] Core clock
            .i_rst_n         ( i_rst_n             ), // [I][1] Active-low reset
            .i_start         ( ex_mul              ), // [I][1] Multiply in EX (ignored if busy)
            .i_abort         ( exception_taken     ), // [I][1] EX flushed: drop the multiply
            .i_signed        ( ex_mul_signed       ), // [I][1] Signed operands
            .i_accumulate    ( ex_mul_acc          ), // [I][1] MADD(U), MSUB(U)
            .i_subtract      ( ex_mul_sub          ), // [I][1] MSUB(U)
            .i_a             ( ex_div_a            ), // [I][D] GPR[rs]
            .i_b             ( ex_div_b            ), // [I][D] GPR[rt]
            .i_acc           ( ex_mul_hilo         ), // [I][2D] {Hi, Lo}
            //----------------------------------------//---------------------------------
            // Result                                 // Direction, Size & Description(s)
            //----------------------------------------//---------------------------------
            .o_done          ( w_mul_done          ), // [O][1] Result valid this cycle
            .o_result        ( w_mul_result        ));// [O][2D] {Hi, Lo}, or MUL's product
    end else begin : g_no_multiply
        assign w_mul_done   = 1'b0;                   // ex_mul is never set
        assign w_mul_result = {2*D{1'b0}};
    end
    endgenerate

    data_memory
    #(  //--------------------------------------------//---------------------------------
        // Parameter(s)                               // Description(s)
        //--------------------------------------------//---------------------------------
        .A                   ( A                   ), // Address width in bits
        .D                   ( D                   ), // Data path width in bits
        .WRITE_STROBES       ( WRITE_STROBES       ), // SWL/SWR as one strobed beat
        .BIG_ENDIAN          ( BIG_ENDIAN          ), // BE-32 byte lanes (FEAT-051 step 8)
        .POSTED_STORES       ( POSTED_STORES       ), // Stores that do not hold EX (R3000A mode)
        .LOAD_SLOT           ( LOAD_SLOT           ), // Loads that do not hold EX (R3000A mode)
        .ADDRESS_PIPE        ( APIPE               )) // SC's link compare is registered
    u_data_memory                                     //-----------------------------------
    (   //--------------------------------------------//---------------------------------
        // Global Signals                             // Direction, Size & Description(s)
        //--------------------------------------------//---------------------------------
        .i_clk                 ( i_clk                 ), // [I][1] Core Clock
        .i_rst_n                ( i_rst_n                ), // [I][1] Asynchronous Reset, Synchronous Set (Active-Low)
        .ll_invalidate         ( ll_invalidate || eret_req ), // [I][1] External LL reservation invalidation, or ERET
        //--------------------------------------------//---------------------------------
        // CPU Pipeline Interface                     // Direction, Size & Description(s)
        //--------------------------------------------//---------------------------------
        .memory_op_code      ( memory_op_code      ), // [I][6] instruction opcode
        .memory_op_class     ( memory_op_class     ), // [I][3] ...decoded (ADDRESS_PIPE)
        .memory_address      ( memory_phys_address ), // [I][A] Physical Memory Address (after DMMU)
        .memory_cacheable    ( memory_phys_cacheable ), // [I][1] Address is cacheable (HPROT[3])
        .memory_write_data   ( memory_write_data   ), // [I][D] Store data (GPR[rt])
        .memory_reg_data     ( memory_reg_data     ), // [I][D] Current register for LWL/LWR
        .memory_read         ( memory_read         ), // [I][1] Memory Read Enable
        .memory_write        ( memory_write        ), // [I][1] Memory Write Enable
        .memory_read_data    ( memory_read_data    ), // [O][D] Loaded data (extended/merged)
        .memory_stall        ( dm_stall            ), // [O][1] Pipeline Stall
        .o_store_pending     ( o_store_pending     ), // [O][1] A posted store is not done
        .o_store_done        ( sb_done             ), // [O][1] A posted store ends this cycle
        .o_store_addr        ( sb_done_addr        ), // [O][A] ...at this address
        .memory_align_fault  ( memory_align_fault  ), // [O][1] Alignment Exception
        .memory_sc_fail      ( memory_sc_fail      ), // [O][1] Store-Conditional Failure
        .memory_bus_error    ( memory_bus_error    ), // [O][1] The access ended in a bus error
        .i_slot_ok           ( sl_ok               ), // [I][1] The load slot can take a load
        .o_slot_launch       ( sl_launch           ), // [O][1] EX's load goes out and leaves EX
        .o_slot_done         ( sl_done             ), // [O][1] The slot's load ends its data phase...
        .o_slot_data         ( sl_data             ), // [O][D] ...with this value
        .memory_load_done    ( memory_load_done    ), // [O][1] A load's read returned (EJTAG)
        .memory_load_bus     ( memory_load_bus     ), // [O][D] The bus word it read (EJTAG)
        //--------------------------------------------//---------------------------------
        // AHB-Lite Memory Interface                  // Direction, Size & Description(s)
        //--------------------------------------------//---------------------------------
        .HSEL                ( m_d_HSEL            ), // [O][1] Select (EJTAG may keep it off the bus)
        .HWRITE              ( d_HWRITE            ), // [O][1] Write Enable
        .HTRANS              ( m_d_HTRANS          ), // [O][2] Transfer Type
        .HSIZE               ( d_HSIZE             ), // [O][3] Burst Size
        .HPROT               ( d_HPROT             ), // [O][4] Protection
        .HADDR               ( d_HADDR             ), // [O][A] Address
        .HWDATA              ( d_HWDATA            ), // [O][D] Write Data
        .HWSTRB              ( d_HWSTRB            ), // [O][D/8] Write Strobes
        .HRDATA              ( m_d_HRDATA          ), // [I][D] Read Data (or the EJTAG probe's)
        .HREADY              ( m_d_HREADY          ), // [I][1] Ready (or the EJTAG probe's)
        .HRESP               ( d_HRESP && !ej_dm_own )); // [I][1] Error

    // EJTAG dmseg (FEAT-086 11c): a transfer mips32_1_ejtag answers stays off the external
    // bus, and its data phase takes HREADY and HRDATA from there. Without EJTAG the
    // ej_* terms are 0 and both masters connect straight through.
    assign i_HSEL     = m_i_HSEL && !ej_im_block;
    assign i_HTRANS   = ej_im_block ? 2'b00 : m_i_HTRANS;
    assign m_i_HREADY = ej_im_own ? ej_im_hready : i_HREADY;
    assign m_i_HRDATA = ej_im_own ? ej_pa_rdata : i_HRDATA;
    assign d_HSEL     = m_d_HSEL && !ej_dm_block;
    assign d_HTRANS   = ej_dm_block ? 2'b00 : m_d_HTRANS;
    assign m_d_HREADY = ej_dm_own ? ej_dm_hready : d_HREADY;
    assign m_d_HRDATA = ej_dm_own ? ej_pa_rdata : d_HRDATA;

    // R3000A mode: the R3000 coprocessor 0 in place of the MIPS32 one. With TLB_ENABLE a
    // Mod, TLBL or TLBS taken loads Context and EntryHi (r3k_exc_tlb), and a UTLB miss (no
    // entry for a kuseg address) takes the 0x000 vector (r3k_exc_utlb).
    wire r3k_exc_tlb  = (exc_code == CP0_EXC_MOD) || (exc_code == CP0_EXC_TLBL)
                        || (exc_code == CP0_EXC_TLBS);
    wire r3k_exc_utlb = r3k_exc_tlb && !exc_bad_vaddr[31]
                        && (ex_ifault ? ex_ifault_refill : d_tlb_miss);
    // SR.TS: a fetch or a data lookup that matched two entries, for an instruction that
    // executes (an interrupt takes it before it does; it runs again after)
    wire r3k_tlb_multi = ex_valid && !exc_int
                         && (ex_imulti || ((ex_mem_read || ex_mem_write) && !ex_misalign
                                           && d_tlb_multi));
    generate
        if (R3000A) begin : g_cp0_r3k
            wire [3:0] w_r3k_cu;
            coprocessor_0_r3000a
            #(  //----------------------------------------//---------------------------------
                .D                   ( D                   ), // Data width
                .PRID                ( R3000A_PRID         ), // PRId read value
                .TLB_ENABLE          ( TLB_ENABLE          ), // R3000 TLB registers
                .CACHES              ( R3K_CACHES          )) // SR.CM and SR.PE
            u_coprocessor_0                               //---------------------------------
            (   //----------------------------------------//---------------------------------
                .i_clk               ( i_clk               ), // [I][1] Core clock
                .i_rst_n             ( i_rst_n             ), // [I][1] Active-low reset
                .cp0_we              ( ex_cp0_en && ex_cp0_we && !exception_req && !sb_hold ), // [I][1] MTC0 commits
                .cp0_addr            ( ex_cp0_adr[7:3]     ), // [I][5] rd of the COP0 instruction in EX
                .cp0_wdata           ( ex_cp0_wdata        ), // [I][D] MTC0 data
                .cp0_rdata           ( cp0_rdata           ), // [O][D] MFC0 data
                .rfe_req             ( ex_rfe && ex_valid && !exception_req && !sb_hold ), // [I][1] RFE commits
                .hw_irq              ( hw_irq | {2'b00, cp1_fpa_int, 3'b000} ), // [I][6] Cause.IP7-2; FPA on Int(3) = IP5
                .interrupt_pending   ( cp0_interrupt_pending), // [O][1] Enabled interrupt pending
                .exception_req       ( exception_req       ), // [I][1] Take an exception
                .exc_code            ( exc_code            ), // [I][5] Cause.ExcCode
                .exc_ce              ( exc_ce              ), // [I][2] Cause.CE
                .exc_epc             ( exc_epc             ), // [I][D] EPC
                .exc_bd              ( exc_bd              ), // [I][1] Cause.BD
                .exc_bad_vaddr_we    ( exc_adel || exc_ades || (TLB_ENABLE && r3k_exc_tlb) ), // [I][1] BadVAddr
                .exc_bad_vaddr       ( exc_bad_vaddr       ), // [I][D] Faulting address
                .exc_bt              ( ex_bt && ex_in_delay_slot ), // [I][1] Cause.BT
                .exc_tar             ( r3k_tar             ), // [I][D] TAR
                .exc_debug           ( exc_debug           ), // [I][1] COP0 breakpoint: debug vector
                .exc_tlb             ( r3k_exc_tlb         ), // [I][1] Mod/TLBL/TLBS: Context, EntryHi
                .exc_utlb            ( r3k_exc_utlb        ), // [I][1] UTLB miss: vector 0x000
                .exception_vector    ( exception_vector    ), // [O][D] 0x80000080 / 0xBFC00180
                .exception_taken     ( exception_taken     ), // [O][1] Redirect now
                .o_user_mode         ( cp0_user_mode       ), // [O][1] SR.KUc
                .o_status_cu         ( w_r3k_cu            ), // [O][4] SR.CU3-0
                .o_status_isc        ( cp0_status_isc      ), // [O][1] SR.IsC
                .o_status_swc        ( cp0_status_swc      ), // [O][1] SR.SwC
                .o_status_pz         ( cp0_status_pz       ), // [O][1] SR.PZ
                .cache_cm_we         ( i_cache_cm_we       ), // [I][1] SR.CM: a load looked its cache up
                .cache_cm            ( i_cache_cm          ), // [I][1] ...and missed
                .cache_perr          ( i_cache_perr        ), // [I][1] SR.PE: cache parity error
                .o_ip5_enabled       ( r3k_ip5_enabled     ), // [O][1] SR.IEc && SR.IM5 (R3010 traps)
                .dbg_status_set      ( dbg_status_set      ), // [I][6] DCIC bits 5-0 to set
                .o_dbg_bpc           ( dbg_bpc             ), // [O][D] BPC
                .o_dbg_bpcm          ( dbg_bpcm            ), // [O][D] BPCM
                .o_dbg_bda           ( dbg_bda             ), // [O][D] BDA
                .o_dbg_bdam          ( dbg_bdam            ), // [O][D] BDAM
                .o_dbg_dcic          ( dbg_dcic            ), // [O][D] DCIC
                .tlbr_req            ( tlb_re && ex_valid && !exception_req ),    // [I][1] TLBR commits
                .tlbp_req            ( tlb_probe && ex_valid && !exception_req ), // [I][1] TLBP commits
                .tlb_multi           ( r3k_tlb_multi       ), // [I][1] Two entries matched: SR.TS
                .tlb_read_hi         ( tlb_read_entry_hi   ), // [I][32] Entry Index as EntryHi
                .tlb_read_lo         ( tlb_read_entry_lo0  ), // [I][32] Entry Index as EntryLo
                .tlb_probe_hit       ( tlb_probe_hit       ), // [I][1] TLBP hit
                .tlb_probe_index     ( r3k_probe_index     ), // [I][6] TLBP index
                .o_entry_hi          ( r3k_entry_hi        ), // [O][32] EntryHi
                .o_entry_lo          ( r3k_entry_lo        ), // [O][32] EntryLo
                .o_index             ( r3k_index           ), // [O][6] Index
                .o_random            ( r3k_random          )); // [O][6] Random
            assign cp0_status_cu       = w_r3k_cu[2:0];
            assign cp0_ready           = 1'b1;
            assign cp0_usable          = 1'b1;
            assign tlb_we              = TLB_ENABLE && ex_cp0_en
                                         && ((ex_cp0_tlbop == TLBOP_WI) || (ex_cp0_tlbop == TLBOP_WR));
            assign tlb_index           = 5'd0;
            assign tlb_entry_hi        = 32'd0;
            assign tlb_entry_lo0       = 32'd0;
            assign tlb_entry_lo1       = 32'd0;
            assign tlb_page_mask       = 32'd0;
            assign tlb_asid            = 8'd0;
            assign tlb_asid_we         = 1'b0;
            assign tlb_asid_d          = 8'd0;
            assign tlb_esp             = 1'b0;
            assign cp0_status_erl      = 1'b0;
            assign cp0_kseg0_cacheable = 1'b1;
            assign cp0_status_fr       = 1'b0;
            assign srs_css             = 2'd0;         // one GPR set
            assign srs_pss             = 2'd0;
            assign eic_local           = 4'd0;         // no EIC in the R3000A mode
            assign eic_ack             = 1'b0;
            assign cp0_hwrena          = 4'd0;         // no RDHWR in the R3000A mode
            assign cp0_watchlo         = 32'd0;        // no Watch registers in the R3000A mode
            assign cp0_watchhi         = 32'd0;
            assign cp0_exl_or_erl      = 1'b0;
            assign cp0_watch_deferred  = 1'b0;
            assign cp0_debug_dm        = 1'b0;         // no EJTAG in the R3000A mode
            assign cp0_debug_sst       = 1'b0;
            assign cp0_debug_lsnm      = 1'b0;
        end else begin : g_cp0
        assign r3k_ip5_enabled = 1'b0;
        assign r3k_entry_hi    = 32'd0;
        assign r3k_entry_lo    = 32'd0;
        assign r3k_index       = 6'd0;
        assign r3k_random      = 6'd0;
        assign dbg_bpc  = {D{1'b0}};
        assign dbg_bpcm = {D{1'b0}};
        assign dbg_bda  = {D{1'b0}};
        assign dbg_bdam = {D{1'b0}};
        assign dbg_dcic = {D{1'b0}};
        coprocessor_0
        #(  //--------------------------------------------//---------------------------------
            // Parameters                                 // Description(s)
            //--------------------------------------------//---------------------------------
            .D                   ( D                   ), // Data path width in bits
            .O                   ( OC                  ), // CP0 register address width: 8b {rd, sel}
            .N                   ( N                   ), // TLB entry count (16)
            .PIPELINED_READ      ( 1'b1                ), // Register CP0 read data before WB forwarding
            .CORE_ID             ( CORE_ID             ), // This core's CPUNum for EBase[9:0]
            .ICACHE_CFG          ( ICACHE_CFG          ), // Config1 I-cache fields
            .DCACHE_CFG          ( DCACHE_CFG          ), // Config1 D-cache fields
            .FPU                 ( FPU_ENABLE          ), // Config1.FP
            .COP2                ( COP2_ENABLE         ), // Config1.C2
            .SHADOW_SETS         ( SRS_N               ), // SRSCtl.HSS + 1 (FEAT-051 step 4)
            .EIC_ENABLE          ( EIC_ENABLE          ), // Config3.VEIC (FEAT-051 step 4)
            .BIG_ENDIAN          ( BIG_ENDIAN          ), // Config.BE (FEAT-051 step 8)
            .EJTAG               ( EJ                  ), // Debug, DEPC, DESAVE, Config1.EP (FEAT-051 step 9)
            .SMALL_PAGES         ( SMALL_PAGES         ), // PageGrain, Config3.SP (FEAT-051 step 12)
            .DCR                 ( EJ                  ), // dseg and the DCR (Debug.NoDCR = 0, LSNM; FEAT-086)
            .MIPS16              ( M16                 ), // Config1.CA (FEAT-051 step 10)
            .FAST_ADD            ( FAST_ADD            )) // Prefix adders
        u_coprocessor_0                                   //---------------------------------
        (   //--------------------------------------------//---------------------------------
            // Global Signals                             // Direction, Size & Description(s)
            //--------------------------------------------//---------------------------------
            .i_clk                 ( i_clk                 ), // [I][1] Core Clock
            .i_rst_n                ( i_rst_n                ), // [I][1] Asynchronous Reset, Active-Low
            //--------------------------------------------//---------------------------------
            // CP0 Register Interface (MFC0 / MTC0)       // Direction, Size & Description(s)
            //--------------------------------------------//---------------------------------
            .cp0_en              ( ex_cp0_en           ), // [I][1]  CP0 instruction enable
            .cp0_we              ( ex_cp0_we           ), // [I][1]  CP0 register write enable (MTC0)
            .cp0_addr            ( ex_cp0_adr          ), // [I][OC] CP0 {rd, sel} = {instr[15:11], instr[2:0]}
            .cp0_raddr           ( memory_stall ? ex_cp0_adr : rd_cp0_adr ),
            // DI/EI write Status with IE = sc; cp0_rdata holds Status for them (PIPELINED_READ)
            .cp0_wdata           ( ex_mfmc0 ? {cp0_rdata[D-1:1], ex_mfmc0_sc} : ex_cp0_wdata ),
            .cp0_rdata           ( cp0_rdata           ), // [O][D]  CP0 read data → write-back mux (MFC0)
            .cp0_ready           ( cp0_ready           ), // [O][1]  CP0 result ready
            .cp0_usable          ( cp0_usable          ), // [O][1]  CP0 available
            .cp0_tlbop           ( ex_cp0_tlbop        ), // [I][3]  TLB operation
            .hw_irq              ( hw_irq              ), // [I][6]  Hardware interrupts → Cause.IP[7:2]
            .perf_event          ( w_perf_event        ), // [I][8]  Performance-counter events (FEAT-026)
            .interrupt_pending   ( cp0_interrupt_pending), // [O][1] Pending enabled interrupt
            .tlb_read_entry_hi   ( tlb_read_entry_hi   ), // [I][32] MMU TLBR readback → EntryHi
            .tlb_read_entry_lo0  ( tlb_read_entry_lo0  ), // [I][32] MMU TLBR readback → EntryLo0
            .tlb_read_entry_lo1  ( tlb_read_entry_lo1  ), // [I][32] MMU TLBR readback → EntryLo1
            .tlb_read_page_mask  ( tlb_read_page_mask  ), // [I][32] MMU TLBR readback → PageMask
            .tlb_probe_hit       ( tlb_probe_hit       ), // [I][1] MMU probe hit flag
            .tlb_probe_index     ( tlb_probe_index     ), // [I][5] MMU probe hit index
            //--------------------------------------------//---------------------------------
            // Exception Entry / Exit                     // Direction, Size & Description(s)
            //--------------------------------------------//---------------------------------
            .exception_req       ( exception_req       ), // [I][1]  Commit a synchronous exception
            .exc_code            ( exc_code            ), // [I][5]  Cause.ExcCode value
            .exc_ce              ( exc_ce              ), // [I][2]  Cause.CE: the CpU coprocessor, else 0
            .exc_epc             ( exc_epc             ), // [I][D]  EPC (BD-corrected)
            .exc_bd               ( exc_bd              ), // [I][1]  Branch-delay-slot flag
            .exc_bad_vaddr_we    ( exc_bad_vaddr_we    ), // [I][1]  BadVAddr capture enable
            .exc_bad_vaddr       ( exc_bad_vaddr       ), // [I][D]  Faulting virtual address
            .exc_tlb_refill      ( exc_tlb_refill      ), // [I][1]  Use 0x000 (refill) offset
            .exc_nmi             ( exc_nmi             ), // [I][1]  NMI: reset vector, ErrorEPC, Status.NMI
            .exc_soft_reset      ( exc_srst            ), // [I][1]  Soft reset: reset vector, ErrorEPC, Status.SR
            .eret_req            ( eret_req            ), // [I][1]  ERET commit pulse
            .exc_ejtag           ( exc_ejtag           ), // [I][1]  Debug exception (FEAT-051 step 9)
            .exc_ejtag_cause     ( {exc_dint, exc_dib, exc_ddb && ex_mem_write, exc_ddb && ex_mem_read,
                                    exc_dbp, exc_dss} ), // [I][6] Debug[5:0]
            .deret_req           ( deret_req           ), // [I][1]  DERET commit pulse
            .o_debug_dm          ( cp0_debug_dm        ), // [O][1]  Debug.DM
            .o_debug_sst         ( cp0_debug_sst       ), // [O][1]  Debug.SSt
            .o_debug_lsnm        ( cp0_debug_lsnm      ), // [O][1]  Debug.LSNM (FEAT-086)
            .i_probtrap          ( ej_probtrap         ), // [I][1]  ProbTrap: debug vector 0xFF20_0200
            .exception_vector    ( exception_vector    ), // [O][D]  Target PC for exception/ERET
            .exception_taken     ( exception_taken     ), // [O][1]  PC redirect pulse
            //--------------------------------------------//---------------------------------
            // TLB Management — shared with u_immu/u_dmmu // Direction, Size & Description(s)
            //--------------------------------------------//---------------------------------
            .tlb_we              ( tlb_we              ), // [O][1]  TLBWI/TLBWR in EX
            .tlb_index           ( tlb_index           ), // [O][5]  TLB entry index (Random for TLBWR)
            .tlb_entry_hi        ( tlb_entry_hi        ), // [O][32] CP0.EntryHi: VPN2, ASID
            .tlb_entry_lo0       ( tlb_entry_lo0       ), // [O][32] CP0.EntryLo0: even page
            .tlb_entry_lo1       ( tlb_entry_lo1       ), // [O][32] CP0.EntryLo1: odd page
            .tlb_page_mask       ( tlb_page_mask       ), // [O][32] CP0.PageMask
            .tlb_asid            ( tlb_asid            ), // [O][8]  Current ASID (CP0.EntryHi[7:0])
            .o_asid_we           ( tlb_asid_we         ), // [O][1]  It changes at this clock edge
            .o_asid_d            ( tlb_asid_d          ), // [O][8]  ...to this value
            .o_esp               ( tlb_esp             ), // [O][1]  PageGrain.ESP
            .o_status_erl        ( cp0_status_erl      ), // [O][1]  Status.ERL → u_immu/u_dmmu
            .o_kseg0_cacheable   ( cp0_kseg0_cacheable ), // [O][1] Config.K0 != 2 → u_immu/u_dmmu
            .o_user_mode         ( cp0_user_mode       ), // [O][1]  User mode → u_immu/u_dmmu, decode
            .o_status_cu         ( cp0_status_cu       ), // [O][3] Status.CU2, CU1, CU0 → decode
            .o_status_fr         ( cp0_status_fr       ), // [O][1] Status.FR → CP1
            .o_srs_css           ( srs_css             ), // [O][2] SRSCtl.CSS → u_registers
            .o_srs_pss           ( srs_pss             ), // [O][2] SRSCtl.PSS → u_registers, RDPGPR/WRPGPR
            .eic_ss              ( eic_ss              ), // [I][4] EIC shadow set → SRSCtl.EICSS
            .o_eic_local         ( eic_local           ), // [O][4] {PCI, TI, IP1, IP0} → the controller
            .o_eic_ack           ( eic_ack             ), // [O][1] EIC interrupt taken
            .o_hwrena            ( cp0_hwrena          ), // [O][4] HWREna → RDHWR decode
            .ll_paddr            ( 32'(ll_paddr_n)     ), // [I][32] Last LL's physical address, as of the next edge → LLAddr
            .o_watchlo           ( cp0_watchlo         ), // [O][32] WatchLo → watch compare
            .o_watchhi           ( cp0_watchhi         ), // [O][32] WatchHi → watch compare
            .o_exl_or_erl        ( cp0_exl_or_erl      ), // [O][1]  Status.EXL or ERL: defer a match
            .o_watch_deferred    ( cp0_watch_deferred  ), // [O][1]  Cause.WP, EXL = ERL = 0
            .watch_hit           ( watch_hit           ), // [I][3]  {I, R, W} matched → WatchHi status
            .watch_defer         ( watch_defer         )); // [I][1]  Match deferred → Cause.WP

            assign cp0_status_isc = 1'b0;
            assign cp0_status_swc = 1'b0;
            assign cp0_status_pz  = 1'b0;
        end
    endgenerate

    wire         cp1_lwc1_we    = ex_cp1_lwc1 && ex_mem_read && !memory_stall && !exception_taken;
    wire         cp1_core_en    = ex_cp1_en || ex_cp1_lwc1;
    wire         cp1_core_we    = ex_cp1_we || cp1_lwc1_we;
    // R3000A mode: a CTC1 that an interrupt stops writes nothing, as FCSR drives an interrupt:
    // one that cleared FCSR.Cause would drop IP5 before the handler read it (BUG-104). In
    // the MIPS32 mode it writes early and again after ERET, with the same result.
    wire         cp1_core_ctrl_we = ex_cp1_ctrl_we && !(R3000A && exception_req);
    wire [D-1:0] cp1_core_wdata = cp1_lwc1_we ? memory_read_data : ex_cp1_wdata;

    // CP1 outputs. With FPU_ENABLE = 0 nothing reads u_coprocessor_1, and every CP1 encoding
    // raises Coprocessor Unusable in RD. Its inputs are tied off too: the KEEP nets on its
    // arithmetic results (for the ML505's multicycle constraint) otherwise kept the FP
    // datapath through synthesis, about 17,000 LUTs in the PS1 (2026-12-23). With constant
    // inputs and nothing ever written, it folds to constants under the same names.
    wire [D-1:0] cp1_rdata_fpu, cp1_ctrl_rdata_fpu;
    wire [7:0]   cp1_fcc_fpu;
    wire         cp1_ready_fpu, cp1_hold_fpu, cp1_usable_fpu, cp1_fp_except_fpu, cp1_rd_wait_fpu;
    wire         cp1_fpa_int_fpu;
    assign cp1_rdata      = FPU_ENABLE ? cp1_rdata_fpu      : {D{1'b0}};
    assign cp1_rd_wait    = FPU_ENABLE ? cp1_rd_wait_fpu    : 1'b0;
    assign cp1_ctrl_rdata = FPU_ENABLE ? cp1_ctrl_rdata_fpu : {D{1'b0}};
    assign cp1_fcc        = FPU_ENABLE ? cp1_fcc_fpu        : 8'd0;
    assign cp1_ready      = FPU_ENABLE ? cp1_ready_fpu      : 1'b1;
    assign cp1_hold       = FPU_ENABLE ? cp1_hold_fpu       : 1'b0;
    assign cp1_usable     = FPU_ENABLE ? cp1_usable_fpu     : 1'b0;
    assign cp1_fp_except  = FPU_ENABLE ? cp1_fp_except_fpu  : 1'b0;
    assign cp1_fpa_int    = FPU_ENABLE ? cp1_fpa_int_fpu    : 1'b0;

    coprocessor_1
    #(  //--------------------------------------------//---------------------------------
        // Parameters                                 // Description(s)
        //--------------------------------------------//---------------------------------
        .D                   ( D                   ), // Data path width in bits
        .O                   ( O                   ), // FPR address width: 5 bits (no sel field)
        .R3000A              ( R3000A              ), // R3010 FPA behaviour
        .R2010               ( FPA_R2010           ), // ...or the R2010's
        .CMP_STAGE           ( FP_CMP_STAGE        ), // C.cond, ABS and NEG in two clocks
        .READ_STAGE          ( FP_CMP_STAGE && APIPE )) // MFC1's and SWC1's FPR read in RD
    u_coprocessor_1                                   //---------------------------------
    (   //--------------------------------------------//---------------------------------
        // Global Signals                             // Direction, Size & Description(s)
        //--------------------------------------------//---------------------------------
        .i_clk                 ( i_clk                 ), // [I][1] Core Clock
        .i_rst_n                ( i_rst_n                ), // [I][1] Asynchronous Reset, Active-Low
        //--------------------------------------------//---------------------------------
        // FPR Interface (MFC1 / MTC1)                // Direction, Size & Description(s)
        //--------------------------------------------//---------------------------------
        .cp1_en              ( FPU_ENABLE && cp1_core_en ), // [I][1] CP1 enable (COP1 + LWC1 writeback)
        .cp1_we              ( FPU_ENABLE && cp1_core_we ), // [I][1] FPR low-half write enable (MTC1/LWC1)
        .cp1_hi_we           ( FPU_ENABLE && ex_cp1_hi_we ), // [I][1] FPR upper-half write enable (MTHC1)
        .cp1_hi_read         ( FPU_ENABLE && ex_cp1_hi_read ), // [I][1] FPR upper-half read select (MFHC1)
        .cp1_addr            ( FPU_ENABLE ? ex_cp1_adr : {O{1'b0}} ), // [I][O] FPR address: instr[15:11] (fs)
        .cp1_wdata           ( FPU_ENABLE ? cp1_core_wdata : {D{1'b0}} ), // [I][D] FPR write data (GPR[rt] or memory)
        .cp1_rdata           ( cp1_rdata_fpu       ), // [O][D] FPR read data → write-back mux (MFC1)
        .cp1_rd_move         ( FPU_ENABLE && !ex_hold ), // [I][1] RD's instruction goes to EX
        .cp1_rd_addr         ( FPU_ENABLE ? cp1_rd_adr_n : {O{1'b0}} ), // [I][O] ...with this FPR address
        .cp1_rd_hi_read      ( FPU_ENABLE && rd_is_mfhc1 ), // [I][1] ...and MFHC1 select
        .cp1_ex_read         ( FPU_ENABLE && (ex_cp1_mfc || ex_cp1_swc1) ), // [I][1] EX reads an FPR
        .cp1_ex_wr_status    ( FPU_ENABLE && ex_cp0_we && (ex_cp0_adr == {5'd12, 3'd0}) ), // [I][1] EX writes Status, FR with it
        .cp1_rd_wait         ( cp1_rd_wait_fpu     ), // [O][1] cp1_rdata is read again in this clock
        .cp1_ready           ( cp1_ready_fpu       ), // [O][1] CP1 result ready
        .cp1_hold            ( cp1_hold_fpu        ), // [O][1] Hold the FP arithmetic op in EX
        .cp1_usable          ( cp1_usable_fpu      ), // [O][1] CP1 available (Status.CU1)
        //--------------------------------------------//---------------------------------
        // Control-Register Interface (CFC1 / CTC1)   // Direction, Size & Description(s)
        //--------------------------------------------//---------------------------------
        .cp1_ctrl_we         ( FPU_ENABLE && cp1_core_ctrl_we ), // [I][1] Ctrl-reg write enable (CTC1)
        .cp1_ctrl_addr       ( FPU_ENABLE ? ex_cp1_ctrl_adr : {O{1'b0}} ), // [I][O] Ctrl-reg address: instr[15:11] (fs)
        .cp1_ctrl_wdata      ( FPU_ENABLE ? ex_cp1_ctrl_wdata : {D{1'b0}} ), // [I][D] Ctrl-reg write data (GPR[rt])
        .cp1_ctrl_rdata      ( cp1_ctrl_rdata_fpu  ), // [O][D] Ctrl-reg read data → write-back (CFC1)
        //--------------------------------------------//---------------------------------
        // FP Arithmetic Interface                    // Direction, Size & Description(s)
        //--------------------------------------------//---------------------------------
        .cp1_fp_en           ( FPU_ENABLE && ex_fp_en ), // [I][1] FP arithmetic instruction enable
        .cp1_fp_first        ( FPU_ENABLE && ex_first ), // [I][1] First EX cycle of the instruction in EX
        .cp1_fp_op           ( FPU_ENABLE ? ex_fp_op : 4'd0 ), // [I][4] FP operation code
        .cp1_fp_fs           ( FPU_ENABLE ? ex_fp_fs : {O{1'b0}} ), // [I][O] Source FPR fs
        .cp1_fp_ft           ( FPU_ENABLE ? ex_fp_ft : {O{1'b0}} ), // [I][O] Source FPR ft
        .cp1_fp_fd           ( FPU_ENABLE ? ex_fp_fd : {O{1'b0}} ), // [I][O] Dest FPR fd
        .cp1_fp_cc           ( FPU_ENABLE ? ex_fp_cc : 3'd0 ), // [I][3] Condition code index
        .cp1_fp_cond         ( FPU_ENABLE ? ex_fp_cond : 4'd0 ), // [I][4] Condition type
        .cp1_fp_fmt_d        ( FPU_ENABLE && ex_fp_fmt_d ), // [I][1] R3000A: double operands
        .cp1_fp_res_d        ( FPU_ENABLE && ex_fp_res_d ), // [I][1] R3000A: double result
        .cp1_fcc             ( cp1_fcc_fpu         ), // [O][8] FCC[7:0] for BC1T/BC1F
        .cp1_fp_except       ( cp1_fp_except_fpu   ), // [O][1] Enabled FP exception
        .cp1_fpa_int         ( cp1_fpa_int_fpu     ), // [O][1] R3000A: FPA interrupt line
        .cp1_fr              ( FPU_ENABLE && cp0_status_fr ));// [I][1] Status.FR: FPR mode

    // ── Address translation ─────────────────────────────────────────────────────────────
    // R3000A mode (no TLB, as the PS1's CW33300): kuseg, kseg0 and kseg1 map to the low
    // 512 MB (physical = vaddr[28:0]), kseg2 is not translated. kuseg and kseg0 are
    // cacheable. In user mode (SR.KUc) an address at or above 0x80000000 is an address error.
    // With TLB_ENABLE, kuseg and kseg2 go through the R3000's TLB instead
    // (memory_management_unit_r3000, one TLB with a fetch and a data lookup).
    generate
        if (R3000A && TLB_ENABLE) begin : g_xlat_r3k_tlb
            memory_management_unit_r3000
            #(  //----------------------------------------//---------------------------------
                .A                   ( A                   )) // Address width
            u_mmu_r3000                                   //---------------------------------
            (   //----------------------------------------//---------------------------------
                .i_clk               ( i_clk               ), // [I][1] Core clock
                .i_rst_n             ( i_rst_n             ), // [I][1] Active-low reset
                .i_user              ( cp0_user_mode       ), // [I][1] SR.KUc
                .i_pid               ( r3k_entry_hi[11:6]  ), // [I][6] EntryHi.PID
                .i_vaddr             ( if_program_counter  ), // [I][A] Fetch address
                .i_paddr             ( if_phys_pc          ), // [O][A] Physical PC
                .i_cacheable         ( if_phys_cacheable   ), // [O][1] Cacheable
                .i_addr_error        ( i_addr_error        ), // [O][1] User fetch from kernel space
                .i_tlb_miss          ( i_tlb_miss          ), // [O][1] No entry
                .i_tlb_invalid       ( i_tlb_invalid       ), // [O][1] Entry with V clear
                .i_multi             ( i_tlb_multi         ), // [O][1] Two entries matched
                .d_vaddr             ( memory_address      ), // [I][A] Load/store address
                .d_valid             ( ex_mem_read | ex_mem_write ), // [I][1] Load or store in EX
                .d_store             ( ex_mem_write        ), // [I][1] Store
                .d_paddr             ( memory_phys_address ), // [O][A] Physical address
                .d_cacheable         ( memory_phys_cacheable ), // [O][1] Cacheable
                .d_addr_error        ( d_addr_error        ), // [O][1] User access to kernel space
                .d_tlb_miss          ( d_tlb_miss          ), // [O][1] No entry
                .d_tlb_invalid       ( d_tlb_invalid       ), // [O][1] Entry with V clear
                .d_tlb_modified      ( d_tlb_modified      ), // [O][1] Store, entry with D clear
                .d_multi             ( d_tlb_multi         ), // [O][1] Two entries matched
                .tlb_we              ( tlb_we_commit       ), // [I][1] TLBWI/TLBWR commits
                .tlb_windex          ( (ex_cp0_tlbop == TLBOP_WR) ? r3k_random : r3k_index ), // [I][6]
                .tlb_entry_hi        ( r3k_entry_hi        ), // [I][32] EntryHi
                .tlb_entry_lo        ( r3k_entry_lo        ), // [I][32] EntryLo
                .tlb_rindex          ( r3k_index           ), // [I][6] Index (TLBR)
                .tlb_read_hi         ( tlb_read_entry_hi   ), // [O][32] TLBR: EntryHi
                .tlb_read_lo         ( tlb_read_entry_lo0  ), // [O][32] TLBR: EntryLo
                .tlb_probe_hit       ( tlb_probe_hit       ), // [O][1] TLBP hit
                .tlb_probe_index     ( r3k_probe_index     )); // [O][6] TLBP index
            assign i_paddr_valid      = !i_addr_error && !i_tlb_miss && !i_tlb_invalid;
            assign d_paddr_valid      = !d_addr_error && !d_tlb_miss && !d_tlb_invalid && !d_tlb_modified;
            assign tlb_read_entry_lo1 = 32'd0;
            assign tlb_read_page_mask = 32'd0;
            assign tlb_wdup           = 1'b0;
            assign tlb_probe_index    = 5'd0;
        end else if (R3000A) begin : g_xlat_r3k
            assign i_tlb_multi     = 1'b0;
            assign d_tlb_multi     = 1'b0;
            assign r3k_probe_index = 6'd0;
            function automatic logic [A-1:0] r3k_phys(input logic [A-1:0] va);
                return (va[31:30] == 2'b11) ? va : {3'b000, va[28:0]};
            endfunction
            assign if_phys_pc            = r3k_phys(if_program_counter);
            assign i_paddr_valid         = !i_addr_error;
            assign i_addr_error          = cp0_user_mode && if_program_counter[31];
            assign if_phys_cacheable     = !if_program_counter[31] || (if_program_counter[31:29] == 3'b100);
            assign i_tlb_miss            = 1'b0;
            assign i_tlb_invalid         = 1'b0;
            assign memory_phys_address   = r3k_phys(memory_address);
            assign d_addr_error          = cp0_user_mode && memory_address[31];
            assign d_paddr_valid         = !d_addr_error;
            assign memory_phys_cacheable = !memory_address[31] || (memory_address[31:29] == 3'b100);
            assign d_tlb_miss            = 1'b0;
            assign d_tlb_invalid         = 1'b0;
            assign d_tlb_modified        = 1'b0;
            assign tlb_read_entry_hi     = 32'd0;
            assign tlb_read_entry_lo0    = 32'd0;
            assign tlb_read_entry_lo1    = 32'd0;
            assign tlb_read_page_mask    = 32'd0;
            assign tlb_wdup              = 1'b0;
            assign tlb_probe_hit         = 1'b0;
            assign tlb_probe_index       = 5'd0;
        end else begin : g_mmu
        // EJTAG dseg (0xFF20_0000-0xFF3F_FFFF, FEAT-086): unmapped and uncached in debug
        // mode, for fetches and (with Debug.LSNM = 0) loads and stores; kseg3 otherwise
        wire [A-1:0] x_i_paddr, x_d_paddr;
        wire         x_i_valid, x_i_aerr, x_i_cach, x_i_miss, x_i_inv;
        wire         x_d_valid, x_d_aerr, x_d_cach, x_d_miss, x_d_inv, x_d_mod;
        wire ej_i_dseg = EJ && cp0_debug_dm && (if_program_counter[31:21] == 11'h7F9);
        wire ej_d_dseg = EJ && cp0_debug_dm && !cp0_debug_lsnm && (memory_address[31:21] == 11'h7F9);
        assign if_phys_pc            = ej_i_dseg ? if_program_counter : x_i_paddr;
        assign i_paddr_valid         = ej_i_dseg || x_i_valid;
        assign i_addr_error          = !ej_i_dseg && x_i_aerr;
        assign if_phys_cacheable     = !ej_i_dseg && x_i_cach;
        assign i_tlb_miss            = !ej_i_dseg && x_i_miss;
        assign i_tlb_invalid         = !ej_i_dseg && x_i_inv;
        // {paddr, valid, address error, cacheable, miss, invalid, modified}
        wire [A+5:0] x_d_all = ej_d_dseg ? {memory_address, 6'b100000}
                             : {x_d_paddr, x_d_valid, x_d_aerr, x_d_cach, x_d_miss, x_d_inv, x_d_mod};
        wire [A+5:0] d_all;
        if (APIPE) begin : g_address_pipe
            // The answer to EX's address, one clock later; nothing counts before xl_done
            reg [A+5:0] r_d_all;
            always @(posedge i_clk) r_d_all <= x_d_all;
            assign d_all = {r_d_all[A+5:6], r_d_all[5] && xl_done, r_d_all[4] && xl_done, r_d_all[3],
                            r_d_all[2:0] & {3{xl_done}}};
        end else begin : g_no_address_pipe
            assign d_all = x_d_all;
        end
        assign {memory_phys_address, d_paddr_valid, d_addr_error, memory_phys_cacheable,
                d_tlb_miss, d_tlb_invalid, d_tlb_modified} = d_all;
        assign i_tlb_multi     = 1'b0;
        assign d_tlb_multi     = 1'b0;
        assign r3k_probe_index = 6'd0;
        // ── Instruction MMU ─────────────────────────────────────────────────────────────────
        // Translates the virtual PC to a physical address before instruction_memory sees it.
        // Direct-mapped regions (kseg0/kseg1) pass through combinationally; kuseg/kseg2/kseg3
        // require a TLB entry installed by the OS refill handler (kuseg is unmapped while
        // Status.ERL is set).
        // vaddr_valid is always 1 (the PC is always valid).
        // is_store is always 0 (instruction fetches are never stores).
        // tlb_modified is unused — the IMMU never generates a modified exception.
        memory_management_unit
        #(  //--------------------------------------------//---------------------------------
            // Parameters                                 // Description(s)
            //--------------------------------------------//---------------------------------
            .A                   ( A                   ), // Address width in bits
            .N                   ( N                   ), // TLB entry count (16)
            .SMALL_PAGES         ( SMALL_PAGES         ), // 1 KB pages
            .WRITE_PIPE          ( TWPIPE              ), // The write check is registered
            .ASID_PIPE           ( APIPE               )) // The entries' ASID matches are registered
        u_immu                                            //-----------------------------------
        (   //--------------------------------------------//---------------------------------
            // Global Signals                             // Direction, Size & Description(s)
            //--------------------------------------------//---------------------------------
            .i_clk                 ( i_clk                 ), // [I][1] Core Clock
            .i_rst_n                ( i_rst_n                ), // [I][1] Asynchronous Reset, Active-Low
            //--------------------------------------------//-----------------------------------
            // Translation Request                        // Direction, Size & Description(s)
            //--------------------------------------------//---------------------------------
            .vaddr               ( if_program_counter  ), // [I][A] Virtual PC (from u_program_counter)
            .vaddr_valid         ( 1'b1                ), // [I][1] Always valid — PC always present
            .is_store            ( 1'b0                ), // [I][1] Always 0 — instruction fetches are loads
            .i_erl               ( cp0_status_erl      ), // [I][1] Status.ERL: kuseg unmapped
            .i_kseg0_cacheable   ( cp0_kseg0_cacheable ), // [I][1] Config.K0 != 2
            .i_user              ( cp0_user_mode       ), // [I][1] User mode: kernel addresses fault
            .asid                ( tlb_asid            ), // [I][8] Current ASID (from CP0.EntryHi[7:0])
            .i_asid_we           ( tlb_asid_we         ), // [I][1] It changes at this clock edge
            .i_asid_d            ( tlb_asid_d          ), // [I][8] ...to this value
            .i_esp               ( tlb_esp             ), // [I][1] PageGrain.ESP
            //--------------------------------------------//---------------------------------
            // Translation Result                         // Direction, Size & Description(s)
            //--------------------------------------------//---------------------------------
            .paddr               ( x_i_paddr           ), // [O][A] Physical PC → u_instruction_memory
            .paddr_valid         ( x_i_valid           ), // [O][1] Translation succeeded
            .addr_error          ( x_i_aerr            ), // [O][1] User-mode fetch from a kernel address
            .paddr_cacheable     ( x_i_cach            ), // [O][1] kseg0 (K0 != 2), or mapped with C != 2
            .tlb_miss            ( x_i_miss            ), // [O][1] No TLB entry found
            .tlb_invalid         ( x_i_inv             ), // [O][1] TLB entry V=0
            .tlb_modified        (                     ), // [O][1] Unused — IMMU never stores
            .tlb_re              ( tlb_re              ), // [I][1] TLBR read request
            .tlb_probe           ( tlb_probe           ), // [I][1] TLBP probe request
            .tlb_read_entry_hi   ( tlb_read_entry_hi   ), // [O][32] TLBR → EntryHi
            .tlb_read_entry_lo0  ( tlb_read_entry_lo0  ), // [O][32] TLBR → EntryLo0
            .tlb_read_entry_lo1  ( tlb_read_entry_lo1  ), // [O][32] TLBR → EntryLo1
            .tlb_read_page_mask  ( tlb_read_page_mask  ), // [O][32] TLBR → PageMask
            .tlb_probe_hit       ( tlb_probe_hit       ), // [O][1] Probe hit
            .tlb_probe_index     ( tlb_probe_index     ), // [O][5] Probe matched index
            .o_tlb_wdup          ( tlb_wdup            ), // [O][1] Write would make two entries match
            //--------------------------------------------//---------------------------------
            // TLB Management (shared with u_dmmu)        // Direction, Size & Description(s)
            //--------------------------------------------//---------------------------------
            .tlb_we              ( tlb_we_commit       ), // [I][1] TLBWI/TLBWR commits
            .tlb_index           ( tlb_index           ), // [I][5] Entry index to write or read
            .tlb_entry_hi        ( tlb_entry_hi        ), // [I][32] CP0.EntryHi: VPN2, ASID
            .tlb_entry_lo0       ( tlb_entry_lo0       ), // [I][32] CP0.EntryLo0: even page
            .tlb_entry_lo1       ( tlb_entry_lo1       ), // [I][32] CP0.EntryLo1: odd page
            .tlb_page_mask       ( tlb_page_mask       ));// [I][32] CP0.PageMask

        // ── Data MMU ────────────────────────────────────────────────────────────────────────
        // Translates the effective data address to a physical address before data_memory.
        // The physical address is only used when memory_read or memory_write is asserted;
        // data_memory ignores HADDR when no transfer is active.
        memory_management_unit
        #(  //------------------------------------------//-----------------------------------
            // Parameters                               // Description(s)
            //------------------------------------------//-----------------------------------
            .A                  ( A                  ), // Address width in bits
            .N                  ( N                  ), // TLB entry count (16)
            .SMALL_PAGES        ( SMALL_PAGES        ), // 1 KB pages
            .ASID_PIPE          ( APIPE              )) // The entries' ASID matches are registered
        u_dmmu                                           //-----------------------------------
        (   //------------------------------------------//-----------------------------------
            // Global Signals                           // Direction, Size & Description(s)
            //------------------------------------------//-----------------------------------
            .i_clk                ( i_clk                ), // [I][1] Core Clock
            .i_rst_n               ( i_rst_n               ), // [I][1] Asynchronous Reset, Active-Low
            //------------------------------------------//-----------------------------------
            // Translation Request                      // Direction, Size & Description(s)
            //------------------------------------------//-----------------------------------
            .vaddr              ( memory_address     ), // [I][A] Virtual data address (GPR[rs]+offset)
            .vaddr_valid        ( ex_mem_read | ex_mem_write ), // [I][1] Load or store in EX
            .is_store           ( ex_mem_write       ), // [I][1] Store in EX: check D-bit; raise modified if clear
            .i_erl              ( cp0_status_erl     ), // [I][1] Status.ERL: kuseg unmapped
            .i_kseg0_cacheable  ( cp0_kseg0_cacheable ), // [I][1] Config.K0 != 2
            .i_user             ( cp0_user_mode      ), // [I][1] User mode: kernel addresses fault
            .asid               ( tlb_asid           ), // [I][8] Current ASID (from CP0.EntryHi[7:0])
            .i_asid_we          ( tlb_asid_we        ), // [I][1] It changes at this clock edge
            .i_asid_d           ( tlb_asid_d         ), // [I][8] ...to this value
            .i_esp              ( tlb_esp            ), // [I][1] PageGrain.ESP
            //------------------------------------------//-----------------------------------
            // Translation Result                       // Direction, Size & Description(s)
            //------------------------------------------//-----------------------------------
            .paddr              ( x_d_paddr          ), // [O][A] Physical address → u_data_memory
            .paddr_valid        ( x_d_valid          ), // [O][1] Translation succeeded: gates the access
            .addr_error         ( x_d_aerr           ), // [O][1] User-mode access to a kernel address
            .paddr_cacheable    ( x_d_cach           ), // [O][1] kseg0 (K0 != 2), or mapped with C != 2
            .tlb_miss           ( x_d_miss           ), // [O][1] No TLB entry
            .tlb_invalid        ( x_d_inv            ), // [O][1] TLB entry V=0
            .tlb_modified       ( x_d_mod            ), // [O][1] Store to D=0 page
            .tlb_re             ( tlb_re             ), // [I][1] TLBR read request
            .tlb_probe          ( tlb_probe          ), // [I][1] TLBP probe request
            .tlb_read_entry_hi  (                   ), // [O][32] Unused (same TLB contents as IMMU)
            .tlb_read_entry_lo0 (                   ), // [O][32] Unused (same TLB contents as IMMU)
            .tlb_read_entry_lo1 (                   ), // [O][32] Unused (same TLB contents as IMMU)
            .tlb_read_page_mask (                   ), // [O][32] Unused (same TLB contents as IMMU)
            .tlb_probe_hit      (                   ), // [O][1] Unused (IMMU copy consumed)
            .tlb_probe_index    (                   ), // [O][5] Unused (IMMU copy consumed)
            .o_tlb_wdup         (                   ), // [O][1] Unused (IMMU copy consumed)
            //------------------------------------------//-----------------------------------
            // TLB Management (shared with u_immu)      // Direction, Size & Description(s)
            //------------------------------------------//-----------------------------------
            .tlb_we             ( tlb_we_commit      ), // [I][1] TLBWI/TLBWR commits
            .tlb_index          ( tlb_index          ), // [I][5] Entry index to write or read
            .tlb_entry_hi       ( tlb_entry_hi       ), // [I][32] CP0.EntryHi: VPN2, ASID
            .tlb_entry_lo0      ( tlb_entry_lo0      ), // [I][32] CP0.EntryLo0: even page
            .tlb_entry_lo1      ( tlb_entry_lo1      ), // [I][32] CP0.EntryLo1: odd page
            .tlb_page_mask      ( tlb_page_mask      ));// [I][32] CP0.PageMask

        end
    endgenerate

    // ── Trace taps (read hierarchically by instruction-trace benches) ───────────────────
    // An instruction retires as it leaves EX, or when it raises an exception there; one
    // that an interrupt kills in EX does not (it runs again after the handler). Nothing
    // drives an output from these, so synthesis removes them.
    wire         trace_retire    = ex_valid && ((!ex_hold && !exception_req)
                                                    || (exception_req && !exc_int && !exc_nmi && !exc_srst));
    wire [A-1:0] trace_pc        = ex_pc;
    wire [D-1:0] trace_instr     = ex_instruction;
    wire         trace_exception = exception_req;
    wire [O-1:0] trace_rf_index;
    wire [D-1:0] trace_rf_value;
    generate
        if (LOAD_SLOT) begin : g_trace_slot
`ifndef SYNTHESIS
            // The register writes in program order: a slot load's is held, and those after
            // it with it, until its value arrives. One leaves the queue per cycle.
            localparam int TQ = 512;
            logic [O-1:0] tq_adr [TQ];
            logic [D-1:0] tq_dat [TQ];
            logic         tq_rdy [TQ];
            int unsigned  tq_hd = 0, tq_tl = 0, tq_wait = 0;
            bit           tq_waiting = 1'b0;
            wire          tq_pop = (tq_hd != tq_tl) && tq_rdy[tq_hd % TQ];
            assign trace_rf_index = tq_pop ? tq_adr[tq_hd % TQ] : {O{1'b0}};
            assign trace_rf_value = tq_pop ? tq_dat[tq_hd % TQ] : {D{1'b0}};
            always @(posedge i_clk) if (i_rst_n) begin
                if (tq_waiting && sl_done) begin
                    tq_dat[tq_wait % TQ] <= sl_data;
                    tq_rdy[tq_wait % TQ] <= 1'b1;
                    tq_waiting <= 1'b0;
                end
                if (tq_pop) tq_hd <= tq_hd + 1;
                if (sl_acc && (wb_c_adr != {O{1'b0}})) begin
                    if (tq_waiting && !sl_done) $error("mips32_1: trace queue: two slot loads wait");
                    tq_adr[tq_tl % TQ] <= wb_c_adr;
                    tq_rdy[tq_tl % TQ] <= 1'b0;
                    tq_wait    <= tq_tl;
                    tq_waiting <= 1'b1;
                    tq_tl      <= tq_tl + 1;
                end else if (r3k_trace_val && (wb_c_adr != {O{1'b0}})) begin
                    tq_adr[tq_tl % TQ] <= wb_c_adr;
                    tq_dat[tq_tl % TQ] <= wb_c_dat;
                    tq_rdy[tq_tl % TQ] <= 1'b1;
                    tq_tl      <= tq_tl + 1;
                end
                if (tq_tl - tq_hd >= TQ - 1) $error("mips32_1: trace queue overflow");
            end
`else
            assign trace_rf_index = {O{1'b0}};
            assign trace_rf_value = {D{1'b0}};
`endif
        end else begin : g_trace
            assign trace_rf_index = r3k_trace_val ? wb_c_adr : {O{1'b0}};
            assign trace_rf_value = wb_c_dat;
        end
    endgenerate

    // NOTE: A dedicated WriteBack pipeline stage is not instantiated here.
    //       The MemToReg mux (wb_c_dat select) is implemented as a combinational
    //       assign above.  A registered WB stage would be needed if wb_c_sel needs
    //       to be narrowed per load width (LB/LH) or if forwarding paths are added.

    // NOTE: TLB exception signals are wired into the EX-stage priority encoder and
    //       feed CP0.Cause/BadVAddr/EPC with refill selection for miss classes.

endmodule : mips32_1
`default_nettype wire
