
//---------------------------------------------------------------------------------------
// Licensing:       It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under
//                  Creative Commons Attribution 4.0 International
// Company:         It's All Digital To Me
// Engineer:        Kyle D. Gilsdorf
// Module Name:     memory_management_unit
// Description:     MIPS32 Memory Management Unit (MMU)
//
// OVERVIEW
//   The MMU translates 32-bit virtual addresses to 32-bit physical addresses.
//   It is instantiated twice in mips32_1:
//
//     u_immu — translates instruction fetch addresses (PC → i_HADDR)
//     u_dmmu — translates data load/store addresses  (EA → d_HADDR)
//
//   Both instances share the same CP0 TLB management signals so their internal
//   TLB arrays are always written in lockstep.
//
//   The TLB is SOFTWARE-MANAGED.  On a TLB miss the hardware raises tlb_miss
//   and halts.  The OS TLB-refill handler installs the missing entry via
//   TLBWI or TLBWR, then returns with ERET.  The CPU retries the access.
//
//═══════════════════════════════════════════════════════════════════════════════════════
// TOP-LEVEL BLOCK DIAGRAM
//                              ┌─────────────────────────────────────────────┐
//                              │                    mmu                      │
//                              │                                             │
//   vaddr[31:0] ───────────────┼──┬────────────────────────────────────┐     │
//                              │  │  Segment Decode (vaddr[31:29])     │     │
//   vaddr_valid ───────────────┼──┤                                    │     │
//                              │  │  3'b100 ─► kseg0 (unmapped)        │     │
//   is_store ──────────────────┼──┤  3'b101 ─► kseg1 (unmapped)        │     │
//                              │  │  other  ─► TLB lookup path         │     │
//   asid[5:0] ─────────────────┼──┤                                    │     │
//                              │  └─────────────────────┬──────────────┘     │
//                              │                        │                    │
//                              │      ┌─────────────────▼────────────────┐   │
//                              │      │       TLB Array (N entries)      │   │
//                              │      │                                  │   │
//                              │      │  ┌──────┬──────┬──────┬───┬───┐  │   │
//                              │      │  │ VPN  │ PID  │ PFN  │ V │ D │  │   │
//                              │      │  ├──────┼──────┼──────┼───┼───┤  │   │
//                              │      │  │  0   │      │      │   │   │  │   │
//                              │      │  │  1   │      │      │   │   │  │   │
//                              │      │  │  …   │      │      │   │   │  │   │
//                              │      │  │ N-1  │      │      │   │   │  │   │
//                              │      │  └──────┴──────┴──────┴───┴───┘  │   │
//                              │      │   Fully-Associative CAM Lookup   │   │
//                              │      │   hit, hit_pfn, hit_v, hit_d     │   │
//                              │      └─────────────────┬────────────────┘   │
//                              │                        │                    │
//                              │      ┌─────────────────▼────────────────┐   │
//                              │      │     Translation Result Mux       │   │
//                              │      │                                  │   │
//                              │      │  kseg0  → {1'b0, vaddr[30:0]}    │   │
//                              │      │  kseg1  → {3'b0, vaddr[28:0]}    │   │
//                              │      │  mapped → {hit_pfn,vaddr[11:0]}  │   │
//                              │      └──────┬───────────────┬───────────┘   │
//                              │             │               │               │
//   paddr[31:0] ───────────────┼─────────────┘               │               │
//   paddr_valid ───────────────┼─────────────────────────────┘               │
//   tlb_miss ──────────────────┼─────── raised when no TLB entry matches     │
//   tlb_invalid ───────────────┼─────── raised when V=0 in matched entry     │
//   tlb_modified ──────────────┼─────── raised on store to D=0 page          │
//                              │                                             │
//   ─ ─ ─ ─ CP0 TLB Management (TLBWI / TLBWR) ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ ─ │
//                              │                                             │
//   tlb_we ────────────────────┼──┐                                          │
//   tlb_index[4:0] ────────────┼──┤  synchronous write to TLB array          │
//   tlb_entry_hi[31:0] ────────┼──┤  on posedge i_clk when tlb_we=1            │
//   tlb_entry_lo[31:0] ────────┼──┘                                          │
//                              │                                             │
//                              └─────────────────────────────────────────────┘

