# mips32_1x2 — Quad-Core MIPS32r2 CPU Complex

**Company:** It's All Digital To Me  
**Engineer:** Kyle D. Gilsdorf  
**License:** [Creative Commons Attribution 4.0 International](https://creativecommons.org/licenses/by/4.0/)

---

# Table of Contents

1. Overview
2. Current Status
3. Architectural Goals
4. Top-Level Architecture
5. CPU Core Architecture (`mips32_1`)
   5.1 Pipeline Stages
   5.2 Implemented Features
6. MMU Architecture
   6.1 Design Philosophy
   6.2 Address Segments
   6.3 TLB
   6.4 Current Limitations
7. CP0 — System Control Coprocessor
   7.1 Implemented Registers
   7.2 Architectural Goals
   7.3 Major Remaining Work
8. CP1 — Floating Point Unit
   8.1 Implemented Features
   8.2 Design Notes
   8.3 Current Limitations
9. AHB Architecture
   9.1 Instruction Bus
   9.2 Data Bus
   9.3 Arbitration Policy
10. Memory Map
   10.1 Planned Peripheral Layout
11. SMP Status
   11.1 Current SMP Limitations
   11.2 Recommended Bring-Up Strategy
12. Boot Strategy
   12.1 Phase 1 — ROM Bring-Up
   12.2 Phase 2 — MMU Validation
   12.3 Phase 3 — Minimal Kernel Runtime
   12.4 Phase 4 — Linux
13. Known Critical Risks
14. FPGA Bring-Up Recommendations
15. Verification Priorities
16. Build Flow
17. Long-Term Goals
18. Project Assessment

---

# 1. Overview

`mips32_1x2` is a synthesizable quad-core MIPS32r2-compatible CPU complex targeting FPGA and experimental Linux-capable SoC research. The complex integrates four `mips32_1` scalar in-order pipelines, shared AHB-Lite instruction and data interconnects, a software-managed MMU/TLB subsystem, CP0 system control coprocessors, CP1 floating-point units, and an upstream-facing DDR/peripheral architecture.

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

---

# 2. Current Status

The following table summarizes the implementation maturity of the major architectural subsystems within the current RTL revision.

The current multicore/SMP support level is summarized below.

| Area | Status |
|---|---|
| Scalar pipeline | Functional |
| MMU/TLB | Implemented |
| CP0 | Implemented (partial architectural semantics pending) |
| CP1 | Implemented (single-precision IEEE754 subset) |
| AHB arbitration | Functional |
| Multi-core topology | Functional |
| Boot ROM | Stub only |
| DDR integration | External |
| UART integration | Planned upstream |
| Interrupt controller | Partial |
| Linux boot | Not attempted |
| SMP coherency | Not implemented |
| Complex-level simulation | Not completed |
| Core-level UVM regression | 288/288 pass |

---

# 3. Architectural Goals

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

---

# 4. Top-Level Architecture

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

---

# 5. CPU Core Architecture (`mips32_1`)

Each `mips32_1` core is a scalar 5-stage in-order MIPS32r2-style pipeline.

## 5.1 Pipeline Stages

Each `mips32_1` core uses a classic scalar five-stage in-order pipeline.

```text
IF → ID → EX → MEM → WB
```

### 5.1.1 Pipeline Block Diagram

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

### 5.1.2 Pipeline Control Points

| Pipeline Point | Function | Bring-Up Importance |
|---|---|---|
| IF redirect | Selects reset, branch, exception, and `ERET` target PCs. | Critical for reset-vector fetch and exception recovery. |
| ID hazard detect | Detects load-use, CP0, CP1, and dependency hazards. | Prevents compiler-generated code from observing stale values. |
| EX exception detect | Detects arithmetic, syscall, break, reserved-instruction, and coprocessor exceptions. | Required for architectural exception correctness. |
| MEM fault detect | Detects address, TLB, load/store, and bus faults. | Required for MMU and Linux paging. |
| WB commit | Commits architectural register state. | Must be suppressed on killed/flushed instructions. |

### 5.1.3 Exception Flush Concept

```text
older instructions       faulting instruction       younger instructions
      commit        →        capture EPC        →        flushed
```

The faulting instruction must either complete architecturally or be precisely restartable through `EPC` and `ERET`.

## 5.2 Implemented Features

The table below summarizes the major architectural capabilities currently implemented inside each `mips32_1` processing core.

The CP1 floating-point subsystem currently supports the following architectural features.

| Feature | Status |
|---|---|
| Integer ALU | yes |
| Branch delay slots | yes |
| Forwarding network | yes |
| Load-use hazard detection | partial |
| CP0 interface | yes |
| CP1 interface | yes |
| MMU translation | yes |
| AHB instruction bus | yes |
| AHB data bus | yes |
| Exceptions | partial |
| Interrupts | partial |
| TLB refill support | partial |

---

# 6. MMU Architecture

The MMU implements a software-managed MIPS-style translation architecture.

## 6.1 Design Philosophy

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

## 6.2 Address Segments

The MMU implements a MIPS-style segmented virtual address model. Segment decode determines whether an access is translated through the TLB or directly mapped to physical memory.

The MMU implements the standard MIPS virtual-memory segmentation model shown below.

| Segment | Virtual Address Range | Translation Mode | Cache Mode | Privilege | Description |
|---|---:|---|---|---|---|
| `kuseg` | `0x0000_0000`–`0x7FFF_FFFF` | TLB translated | From TLB entry | User / kernel | User-space virtual address region. Linux user processes normally execute from this range. |
| `kseg0` | `0x8000_0000`–`0x9FFF_FFFF` | Direct mapped | Cached | Kernel only | Kernel direct-map region. Virtual address bits are translated to low physical memory without a TLB lookup. Useful for kernel RAM access once caches exist. |
| `kseg1` | `0xA000_0000`–`0xBFFF_FFFF` | Direct mapped | Uncached | Kernel only | Uncached direct-map region. Recommended for boot ROM, UART, timer, low-level firmware, and early bring-up before cache/MMU confidence. |
| `kseg2` | `0xC000_0000`–`0xDFFF_FFFF` | TLB translated | From TLB entry | Kernel only | Kernel mapped virtual region. Useful for vmalloc-style mappings, device mappings, and high kernel virtual memory. |
| `kseg3` | `0xE000_0000`–`0xFFFF_FFFF` | TLB translated | From TLB entry | Kernel only | Kernel mapped region often reserved for privileged/debug mappings depending on the operating-system port. |

### 6.2.1 Direct-Mapped Translation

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

### 6.2.2 TLB-Translated Regions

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

### 6.2.3 Bring-Up Recommendation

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

## 6.3 TLB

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

### 6.3.1 TLB Entry Model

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

### 6.3.2 Lookup Behavior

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

### 6.3.3 Fault Behavior

| Condition | Fault Type | Expected CP0 Side Effects |
|---|---|---|
| No matching entry | TLB miss | Update `BadVAddr`, capture `EPC`, set appropriate `Cause.ExcCode`, vector to refill/general handler. |
| Matching entry but `V == 0` | TLB invalid | Update `BadVAddr`, capture `EPC`, dispatch invalid-load/store exception. |
| Store with `D == 0` | TLB modified | Update `BadVAddr`, capture `EPC`, dispatch modified exception. |

The MMU should not permanently halt the CPU on these faults. The fault must become a precise architectural exception handled through CP0.

### 6.3.4 CP0 TLB Operations

The CP0/TLB interface should support the following operations:

| Operation | Purpose | Notes |
|---|---|---|
| `TLBP` | Probe TLB for `EntryHi` match. | Updates `Index` with matching entry or miss indication. |
| `TLBR` | Read indexed TLB entry. | Copies selected TLB entry into CP0 `EntryHi`/`EntryLo0`. |
| `TLBWI` | Write indexed TLB entry. | Writes CP0 `EntryHi`/`EntryLo0` into entry selected by `Index`. |
| `TLBWR` | Write random TLB entry. | Writes CP0 state into entry selected by `Random`, respecting `Wired`. |

### 6.3.5 Recommended Early Wired Entries

For early bring-up, reserve several wired entries for deterministic mappings:

| Entry | Mapping | Purpose |
|---:|---|---|
| 0 | Boot ROM | Reset/exception fallback code |
| 1 | UART | Early console output |
| 2 | Timer | Timer interrupt validation |
| 3 | Low RAM | Stack, firmware data, and simple kernel load area |

This avoids random replacement during the earliest and most fragile stage of firmware execution.

### 6.3.6 Linux Bring-Up Notes

A 16-entry TLB is enough to begin Linux experiments, but refill pressure will be high. Early Linux bring-up should use:

```text
minimal initramfs
small kernel configuration
uncached device mappings
few active user processes
wired kernel/device mappings
```

Performance optimization should wait until correctness of TLB refill, exception restart, and interrupt handling is proven.

## 6.4 Current Limitations

- No dual-page EntryLo0/EntryLo1 pairing
- No cache implementation yet
- No hardware refill walker
- TLB exception orchestration incomplete

---

# 7. CP0 — System Control Coprocessor

The CP0 subsystem implements the architectural control state required for privilege management, exceptions, interrupts, and TLB management.

## 7.1 Implemented Registers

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

## 7.2 Architectural Goals

The CP0 implementation targets compatibility with:

```text
MIPS32r2 privileged-resource architecture
```

with particular focus on:

- software-managed TLB refill
- Linux-compatible exception semantics
- SMP-capable CPU numbering
- interrupt masking and dispatch

## 7.3 Major Remaining Work

### Exception Engine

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

### Timer Interrupt

Still required:

```text
Count increment
Compare match
Cause.TI behavior
interrupt assertion
```

---

# 8. CP1 — Floating Point Unit

Each core instantiates a CP1 floating-point coprocessor implementing a single-precision IEEE754-oriented execution model.

## 8.1 Implemented Features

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

## 8.2 Design Notes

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

## 8.3 Current Limitations

The following limitations currently affect floating-point architectural compatibility and Linux-readiness.

| Limitation | Impact |
|---|---|
| No FP exception restart | Linux limitation |
| No lazy FPU switching | SMP limitation |
| Software-managed interlocks | compiler sensitivity |
| Incomplete NaN handling | libm risk |

---

# 9. AHB Architecture

The complex uses AHB-Lite style buses internally. Each core exposes separate instruction and data AHB master interfaces. The quad-core wrapper arbitrates these into shared upstream ports.

## 9.0 AHB Arbitration Topology Diagram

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

## 9.0.1 Transaction Ownership

| Path | Owner | Notes |
|---|---|---|
| Per-core `i_*` | Individual CPU core | Instruction fetch traffic only. |
| Shared `i_*` | Instruction arbiter winner | Exits the complex and is expected to reach DDR or boot memory upstream. |
| Per-core `d_*` | Individual CPU core | Load/store traffic. |
| Decoder `p_*` | Data transaction targeting peripheral window | Used for UART, timer, interrupt controller, mailbox, and spinlock blocks. |
| Decoder `d_*` | Data transaction targeting DDR window | Used for RAM and kernel/userspace memory. |

## 9.1 Instruction Bus

```text
4 instruction masters
 → round-robin arbiter
 → upstream DDR path
```

## 9.2 Data Bus

```text
4 data masters
 → round-robin arbiter
 → ahb_decoder
     ├── boot ROM
     ├── peripherals
     └── DDR
```

## 9.3 Arbitration Policy

Round-robin arbitration with backpressure:

```text
grant held until HREADY
```

No burst optimization is currently implemented.

---

# 10. Memory Map

The current physical memory map exposed by the AHB decoder is shown below.

| Address Range | Purpose |
|---|---|
| 0x1FC0_0000 | Boot ROM |
| 0x8000_0000 | DDR / RAM |
| 0x1000_0000 | Peripherals |

## 10.1 Planned Peripheral Layout

The following peripheral allocations are planned for the low-speed peripheral bus.

| Address | Device |
|---|---|
| 0x1000_0000 | UART |
| 0x1000_1000 | Timer |
| 0x1000_2000 | Mailbox / Spinlock |
| 0x1000_3000 | Interrupt controller |

---

# 11. SMP Status

The architecture is physically multicore but not yet architecturally coherent.

## 11.1 Current SMP Limitations

| Area | Status |
|---|---|
| Shared memory | yes |
| Cache coherency | no |
| LL/SC snooping | no |
| Inter-core interrupts | no |
| Mailboxes | no |
| Spinlock hardware | no |
| Memory ordering model | incomplete |

## 11.2 Recommended Bring-Up Strategy

```text
single-core Linux first
→ secondary-core park loop
→ mailbox/IPI later
→ coherency later
```

---

# 12. Boot Strategy

## Full Bring-Up Flow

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


## 12.1 Phase 1 — ROM Bring-Up

```text
Reset
 → UART output
 → RAM test
 → exception vectors
```

## 12.2 Phase 2 — MMU Validation

```text
TLB refill
TLB invalid
ASID switching
ERET
```

## 12.3 Phase 3 — Minimal Kernel Runtime

```text
interrupts
syscalls
ELF loading
```

## 12.4 Phase 4 — Linux

```text
early printk
paging
initramfs
userspace
```

---

# 13. Known Critical Risks

## Exception Precision

The architecture still requires precise exception sequencing for:

- delay-slot exceptions
- nested exceptions
- TLB refill flow
- interrupt restart
- ERET semantics

This is currently the highest architectural risk.

---

## No Cache Coherency

The multicore design currently shares memory without coherency support.

Software-visible ordering between cores is undefined.

Linux SMP is not currently possible.

---

## No Cache Subsystem

The architecture currently operates effectively uncached.

This is acceptable for:

- FPGA bring-up
- firmware
- Linux early boot

but not for performance.

---

## Boot ROM Stub

Current boot ROM returns:

```systemverilog
32'h0000_0000
```

for all accesses.

A BRAM-backed ROM controller is still required.

---

## CDC Responsibility External

Clock-domain crossing between:

- cpu_clk
- mig_ui_clk
- pcie_user_clk

is handled externally.

No CDC logic exists inside `mips32_1x2`.

---

# 13.1 Exception Pipeline Goals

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

## 13.1.1 CP0 Exception Flow Diagram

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

## 13.1.2 Exception State Updates

| CP0 State | Updated When | Notes |
|---|---|---|
| `EPC` | Any precise exception or interrupt | Must point to the restart PC. For delay-slot exceptions, this is usually the branch instruction address. |
| `Cause.ExcCode` | Any exception | Selects the software handler path. |
| `Cause.BD` | Exception occurs in branch delay slot | Required for correct restart after branch-delay exceptions. |
| `BadVAddr` | Address, TLB, or alignment fault | Must contain the faulting virtual address. |
| `Status.EXL` | Exception entry | Prevents normal interrupt nesting until cleared by `ERET`. |

## Recommended Exception Vectors

The recommended exception vector layout for firmware and Linux bring-up is shown below.

| Vector | Address |
|---|---|
| Reset | 0xBFC0_0000 |
| TLB refill | 0x8000_0000 |
| General exception | 0x8000_0180 |
| Interrupt | 0x8000_0200 |

## Recommended Early Exception Tests

```text
syscall
break
reserved instruction
arithmetic overflow
TLB miss
interrupt nesting
ERET restart
```

---

# 13.2 TLB Refill Flow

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

## 13.2.1 TLB Refill Flow Diagram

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

## 13.2.2 Refill Handler Pseudocode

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

---

# 14. FPGA Bring-Up Recommendations

## Minimal FPGA Bring-Up Platform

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

## Recommended Initial Constraints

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

---

## Recommended FPGA Bring-Up Sequence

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

## Suggested Debug Visibility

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

---

# 15. Verification Priorities

## Highest Priority

```text
TLB refill correctness
EPC correctness
BD bit behavior
ERET sequencing
interrupt masking
```

## Recommended Test Programs

```text
TLB torture tests
exception nesting tests
interrupt restart tests
FP corner-case tests
ELF loader tests
```

---

# 16. Build Flow

Current synthesis flow:

```text
sv2v
 → Verilog 2005 flattening
 → Yosys synthesis
 → JSON/netlist generation
```

## Commands

```bash
cd syn
bash run_synth.sh
```

---

# 17. Long-Term Goals

## Near-Term

```text
single-core Linux boot
```

## Mid-Term

```text
interrupt controller
mailboxes
SMP startup
```

## Long-Term

```text
cache subsystem
coherency
PCIe DMA
full SMP Linux
```

---

# 18. Project Assessment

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

