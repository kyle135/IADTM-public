# Coprocessor 0 (CP0) Design Guide for `mips32_1`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

## 1. Why CP0 Exists

In MIPS32, CP0 is the **privileged control plane** of the processor.

It is responsible for:

- exception/interrupt state capture,
- status and mode control,
- return-from-exception context,
- architectural identity/configuration exposure.

Without CP0, a CPU can execute basic arithmetic and memory operations, but cannot behave as a robust processor in the presence of faults, interrupts, or operating-system style control flow.

---

## 2. Current Implementation Status

Current RTL (`hdl/coprocessor_0.sv`) is a **MIPS32r2-addressed sparse register file** with TLB-management outputs and per-core identity:

- 8-bit `{rd[4:0], sel[2:0]}` composite address (`cp0_addr`) per MIPS32r2 §6.1.
- Sparse named-field register file containing the architecturally distinct slots actually used by the core: Index, Random, EntryLo0, EntryLo1, Context, PageMask, Wired, BadVAddr, Count, EntryHi, Compare, Status, IntCtl, Cause, EPC, EBase, ErrorEPC, and the performance counters PerfCtl0/PerfCnt0/PerfCtl1/PerfCnt1 at `{25, 0..3}` (FEAT-026; events on input `perf_event[7:0]`, Cause.PCI merged into IP7). PRId `{15, 0}`, Config `{16, 0}`, Config1 `{16, 1}`, Config2 `{16, 2}` and Config3 `{16, 3}` identify the core (FEAT-044, FEAT-051 step 4): PRId is the `PRID` parameter (default `0x00490101`); Config reads `0x80000483` at reset (M, MT = TLB, little-endian, AR = 1 for Release 2 since FEAT-051 step 2; parameter `BIG_ENDIAN` = 1 sets BE, bit 15, for `0x80008483`, FEAT-051 step 8) and only its K0 field is writable, with K0 = 2 making kseg0 uncached through output `o_kseg0_cacheable`; Config1 is read-only, with M = 1 (Config2 follows), MMUSize-1 = N-1, the cache fields from parameters `ICACHE_CFG`/`DCACHE_CFG` (default none), PC = 1, C2 = `COP2`, CA = parameter `MIPS16` (FEAT-051 step 10) and FP = `FPU`; Config2 reads `0x80000000` (M = 1, no L2 or L3) and Config3 `0x00000020` (VInt = 1, VEIC = parameter `EIC_ENABLE`, default 0; `0x00000060` with it). IntCtl `{12, 1}` reads IPTI = 7 and IPPCI = 7 in bits [31:26] (the timer and the counter interrupt are both on IP7); VS [9:5] is its only writable field. SRSCtl `{12, 2}` and SRSMap `{12, 3}` follow parameter `SHADOW_SETS` (1, 2 or 4; default 1): HSS reads `SHADOW_SETS` - 1, ESS and PSS are writable, CSS is read-only and EICSS is the set of the last EIC interrupt taken (0 without `EIC_ENABLE`); SRSMap holds SSV7..SSV0. Set fields keep only the bits a set number needs, so with one set both registers read 0. An exception with Status.EXL, ERL and BEV clear moves CSS to PSS and sets CSS to ESS, or to SRSMap[VN] for a vectored interrupt (IV, BEV = 0, VS ≠ 0); ERET with ERL and BEV clear restores CSS from PSS; a soft reset clears all of it and an NMI leaves it. Outputs `o_srs_css` and `o_srs_pss` tell the core's register file. With `EIC_ENABLE` = 1 and Cause.IV = 1, IntCtl.VS ≠ 0 and Status.BEV = 0 (EIC mode), `hw_irq` is an external controller's encoded RIPL: an interrupt is pending when RIPL > Status.IPL (Status[15:10]), vectors to 0x200 + RIPL × VS × 32 and switches to set `eic_ss` instead of SRSMap's; Cause.RIPL and SRSCtl.EICSS are loaded at the take, `o_eic_ack` pulses then, and IP1/IP0, Cause.TI and Cause.PCI leave on `o_eic_local` instead of interrupting the core. With parameter `EJTAG` (FEAT-051 step 9) Debug `{23, 0}`, DEPC `{24, 0}` and DESAVE `{31, 0}` exist and Config1.EP = 1: input `exc_ejtag` with `exception_req` is a debug exception (`exc_ejtag_cause` = {DINT, DBp, DSS}) that sets Debug.DM, loads DEPC and Debug.DBD and changes nothing else; any exception while Debug.DM is set only loads Debug.DExcCode; both vector to 0xBFC0_0480, or with input `i_probtrap` (ECR.ProbTrap, FEAT-086) to 0xFF20_0200 in dmseg; `deret_req` clears DM and returns to DEPC. In debug mode `interrupt_pending`, `o_user_mode` and `o_watch_deferred` are 0, and Count stops unless Debug.CountDM is set. Outputs `o_debug_dm` and `o_debug_sst` tell the core. Unimplemented `{rd, sel}` pairs read as zero and silently absorb writes (PRA §6.1).
- `CORE_ID` parameter wired to the read-only `EBase[CPUNum]` field; `mips32_1x2` and `mips32_1x4` set it per core (0..3) so SMP boot code can identify which physical core it runs on.
- Optional `PIPELINED_READ` mode registers the sparse read mux using `cp0_raddr` from the preceding pipeline stage; `mips32_1` enables it so MFC0 data is aligned with the instruction entering EX. Same-edge MTC0, TLBR, TLBP, Count, and Random updates are forwarded into the read result.
- TLB management outputs (`tlb_we`, `tlb_index`, `tlb_entry_hi`, `tlb_entry_lo0`, `tlb_entry_lo1`, `tlb_page_mask`, `tlb_asid[7:0]`) drive the `u_immu`/`u_dmmu` instances in response to `TLBWI` (uses `Index`) and `TLBWR` (uses `Random`, then HW-decrements). The registers have the 4KEc formats since FEAT-051 step 3 (2026-12-11), each with a software write mask: Index P[31] (read-only), Index[3:0]; Random[3:0], read-only, counting down from 15 to Wired, reset to 15 by any Wired write; EntryLo0/1 PFN[25:6], C[5:3], D, V, G; Context PTEBase[31:23] (BadVPN2[22:4] is written only by TLB exceptions); PageMask Mask[28:13]; EntryHi VPN2[31:13], ASID[7:0]. TLBR loads EntryHi, EntryLo0, EntryLo1 and PageMask; TLBP writes Index.
- A TLB Refill, Invalid or Modified exception loads EntryHi.VPN2 and Context.BadVPN2 from the faulting address. A Machine Check (ExcCode 24, from `mips32_1` when a TLB write would duplicate an entry) sets Status.TS.
- Reset behavior: `Random[3:0] = N-1`, `Status.BEV = 1` (boot vectors in `BFC0_xxxx`), `Status.ERL = 1` (kuseg unmapped, ERET returns to ErrorEPC), `Config.K0 = 3`, all other architectural state cleared.
- Always-ready response (`cp0_ready = 1`) and always-usable indicator (`cp0_usable = 1`).
- Privilege outputs for the core's decode and MMUs (BUG-055): `o_user_mode` (Status.KSU = user with EXL and ERL clear; supervisor mode is not implemented, so KSU = 01 is kernel) and `o_status_cu` (Status.CU2, CU1, CU0; CU2 since the CP2 port, parameter `COP2` sets Config1.C2). `mips32_1` raises Coprocessor Unusable from them, and input `exc_ce` writes Cause.CE on every exception entry (the coprocessor for a Coprocessor Unusable, 0 otherwise).