//═══════════════════════════════════════════════════════════════════════════════════════
// MIPS32 VIRTUAL ADDRESS SPACE
//   Virtual                                             Physical
//   ┌───────────────────┐                                ┌──────────────────┐
//   │   0xFFFF_FFFF     │──┐                             │   0x1FFF_FFFF    │
//   │                   │  │                             │                  │
//   │      kseg3        │  │  Kernel Mapped (TLB)        │     (varies)     │
//   │  0xE000_0000      │  │  Cacheable                  │                  │
//   ├───────────────────┤  │                             ├──────────────────┤
//   │   0xDFFF_FFFF     │  │  Supervisor Mapped (TLB)    │                  │
//   │      sseg         │  │  Cacheable                  │                  │
//   │  0xC000_0000      │  │                             │                  │
//   ├───────────────────┤  │                             ├──────────────────┤
//   │   0xBFFF_FFFF     │  │                             │   0x1FFF_FFFF    │
//   │      kseg1        │──┼──► strip vaddr[31:29] ─────►│                  │
//   │  Unmapped Uncached│  │   {3'b0, vaddr[28:0]}       │   0x0000_0000    │
//   │  0xA000_0000      │  │                             ├──────────────────┤
//   ├───────────────────┤  │                             │   0x1FFF_FFFF    │
//   │   0x9FFF_FFFF     │  │                             │                  │
//   │      kseg0        │──┼──► strip vaddr[31] ────────►│                  │
//   │  Unmapped Cached  │  │   {1'b0, vaddr[30:0]}       │   0x0000_0000    │
//   │  0x8000_0000      │  │                             ├──────────────────┤
//   ├───────────────────┤  │                             │                  │
//   │   0x7FFF_FFFF     │  │                             │    TLB maps      │
//   │                   │  │                             │  to anywhere in  │
//   │      kuseg        │──┼──► TLB Lookup ─────────────►│  physical space  │
//   │   User Mapped     │  │                             │                  │
//   │  Cacheable        │  │                             │                  │
//   │  0x0000_0000      │  │                             │   0x0000_0000    │
//   └───────────────────┘  │                             └──────────────────┘
//                          │
//                    vaddr[31:29]
//                    selects region
//
//═══════════════════════════════════════════════════════════════════════════════════════
// VIRTUAL ADDRESS BIT FIELD LAYOUT
//
//   31      29 28                  12 11          0
//   ┌─────────┬──────────────────────┬────────────┐
//   │ seg[2:0]│     VPN[19:0]        │ offset[11:0│
//   └─────────┴──────────────────────┴────────────┘
//       3 bits         20 bits            12 bits
//
//   seg[2:0]  — Selects address region (see table below)
//   VPN[19:0] — Virtual Page Number: index into TLB for mapped regions
//   offset    — Page offset (bits [11:0] always pass through unchanged)
//
//   Segment Decode Table:
//   ┌─────────┬────────────────┬────────────────────────────────────────────┐
//   │ seg[2:0]│ Region         │ Translation                                │
//   ├─────────┼────────────────┼────────────────────────────────────────────┤
//   │ 3'b000  │ kuseg (user)   │ TLB lookup — maps 0x0000_0000..0x7FFF_FFFF│
//   │ 3'b001  │ kuseg (user)   │ TLB lookup                                 │
//   │ 3'b010  │ kuseg (user)   │ TLB lookup                                 │
//   │ 3'b011  │ kuseg (user)   │ TLB lookup                                 │
//   │ 3'b100  │ kseg0          │ Direct: paddr = {1'b0,  vaddr[30:0]}       │
//   │ 3'b101  │ kseg1          │ Direct: paddr = {3'b0,  vaddr[28:0]}       │
//   │ 3'b110  │ sseg/kseg2     │ TLB lookup                                 │
//   │ 3'b111  │ kseg3          │ TLB lookup                                 │
//   └─────────┴────────────────┴────────────────────────────────────────────┘
//   While Status.ERL is set (i_erl, set at reset), kuseg is not looked up:
//   paddr = vaddr, uncached, and no TLB exception is raised.
//
//═══════════════════════════════════════════════════════════════════════════════════════
// CP0 REGISTER FORMATS (TLB-RELATED)
//
//   CP0.EntryHi  (register 10) — loaded by OS before TLBWI/TLBWR; also written
//                                on a TLB miss to record the failing VPN+ASID.
//
//   31          12 11        6 5          0
//   ┌─────────────┬───────────┬────────────┐
//   │  VPN[19:0]  │ ASID[5:0] │  zero      │
//   └─────────────┴───────────┴────────────┘
//
//   CP0.EntryLo0 (register  2) — page descriptor written by OS for TLB entry.
//   CP0.EntryLo1 (register  3) — second page of a pair (not used in this MMU).
//
//   31          12 11 10  9  8  7          0
//   ┌─────────────┬───┬──┬──┬──┬────────────┐
//   │  PFN[19:0]  │ N │ D│ V│ G│  zero      │
//   └─────────────┴───┴──┴──┴──┴────────────┘
//
//   Bit fields:
//     N — Non-cacheable (1 = bypass cache)
//     D — Dirty (1 = page is writable; 0 = write raises TLB-Modified exception)
//     V — Valid  (1 = entry is usable; 0 = access raises TLB-Invalid exception)
//     G — Global (1 = ASID is ignored during lookup; page is shared across processes)
//
//   CP0.Index    (register  0) — index used by TLBWI; P bit set on TLBP miss.
//
//   31 30       14 13        8 7           0
//   ┌──┬──────────┬───────────┬─────────────┐
//   │P │  zero    │ INDEX[5:0]│    zero     │
//   └──┴──────────┴───────────┴─────────────┘
//
//   CP0.Random   (register  1) — auto-decrements each cycle; used by TLBWR.
//
//   31          14 13        8 7           0
//   ┌─────────────┬───────────┬─────────────┐
//   │    zero     │RANDOM[5:0]│    zero     │
//   └─────────────┴───────────┴─────────────┘
//
//═══════════════════════════════════════════════════════════════════════════════════════
// TLB ENTRY INTERNAL LAYOUT (per row in the array)
//
//   Each TLB entry is stored as separate arrays of fields (SoA layout).
//   This maps cleanly to flip-flops and avoids wide packed buses.
//
//   ┌─────────────────────────────────────────────────────────────────────────────┐
//   │ Entry i                                                                     │
//   │                                                                             │
//   │  TAG (used for matching)            DATA (returned on hit)                  │
//   │  ┌──────────────────┐               ┌──────────────────┐                    │
//   │  │ tlb_vpn[i][19:0] │ ◄─ EntryHi    │ tlb_pfn[i][19:0] │ ◄─ EntryLo[31:12]  │
//   │  │ tlb_pid[i][ 5:0] │   [31:12]     │ tlb_v[i]         │ ◄─ EntryLo[9]      │
//   │  │ tlb_g[i]         │ ◄─ EntryLo    │ tlb_d[i]         │ ◄─ EntryLo[10]     │
//   │  │ tlb_valid[i]     │   [8]         └──────────────────┘                    │
//   │  └──────────────────┘                                                       │
//   │                                                                             │
//   │  Match condition:                                                           │
//   │    tlb_valid[i]  AND                                                        │
//   │    tlb_vpn[i] == vaddr[31:12]  AND                                          │
//   │    (tlb_g[i] OR tlb_pid[i] == asid)                                         │
//   └─────────────────────────────────────────────────────────────────────────────┘
//
//   Note: tlb_valid is the hardware "entry is populated" bit.  It is distinct
//   from tlb_v (the architectural Valid bit in EntryLo).  tlb_valid is cleared
//   only at reset; tlb_v is controlled by the OS via MTC0 EntryLo + TLBWI/TLBWR.
//
//═══════════════════════════════════════════════════════════════════════════════════════
// TRANSLATION FLOW
//
//                      ┌─────────────────┐
//                      │  vaddr_valid ?  │
//                      └───────┬─────────┘
//                    No        │ Yes
//          paddr_valid=0 ◄─────┤
//                              │
//                      ┌───────▼─────────┐
//                      │ vaddr[31:29] == │
//                      │    3'b100?      │  (kseg0)
//                      └───────┬─────────┘
//                    Yes       │ No
//   paddr={0,vaddr[30:0]} ◄────┤
//   paddr_valid=1              │
//                      ┌───────▼─────────┐
//                      │ vaddr[31:29] == │
//                      │    3'b101?      │  (kseg1)
//                      └───────┬─────────┘
//                    Yes       │ No
//  paddr={0,0,0,vaddr[28:0]}◄──┤
//  paddr_valid=1               │
//                      ┌───────▼──────────────────────────────────┐
//                      │            TLB Lookup                    │
//                      │  for i in 0..N-1:                        │
//                      │    if valid[i] AND vpn[i]==vaddr[31:12]  │
//                      │       AND (g[i] OR pid[i]==asid): HIT    │
//                      └───────┬──────────────────────────────────┘
//                     Miss     │ Hit
//   tlb_miss=1 ◄───────────────┤
//   paddr_valid=0              │
//                      ┌───────▼──────────┐
//                      │  hit_v == 1 ?    │
//                      └───────┬──────────┘
//                    No        │ Yes
//   tlb_invalid=1 ◄────────────┤
//   paddr_valid=0              │
//                      ┌───────▼──────────┐
//                      │  is_store AND    │
//                      │   hit_d == 0 ?   │
//                      └───────┬──────────┘
//                    Yes       │ No
//  tlb_modified=1 ◄────────────┤
//  paddr_valid=0               │
//                      paddr = {hit_pfn, vaddr[11:0]}
//                      paddr_valid = 1
//
//═══════════════════════════════════════════════════════════════════════════════════════
// PHYSICAL ADDRESS CONSTRUCTION
//
//   For mapped regions, the physical address is assembled from:
//
//    hit_pfn (from TLB)         vaddr offset (unchanged)
//   ┌──────────────────────┬──────────────────────┐
//   │  hit_pfn[19:0]       │    vaddr[11:0]       │
//   └──────────────────────┴──────────────────────┘
//   31                    12 11                   0
//
//   For kseg0:
//   ┌─┬─────────────────────────────────────────┐
//   │0│         vaddr[30:0]                     │
//   └─┴─────────────────────────────────────────┘
//   31 30                                         0
//
//   For kseg1:
//   ┌─────┬───────────────────────────────────────┐
//   │ 000 │         vaddr[28:0]                   │
//   └─────┴───────────────────────────────────────┘
//   31  29 28                                      0
//
//═══════════════════════════════════════════════════════════════════════════════════════
// TLB WRITE SEQUENCE (TLBWI)
//
//   The OS installs a TLB entry with the following instruction sequence.
//   Each instruction occupies one pipeline stage per clock cycle.
//
//   Assembly:           MTC0 t0, EntryHi    MTC0 t1, EntryLo0    TLBWI
//                       ─────────────────   ──────────────────   ─────
//              i_clk   ─┐ ┌─┐ ┌─┐ ┌─┐ ┌─┐    ┌─┐ ┌─┐ ┌─┐ ┌─┐   ┌─┐ ┌─┐
//                     └─┘ └─┘ └─┘ └─┘ └─   ┘ └─┘ └─┘ └─┘ └─  ┘ └─┘ └
//
//    EX stage:         [  MTC0 EntryHi  ]   [ MTC0 EntryLo0 ]   [  TLBWI  ]
//    cp0_en:            1                    1                    1
//    cp0_we:            1 (MTC0)             1 (MTC0)             0
//    cp0_tlbop:         2'b00                2'b00                2'b01
//
//    cp0_regs[EntryHi]  ─── written ──────►  stable ─────────►  stable
//    cp0_regs[EntryLo0] ─── stable ──────►  written ──────────►  stable
//
//    tlb_we:            0                    0                    1 ◄── pulse
//    tlb_index:         —                    —                    Index[13:8]
//    tlb_entry_hi:      —                    —                    cp0_regs[10]
//    tlb_entry_lo:      —                    —                    cp0_regs[2]
//
//    MMU TLB:           unchanged            unchanged            written ◄──
//
//   The one-cycle tlb_we pulse is combinational (cp0_en & tlbop!=0), so
//   the TLB write happens on the same posedge where TLBWI is in the EX stage.
//   By that point cp0_regs[EntryHi] and cp0_regs[EntryLo0] already hold the
//   values written by the preceding MTC0 instructions.

