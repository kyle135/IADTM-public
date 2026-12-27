# mips32_1: Map to the MIPS 4KEc, Then an R3000A Mode

This is the plan for bringing `mips32_1` into line with a real MIPS part. It has two layers:

1. **Baseline: MIPS32 4KEc (Release 2).** `mips32_1` becomes a 4KEc-compatible core in its default build.
2. **R3000A mode.** One parameter turns the same core into an R3000A for the PlayStation, in place of the vendored `cpu/aor3000` (removed 2026-12-08).

Each row below lists what `mips32_1` does today, what the target does, and the proposed action:

- **Change:** behaviour or format differs and is brought into line.
- **Add:** missing and added.
- **Keep:** an extension the target lacks, kept behind a parameter.
- **Defer:** a 4KEc option left out for now (logged in `ISSUES.md` when the work starts).

It began as a review document; steps 1 to 14 have since been done (§4). The 4KEc facts come from the *MIPS32 4KEc Processor Core Datasheet* (rev. 02.01, 2004) and the MIPS32 Release 2 PRA. The R3000A facts come from the IDT R3000 manuals, DuckStation, and this repository's PS1 reference model (`consoles/ps1/sw/tools/ps1_mips_ref.py`).

---

## 1. Where mips32_1 stands

| Area | mips32_1 today | Nearest real part |
|---|---|---|
| Pipeline | 5 stages (IF, ID, RD, EX, WB), single issue, branch delay slot, full forwarding | 4K/4KE (I, E, M, A, W) |
| ISA | MIPS32 Release 1, plus SYNCI (Release 2 since step 2) | 4Kc |
| CP0 | Release 2 style: {rd, sel}, EBase, IntCtl, ERET/EXL/ERL, Count/Compare, Config/Config1, 2 performance counters | 4KEc (except the counters) |
| TLB | 16 dual entries, 4KEc formats: PageMask (4 KB to 256 MB), EntryLo0/1 with C, 8-bit ASID, Context, Machine Check (step 3, 2026-12-11; R3000 formats before) | 4KEc |
| FPU | Optional CP1: single precision and word only | None (24Kf class) |
| Caches | None in the core; `mips32_1x4` adds external 4 KB direct-mapped I/D caches | — |

---

## 2. Layer 1: mips32_1 → 4KEc

### 2.1 Instruction set

