# mips32_1x2 — Dual-Core MIPS32 CPU Complex

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

**Company:** It's All Digital To Me
**Engineer:** Kyle D. Gilsdorf
**License:** [CERN-OHL-P-2.0](../../../../LICENSE)

---

`mips32_1x2` is a synthesizable dual-core MIPS32 CPU complex (MIPS32 Release 1 ISA with an
R2-style CP0, inherited from `mips32_1`) that aggregates two `mips32_1` scalar 5-stage
in-order pipelines, each with its own MMU/TLB and CP0/CP1, behind shared AHB-Lite
instruction and data arbiters, shared direct-mapped I- and D-caches, and an upstream
DDR/peripheral fabric. It masters dual AHB-Lite buses (instruction + data) and is
targeted at FPGA and experimental Linux-capable SoC research. This README is an
architecture / bring-up-plan document: the individual core is UVM-verified, while
complex-level integration and bring-up are still in progress.

---

## Table of Contents

1. [Overview](#1-overview)
2. [Programmer's Model](#2-programmers-model)
   - 2.1 [Architectural Registers (per-core state)](#21-architectural-registers-per-core-state)
   - 2.2 [Memory Model & Address Space](#22-memory-model--address-space)
3. [Architecture](#3-architecture)
   - 3.1 [Pipeline / Datapath](#31-pipeline--datapath)
   - 3.2 [Hazards & Control](#32-hazards--control)
   - 3.3 [Implemented Core Features](#33-implemented-core-features)
   - 3.4 [Top-Level Architecture](#34-top-level-architecture)
   - 3.5 [MMU Architecture](#35-mmu-architecture)
   - 3.6 [CP0 — System Control Coprocessor](#36-cp0--system-control-coprocessor)
   - 3.7 [CP1 — Floating Point Unit](#37-cp1--floating-point-unit)
   - 3.8 [AHB Architecture](#38-ahb-architecture)
4. [Module / File Reference](#4-module--file-reference)
5. [Parameters](#5-parameters)
6. [External Interface](#6-external-interface)
   - 6.1 [Clocks and Resets](#61-clocks-and-resets)
   - 6.2 [Instruction AHB Master Group](#62-instruction-ahb-master-group)
   - 6.3 [Data AHB / Peripheral / DDR Group](#63-data-ahb--peripheral--ddr-group)
7. [Instruction Set Coverage](#7-instruction-set-coverage)
   - 7.1 [Instruction Families](#71-instruction-families)
8. [Verification](#8-verification)
   - 8.1 [Files / Components](#81-files--components)
   - 8.2 [Test Cases / Workloads](#82-test-cases--workloads)
   - 8.3 [How to Run](#83-how-to-run)
9. [Synthesis Results](#9-synthesis-results)
   - 9.1 [Flow](#91-flow)
   - 9.2 [Mapped Synthesis (sky130hd)](#92-mapped-synthesis-sky130hd)
   - 9.4 [Routed Layout on Nangate45](#94-routed-layout-on-nangate45)
10. [Bring-Up / Integration Plan](#10-bring-up--integration-plan)
    - 10.1 [Memory Map](#101-memory-map)
    - 10.2 [SMP Status](#102-smp-status)
    - 10.3 [Boot Strategy](#103-boot-strategy)
    - 10.4 [Exception Flow](#104-exception-flow)
    - 10.5 [TLB Refill Flow](#105-tlb-refill-flow)
    - 10.6 [FPGA Bring-Up Recommendations](#106-fpga-bring-up-recommendations)
    - 10.7 [Verification Priorities](#107-verification-priorities)
    - 10.8 [Long-Term Goals](#108-long-term-goals)
11. [Open Items](#11-open-items)
12. [Revision History](#12-revision-history)
13. [Project Assessment](#13-project-assessment)
- [Design Gates](#design-gates)

---

## 1. Overview

`mips32_1x2` is a synthesizable dual-core MIPS32 CPU complex targeting FPGA and experimental Linux-capable SoC research. The complex integrates two `mips32_1` scalar in-order pipelines, shared AHB-Lite instruction and data interconnects, a software-managed MMU/TLB subsystem, CP0 system control coprocessors, CP1 floating-point units, and an upstream-facing DDR/peripheral architecture.

The project is currently in RTL bring-up stage with individual-core UVM validation complete and subsystem-level integration in progress.

The architecture is intentionally designed around:

- MIPS32 privilege and exception semantics (R2-style CP0)
- Software-managed TLB refill flow
- Linux-style virtual memory support
- FPGA-first implementation constraints
- Simplicity-first SMP topology
- AHB-Lite interconnects for observability and debug

The current design target is:

```text
Single-core Linux bring-up first
→ SMP enablement later
→ cache coherency and scalability afterward
```

The long-term architecture goal is:

```text
FPGA-soft MIPS32 multicore Linux-capable CPU subsystem
```

The near-term bring-up goal is:

```text
single-core ROM firmware
→ UART console
→ exception handling
→ timer interrupt
→ TLB refill
→ Linux early printk
```

The programmer's model is summarized in [§2](#2-programmers-model), the microarchitecture in
[§3](#3-architecture), the top-level interface in [§6](#6-external-interface), and the ISA in
[§7](#7-instruction-set-coverage). Forward-looking bring-up and integration content (memory
map, boot phases, exception/TLB-refill flows, FPGA bring-up, SMP, long-term goals) lives in
[§10](#10-bring-up--integration-plan).

**Last verification result (2026-12-07, Verilator 5.052):** core-level UVM 1,522 commits and 451 writebacks with `UVM_ERROR` 0 (`mips32_1` rev 7.32); dual-core wrapper smoke 12/12 (booting through port B), AHB decoder 10/10, data-arbiter repro pass and LL/SC invalidation 5/5 (all four `make verilator_all` benches pass with that run). Interrupt delivery through the complex: `mips32_1x2_irq_tb` 18/18 (2026-12-09): each `hw_irq` line reaches both cores with the matching `Cause.IP` bit, and a core held in reset takes nothing.

The following table summarizes the implementation maturity of the major architectural subsystems within the current RTL revision. The current multicore/SMP support level is summarized below.

| Area | What it does | Status | Notes |
|---|---|---|---|
| Scalar pipeline | Executes one scalar `mips32_1` core with five-stage in-order behavior. | Functional | Core-level UVM regression is passing. |
| MMU/TLB | Translates virtual addresses and manages software-loaded TLB state. | Implemented | Each core has its own I-MMU, D-MMU and 16-entry TLB; nothing is shared. |
| CP0 | Provides privileged state, exception control, and TLB management. | Implemented | Core-level exception source and commit checks pass. |
| CP1 | Provides single-precision floating-point execution and control. | Implemented (single precision) | No double precision; RECIP, RSQRT and CVT.D.S trap as Unimplemented Operation. |
| AHB arbitration | Arbitrates instruction and data bus access across the two cores. | Functional | Keeps shared interconnect traffic ordered. |
| Multi-core topology | Aggregates two scalar cores into one SMP-style complex. | Functional | Controlled per-core release and shared-path atomic ordering are verified. |
| Boot ROM | Supplies reset/bring-up code for early firmware execution. | Implemented | 64 KB AHB ROM initialized from `boot_rom.hex`. |
| DDR integration | Connects the complex to external memory. | External | Upstream board / controller dependent. |
| UART integration | Provides early serial console support. | Planned upstream | Needed for ROM banner and bring-up diagnostics. |
| Interrupt controller | Collects and routes interrupt sources to the cores. | Optional (`IRQ_CTRL`) | With `IRQ_CTRL` = 1, `mips32_1x4_irq_ctrl` on the shared data bus: a mask of `hw_irq` lines per core, eight IPI messages per core, `START_PC` and `CORE_RUN` (window `0x1FFE_0000`). Without it `hw_irq[5:0]` reaches every core. The CP0 timer is per core. |
| Linux boot | Runs the full OS bring-up path. | Not attempted | Deferred until MMU/exception flow stabilizes. |
| SMP coherency | Keeps core data views coherent and provides atomic synchronization. | Shared-cache baseline | One shared D-cache serializes data visibility; remote stores invalidate LL reservations; `SYNC` drains older memory operations. Private-cache scalability is not implemented. |
| Complex-level simulation | Exercises reset, controlled secondary release, boot fetch, AHB wait states, arbitration, and LL/SC invalidation. | Pass | Wrapper 12/12; decoder 10/10; data arbiter pass; LL/SC 5/5. |
| Core-level UVM regression | Validates the core pipeline and architectural behavior. | Pass | 1,522 commits, 451 writebacks, `UVM_ERROR` 0 (2026-11-24). |

---

## 2. Programmer's Model

The software-visible architectural state of `mips32_1x2` is the union of two identical
`mips32_1` per-core states: a MIPS32 general-purpose register file plus the per-core CP0
control plane and per-core CP1 floating-point state. The CP0 control registers (the
exception/interrupt/TLB control plane) are documented as an architectural subsystem in
[§3.6](#36-cp0--system-control-coprocessor); CP1 floating-point state in
[§3.7](#37-cp1--floating-point-unit).

### 2.1 Architectural Registers (per-core state)

Each `mips32_1` core presents a classic MIPS32 architectural register set: a `32 × 32-bit`
general-purpose register file plus the `Hi`/`Lo` multiply/divide accumulators and the program
counter, supplemented by the CP0 system-control registers and the CP1 floating-point register
file. The per-core CP0 register set (`Status`, `Cause`, `EPC`, `EntryHi`, `EntryLo0`, `Index`,
`Random`, `Wired`, `Compare`, `Count`, `EBase`, `CORE_ID`/`CPUNum`) is tabulated in
[§3.6](#36-cp0--system-control-coprocessor); the CP1 floating-point register file (`FPR`,
`FCSR`) in [§3.7](#37-cp1--floating-point-unit). For full per-mnemonic GPR ISA detail see the
referenced `mips32_1` README ([§7](#7-instruction-set-coverage)).

### 2.2 Memory Model & Address Space

The complex masters 32-bit AHB-Lite instruction and data buses. Virtual addressing follows
the standard MIPS-style segmented virtual-address model; the segment of a virtual address
selects TLB-translated vs. direct-mapped access and the cache mode (see
[§3.5](#35-mmu-architecture) for the full segment table). The physical memory map exposed by
the AHB decoder, and the planned peripheral layout, are documented as plan content in
[§10.1 Memory Map](#101-memory-map). The reset vector is `0xBFC0_0000` (boot ROM at physical
`0x1FC0_0000`, reached uncached through `kseg1`); the recommended exception-vector layout is
in [§10.4 Exception Flow](#104-exception-flow).

---

## 3. Architecture

`mips32_1x2` is a dual-core complex of scalar 5-stage in-order MIPS32 pipelines sharing
AHB-Lite interconnects and caches, each core with its own software-managed MMU/TLB and
CP0/CP1 coprocessors. This section documents the microarchitecture as-built; *plan* material
(memory map, boot strategy, exception/TLB-refill bring-up flows, FPGA bring-up, SMP roadmap)
lives in [§10](#10-bring-up--integration-plan).

### 3.1 Pipeline / Datapath

Each `mips32_1` core is a scalar five-stage in-order pipeline (one instruction in flight per
stage; nominally one instruction per cycle absent hazards). Branches resolve in RD; loads,
stores and the MMU access happen in EX, and the write-back is combinational at the end of EX.
See the [`mips32_1` README](../mips32_1/README.md) §3.1 for the as-built detail.

```text
IF → ID → RD → EX → WB
```

#### 3.1.1 Pipeline Block Diagram

```mermaid
flowchart LR
    IF[IF
Instruction Fetch] --> ID[ID
Decode]
    ID --> RD[RD
Register Read / Branch]
    RD --> EX[EX
ALU / Load / Store / CP Ops]
    EX --> WB[WB
Register Writeback]

    WB -. write-before-read bypass .-> RD

    CP0[CP0
Status / Cause / EPC / TLB Control] <--> EX
    CP1[CP1
Floating Point Unit] <--> EX
    MMU[D-MMU / TLB] <--> EX
    IFMMU[I-MMU / TLB] <--> IF
```

#### 3.1.2 Exception Flush Concept

```text
older instructions       faulting instruction       younger instructions
      commit        →        capture EPC        →        flushed
```

The faulting instruction must either complete architecturally or be precisely restartable through `EPC` and `ERET`.

### 3.2 Hazards & Control

The per-stage control points and their bring-up importance:

| Pipeline Point | Function | Bring-Up Importance |
|---|---|---|
| IF redirect | Selects reset, branch, exception, and `ERET` target PCs. | Critical for reset-vector fetch and exception recovery. |
| RD hazard handling | Re-reads operands each cycle with write-before-read bypass; holds on memory, divide, CP1 and CP2 stalls. | Prevents compiler-generated code from observing stale values. |
| EX exception detect | Detects arithmetic, syscall, break, reserved-instruction, and coprocessor exceptions. | Required for architectural exception correctness. |
| EX memory fault detect | Detects address-error and TLB faults on loads and stores (loads and stores run in EX). | Required for MMU and Linux paging. |
| WB commit | Commits architectural register state. | Must be suppressed on killed/flushed instructions. |

### 3.3 Implemented Core Features

The table below summarizes the major architectural capabilities currently implemented inside each `mips32_1` processing core.

| Feature | What it does | Status |
|---|---|---|
| Integer ALU | Performs integer arithmetic and logic on GPR operands. | yes |
| Branch delay slots | Executes the architectural delay-slot instruction before branch redirection. | yes |
| Forwarding network | Reuses in-flight results to avoid unnecessary pipeline stalls. | yes |
| Load-use hazard handling | Holds dependent instructions until a loaded value is written back. | yes |
| CP0 interface | Exposes privileged register access and exception control. | yes |
| CP1 interface | Exposes floating-point register and control access. | yes |
| MMU translation | Converts virtual addresses to physical addresses through the TLB. | yes |
| AHB instruction bus | Fetches instructions from the shared memory fabric. | yes |
| AHB data bus | Reads and writes data memory and peripherals. | yes |
| Exceptions | Captures synchronous faults and redirects control flow. | yes |
| Interrupts | Accepts asynchronous interrupt requests from the system. | yes |
| TLB refill support | Supports software-driven refill handling through CP0. | yes |

### 3.4 Top-Level Architecture

```text
                      mips32_1x2

    ┌──────────────────────────────────────────────┐
    │                                              │
    │   2× mips32_1 scalar pipelines               │
    │                                              │
    │   Shared instruction AHB arbiter             │
    │   Shared data AHB arbiter                    │
    │                                              │
    │   ahb_decoder                                │
    │     ├── boot ROM window                      │
    │     ├── peripheral bus                       │
    │     └── DDR window                           │
    │                                              │
    │   Per-core CP0, CP1 and MMU/TLB              │
    │                                              │
    │   Shared I-cache (after the I arbiter)       │
    │   Shared D-cache (DDR window of the decoder) │
    │                                              │
    └──────────────────────────────────────────────┘
```

### 3.5 MMU Architecture

The MMU implements a software-managed MIPS-style translation architecture.

#### 3.5.1 Design Philosophy

The MMU intentionally avoids hardware page walking.

Instead:

```text
TLB miss
 → exception
 → software refill handler
 → TLBWI/TLBWR
 → ERET
```

This matches classic MIPS operating-system expectations and significantly simplifies FPGA implementation.

#### 3.5.2 Address Segments

The MMU implements a MIPS-style segmented virtual address model. Segment decode determines whether an access is translated through the TLB or directly mapped to physical memory.

The MMU implements the standard MIPS virtual-memory segmentation model shown below.

| Segment | Virtual Address Range | Translation Mode | Cache Mode | Privilege | Description |
|---|---:|---|---|---|---|
| `kuseg` | `0x0000_0000`–`0x7FFF_FFFF` | TLB translated (unmapped, paddr = vaddr, while Status.ERL is set, as it is at reset) | From TLB entry (uncached while ERL is set) | User / kernel | User-space virtual address region. Linux user processes normally execute from this range. |
| `kseg0` | `0x8000_0000`–`0x9FFF_FFFF` | Direct mapped | Cached | Kernel only | Kernel direct-map region. Virtual address bits are translated to low physical memory without a TLB lookup. Useful for kernel RAM access once caches exist. |
| `kseg1` | `0xA000_0000`–`0xBFFF_FFFF` | Direct mapped | Uncached | Kernel only | Uncached direct-map region. Recommended for boot ROM, UART, timer, low-level firmware, and early bring-up before cache/MMU confidence. |
| `kseg2` | `0xC000_0000`–`0xDFFF_FFFF` | TLB translated | From TLB entry | Kernel only | Kernel mapped virtual region. Useful for vmalloc-style mappings, device mappings, and high kernel virtual memory. |
| `kseg3` | `0xE000_0000`–`0xFFFF_FFFF` | TLB translated | From TLB entry | Kernel only | Kernel mapped region often reserved for privileged/debug mappings depending on the operating-system port. |

##### 3.5.2.1 Direct-Mapped Translation

For early bring-up, `kseg1` is the most important segment because it bypasses the TLB and caches.

Recommended early firmware access pattern:

```text
Boot ROM  → kseg1 / uncached
UART      → kseg1 / uncached
Timer     → kseg1 / uncached
RAM test  → kseg1 / uncached first
```

Typical direct-map behavior:

```text
kseg0 VA 0x8000_0000 → PA 0x0000_0000
kseg1 VA 0xA000_0000 → PA 0x0000_0000
```

This lets firmware run before page tables, TLB entries, and exception handlers are fully validated.

##### 3.5.2.2 TLB-Translated Regions

The following segments require a valid TLB entry:

```text
kuseg
kseg2
kseg3
```

For these regions, the MMU performs:

```text
virtual page number + ASID
 → TLB lookup
 → physical frame number + page attributes
 → physical address
```

If translation fails, the MMU raises one of the following fault classes:

```text
TLB miss
TLB invalid
TLB modified
```

These faults must be converted into precise CP0 exceptions before Linux can rely on the MMU.

##### 3.5.2.3 Bring-Up Recommendation

Initial software should avoid translated addresses until exception entry and `ERET` are known-good.

Recommended sequence:

```text
1. Execute from kseg1 boot ROM
2. Print over kseg1 UART
3. Test RAM through kseg1
4. Install fixed wired TLB entries
5. Trigger controlled TLB miss
6. Validate refill handler
7. Move toward normal mapped kernel execution
```

#### 3.5.3 TLB

The Translation Lookaside Buffer is a small, fully-associative, software-managed structure used to translate virtual pages into physical frames. Each core has its own TLB, written through CP0 and looked up by that core's instruction and data MMUs.

The current TLB implementation parameters are summarized below.

| Property | Value | Description |
|---|---:|---|
| Entries | 16 | Number of translation entries available to software. Small but sufficient for early firmware and initial Linux experiments. |
| Associativity | Fully associative | Every lookup compares against all entries, simplifying software-visible behavior. |
| Page size | 4 KB | Current fixed page size. Matches the simplest Linux bring-up target. |
| ASID support | yes | Allows multiple address spaces to coexist without flushing the entire TLB on every context switch. |
| Global bit | yes | Allows mappings to match regardless of ASID. Useful for kernel mappings shared by all processes. |
| Dirty bit | yes | Controls whether stores are permitted. Store to a clean page should raise a modified fault. |
| Valid bit | yes | Controls whether the entry may be used for translation. Invalid entries should fault even if the VPN matches. |
| Cacheability / `N` bit | yes | Marks a mapping non-cacheable; the MMU drives it onto HPROT[3] (bufferable/cacheable). |
| EntryLo1 support | not yet | Current implementation uses a simplified single-page mapping model rather than paired even/odd pages. |

##### 3.5.3.1 TLB Entry Model

A conceptual TLB entry contains:

| Field | Description | Bring-Up Relevance |
|---|---|---|
| `VPN` | Virtual page number used for lookup comparison. | Determines which virtual page the entry maps. |
| `ASID` | Address-space identifier from `EntryHi`. | Required for process isolation and context switching. |
| `PFN` | Physical frame number from `EntryLo0`. | Determines the physical RAM/device frame accessed after translation. |
| `G` | Global mapping bit. | Useful for kernel mappings that should ignore ASID. |
| `V` | Valid bit. | Allows software to deliberately fault unmapped or not-present pages. |
| `D` | Dirty/write-enable bit. | Required to distinguish read-only and writable mappings. |
| `N` | Non-cacheable/cache-control bit. | Important for MMIO, UART, timer, and uncached device mappings. |

##### 3.5.3.2 Lookup Behavior

The lookup key is:

```text
virtual page number + ASID
```

A matching entry is valid when:

```text
VPN matches
and (ASID matches or G == 1)
and V == 1
```

For loads and instruction fetches, a valid match produces a translated physical address.

For stores, the entry must also be writable:

```text
D == 1
```

If `D == 0`, the MMU should raise a TLB modified exception.

##### 3.5.3.3 Fault Behavior

| Condition | Fault Type | Expected CP0 Side Effects |
|---|---|---|
| No matching entry | TLB miss | Update `BadVAddr`, capture `EPC`, set appropriate `Cause.ExcCode`, vector to refill/general handler. |
| Matching entry but `V == 0` | TLB invalid | Update `BadVAddr`, capture `EPC`, dispatch invalid-load/store exception. |
| Store with `D == 0` | TLB modified | Update `BadVAddr`, capture `EPC`, dispatch modified exception. |

The MMU should not permanently halt the CPU on these faults. The fault must become a precise architectural exception handled through CP0.

##### 3.5.3.4 CP0 TLB Operations

The CP0/TLB interface should support the following operations:

| Operation | Purpose | Notes |
|---|---|---|
| `TLBP` | Probe TLB for `EntryHi` match. | Updates `Index` with matching entry or miss indication. |
| `TLBR` | Read indexed TLB entry. | Copies selected TLB entry into CP0 `EntryHi`/`EntryLo0`. |
| `TLBWI` | Write indexed TLB entry. | Writes CP0 `EntryHi`/`EntryLo0` into entry selected by `Index`. |
| `TLBWR` | Write random TLB entry. | Writes CP0 state into entry selected by `Random`, respecting `Wired`. |

##### 3.5.3.5 Recommended Early Wired Entries

For early bring-up, reserve several wired entries for deterministic mappings:

| Entry | Mapping | Purpose |
|---:|---|---|
| 0 | Boot ROM | Reset/exception fallback code |
| 1 | UART | Early console output |
| 2 | Timer | Timer interrupt validation |
| 3 | Low RAM | Stack, firmware data, and simple kernel load area |

This avoids random replacement during the earliest and most fragile stage of firmware execution.

##### 3.5.3.6 Linux Bring-Up Notes

A 16-entry TLB is enough to begin Linux experiments, but refill pressure will be high. Early Linux bring-up should use:

```text
minimal initramfs
small kernel configuration
uncached device mappings
few active user processes
wired kernel/device mappings
```

Performance optimization should wait until correctness of TLB refill, exception restart, and interrupt handling is proven.

#### 3.5.4 Current Limitations

- No dual-page EntryLo0/EntryLo1 pairing: each TLB entry maps one page from EntryLo0,
  and EntryLo1 is not used
- No hardware refill walker: a TLB miss takes the refill exception and software fills
  the entry, as on MIPS32

The TLB exceptions (refill, TLBL, TLBS, Mod) are raised and pass `mips32_1`'s directed
exception and refill benches, and the I-side and D-side caches
(`ahb_direct_mapped_cache` ×2, listed in the HDL file table) sit between the bus
arbiters and the external ports.

### 3.6 CP0 — System Control Coprocessor

The CP0 subsystem implements the architectural control state required for privilege management, exceptions, interrupts, and TLB management.

#### 3.6.1 Implemented Control Registers

The following CP0 architectural registers are implemented (the full CP0 set, including BadVAddr, PRId, Config/Config1, IntCtl and the performance counters, is in the `mips32_1` README §3.4). These registers form the control plane for exceptions, interrupts, virtual memory, and operating-system privilege management.

| Register | Status | Description | Bring-Up / Linux Relevance |
|---|---|---|---|
| `Status` | yes | Global processor status register. Holds interrupt enable state, exception level state, privilege-related control bits, and coprocessor usability bits. | Required for interrupt masking, exception entry/exit, kernel/user transitions, and CP1 enable control. |
| `Cause` | yes | Records the reason for the most recent exception and exposes pending interrupt state. Includes exception-code fields and interrupt-pending bits. | Required for exception dispatch, interrupt handling, timer IRQ handling, and debug visibility during early boot. |
| `EPC` | yes | Exception Program Counter. Captures the instruction address to resume from after an exception. | Essential for precise exceptions, `ERET`, TLB refill restart, interrupt restart, and syscall return. |
| `EntryHi` | yes | TLB high-half register. Holds the virtual page number and ASID used for TLB lookup, probe, and write operations. | Required for software-managed TLB refill and address-space switching. |
| `EntryLo0` | yes | TLB low-half register. Holds physical frame number and page attribute bits such as valid, dirty, global, and cacheability state. | Required for mapping virtual pages to physical memory during TLB refill. |
| `Index` | yes | Selects a specific TLB entry for indexed TLB operations such as `TLBWI` and records probe results for `TLBP`. | Needed for deterministic TLB setup, wired mappings, and TLB debug tests. |
| `Random` | yes | Provides a pseudo-random TLB replacement index above the wired-entry range. Used by `TLBWR`. | Needed for normal software-managed refill behavior once dynamic mappings are enabled. |
| `Wired` | yes | Defines the number of fixed TLB entries that are excluded from random replacement. | Useful for permanent kernel, exception-vector, UART, and early RAM mappings. |
| `Compare` | yes | Timer compare register. When `Count == Compare`, Cause.TI and the timer interrupt are raised. | Required for Linux scheduler ticks, timekeeping, and basic timer interrupt validation. |
| `Count` | yes | Free-running processor counter used with `Compare` for timer interrupt generation. | Required for periodic timer interrupts and early operating-system timebase support. |
| `EBase` | yes | Exception base register. Provides the base address for vectored exceptions and includes CPU number support. | Required for exception-vector relocation and SMP CPU identification. |
| `CORE_ID` / `CPUNum` | yes | Per-core identity value exposed through CP0 state. | Required for multicore boot, secondary-core identification, and future SMP initialization. |

The above mirrors the unit standard's `Bits | Name | Access | Reset | Description` register
discipline at the architectural-register granularity available today; per-field bit layouts
(`Status.EXL`, `Cause.BD`, `Cause.ExcCode`, etc.) are exercised through the exception flow in
[§10.4](#104-exception-flow).

#### 3.6.2 Architectural Goals

The CP0 implementation targets compatibility with:

```text
MIPS32 Release 2 privileged-resource architecture (the ISA itself is Release 1)
```

with particular focus on:

- software-managed TLB refill
- Linux-compatible exception semantics
- SMP-capable CPU numbering
- interrupt masking and dispatch

#### 3.6.3 Remaining Work

The exception engine (ExcCode, BadVAddr, Cause.BD, EXL/ERL, vector selection with BEV, IV and
EBase, ERET) and the Count/Compare timer (Cause.TI, IntCtl.IPTI) are implemented and checked
in `mips32_1`. Per-core routing and inter-core interrupts come with `IRQ_CTRL` = 1 (§5). Still
open: an EIC-mode controller (one vector per interrupt).

### 3.7 CP1 — Floating Point Unit

Each core instantiates a CP1 floating-point coprocessor implementing a single-precision IEEE754-oriented execution model. The CP1 floating-point subsystem currently supports the following architectural features.

#### 3.7.1 Implemented Features

| Feature | Status |
|---|---|
| FPR file | yes (low and high lanes: MTC1/MFC1, MTHC1/MFHC1) |
| FCSR | yes: Cause/Enable/Flags for V, Z, O, U, I; Cause.E for unimplemented S/W ops (FPE); FCC and RM |
| MFC1/MTC1, CFC1/CTC1, LWC1/SWC1 | yes |
| ADD.S, SUB.S, MUL.S, DIV.S | yes, correctly rounded in FCSR.RM, with denormals |
| SQRT.S | yes, correctly rounded in FCSR.RM, denormal operands included |
| CVT.W.S, CVT.S.W | yes, rounded in FCSR.RM |
| ROUND/TRUNC/CEIL/FLOOR.W.S | yes, each in its own rounding mode |
| MOVF.S/MOVT.S, MOVZ.S/MOVN.S | yes |
| Other S/W-format ops (RECIP, RSQRT, CVT.D.S) | no: Unimplemented Operation (FCSR.Cause.E, FPE) |
| ABS.S, NEG.S, MOV.S | yes |
| C.cond.S (all 16 conditions) | yes |
| Condition codes FCC[7:0], BC1T/BC1F | yes |
| Double precision (`.D`) | no |

#### 3.7.2 Design Notes

Current implementation prioritizes:

```text
architectural correctness
over
performance optimization
```

The FP datapaths are combinational, but an arithmetic instruction is held in EX for
`FPU_LATENCY` = 25 cycles (`cp1_hold`), and the board constraints give those paths a
matching multicycle allowance.

Future revisions may pipeline:

- DIV.S
- normalization
- rounding
- denormal handling

#### 3.7.3 Current Limitations

The following limitations currently affect floating-point architectural compatibility and Linux-readiness.

| Limitation | Impact |
|---|---|
| No FP exception restart | Linux limitation |
| Incomplete NaN handling | libm risk |

### 3.8 AHB Architecture

The complex uses AHB-Lite style buses internally. Each core exposes separate instruction and data AHB master interfaces. The dual-core wrapper arbitrates these into shared upstream ports.

#### 3.8.1 AHB Arbitration Topology Diagram

```mermaid
flowchart LR
    subgraph Cores[Two mips32_1 Cores]
        C0I[core0 i_*]
        C1I[core1 i_*]
        C0D[core0 d_*]
        C1D[core1 d_*]
    end

    C0I --> IARB[Instruction AHB Arbiter
Round-robin N=2]
    C1I --> IARB

    C0D --> DARB[Data AHB Arbiter
Round-robin N=2]
    C1D --> DARB

    IARB --> IBOOT[Boot ROM port B, boot window]
    IARB --> ICACHE[Direct-mapped I-cache, everything else]
    ICACHE --> IPORT[i_* upstream instruction port]
    DARB --> DEC[AHB Decoder]

    DEC --> BOOT[Boot ROM window]
    DEC --> PERI[p_* peripheral port]
    DEC --> DCACHE[Direct-mapped D-cache]
    DCACHE --> DDR[d_* DDR port]

    IPORT --> SYSARB[System-level DDR arbiter / bridge]
    DDR --> SYSARB
    SYSARB --> MEM[MIG / DDR controller]
```

#### 3.8.2 Transaction Ownership

| Path | Owner | Notes |
|---|---|---|
| Per-core `i_*` | Individual CPU core | Instruction fetch traffic only. |
| Shared `i_*` | Instruction arbiter winner, through the I-cache | Exits the complex. Fetches in the boot ROM window (`0x1FC0_0000`–`0x1FC0_FFFF`) never reach it: the boot ROM's second read port serves them inside the complex. |
| Per-core `d_*` | Individual CPU core | Load/store traffic. |
| Decoder `p_*` | Data transaction targeting peripheral window | Used for UART, timer, interrupt controller, mailbox, and spinlock blocks. |
| Decoder `d_*` | Data transaction targeting DDR window | Used for RAM and kernel/userspace memory. |

#### 3.8.3 Instruction Bus

```text
`NUM_CORES` instruction masters
 → round-robin arbiter
 → upstream DDR path
```

#### 3.8.4 Data Bus

```text
`NUM_CORES` data masters
 → round-robin arbiter
 → ahb_decoder
     ├── boot ROM
     ├── peripherals
     └── DDR
```

#### 3.8.5 Arbitration Policy

Round-robin arbitration with backpressure:

```text
grant held until HREADY
```

No burst optimization is currently implemented.

---

## 4. Module / File Reference

The complex is built from `NUM_CORES` `mips32_1` core instances, shared round-robin AHB
arbiters, direct-mapped instruction/data caches, an AHB decoder, and an internal boot ROM.
`inc/mips32_1x2_filelist.mk` is the build manifest: it includes the transitive `mips32_1`,
`ahb_arbiter`, and `ahb_direct_mapped_cache` manifests before adding the three local RTL
files listed below.

| File | Module | Role | Status |
|------|--------|------|--------|
| `hdl/mips32_1x2.sv` | `mips32_1x2` | Top-level dual-core integration | **Complete** |
| `../mips32_1/hdl/mips32_1.sv` | `mips32_1` (×2) | Scalar 5-stage in-order cores | **Complete** |
| `../../ahb/ahb_arbiter/hdl/ahb_arbiter.sv` | `ahb_arbiter` (×2) | Round-robin instruction/data arbitration | **Complete** |
| `../../ahb/ahb_direct_mapped_cache/hdl/ahb_direct_mapped_cache.sv` | `ahb_direct_mapped_cache` (×2) | Instruction and data caches | **Complete** |
| `hdl/ahb_decoder.sv` | `ahb_decoder` | Boot ROM / peripheral / DDR decode | **Complete** |
| `hdl/boot_rom_ahb.sv` | `boot_rom_ahb` | 64 KB initialized boot ROM; port A for data reads, read-only port B for instruction fetches | **Complete** |

The transitive core manifest owns the scalar pipeline's package, headers, CP0, CP1, MMU,
memory, and execution-unit sources. Those files remain documented by `mips32_1`; they are
not duplicated in this complex-level inventory.

---

## 5. Parameters

The top-level parameter set controls the number of cores and interface widths. Each
generated `mips32_1` instance also receives the generate index `ci` as its `CORE_ID`
override (`ci = 0..NUM_CORES-1`), which propagates into that core's CP0 `CPUNum` / `EBase`
CPU-number fields used for multicore boot and SMP CPU identification (see
[§3.6](#36-cp0--system-control-coprocessor)). `CORE_ID` is a derived child-instance
override, not a `mips32_1x2` top-level parameter.

| Parameter | Default | Description |
|-----------|---------|-------------|
| `NUM_CORES` | `2` | Number of instantiated cores and arbiter clients. |
| `A` | `32` | AHB address width. |
| `D` | `32` | AHB data width. |
| `O` | `5` | GPR and coprocessor register-address width. |
| `FPU_ENABLE` | `'1` | Bit n = 1 gives core n its own CP1. |
| `SHADOW_SETS` | `1` | Every core's GPR shadow sets: 1, 2 or 4 (FEAT-051; see the [`mips32_1` README](../mips32_1/README.md)). |
| `BIG_ENDIAN` | `0` | Every core big-endian (BE-32). |
| `EJTAG` | `0` | Every core with EJTAG debug mode (the processor side). |
| `MIPS16` | `0` | Every core with the MIPS16e ASE. |
| `SMALL_PAGES` | `0` | Every core with 1 KB TLB pages (PageGrain). |
| `TLB_ENTRIES` | `16` | Dual TLB entries per core, 16 or 32. |
| `SYSTEM_BUS` | `0` | 1: the system decodes the whole address space, as for `mips32_1x4`. No boot ROM or decoder inside; `i_*` carries every fetch and `d_*` every data access, and `p_*` is idle. A transfer the core marks cacheable (`HPROT[3]`: kseg0 with Config.K0 &ne; 2, or a cacheable TLB page) goes through the shared cache, any other around it (`hdl/mips32_1x2_uncached_split.sv`); `d_HPROT` and `i_HPROT` carry the core's own `HPROT` for those, and `4'b1011` / `4'b1010` for the caches' fills and writes. CACHE's I-cache invalidate (op 0x00, Index Invalidate; SYNCI too) clears the shared I-cache. |
| `DCACHE_WRITE_THROUGH` | `0` | 1: the shared D-cache writes every store to memory as it happens (after a fill on a miss), so memory always holds what the cache does; with `SYSTEM_BUS`, CACHE's D-cache invalidate (op 0x01) then clears it. With 0 (write-back) CACHE leaves the D-cache alone: it would lose dirty lines. |
| `CACHE_LINES` | `4` | Lines of 16 bytes in each shared cache, a power of two and at least 2. The lines are registers, not block RAM. |
| `IRQ_CTRL` | `0` | 1: [`mips32_1x4_irq_ctrl`](../mips32_1x4/hdl/mips32_1x4_irq_ctrl.sv) between the data arbiter and everything after it, in either mode. It serves its 256-byte window at `0x1FFE_0000` itself (nothing there reaches the decoder, `d_*` or `p_*`): per core n at `0x1FFE_0000 + 0x10 n`, `IRQ_MASK` (+0, reset `0x3F`), `IRQ_STATUS` (+4), `IPI_PENDING` (+8, write 1 to clear) and `IPI_SET` (+0xC); `START_PC` at +0x80 + 4n; `CORE_RUN` at +0xC0. Core n takes `hw_irq & IRQ_MASK[n]`, with its pending IPIs ORed onto line `IPI_LINE`, and runs while `core_enable[n]` and `CORE_RUN[n]` are both 1. The boot ROM of this complex does not read `START_PC`. |
| `IPI_LINE` | `4` | With `IRQ_CTRL`: the `hw_irq` line (0-5) that pending IPIs drive; line 4 is Cause.IP6. |
| `CORE_RUN_RESET` | `'1` | With `IRQ_CTRL`: `CORE_RUN` after reset (bit 0 is always 1). |

`EIC_ENABLE` is not offered: with or without `IRQ_CTRL`, nothing gives a core one vector per
interrupt.

---

## 6. External Interface

The `mips32_1x2` top-level exposes three external AHB-Lite master groups: one arbitrated
instruction path (`i_*`), one decoded DDR data path (`d_*`), and one decoded peripheral
path (`p_*`). The tables below are transcribed from `hdl/mips32_1x2.sv`; widths `A`, `D`,
and `NUM_CORES` refer to the parameters in [§5](#5-parameters).

### 6.1 Clocks and Resets

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `cpu_clk` | in | 1 | Clock for both cores, arbiters, decoder, boot ROM, and shared caches. |
| `cpu_rst_n` | in | 1 | Active-low asynchronous global reset. |
| `core_enable` | in | `NUM_CORES` | Per-core run mask; a low bit holds that core in reset. |
| `hw_irq` | in | 6 | Hardware interrupt lines: to every core, or with `IRQ_CTRL` through each core's `IRQ_MASK`. |
| `nmi` | in | `NUM_CORES` | Per-core NMI: a rising edge requests one (FEAT-051). Tie 0 if unused. |
| `soft_reset` | in | `NUM_CORES` | Per-core soft reset: a rising edge requests one. Tie 0 if unused. |
| `dint` | in | `NUM_CORES` | Per-core EJTAG debug interrupt; ignored without `EJTAG`. Tie 0 if unused. |
| `ej_tck`, `ej_tms`, `ej_tdi`, `ej_trst_n` | in | 1 | EJTAG TAP chain (FEAT-086): TDI → core 0 → core 1 → TDO, TCK, TMS and TRST* shared; one 5-bit IR per core. Tie `ej_trst_n` low with no probe |
| `ej_tdo`, `ej_tdo_oe` | out | 1 | The chain's TDO (from the last core) and its enable (any core shifting) |
| `ej_prrst`, `ej_perrst` | out | 1 | ECR.PrRst and ECR.PerRst of any core (TCK domain) |

Every `mips32_1x2` port is synchronous to `cpu_clk`; no internal multi-clock path exists.
An integration must either clock the attached AHB slave with `cpu_clk` or place a complete
request/response CDC bridge outside the wrapper. On EP4CGX150, CPU/APB/SDRAM1 share 20 MHz;
`apb_sdram` uses a toggle-handshake bridge for the independent 50 MHz SDRAM2 domain. The
20-to-50 MHz command path and 50-to-20 MHz response/status path pass the board CDC suite.

### 6.2 Instruction AHB Master Group

The upstream instruction port (`i_*`) is the round-robin instruction-arbiter winner; it
exits the complex and is expected to reach DDR or boot memory upstream (see
[§3.8.2](#382-transaction-ownership)).

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `i_HSEL` | out | 1 | Instruction transfer select. |
| `i_HWRITE` | out | 1 | Instruction transfer write qualifier; instruction traffic is normally read-only. |
| `i_HTRANS` | out | 2 | AHB transfer type. |
| `i_HSIZE` | out | 3 | AHB transfer size. |
| `i_HPROT` | out | 4 | Fixed to privileged instruction access (`4'b0110`) for cache fills. |
| `i_HADDR` | out | `A` | Instruction address. |
| `i_HWDATA` | out | `D` | Instruction-port write data; normally unused. |
| `i_HRDATA` | in | `D` | Instruction read data from the attached slave. |
| `i_HREADY` | in | 1 | Instruction transfer completion/backpressure input. |

### 6.3 Data AHB / Peripheral / DDR Group

The data path is arbitrated round-robin, then split by the AHB decoder into the boot ROM
window, the peripheral port (`p_*`), and the DDR port (`d_*`). With `SYSTEM_BUS` = 1 there is
no decoder: `d_*` carries every data access, cached or not, and `p_*` is idle.

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `d_HSEL` | out | 1 | DDR data transfer select. |
| `d_HWRITE` | out | 1 | DDR data transfer write qualifier. |
| `d_HTRANS` | out | 2 | DDR AHB transfer type. |
| `d_HSIZE` | out | 3 | DDR AHB transfer size. |
| `d_HPROT` | out | 4 | `HPROT`; `[3]` = cacheable. With `SYSTEM_BUS` = 0 always `4'b1011` (only the D-cache uses `d_*`). |
| `d_HADDR` | out | `A` | DDR data address after decode and shared D-cache handling. |
| `d_HWDATA` | out | `D` | DDR write data. |
| `d_HRDATA` | in | `D` | DDR read data from the attached slave. |
| `d_HREADY` | in | 1 | DDR transfer completion/backpressure input. |
| `p_HSEL` | out | 1 | Peripheral transfer select. |
| `p_HWRITE` | out | 1 | Peripheral transfer write qualifier. |
| `p_HTRANS` | out | 2 | Peripheral AHB transfer type. |
| `p_HSIZE` | out | 3 | Peripheral AHB transfer size. |
| `p_HADDR` | out | `A` | Peripheral address from the data-bus decoder. |
| `p_HWDATA` | out | `D` | Peripheral write data. |
| `p_HRDATA` | in | `D` | Peripheral read data from the attached slave. |
| `p_HREADY` | in | 1 | Peripheral transfer completion/backpressure input. |

**Reset Behaviour.** Reset is active-low and asynchronous, sampled per the coding standard
(`@(posedge i_clk, negedge i_rst_n)`). On reset, each core's program counter is set to the
MIPS reset vector `0xBFC0_0000` (boot ROM at physical `0x1FC0_0000`, fetched uncached through
`kseg1`). `cpu_rst_n` resets the shared logic and every core; `core_enable[ci]` is ANDed with
`cpu_rst_n` at core `ci`, allowing software or integration logic to hold secondary cores in
reset after the shared complex has started.

---

## 7. Instruction Set Coverage

This section separates:
- **Implemented**: decoded and wired into execute/writeback paths in RTL.
- **Tested**: confirmed by automation that currently runs clean in this workspace.

Each core is a MIPS32 scalar pipeline; the per-mnemonic ISA-coverage tables are owned
by the `mips32_1` core README and are not duplicated here. The complex inherits its
integer/coprocessor ISA coverage from that document — see the `mips32_1` README §7 for the
authoritative Implemented/Tested/Evidence family and per-mnemonic tables. The
floating-point (CP1) subset implemented per-core is summarized in
[§3.7.1](#371-implemented-features); the integer/CP0 capability summary is in
[§3.3](#33-implemented-core-features).

Validation run summary:
- core-level UVM regression: **PASS** (1,522 commits, 451 writebacks, `UVM_ERROR` 0; 2026-11-24)
- dual-core wrapper simulation: **PASS** (`12/12`; reset, primary boot, controlled secondary release, sustained fetch, wait-state hold, simultaneous contention, and two-core service)

### 7.1 Instruction Families

| Family | What it does | Implemented | Tested | Evidence |
|--------|--------------|-------------|--------|----------|
| Integer / coprocessor ISA (per `mips32_1`) | MIPS32 Release 1 integer + CP0/CP1 instruction set as decoded by each core. | Yes (per core) | Yes (core-level) | `mips32_1` README §7; core-level UVM pass. |
| Floating point (CP1, single-precision) | Single-precision arithmetic, SQRT, conversions, compares, condition codes and conditional moves (see §3.7.1). | Yes (single precision) | Core-level | [§3.7.1](#371-implemented-features) feature table; combinational FP datapaths. |
| TLB / CP0 operations | `TLBP`, `TLBR`, `TLBWI`, `TLBWR`, `ERET` and CP0 move ops. | Yes | Core-level | [§3.5.3.4](#3534-cp0-tlb-operations); `mips32_1` README §7. |

See [§11 Open Items](#11-open-items) for tracked incomplete work.

---

## 8. Verification

Core-level verification uses the `mips32_1` UVM environment (last run 2026-11-24: 1,522 commits, 451 writebacks, `UVM_ERROR` 0). The directed
dual-core wrapper testbench validates reset outputs, boot-fetch startup, sustained fetch,
instruction arbitration, and address stability through an injected four-cycle wait state.
The standalone decoder test covers every address window, the unmapped default response, and
data-phase response ownership while DDR inserts a wait state.

### 8.1 Files / Components

| File | Status | Description |
|------|--------|-------------|
| `mips32_1` UVM environment | **Complete** | Core-level UVM regression; last run passes. |
| `hvl/mips32_1x2_tb.sv` | **Complete** | Directed dual-core reset/fetch/wait-state smoke. Boots from `hvl/mips32_1x2_tb_boot.hex`, which jumps to kseg0 so the cores fetch on `i_*`. |
| `hvl/ahb_decoder_tb.sv` | **Complete** | Directed boot-ROM/peripheral/DDR/unmapped decode and wait-state response test. No slave sees the next address while the bus is stalled. |
| `hvl/mips32_1x2_ddr_tb.sv` | **Complete** | Both cores run `hvl/mips32_1x2_ddr_boot.S` with a DDR model on `d_*` and `i_*`. Core 0 stores and loads through `kseg0` and `kseg1` (words, halfwords, bytes, the last word of the window) and runs code it copied there, while core 1 fills and checks its own region on the same cache lines (`make verilator_ddr`, 13 checks). |
| `hvl/boot_rom_image_tb.sv` | **Complete** | Built with `SYNTHESIS`: every word on both boot ROM ports equals `hdl/boot_rom.hex` (`make verilator_boot_rom`). |
| `hvl/data_arbiter_repro_tb.sv` | **Complete** | Two real `data_memory` masters contending through the shared registered arbiter. |
| `hvl/mips32_1x2_irq_tb.sv` | **Complete** | Both cores run `hvl/mips32_1x2_irq_boot.S` from the boot ROM, enable `hw_irq[5:0]` and log each interrupt's Cause on the peripheral port. Each line alone reaches both cores with only its `Cause.IP` bit set and ExcCode 0; nothing more is taken once the lines are masked; with `core_enable` = 01, core 1 takes nothing (`make verilator_irq`, 18 checks, built without and with `IRQ_CTRL`, whose reset masks send every line to both cores; fails with core 1's lines tied low or the lines reversed). |
| `hvl/ll_sc_invalidation_tb.sv` | **Complete** | A remote store clears the LL reservation; the failed SC reports failure and makes no AHB store. |
| `hvl/mips32_1x2_sysbus_tb.sv` | **Complete** | `SYSTEM_BUS` = 1 and `DCACHE_WRITE_THROUGH` = 1, as the A-E4GX75 uses it. The bench is the system (RAM, a boot ROM, result registers and a `CORE_RUN` register) with random wait states on `i_*` and `d_*`; both cores run `hvl/mips32_1x2_sysbus_boot.S` (`make sysbus_boot` rebuilds the image). Checks: kseg0 stores in memory at once (write-through), a word and a routine the bench changes behind the caches seen after CACHE D- and I-invalidate, a two-core LL/SC counter, core 1 held until `CORE_RUN`, only RAM ever marked cacheable, the caches' transfers words, nothing on `p_*`, the program's end (`make verilator_sysbus`: 14 checks, `CACHE_LINES` 4 and 16, three seeds with 0, 3 and 7 wait states; fails with either invalidate unconnected, with no bypass, or with a write-back D-cache). Built with `IRQ_CTRL` = 1 too (`SYSBUS_IRQ`, `CORE_RUN_RESET` = 01: the controller holds core 1), with 11 more checks: both cores take interrupts (handler at the BEV vector); core 0's `IRQ_MASK` leaves out line 2, which the bench raises: core 1 takes it and core 0 never sees Cause.IP4; an IPI from core 0 to core 1 (0x05) and back (0x80), each cleared by its handler; `IRQ_MASK` and `CORE_RUN` read back; nothing in the window reaches `d_*`. Fails with the lines sent to both cores past the masks, the cores' lines swapped, `CORE_RUN` ignored, or the window passed on to the bus. 12 runs. |

### 8.2 Test Cases / Workloads

| Test | Description | Status |
|------|-------------|--------|
| Core-level UVM regression | Validates the `mips32_1` core pipeline and architectural behavior. | Pass (2026-11-24) |
| Dual-core wrapper simulation | Validates reset, primary boot, controlled secondary release, fetch progress, wait-state hold, simultaneous contention, and service to both cores. | 12/12 pass |
| AHB decoder simulation | Validates all mapped windows, the unmapped response, and held DDR data-phase ownership. | 14/14 pass |
| DDR simulation | Validates `kseg0`/`kseg1` loads, stores and fetches with both cores active. | 13/13 pass |
| Boot ROM image simulation | Validates the constants the synthesis build reads. | 16,384 words on each port |
| Data arbiter simulation | Validates that both simultaneous data masters hold requests through grant and reach the shared slave. | Pass; both addresses serviced |
| LL/SC invalidation simulation | Validates SC success after LL, SC failure after a remote store, and suppression of the failed SC's bus store. | 5/5 pass |
| `SYSTEM_BUS` simulation | Validates the system-bus build: uncached accesses around the caches, write-through, CACHE invalidate of both caches, LL/SC across the cores, `core_enable` from a register. | 13/13 pass, 6 runs |

### 8.3 How to Run

#### Software Tools Installation

Install the MIPS32_1x2 simulation/compiler chain used by this flow.

```bash
# Ubuntu / Debian host utilities
sudo apt-get update
sudo apt-get install -y make python3 gcc-mips-linux-gnu binutils-mips-linux-gnu

# Vivado simulator chain (xvlog/xelab/xsim)
export PATH=/NAS/tools/xilinx/Vivado/2024.2/Vivado/2024.2/bin:$PATH
```

Software build scripts for this CPU family are in `../mips32_1/sw`:

```bash
cd iadtm_ip/units/cpu/mips32_1/sw
./tools/check_toolchain.sh
make all
```

Check tool availability:

```bash
make --version
python3 --version
mips-linux-gnu-gcc --version
mips-linux-gnu-objcopy --version
xvlog -version
xelab --version
xsim --version
```

```bash
cd iadtm_ip/units/cpu/mips32_1x2
make verilator_all
```

Expected wrapper pass marker: `=== SUMMARY: 12 PASS, 0 FAIL ===` followed by `[TEST] PASSED`.
The same target also reports `=== SUMMARY: 14 PASS, 0 FAIL ===` for the AHB decoder,
`[PASS] Both data masters serviced` for the data-arbitration regression, and five `[PASS]`
lines for the LL/SC invalidation bench.

---

## 9. Synthesis Results

Measured on 2026-12-19 for sky130 (`sky130_fd_sc_hd`), with `mips32_1` alone beside it. These
are **estimates from synthesis**: nothing has been placed or routed, so there is no wire delay
and no clock tree. FPGA builds record their own use and timing in the board READMEs.

The 64 KB boot ROM is **not in the area**: at the time `boot_rom_ahb` loaded no contents when
`SYNTHESIS` was defined, so it synthesized away. Since rev 1.5 it reads the constants in
`hdl/boot_rom_image_pkg.sv` there, generated from `hdl/boot_rom.hex` by
`scripts/boot_rom_image.py` (`make boot_rom_image`; rerun it after changing the hex file). Not
synthesized since.
The two shared caches **are** in it, as flip-flops, and they are small: 4 lines of 16 bytes
each.

### 9.1 Flow

LibreLane: the slang front end, Yosys and abc, then OpenSTA on the mapped netlist. Run in the
unit's directory:

```bash
make librelane_synth                                    # synthesis only
make librelane_sta LIBRELANE_CONFIG_OVERRIDES=\
"'SYNTH_STRATEGY=\"AREA\\u00203\"' ERROR_ON_SYNTH_CHECKS=false"   # and timing
```

- **Strategy `AREA 3`** is the Makefile's default. LibreLane's own default, `AREA 0`, does not
  finish on the FPU's logic: it was stopped after 7.5 hours.
- **`ERROR_ON_SYNTH_CHECKS=false`** is needed to reach the timing step. The check reports 2
  problems per core: loops through a temporary of the reserved-instruction decoder whose
  leftover value nothing reads. The mapped netlist passes the same check with none. It used to
  report 29 more per core (31 by 2026-12-21), register bits that the slang front end leaves
  undriven when only the reset assigns them (`BUG-091`, closed in CHANGELOG 6.13): the
  conversion now drives them with their reset value. The figures below come from before that
  change.

| Item | Value |
|------|-------|
| Liberty corner | `sky130_fd_sc_hd__tt_025C_1v80` |
| Yosys / OpenSTA | front end 0.62, synthesis 0.71+40 / 2.7.0 |
| Clock constraint | 10 ns, 0.25 ns uncertainty |
| Run time and memory (synthesis) | 11 minutes, 3.0 GB |

### 9.2 Mapped Synthesis (sky130hd)

| Row label | mips32_1x2 (complex) | mips32_1 (one core) |
|-----------|----------------------|---------------------|
| `Total cells` | 185,175 | 89,113 |
| `Cell area (µm²)` | 1,746,772.79 | 845,403.31 |
| `Sequential area (µm² / %)` | 436,863.99 / 25.01% | 200,735.02 / 23.74% |
| `sky130_fd_sc_hd__dfrtp_*` | 14,553 | 7,135 |
| `sky130_fd_sc_hd__dfstp_*` | 112 | 53 |
| `sky130_fd_sc_hd__dfxtp_*` | 2,423 | 558 |
| `Total FFs` | 17,088 | 7,746 |

### 9.3 Timing before placement

Typical corner, 10 ns clock. The design does not meet 10 ns.

| Path | mips32_1x2 | mips32_1 |
|------|------------|----------|
| Worst register-to-register setup slack, FPU counted as one cycle | -92.49 ns | -83.96 ns |
| Shortest clock period without the FPU's paths | about 20 ns (51 MHz) | about 19 ns (53 MHz) |
| Worst hold slack | +0.17 ns | +0.19 ns |

- **The FPU is the longest path** (about 1,000 gates), but the core holds an FPU operation in EX
  for 25 cycles, so it does not set the clock.
- **The second row** comes from [`sta_fpu_held.tcl`](../mips32_1/syn/sta_fpu_held.tcl), which
  leaves out the registers that feed the FPU as startpoints. Any one-cycle path from those same
  registers is left out with them, so read it as an estimate. Its timing setup is also simpler
  than LibreLane's (its FPU path is about 5 ns shorter).
- **The reports' overall worst slack** (-309.43 ns and -114.63 ns) is the reset input, which
  drives thousands of flip-flops without buffers before placement.

### 9.4 Routed Layout on Nangate45

![mips32_1x2 routed on Nangate45: the whole die and a close-up](doc/mips32_1x2_layout_nangate45.png)

The two-core complex placed and routed on 2026-12-22 with OpenROAD-flow-scripts (commit `2f6e9c9bd`) and
the Nangate45 open cell library. Left, the whole die; right, a 12 x 12 µm close-up near its
centre, with the transistors under the wiring. Nangate45 is a 45 nm teaching library: it can't
be manufactured, and only its typical corner was timed.

| Metric | Value |
|--------|-------|
| Die | 904 x 904 µm |
| Cells, without fill and tap cells | 172,935 (17,322 sequential) |
| Cell area, without fill and tap cells | 308,375 µm² |
| Clock | 10 ns; inputs and outputs each given 2 ns outside the core |
| Worst setup slack | -15.85 ns (**misses 10 ns**) |
| Worst hold slack | +0.006 ns (0.05 ns uncertainty) |
| Routing rule violations (the router's own check) | 0 |
| Electrical limits exceeded | 16 over maximum fanout, 13 over maximum capacitance |

Timing uses the wiring's extracted resistance and capacitance. No sign-off design-rule or
layout-versus-schematic check was run. The picture is not refreshed by `make librelane`.

Timing repair was cut short (only the worst path) to keep the run to about an hour and a half, so a longer run
could do better.

The FPU is not the limit: with every path into or out of its registers left out, the worst slack is
-15.82 ns, from `ex_pgpr_rd` to the program counter in core 0.

---

## 10. Bring-Up / Integration Plan

This section collects all *plan* (not as-built) content for the complex: the planned physical
memory map, SMP roadmap, boot phases, exception/TLB-refill bring-up flows, FPGA bring-up
recommendations, verification priorities, and long-term goals. Tables here describe
*recommended/planned* state and must not be read as as-built register maps.

### 10.1 Memory Map

The current physical memory map exposed by the AHB decoder is shown below.

| Address Range | Purpose |
|---|---|
| 0x1FC0_0000–0x1FC0_FFFF | Boot ROM (64 KB; data reads on port A, instruction fetches on port B) |
| 0x0000_0000–0x0FFF_FFFF | DDR / RAM (through the shared D-cache): `kseg0` `0x8000_0000`, `kseg1` `0xA000_0000` |
| 0x1000_0000–0x1000_FFFF | Peripherals (`p_*`) |
| 0x1FFE_0000–0x1FFE_00FF | With `IRQ_CTRL`: interrupt, IPI and run-control registers, inside the complex (§5) |

#### 10.1.1 Planned Peripheral Layout

The following peripheral allocations are planned for the low-speed peripheral bus.

| Address | Device |
|---|---|
| 0x1000_0000 | UART |
| 0x1000_1000 | Timer |
| 0x1000_2000 | Mailbox / Spinlock |
| 0x1000_3000 | Interrupt controller |

### 10.2 SMP Status

The complex is coherent for data by construction (one shared D-cache behind one arbiter), but it has no inter-core interrupts, mailboxes or spinlock hardware.

#### 10.2.1 Current SMP Limitations

| Area | Status |
|---|---|
| Shared memory | yes |
| Cache coherency | shared D-cache; coherent by construction for data |
| LL/SC snooping | conservative global invalidation on every completed store |
| Inter-core interrupts | no |
| Mailboxes | no |
| Spinlock hardware | no |
| Memory ordering model | in-order AHB completion; `SYNC` drains older memory operations |

#### 10.2.2 Recommended Bring-Up Strategy

```text
single-core Linux first
→ secondary-core park loop
→ mailbox/IPI later
→ coherency later
```

### 10.3 Boot Strategy

#### 10.3.1 Full Bring-Up Flow

```text
┌─────────────────────────────────────────────────────────────┐
│                     FPGA POWER-ON                          │
└─────────────────────────────────────────────────────────────┘
                           │
                           ▼
┌─────────────────────────────────────────────────────────────┐
│  Boot ROM fetch @ 0x1FC0_0000                              │
│  - reset vector                                             │
│  - uncached kseg1 access                                    │
└─────────────────────────────────────────────────────────────┘
                           │
                           ▼
┌─────────────────────────────────────────────────────────────┐
│  Early ROM firmware                                         │
│  - initialize stack                                         │
│  - UART bring-up                                            │
│  - print banner                                             │
│  - verify exception vectors                                 │
└─────────────────────────────────────────────────────────────┘
                           │
                           ▼
┌─────────────────────────────────────────────────────────────┐
│  RAM / DDR validation                                       │
│  - walking ones                                             │
│  - address alias tests                                      │
│  - burst read/write tests                                   │
└─────────────────────────────────────────────────────────────┘
                           │
                           ▼
┌─────────────────────────────────────────────────────────────┐
│  Exception subsystem validation                             │
│  - syscall                                                   │
│  - overflow                                                  │
│  - interrupt entry                                           │
│  - EPC / BD correctness                                      │
│  - ERET restart                                              │
└─────────────────────────────────────────────────────────────┘
                           │
                           ▼
┌─────────────────────────────────────────────────────────────┐
│  TLB validation                                              │
│  - refill handler                                            │
│  - TLBWI / TLBWR                                             │
│  - ASID switching                                            │
│  - dirty / invalid faults                                    │
└─────────────────────────────────────────────────────────────┘
                           │
                           ▼
┌─────────────────────────────────────────────────────────────┐
│  ELF loader                                                  │
│  - load kernel image                                         │
│  - relocate sections                                         │
│  - prepare boot args                                         │
└─────────────────────────────────────────────────────────────┘
                           │
                           ▼
┌─────────────────────────────────────────────────────────────┐
│  Linux early boot                                            │
│  - early printk                                              │
│  - paging setup                                              │
│  - scheduler init                                            │
│  - initramfs                                                  │
└─────────────────────────────────────────────────────────────┘
```

#### 10.3.2 Phase 1 — ROM Bring-Up

```text
Reset
 → UART output
 → RAM test
 → exception vectors
```

#### 10.3.3 Phase 2 — MMU Validation

```text
TLB refill
TLB invalid
ASID switching
ERET
```

#### 10.3.4 Phase 3 — Minimal Kernel Runtime

```text
interrupts
syscalls
ELF loading
```

#### 10.3.5 Phase 4 — Linux

```text
early printk
paging
initramfs
userspace
```

### 10.4 Exception Flow

#### 10.4.1 Exception Pipeline Goals

Each core implements the following architectural flow (as built in `mips32_1`):

```text
instruction executes
 → exception detected
 → pipeline freeze
 → precise EPC capture
 → Cause.ExcCode update
 → BD flag update (if delay slot)
 → EXL set
 → redirect PC to vector
 → handler executes
 → ERET restores execution
```

#### 10.4.2 CP0 Exception Flow Diagram

```mermaid
flowchart TD
    A[Instruction in pipeline] --> B{Exception or interrupt?}
    B -- no --> C[Continue normal commit]
    B -- yes --> D[Freeze / kill younger pipeline stages]
    D --> E[Capture EPC]
    E --> F{Fault in branch delay slot?}
    F -- yes --> G[Set Cause.BD
EPC = branch PC]
    F -- no --> H[Clear Cause.BD
EPC = faulting PC]
    G --> I[Set Cause.ExcCode]
    H --> I
    I --> J[Update BadVAddr if address/TLB fault]
    J --> K[Set Status.EXL]
    K --> L[Redirect PC to exception vector]
    L --> M[Run handler]
    M --> N[ERET]
    N --> O[Clear EXL and resume at EPC]
```

#### 10.4.3 Exception State Updates

| CP0 State | Updated When | Notes |
|---|---|---|
| `EPC` | Any precise exception or interrupt | Must point to the restart PC. For delay-slot exceptions, this is usually the branch instruction address. |
| `Cause.ExcCode` | Any exception | Selects the software handler path. |
| `Cause.BD` | Exception occurs in branch delay slot | Required for correct restart after branch-delay exceptions. |
| `BadVAddr` | Address, TLB, or alignment fault | Must contain the faulting virtual address. |
| `Status.EXL` | Exception entry | Prevents normal interrupt nesting until cleared by `ERET`. |

#### 10.4.4 Recommended Exception Vectors

The recommended exception vector layout for firmware and Linux bring-up is shown below.

| Vector | Address |
|---|---|
| Reset | 0xBFC0_0000 |
| TLB refill | 0x8000_0000 |
| General exception | 0x8000_0180 |
| Interrupt | 0x8000_0200 |

#### 10.4.5 Recommended Early Exception Tests

```text
syscall
break
reserved instruction
arithmetic overflow
TLB miss
interrupt nesting
ERET restart
```

### 10.5 TLB Refill Flow

Recommended refill flow:

```text
virtual access
 → TLB miss
 → CP0.BadVAddr updated
 → refill vector entered
 → software searches page tables
 → EntryHi / EntryLo written
 → TLBWI or TLBWR
 → ERET
 → instruction restart
```

#### 10.5.1 TLB Refill Flow Diagram

```mermaid
flowchart TD
    A[Instruction fetch or load/store] --> B[MMU lookup]
    B --> C{TLB hit?}
    C -- yes --> D{Entry valid?}
    D -- yes --> E{Store and dirty bit clear?}
    E -- no --> F[Physical address generated]
    F --> G[Memory access continues]
    E -- yes --> H[TLB modified exception]
    D -- no --> I[TLB invalid exception]
    C -- no --> J[TLB miss exception]

    H --> K[CP0 captures EPC / BadVAddr / Cause]
    I --> K
    J --> K
    K --> L[Jump to refill/general vector]
    L --> M[Software page-table lookup]
    M --> N{Mapping exists?}
    N -- yes --> O[Write EntryHi / EntryLo0]
    O --> P[TLBWI or TLBWR]
    P --> Q[ERET]
    Q --> R[Restart faulting instruction]
    N -- no --> S[Kernel page fault handler]
```

#### 10.5.2 Refill Handler Pseudocode

```text
on_tlb_miss:
    va = CP0.BadVAddr
    asid = CP0.EntryHi.ASID
    pte = page_table_lookup(va, asid)

    if pte.present:
        CP0.EntryHi  = vpn(va) | asid
        CP0.EntryLo0 = pfn(pte.pa) | pte.flags
        TLBWR
        ERET
    else:
        jump page_fault_handler
```

For early FPGA bring-up, fixed wired mappings are recommended before implementing dynamic page allocation.

### 10.6 FPGA Bring-Up Recommendations

#### 10.6.1 Minimal FPGA Bring-Up Platform

Recommended first hardware platform:

```text
               ┌─────────────────────────────┐
               │        mips32_1             │
               └─────────────┬───────────────┘
                             │
                ┌────────────┴────────────┐
                │                         │
                ▼                         ▼
        ┌──────────────┐         ┌──────────────┐
        │  Boot BRAM   │         │   RAM BRAM   │
        └──────────────┘         └──────────────┘
                │                         │
                └────────────┬────────────┘
                             │
                             ▼
                    ┌────────────────┐
                    │  AHB Decoder   │
                    └────────────────┘
                             │
               ┌─────────────┴─────────────┐
               ▼                           ▼
       ┌──────────────┐           ┌──────────────┐
       │ UART         │           │ Timer        │
       └──────────────┘           └──────────────┘
```

#### 10.6.2 Recommended Initial Constraints

```text
single-core
BRAM ROM
BRAM RAM
UART
timer
```

Avoid initially:

- DDR
- PCIe
- SMP
- caches
- DMA

until exception and MMU correctness are validated.

#### 10.6.3 Recommended FPGA Bring-Up Sequence

The recommended FPGA and simulation bring-up progression is summarized below.

| Step | Goal |
|---|---|
| 1 | Confirm reset vector fetch |
| 2 | Confirm UART transmit |
| 3 | Verify instruction stepping |
| 4 | Validate RAM writes |
| 5 | Trigger exception vectors |
| 6 | Validate Count/Compare IRQ |
| 7 | Validate TLB refill |
| 8 | Load ELF image |
| 9 | Boot Linux decompressor |
| 10 | Reach early printk |

#### 10.6.4 Suggested Debug Visibility

Strongly recommended debug probes:

```text
PC
EPC
Cause
Status
BadVAddr
TLB hit/miss
exception cause
current privilege level
HADDR/HWRITE/HTRANS
```

Integrated Logic Analyzer (ILA) visibility for these signals will dramatically reduce bring-up time.

### 10.7 Verification Priorities

#### 10.7.1 Highest Priority

```text
TLB refill correctness
EPC correctness
BD bit behavior
ERET sequencing
interrupt masking
```

#### 10.7.2 Recommended Test Programs

```text
TLB torture tests
exception nesting tests
interrupt restart tests
FP corner-case tests
ELF loader tests
```

### 10.8 Long-Term Goals

#### 10.8.1 Near-Term

```text
single-core Linux boot
```

#### 10.8.2 Mid-Term

```text
interrupt controller
mailboxes
SMP startup
```

#### 10.8.3 Long-Term

```text
cache subsystem
coherency
PCIe DMA
full SMP Linux
```

---

## 11. Open Items

All known gaps and forward-looking risks are tracked here. Items are removed when closed and
recorded in [§12 Revision History](#12-revision-history).

The shared-D-cache coherency/ordering item OI-R2, external CDC-contract item OI-R5, and
interrupt/secondary-release coverage item OI-V1 were closed on 2026-08-05. The current
ordering model is intentionally conservative: all data traffic reaches one shared D-cache
through one arbiter, every completed store clears every core's LL reservation, and `SYNC`
cannot pass an older memory operation. A future move to private D-caches must reopen OI-R2
and add line snooping or another coherence protocol.

The repository-wide list is [`ISSUES.md`](../../../../ISSUES.md); the items for this complex are there.

No item is open for this complex alone. Its synthesis numbers come from a flow in which the
front end left some register bits undriven (`BUG-091`, since fixed in the conversion and not
yet rerun), and its sky130 netlist has not been placed or routed ([§9](#9-synthesis-results)); there is a routed
  Nangate45 layout ([§9.4](#94-routed-layout-on-nangate45)).

Closed items and the changes that resolved them are recorded in
[§12 Revision History](#12-revision-history).

---

## Design Gates

The staged build ladder below records how this multi-core complex is brought up,
gate by gate — the same framework used across the `iadtm_ip` CPU family. The
per-core ISA is inherited from the fully-verified [`mips32_1`](../mips32_1/README.md)
core; the gates here track *integration* work. Every passed gate stays listed and
is marked **Complete**; pending gates map to the [§10 Bring-Up Plan](#10-bring-up--integration-plan)
and the tracked [§11 Open Items](#11-open-items).

### Staged Design Gates

- Gate 0 — complex top-level and external interface (instruction / data / peripheral / DDR AHB groups; [§6](#6-external-interface)). **Complete.**
- Gate 1 — multi-core aggregation (per-CPU AHB arbiters + AHB decoder around the `mips32_1` cores; [§3.4](#34-top-level-architecture), [§3.8](#38-ahb-architecture)). **Complete.**
- Gate 2 — per-core subsystems inherited from `mips32_1` (CP0 / CP1 / MMU; core-level UVM pass; [§3.5](#35-mmu-architecture)–[§3.7](#37-cp1--floating-point-unit)). **Complete.**
- Gate 3 — initialized 64 KB AHB boot ROM at `0x1FC0_0000`. **Complete.**
- Gate 4 — per-core exception/interrupt baseline inherited from `mips32_1`. **Complete.**
- Gate 5 — shared-path direct-mapped instruction and data caches. **Complete.**
- Gate 6 — shared-D-cache coherency, cross-core LL/SC invalidation, and `SYNC` ordering ([§10.2](#102-smp-status)). **Complete.**
- Gate 7 — single-clock wrapper contract plus verified EP4CGX150 20/50 MHz external CDC ([§10.6](#106-fpga-bring-up-recommendations)). **Complete.**
- Gate 8 — directed reset/fetch/wait-state/contention/secondary-release testbench. **Complete** (12/12); decoder 10/10 and LL/SC invalidation 5/5.
- Gate 9 — synthesis closure for the complex (mapped stat, FF/area, STA; [§9](#9-synthesis-results)). **Pending**: measured before placement; 10 ns is not met, and nothing is placed or routed.
- Gate 10 — FPGA / system bring-up (memory map, ROM bring-up, staged SMP; [§10](#10-bring-up--integration-plan)). **Pending**.
- Gate 11 — documentation completeness (module/file inventory, parameters, and full top-level port contract). **Complete.**

### Completed Gates

- Gate 0 — complex top-level and external interface. **Complete.**
- Gate 1 — multi-core aggregation (arbiters + decoder). **Complete.**
- Gate 2 — inherited per-core CP0/CP1/MMU subsystems (core-level UVM pass). **Complete.**
- Gate 3 — initialized AHB boot ROM. **Complete.**
- Gate 4 — inherited exception/interrupt baseline. **Complete.**
- Gate 5 — instruction/data cache integration. **Complete.**
- Gate 6 — shared-D-cache coherency and SMP ordering baseline. **Complete.**
- Gate 7 — external CDC contract and EP4CGX150 CDC regression. **Complete.**
- Gate 8 — directed dual-core wrapper regression. **Complete.**
- Gate 11 — module/file inventory, parameter set, and top-level port enumeration. **Complete.**

### Roadmap Ladder

- Gate 9 — synthesis closure (placement, routing and timing).
- Gate 10 — FPGA / system bring-up.

---

## 12. Revision History

Newest entries on top. Update each _pending_ / _TBD_ row with the real date and commit
hash after `git commit`.

| Rev | Date | Commit | Summary | Resolved Issues |
|-----|------------|------------|---------|-----------------|
| 1.8 | 2026-12-25 | `e66af008` | **`IRQ_CTRL`: per-core interrupt routing, IPIs and run control.** With `IRQ_CTRL` = 1 the complex puts `mips32_1x4_irq_ctrl` (unchanged) on the shared data bus after the data arbiter, in either mode; parameters `IPI_LINE` and `CORE_RUN_RESET`. Each core takes `hw_irq` through its own mask with its IPIs on `IPI_LINE`, and `CORE_RUN` holds cores in reset alongside `core_enable`. The LL/SC invalidate now comes from the arbiter's side, so a store to the window counts too. Default 0 keeps the build as it was: `make verilator_all` gives the same 72 PASS lines as before. `make verilator_sysbus` also runs with the controller (25 checks; 4 mutants caught) and `make verilator_irq` with it (18 checks). | |
| 1.7 | 2026-12-25 | `1863b815` | **`SYSTEM_BUS`, `DCACHE_WRITE_THROUGH` and `CACHE_LINES` (for the A-E4GX75).** With `SYSTEM_BUS` = 1 the complex has no boot ROM or decoder: `i_*` and `d_*` carry every access to a system that decodes them, uncached ones go around the shared caches (new `hdl/mips32_1x2_uncached_split.sv`), and CACHE's invalidates reach the caches. New `d_HPROT` output. The shared caches take `CACHE_LINES` and the D-cache a write-through mode (`direct_mapped_cache_controller` and `ahb_direct_mapped_cache` gain `NUM_LINES`, `WRITE_THROUGH` and an invalidate input). Defaults keep the build as it was: `make verilator_all` gives the same 72 PASS lines as before. New `hvl/mips32_1x2_sysbus_tb.sv` (`make verilator_sysbus`, 13 checks, 6 runs). | |
 `05c90b40c` | **Routed layout on Nangate45 (§9.4); no RTL change.** The complex misses 10 ns by 15.85 ns at the typical corner, with timing repair cut short; the FPU is not the limit. | |
| 1.5 | 2026-12-21 | `c5483a3` | **DDR at physical `0x0000_0000`, boot ROM contents in synthesis builds.** The data decoder's DDR window moves from `0x8000_0000`, which the MMU never makes from `kseg0` or `kseg1`, to `0x0000_0000`. `ahb_decoder` selects a slave only as `HREADY` ends the address phase. With `SYNTHESIS` (not ISE) `boot_rom_ahb` reads `boot_rom_image_pkg`. New `mips32_1x2_ddr_tb` and `boot_rom_image_tb`; the first found three faults in the shared D-cache (sub-word stores cleared the other bytes, a transfer accepted as another completed was lost, an extra read after a fill corrupted the next miss), fixed in `ahb_direct_mapped_cache` and `direct_mapped_cache_controller`. `make verilator_all`'s benches pass (Verilator 5.052). Not synthesized. | `BUG-094`, `BUG-095` |
| 1.4 | 2026-12-19 | `caac718c` | **Synthesis measured for sky130 (§9).** 185,175 cells, 1.747 mm², 17,088 flip-flops without the boot ROM; about 20 ns a cycle before placement with the FPU's 25-cycle paths left out. The Makefile selects `AREA 3`; no RTL change. | `HW-036`, OI-D2 |
| 1.3 | 2026-12-19 | `b14ad0df` | **32-entry TLB (FEAT-051 step 13).** Parameter `TLB_ENTRIES` (default 16) passes to every core. | |
| 1.2 | 2026-12-19 | `12992561` | **1 KB TLB pages (FEAT-051 step 12).** Parameter `SMALL_PAGES` (default 0) passes to every core. | |
| 1.1 | 2026-12-16 | `f8457f78` | **EJTAG TAP chain (FEAT-086 11d).** Ports `ej_tck`, `ej_tms`, `ej_tdi`, `ej_trst_n` in and `ej_tdo`, `ej_tdo_oe`, `ej_prrst`, `ej_perrst` out: the cores' TAPs in one chain, TDI → core 0 → core 1 → TDO. The IADTM_1000 ASIC top and both benches tie `ej_trst_n` low. | FEAT-086 |
| 1.0 | 2026-12-16 | `fdc64271` | **FEAT-051 options and per-core inputs brought out.** Parameters `SHADOW_SETS`, `BIG_ENDIAN`, `EJTAG` and `MIPS16` pass to every core; ports `nmi`, `soft_reset` and `dint` (one bit per core) replace the tie-offs. The IADTM_1000 ASIC top and both benches tie them to 0. `make verilator_all` passes (wrapper 12/12, decoder 10/10, LL/SC 5/5, irq 18/18). | FEAT-051 |
| 0.9 | 2026-12-09 | _pending_ | **Closed `VER-046`: a bench drives `hw_irq` through the complex.** New `hvl/mips32_1x2_irq_tb.sv` (`make verilator_irq`, added to `verilator_all`) and its boot program `hvl/mips32_1x2_irq_boot.S` (assembled with `llvm-mc -triple=mipsel`; `hvl/mips32_1x2_irq_boot.hex`). Both cores enable IM7..IM2, and the handler logs Cause to a per-core area on the peripheral port (`0x1000_0000 + 0x100 * CPUNum`, from EBase) and masks the lines it saw. Each of `hw_irq[0]`..`[5]` alone reaches both cores with only `Cause.IP2`..`IP7` set and ExcCode 0; nothing more is taken once every line is masked; with core 1 held in reset, core 0 takes `hw_irq[2]` and core 1 nothing. 18 of 18 (Verilator 5.052); copies with core 1's lines tied low or the six lines reversed fail. `make verilator_all` (all five benches) passes. No RTL change. | `VER-046` |
| 0.8 | 2026-12-08 | _pending_ | **`mips32_1x2_tb` T5 follows `ahb_arbiter`'s input stages (`VER-063`).** The reworked arbiter accepts an idle master's transfer at once and holds it in a pending register, so a core waiting for the instruction bus no longer keeps its request on its own port, and T5 stopped as soon as both cores were serviced, before seeing both request in one cycle ("no simultaneous requests observed"; it passed against the arbiter before `d0350930`). T5 now also counts a cycle with both cores' transfers outstanding in `u_i_arb` (`r_acc`) and watches until it has seen contention and service for both. `make verilator_all` (all four benches) and `make questa_all` pass. | — |
| 0.7 | 2026-12-07 | `454ebf3a` | **Closed `VER-050`: the boot ROM's port B is simulated.** `make verilator_all` (Verilator 5.052, `6b565d2e`): the wrapper bench boots its jump-to-kseg0 image through port B, 12 PASS; AHB decoder 10 PASS; data-arbiter repro passes; LL/SC 5 of 5. `IADTM_1000` `make check` elaborates with the new port. | `VER-050` |
| 0.6 | 2026-12-07 | `9517075a` | **`BUG-072`: instruction fetches in the boot ROM window are served inside the complex.** `boot_rom_ahb` gains a read-only port B on the same array (`B_HSEL`, `B_HTRANS`, `B_HADDR`, `B_HRDATA`; no wait states). Between the instruction arbiter and the I-cache, a fetch in `0x1FC0_0000`–`0x1FC0_FFFF` goes to port B instead of the I-cache, with a data-phase select captured on HREADY as the data decoder does; everything else goes through the I-cache to `i_*` as before. The reset fetch at `0xBFC0_0000` no longer depends on the system answering it on `i_*` (in `IADTM_1000` it went to `ddr_arb`). `mips32_1x2_tb` boots from a new three-word image (`hvl/mips32_1x2_tb_boot.hex`: jump to kseg0) so its `i_*` checks still see fetches. Not yet simulated (`VER-050`). | BUG-072 |
| 0.5 | 2026-12-07 | `f3b82809` | **Documentation accuracy pass.** The complex runs the MIPS32 Release 1 ISA with an R2-style CP0 (not MIPS32r2); the pipeline is IF/ID/RD/EX/WB; each core has its own MMU/TLB (nothing is shared); the I-cache sits after the instruction arbiter and the D-cache on the DDR window; the boot ROM is on the data path only; exceptions, interrupts, TLB refill, Count/Compare and the CP0 registers are complete, not partial; the CP1 table lists ROUND/TRUNC/CEIL/FLOOR.W.S and the FP conditional moves; the core regression figure is the 2026-11-24 UVM run; the claimed 7/7 interrupt bench of this complex does not exist (interrupt delivery is checked by the CP0 bench); the wrapper bench prints 12 PASS; the LL/SC bench is listed; the arbitration diagram shows two cores, not four. | |
| 0.4 | 2026-11-25 | `cc40e17c` | **`boot_rom_ahb` loads `HEX_FILE` under Xilinx ISE synthesis.** The `$readmemh` was under `` `ifndef SYNTHESIS `` (for the ASIC flow, `dc3d3a621`), and the ML505 build defines `SYNTHESIS` for sv2v, so its boot ROM synthesized to all zeros. It now loads when `XILINX_ISE` is defined, and still stays out of an ASIC build (`SYNTHESIS` without a vendor macro); Quartus builds, which define neither, are unchanged. XST also ignores an initialization file that does not fill the array, so the ML505 pads its image to `DEPTH_WORDS`. | _none_ |
| 0.3 | 2026-10-13 | `e92886bf` | **Filelist carries `math_common_pkg.sv`.** `inc/mips32_1x2_filelist.mk` now lists `units/math/hdl/math_common_pkg.sv`, which `boot_rom_ahb.sv` imports for `clog2`; without it the unit did not elaborate from its own filelist. No RTL change. | _none_ |
| 0.2 | 2026-08-05 | `6157fce8` | Added controlled secondary release, dual-core interrupt coverage, architectural SC result writeback, cross-core LL reservation invalidation, `SYNC` ordering, and the verified EP4CGX150 CDC contract. | OI-R2, OI-R5, OI-V1 |
| 0.1 | 2026-06-16 | `e46ef81a` | **Documentation update for the mips32_1x2 CPU complex README.** Reformatted to the CPU README standard; folded the flat §1–§18 layout into the canonical §1–§13 scheme (planning content moved to §10, risks to §11 OI-R items), added the mandatory §1 status line, §9 synthesis skeleton, and identity/footer frame. | _n/a_ |

---

## 13. Project Assessment

The architecture has evolved beyond a simple educational CPU.

The current challenge is no longer ISA implementation.

The primary remaining challenges are:

- architectural exception correctness
- privilege semantics
- MMU/TLB correctness
- complete 1x2 synthesis and physical characterization
- physical FPGA configuration (`CONF_DONE` remains low)
- full software SMP/Linux validation of the shared-cache ordering model

These are the same classes of problems encountered in real operating-system-capable processors.

---

It's All Digital To Me © 2018–2026 Kyle D. Gilsdorf — [CERN-OHL-P-2.0](../../../../LICENSE)