- Exception entry (`exception_req`, highest priority, overriding a same-cycle MTC0): Cause.ExcCode, Cause.CE, BadVAddr when `exc_bad_vaddr_we`, Status.EXL ← 1; EPC and Cause.BD only when EXL was clear. `exception_vector` is the refill (0x000, a TLB miss with EXL clear), interrupt (0x200 with Cause.IV) or general (0x180) offset from `0xBFC0_0200` (BEV) or EBase. With Cause.IV = 1, BEV = 0 and IntCtl.VS ≠ 0 the interrupt offset is 0x200 + VN × VS × 32 (vectored interrupts, FEAT-051 step 4): VN is the highest line in `IP & IM`, IP7 = 7 down to IP0 = 0. VS = 0 or BEV = 1 keep the single 0x200 vector. An exception with `exc_nmi` or `exc_soft_reset` set is an NMI or a soft reset instead (FEAT-051 step 4): `exception_vector` is `0xBFC0_0000`, ErrorEPC ← `exc_epc`, Status BEV ← 1, TS ← 0, ERL ← 1 and NMI or SR ← 1; EPC, Cause and EXL are untouched, and a soft reset also returns Config.K0 to 3 and clears PerfCtl0/1.IE. Status.SR and Status.NMI can be cleared by MTC0 but not set.
- `ERET` (`eret_req`): clears ERL and returns to ErrorEPC while ERL is set, otherwise clears EXL and returns to EPC.
- Interrupts: `interrupt_pending` = IE and not EXL or ERL and an unmasked Cause.IP bit; IP[7:2] are `hw_irq` live, with the timer (Count == Compare sets Cause.TI, an MTC0 to Compare clears it) and the counter overflow (Cause.PCI) merged into IP7.
- Status.FR is writable only with `FPU = 1` (`o_status_fr` selects CP1's FPR mode).

The bench `hvl/coprocessor_0_interrupt_tb.sv` checks the interrupt logic, the pipelined read forwarding (MTC0, TLBR, TLBP), Config/PRId and the privilege outputs.

---

## 3. CP0 in the Pipeline Context

```mermaid
flowchart LR
    ID[Decode] --> RD[Register Decode]
    RD -->|MTC0| CP0W[CP0 Write Path]
    CP0R[CP0 Read Path] -->|MFC0| WB[Writeback Mux]
    EXC[Exception Events] --> CP0S[CP0 State Update]
    CP0S --> EPC[EPC Register]
    CP0S --> CAUSE[CAUSE Register]
    CP0S --> STATUS[STATUS Register]
    EPC --> CTRL[Control/PC Redirect]
```

Interpretation:

- `MTC0` writes software-controlled CP0 registers.
- exception hardware writes privileged state (EPC/Cause/Status bits).
- `MFC0` returns CP0 register data to GPR writeback.

---

## 4. Register Taxonomy (Practical Subset)

For this core, implement in stages.

### Stage A (minimum useful)

1. `Status` (index 12)
2. `Cause`  (index 13)
3. `EPC`    (index 14)
4. `PRId`   (index 15, read-only)

### Stage B (timer/interrupt utility)

1. `Count`   (index 9)
2. `Compare` (index 11)

### Stage C (memory management path)

1. `EntryHi/EntryLo0/EntryLo1/PageMask/Context/Wired/Random/Index` (implemented, 4KEc formats since 2026-12-11)

All three stages are implemented.

The package file `hdl/coprocessor_0_hdl_pkg.sv` now includes a broader CP0 index map and selected bitfield constants for `Status/Cause`.

---

## 5. Essential Bitfields

### Status Register (selected)

- `IE`  : global interrupt enable
- `EXL` : exception level
- `ERL` : error level
- `KSU` : privilege mode
- `IM`  : interrupt mask bits
- `BEV` : bootstrap vector control

### Cause Register (selected)

- `ExcCode` : exception class code
- `IP`      : interrupt pending bits
- `IV`      : interrupt vector mode
- `BD`      : exception happened in delay slot
- `CE`      : coprocessor named by a Coprocessor Unusable exception (written from `exc_ce`)

### EPC Register

- stores return PC for `eret`.
- if exception happened in delay slot, EPC usually points to branch instruction address (architecture-dependent handling details).

---

## 6. Exception Entry Algorithm (Academic Form)

On exception event `E` with fault PC `P` and delay-slot flag `BD`:

$$
\begin{aligned}
\text{EPC} &\leftarrow P_{\text{architectural}} \\
\text{Cause.ExcCode} &\leftarrow E \\
\text{Cause.BD} &\leftarrow BD \\
\text{Status.EXL} &\leftarrow 1
\end{aligned}
$$

Then redirect fetch to exception vector determined by `Status.BEV` and vector policy.

On `eret` (Status.ERL takes precedence; it is set at reset):

$$
\text{if ERL: } \text{Status.ERL} \leftarrow 0,\; PC \leftarrow \text{ErrorEPC} \qquad \text{else: } \text{Status.EXL} \leftarrow 0,\; PC \leftarrow \text{EPC}
$$

EPC and Cause.BD are written only when EXL was clear, so a nested exception keeps the first
return address.

---

## 7. Priority Rules You Should Implement

When multiple writes target CP0 state in same cycle, use deterministic precedence:

1. hardware exception writes (highest)
2. timer/interrupt side effects
3. software `MTC0` writes (lowest)

This prevents software from accidentally overwriting architecturally required exception state in the same cycle.

---

## 8. Suggested CP0 Microarchitecture

```mermaid
flowchart TB
    SW[MTC0 write request] --> ARB[CP0 write-priority arbiter]
    HW[Exception/Interrupt events] --> ARB
    TMR[Count/Compare event] --> ARB
    ARB --> REGS[CP0 register bank]
    REGS --> MFC0[MFC0 read mux]
    REGS --> CTRL[Control outputs: EXL/IE/IM/EPC]
```

Key recommendation: keep CP0 internally split into

- **software-visible register storage**, and
- **event-driven state update logic**.

This keeps correctness and verification tractable.

---

## 9. Verification Checklist (Must Have)

1. `MTC0` then `MFC0` returns same value for writable fields.
2. Read-only fields (e.g., `PRId`) ignore writes.
3. Exception event sets `EXL`, writes `EPC`, updates `Cause` fields.
4. `eret` clears `EXL` and restores PC from `EPC`.
5. Delay-slot exception sets `Cause.BD` correctly.
6. Masked interrupts do not trigger when `Status.IE=0` or corresponding `IM` bit is 0.
7. Timer compare interrupt behavior for `Count/Compare` is stable and clearable.
8. Vectored interrupts: each legal VS (1, 2, 4, 8, 0x10) and each vector number 0 to 7, the highest pending and enabled line winning, VS ignored with BEV = 1 or IV = 0.
9. NMI and soft reset: the reset vector, ErrorEPC, Status BEV/TS/SR/NMI/ERL, EPC, Cause and EXL untouched, ERET to ErrorEPC, SR and NMI clear-only, a soft reset restoring Config.K0 and clearing PerfCtl IE (`make verilator_interrupt_all`, 65 checks).

---

## 10. Integration Notes for `mips32_1`

`mips32_1` drives CP0 from its EX stage and consumes these outputs:

- `exception_taken` / `exception_vector`: redirect the PC (exception vector, EPC or ErrorEPC) and flush IF to EX
- `interrupt_pending`: raises the interrupt in the EX-stage priority encoder
- `cp0_rdata` (pipelined): MFC0 data
- `tlb_we` (gated in `mips32_1` to `tlb_we_commit`), `tlb_index`, `tlb_entry_hi`, `tlb_entry_lo0`, `tlb_entry_lo1`, `tlb_page_mask`, `tlb_asid`: both MMUs
- `tlb_read_entry_hi`, `tlb_read_entry_lo0`, `tlb_read_entry_lo1`, `tlb_read_page_mask`, `tlb_probe_hit`/`tlb_probe_index` (inputs, from `u_immu`): TLBR and TLBP results
- `o_status_erl`, `o_kseg0_cacheable`, `o_user_mode`: both MMUs
- `o_status_cu`, `o_user_mode`: Coprocessor Unusable decode; `o_status_fr`: CP1

---

## 11. Learning-Friendly Roadmap

1. **Step 1** *(done in Rev 4.8)*: Migrate to MIPS32r2 `{rd, sel}` 8-bit addressing; sparse named-field register file; `CORE_ID` → `EBase[CPUNum]`; EBase software-write mask covering only [29:12]; TLB management outputs feeding `u_immu`/`u_dmmu`; inline SVA for the EBase[CPUNum] read-only contract.
2. **Step 2** *(done)*: `Status/Cause/EPC` semantics with a hardware exception write port, EPC capture with branch-delay-slot adjustment.
3. **Step 3** *(done)*: `ERET` and the exception-control outputs (`exception_taken`, `exception_vector`) consumed by `program_counter`.
4. **Step 4** *(done)*: `Count/Compare` timer interrupt — Count increments every cycle; Count == Compare raises IP7.
5. **Step 5** *(done)*: directed and random exception sequences (`mips32_1_sequence_exception`, `mips32_1_exception_tb`, `mips32_1_assert_tb`) and the UVM predictor's exception check (`VER-038`).

What comes next is the 4KEc map ([`../doc/MIPS32_1_4KEC_R3000A_MAP.md`](../doc/MIPS32_1_4KEC_R3000A_MAP.md) §2.2): the 4KEc's CP0 registers and formats, then the R3000A CP0 for the R3000A mode. The TLB registers are done (step 3, 2026-12-11); Vectored interrupts, NMI/soft reset and the shadow sets (SRSCtl, SRSMap) are done (step 4, 2026-12-14), and so is the EIC option (2026-12-16), which completes step 4. Step 5 is done (2026-12-16). HWREna {7,0} (2026-12-16) keeps bits [3:0], reset 0, and goes to the core on `o_hwrena` for RDHWR's user-mode check; LLAddr {17,0} (2026-12-16) reads `{4'b0, ll_paddr[31:4]}` from the core's input `ll_paddr`, read-only. WatchLo {18,0} and WatchHi {19,0} are one Watch pair (Config1.WR = 1): the core compares addresses against `o_watchlo`/`o_watchhi` and reports matches on `watch_hit` (setting WatchHi's I/R/W status bits, which writing 1 clears) and, while `o_exl_or_erl` holds a match back, on `watch_defer`, which sets Cause.WP; `o_watch_deferred` (WP with EXL and ERL clear) asks the core for the deferred exception. Config3's other fields (SP, MT, SM, TL, LPA, DSPP, ULRI) read 0, as on the 4KEc. The R3000A mode's CP0 is a separate module, `hdl/coprocessor_0_r3000a.sv` (step 6, 2026-12-08); with `TLB_ENABLE = 1` (2026-12-12) it adds the R3000's Index, Random, EntryLo, Context and EntryHi, TLBR/TLBP and SR.TS. See the core README §6.7.

---

## 12. Common Mistakes (and Fixes)

1. Mixing software and hardware writes without priority ordering.
- Fix: central write arbiter with explicit precedence.

2. Forgetting BD semantics for branch-delay exceptions.
- Fix: carry delay-slot metadata into exception unit.

3. Exposing writable fields that should be read-only or partially writable.
- Fix: per-register write masks.

4. Not flushing/redirecting pipeline consistently on exception/eret.
- Fix: single control-point for flush + PC mux select.

---

## 13. Mental Model

CP0 is not just “more registers.”

It is the **architectural contract** between:

- normal instruction execution,
- privileged control software,
- and asynchronous machine events.

Once CP0 is complete, your core transitions from demo-grade execution engine to a processor that can support structured control flow under real fault and interrupt conditions.