//
//
//---------------------------------------------------------------------------------------
`default_nettype wire
import math_common_pkg::clog2;
module memory_management_unit
#(  //-----------------------------------//----------------------------------------------
    // Parameter(s)                      // Descriptions
    //-----------------------------------//----------------------------------------------
    parameter int A = 32,                // Address width in bits (must be 32 for MIPS32)
    //   N — Number of TLB entries.  MIPS32 requires at least 1; real CPUs use 16–64.
    //       A larger N reduces TLB miss rate but increases area and lookup latency.
    //       N must be ≤ 64 (tlb_index is 5 bits, allowing 0–31 directly; extend
    //       tlb_index width in the port list if N > 32).
    //
    //       Typical values and their trade-offs:
    //       ┌──────┬────────────────────────────────────────────────────────────────┐
    //       │  N   │ Notes                                                          │
    //       ├──────┼────────────────────────────────────────────────────────────────┤
    //       │   4  │ Minimum viable; only useful for bare-metal test programs       │
    //       │  16  │ Default — reasonable for simple OS kernels                     │
    //       │  32  │ MIPS R4000 had 48; R3000 had 64                                │
    //       │  64  │ Requires tlb_index widened to 6 bits                           │
    //       └──────┴────────────────────────────────────────────────────────────────┘
    parameter int N = 16                 // TLB entry count (must be <= 64)
)  (//-----------------------------------//----------------------------------------------
    // Global Signals                    // Descriptions
    //-----------------------------------//----------------------------------------------
    input  wire          i_clk,            // Core clock
    input  wire          i_rst_n,           // Active-low asynchronous reset
    //-----------------------------------//----------------------------------------------
    // Translation Request               // Descriptions
    //-----------------------------------//----------------------------------------------
    //  Presented combinationally each cycle.  paddr and the exception signals
    //  are valid in the same cycle as vaddr (purely combinational path).
    //  The caller must gate vaddr_valid to avoid spurious exception signals when
    //  there is no active memory operation.
    input  wire  [A-1:0] vaddr,          // Virtual address to translate
    input  wire          vaddr_valid,    // 1 = valid request this cycle
    input  wire          is_store,       // 1 = store operation (enables dirty-bit check)
    input  wire          i_erl,          // CP0 Status.ERL: kuseg unmapped and uncached
    input  wire          i_kseg0_cacheable, // CP0 Config.K0 != 2: kseg0 is cacheable (FEAT-044)
    input  wire          i_user,         // CP0 user mode: kseg0-kseg3 are an address error (BUG-055)
    //-----------------------------------//----------------------------------------------
    // Current Process ASID              // Descriptions
    //-----------------------------------//----------------------------------------------
    //  Driven by CP0.EntryHi[11:6].  Updated by the OS on every context switch
    //  via MTC0 EntryHi.  The MMU compares this against tlb_pid[i] for each entry
    //  unless the Global bit overrides (G=1 means any ASID matches).
    //-----------------------------------//----------------------------------------------
    input  wire  [  5:0] asid,           // Address Space ID from CP0.EntryHi[11:6]
    //-----------------------------------//----------------------------------------------
    // Translation Result                // Descriptions
    //-----------------------------------//----------------------------------------------
    output logic [A-1:0] paddr,          // Physical address (valid when paddr_valid=1)
    output logic         paddr_valid,    // 1 = paddr is valid; 0 = exception raised
    output logic         paddr_cacheable,// 1 = cacheable: kseg0, or a mapped page with N=0
    //-----------------------------------//----------------------------------------------
    // Exception Outputs                 // Descriptions
    //-----------------------------------//----------------------------------------------
    //  At most one of these is asserted per cycle.  All are 0 for direct-mapped
    //  regions (kseg0 / kseg1) regardless of TLB contents.
    output logic        addr_error,      // User-mode access to a kernel address (0x8000_0000 up)
    output logic        tlb_miss,        // No matching TLB entry (VPN+ASID not found)
    output logic        tlb_invalid,     // Entry found but V=0 (page not present)
    output logic        tlb_modified,    // Store to page with D=0 (write-protected)
    input  wire         tlb_re,          // TLBR read request for tlb_index
    input  wire         tlb_probe,       // TLBP probe request using tlb_entry_hi as key
    output logic [31:0] tlb_read_entry_hi,// Readback entry-hi for TLBR
    output logic [31:0] tlb_read_entry_lo,// Readback entry-lo for TLBR
    output logic        tlb_probe_hit,   // Probe hit flag
    output logic [ 4:0] tlb_probe_index, // Probe matched index
    //-----------------------------------//----------------------------------------------
    // TLB Management from CP0           // Descriptions
    //-----------------------------------//----------------------------------------------
    //  Driven by coprocessor_0 when a TLBWI or TLBWR instruction is in the EX
    //  stage.  tlb_we is a one-cycle pulse; the entry fields come directly from
    //  CP0 registers EntryHi and EntryLo0 which were committed by earlier MTC0s.
    input  wire         tlb_we,          // Write-enable pulse (1 cycle, from CP0)
    input  wire  [ 4:0] tlb_index,       // Destination entry index (0 .. N-1)
    input  wire  [31:0] tlb_entry_hi,    // CP0.EntryHi  — VPN[31:12] + ASID[11:6]
    input  wire  [31:0] tlb_entry_lo     // CP0.EntryLo0 — PFN[31:12] + N/D/V/G[11:8]
);



    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    // TLB STORAGE ARRAYS
    logic [19:0] tlb_vpn   [0:N-1];  // Virtual Page Number  (EntryHi[31:12])
    logic [ 5:0] tlb_pid   [0:N-1];  // Process ID / ASID    (EntryHi[11:6])
    logic        tlb_g     [0:N-1];  // Global bit           (EntryLo[8])
    logic [19:0] tlb_pfn   [0:N-1];  // Physical Frame Number(EntryLo[31:12])
    logic        tlb_v     [0:N-1];  // Valid bit            (EntryLo[9])
    logic        tlb_d     [0:N-1];  // Dirty bit            (EntryLo[10])
    logic        tlb_n     [0:N-1];  // Non-cacheable bit    (EntryLo[11])
    logic        tlb_valid [0:N-1];  // Entry is populated (hardware-only, not arch.)

    // TLB LOOKUP (fully-associative CAM, combinational)
    logic        hit;                           // at least one entry matched
    logic [19:0] hit_pfn;                       // PFN from the matching entry
    logic        hit_v;                         // Valid bit from the matching entry
    logic        hit_d;                         // Dirty bit from the matching entry
    logic        hit_n;                         // Non-cacheable bit from the matching entry
    localparam int TLB_IW = (N <= 1) ? 1 : clog2(N);
    logic [TLB_IW-1:0] tlb_index_narrow;
    logic [N-1:0] hit_match;
    logic [N-1:0][19:0] hit_pfn_masked;
    logic [N-1:0] hit_v_masked;
    logic [N-1:0] hit_d_masked;
    logic [N-1:0] hit_n_masked;


    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    // TRANSLATION RESULT MUX (combinational)
    //   Three possible outcomes, selected by vaddr[31:29]:
    //   1. kseg0 (3'b100):
    //        Physical = { 1'b0, vaddr[30:0] }      — zero bit 31
    //        Bypass cache = NO  (cached access)
    //        paddr_valid = 1 always (no TLB needed)
    //   2. kseg1 (3'b101):
    //        Physical = { 3'b000, vaddr[28:0] }     — zero bits [31:29]
    //        Bypass cache = YES (uncached: peripherals, ROM)
    //        paddr_valid = 1 always (no TLB needed)
    //   3. kuseg (vaddr[31] = 0) while Status.ERL is set (i_erl):
    //        paddr = vaddr, uncached, no TLB lookup (MIPS32 PRA §4.3.3).  Status.ERL
    //        is set at reset, so boot code reaches kuseg before any TLB entry exists.
    //   4. TLB-mapped (all other segments):
    //        Perform lookup → check exceptions → assemble paddr from hit_pfn.
    //
    //   Exception priority (TLB-mapped only, checked in order):
    //     tlb_miss     — checked first  (no entry found)
    //     tlb_invalid  — checked second (entry found, V=0)
    //     tlb_modified — checked third  (store to D=0 page)
    always_comb begin
        // Safe defaults — override below
        paddr        = '0;
        paddr_valid  = 1'b0;
        paddr_cacheable = 1'b0;
        addr_error   = 1'b0;
        tlb_miss     = 1'b0;
        tlb_invalid  = 1'b0;
        tlb_modified = 1'b0;

        if (!vaddr_valid) begin
            paddr_valid = 1'b0;  // No request — all outputs are don't-care
        end else if (i_user && vaddr[31]) begin
            // User mode reaches only kuseg (MIPS32 PRA 4.3): any other address is an
            // address error, ahead of the TLB, and nothing is translated (BUG-055).
            addr_error  = 1'b1;
            paddr_valid = 1'b0;
        end else begin

            case (vaddr[31:29])

                //----------------------------------------------------------------------
                // kseg0 — Kernel Unmapped Cached
                //   Virtual range:  0x8000_0000 .. 0x9FFF_FFFF
                //   Physical range: 0x0000_0000 .. 0x1FFF_FFFF
                //   Mapping:        strip bit 31 (zero it out)
                //   Cache policy:   Config.K0 (i_kseg0_cacheable): cached unless K0 = 2
                //----------------------------------------------------------------------
                3'b100: begin
                    paddr       = {1'b0, vaddr[30:0]};
                    paddr_valid = 1'b1;
                    paddr_cacheable = i_kseg0_cacheable;  // Config.K0 (FEAT-044)
                end

                //----------------------------------------------------------------------
                // kseg1 — Kernel Unmapped Uncached
                //   Virtual range:  0xA000_0000 .. 0xBFFF_FFFF
                //   Physical range: 0x0000_0000 .. 0x1FFF_FFFF  (same as kseg0!)
                //   Mapping:        strip bits [31:29] (zero the top 3 bits)
                //   Cache policy:   uncached — used for MMIO, ROM boot vectors
                //----------------------------------------------------------------------
                3'b101: begin
                    paddr       = {{3{1'b0}}, vaddr[28:0]};
                    paddr_valid = 1'b1;
                end

                //----------------------------------------------------------------------
                // All mapped regions (kuseg / kseg2 / kseg3):
                //   kuseg: 0x0000_0000 .. 0x7FFF_FFFF  — user space
                //   kseg2: 0xC000_0000 .. 0xDFFF_FFFF  — kernel mapped
                //   kseg3: 0xE000_0000 .. 0xFFFF_FFFF  — kernel mapped
                //
                //   All require a TLB entry installed by the OS.
                //   Check exceptions in priority order before assembling paddr.
                //----------------------------------------------------------------------
                // EXCEPTION OUTPUTS
                //
                //   Three exception conditions can be raised by the MMU for TLB-mapped regions.
                //   These are mutually exclusive and are checked in priority order.
                //
                // ┌──────────────┬────────────────────────────────────────────────────────────┐
                // │ Signal       │ Meaning                                                    │
                // ├──────────────┼────────────────────────────────────────────────────────────┤
                // │ tlb_miss     │ No TLB entry matched (VPN+ASID not found).                 │
                // │              │ OS refill handler must install the entry and retry.        │
                // │              │ Exception vector: 0x8000_0100 (or 0xBFC0_0200 if BEV=1)    │
                // ├──────────────┼────────────────────────────────────────────────────────────┤
                // │ tlb_invalid  │ Entry found but V=0.  Entry exists but page is not present.│
                // │              │ OS page-fault handler must map the page and set V=1.       │
                // │              │ Exception vector: general exception (0x8000_0180)          │
                // ├──────────────┼────────────────────────────────────────────────────────────┤
                // │ tlb_modified │ Store to a valid page with D=0.  Page is copy-on-write or  │
                // │              │ write-protected.  OS must set D=1 (or fault the process).  │
                // │              │ Exception vector: general exception (0x8000_0180)          │
                // └──────────────┴────────────────────────────────────────────────────────────┘
                //
                //   These signals are currently generated but not yet wired into the exception
                //   vector jump.  The exception infrastructure (EPC, BadVAddr, Cause, PC redirect)
                //   is a future addition to mips32_1.sv.                
                default: begin
                    if (i_erl && !vaddr[31]) begin
                        // kuseg while Status.ERL is set: unmapped and uncached.
                        paddr       = vaddr;
                        paddr_valid = 1'b1;
                    end else if (!hit) begin
                        // Priority 1 — No matching entry at all.
                        // OS TLB-refill handler must install the page and retry.
                        tlb_miss    = 1'b1;
                        paddr_valid = 1'b0;
                    end else if (!hit_v) begin
                        // Priority 2 — Entry found but Valid bit is clear.
                        // Page exists in page table but is not mapped in TLB.
                        // OS page-fault handler must re-enable the page (set V=1).
                        tlb_invalid = 1'b1;
                        paddr_valid = 1'b0;
                    end else if (is_store && !hit_d) begin
                        // Priority 3 — Store to a write-protected page (D=0).
                        // Raised only for stores (is_store=1).  Loads to D=0 are OK.
                        // OS must set D=1 (e.g. copy-on-write) or kill the process.
                        tlb_modified = 1'b1;
                        paddr_valid  = 1'b0;
                    end else begin
                        // Hit, V=1, and (load OR D=1): successful translation.
                        // Concatenate the physical frame number with the page offset.
                        // Page offset vaddr[11:0] is always passed through unchanged.
                        paddr       = {hit_pfn, vaddr[11:0]};
                        paddr_valid = 1'b1;
                        paddr_cacheable = !hit_n;
                    end
                end

            endcase
        end
    end

    // TLB LOOKUP (fully-associative CAM, combinational)
    //   All N entries are compared in parallel every cycle (fully-associative).
    //   This is a Content-Addressable Memory (CAM) operation.
    //
    //   Match condition for entry i:
    //     1. tlb_valid[i]  — entry has been written at least once since reset
    //     2. tlb_vpn[i] == vaddr[31:12]  — VPN matches the incoming address
    //     3. tlb_g[i] OR (tlb_pid[i] == asid)  — entry belongs to this process
    //        (Global entries are shared across all ASIDs)
    //
    //   Each matching entry contributes through a parallel mask; duplicate entries
    //   are architecturally undefined and must not be installed by software.
    //
    //   The masked match and field reductions are parallel, but the combinational
    //   lookup and its consumers can still be timing-critical as N grows.
    // Explicit sensitivity list under XILINX_ISE, not always @(*)/always_comb:
    // XST 14.7's automatic sensitivity-list expansion fails with "Unexpected
    // <array> event in always block sensitivity list" when a memory array
    // (tlb_d here) is read inside the block - confirmed while bringing up
    // ml505_xc5vlx50t (the same issue as coprocessor_1's cp1_rdata mux,
    // elsewhere fixed with a continuous assign; that fix doesn't apply here
    // since this block has for-loop/multi-output structure). The TLB storage
    // arrays are deliberately left out of the list: they're read-only here
    // and this combinational cone is fully re-evaluated on every access
    // anyway, so an incomplete list only risks simulation delta-cycle
    // staleness under other tools, never a synthesis correctness issue.
`ifdef XILINX_ISE
    // XST 14.7 synthesizes the two-loop form below with hit_pfn stuck at 0: the
    // entry is found, but every mapped address comes out as {20'b0, offset}
    // (found on the ML505, 2026-11-27, and reproduced by simulating XST's netlist
    // of this module alone). Here one loop ORs each entry's masked fields straight
    // into the results, with no intermediate masked vectors; the logic is the same.
    always @(vaddr or asid) begin
        hit_match      = '0;
        hit_pfn_masked = '0;
        hit_v_masked   = '0;
        hit_d_masked   = '0;
        hit_n_masked   = '0;
        hit_pfn        = '0;
        hit_v          = 1'b0;
        hit_d          = 1'b0;
        hit_n          = 1'b0;
        for (int i = 0; i < N; i++) begin
            hit_match[i] = tlb_valid[i]
                        && (tlb_vpn[i] == vaddr[31:12])
                        && (tlb_g[i] || (tlb_pid[i] == asid));
            hit_pfn = hit_pfn | (tlb_pfn[i] & {20{hit_match[i]}});
            hit_v   = hit_v   | (tlb_v[i] & hit_match[i]);
            hit_d   = hit_d   | (tlb_d[i] & hit_match[i]);
            hit_n   = hit_n   | (tlb_n[i] & hit_match[i]);
        end
        hit = |hit_match;
    end
