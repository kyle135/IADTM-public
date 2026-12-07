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
- Sparse named-field register file containing the architecturally distinct slots actually used by the core: Index, Random, EntryLo0, Wired, Count, EntryHi, Compare, Status, IntCtl, Cause, EPC, EBase, ErrorEPC, and the performance counters PerfCtl0/PerfCnt0/PerfCtl1/PerfCnt1 at `{25, 0..3}` (FEAT-026; events on input `perf_event[7:0]`, Cause.PCI merged into IP7). PRId `{15, 0}`, Config `{16, 0}` and Config1 `{16, 1}` identify the core (FEAT-044): PRId is the `PRID` parameter (default `0x00490101`); Config reads `0x80000083` at reset (M, MT = TLB, little-endian, Release 1) and only its K0 field is writable, with K0 = 2 making kseg0 uncached through output `o_kseg0_cacheable`; Config1 is read-only, with MMUSize-1 = N-1, the cache fields from parameters `ICACHE_CFG`/`DCACHE_CFG` (default none), PC = 1 and FP = `FPU`. Unimplemented `{rd, sel}` pairs read as zero and silently absorb writes (PRA §6.1).
- `CORE_ID` parameter wired to the read-only `EBase[CPUNum]` field; `mips32_1x2` overrides it per core (0..3) so SMP boot code can identify which physical core it runs on.
- Optional `PIPELINED_READ` mode registers the sparse read mux using `cp0_raddr` from the preceding pipeline stage; `mips32_1` enables it so MFC0 data is aligned with the instruction entering EX. Same-edge MTC0, TLBR, TLBP, Count, and Random updates are forwarded into the read result.
- TLB management outputs (`tlb_we`, `tlb_index`, `tlb_entry_hi`, `tlb_entry_lo`, `tlb_asid`) drive the `u_immu`/`u_dmmu` instances in response to `TLBWI` (uses `Index`) and `TLBWR` (uses `Random`, then HW-decrements).
- Reset behavior: `Random[13:8] = N-1`, `Status[BEV] = 1` (boot vectors in `BFC0_xxxx`), all other architectural state cleared.
- Always-ready response (`cp0_ready = 1`) and always-usable indicator (`cp0_usable = 1`).
- Privilege outputs for the core's decode and MMUs (BUG-055): `o_user_mode` (Status.KSU = user with EXL and ERL clear; supervisor mode is not implemented, so KSU = 01 is kernel) and `o_status_cu` (Status.CU2, CU1, CU0; CU2 since the CP2 port, parameter `COP2` sets Config1.C2). `mips32_1` raises Coprocessor Unusable from them, and input `exc_ce` writes Cause.CE on every exception entry (the coprocessor for a Coprocessor Unusable, 0 otherwise).

What's still missing from Stage A is the architectural **semantics** of Status/Cause/EPC: the registers store and read back, but no exception event drives them, and no `ERET` exists yet. The completion roadmap (steps 1–5 below) tracks that work.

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

### Stage C (memory management path, optional for now)

1. `EntryHi/EntryLo/PageMask/Wired/Random/Index`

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

On `eret`:

$$
\text{Status.EXL} \leftarrow 0, \quad PC \leftarrow \text{EPC}
$$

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

---

## 10. Integration Notes for `mips32_1`

The main core already has CP0 datapath plumbing for `MFC0/MTC0`.

To complete system behavior, integrate these control signals from CP0 into core control:

- `exception_taken`
- `eret_taken`
- `cp0_epc_value`
- `global_interrupt_enable`
- optional: decoded interrupt pending output

PC redirection and pipeline flush policy should consume those signals.

---

## 11. Learning-Friendly Roadmap

1. **Step 1** *(done in Rev 4.8)*: Migrate to MIPS32r2 `{rd, sel}` 8-bit addressing; sparse named-field register file; `CORE_ID` → `EBase[CPUNum]`; EBase software-write mask covering only [29:12]; TLB management outputs feeding `u_immu`/`u_dmmu`; inline SVA for the EBase[CPUNum] read-only contract.
2. **Step 2**: Implement `Status/Cause/EPC` semantics with a hardware exception write port. Status field write masks (KSU, IE, EXL, ERL); Cause read-only ExcCode update path; EPC capture with branch-delay-slot adjustment.
3. **Step 3**: Add `ERET` behavior and exception-control outputs (`exception_taken`, `eret_taken`, `cp0_epc_value`, `global_interrupt_enable`) consumed by the `program_counter` flush/redirect logic.
4. **Step 4**: Add `Count/Compare` timer interrupt — Count auto-increments every cycle; Compare match raises `IP[7]`.
5. **Step 5**: Add directed + random UVM sequences for exception corner cases; extend `coprocessor_0_predictor` with cycle-tick-driven Random auto-decrement so multi-read Random sequences can be scoreboarded.

This sequence gets you from educational stub to OS-capable control substrate.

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