| Item | mips32_1 | 4KEc | Action |
|---|---|---|---|
| Release 1 integer ISA (MUL, MADD/MSUB, CLZ/CLO, MOVZ/MOVN, traps, branch-likely, LL/SC, SYNC, PREF, CACHE) | Present | Present | — |
| `WAIT` | Reserved Instruction | Present: stops the pipeline until an interrupt, NMI or reset | **Add** (stall until `interrupt_pending`, with an `o_sleep` output). Done (step 2) |
| `EXT`, `INS` (SPECIAL3) | Reserved Instruction | Present | **Add**. Done (step 2) |
| `SEB`, `SEH`, `WSBH` (SPECIAL3 BSHFL) | Reserved Instruction | Present | **Add**. Done (step 2) |
| `ROTR`, `ROTRV` (SRL/SRLV with bit 21 / bit 6 set) | Decoded as SRL/SRLV | Present | **Change** (rotate when the R bit is set). Done (step 2) |
| `DI`, `EI` (MFMC0) | Reserved Instruction | Present | **Add**. Done (step 2) |
| `RDHWR` with `HWREna` (CPUNum, SYNCI_Step, CC, CCRes) | Reserved Instruction | Present | **Add**. Done (step 5): rd 0-3 through the MFC0 path (CC reads Count); rd > 3, or a clear HWREna bit in user mode without CU0, is Reserved Instruction |
| `RDPGPR`, `WRPGPR` | Reserved Instruction | Present (shadow sets) | **Add** with shadow sets (§2.4). Done (step 4): both read or write their PSS operand in EX; with one set they move rt to rd |
| `JR.HB`, `JALR.HB`, `EHB` | JR/JALR ignore the hint; EHB is a NOP | Hazard barriers | **Change**: decode the hint and hold the next instruction until a preceding MTC0 has taken effect (today's one-instruction CP0 hazard, BUG-055). Done (step 2): the CP0 hazard is one instruction, which EHB fills, so EHB needs no hold; JR.HB/JALR.HB drop the fetch line buffer (keyed by virtual address) as they redirect |
| `SYNCI` | Present | Present | — |
| `SDBBP`, `DERET` | Reserved Instruction | Present with EJTAG | **Add** behind a parameter. Done (step 9): `EJTAG = 1` builds them with debug mode; without it they stay Reserved Instruction |
| MIPS16e ASE | None | Present | **Add** behind `MIPS16`. Done (step 10): the ISA mode, JALX, every 16-bit instruction, EXTEND, ADDIUPC/LWPC and SAVE/RESTORE, expanded to MIPS32 ahead of the decoder; GCC `-mips16` code runs |
| Endianness | Little only | Pin selected | **Add** as a parameter. Done (step 8): `BIG_ENDIAN` selects BE-32 in `data_memory` and Config.BE; fetch needs no change, since instruction words are word-invariant |

### 2.2 CP0 registers

| Reg, sel | Name | mips32_1 | 4KEc | Action |
|---|---|---|---|---|
| 0,0 | Index | R3000 format: P[31], Index[13:8] | P[31], Index[3:0] or [4:0] | **Change**. Done (step 3): P[31], Index[3:0] |
| 1,0 | Random | [13:8], counts down to Wired | Low bits, Wired to N−1 | **Change**. Done (step 3): [3:0], read-only, reset to 15 by a Wired write |
| 2,0 | EntryLo0 | R3000 format: PFN[31:12], N, D, V, G | PFN[25:6], C[5:3], D, V, G | **Change**. Done (step 3) |
| 3,0 | EntryLo1 | — | Odd page of the pair | **Add**. Done (step 3) |
| 4,0 | Context | — | PTEBase[31:23], BadVPN2[22:4] | **Add**. Done (step 3) |
| 5,0 | PageMask | — | Mask[28:13] (4 KB to 256 MB) | **Add**. Done (step 3) |
| 5,1 | PageGrain | — | Optional 1 KB pages | **Add** behind `SMALL_PAGES`. Done (step 12): ESP (bit 28) is writable, the rest reads 0; without the parameter the register reads 0 |
| 6,0 | Wired | Present | Present | — |
| 7,0 | HWREna | — | RDHWR enables | **Add**. Done (step 5): [3:0] writable, reset 0 |
| 8,0 | BadVAddr | Present | Present | — |
| 9,0 / 11,0 | Count / Compare | Present (timer in IP7) | Present | — |
| 10,0 | EntryHi | R3000 format: VPN[31:12], ASID[11:6] (6 bits) | VPN2[31:13], ASID[7:0] (8 bits) | **Change**. Done (step 3) |
| 12,0 | Status | MIPS32 (BEV, ERL, EXL, KSU, IM, IE, CU, FR) | Same, plus RP, RE, NMI, SR | **Change**: add NMI/SR for the reset kinds; RE stays 0. Done (step 4): NMI and SR are set by their entries and can be cleared, not set, by software |
| 12,1 | IntCtl | Stored; only Cause.IV with a fixed 0x200 offset | IPTI, IPPCI, VS (vector spacing) | **Change**: vectored interrupts with VS, IPTI = 7. Done (step 4): VS[9:5] is the only writable field; IPTI and IPPCI read 7 (the timer and the counter interrupt share IP7) |
| 12,2 / 12,3 | SRSCtl / SRSMap | — | Shadow set control | **Add** with shadow sets (§2.4). Done (step 4): HSS = `SHADOW_SETS` - 1, ESS and PSS writable, CSS read-only; SRSMap SSV7..0. Both read 0 with one set. EICSS (read-only) is the set of the last EIC interrupt taken, 0 without the EIC option |
| 13,0 | Cause | BD, CE, IV, IP, ExcCode, TI, PCI, DC | Same minus PCI | **Keep** PCI (counters, §2.5) |
| 14,0 | EPC | Present | Present | — |
| 15,0 | PRId | 0x0049_0101 (IADTM, mips32_1) | 0x0001_90xx (MIPS, 4KEc R2) | **Keep** the IADTM value; the core is not MIPS silicon |
| 15,1 | EBase | Present, CPUNum = CORE_ID | Present | — |
| 16,0 | Config | AR = 0 (Release 1), MT = 1, K0 writable | AR = 1, MT = 1, K0, KU, K23 | **Change**: AR = 1 when the R2 instructions land. Done (step 2) |
| 16,1 | Config1 | MMU size, external cache geometry, PC = 1, FP | Same fields, plus C2, WR, CA, EP | **Change**: C2, WR as built. M = 1 since step 4 (Config2 follows); CA = `MIPS16` since step 10 |
| 16,2 / 16,3 | Config2 / Config3 | — | Config3: VInt, VEIC, SP | **Add** (Config3 with VInt = 1, VEIC from the EIC option). Done in part (step 4): Config2 = 0x8000_0000 (M = 1, no L2/L3), Config3 = 0x0000_0020 (VInt), VEIC = `EIC_ENABLE`. Done (step 5): the fields the 4KEc leaves out (MT, SM, TL, LPA, DSPP, ULRI) read 0. SP = `SMALL_PAGES` since step 12 |
| 17,0 | LLAddr | — | Physical address of the LL | **Add**. Done (step 5): bits [27:0] = PAddr[31:4] of the most recent LL, read-only; ERET now clears the LL link (it did not before) |
| 18,x / 19,x | WatchLo / WatchHi | — | 0 to 8 pairs | **Add** (1 pair; Watch exception, code 23). Done (step 5): one pair, Config1.WR = 1; fetch, load and store compares with Mask [11:3] and G/ASID; deferred with EXL or ERL through Cause.WP |
| 23,24,31 | Debug, DEPC, DESAVE | — | EJTAG | **Add** behind `EJTAG`. Done (step 9): Debug (Ver = 2, CountDM and SSt writable), DEPC, DESAVE; Config1.EP = `EJTAG`. Step 11a: NoDCR = 0, LSNM writable, DIB |
| 25,x | PerfCtl/PerfCnt | 2 counters | None (reserved) | **Keep** (FEAT-026; Config1.PC says so) |
| 26,0 | ErrCtl | — | Cache test control | **Defer** (no in-core caches) |
| 28,x | TagLo / DataLo | — | Cache tag access | **Defer** (no in-core caches) |
| 30,0 | ErrorEPC | Present | Present | — |

### 2.3 TLB and memory map

| Item | mips32_1 | 4KEc | Action |
|---|---|---|---|
| Entries | 16 single-page | 16 or 32 **dual** entries (even/odd page pair) | **Change** to 16 dual entries (32 pages). 32 entries with `N = 32`, tested since step 13 |
| Page size | 4 KB fixed | 4 KB to 256 MB per entry (PageMask); 1 KB as an option (PageGrain) | **Change**. 1 KB pages done in step 12, behind `SMALL_PAGES` |
| Cache attribute | N bit (cached or not) | C[2:0] per page (2 = uncached, 3 = cacheable) | **Change** |
| ASID | 6 bits | 8 bits | **Change** |
| Micro-TLBs | None (both MMU copies are full lookups) | 4-entry ITLB and DTLB | **Keep** as is (timing detail, not visible to software) |
| Machine Check (two matching entries) | Not detected | TS / Machine Check exception (code 24) | **Add** (on TLBWI/TLBWR or lookup). Done (step 3) on TLBWI/TLBWR: the write is refused, so a lookup can never match twice |
| Segments, ERL behaviour, kseg0 via Config.K0 | MIPS32 | MIPS32 | — |

**Who this affects:** The ML505 firmware maps DDR2 through the TLB using the R3000 layout (`ml505.h`, mailbox 2 soak test). It has to move to EntryLo0/EntryLo1 pairs. The MMU unit bench (`memory_management_unit/hvl`) and the refill bench (`mips32_1_refill_tb.sv`) change with it. The R3000 format comes back in the R3000A mode (§3.3).

**Done 2026-12-11 (step 3).** All of the table above is built, as 16 dual entries. What changed for the users:

- **ML505 firmware:** `tlb_map(index, va, pa_even, pa_odd)` writes one pair per entry. Two adjacent 4 KB pages share a VPN2, so they must go in one entry; two entries would take a Machine Check. The soak test maps 128 KB windows (16 pairs). It compiles with `mips-elf-gcc` 15.3.0 (2026-12-16, no warnings) and has run on the board since 2026-12-26: six soak passes of all 256 MB with no errors.
- **`mips32_1x4` I-cache bench:** its two R3000 entries are now one pair: even page C = 2, odd page C = 3.
- **Core:** a TLB write now happens only when the TLBWI or TLBWR commits (`tlb_we_commit`). Before, a TLBWR held in EX wrote again on every held cycle, each time at a new Random.

### 2.4 Exceptions and interrupts

| Item | mips32_1 | 4KEc | Action |
|---|---|---|---|
| Vectors (BEV, EBase, refill 0x000, general 0x180, interrupt 0x200) | Present | Present | — |
| Vectored interrupts (IntCtl.VS spacing, 8 vectors) | IV only, one vector | VInt always present | **Change**. Done (step 4): with Cause.IV = 1, BEV = 0 and VS ≠ 0 an interrupt goes to EBase + 0x200 + VN × VS × 32, VN the highest pending and enabled line (IP7 = 7 … IP0 = 0); VS = 0 or BEV = 1 keep the single vector |
| External interrupt controller mode | — | Optional (SI_EICPresent) | **Add** as a parameter (`EIC_ENABLE`), off by default. Done (step 4): with IV, VS ≠ 0 and BEV = 0, `hw_irq` is the encoded RIPL (the 4KEc's SI_Int); an interrupt is pending when RIPL > Status.IPL, vectors to EBase + 0x200 + RIPL × VS × 32 and runs in set `eic_ss` (SI_EISS). Cause.RIPL and SRSCtl.EICSS are loaded at the take; `eic_ack` marks it; IP1/IP0, TI and PCI leave on `eic_local` (SI_SWInt, SI_TimerInt, SI_PCInt) |
| Shadow register sets | None | 1, 2 or 4 sets | **Add** as a parameter (`SHADOW_SETS` = 1, 2, 4), default 1 (none). Done (step 4): an exception with EXL, ERL and BEV clear sets PSS ← CSS and CSS ← ESS, or SRSMap[VN] for a vectored interrupt; ERET with ERL and BEV clear sets CSS ← PSS. A soft reset clears the fields and SRSMap (the PRA lists that for the hard reset; the boot code after a soft reset expects set 0 too); an NMI leaves them |
| NMI, soft reset | Hard reset only | Reset, soft reset, NMI vectors (0xBFC0_0000 with Status.SR/NMI) | **Add** an `nmi` input. Done (step 4): inputs `nmi` and `soft_reset`, each a rising edge, taken at the next instruction an interrupt could take whatever IE, EXL, ERL and IM say, ending WAIT; ErrorEPC = the restart PC, Status BEV = 1, TS = 0, ERL = 1 and NMI or SR; a soft reset also restores Config.K0 and clears the counters' IE. Taken at an instruction boundary like an NMI, not as a reset of the pipeline, so a bus transfer that never ends holds it off (use the hard reset then). The R3000A mode ignores both |
| Watch exception | — | Code 23 | **Add** with WatchLo/Hi. Done (step 5) |
| Machine Check | — | Code 24 | **Add** with the TLB check |
| Exception priority | MIPS32 PRA order | Same | — |

### 2.5 Kept extensions (not in a 4KEc)

| Extension | Why it stays | Parameter |
|---|---|---|
| **CP1 (FPU)**, single precision and word, with MFHC1/MTHC1 | You want it kept. A 4KEc has no FPU; this core keeps one as an option. In the R3000A mode it becomes the R3010 FPA's coprocessor 1 (§3.6). | `FPU_ENABLE` (as today) |
| Performance counters (FEAT-026) | Used by the GX150 4-core firmware (`perfcnt.c`) | Always present; Config1.PC = 1 |
| LINE_PORT and external caches (`mips32_1x4`) | The SoCs supply the caches, as today | `LINE_PORT`, `ICACHE_CFG`, `DCACHE_CFG` |

### 2.6 Deferred 4KEc options

EJTAG's probe side is step 11 (`FEAT-086`): drseg, the Debug Control Register, the breakpoints, the TAP with dmseg and FASTDATA, OpenOCD in simulation, and the ML505 path over the FPGA's JTAG port, which passes its OpenOCD checks on the board since 2026-12-26. PageGrain's 1 KB pages are step 12. Still deferred: in-core caches with ErrCtl/TagLo, and scratchpad RAM. Each would be logged in `ISSUES.md` when the work starts.

### 2.7 Coprocessor 2 interface

A 4KEc has a 32-bit CP2 interface (single issue, in-order transfers to the coprocessor). `mips32_1` has none and raises CpU (CE = 2) for every COP2 encoding. **Add** a CP2 port behind `COP2_ENABLE`: MFC2/MTC2/CFC2/CTC2, LWC2/SWC2, COP2 commands, BC2F/BC2T, and a busy stall. The R3000A mode uses the same port for the PS1's GTE (§3.7), so this is built once.

---

## 3. Layer 2: 4KEc → R3000A mode (`R3000A = 1`)

The mode changes behaviour; it does not delete anything from the default build. The PS1 builds the core with `R3000A = 1, FPU_ENABLE = 0, COP2_ENABLE = 1, LINE_PORT = 1, R3000A_PRID = 32'h2, WRITE_STROBES = 1` (built 2026-12-08; `TLB_ENABLE = 1` adds the R3000 TLB, built 2026-12-12, which the PS1 leaves out). What was built, and the gaps, are in the core README's §6.7.

### 3.1 Instruction set

| Item | 4KEc | R3000A mode |
|---|---|---|
| MIPS I integer ISA | Present | Present |
| MIPS II and later (branch-likely, LL/SC, traps, SYNC) | Present | Reserved Instruction |
| MIPS32 R1/R2 (MUL, MADD/MSUB, CLZ/CLO, MOVZ/MOVN, CACHE, PREF, SYNCI, WAIT, SPECIAL3, DI/EI, RDHWR, ROTR) | Present | Reserved Instruction; SRL/SRLV ignore the rotate bit |
| `ERET` | Present | Reserved Instruction |
| `RFE` (COP0 CO, funct 0x10) | Reserved Instruction | Pops the KU/IE stack. Not a jump: software returns with `JR k0; RFE` |
| Don't-care fields (DIV/MULT rd and sa, SRA rs, shift-variable sa) | Must be 0 | Ignored, as the R3000A decodes them. Built 2026-12-11 (`r3k_canonical`; PS1 `encodings`) |
| REGIMM | rt selects branch, link, likely, trap, SYNCI | Every rt branches: rt[0] picks BGEZ/BLTZ, rt[4:1] = 1000 links (taken or not). Built 2026-12-11 (PS1 `encodings`) |

### 3.2 CP0

| Item | 4KEc | R3000A mode |
|---|---|---|
| Addressing | {rd, sel} | rd only |
| Registers | §2.2 | Index (P, [13:8]), Random ([13:8], 63 down to 8), EntryLo, Context (PTEBase[31:21], BadVPN[20:2]), BadVAddr, EntryHi (VPN, 6-bit PID), SR, Cause, EPC, PRId. Every other number reads 0 |
| Status | EXL/ERL/KSU, BEV, IM, CU | KUo/IEo/KUp/IEp/KUc/IEc stack, BEV, IsC, SwC, IM, CU; MTC0 writes through mask 0xF27F_FF3F |
| Exception entry | EXL ← 1 | Stack pushes (old ← previous ← current, current ← kernel, interrupts off) |
| Cause | Writable IV, WP, DC, IP[1:0] | Only IP[1:0] writable; no TI/PCI/IV |
| Vectors | EBase or BEV, refill/general/interrupt offsets | UTLB miss on kuseg 0x8000_0000 (BEV: 0xBFC0_0100); everything else 0x8000_0080 (BEV: 0xBFC0_0180) |
| Timer, counters, EBase, Config, Watch, shadow sets | Present | Absent (registers read 0) |
| PRId | IADTM value | 0x0000_0230 (R3000A Rev 3.0); PS1 overrides to 0x0000_0002 |
| PS1 debug registers (CW33300: 3, 5, 6, 7, 9, 11) | — | Built 2026-12-12: BPC, BDA, BDAM, BPCM, DCIC (mask 0xFF80_F03F), TAR with Cause.BT; execution and data breakpoints to 0x8000_0040 (BEV: 0xBFC0_0140); r0-r2, r4, r10 Reserved Instruction; DCIC jump redirection not built, by decision (2026-12-14; core README §6.7) (PS1 `debugregs`). The trace break (DCIC.TE) followed 2026-12-13, with a stated timing: the target of a taken branch or jump traps (PS1 `trace`) |

### 3.3 TLB and memory map

| Item | 4KEc | R3000A mode |
|---|---|---|
| Entries | 16 dual, PageMask | 64 single 4 KB pages, Random 63 down to 8 every clock. Built 2026-12-12 as `memory_management_unit_r3000.sv` behind `TLB_ENABLE = 1` (core README §6.7); PS1 `make cpu_trace_tlb` |
| Formats | EntryLo0/1, C field, 8-bit ASID | EntryLo PFN/N/D/V/G, 6-bit PID; Index, Random, Context, EntryHi; UTLB miss, TLBL/TLBS, Mod; SR.TS on a double match |
| Segments | kuseg, kseg0, kseg1, kseg2, kseg3; ERL unmaps kuseg | kuseg, kseg0, kseg1, kseg2 (kseg2 = 0xC000_0000 up, mapped); no ERL |
| `TLB_ENABLE = 0` (PS1) | — | Nothing mapped: kuseg is physical = vaddr[28:0] and cacheable, kseg2 untranslated and uncached (the PS1 cache-control register is at 0xFFFE_0130) |

### 3.4 Load delay slot

| Item | 4KEc | R3000A mode |
|---|---|---|
| Load use | Interlocked: the next instruction waits for the data | Not interlocked: the next instruction reads the **old** value. Applies to loads, MFC0, MFC2 and CFC2 |
| Delay-slot write to the same register | — | Cancels the pending load |
| LWL/LWR after a load of the same rt | — | Merges with the pending value |
| Exception in the delay slot | — | The pending load still lands |

Implementation: the loaded value waits in one pending-write register until the next instruction has read its operands. Later instructions get it by forwarding, and it is written to the register file in the first cycle the write port is free.

### 3.5 Caches

| Item | 4KEc | R3000A mode |
|---|---|---|
| Maintenance | CACHE, SYNCI | `R3K_CACHES = 0`: an isolated store (SR.IsC) reaches no memory and pulses `o_isc_store`/`o_isc_addr`; kseg2 stores are not isolated; SR.SwC is only stored. `R3K_CACHES = 1` (2026-12-21): every isolated load and store stays in `r3000_caches`, and SR.SwC swaps its two caches |
| Caches | Outside the core (`mips32_1x4`) | `r3000_caches`: 64 KB I and 32 KB D, direct mapped, one-word lines, write-through, byte parity (core README §6.7) |
| Status bits | — | SR.PZ, SR.CM and SR.PE act with `R3K_CACHES = 1` |
| Bus errors | Not taken | IBE and DBE from `i_HRESP` and `d_HRESP`, precise (2026-12-21) |
| Fetch line buffer | Dropped by CACHE/SYNCI | Dropped by an isolated store, and by the core's own store to the buffered line (uncached code changes are seen at once) |
| PS1 | — | 4 KB I-cache, 1 KB scratchpad and cache-control register live in `ps1_cpu.sv`, outside the core |

### 3.6 Coprocessor 1 (kept)

In the mode, CP1 is the **R3010 FPA** that sat next to the R3000A:

| Item | 4KEc layer | R3000A mode |
|---|---|---|
| Present when | `FPU_ENABLE = 1` | `FPU_ENABLE = 1` (the PS1 sets 0: the CW33300 has no FPA, so COP1 raises CpU) |
| Transfers | MFC1, MTC1, CFC1, CTC1, MFHC1, MTHC1, LWC1, SWC1 | MFC1, MTC1, CFC1, CTC1, LWC1, SWC1. MFHC1/MTHC1 are COP1 encodings the R3010 lacks, so they raise Unimplemented (E) and write nothing. MFC1 and CFC1 get a load delay slot like MFC0 |
| Control registers | FIR `0x0051_0000`; FCSR | FCR0 `0x0000_0300` (Imp 3, Rev 0); FCR31 keeps C (23), Cause (17:12), Enables (11:7), Flags (6:2) and RM (1:0), mask `0x0083_FFFF`. Other control registers read 0 |
| Branches | BC1F, BC1T (cc 0-7) | BC1F, BC1T on C (FCC0) only; BC1 with rt ≥ 2 raises E and does not branch |
| Arithmetic | S and W formats, including ROUND/TRUNC/CEIL/FLOOR and MOVF/MOVT/MOVZ/MOVN.S | ADD, SUB, MUL, DIV, ABS, MOV, NEG, C.cond and CVT.W in S and D formats; CVT.S.W, CVT.D.W, CVT.S.D, CVT.D.S. The MIPS II-and-later forms raise Unimplemented Operation, as the FPU does today for formats it lacks |
| Double precision | Not implemented (today's limit) | Implemented (2026-12-12): a double is an even/odd FPR pair, the low word in the even register; the same E rules as single precision, and a quiet NaN to CVT.S.D or CVT.D.S is E. No LDC1/SDC1 (MIPS II): doubles move as two LWC1/SWC1. A binary64 `floating_point` and `fp_convert_d`, built only in the R3000A mode |
| Registers | 32 FPRs | Operations name even FPRs only; an odd fs, ft or fd raises E |
| IEEE corner cases | Denormal operands and results; default NaN for an invalid operation | What IEEE leaves to a default result the R3010 hands to software as E: a denormal operand; a tiny result, exact or not (U is never set); and, with Enable.V clear, an invalid operation (a signalling-NaN operand, including in ABS.S and NEG.S; inf − inf, 0 × inf, 0/0, inf/inf; CVT.W.S of a NaN, inf or out-of-range value; an ordered compare of a NaN). With Enable.V set these trap V. A quiet NaN passes through. ABS.S and NEG.S write Cause; MOV.S changes nothing |
| Exceptions | CP0 FPE (ExcCode 15) | The FPA's interrupt on Int(3) = Cause.IP5 (the R3081 default): high while Cause.E or an enabled Cause bit is set. An operation that raises it with Status.IEc and IM5 set traps at that operation (ExcCode 0, EPC = the operation, its result unwritten); otherwise the interrupt is taken later, as any other, until software clears Cause |

### 3.7 Coprocessor 2 (GTE)

The CP2 port from §2.7, used by the PS1's GTE (`ps1_cpu_coprocessor_2.sv`). MFC2/CFC2 have a load delay slot. A COP2 access waits while `i_cop2_busy` is high. An interrupt is never taken at a GTE command, only at the instruction after it: on the R3000A the command runs although EPC points at it, and the PS1's BIOS returns past it (core README rev 7.68).

---

## 4. Order of Work

Steps 2 to 10 and 12 to 14 were `FEAT-051` and step 11 was `FEAT-086`; both closed 2026-12-27. One point stays unchecked: the trace break's timing (§3.2) is our stated choice, to be compared with LSI's LR33300 manual (J14028) if a copy turns up.

| Step | Work | Proves it |
|---|---|---|
| 1 | CP2 port (§2.7). **Done 2026-12-07: `verilator_cop2_check` 16 of 16** | New directed bench `mips32_1_cop2_tb` (`make verilator_cop2_check`) |
| 2 | R2 instructions, WAIT, Config.AR = 1 (§2.1). **Done 2026-12-08: ROTR/ROTRV, EXT/INS, WSBH/SEB/SEH, DI/EI, WAIT (`o_sleep`), EHB, JR.HB/JALR.HB; Config.AR = 1. RDHWR and RDPGPR/WRPGPR follow in steps 5 and 4. `alu` UVM 616 compared, core UVM 1,590 commits and 514 writebacks (Questa), `verilator_r2_check` 15 of 15** | UVM sequences and C model extended (`alu_sequence_bit_field`, ROTR/ROTRV in `alu_sequence_shift`, `aluc_model.c`; `mips32_1_sequence_r2` and the core predictor); new directed `mips32_1_r2_tb` for WAIT, DI/EI, EHB and JR.HB |
| 3 | 4KEc TLB: dual entries, PageMask, C field, 8-bit ASID, Context, Machine Check (§2.3). **Done 2026-12-11: new directed `verilator_tlb_check` 63 of 63; `memory_management_unit` UVM passes (xsim, 99% coverage); CP0 UVM 601 checks; `verilator_interrupt_all` 31 of 31; exception 194, refill 18; `mips32_1x4` `icache_smc_check` passes; ML505 firmware updated (compiled 2026-12-16 with `mips-elf-gcc`; on the board since 2026-12-26)** | `memory_management_unit/hvl`, `mips32_1_refill_tb`; ML505 firmware updated |
| 4 | Interrupts: VS spacing, EIC option, NMI, shadow sets (§2.4). **Vectored interrupts done 2026-12-14: IntCtl VS/IPTI/IPPCI, Config1.M, Config2, Config3.VInt; `verilator_interrupt_all` 50 of 50, exception 223 (new VEC_INT), CP0 UVM passes. NMI and soft reset done 2026-12-14: inputs `nmi`/`soft_reset`, Status.NMI/SR; `verilator_interrupt_all` 65, exception 243 (new NMI_SRST, NMI_WAIT). Shadow sets done 2026-12-14: `SHADOW_SETS`, SRSCtl/SRSMap, RDPGPR/WRPGPR; `verilator_interrupt_all` 91, exception 274 (new SRS, SRS_ONE). EIC option done 2026-12-16: `EIC_ENABLE`, Config3.VEIC, ports `eic_ss`/`eic_local`/`eic_ack`; `verilator_interrupt_all` 115, exception 286 (new EIC). Step 4 is complete** | `mips32_1_exception_tb`, `coprocessor_0_interrupt_tb` |
| 5 | LLAddr, HWREna/RDHWR, Watch, Config3 (§2.2). **HWREna/RDHWR done 2026-12-16: exception 297 (new HWR_USER, HWR_KERNEL, HWR_CU0). LLAddr done 2026-12-16, with ERET clearing the LL link: exception 302 (new LLADDR). Watch done 2026-12-16: one pair, Config1.WR = 1, deferred through Cause.WP; exception 317 (new WATCH), `verilator_interrupt_all` 125. Config3's remaining fields read 0. Step 5 is complete** | Directed tests |
| 6 | R3000A mode: ISA gating, R3000 CP0 and TLB, load delay slot, cache isolation, R3010 CP1 subset (§3). **Done 2026-12-08 without the R3000 TLB and the R3010 subset (the PS1 needs neither; the mode requires `FPU_ENABLE = 0`): PS1 `cpu_trace` 66 of 66. The R3010 subset followed 2026-12-12, single then double precision (§3.6): PS1 `make cpu_trace_fpa` runs every CPU program and `fpa` on an `FPU_ENABLE = 1` bench against `r3010_ref.py`. The R3000 TLB followed 2026-12-12 behind `TLB_ENABLE` (§3.3): PS1 `make cpu_trace_tlb` runs `tlb` against `r3000_tlb_ref.py`. The ZedBoard PS1 build with the debug registers and the trace break was rebuilt 2026-12-16: timing met, every CPU path with at least 0.450 ns of slack (core README §6.7)** | PS1 `make cpu_trace` against `ps1_mips_ref.py` |
| 7 | PS1 on `mips32_1`; delete `cpu/aor3000`. **Done 2026-12-08: `cpu_trace` 66 of 66, `system_trace` 52 of 52, `ddr_trace` 42 of 42, ZedBoard bitstream timed; `cpu/aor3000` deleted (in git history up to `04bad81a`). Hardware Verified on the ZedBoard 2026-12-09 (board README rev 1.6: the cube demo with a USB controller, on `mips32_1`); the 2026-12-16 rebuild with the debug registers (rev 1.8) meets timing, and its sources ran on the board the same day (rev 1.9)** | PS1 `cpu_trace`, `trace`, then the ZedBoard build |
| 8 | Big-endian option (§2.1). **Done 2026-12-16: parameter `BIG_ENDIAN` (default 0). `data_memory` XORs the low address bits (3 for bytes and LWL/LWR/SWL/SWR, 2 for halfwords) before its little-endian lane logic, so `d_HADDR` carries the lane address and the existing slaves work unchanged; Config.BE = `BIG_ENDIAN`. Exception bench 408 (new BE and BE_STROBES, and a check on every test that each data transfer is aligned to its `d_HSIZE`); the default build is unchanged** | `mips32_1_exception_tb` T43/T44 against hand-worked big-endian values |
| 9 | EJTAG debug mode, the processor side (§2.1, §2.2, §2.6). **Done 2026-12-16: parameter `EJTAG` (default 0) and input `dint`. SDBBP, DERET, single step (Debug.SSt; a branch steps with its delay slot, a stepped exception stops at its handler, and a step stops a load or store before its bus access), the debug interrupt, debug mode exceptions (Debug.DExcCode), Debug/DEPC/DESAVE, CountDM, vector 0xBFC0_0480 (no probe, so ProbEn = 0 and NoDCR = 1). Exception bench 444 (new EJTAG, SSTEP, DINT, NO_EJTAG); the default build is unchanged** | `mips32_1_exception_tb` T45-T48 |
| 10 | MIPS16e (§2.1, §2.6). **Done 2026-12-16 in four sub-steps. 10a 2026-12-16: parameter `MIPS16` (default 0). The ISA mode (bit 0 of every jump target and EPC), MIPS32 JALX, a PC that steps by 2, and an expander ahead of the decoder that turns each 16-bit instruction, and JAL/JALX, into the MIPS32 instruction that does the same, with its target, link and "no delay slot" carried beside it; EPC bit 0 and delay-slot EPCs for MIPS16e; Config1.CA. Exception bench 521 (new M16_ALU, M16_BRANCH, M16_EXC, NO_M16, M16_BE); the default build is unchanged. 10b done 2026-12-16: EXTEND (16-bit immediates, extended branches) and ADDIUPC/LWPC (the PC replaces operand A; the jump's address in a delay slot); exception bench 552 (new M16_EXT). 10c done 2026-12-16: SAVE/RESTORE as a sequence of SW/LW micro-ops and a last ADDIU sp, holding the fetch; an exception part way through restarts it; one single step; RI in a delay slot; exception bench 594 (new M16_SAVE, M16_SVRS, M16_SSTEP). 10d: a C program from GCC 15.3.0 `-mips16 -O2` runs and matches the host build; exception bench 611 (new M16_GCC)** | `mips32_1_exception_tb` T49-T58 |
| 11 | EJTAG probe side (§2.2, §2.6), in five sub-steps. **11a done 2026-12-16: drseg (debug mode, Debug.LSNM = 0; no bus access, no TLB exception), the Debug Control Register (INTE and NMIE hold interrupts and NMI outside debug mode; NMIP; Debug.NoDCR = 0) and `EJTAG_IBRK` (0, 2 or 4) instruction breakpoints with mask, ASID, BE and TE; the debug instruction break (DIB), precise, compares the ISA mode in PC bit 0. Exception bench T59-T61 (EJ_IBRK, EJ_NMIE, EJ_M16). 11b done 2026-12-16: `EJTAG_DBRK` (0, 1 or 2) data breakpoints with mask, ASID, NoLB/NoSB, byte-lane ignore (BAI) and value compare (BLM); the precise debug data break (DDBL/DDBS) stops a store, or a load comparing no value, before its bus access, and a load comparing a value as its read returns, its register unwritten. Exception bench 680 (new EJ_DBRK, EJ_DBRK_BE). 11c done 2026-12-16: the EJTAG 2.6 TAP on its own clock (IDCODE, IMPCODE, ADDRESS, DATA, CONTROL, ALL, EJTAGBOOT, NORMALBOOT, FASTDATA, BYPASS) with synchronized four-phase handshakes to the core; dmseg processor accesses kept off both buses and served through PrAcc, one at a time, with Psz and the program's byte lanes; dseg unmapped in debug mode; EjtagBrk as DINT; ProbTrap to 0xFF20_0200; EJTAGBOOT enters debug mode at the reset vector with no fetch from boot memory. New probe bench `mips32_1_ejtag_tb`, 74 checks. 11d done 2026-12-16: the `ej_*` ports through `mips32_1x1`, and one TAP chain through the cores of `mips32_1x2` and `mips32_1x4`; board, ASIC and PS1 tops tie the TAPs off. OpenOCD 0.12.0's `mips_m4k` drives the core in simulation through `remote_bitbang` (halt, registers, memory, FASTDATA, step, hardware breakpoint, run from RAM, `reset halt` with EJTAGBOOT), little- and big-endian. The processor-access handshake became two-phase (Gray-coded tags) for FASTDATA streaming, and a fetch past DERET is dropped.** 11e done in simulation 2026-12-17: the ML505 carries the TAP over the FPGA's own JTAG port (a USER3 register playing batches of TCK cycles), with a host bridge from OpenOCD's remote_bitbang to xsdb and hw_server; the ML505 bench passes OpenOCD's 18 checks through it, and FASTDATA needs at least 16 core clocks per TCK.** The ML505 builds again since 2026-12-17 (Yosys synthesizes the core, `BUG-090`). On the board since 2026-12-26: `ml505_ocd_check.tcl` passes 23 of 23 through a Digilent JTAG-SMT2 (the `hw_server` path has not been tried there) | `mips32_1_exception_tb` T59-T63; `mips32_1_ejtag_tb`; `mips32_1_ocd_tb` |
| 12 | 1 KB pages (§2.2, §2.3). **Done 2026-12-19: parameter `SMALL_PAGES` (default 0; ignored in the R3000A mode), also on `mips32_1x1`, `mips32_1x2` and `mips32_1x4`. Config3.SP = 1 and PageGrain.ESP is writable. With ESP set, PageMask.MaskX, EntryHi.VPN2X (which TLB exceptions load) and PFN[27:6] = PA[31:10] come into use; clearing ESP clears them. Entries written with ESP clear keep their 4 KB pages. `verilator_tlb_check` runs both builds: 95 checks by default, 123 with 1 KB pages** | `mips32_1_tlb_tb` T15-T22; `mips32_1x4` `opts_check` |
| 13 | The 4KEc's 32-entry TLB (§2.3). **Done 2026-12-19: the core's `N = 32` was written in step 3 but never built; it needed no RTL change. The wrappers take it as `TLB_ENTRIES` (default 16). `verilator_tlb_check` runs three builds: 111 checks by default, 139 with 1 KB pages, 155 with 1 KB pages and 32 entries** | `mips32_1_tlb_tb` T23 (every entry in use at once); `mips32_1x4` `opts_check` |
| 14 | The options together, and the settings nothing had built. **Done 2026-12-19, no RTL change. `verilator_full_check` runs the branch, R2, refill, CP2, TLB and exception benches on a core with EJTAG, MIPS16e, 1 KB pages, 4 shadow sets and 32 TLB entries at once; the exception tests that check an option is absent stay on the plain core. `verilator_options_check` covers 2 shadow sets and EJTAG without hardware breakpoints** | `FULL` in the directed benches; new `mips32_1_options_tb` |

Steps 1 to 5 change the default build, so the GX150, ML505 and A-E4GX75 regressions run after each one. Step 6 adds no logic to the default build when `R3000A = 0`.

**SoC wrappers (2026-12-16).** The options and inputs are now passed through the wrappers
rather than tied off inside them. `mips32_1x1` takes `SHADOW_SETS`, `EIC_ENABLE`,
`BIG_ENDIAN`, `EJTAG` and `MIPS16` and has ports `hw_irq`, `nmi`, `soft_reset`, `dint`,
`eic_ss`, `eic_local` and `eic_ack`. `mips32_1x2` and `mips32_1x4` take the same options
except `EIC_ENABLE`, since their `hw_irq` is broadcast or routed per core, not presented by
one controller to one core. They have `nmi`, `soft_reset` and `dint` with one bit per core.
The board tops (GX150, ML505, A-E4GX75) and the IADTM_1000 ASIC top tie the new inputs to 0,
so their builds are unchanged. `mips32_1x4`'s `make opts_check` proves the options reach every
core and each input reaches only its own core.

## 5. Decisions

Settled 2026-12-07 (the proposed defaults):

1. **Shadow sets:** `SHADOW_SETS = 1` (none) by default, with 2 and 4 as options.
2. **JTLB size:** 16 dual entries (the 4KEc minimum) by default, 32 as an option (step 13).
3. **PRId:** IADTM's 0x0049_0101 stays.
4. **EJTAG and MIPS16e:** deferred at first; built later behind `EJTAG` (step 9) and `MIPS16` (step 10), both off by default.