`else
    always_comb begin
        hit_match      = '0;
        hit_pfn_masked = '0;
        hit_v_masked   = '0;
        hit_d_masked   = '0;
        hit_n_masked   = '0;
        for (int i = 0; i < N; i++) begin
            hit_match[i] = tlb_valid[i]
                        && (tlb_vpn[i] == vaddr[31:12])
                        && (tlb_g[i] || (tlb_pid[i] == asid));
            hit_pfn_masked[i] = tlb_pfn[i] & {20{hit_match[i]}};
            hit_v_masked[i]   = tlb_v[i] & hit_match[i];
            hit_d_masked[i]   = tlb_d[i] & hit_match[i];
            hit_n_masked[i]   = tlb_n[i] & hit_match[i];
        end

        hit     = |hit_match;
        hit_pfn = '0;
        hit_v   = 1'b0;
        hit_d   = 1'b0;
        hit_n   = 1'b0;
        for (int i = 0; i < N; i++) begin
            hit_pfn |= hit_pfn_masked[i];
            hit_v   |= hit_v_masked[i];
            hit_d   |= hit_d_masked[i];
            hit_n   |= hit_n_masked[i];
        end
    end
`endif

    // TLBR/TLBP sideband for CP0 privileged operations. Explicit sensitivity
    // list under XILINX_ISE - see the TLB lookup block above for why.
    // TLB storage arrays (tlb_vpn/tlb_pid/tlb_g/tlb_pfn/tlb_d/tlb_v/tlb_valid)
    // are deliberately left out of the list for the same reason given there.
