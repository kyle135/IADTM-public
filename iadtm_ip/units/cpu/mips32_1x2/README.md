# mips32_1x2 — Dual-Core MIPS32r2 CPU Complex

**Company:** It's All Digital To Me
**Engineer:** Kyle D. Gilsdorf
**License:** [Creative Commons Attribution 4.0 International](https://creativecommons.org/licenses/by/4.0/)

---

`mips32_1x2` is a synthesizable dual-core MIPS32r2-compatible CPU complex that aggregates
two `mips32_1` scalar 5-stage in-order pipelines behind shared AHB-Lite instruction and
data interconnects, a software-managed MMU/TLB, per-core CP0/CP1 coprocessors, and an
upstream DDR/peripheral fabric. It masters dual AHB-Lite buses (instruction + data) and is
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
   - 9.2 [Mapped Synthesis (sky130hd / Nangate45)](#92-mapped-synthesis-sky130hd--nangate45)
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

`mips32_1x2` is a synthesizable dual-core MIPS32r2-compatible CPU complex targeting FPGA and experimental Linux-capable SoC research. The complex integrates two `mips32_1` scalar in-order pipelines, shared AHB-Lite instruction and data interconnects, a software-managed MMU/TLB subsystem, CP0 system control coprocessors, CP1 floating-point units, and an upstream-facing DDR/peripheral architecture.

The project is currently in RTL bring-up stage with individual-core UVM validation complete and subsystem-level integration in progress.

The architecture is intentionally designed around:

- MIPS32r2 privilege and exception semantics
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
FPGA-soft MIPS32r2 multicore Linux-capable CPU subsystem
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

**Last verification result (2026-06-16):** core-level 288/288 pass; complex-level sim not yet run

The following table summarizes the implementation maturity of the major architectural subsystems within the current RTL revision. The current multicore/SMP support level is summarized below.

| Area | What it does | Status | Notes |
|---|---|---|---|
| Scalar pipeline | Executes one scalar `mips32_1` core with five-stage in-order behavior. | Functional | Core-level UVM regression is passing. |
| MMU/TLB | Translates virtual addresses and manages software-loaded TLB state. | Implemented | Shared by all cores through the complex wrapper. |
| CP0 | Provides privileged state, exception control, and TLB management. | Implemented (partial architectural semantics pending) | Exception and interrupt semantics still need completion. |
| CP1 | Provides single-precision floating-point execution and control. | Implemented (single-precision IEEE754 subset) | Full architectural FP coverage is still incomplete. |
| AHB arbitration | Arbitrates instruction and data bus access across the two cores. | Functional | Keeps shared interconnect traffic ordered. |
| Multi-core topology | Aggregates four scalar cores into one SMP-style complex. | Functional | Topology is present; coherency is not. |
| Boot ROM | Supplies reset/bring-up code for early firmware execution. | Stub only | Intended for ROM bring-up and early console boot. |
| DDR integration | Connects the complex to external memory. | External | Upstream board / controller dependent. |
| UART integration | Provides early serial console support. | Planned upstream | Needed for ROM banner and bring-up diagnostics. |
| Interrupt controller | Collects and routes interrupt sources to the cores. | Partial | Required for timer and peripheral interrupts. |
| Linux boot | Runs the full OS bring-up path. | Not attempted | Deferred until MMU/exception flow stabilizes. |
| SMP coherency | Keeps core caches and memory views coherent. | Not implemented | Future cache-coherent SMP work. |
| Complex-level simulation | Exercises the full dual-core SoC as a system. | Not completed | Top-level integration still under bring-up. |
| Core-level UVM regression | Validates the core pipeline and architectural behavior. | 288/288 pass | Current checked-in core regression result. |

---

## 2. Programmer's Model

The software-visible architectural state of `mips32_1x2` is the union of four identical
`mips32_1` per-core states: a MIPS32r2 general-purpose register file plus the per-core CP0
control plane and per-core CP1 floating-point state. The CP0 control registers (the
exception/interrupt/TLB control plane) are documented as an architectural subsystem in
[§3.6](#36-cp0--system-control-coprocessor); CP1 floating-point state in
[§3.7](#37-cp1--floating-point-unit).

### 2.1 Architectural Registers (per-core state)

Each `mips32_1` core presents a classic MIPS32r2 architectural register set: a `32 × 32-bit`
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

`mips32_1x2` is a dual-core complex of scalar 5-stage in-order MIPS32r2-style pipelines
sharing AHB-Lite interconnects, a software-managed MMU/TLB, and per-core CP0/CP1
coprocessors. This section documents the microarchitecture as-built; *plan* material
(memory map, boot strategy, exception/TLB-refill bring-up flows, FPGA bring-up, SMP roadmap)
lives in [§10](#10-bring-up--integration-plan).

### 3.1 Pipeline / Datapath

Each `mips32_1` core is a scalar 5-stage in-order MIPS32r2-style pipeline. Each core uses a
classic scalar five-stage in-order pipeline (one instruction in flight per stage; nominally
one instruction per cycle absent hazards):

```text
IF → ID → EX → MEM → WB
```

#### 3.1.1 Pipeline Block Diagram

```mermaid
flowchart LR
    IF[IF
Instruction Fetch] --> ID[ID
Decode / Register Read]
    ID --> EX[EX
ALU / Branch / CP Ops]
    EX --> MEM[MEM
Load / Store / MMU]
    MEM --> WB[WB
Register Writeback]

    EX -. forwarding .-> ID
    MEM -. forwarding .-> ID
    WB -. forwarding .-> ID

    CP0[CP0
Status / Cause / EPC / TLB Control] <--> EX
    CP1[CP1
Floating Point Unit] <--> EX
    MMU[MMU / TLB] <--> MEM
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
| ID hazard detect | Detects load-use, CP0, CP1, and dependency hazards. | Prevents compiler-generated code from observing stale values. |
| EX exception detect | Detects arithmetic, syscall, break, reserved-instruction, and coprocessor exceptions. | Required for architectural exception correctness. |
| MEM fault detect | Detects address, TLB, load/store, and bus faults. | Required for MMU and Linux paging. |
| WB commit | Commits architectural register state. | Must be suppressed on killed/flushed instructions. |

### 3.3 Implemented Core Features

The table below summarizes the major architectural capabilities currently implemented inside each `mips32_1` processing core.

| Feature | What it does | Status |
|---|---|---|
| Integer ALU | Performs integer arithmetic and logic on GPR operands. | yes |
| Branch delay slots | Executes the architectural delay-slot instruction before branch redirection. | yes |
| Forwarding network | Reuses in-flight results to avoid unnecessary pipeline stalls. | yes |
| Load-use hazard detection | Detects cases where a just-loaded value is not yet ready. | partial |
| CP0 interface | Exposes privileged register access and exception control. | yes |
| CP1 interface | Exposes floating-point register and control access. | yes |
| MMU translation | Converts virtual addresses to physical addresses through the TLB. | yes |
| AHB instruction bus | Fetches instructions from the shared memory fabric. | yes |
| AHB data bus | Reads and writes data memory and peripherals. | yes |
| Exceptions | Captures synchronous faults and redirects control flow. | partial |
| Interrupts | Accepts asynchronous interrupt requests from the system. | partial |
| TLB refill support | Supports software-driven refill handling through CP0. | partial |

### 3.4 Top-Level Architecture

```text
                      mips32_1x2

    ┌──────────────────────────────────────────────┐
    │                                              │
    │   4× mips32_1 scalar pipelines               │
    │                                              │
    │   Shared instruction AHB arbiter             │
    │   Shared data AHB arbiter                    │
    │                                              │
    │   ahb_decoder                                │
    │     ├── boot ROM window                      │
    │     ├── peripheral bus                       │
    │     └── DDR window                           │
    │                                              │
    │   Per-core CP0                               │
    │   Per-core CP1                               │
    │                                              │
    │   Shared software-managed TLB                │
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
| `kuseg` | `0x0000_0000`–`0x7FFF_FFFF` | TLB translated | From TLB entry | User / kernel | User-space virtual address region. Linux user processes normally execute from this range. |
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

The Translation Lookaside Buffer is a small, fully-associative, software-managed structure used to translate virtual pages into physical frames. It is shared by instruction and data translation paths through the MMU control interface.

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
| Cacheability / `N` bit | partial | Encodes whether a mapping should be treated as cacheable or non-cacheable. Full cache behavior is future work. |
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

- No dual-page EntryLo0/EntryLo1 pairing
- No cache implementation yet
- No hardware refill walker
- TLB exception orchestration incomplete

### 3.6 CP0 — System Control Coprocessor

The CP0 subsystem implements the architectural control state required for privilege management, exceptions, interrupts, and TLB management.

#### 3.6.1 Implemented Control Registers

The following CP0 architectural registers are currently implemented or partially implemented. These registers form the control plane for exceptions, interrupts, virtual memory, and operating-system privilege management.

| Register | Status | Description | Bring-Up / Linux Relevance |
|---|---|---|---|
| `Status` | partial | Global processor status register. Holds interrupt enable state, exception level state, privilege-related control bits, and coprocessor usability bits. | Required for interrupt masking, exception entry/exit, kernel/user transitions, and CP1 enable control. |
| `Cause` | partial | Records the reason for the most recent exception and exposes pending interrupt state. Includes exception-code fields and interrupt-pending bits. | Required for exception dispatch, interrupt handling, timer IRQ handling, and debug visibility during early boot. |
| `EPC` | partial | Exception Program Counter. Captures the instruction address to resume from after an exception. | Essential for precise exceptions, `ERET`, TLB refill restart, interrupt restart, and syscall return. |
| `EntryHi` | yes | TLB high-half register. Holds the virtual page number and ASID used for TLB lookup, probe, and write operations. | Required for software-managed TLB refill and address-space switching. |
| `EntryLo0` | yes | TLB low-half register. Holds physical frame number and page attribute bits such as valid, dirty, global, and cacheability state. | Required for mapping virtual pages to physical memory during TLB refill. |
| `Index` | yes | Selects a specific TLB entry for indexed TLB operations such as `TLBWI` and records probe results for `TLBP`. | Needed for deterministic TLB setup, wired mappings, and TLB debug tests. |
| `Random` | yes | Provides a pseudo-random TLB replacement index above the wired-entry range. Used by `TLBWR`. | Needed for normal software-managed refill behavior once dynamic mappings are enabled. |
| `Wired` | yes | Defines the number of fixed TLB entries that are excluded from random replacement. | Useful for permanent kernel, exception-vector, UART, and early RAM mappings. |
| `Compare` | partial | Timer compare register. When `Count == Compare`, a timer interrupt should be generated. | Required for Linux scheduler ticks, timekeeping, and basic timer interrupt validation. |
| `Count` | partial | Free-running processor counter used with `Compare` for timer interrupt generation. | Required for periodic timer interrupts and early operating-system timebase support. |
| `EBase` | yes | Exception base register. Provides the base address for vectored exceptions and includes CPU number support. | Required for exception-vector relocation and SMP CPU identification. |
| `CORE_ID` / `CPUNum` | yes | Per-core identity value exposed through CP0 state. | Required for multicore boot, secondary-core identification, and future SMP initialization. |

The above mirrors the unit standard's `Bits | Name | Access | Reset | Description` register
discipline at the architectural-register granularity available today; per-field bit layouts
(`Status.EXL`, `Cause.BD`, `Cause.ExcCode`, etc.) are exercised through the exception flow in
[§10.4](#104-exception-flow).

#### 3.6.2 Architectural Goals

The CP0 implementation targets compatibility with:

```text
MIPS32r2 privileged-resource architecture
```

with particular focus on:

- software-managed TLB refill
- Linux-compatible exception semantics
- SMP-capable CPU numbering
- interrupt masking and dispatch

#### 3.6.3 Major Remaining Work

##### Exception Engine

Still required:

```text
ExcCode generation
BadVAddr updates
BD bit handling
EXL semantics
vector selection
nested exception behavior
ERET flow
```

##### Timer Interrupt

Still required:

```text
Count increment
Compare match
Cause.TI behavior
interrupt assertion
```

### 3.7 CP1 — Floating Point Unit

Each core instantiates a CP1 floating-point coprocessor implementing a single-precision IEEE754-oriented execution model. The CP1 floating-point subsystem currently supports the following architectural features.

#### 3.7.1 Implemented Features

| Feature | Status |
|---|---|
| FPR file | yes |
| FCSR | partial |
| MFC1/MTC1 | yes |
| ADD.S | yes |
| SUB.S | yes |
| MUL.S | yes |
| DIV.S | yes |
| Compare instructions | partial |
| Condition codes | partial |

#### 3.7.2 Design Notes

Current implementation prioritizes:

```text
architectural correctness
over
performance optimization
```

All FP datapaths are currently combinational.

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
| No lazy FPU switching | SMP limitation |
| Software-managed interlocks | compiler sensitivity |
| Incomplete NaN handling | libm risk |

### 3.8 AHB Architecture

The complex uses AHB-Lite style buses internally. Each core exposes separate instruction and data AHB master interfaces. The dual-core wrapper arbitrates these into shared upstream ports.

#### 3.8.1 AHB Arbitration Topology Diagram

```mermaid
flowchart LR
    subgraph Cores[Four mips32_1 Cores]
        C0I[core0 i_*]
        C1I[core1 i_*]
        C2I[core2 i_*]
        C3I[core3 i_*]
        C0D[core0 d_*]
        C1D[core1 d_*]
        C2D[core2 d_*]
        C3D[core3 d_*]
    end

    C0I --> IARB[Instruction AHB Arbiter
Round-robin N=4]
    C1I --> IARB
    C2I --> IARB
    C3I --> IARB

    C0D --> DARB[Data AHB Arbiter
Round-robin N=4]
    C1D --> DARB
    C2D --> DARB
    C3D --> DARB

    IARB --> IPORT[i_* upstream instruction port]
    DARB --> DEC[AHB Decoder]

    DEC --> BOOT[Boot ROM window]
    DEC --> PERI[p_* peripheral port]
    DEC --> DDR[d_* DDR port]

    IPORT --> SYSARB[System-level DDR arbiter / bridge]
    DDR --> SYSARB
    SYSARB --> MEM[MIG / DDR controller]
```

#### 3.8.2 Transaction Ownership

| Path | Owner | Notes |
|---|---|---|
| Per-core `i_*` | Individual CPU core | Instruction fetch traffic only. |
| Shared `i_*` | Instruction arbiter winner | Exits the complex and is expected to reach DDR or boot memory upstream. |
| Per-core `d_*` | Individual CPU core | Load/store traffic. |
| Decoder `p_*` | Data transaction targeting peripheral window | Used for UART, timer, interrupt controller, mailbox, and spinlock blocks. |
| Decoder `d_*` | Data transaction targeting DDR window | Used for RAM and kernel/userspace memory. |

#### 3.8.3 Instruction Bus

```text
4 instruction masters
 → round-robin arbiter
 → upstream DDR path
```

#### 3.8.4 Data Bus

```text
4 data masters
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

The module/file inventory of the `mips32_1x2` complex is _not yet characterized_ in this
README: the original architecture document does not enumerate the constituent `.sv` /
`.svh` files. The complex is built from two `mips32_1` core instances plus the shared
arbiters and AHB decoder named throughout [§3.8](#38-ahb-architecture).

| File | Module | Role | Status |
|------|--------|------|--------|
| _not yet characterized_ | `mips32_1x2` | Top-level dual-core complex integration | **WIP** |
| _not yet characterized_ | `mips32_1` (×4) | Scalar 5-stage in-order core instance | **Complete** (core-level) |
| _not yet characterized_ | instruction AHB arbiter | Round-robin (N=4) instruction-fetch arbitration | **WIP** |
| _not yet characterized_ | data AHB arbiter | Round-robin (N=4) data-bus arbitration | **WIP** |
| _not yet characterized_ | `ahb_decoder` | Boot ROM / peripheral / DDR window decode | **WIP** |

See [§11 OI-D1](#11-open-items) for the tracked file-enumeration gap.

---

## 5. Parameters

The top-level `mips32_1x2` complex parameterizes its constituent cores by a per-instance
core identity. The per-instance override convention is: each `mips32_1` instance is
instantiated with a distinct `CORE_ID(ci)` value (`ci` = `0..3`), which propagates into that
core's CP0 `CORE_ID` / `CPUNum` / `EBase` CPU-number fields used for multicore boot and SMP
CPU identification (see [§3.6](#36-cp0--system-control-coprocessor)). The remaining top-level
parameter set (bus widths, TLB entry count, arbiter `N`) is _not yet characterized_ in this
README; the values stated in [§3](#3-architecture) prose (e.g. 16 TLB entries, round-robin
`N=4`) are the as-described defaults.

| Parameter | Default | Description |
|-----------|---------|-------------|
| `CORE_ID(ci)` | `0..3` (per instance) | Per-core identity override; drives CP0 `CORE_ID`/`CPUNum`/`EBase` CPU-number fields. |
| _not yet characterized_ | _not yet characterized_ | Remaining top-level parameters (bus widths, TLB depth, arbiter N) not enumerated in source doc; see [§11 OI-D1](#11-open-items). |

---

## 6. External Interface

The `mips32_1x2` top-level interface masters dual AHB-Lite buses upstream (an arbitrated
instruction port and an arbitrated data port that fans out through the AHB decoder to boot
ROM, peripheral, and DDR windows). Port-direction prefixes follow
[`CODING_STANDARDS.md` §3.2](../../../doc/CODING_STANDARDS.md): inputs `i_`, outputs `o_`,
bidirectional `t_`. The exact port-level signal table is _not yet characterized_ in the
source architecture document; the signal *groups* below are reconstructed from
[§3.8](#38-ahb-architecture) and tracked in [§11 OI-D1](#11-open-items).

### 6.1 Clocks and Resets

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| _not yet characterized_ | in | 1 | System clock (`cpu_clk` domain). |
| _not yet characterized_ | in | 1 | Active-low asynchronous reset. |

Clock-domain crossing between `cpu_clk`, `mig_ui_clk`, and `pcie_user_clk` is handled
externally; no CDC logic exists inside `mips32_1x2` (see [§11 OI-R5](#11-open-items)).

### 6.2 Instruction AHB Master Group

The upstream instruction port (`i_*`) is the round-robin instruction-arbiter winner; it
exits the complex and is expected to reach DDR or boot memory upstream (see
[§3.8.2](#382-transaction-ownership)).

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| _not yet characterized_ | out | _not yet characterized_ | Upstream `i_*` AHB-Lite instruction master (arbitrated). |

### 6.3 Data AHB / Peripheral / DDR Group

The data path is arbitrated round-robin, then split by the AHB decoder into the boot ROM
window, the peripheral port (`p_*`), and the DDR port (`d_*`).

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| _not yet characterized_ | out | _not yet characterized_ | `p_*` AHB-Lite peripheral port (UART, timer, interrupt controller, mailbox, spinlock). |
| _not yet characterized_ | out | _not yet characterized_ | `d_*` AHB-Lite DDR port (RAM, kernel/userspace memory). |

**Reset Behaviour.** Reset is active-low and asynchronous, sampled per the coding standard
(`@(posedge i_clk, negedge i_rstn)`). On reset, each core's program counter is set to the
MIPS reset vector `0xBFC0_0000` (boot ROM at physical `0x1FC0_0000`, fetched uncached through
`kseg1`). Exact reset polarity/sensitivity at the top-level port boundary is _not yet
characterized_ pending the port-table enumeration in [§11 OI-D1](#11-open-items).

---

## 7. Instruction Set Coverage

This section separates:
- **Implemented**: decoded and wired into execute/writeback paths in RTL.
- **Tested**: confirmed by automation that currently runs clean in this workspace.

Each core is a MIPS32r2-style scalar pipeline; the per-mnemonic ISA-coverage tables are owned
by the `mips32_1` core README and are not duplicated here. The complex inherits its
integer/coprocessor ISA coverage from that document — see the `mips32_1` README §7 for the
authoritative Implemented/Tested/Evidence family and per-mnemonic tables. The
floating-point (CP1) subset implemented per-core is summarized in
[§3.7.1](#371-implemented-features); the integer/CP0 capability summary is in
[§3.3](#33-implemented-core-features).

Validation run summary (2026-06-16):
- core-level UVM regression: **PASS** (`288/288 pass` — current checked-in core result)
- complex-level (top-level dual-core) simulation: **BLOCKED** (not yet run; top-level integration under bring-up)

### 7.1 Instruction Families

| Family | What it does | Implemented | Tested | Evidence |
|--------|--------------|-------------|--------|----------|
| Integer / coprocessor ISA (per `mips32_1`) | Full MIPS32r2-style integer + CP0/CP1 instruction set as decoded by each core. | Yes (per core) | Yes (core-level) | `mips32_1` README §7; core-level UVM 288/288 pass. |
| Floating point (CP1, single-precision) | `MFC1`/`MTC1`, `ADD.S`, `SUB.S`, `MUL.S`, `DIV.S`; compares/condition codes partial. | Partial (single-precision subset) | Indirect | [§3.7.1](#371-implemented-features) feature table; combinational FP datapaths. |
| TLB / CP0 operations | `TLBP`, `TLBR`, `TLBWI`, `TLBWR`, `ERET` and CP0 move ops. | Partial | No | [§3.5.3.4](#3534-cp0-tlb-operations); exception orchestration incomplete. |

See [§11 Open Items](#11-open-items) for tracked incomplete work.

---

## 8. Verification

Core-level verification uses the `mips32_1` UVM environment (288/288 pass). Complex-level
(top-level dual-core SoC) simulation has not yet been run — top-level integration is still
under bring-up. The dedicated complex-level testbench/harness is _not yet characterized_ in
this README; see [§11 OI-V1](#11-open-items).

### 8.1 Files / Components

| File | Status | Description |
|------|--------|-------------|
| `mips32_1` UVM environment | **Complete** | Core-level UVM regression (owned by the `mips32_1` core); current result 288/288 pass. |
| _not yet characterized_ | **Scaffold** | Complex-level (dual-core SoC) testbench / harness; not yet built (see [§11 OI-V1](#11-open-items)). |

### 8.2 Test Cases / Workloads

| Test | Description | Status |
|------|-------------|--------|
| Core-level UVM regression | Validates the `mips32_1` core pipeline and architectural behavior. | 288/288 pass |
| Complex-level system simulation | Exercises the full dual-core SoC as a system. | Not completed (top-level integration under bring-up) |

### 8.3 How to Run

#### Software Tools Installation

Install the MIPS32_1x2 simulation/compiler chain used by this flow.

```bash
# Ubuntu / Debian host utilities
sudo apt-get update
sudo apt-get install -y make python3 gcc-mips-linux-gnu binutils-mips-linux-gnu

# Vivado 2023.2 simulator chain (xvlog/xelab/xsim)
export PATH=/NAS/tools/xilinx/Vivado/2023.2/bin:$PATH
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
# Core-level UVM regression is run from the mips32_1 core directory;
# complex-level make targets are not yet characterized (see §11 OI-V1).
```

Core-level expected pass marker (from the `mips32_1` UVM flow):
`Total=288 Pass=288 Fail=0 — UVM_ERROR=0`. The complex-level runner, make targets, and
expected pass marker are _not yet characterized_ pending the complex-level testbench
([§11 OI-V1](#11-open-items)).

---

## 9. Synthesis Results

Synthesis of the `mips32_1x2` complex has **not yet been characterized**. Only a hand-rolled
`run_synth.sh` flow exists today; no cell counts, area, flip-flop counts, Fmax, or STA slack
have been measured for this complex. Per the never-fabricate rule, every metric below is the
explicit `_not yet characterized_` placeholder rather than a guessed number; the gap is
tracked as [§11 OI-D2](#11-open-items).

### 9.1 Flow

Current synthesis flow:

```text
sv2v
 → Verilog 2005 flattening
 → Yosys synthesis
 → JSON/netlist generation
```

Commands:

```bash
cd syn
bash run_synth.sh
```

This section is reserved for the ORFS-mapped sky130hd synthesis baseline for
this complex. The flow has not yet been run, so tool versions,
liberty/platform, and measurement date are still _not yet characterized_.

| Path | Make target / script | Source flow | Stat block to read |
|------|----------------------|-------------|--------------------|
| ORFS | _not yet characterized_ | yosys + `dfflibmap` + `abc -liberty …/sky130hd/lib/*tt_*.lib` | _not yet characterized_ |

### 9.2 Mapped Synthesis (sky130hd / Nangate45)

| Row label | mips32_1x2 (complex) |
|-----------|----------------------|
| `Platform` | _not yet characterized_ |
| `Liberty corner` | _not yet characterized_ |
| `Total cells` | _not yet characterized_ |
| `Chip / cell area (µm²)` | _not yet characterized_ |
| `Sequential area (µm² / %)` | _not yet characterized_ |
| `sky130_fd_sc_hd__dfrtp_*` | _not yet characterized_ |
| `sky130_fd_sc_hd__dfxtp_*` | _not yet characterized_ |
| `Total FFs` | _not yet characterized_ |

No mapped (post-`abc -liberty`) stat block and no STA run exist for the complex; Setup WNS,
Hold WNS, and Fmax are therefore omitted (STA not run). All metrics resolve via the live
`*synth.log` / STA log once the flow is run — tracked as [§11 OI-D2](#11-open-items).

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
| 0x1FC0_0000 | Boot ROM |
| 0x8000_0000 | DDR / RAM |
| 0x1000_0000 | Peripherals |

#### 10.1.1 Planned Peripheral Layout

The following peripheral allocations are planned for the low-speed peripheral bus.

| Address | Device |
|---|---|
| 0x1000_0000 | UART |
| 0x1000_1000 | Timer |
| 0x1000_2000 | Mailbox / Spinlock |
| 0x1000_3000 | Interrupt controller |

### 10.2 SMP Status

The architecture is physically multicore but not yet architecturally coherent.

#### 10.2.1 Current SMP Limitations

| Area | Status |
|---|---|
| Shared memory | yes |
| Cache coherency | no |
| LL/SC snooping | no |
| Inter-core interrupts | no |
| Mailboxes | no |
| Spinlock hardware | no |
| Memory ordering model | incomplete |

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

The exception subsystem should eventually implement the following architectural flow:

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

### HIGH — Risk: Exception precision (delay-slot / nested / restart)

**ID:** OI-R1  **Scope:** architecture, CP0 exception engine

The architecture still requires precise exception sequencing for delay-slot exceptions,
nested exceptions, TLB refill flow, interrupt restart, and `ERET` semantics. The faulting
instruction must either complete architecturally or be precisely restartable through `EPC`
and `ERET`. This is currently the highest architectural risk; the CP0 exception engine still
needs `ExcCode` generation, `BadVAddr` updates, `BD`-bit handling, `EXL` semantics, vector
selection, nested-exception behavior, and the full `ERET` flow.

- **Recommendation:** Implement and directed-test the [§10.4](#104-exception-flow) flow
  (precise `EPC` capture, `Cause.BD`/`Cause.ExcCode`/`Status.EXL` updates, vector selection,
  `ERET` restore) before any TLB-translated or interrupt-driven code is run.

### HIGH — Risk: No cache coherency

**ID:** OI-R2  **Scope:** architecture (multi-core topology)

The multicore design currently shares memory without coherency support. Software-visible
ordering between cores is undefined. Linux SMP is not currently possible.

- **Recommendation:** Keep bring-up single-core (secondary cores in a park loop) per
  [§10.2.2](#1022-recommended-bring-up-strategy); defer SMP coherency until the cache
  subsystem and a defined memory-ordering model exist.

### HIGH — Risk: No cache subsystem

**ID:** OI-R3  **Scope:** architecture

The architecture currently operates effectively uncached. This is acceptable for FPGA
bring-up, firmware, and Linux early boot, but not for performance.

- **Recommendation:** Proceed uncached through bring-up; schedule the cache subsystem as
  mid/long-term work (see [§10.8](#108-long-term-goals)) once correctness is proven.

### HIGH — Risk: Boot ROM stub

**ID:** OI-R4  **File:** boot ROM controller (_not yet characterized_)

The current boot ROM returns `32'h0000_0000` for all accesses. A BRAM-backed ROM controller
is still required for any real reset/bring-up code at `0x1FC0_0000`.

- **Recommendation:** Implement a BRAM-backed boot ROM controller mapped at the reset vector
  before attempting [§10.3 Phase 1](#1032-phase-1--rom-bring-up).

### HIGH — Risk: CDC responsibility external

**ID:** OI-R5  **Scope:** architecture (clock domains)

Clock-domain crossing between `cpu_clk`, `mig_ui_clk`, and `pcie_user_clk` is handled
externally. No CDC logic exists inside `mips32_1x2`.

- **Recommendation:** Document and verify the external CDC contract at the integration
  boundary; confirm no internal multi-clock paths are introduced as the complex grows.

### MEDIUM — Complex-level testbench not yet built

**ID:** OI-V1  **Scope:** complex-level verification

Core-level UVM verification passes 288/288, but complex-level (top-level dual-core SoC)
simulation has not yet been run and the dedicated complex-level testbench/harness is not yet
characterized. Top-level integration is still under bring-up.

- **Recommendation:** Build a complex-level testbench (and document make targets / runner /
  expected pass marker in [§8.3](#83-how-to-run)) exercising arbitration, AHB decode, and
  multi-core boot.

### MEDIUM — Synthesis not yet characterized

**ID:** OI-D2  **Scope:** `syn/`, synthesis flow

Only a hand-rolled `run_synth.sh` (sv2v → Yosys → netlist) exists; no generic-mapping or
mapped (sky130hd/Nangate45) stat blocks, no FF/area counts, and no STA have been captured for
the complex. Every [§9](#9-synthesis-results) metric is `_not yet characterized_`.

- **Recommendation:** Wire the ORFS/sky130hd regression-guard path and populate
    [§9.2](#92-mapped-synthesis-sky130hd--nangate45) from the live `*synth.log`;
    refresh on every RTL-touching commit.

### LOW — Module/file and port enumeration incomplete

**ID:** OI-D1  **Scope:** `hdl/` (file list), top-level port list

The constituent `.sv` / `.svh` files of the complex are not enumerated ([§4](#4-module--file-reference)),
and the top-level port table ([§6](#6-external-interface)) and remaining parameter set
([§5](#5-parameters)) are not fully characterized in this README.

- **Recommendation:** Populate [§4](#4-module--file-reference), [§5](#5-parameters), and
  [§6](#6-external-interface) directly from the SV source, matching signal/module names per
  [`CODING_STANDARDS.md`](../../../doc/CODING_STANDARDS.md).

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
- Gate 2 — per-core subsystems inherited from `mips32_1` (CP0 / CP1 / MMU; core-level UVM 288/288; [§3.5](#35-mmu-architecture)–[§3.7](#37-cp1--floating-point-unit)). **Complete.**
- Gate 3 — BRAM-backed boot ROM controller at `0x1FC0_0000` (currently a stub returning zero; [§10.3](#103-boot-strategy)). **Pending** (OI-R4).
- Gate 4 — precise complex-level exception/interrupt sequencing (delay-slot / nested / restart / `ERET`; [§10.4](#104-exception-flow)). **Pending** (OI-R1).
- Gate 5 — cache subsystem (per-core L1, then shared L2; [§10.8](#108-long-term-goals)). **Pending** (OI-R3).
- Gate 6 — cache coherency and an SMP memory-ordering model ([§10.2](#102-smp-status)). **Pending** (OI-R2).
- Gate 7 — clock-domain-crossing contract (`cpu_clk` / `mig_ui_clk` / `pcie_user_clk`; [§10.6](#106-fpga-bring-up-recommendations)). **Pending** (OI-R5).
- Gate 8 — complex-level verification testbench (arbitration, AHB decode, multi-core boot; [§8.3](#83-how-to-run)). **Pending** (OI-V1).
- Gate 9 — synthesis closure for the complex (mapped stat, FF/area, STA; [§9](#9-synthesis-results)). **Pending** (OI-D2).
- Gate 10 — FPGA / system bring-up (memory map, ROM bring-up, staged SMP; [§10](#10-bring-up--integration-plan)). **Pending**.
- Gate 11 — documentation completeness (module/file, port, and parameter enumeration; [§4](#4-module--file-reference)–[§6](#6-external-interface)). **Pending** (OI-D1).

### Completed Gates

- Gate 0 — complex top-level and external interface. **Complete.**
- Gate 1 — multi-core aggregation (arbiters + decoder). **Complete.**
- Gate 2 — inherited per-core CP0/CP1/MMU subsystems (core-level UVM 288/288). **Complete.**

### Roadmap Ladder

- Gate 3 — boot ROM controller (OI-R4).
- Gate 4 — precise exception/interrupt sequencing (OI-R1).
- Gate 5 — cache subsystem (OI-R3).
- Gate 6 — cache coherency / SMP memory ordering (OI-R2).
- Gate 7 — CDC contract (OI-R5).
- Gate 8 — complex-level verification testbench (OI-V1).
- Gate 9 — synthesis closure (OI-D2).
- Gate 10 — FPGA / system bring-up.
- Gate 11 — documentation completeness (OI-D1).

---

## 12. Revision History

Newest entries on top. Update each _pending_ / _TBD_ row with the real date and commit
hash after `git commit`.

| Rev | Date | Commit | Summary | Resolved Issues |
|-----|------------|------------|---------|-----------------|
| 0.1 | 2026-06-16 | `6d463fa3` | **Documentation update for the mips32_1x2 CPU complex README.** Reformatted to the CPU README standard; folded the flat §1–§18 layout into the canonical §1–§13 scheme (planning content moved to §10, risks to §11 OI-R items), added the mandatory §1 status line, §9 synthesis skeleton, and identity/footer frame. | _n/a_ |

---

## 13. Project Assessment

The architecture has evolved beyond a simple educational CPU.

The current challenge is no longer ISA implementation.

The primary remaining challenges are:

- architectural exception correctness
- privilege semantics
- MMU/TLB correctness
- interrupt behavior
- SMP coherency

These are the same classes of problems encountered in real operating-system-capable processors.

---

It's All Digital To Me © 2018–2026 Kyle D. Gilsdorf — CC BY 4.0
