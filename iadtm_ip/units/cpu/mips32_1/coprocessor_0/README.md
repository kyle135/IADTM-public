# Coprocessor 0 (CP0) Design Guide for `mips32_1`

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

Current RTL (`hdl/coprocessor_0.sv`) is a **register-file stub**:

- indexed 32x32 register array,
- supports generic read/write via `cp0_en`, `cp0_we`, `cp0_addr`, `cp0_wdata`,
- always-ready response (`cp0_ready=1`),
- always-usable indicator (`cp0_usable=1`).

This is intentionally minimal and provides a safe integration skeleton for `MFC0/MTC0` datapath validation.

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

1. **Step 1**: Keep current stub behavior, add read-only mask for `PRId`.
2. **Step 2**: Implement `Status/Cause/EPC` semantics with exception write port.
3. **Step 3**: Add `eret` behavior and control outputs.
4. **Step 4**: Add `Count/Compare` timer interrupt.
5. **Step 5**: Add directed+random UVM sequences for exception corner cases.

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