`ifdef XILINX_ISE
    always @(tlb_index or tlb_re or tlb_probe or tlb_entry_hi) begin
`else
    always_comb begin
`endif
        tlb_index_narrow = tlb_index[TLB_IW-1:0];

        tlb_read_entry_hi = 32'h0000_0000;
        tlb_read_entry_lo = 32'h0000_0000;
        tlb_probe_hit     = 1'b0;
        tlb_probe_index   = 5'd0;

        if (tlb_re && (tlb_index < N[4:0]) && tlb_valid[tlb_index_narrow]) begin
            tlb_read_entry_hi = {tlb_vpn[tlb_index_narrow], tlb_pid[tlb_index_narrow], 6'b0};
            tlb_read_entry_lo = {tlb_pfn[tlb_index_narrow], tlb_n[tlb_index_narrow], tlb_d[tlb_index_narrow], tlb_v[tlb_index_narrow], tlb_g[tlb_index_narrow], 8'b0};
        end

        // A for-loop nested inside an `if` inside this always block (as this was
        // originally written: `if (tlb_probe) begin for (...) ... end end`)
        // triggers "For loop stop condition should depend on loop variable or
        // be static" from XST 14.7, even though the loop bound (N) is a
        // perfectly static parameter - confirmed while bringing up
        // ml505_xc5vlx50t. Moving the tlb_probe check inside the loop body
        // instead of gating the loop itself avoids the pattern XST trips on.
        for (int i = 0; i < N; i++) begin
            if (tlb_probe
                && tlb_valid[i]
                && (tlb_vpn[i] == tlb_entry_hi[31:12])
                && (tlb_g[i] || (tlb_pid[i] == tlb_entry_hi[11:6]))) begin
                tlb_probe_hit   = 1'b1;
                tlb_probe_index = i[4:0];
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    // TLB STORAGE ARRAYS
    //   Stored as Structure-of-Arrays (SoA) rather than a packed struct array.
    //   Each field maps to its own register bank, which synthesis tools handle
    //   efficiently and keeps the CAM comparator logic explicit.
    //
    //   Array dimensions: [0:N-1], one element per TLB entry.
    //
    //   Field         Source bits         Function
    //   ──────────── ────────────────── ─────────────────────────────────────────
    //   tlb_vpn[i]   EntryHi[31:12]     Tag: Virtual Page Number for comparison
    //   tlb_pid[i]   EntryHi[11:6]      Tag: Process ID / ASID
    //   tlb_g[i]     EntryLo[8]         Tag: Global — if 1, ASID match is skipped
    //   tlb_pfn[i]   EntryLo[31:12]     Data: Physical Frame Number
    //   tlb_v[i]     EntryLo[9]         Data: Valid — 0 raises TLB-Invalid
    //   tlb_d[i]     EntryLo[10]        Data: Dirty — 0 raises TLB-Modified on store
    //   tlb_valid[i] (internal)         Data: Entry is populated (set on any write)
    //
    // TLB WRITE (synchronous)
    //   All entries are invalidated at reset.  Thereafter entries are written only
    //   when tlb_we=1 and tlb_index is in range.  A write from CP0 captures the
    //   current EntryHi and EntryLo register values in a single cycle.
    //
    //   Reset:  all tlb_valid[i] = 0, all fields = 0.
    //   Write:  fields for entry tlb_index are updated from tlb_entry_hi/lo.
    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            for (int i = 0; i < N; i++) begin
                tlb_vpn  [i] <= '0;
                tlb_pid  [i] <= '0;
                tlb_g    [i] <= 1'b0;
                tlb_pfn  [i] <= '0;
                tlb_v    [i] <= 1'b0;
                tlb_d    [i] <= 1'b0;
                tlb_n    [i] <= 1'b0;
                tlb_valid[i] <= 1'b0;
            end
        end else if (tlb_we && (tlb_index < N[4:0])) begin
            //------------------------------------------------------------------
            // Unpack EntryHi and EntryLo into the SoA fields for this entry.
            //
            //  EntryHi layout:   [31:12]=VPN  [11:6]=ASID  [5:0]=reserved
            //  EntryLo layout:   [31:12]=PFN  [11]=N  [10]=D  [9]=V  [8]=G
            //------------------------------------------------------------------
            tlb_vpn  [tlb_index_narrow] <= tlb_entry_hi[31:12];  // VPN
            tlb_pid  [tlb_index_narrow] <= tlb_entry_hi[11: 6];  // ASID
            tlb_pfn  [tlb_index_narrow] <= tlb_entry_lo[31:12];  // PFN
            tlb_d    [tlb_index_narrow] <= tlb_entry_lo[10];     // Dirty
            tlb_n    [tlb_index_narrow] <= tlb_entry_lo[11];     // Non-cacheable
            tlb_v    [tlb_index_narrow] <= tlb_entry_lo[ 9];     // Valid
            tlb_g    [tlb_index_narrow] <= tlb_entry_lo[ 8];     // Global
            tlb_valid[tlb_index_narrow] <= 1'b1;
        end
    end

endmodule : memory_management_unit
`default_nettype wire
