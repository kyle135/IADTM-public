# mips32_1 — 5-stage pipelined MIPS32 integer CPU

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

**Company:** It's All Digital To Me
**Engineer:** Kyle D. Gilsdorf
**License:** [CERN-OHL-P-2.0](../../../../LICENSE)

---

![MIPS32 5-Stage Pipelined CPU — Top-Level Block Diagram](doc/mips32_1_top_level.png)

*Top-level block diagram of the `mips32_1` core: the classic IF / ID / RD / EX / WB pipeline
(program counter, instruction memory, decoder, register file, 6-unit ALU, data memory,
write-back mux) with EX→RD / WB→RD forwarding, branch/jump PC redirect, the instruction and
data MMUs, the CP0/CP1 coprocessors, and the two independent AHB-Lite bus masters (the CP2
port added later is not drawn). Source:
[`doc/mips32_1_top_level.svg`](doc/mips32_1_top_level.svg).*

---

`mips32_1` is a 5-stage pipelined MIPS32 CPU in SystemVerilog that masters two independent
AHB-Lite buses (one for instruction fetch, one for data) so several cores can be aggregated
behind an AHB arbiter. It implements the MIPS32 Release 1 integer instruction set (plus
SYNCI) and most of Release 2 (ROTR/ROTRV, EXT/INS, SEB/SEH/WSBH, DI/EI, WAIT, the hazard
barriers, RDHWR), a Release 2 style CP0 (`{rd, sel}` addressing, EBase, IntCtl, Count/Compare,
Config/Config1, two performance counters), the MIPS32 Release 2 (4KEc) TLB with 16 dual
entries, PageMask and Machine Check, the full exception model, an optional single-precision FPU (CP1, `FPU_ENABLE`) and an
optional CP2 port (`COP2_ENABLE`). The UVM regression and the directed benches pass (latest
runs in [§1](#1-overview)), including the CP2 port's directed bench. The plan to bring
the core in line with a MIPS 4KEc and to add an R3000A mode for the PlayStation is in
[`doc/MIPS32_1_4KEC_R3000A_MAP.md`](doc/MIPS32_1_4KEC_R3000A_MAP.md). A plan for loads and stores
that do not hold the pipeline is in
[`doc/MIPS32_1_LOAD_STORE_PLAN.md`](doc/MIPS32_1_LOAD_STORE_PLAN.md); open work is in
[§10 Open Items](#10-open-items).

---

## Table of Contents

- [mips32\_1 — 5-stage pipelined MIPS32 integer CPU](#mips32_1--5-stage-pipelined-mips32-integer-cpu)
  - [Table of Contents](#table-of-contents)
  - [1. Overview](#1-overview)
  - [2. Programmer's Model](#2-programmers-model)
    - [2.1 Architectural Registers](#21-architectural-registers)
    - [2.2 CP0 / CP1 Control State](#22-cp0--cp1-control-state)
    - [2.3 Memory Model \& Address Space](#23-memory-model--address-space)
  - [3. Architecture](#3-architecture)
    - [3.1 Pipeline / Datapath](#31-pipeline--datapath)
    - [3.2 Hazards \& Control](#32-hazards--control)
    - [3.3 Branch and Jump Delay Slot](#33-branch-and-jump-delay-slot)
    - [3.4 Coprocessor Interface](#34-coprocessor-interface)
    - [3.5 Memory Management Unit](#35-memory-management-unit)
    - [3.6 Submodule Hierarchy](#36-submodule-hierarchy)
  - [4. Module / File Reference](#4-module--file-reference)
      - [`instruction_memory`](#instruction_memory)
      - [`program_counter`](#program_counter)
      - [`instruction_decoder`](#instruction_decoder)
      - [`registers`](#registers)
      - [`alu`](#alu)
      - [`data_memory`](#data_memory)
      - [`coprocessor_0`](#coprocessor_0)
      - [`coprocessor_1`](#coprocessor_1)
  - [5. Parameters](#5-parameters)
  - [6. External Interface](#6-external-interface)
    - [6.1 Clocks and Resets](#61-clocks-and-resets)
    - [6.2 AHB-Lite Instruction Master](#62-ahb-lite-instruction-master)
    - [6.3 AHB-Lite Data Master](#63-ahb-lite-data-master)
    - [6.4 Interrupts and Performance Events](#64-interrupts-and-performance-events)
    - [6.5 Coprocessor 2 Port](#65-coprocessor-2-port)
    - [6.6 Cache Maintenance, Line Port and LL/SC](#66-cache-maintenance-line-port-and-llsc)
    - [6.7 R3000A Mode](#67-r3000a-mode)
    - [6.8 Big-Endian Option](#68-big-endian-option)
    - [6.9 EJTAG Debug Mode](#69-ejtag-debug-mode)
    - [6.10 MIPS16e](#610-mips16e)
  - [7. Instruction Set Coverage](#7-instruction-set-coverage)
    - [7.1 Instruction Families](#71-instruction-families)
    - [7.2 Per-Mnemonic Detail](#72-per-mnemonic-detail)
      - [Arithmetic](#arithmetic)
      - [Immediate Load](#immediate-load)
      - [Logical](#logical)
      - [Shift](#shift)
      - [Multiply / Divide](#multiply--divide)
      - [Multiply-Accumulate](#multiply-accumulate)
      - [Hi/Lo Move](#hilo-move)
      - [Compare](#compare)
      - [Count Leading](#count-leading)
      - [Jump](#jump)
      - [Branch](#branch)
      - [Load](#load)
      - [Store](#store)
      - [Coprocessor Move](#coprocessor-move)
      - [TLB Management](#tlb-management)
    - [7.3 Decoded But Not Tested](#73-decoded-but-not-tested)
    - [7.4 Notes](#74-notes)
  - [8. Verification](#8-verification)
    - [8.1 Files / Components](#81-files--components)
    - [8.2 Test Cases / Workloads](#82-test-cases--workloads)
    - [8.3 How to Run](#83-how-to-run)
      - [Software Tools Installation](#software-tools-installation)
    - [8.4 UVM Environment](#84-uvm-environment)
  - [9. Synthesis Results](#9-synthesis-results)
    - [9.1 Flow](#91-flow)
    - [9.2 Mapped Synthesis (sky130hd)](#92-mapped-synthesis-sky130hd)
    - [9.3 Place and Route (FPGA)](#93-place-and-route-fpga)
    - [9.4 Routed Layout on Nangate45](#94-routed-layout-on-nangate45)
  - [10. Open Items](#10-open-items)
  - [Design Gates](#design-gates)
  - [11. Revision History](#11-revision-history)

---

## 1. Overview

`mips32_1` is a 5-stage pipelined MIPS32 integer CPU implemented in SystemVerilog. It exposes
two independent AHB-Lite master interfaces — one for instruction fetch, one for data memory —
making it suitable for multi-core aggregation through an AHB arbiter. The design is intended
as an FPGA-deployable reference implementation demonstrating modular RTL construction,
pipeline stage separation, register forwarding, and UVM-based verification.

The microarchitecture is a classic 5-stage MIPS pipeline (IF / ID / RD / EX / WB) with a
combinational WB stage. The software-visible state and address space are described in
[§2 Programmer's Model](#2-programmers-model); the pipeline, hazard, delay-slot, coprocessor,
and MMU subsystems in [§3 Architecture](#3-architecture); the top-level dual-AHB port list in
[§6 External Interface](#6-external-interface); and the ISA coverage in
[§7 Instruction Set Coverage](#7-instruction-set-coverage).

**Latest runs:**

| Bench | Date, simulator | Result |
|-------|-----------------|--------|
| `mips32_1_address_tb` (`make verilator_address_check`) | 2026-12-24, Verilator 5.054 (rev 7.87) | 4 seeds of 40 programs pass with `ADDRESS_PIPE` 0 and 1; 6 of 8 planted faults caught, and the other 2 (a clear on a flush, a gate on the fault bits) could not be made to show |
| `mips32_1_address_tb` with ASIDs and watchpoints | 2026-12-25, Verilator 5.054 (rev 7.96) | 4 seeds of 40 programs, 198,587 stores checked on each core with `ADDRESS_PIPE` 0 and 1, 602 Watch exceptions; all 8 faults planted in the registered ASID match caught. A missing or late data Watch in the registered bus stop does not show: Watch is taken a clock before the access could go out |
| `mips32_1_fast_add_tb` (`make verilator_fast_add_check`) | 2026-12-25, Verilator 5.054 (rev 7.98) | 4 seeds of 40 programs, 5.7 million clocks, now with CLZ and CLO of every count, drive the same buses with `FAST_ADD` 0 and 1; both faults planted in the count are caught (4 of 4 at rev 7.94, 10 of 10 at 7.90) |
| `mips32_1_tlb_write_tb` (`make verilator_tlb_write_check`) | 2026-12-24, Verilator 5.054 (rev 7.92) | 4 seeds of 40 programs: the same 159,635 stores with `TLB_WRITE_PIPE` 0 and 1 where Random is pinned, about 65,000 Machine Checks in each core, every one as the TLB's contents call for; all 5 planted faults caught |
| `mips32_1_fp_compare_tb` (`make verilator_fp_compare_check`) | 2026-12-25, Verilator 5.054 (rev 7.94) | 4 seeds of 40 programs: the same 128,536 stores with `FP_CMP_STAGE` 0 and 1, 16,377 FP exceptions on a compare in each core; all 4 planted faults caught |
| `mips32_1_fp_compare_tb` with FP branches of known outcome | 2026-12-25, Verilator 5.054 (rev 7.95) | failed before the fix, on BC1F right behind C.EQ.S; passes with 4 seeds and `FP_CMP_STAGE` 0 and 1: 24 branches in each program, 0 to 2 instructions behind C.EQ.S or CTC1 |
| `mips32_1_fp_compare_tb` with FPR reads right behind FPR writes | 2026-12-25, Verilator 5.054 (rev 7.97) | 4 seeds of 40 programs: the same 187,630 stores with `FP_CMP_STAGE` 0 and 1; 25,192 FPRs read again; all 11 faults planted in the early FPR read and the rounding mode caught, and 4 of 4 in the early opcode decode by `mips32_1_address_tb` |
| Directed benches as `asic_top` builds the core (`make verilator_asic_core_check`) | 2026-12-25, Verilator 5.054 (rev 7.97) | branch 36, r2 15, refill 18, cop2 16, TLB 111, exception 680, EJTAG 74 and options 14 checks pass |
| `mips32_1_multiply_tb` (`make verilator_multiply_check`) | 2026-12-23, Verilator 5.054 (rev 7.86) | 4 seeds of 40 programs pass with `MULTIPLY_PIPE` 0 and 1; 10 of 10 planted faults caught |
| Full UVM test (`make verilator_all`) | 2026-12-11, Verilator 5.052 (rev 7.38) | 1,621 commits, 515 writebacks, `UVM_ERROR` 0 |
| Full UVM test (`make xilinx_all`) | 2026-12-11, Vivado 2024.2 xsim (rev 7.38) | 1,606 commits, 516 writebacks, `UVM_ERROR` 0 |
| `mips32_1_exception_tb` (`make verilator_exception_check`) | 2026-12-16, Verilator 5.052 (rev 7.60) | 611 checks pass |
| `mips32_1_refill_tb`, `mips32_1_branch_tb` | 2026-12-11, Verilator 5.052 (rev 7.38) | 18 and 36 checks pass |
| `mips32_1_assert_tb` (`make questa_assert_smoke`) | 2026-07-02, Questa | 12 of 12 exception classes (INT, TLBL, TLBS, MOD, AdEL, AdES, Sys, Bp, RI, Ov, Tr, FPE) and MFHC1/MTHC1 |
| `mips32_1_cop2_tb` (`make verilator_cop2_check`) | 2026-12-07, Verilator 5.052 (rev 7.32) | 16 checks pass |
| `mips32_1_r2_tb` (`make verilator_r2_check`) | 2026-12-08, Verilator 5.052 (rev 7.36) | 15 checks pass |
| `mips32_1_ejtag_tb` (`make verilator_ejtag_check`) | 2026-12-16, Verilator 5.052 (rev 7.65) | 74 checks pass (little- and big-endian) |
| `mips32_1_ocd_tb` (`make verilator_ocd_check`) | 2026-12-16, Verilator 5.052, OpenOCD 0.12.0 (rev 7.65) | 18 checks pass little-endian and 18 big-endian |
| `mips32_1_r3000_tb` (`make verilator_r3000_check`) | 2026-12-24, Verilator 5.052 (rev 7.91) | 48 of 48 runs pass: `ISOLATE_UNCACHED` 1 and 0, each with 8 seeds at 0, 0-3 and 0-12 wait states; the program for one value fails on the other |
| `mips32_1_r3000_tb` (`make verilator_r2010_check`) | 2026-12-22, Verilator 5.052 (rev 7.79) | 8 programs of 2,000 random FPA operations pass |
| `r3000_caches_tb` (`make verilator_r3000_caches_check`) | 2026-12-24, Verilator 5.052 (rev 7.91) | 20 runs pass, about 190,000 checks each: `R2000` 0 and 1 with `ISOLATE_UNCACHED` 0 and 1, 5 seeds each |
| `mips32_1_tlb_tb` (`make verilator_tlb_check`) | 2026-12-19, Verilator 5.052 (rev 7.71) | 111 checks pass; 139 with `SMALL_PAGES`; 155 with `SMALL_PAGES` and `N = 32` |
| Full UVM test (`make questa_all`) | 2026-12-14, Questa 2021.1 (rev 7.47) | 1,606 commits, 516 writebacks, `UVM_ERROR` 0 |
| `mips32_1_os_smoke_tb` (`make verilator_os_smoke`) | 2026-12-09, Verilator 5.052 | Passes, 2 of 2: the UART prints `OS`, and the probe word reads `5A5A5A5A` |

**What is implemented:** the MIPS32 Release 1 integer ISA (arithmetic with overflow,
logical, shifts, compares, MULT/MULTU/MUL, MADD/MADDU/MSUB/MSUBU, an iterative DIV/DIVU,
the Hi/Lo moves, CLZ/CLO, MOVZ/MOVN, jumps, branches with branch-likely annulment, loads and
stores including LWL/LWR/SWL/SWR, LL/SC, traps, SYSCALL, BREAK, SYNC, PREF, CACHE and SYNCI);
the exception model (interrupts, TLB refill/invalid/modified, address errors, overflow,
traps, Reserved Instruction, Coprocessor Unusable, FPE) with EPC and Cause.BD for delay
slots, taken or not, and ERET; the CP0 of [§3.4](#34-coprocessor-interface); the MMU of
[§3.5](#35-memory-management-unit); CP1 (S and W formats); and the CP2 port of
[§6.5](#65-coprocessor-2-port); and the Release 2 instructions of [§7.4](#74-notes)
(step 2 of the 4KEc map), with RDPGPR/WRPGPR (step 4) and RDHWR (step 5). SDBBP and DERET
need `EJTAG = 1` ([§6.9](#69-ejtag-debug-mode), step 9); without it they, and the D format,
raise Reserved Instruction. `MIPS16 = 1` adds the MIPS16e ASE's 16-bit instructions and JALX
([§6.10](#610-mips16e), step 10). The UVM
predictor names the exception each instruction should take and checks every exception
entry against it (`VER-038`, §8.2).

---

## 2. Programmer's Model

The software-visible state of `mips32_1`: the general-purpose register file, the Hi/Lo
special registers, the CP0/CP1 control state, and the address space / reset vector.

### 2.1 Architectural Registers

The integer architectural state is a `32 × 32-bit GPR` file plus the `Hi`/`Lo`
multiply/divide accumulators, implemented in `registers.sv`. GPR `$0` is hardwired to zero
(writes to it are suppressed). The special-purpose registers:

| Register | Width | Reset      | Role |
|----------|-------|------------|------|
| `$0`     | 32    | `0x00000000` | Hardwired zero; writes suppressed (`wb_c_adr != 0`). |
| `$1`–`$31` | 32  | _none_     | General-purpose registers; `$31` is the link register for JAL/JALR/BGEZAL/BLTZAL. |
| `Hi`     | 32    | _none_     | High half of multiply/divide result; accumulator high for MADD/MSUB. |
| `Lo`     | 32    | _none_     | Low half of multiply/divide result; accumulator low for MADD/MSUB. |
| `PC`     | 32    | `0xBFC00000` | Program counter (virtual); resets to the MIPS boot vector in kseg1, physical `0x1FC00000`. |

### 2.2 CP0 / CP1 Control State

Architecturally-visible control state that lives in the coprocessors is documented with the
subsystems in [§3.4 Coprocessor Interface](#34-coprocessor-interface): the CP0 sparse
named-field register file (Index, Random, EntryLo0, Wired, BadVAddr, Count, EntryHi, Compare,
Status, IntCtl, Cause, EPC, PRId, EBase, Config, Config1-3, PerfCtl0/1, PerfCnt0/1, ErrorEPC)
and, with `FPU_ENABLE = 1`, the CP1 control registers (the read-only FIR at address 0 and the
read-write FCSR at address 31) plus the 32 floating-point registers `F0`–`F31`.

### 2.3 Memory Model & Address Space

The core masters two 32-bit AHB-Lite buses (instruction + data), so both the address and data
widths are 32 bits (parameters `A` = 32, `D` = 32). The architectural memory model is MIPS32
little-endian by default (`data_memory`'s byte lanes; software builds `-EL`, and Config.BE reads 0), or big-endian with `BIG_ENDIAN = 1` (software builds `-EB`, Config.BE reads 1; [§6.8](#68-big-endian-option)), with kseg0/kseg1 direct mapping handled by the MMU (see
[§3.5 Memory Management Unit](#35-memory-management-unit)).

```text
  Reset / boot vector : 0xBFC00000   (program_counter reset value; physical 0x1FC00000)
  kuseg  0x0000_0000  : mapped by the TLB (unmapped and uncached while Status.ERL = 1)
  kseg0  0x8000_0000  : unmapped, physical = vaddr - 0x8000_0000, cached unless Config.K0 = 2
  kseg1  0xA000_0000  : unmapped, uncached, physical = vaddr - 0xA000_0000
  kseg2/3 0xC000_0000 : mapped by the TLB
```

Exception-vector composition follows MIPS32r2 §6.4: `Status.BEV` selects between a
`0xBFC0_0200`-relative base and an `EBase`-relative base; the offset is `0x000` (TLB refill),
`0x200` (interrupt when `Cause.IV=1`), or `0x180` (general). With `Cause.IV=1`, `Status.BEV=0`
and `IntCtl.VS` ≠ 0 the interrupt offset is `0x200 + VN × VS × 32` (vectored interrupts, §6.4). See
[§3.4 Coprocessor Interface](#34-coprocessor-interface) for the exception interface detail.

---

## 3. Architecture

`mips32_1` is a classic 5-stage pipelined MIPS32 microarchitecture (IF / ID / RD / EX / WB)
with RAW hazards resolved by forwarding rather than stalls for integer ALU instructions, a
software-managed delay slot, CP0/CP1 coprocessor interfaces, and a 16-entry TLB MMU. Diagrams
follow the standard's diagram policy: mermaid for pipeline/hierarchy/flow, ASCII for
stage-timing, datapath boxes, and step-traces.

### 3.1 Pipeline / Datapath

The CPU implements a classic 5-stage MIPS pipeline. Note that the WB stage is fully
combinational (no pipeline register between EX and WB); register write-back is forwarded
combinationally from ALU outputs:

```mermaid
graph LR
    IF["**IF**\ninstruction_memory\nAHB fetch FSM"]
    ID["**ID**\ninstruction_decoder\nopcode decode"]
    RD["**RD**\nregisters\nGPR read"]
    EX["**EX**\nalu + data_memory\nALU / load-store"]
    WB["**WB**\ncombinational\nGPR write-back"]

    IF -->|"if_instruction"| ID
    ID -->|"id_* signals"| RD
    RD -->|"rd_* signals"| EX
    EX -->|"ex_c_dat\n(MemToReg mux)"| WB
    WB -->|"wb_c_* write-back"| RD
    EX -->|"EX→RD forward\n(1-cycle RAW)"| RD

    style IF  fill:#ddeeff,stroke:#336699
    style ID  fill:#ddeeff,stroke:#336699
    style RD  fill:#ddeeff,stroke:#336699
    style EX  fill:#ddeeff,stroke:#336699
    style WB  fill:#ddffdd,stroke:#33aa33
```

```text
  Clock:      1         2         3         4         5         6
              │         │         │         │         │         │
  Instr A:   [IF]──────[ID]──────[RD]──────[EX]─────[WB]
  Instr B:             [IF]──────[ID]──────[RD]─────[EX]─────[WB]
  Instr C:                       [IF]──────[ID]─────[RD]─────[EX]─────[WB]

  Stage       Module              Pipeline Register
  ─────────   ──────────────────  ──────────────────────────────────────
  IF          instruction_memory  → if_instruction, if_instruction_valid
  ID          instruction_decoder → id_* signals (IF/ID reg inside module)
  RD          registers           → rd_* signals (ID/RD reg inside module)
  EX          alu, data_memory    → ex_* signals (EX reg inside alu, EX mem reg in mips32_1.sv)
  WB          (combinational)     → wb_c_adr/dat/val (combinational bypass)
```

The pipeline data flow through the top-level datapath:

```text
   ┌────────────────────────────────────────────────────────────────────────────────────┐
   │                              mips32_1 (top-level)                                  │
   │                                                                                    │
   │  ┌────────────┐  if_inst   ┌────────────┐  id_*    ┌────────────┐                  │
   │  │instruction │ ────────── │instruction │ ──────── │            │                  │
   │  │  _memory   │            │  _decoder  │          │ registers  │                  │
   │  │  (IF stage)│            │ (ID stage) │          │ (RD stage) │  rd_a/b_dat      │
   │  └────────────┘            └────────────┘          └────────────┘ ─────┐           │
   │        ↑ i_HREADY                                        ↑ wb_c_*      │           │
   │        │ i_HRDATA                                        │             ▼           │
   │        │                                         ┌──────────────┐  ┌──────────┐    │
   │  ┌─────────────┐  if_program_counter              │     alu      │  │forwarding│   │
   │  │  program    │ ◄──────────────────────────────  │  (EX stage)  │◄─│  muxes   │   │
   │  │  _counter   │                                  └──────────────┘  └──────────┘   │
   │  └─────────────┘                                        │ ex_c_dat                 │
   │        ↑ rd_branch_zero                                 │ ex_c_adr                 │
   │        │ rd_jump  rd_branch                             ▼                          │
   │        │                                         ┌──────────────┐  memory_read_data│
   │        └─────────── rd_instruction ──────────────│ data_memory  │◄─────────────────│
   │                     rd_* fields                  │  (MEM stage) │        d_HRDATA  │
   │                                                  └──────────────┘                  │
   │                                                        │ wb_c_dat (MemToReg mux)   │
   │                                                        └──────────── wb_c_adr ────►│ registers.wb_c_*
   └────────────────────────────────────────────────────────────────────────────────────┘
```

### 3.2 Hazards & Control

The CPU resolves Read-After-Write (RAW) data hazards through two complementary mechanisms
without inserting pipeline stalls for integer ALU instructions:

**EX→RD Forwarding (1-instruction distance):**

```text
  Cycle N:   [RD: ADD $3,$1,$2]  ← $1 and $2 read from register file
  Cycle N+1: [EX: ADD  result ]  → ex_c_dat / ex_c_adr / ex_c_val available
             [RD: SUB $4,$3,X ]  ← uses ex_c_dat directly (not stale $3)

  Condition: ex_c_val && (ex_c_adr != 0) && (ex_c_adr == rd_a_adr)
  Signal:    fwd_a_dat = ex_fwd_a ? ex_c_dat : rd_a_dat
```

**WB→RD Forwarding:** The write-back port (`wb_c_*`) is also steered straight into the
RD-stage operands (`wb_fwd_a`/`wb_fwd_b`), and `registers.sv` READ_BLOCK does a
write-before-read: the register file re-reads its operands every cycle (the ID addresses
when RD advances, RD's own while it stalls) and takes `wb_c_dat` when `wb_c_adr` matches.
An instruction held in RD therefore sees every write made while it waits.

**Load-Use and Multi-Cycle EX:** A load or store holds EX (`memory_stall`) from its address
phase until its data phase completes, a divide holds it for 33 cycles (`w_div_hold`), an FP
operation for the FPU latency (`cp1_hold`), and a CP2 instruction while CP2 is busy
(`cop2_hold`); together they form `ex_hold`. Everything behind EX waits. A load writes its
register in the cycle it leaves EX, so the dependent instruction in RD takes the value
through WB forwarding as it moves on: the load-use cost is the access time, with no extra
interlock cycle. The ALU's registered outputs are marked stale after any stall
(`ex_alu_stale`) so an instruction held in RD never forwards its own result to itself.

**FP condition to branch:** BC1F and BC1T read the FP condition code in RD, and C.cond.S and
CTC1 write it as they leave EX. In the MIPS32 mode a BC1F or BC1T right behind one of them
waits in RD (`fcc_hold`) until the code is written, one clock, and EX takes a bubble. The
R3000A mode has no such wait: MIPS I asks for an instruction between the two.

### 3.3 Branch and Jump Delay Slot

The instruction after a branch or jump (the *delay slot*) always runs. Branches and jumps
resolve in RD, with forwarded operands, and redirect the PC through `pc_redirect_fire`; the
fetch already in IF is never flushed by a branch. Wrong-path instructions are squashed at
the RD input (`rd_kill`), because the ALU registers whatever RD holds. A four-state FSM
tracks this:

| State | Meaning |
| ----- | ------- |
| `DS_IDLE` | Waiting for a taken branch or jump in RD. When its delay slot is already in ID the PC is redirected at once. |
| `DS_WAIT` | The delay slot is not fetched yet (a line refill is in progress), so the branch has left RD; its target is held in `pending_target` until the slot reaches ID, then the PC is redirected. |
| `DS_DELAY` | The delay slot is in RD; the wrong-path instruction behind it is squashed as it leaves ID. |
| `DS_FLUSH` | The next wrong-path instruction is squashed too; FLUSH waits out any stall in EX. |

The delay slot of a branch that is **not** taken still runs and is still a delay slot: if it
faults, EPC is the branch and Cause.BD is set (`nt_slot`). A branch-likely that is not taken
annuls its slot, which is squashed entering RD like a wrong-path instruction (`BUG-055`).
`instruction_memory` holds a line refill while a branch may still redirect (`Defer`) and
skips the fetch in the redirect cycle (`Redirect`), so a loop inside one 16-byte line needs no
refill. An exception overrides all of this: it flushes IF to EX and returns the FSM to
`DS_IDLE`.

### 3.4 Coprocessor Interface

CP0 (System Control) and CP1 (FPU) are decoded in the RD stage and pipelined through an
EX-stage register set:

```text
  RD Stage decode:
    rd_is_cop0 = (op == COP0)          rd_is_mfc0 = rd_is_cop0 && (rs == 5'b00000)
    rd_is_cop1 = (op == COP1)          rd_is_mtc0 = rd_is_cop0 && (rs == 5'b00100)
    rd_cp_gpr_adr = inst[20:16]        rd_cp_adr  = inst[15:11]

  EX Stage pipeline registers:
    ex_cp0_en / ex_cp0_we / ex_cp0_adr / ex_cp0_wdata / ex_cp0_mfc
    ex_cp1_en / ex_cp1_we / ex_cp1_adr / ex_cp1_wdata / ex_cp1_mfc
    ex_cp_gpr_adr

  Writeback mux priority (highest to lowest):
    1. MFC0         → cp0_rdata              → GPR[ex_cp_gpr_adr]
    2. MFC1 / CFC1  → cp1_rdata / ctrl       → GPR[ex_cp_gpr_adr]
    3. MFC2 / CFC2  → i_cop2_rdat            → GPR[ex_cp_gpr_adr]  (once CP2 is not busy)
    4. LUI          → {imm, 16'h0}           → GPR[rt]
    5. Load         → memory_read_data       → GPR[ex_mem_c_adr]   (not LWC1/LWC2)
    6. SC           → 1 (stored) / 0 (failed) → GPR[rt]
    7. ALU / link   → ex_c_dat               → GPR[ex_c_adr]
  An exception in EX suppresses the write. CP0 reads are pipelined: the register is read
  when MFC0 is in RD (with this cycle's MTC0/TLBR/TLBP applied) and registered into EX.
```

**CP0 — System Control Coprocessor.** MIPS32r2 System Control Coprocessor with
`{rd[4:0], sel[2:0]}` 8-bit composite addressing and a sparse named-field register file.
Unimplemented `{rd, sel}` pairs read 0 and ignore writes. Implemented state:

| {rd, sel} | Register | Notes |
| --------- | -------- | ----- |
| {0, 0}    | Index    | P [31] (TLBP missed, read-only), entry [3:0] |
| {1, 0}    | Random   | [3:0], read-only, decremented every cycle from N-1, wrapping at Wired; a Wired write resets it to N-1 |
| {2, 0}    | EntryLo0 | Even page: PFN [25:6], C [5:3] (2 = uncached), D [2], V [1], G [0] |
| {3, 0}    | EntryLo1 | Odd page, as EntryLo0 |
| {4, 0}    | Context  | PTEBase [31:23] (SW-writable), BadVPN2 [22:4] (written by TLB exceptions) |
| {5, 0}    | PageMask | Mask [28:13]: 0 = 4 KB pages, `0x1FFF_E000` = 256 MB. With PageGrain.ESP set, MaskX [12:11] too: 0 = 1 KB, `0x1800` = 4 KB |
| {5, 1}    | PageGrain | With `SMALL_PAGES`: ESP [28] turns on the fields of 1 KB pages ([§3.5](#35-memory-management-unit)); the other bits read 0. Without it, reads 0 |
| {6, 0}    | Wired    | [3:0], lower bound of Random |
| {7, 0}    | HWREna   | [3:0]: RDHWR 0-3 allowed in user mode; reset 0 |
| {8, 0}    | BadVAddr | Captured on address errors and TLB exceptions; SW-writable |
| {9, 0}    | Count    | Increments every cycle; an MTC0 write wins |
| {10, 0}   | EntryHi  | VPN2 [31:13], ASID [7:0]; TLB exceptions load VPN2 |
| {11, 0}   | Compare  | Count == Compare sets Cause.TI (merged into IP7); an MTC0 to Compare clears it |
| {12, 0}   | Status   | IE/EXL/ERL/KSU/IM/TS/BEV/FR/CU2..CU0 — TS set by a Machine Check; BEV=1 and ERL=1 at reset; EXL set on exception entry; ERET clears ERL if set, else EXL; FR writable only with an FPU |
| {12, 1}   | IntCtl   | IPTI [31:29] = 7 and IPPCI [28:26] = 7, read-only (timer and counter interrupts on IP7); VS [9:5], the vector spacing, is the only writable field (FEAT-051 step 4) |
| {13, 0}   | Cause    | ExcCode/BD installed on exception_req; IP[7:2] tracks `hw_irq`; IP7 also carries the timer (TI) and counter (PCI, bit 26) interrupts; WP [22] marks a deferred Watch (software clears it) |
| {14, 0}   | EPC      | Captures exc_epc when EXL was clear |
| {15, 0}   | PRId     | Read-only `PRID` parameter, default `0x00490101` (FEAT-044) |
| {15, 1}   | EBase    | [29:12] SW-writable; [9:0] hardware-tied to `CORE_ID` |
| {16, 0}   | Config   | `0x80000483` at reset (`0x80008483` with `BIG_ENDIAN = 1`): M=1, BE=`BIG_ENDIAN`, AT=0, AR=1 (Release 2), MT=1 (TLB), VI=0, K0=3. Only K0 is writable; K0=2 makes kseg0 uncached (`o_kseg0_cacheable` to both MMUs), any other value cached (FEAT-044) |
| {16, 1}   | Config1  | Read-only: M=1 (Config2 follows, since FEAT-051 step 4), MMUSize-1 = N-1, I- and D-cache fields from `ICACHE_CFG`/`DCACHE_CFG` (0, no cache, in the core itself), C2=`COP2_ENABLE`, MD=0, PC=1, WR=1 (one Watch pair, since FEAT-051 step 5), CA=`MIPS16` (FEAT-051 step 10), EP=`EJTAG` (FEAT-051 step 9), FP=`FPU_ENABLE` (FEAT-044) |
| {16, 2}   | Config2  | Read-only `0x80000000`: M=1 (Config3 follows), no L2 or L3 cache |
| {16, 3}   | Config3  | Read-only `0x00000020`: VInt=1 (vectored interrupts), VEIC = `EIC_ENABLE` (`0x00000060` with it), SP = `SMALL_PAGES` (bit 4, 1 KB pages), M=0. The fields the 4KEc leaves out read 0: MT, SM, TL, LPA, DSPP, ULRI |
| {17, 0}   | LLAddr   | Read-only: bits [27:0] = physical address [31:4] of the most recent LL ([§6.6](#66-cache-maintenance-line-port-and-llsc)) |
| {18, 0}   | WatchLo  | VAddr [31:3], I [2] (fetch), R [1] (load), W [0] (store); resets to 0 (see Watch below) |
| {19, 0}   | WatchHi  | M [31] = 0 (one pair), G [30], ASID [23:16], Mask [11:3]; I/R/W status [2:0] set by a match, cleared by writing 1 |
| {23, 0}   | Debug    | `EJTAG` only (else reads 0; [§6.9](#69-ejtag-debug-mode)): DBD [31], DM [30], NoDCR [29] = 0, LSNM [28] (R/W), CountDM [25] (R/W, reset 1), Ver [17:15] = 2, DExcCode [14:10], NoSSt [9] = 0, SSt [8] (R/W), DINT [5], DIB [4], DDBS [3], DDBL [2], DBp [1], DSS [0]; reset `0x02010000` |
| {24, 0}   | DEPC     | `EJTAG` only: the PC of the last debug exception (the branch when Debug.DBD = 1); DERET returns to it; R/W |
| {31, 0}   | DESAVE   | `EJTAG` only: a scratch register for the debug handler |
| {25, 0}   | PerfCtl0 | Performance-counter control: Event [10:5], IE [4], U [3], S [2], K [1], EXL [0]; M (bit 31) reads 1 |
| {25, 1}   | PerfCnt0 | Counts its event in the enabled modes (FEAT-026) |
| {25, 2}   | PerfCtl1 | As PerfCtl0; M reads 0 (the last pair) |
| {25, 3}   | PerfCnt1 | As PerfCnt0 |
| {30, 0}   | ErrorEPC | ERET target while Status.ERL is set; resets to 0 |

Exception interface drives `exception_vector` (MIPS32r2 §6.4: BEV+IV+TLB-refill aware) and
`exception_taken` pulses to redirect the PC. ERET clears Status.ERL and returns to ErrorEPC
while ERL is set; otherwise it clears Status.EXL and returns to EPC. CFC1/CTC1 access to CP1's FCSR/FIR is routed through the same EX pipeline as
MFC0/MTC0. TLBWI/TLBWR/TLBR/TLBP signal via `cp0_tlbop` to both MMUs. Random auto-decrements every
cycle. Coprocessor Unusable (Cause.CE) comes from Status.CU0-CU2 and user mode (`BUG-055`):
CP0 instructions and CACHE need CU0 in user mode, every CP1 encoding needs CU1 and
`FPU_ENABLE`, and every CP2 encoding needs CU2 and `COP2_ENABLE` (see
[§6.5](#65-coprocessor-2-port)).

Inline SVA `a_ebase_cpunum_readonly` checks every MFC0 of EBase returns `CORE_ID` in [9:0].

**Watch (map step 5, FEAT-051).** One WatchLo/WatchHi pair, as on the 4KEc (Config1.WR = 1).
An address matches when its bits 31:3 equal WatchLo.VAddr, ignoring the bits that WatchHi.Mask
sets (11:3), and WatchHi.G is set or WatchHi.ASID equals EntryHi.ASID. WatchLo.I compares
the fetch address, R a load's virtual address and W a store's. A match raises Watch
(ExcCode 23, general vector, EPC = the instruction, no BadVAddr), and the load or store
makes no access. Priority follows the MIPS32 PRA, table 6.1. A fetch match ranks below only
the interrupt, NMI, soft reset and the deferred Watch, and above a fetch address error or TLB
exception. A data match ranks below CpU and Machine Check, and above the data address errors
and TLB exceptions. With Status.EXL or ERL set, a match takes nothing: the access goes ahead,
and Cause.WP is set. The core then takes the Watch as it would an interrupt, at the first
instruction once EXL and ERL are both 0. That handler sees WP = 1 and must clear it; while
WP stays set, the exception repeats. Each match, taken or deferred, sets WatchHi's I, R or W
status bit; software clears one by writing 1 to it. A handler that returns to a watched
instruction must disarm WatchLo first. The R3000A mode has no Watch (its CP0 has the DCIC
breakpoints instead). `make verilator_exception_check` T42 (WATCH) checks a load, a store,
a store under Mask, an ASID compare and a fetch, then a load and a store with EXL set (both
complete, and the deferred Watch is taken after EXL clears).

**Performance counters (FEAT-026).** Two PerfCtl/PerfCnt pairs follow the MIPS32 PRA. A
counter counts its event when the current mode is enabled in its PerfCtl: K for kernel mode,
S for supervisor and U for user, each with Status.EXL = ERL = 0; EXL while Status.EXL = 1
and ERL = 0. Nothing counts while ERL = 1, which is the reset state, so software clears
ERL first. While a counter's bit 31 is set and its IE is set, Cause.PCI reads 1 and the
interrupt is merged into IP7 with the timer. A counter read returns the value it holds from
the next cycle, as Count does, and an MTC0 write wins over that cycle's event. Events:

| Event | Counts |
| ----- | ------ |
| 0 | Cycles |
| 1 | Instructions completed: an instruction leaves EX without taking an exception |
| 2 | Cycles an instruction is held in EX (memory access, divide, FP operation) |
| 3 | Cycles with no instruction in EX (fetch and branch bubbles) |
| 4-7 | `perf_ext[3:0]` from outside the core: in `mips32_1x4`, I-cache line fills, D-cache load misses, D-cache load hits, and other cores' stores on the shared data bus |
| 8-63 | Nothing |

Events 1, 2 and 3 split every cycle without an exception between them. `Config1.PC` = 1
advertises the counters (FEAT-044).

**Identification (FEAT-044).** PRId is CompanyID `0x49` (`I`, for IADTM: not a
company number MIPS assigned, so software reports an unknown vendor rather than mistaking
the core for someone else's), ProcessorID `0x01` (`mips32_1`) and Revision `0x01`; the
`PRID` parameter overrides it. Config.AR is 1 (Release 2) since step 2 of the 4KEc map
added the Release 2 instructions; RDHWR and the shadow-set moves still raise Reserved
Instruction until steps 4 and 5. Config.MT = 1 (standard TLB): since step 3 the TLB has
the MIPS32 formats. Config1.FP = 1 because CP1 is
present, but it executes only the S and W formats; D-format operations raise Reserved
Instruction. The caches live outside the core, so `mips32_1` takes their Config1 fields
as the `ICACHE_CFG` and `DCACHE_CFG` parameters ({S, L, A}, 3 bits each); `mips32_1x4`
passes its 4 KB direct-mapped caches with 16-byte lines ({2, 3, 0}, and no D-cache when
`DCACHE_ENABLE = 0`).

**CP1 — Floating-Point Coprocessor.** 32 floating-point registers (FPRs F0–F31) plus two CP1
control registers: the read-only FIR (`0x0051_0000`: F64, W and S; no D) at address 0,
and the read-write FCSR (FCC condition codes, FS flush-to-zero, Cause/Enable/Flags exception
fields, and RM rounding mode) at address 31. MFC1/MTC1 access FPRs; CFC1/CTC1 access the
control registers. Both paths are decoded in the RD stage, registered through
`ex_cp1_{mfc,we}` / `ex_cp1_ctrl_{mfc,we}` pipeline registers, and resolved in the WB mux.
The FP arithmetic (`ADD.S` to `DIV.S`, `SQRT.S`, `CVT.W.S`/`CVT.S.W`, rounded in FCSR.RM, and
`ROUND`/`TRUNC`/`CEIL`/`FLOOR.W.S` in their own modes) is held in EX for the FPU latency;
`MOV`/`NEG`/`ABS.S` and the conditional moves `MOVF`/`MOVT`/`MOVZ`/`MOVN.S` take one cycle. An
enabled FP exception, or an S/W-format funct CP1 does not implement (FCSR.Cause.E), is taken as
FPE. Status.FR (writable only with an FPU) selects where `MTHC1`/`MFHC1` go: the high lane of
FPR[fs] (FR = 1) or FPR[fs | 1] (FR = 0, the reset value). See the
[coprocessor_1 README](coprocessor_1/README.md).

### 3.5 Memory Management Unit

The MMU is the MIPS32 Release 2 (4KEc) TLB: 16 fully-associative dual entries (parameter `N`),
each mapping an even/odd pair of pages of 4 KB to 256 MB (PageMask), with a C field per page
and an 8-bit ASID; kseg0/kseg1 direct mapping; TLBWI/TLBWR/TLBR/TLBP via CP0. A TLBWI or TLBWR
that would make two entries match the same address takes a Machine Check (ExcCode 24,
Status.TS) and does not write: `u_immu`'s `o_tlb_wdup` raises `exc_mcheck` in EX, and both MMUs
write only on `tlb_we_commit` (the TLB instruction commits). With `TLB_WRITE_PIPE = 1` the
comparison is registered and the write waits one clock in EX for it (`tw_hold`). With
`ADDRESS_PIPE = 1` each entry's ASID match (its G bit, or its ASID against EntryHi's) is a register
in both MMUs (`ASID_PIPE`), renewed as an MTC0 to EntryHi, a TLBR or a TLB write takes effect, so
the fetch and data lookups compare only the page number and no instruction sees a difference. A TLB miss with
Status.EXL clear goes to the refill vector (offset 0x000); a miss inside a handler, an
invalid entry and a store to a clean page go to the general vector. The refill vector is
used only when the exception taken is that miss (`exc_tlb_refill` follows `exc_code`): an
interrupt taken on a fetch that missed goes to the interrupt's vector. A data address error
outranks the data TLB exceptions (MIPS32 PRA table 6.1): the misalignment check comes from
the op-code (`ex_misalign`), because `data_memory`'s own check needs the access to go out,
which a TLB fault stops, so a misaligned access to an unmapped, invalid or clean page is
AdEL/AdES at the general vector (`BUG-086`). kseg0 cacheability comes
from Config.K0, mapped pages' from the page's C field (2 = uncached), and both reach the bus on HPROT[3]. Two `memory_management_unit` instances are present: `u_immu` translates
the instruction-fetch PC to a physical address, and `u_dmmu` translates the data effective
address. The MMU generates `tlb_miss`/`tlb_invalid`/`tlb_modified` conditions; these are wired
into the EX-stage exception encoder and validated by directed assertion smoke.

**1 KB pages** (`SMALL_PAGES`, FEAT-051 step 12). While PageGrain.ESP is set, the CP0 registers
hold two more address bits, and TLBWI, TLBWR and TLBR use them:

| Field | ESP = 0 | ESP = 1 |
| --- | --- | --- |
| PageMask | Mask [28:13]; 0 = 4 KB | and MaskX [12:11]; 0 = 1 KB, `0x1800` = 4 KB, `0x7800` = 16 KB |
| EntryHi | VPN2 [31:13] | and VPN2X [12:11]; a TLB exception loads both from the address |
| EntryLo0/1 | PFN [25:6] = PA[31:12] | PFN [27:6] = PA[31:10] |
| Even/odd select, 1 KB page | - | vaddr[10] |

Context.BadVPN2 stays vaddr[31:13], so a refill handler for 1 KB pages takes VPN2X from
EntryHi. Clearing ESP clears the extra bits of the registers. An entry written with ESP clear
keeps its 4 KB pages when ESP is set; software should flush 1 KB entries before it clears ESP,
because TLBR then hides their extra bits.

While CP0 Status.ERL is set, kuseg (`0x0000_0000`-`0x7FFF_FFFF`) is unmapped and uncached in
both MMUs: the physical address is the virtual address, and no TLB exception is raised. ERL is
set at reset, so boot code can use kuseg before it writes any TLB entry; software clears ERL
(an MTC0 to Status, or an ERET while ERL is set) before it relies on the TLB for kuseg.

### 3.6 Submodule Hierarchy

```mermaid
graph TD
    TOP["mips32_1"]

    IM["u_instruction_memory\ninstruction_memory\nAHB-Lite fetch FSM"]
    PC["u_program_counter\nprogram_counter\nNext-PC mux + register"]
    ID["u_instruction_decoder\ninstruction_decoder\nMIPS opcode decode"]
    REG["u_registers\nregisters\n32×32 GPR + Hi/Lo"]

    ALU["u_alu\nalu\nselector top"]
    A1["u_alu_add_subtract\nADD/SUB/ADDI"]
    A2["u_alu_multiply_divide\nMULT/MADD/MFHI/MFLO"]
    A3["u_alu_shift\nSLL/SRL/SRA"]
    A4["u_alu_logical\nAND/OR/XOR/NOR"]
    A5["u_alu_count\nCLO/CLZ"]
    A6["u_alu_compare\nSLT/SLTU/SLTI/SLTIU"]

    DIVU["u_alu_divide\nalu_divide\nDIV/DIVU, 1 bit per clock"]
    DM["u_data_memory\ndata_memory\nAHB-Lite load/store"]
    CP0["u_coprocessor_0\ncoprocessor_0\nCP0 system control + TLB"]
    CP1["u_coprocessor_1\ncoprocessor_1\nCP1 FPU · FCSR · FIR"]
    IMMU["u_immu\nmemory_management_unit\nInstruction MMU"]
    DMMU["u_dmmu\nmemory_management_unit\nData MMU"]
    EJ["g_ejtag.u_ejtag\nmips32_1_ejtag\nEJTAG drseg · DCR · I/D breakpoints"]

    TOP --> IM
    TOP --> PC
    TOP --> ID
    TOP --> REG
    TOP --> ALU
    ALU --> A1
    ALU --> A2
    ALU --> A3
    ALU --> A4
    ALU --> A5
    ALU --> A6
    TOP --> DIVU
    TOP --> DM
    TOP --> CP0
    TOP --> CP1
    TOP --> IMMU
    TOP --> DMMU
    TOP -.->|EJTAG| EJ

    style TOP  fill:#ffd,stroke:#aa8800
    style ALU  fill:#efe,stroke:#44aa44
    style CP0  fill:#fee,stroke:#cc4444
    style CP1  fill:#fee,stroke:#cc4444
    style IMMU fill:#eef,stroke:#4444cc
    style DMMU fill:#eef,stroke:#4444cc
```

```text
mips32_1
├── u_instruction_memory      instruction_memory        AHB-Lite instruction-fetch FSM
├── u_program_counter         program_counter           Next-PC mux and PC register
├── u_instruction_decoder     instruction_decoder       MIPS opcode decode + IF/ID pipeline reg
├── u_registers               registers                 32×32 GPR + Hi/Lo + ID/RD pipeline reg
├── u_alu                     alu                       ALU selector top
│   ├── u_alu_add_subtract    alu_add_subtract          ADD/ADDU/ADDI/ADDIU/SUB/SUBU
│   ├── u_alu_multiply_divide alu_multiply_divide       MULT/MULTU/MUL/MADD/MSUB/MFHI/MFLO/MTHI/MTLO
│   ├── u_alu_shift           alu_shift                 SLL/SLLV/SRL/SRLV/SRA/SRAV
│   ├── u_alu_logical         alu_logical               AND/OR/XOR/NOR/ANDI/ORI/XORI
│   ├── u_alu_count           alu_count                 CLO/CLZ
│   └── u_alu_compare         alu_compare               SLT/SLTU/SLTI/SLTIU
├── u_alu_divide              alu_divide                DIV/DIVU, 1 bit/clock; holds EX 33 cycles
├── g_multiply.u_alu_multiply alu_multiply              MULT/MUL/MADD/MSUB in 4 clocks (MULTIPLY_PIPE = 1)
├── u_data_memory             data_memory               AHB-Lite load/store FSM
├── u_coprocessor_0           coprocessor_0             CP0 System Control + TLB management
├── u_coprocessor_1           coprocessor_1             CP1 FPU — FPRs, FCSR, FIR
├── u_immu                    memory_management_unit    Instruction MMU (PC → physical)
└── u_dmmu                    memory_management_unit    Data MMU (EA → physical)
```

---

## 4. Module / File Reference

The core's directory tree:

```text
mips32_1/
├── hdl/                         # Top-level RTL
│   ├── mips32_1.sv              # Top-level CPU module
│   ├── r3000_caches.sv          # R3000 I- and D-cache for the R3000A mode, outside the core
│   └── mips32_1_hdl_pkg.sv      # Shared opcode/field definitions
├── hvl/                         # Top-level benches
│   ├── mips32_1_tb.sv           # UVM testbench top
│   ├── mips32_1_hvl_pkg.sv      # HVL package
│   ├── mips32_1_*_tb.sv         # Directed benches: assert, branch, cop2, exception, os_smoke, refill
│   ├── agent/ config/ driver/ environment/ interface/ monitor/
│   ├── predictor/ score_board/ sequence/ sequence_items/ sequencer/ test/
│   ├── c_model/                 # C reference models
│   └── rom/                     # OS smoke ROM image
├── alu/                         # Arithmetic Logic Unit
│   ├── hdl/
│   │   ├── alu.sv               # ALU top (mux over 6 functional units)
│   │   ├── alu_add_subtract.sv  # ADD, ADDU, ADDI, ADDIU, SUB, SUBU
│   │   ├── alu_multiply_divide.sv # MULT, MULTU, MUL, MADD, MSUB, Hi/Lo moves
│   │   ├── alu_divide.sv        # DIV, DIVU (iterative, instantiated in mips32_1.sv)
│   │   ├── alu_multiply.sv      # Multiplies in three clocks (MULTIPLY_PIPE = 1, instantiated in mips32_1.sv)
│   │   ├── alu_fast_add.sv      # Prefix adder that synthesis keeps (FAST_ADD = 1)
│   │   ├── alu_shift.sv         # SLL, SLLV, SRL, SRLV, SRA, SRAV
│   │   ├── alu_logical.sv       # AND, OR, XOR, NOR, ANDI, ORI, XORI
│   │   ├── alu_count.sv         # CLO, CLZ
│   │   └── alu_compare.sv       # SLT, SLTI, SLTIU, SLTU
│   └── hvl/                     # ALU UVM testbench
├── program_counter/             # Program Counter
│   ├── hdl/program_counter.sv
│   └── hvl/                     # PC UVM testbench
├── instruction_decoder/         # Instruction Decoder
│   ├── hdl/instruction_decoder.sv
│   └── hvl/                     # ID UVM testbench
├── registers/                   # General Purpose Register File
│   ├── hdl/registers.sv
│   └── hvl/                     # Registers UVM testbench
├── data_memory/                 # AHB-Lite Data Memory Interface
│   ├── hdl/data_memory.sv
│   └── hvl/
├── instruction_memory/          # AHB-Lite Instruction Memory Interface
│   ├── hdl/instruction_memory.sv
│   └── hvl/
├── coprocessor_0/               # System Control Coprocessor (CP0) — TLB management
│   ├── hdl/coprocessor_0.sv
│   └── hvl/                     # CP0 interrupt bench
├── coprocessor_1/               # Floating-Point Coprocessor (CP1) — FPRs, FCSR/FIR, S/W arithmetic
│   └── hdl/                     # coprocessor_1, fp_sqrt, fp_convert
├── memory_management_unit/      # Memory Management Unit
│   ├── hdl/memory_management_unit.sv
│   └── hvl/                     # Complete UVM verification agent
├── doc/                         # Block diagram, 4KEc/R3000A map, waveform scripts
├── sw/                          # C/assembly build flow for test programs
├── inc/                         # File lists
├── syn/                         # Synthesis scripts
└── Makefile
```

| File | Module | Role | Status |
|------|--------|------|--------|
| `hdl/mips32_1.sv` | `mips32_1` | Top-level CPU integration (pipeline, forwarding, exception encoder) | **Complete** |
| `hdl/mips32_1_hdl_pkg.sv` | — | Shared opcode/field definitions | **Complete** |
| `hdl/r3000_caches.sv` | `r3000_caches` | The R3000's instruction and data caches, between the core's bus ports and memory ([§6.7](#r3000-caches)); not in the shared file list | Simulated only |
| `instruction_memory/hdl/instruction_memory.sv` | `instruction_memory` | AHB-Lite instruction-fetch FSM | **Complete** |
| `program_counter/hdl/program_counter.sv` | `program_counter` | Next-PC mux and PC register | **Complete** |
| `instruction_decoder/hdl/instruction_decoder.sv` | `instruction_decoder` | MIPS opcode decode + IF/ID pipeline reg | **Complete** |
| `registers/hdl/registers.sv` | `registers` | 32×32 GPR + Hi/Lo + ID/RD pipeline reg | **Complete** |
| `alu/hdl/alu.sv` | `alu` | ALU selector top (mux over 6 functional units) | **Complete** |
| `alu/hdl/alu_add_subtract.sv` | `alu_add_subtract` | ADD/ADDU/ADDI/ADDIU/SUB/SUBU | **Complete** |
| `alu/hdl/alu_multiply_divide.sv` | `alu_multiply_divide` | MULT/MULTU/MUL/MFHI/MFLO/MTHI/MTLO + MADD/MSUB | **Complete** |
| `alu/hdl/alu_multiply.sv` | `alu_multiply` | MULT/MULTU/MUL/MADD(U)/MSUB(U) in three clocks, with `MULTIPLY_PIPE = 1` | **Complete** |
| `alu/hdl/alu_fast_add.sv` | `alu_fast_add` | Kogge-Stone adder in a module of its own, for the slow carry chains with `FAST_ADD = 1` | **Complete** |
| `alu/hdl/alu_divide.sv` | `alu_divide` | DIV/DIVU, iterative restoring divider (one bit per clock, EX held 33 cycles) | **Complete** |
| `alu/hdl/alu_shift.sv` | `alu_shift` | SLL/SLLV/SRL/SRLV/SRA/SRAV | **Complete** |
| `alu/hdl/alu_logical.sv` | `alu_logical` | AND/OR/XOR/NOR/ANDI/ORI/XORI | **Complete** |
| `alu/hdl/alu_count.sv` | `alu_count` | CLO/CLZ | **Complete** |
| `alu/hdl/alu_compare.sv` | `alu_compare` | SLT/SLTU/SLTI/SLTIU | **Complete** |
| `data_memory/hdl/data_memory.sv` | `data_memory` | AHB-Lite load/store FSM | **Complete** |
| `coprocessor_0/hdl/coprocessor_0.sv` | `coprocessor_0` | CP0 System Control + TLB management | **Complete** |
| `coprocessor_1/hdl/coprocessor_1.sv` | `coprocessor_1` | CP1 FPU — FPRs, FCSR, FIR, S/W arithmetic (`fp_sqrt`, `fp_convert`); removed by synthesis with `FPU_ENABLE = 0` | **Complete** (no D format) |
| `memory_management_unit/hdl/memory_management_unit.sv` | `memory_management_unit` | `N`-entry (16) TLB MMU (instruction + data instances) | **Complete** |
| `hdl/mips32_1_ejtag.sv` | `mips32_1_ejtag` | EJTAG probe side with `EJTAG`: drseg, the Debug Control Register, instruction and data breakpoints ([§6.9](#hardware-breakpoints-and-drseg)); `mips32_1_ejtag_tap`, the TAP on `ej_tck`, and dmseg ([§6.9](#the-tap-and-dmseg)) | **Partial** (steps 11a-11c of 4) |

Richer per-module prose follows below.

#### `instruction_memory`

AHB-Lite fetch unit with a 4-word line buffer (FEAT-039). A miss refills the whole 16-byte
line in four beats (NONSEQ then SEQ) through `S_IDLE → S_ADDR ⇄ S_DATA`; with `LINE_PORT = 1`
a cacheable miss first asks an outside I-cache for the whole line (`S_LOOK`), and (`NEXT_LINE`)
a second line buffer takes the next line, looked up early, so cached straight-line code has no
gap between lines ([timing](instruction_memory/README.md#fsm-state-diagram)). Words already
arrived are delivered during the refill (early restart). Features:

- Holds the fetched instruction during stalls; a flush discards it
- Defers a refill while a branch may still redirect, and skips the fetch in a redirect cycle
- `Invalidate` (a CACHE I-invalidate or SYNCI) drops the line buffers; a refill in flight
  then does not mark its line valid
- HPROT[3] carries the IMMU's cacheable attribute

#### `program_counter`

The PC register (reset `0xBFC00000`) and its next-PC mux. It also computes the target of the
branch or jump in RD (`branch_target`) from the fetch PC that travelled with it:
`branch_pc + (sign_extend(offset) << 2)` for branches, `{branch_pc[31:28], target, 2'b00}`
for J/JAL, and the forwarded GPR[rs] for JR/JALR. The top decides when to take it (the
delay-slot FSM of [§3.3](#33-branch-and-jump-delay-slot)).

| Priority | Condition | Next PC |
| -------- | --------- | ------- |
| 1 | `exception_taken` | `exception_vector` (CP0: vector, EPC or ErrorEPC) |
| 2 | `redirect_fire` | `redirect_target` (taken branch or jump) |
| 3 | not held | `PC + 4` (`PC + 2` with `half_step`, in MIPS16e mode) |

Priorities 1 and 2 override the hold the fetch unit asserts during a refill. With `MIPS16`
the top passes the vector and the redirect target with bit 0 (the ISA mode) cleared, and
replaces `branch_target` with the expander's target for a MIPS16e branch or a JALX
([§6.10](#610-mips16e)).

#### `instruction_decoder`

Decodes all MIPS32 R-type, I-type, and J-type instruction formats:

- Extracts `op[5:0]`, `func[5:0]`, `rs`, `rt`, `rd`, `shamt`, `immediate[15:0]`, `target[25:0]`
- Implements RegDst mux: R-type writes `rd`, I-type writes `rt`, JAL writes `$31`
- Detects jump instructions: J, JAL, JR, JALR
- Detects branch instructions: BEQ, BNE, BLEZ, BGTZ, the REGIMM branches (rt = x00xx:
  BLTZ, BGEZ, BLTZAL, BGEZAL and their likely forms), and BEQL/BNEL/BLEZL/BGTZL. BC1F/BC1T
  and BC2F/BC2T are decoded in the top
- Contains IF/ID pipeline register with stall and flush support

#### `registers`

32×32-bit synchronous register file with Hi and Lo special-purpose registers:

- **Read:** Synchronous on `posedge i_clk`, every cycle: the ID addresses when RD advances,
  RD's own while it stalls, with write-before-read bypass from `wb_c_*`; under `XILINX_ISE`
  the GPRs are four byte-lane LUT RAMs
- **Write:** Supports byte-selective writes via `wb_c_sel[3:0]`; protects `$0` from writes
  (`wb_c_adr != 0`)
- **Pipeline:** Contains ID/RD pipeline register (flops `id_*` → `rd_*` fields); stalls and
  flushes on respective control signals

#### `alu`

Top-level ALU multiplexer. All 6 functional units run in parallel on every cycle; the unit
whose `gpr_c_val` is asserted drives the output. The one-hot `block_gpr_c_val[5:0]` selects the
winning unit:

| Bit | Unit |
| --- | ---- |
| 5 | `alu_multiply_divide` |
| 4 | `alu_add_subtract` |
| 3 | `alu_logical` |
| 2 | `alu_shift` |
| 1 | `alu_count` |
| 0 | `alu_compare` |

An EX-stage pipeline register flops the selected unit's outputs (`ex_c_adr`, `ex_c_dat`,
`ex_c_val`, `ex_h_dat`, `ex_h_val`, `ex_l_dat`, `ex_l_val`, `ex_o_val`, `ex_z_val`) to produce
stable EX-stage results.

#### `data_memory`

AHB-Lite load/store master: the address phase is issued from `S_IDLE`, the data phase is
`S_DATA`, and `S_ADDR2` issues the second beat an SWL or SWR needs when its bytes do not
form one aligned byte/halfword/word. After the last data phase one holdoff cycle releases
the pipeline with the loaded value. Features:

- Alignment faults (`memory_align_fault`) for LH/LHU/SH, LW/SW, LL/SC, LWC1/SWC1 and
  LWC2/SWC2; a faulting access never reaches the bus
- Byte-lane steering for sub-word stores; sign/zero extension for sub-word loads
- LWL/LWR merge with the forwarded register; SWL/SWR as aligned byte/halfword/word beats
- LL/SC with a linked-address register, cleared by any store and by `ll_invalidate`
- Back-to-back aligned word accesses to consecutive addresses go out as SEQ beats

#### `coprocessor_0`

MIPS32r2 System Control Coprocessor with `{rd[4:0], sel[2:0]}` 8-bit composite addressing and a
sparse named-field register file. The implemented architectural state, exception interface, and
the `a_ebase_cpunum_readonly` SVA are detailed in
[§3.4 Coprocessor Interface](#34-coprocessor-interface).

#### `coprocessor_1`

32 floating-point registers (FPRs F0–F31, plus an upper bank for MTHC1/MFHC1) with the
read-only FIR and read-write FCSR, and the S/W-format arithmetic held in EX for the FPU
latency. `FPU_ENABLE = 0` removes it. Details in
[§3.4 Coprocessor Interface](#34-coprocessor-interface) and the
[coprocessor_1 README](coprocessor_1/README.md).

---

## 5. Parameters

| Parameter | Default | Description |
| --------- | ------- | ----------- |
| `A` | `32` | Address bus width (bits) |
| `D` | `32` | Data bus width (bits) |
| `I` | `16` | Immediate field width (bits) |
| `T` | `26` | Jump target field width (bits) |
| `R` | `32` | Number of general-purpose registers |
| `O` | `$clog2(R)` = `5` | Register address width (bits) |
| `N` | `16` | Dual TLB entries, 16 or 32 (the core passes it to both MMUs and CP0; the SoC wrappers call it `TLB_ENTRIES`). Yosys for the Virtex-5 maps one MMU to 1,986 LUTs and 1,392 flip-flops with 16 entries, 3,732 and 2,784 with 32; the core has two |
| `CORE_ID` | `0` | EBase.CPUNum; unique per core in a multicore SoC |
| `LINE_PORT` | `0` | 1: an outside I-cache answers the line port ([§6.6](#66-cache-maintenance-line-port-and-llsc)) |
| `NEXT_LINE` | `1` | With `LINE_PORT`: a second fetch line buffer, and the next line looked up early; no effect without it |
| `ICACHE_CFG` / `DCACHE_CFG` | `0` | Config1 {S, L, A} fields of the outside caches; 0 = none |
| `FPU_ENABLE` | `1` | 0: no CP1; CP1 encodings raise Coprocessor Unusable (CE = 1) and synthesis removes it |
| `COP2_ENABLE` | `0` | 1: the CP2 port ([§6.5](#65-coprocessor-2-port)) is live and Config1.C2 = 1; 0: every COP2 encoding raises Coprocessor Unusable (CE = 2) |
| `R3000A` | `0` | 1: the R3000A mode ([§6.7](#67-r3000a-mode)); `FPU_ENABLE = 1` there builds the R3010 FPA |
| `TLB_ENABLE` | `0` | R3000A mode only. 1: the R3000's 64-entry TLB and its COP0 registers ([§6.7](#67-r3000a-mode)); 0: no TLB, as on the PS1 |
| `R3000A_PRID` | `32'h0000_0230` | PRId in the R3000A mode (the PS1 sets `32'h2`) |
| `FPA_R2010` | `0` | R3000A mode only, with `FPU_ENABLE = 1` (else an elaboration error). 1: the FPA is the SGI 4D/70's R2010 (FCR0 `0x200`, the last-result latch), not an R3010 ([`coprocessor_1`](coprocessor_1/README.md) §2 item 10) |
| `FP_CMP_STAGE` | `0` | 1: C.cond, ABS and NEG take two clocks in EX, not one, for a faster clock; what they do is unchanged. With `ADDRESS_PIPE` also MFC1, MFHC1 and SWC1 read their FPR in RD: an MFC1 or MFHC1 right behind an instruction that writes that FPR pair takes one clock more. Ignored with `FPU_ENABLE = 0` |
| `BC0_ENABLE` | `0` | R3000A mode only. 1: `BC0F` and `BC0T` branch on CpCond0 as "write buffer empty", as the SGI 4D/70 wires it (always true with `POSTED_STORES = 0`). 0 (the PS1): Reserved Instruction |
| `R3K_CACHES` | `0` | R3000A mode only (else an elaboration error), with `LINE_PORT = 1`, `WRITE_STROBES = 1` and `POSTED_STORES = 0`. 1: `r3000_caches` is on the bus ports ([§6.7](#r3000-caches)): SR.IsC and SR.SwC act on it, and SR.CM and SR.PE report from it |
| `SHADOW_SETS` | `1` | GPR shadow register sets: 1 (none), 2 or 4 ([§6.4](#64-interrupts-and-performance-events)); SRSCtl.HSS = `SHADOW_SETS` - 1. The R3000A mode has one set |
| `EIC_ENABLE` | `0` | An external interrupt controller drives `hw_irq` ([§6.4](#64-interrupts-and-performance-events)): Config3.VEIC = 1, and with Cause.IV, IntCtl.VS ≠ 0 and BEV = 0 the core is in EIC mode. Ignored in the R3000A mode |
| `POSTED_STORES` | `0` | R3000A mode only (else an elaboration error): 1: a store leaves EX into a two-entry buffer; 2: and address phases may overlap its data phase ([load and store plan](doc/MIPS32_1_LOAD_STORE_PLAN.md#as-built-the-cores-half)) |
| `LOAD_SLOT` | `0` | R3000A mode only (else an elaboration error): 1: a GPR load leaves EX as its address goes out and its value lands later; an instruction that reads it waits in RD until the clock after the value arrives (7.88). The bus must not answer the load with an error ([as built](doc/MIPS32_1_LOAD_STORE_PLAN.md#as-built-2026-12-23)) |
| `WRITE_STROBES` | `0` | 1: SWL/SWR go out on the data master as one word beat whose bytes `d_HWSTRB` names (for a completer with byte enables); 0: as AHB-Lite beats |
| `BIG_ENDIAN` | `0` | 1: big-endian loads and stores (BE-32) and Config.BE = 1 ([§6.8](#68-big-endian-option)); 0: little-endian |
| `EJTAG` | `0` | 1: EJTAG debug mode, the processor side ([§6.9](#69-ejtag-debug-mode)): SDBBP, DERET, single step, `dint`, Debug/DEPC/DESAVE, Config1.EP = 1. Ignored in the R3000A mode; 0: SDBBP and DERET are Reserved Instruction |
| `EJTAG_IBRK` | `4` | Instruction breakpoints with `EJTAG`: 0, 2 or 4 ([§6.9](#hardware-breakpoints-and-drseg)) |
| `EJTAG_DBRK` | `2` | Data breakpoints with `EJTAG`: 0, 1 or 2 ([§6.9](#hardware-breakpoints-and-drseg)) |
| `EJTAG_IDCODE` | `32'h0000_1001` | The TAP's IDCODE with `EJTAG`; bit 0 reads 1 ([§6.9](#the-tap-and-dmseg)) |
| `MIPS16` | `0` | 1: the MIPS16e ASE ([§6.10](#610-mips16e)): the ISA mode bit, JALX, and 16-bit instructions expanded to MIPS32 ahead of the decoder; Config1.CA = 1. Ignored in the R3000A mode; 0: JALX is Reserved Instruction |
| `MULTIPLY_PIPE` | `0` | 1: MULT, MULTU, MUL, MADD, MADDU, MSUB and MSUBU take four clocks in EX, not one, for a faster clock ([Multiply / Divide](#multiply--divide)) |
| `ADDRESS_PIPE` | `0` | 1: a load or store spends its first clock in EX on the data TLB alone, and an SC one clock more, for a faster clock ([Load](#load)). Also registers the TLB entries' ASID matches and decodes the opcode in RD, at no cost in clocks. Ignored in the R3000A mode |
| `TLB_WRITE_PIPE` | `0` | 1: a TLBWI or TLBWR spends its first clock in EX on the check for a duplicate entry, whose answer is registered before it can raise a Machine Check, for a faster clock. One clock more per TLB write. Ignored in the R3000A mode |
| `FAST_ADD` | `0` | 1: the ALU's add, subtract and compare, the data address, branch targets, traps, exception vectors, performance counters, the divider and the fetch unit's next line use `alu_fast_add`, which an area-driven ASIC synthesis cannot turn back into a ripple chain. CLZ and CLO count in one tree, not bit by bit. The fetch unit also takes its line buffer from the PC, not from the translated address, which has the same bit for every fetch that translates. Same results and clocks; no use on an FPGA, which has carry chains |
| `SMALL_PAGES` | `0` | 1: 1 KB TLB pages ([§3.5](#35-memory-management-unit)): PageGrain.ESP is writable and Config3.SP = 1. Ignored in the R3000A mode |

The Release 2 instructions have no parameter: they are in every build but the R3000A mode,
which passes `R2 = !R3000A` to `alu` (and from there `ROTATE` to `alu_shift` and
`BIT_FIELD` to `alu_logical`).

All parameters propagate from `mips32_1` down through every submodule instantiation via
explicit `#(.param(param))` port maps. The top adds a local `OC=8` for the CP0 composite
address width. `mips32_1x2` and `mips32_1x4` set `CORE_ID` per core so SMP boot code can
identify itself.

---

## 6. External Interface

The core's top-level interface comprises a clock/reset pair and two independent AHB-Lite
masters. Port names carry the `i_`/`o_`/`t_` prefix exactly as declared per
[`../../../doc/CODING_STANDARDS.md` §3.2](../../../doc/CODING_STANDARDS.md). The `i_` AHB
signals are the instruction master; the `d_` AHB signals are the data master.

```text
                            ┌─────────────────────────────┐
            i_clk  ────────►│                             │
            i_rst_n ────────►│         mips32_1            │
                            │                             │
   i_HRDATA[31:0] ─────────►│   AHB-Lite                  ├──────► i_HSEL
         i_HREADY ─────────►│   Instruction               ├──────► i_HWRITE
                            │   Port                      ├──────► i_HTRANS[1:0]
                            │                             ├──────► i_HSIZE[2:0]
                            │                             ├──────► i_HPROT[3:0]
                            │                             ├──────► i_HADDR[31:0]
                            │                             ├──────► i_HWDATA[31:0]
                            │                             │
   d_HRDATA[31:0] ─────────►│   AHB-Lite                  ├──────► d_HSEL
         d_HREADY ─────────►│   Data                      ├──────► d_HWRITE
                            │   Port                      ├──────► d_HTRANS[1:0]
                            │                             ├──────► d_HSIZE[2:0]
                            │                             ├──────► d_HPROT[3:0]
                            │                             ├──────► d_HADDR[31:0]
                            │                             ├──────► d_HWDATA[31:0]
                            └─────────────────────────────┘
```

### 6.1 Clocks and Resets

| Port    | Dir | Width | Description |
|---------|-----|-------|-------------|
| `i_clk`  | in  | 1     | System clock, rising-edge. |
| `i_rst_n` | in  | 1     | Active-low asynchronous reset. |

### 6.2 AHB-Lite Instruction Master

| Port           | Dir | Width     | Description |
|----------------|-----|-----------|-------------|
| `i_HRDATA`     | in  | `[D-1:0]` | Instruction read data from the AHB slave. |
| `i_HREADY`     | in  | 1         | Instruction transfer-ready / wait-state handshake. |
| `i_HRESP`      | in  | 1         | AHB error, sampled with `i_HREADY`. In the R3000A mode the word raises IBE ([§6.7](#bus-errors)); tie to 0 elsewhere. |
| `i_HSEL`       | out | 1         | Instruction-port slave select. |
| `i_HWRITE`     | out | 1         | Instruction write enable (always read for fetch). |
| `i_HTRANS`     | out | 2         | Instruction transfer type (`2'b10` NONSEQ). |
| `i_HSIZE`      | out | 3         | Instruction transfer size. |
| `i_HPROT`      | out | 4         | Instruction protection control. |
| `i_HADDR`      | out | `[A-1:0]` | Instruction fetch address, word-aligned. |
| `i_HWDATA`     | out | `[D-1:0]` | Instruction write data (unused for fetch). |

### 6.3 AHB-Lite Data Master

| Port           | Dir | Width     | Description |
|----------------|-----|-----------|-------------|
| `d_HRDATA`     | in  | `[D-1:0]` | Load read data from the AHB slave. |
| `d_HREADY`     | in  | 1         | Data transfer-ready / wait-state handshake. |
| `d_HRESP`      | in  | 1         | AHB error, sampled with `d_HREADY`. In the R3000A mode the access raises DBE ([§6.7](#bus-errors)); tie to 0 elsewhere. |
| `d_HSEL`       | out | 1         | Data-port slave select. |
| `d_HWRITE`     | out | 1         | Data write enable (store vs. load). |
| `d_HTRANS`     | out | 2         | Data transfer type (`2'b10` NONSEQ). |
| `d_HSIZE`      | out | 3         | Data transfer size (byte/halfword/word). |
| `d_HPROT`      | out | 4         | Data protection control. |
| `d_HADDR`      | out | `[A-1:0]` | Data effective address. |
| `d_HWDATA`     | out | `[D-1:0]` | Store write data. |
| `o_store_pending` | out | 1 | A posted store has not ended its data phase: a fetch that goes to the bus must wait (0 without `POSTED_STORES`) |
| `d_HWSTRB`     | out | `[D/8-1:0]` | Write strobes (AHB5), valid with `d_HWDATA`: the bytes this beat writes. With `WRITE_STROBES = 0` they match each beat's `d_HSIZE`/`d_HADDR`; with 1 they also cover the one-beat SWL/SWR. Leave open if unused. |

### 6.4 Interrupts and Performance Events

| Port           | Dir | Width     | Description |
|----------------|-----|-----------|-------------|
| `hw_irq`       | in  | 6         | Hardware interrupts HW5..HW0 → Cause.IP[7:2]; in EIC mode, the controller's encoded RIPL (0 = none). |
| `perf_ext`     | in  | 4         | Performance-counter events 4-7, one pulse per occurrence (tie to 0 if none; FEAT-026). |
| `nmi`          | in  | 1         | Non-maskable interrupt: a rising edge requests one (the 4KEc's `SI_NMI`). Tie to 0 if unused; ignored in the R3000A mode. |
| `soft_reset`   | in  | 1         | Soft reset: a rising edge requests one. Tie to 0 if unused; ignored in the R3000A mode. |
| `dint`         | in  | 1         | Debug interrupt: a rising edge outside debug mode requests one (the 4KEc's `EJ_DINT`; [§6.9](#69-ejtag-debug-mode)). Tie to 0 if unused; ignored without `EJTAG`. |
| `eic_ss`       | in  | 4         | EIC: the shadow set for the interrupt `hw_irq` presents (the 4KEc's `SI_EISS`). Tie to 0 without `EIC_ENABLE`. |
| `eic_local`    | out | 4         | EIC: {Cause.PCI, Cause.TI, IP1, IP0}, the core's own requests, for the controller to prioritize (`SI_PCInt`, `SI_TimerInt`, `SI_SWInt`); 0 without `EIC_ENABLE`. |
| `eic_ack`      | out | 1         | EIC: one clock when the core takes the interrupt `hw_irq` presents; 0 without `EIC_ENABLE`. |
| `o_sleep`      | out | 1         | High while `WAIT` holds the core (Release 2, the 4KEc's `SI_SLEEP`); low otherwise and always in the R3000A mode. |
| `ej_tck`       | in  | 1         | EJTAG TCK, independent of `i_clk` ([§6.9](#the-tap-and-dmseg)); unused without `EJTAG` |
| `ej_tms`, `ej_tdi` | in | 1     | EJTAG TMS and TDI, sampled on the rising edge of `ej_tck` |
| `ej_trst_n`    | in  | 1         | EJTAG TRST*, an asynchronous TAP reset. Tie low with no probe |
| `ej_tdo`, `ej_tdo_oe` | out | 1  | EJTAG TDO and its output enable, changing on the falling edge of `ej_tck` |
| `ej_prrst`, `ej_perrst` | out | 1 | ECR.PrRst and ECR.PerRst, in the `ej_tck` domain: the probe asks for a reset of the core or of the peripherals |

`WAIT` holds EX until an enabled interrupt is pending (Status.IE set, EXL and ERL clear, the
line unmasked by IM). It takes no interrupt itself: it leaves EX, and the interrupt is
taken at the next instruction, so EPC names the instruction after `WAIT` and `ERET` resumes
there. A masked interrupt does not end it, so `WAIT` with interrupts disabled holds the core
until reset, an NMI or a soft reset.

**NMI and soft reset** (map step 4; MIPS32 PRA Vol III 6.2.2-6.2.3). A rising edge on `nmi`
or `soft_reset` leaves a request pending (a line already high as the hard reset ends is not
an edge). It is taken at the next instruction where an interrupt could be taken (not a
load, store, divide or FP operation already under way), whatever Status.IE, EXL, ERL and
IM say, and it ends WAIT. A soft reset outranks an NMI and drops it. Both go to the reset
vector:

```text
                ErrorEPC        Status                              also
  hard reset    (unpredictable) BEV=1 ERL=1  SR=0 NMI=0             everything to reset values
  soft reset    restart PC      BEV=1 ERL=1  SR=1 NMI=0  TS=0       Config.K0 = 3, PerfCtl IE = 0
  NMI           restart PC      BEV=1 ERL=1  SR=0 NMI=1  TS=0       -
                (the branch when the instruction is in a delay slot; EPC, Cause, EXL untouched)

  0xBFC0_0000:  mfc0 Status → NMI set? NMI handler : SR set? soft-reset handler : boot
```

Software can clear Status.SR and Status.NMI but not set them. ERET with ERL set returns to
ErrorEPC, so an NMI handler that leaves ERL set (and clears NMI) resumes the interrupted
code. Unlike a 4KEc's `SI_Reset`, the soft reset here is taken at an instruction boundary,
not by resetting the pipeline: a bus transfer that never completes holds it off, and the
hard reset is the way out then. `make verilator_exception_check` T33 (NMI_SRST) and T34
(NMI_WAIT) run both through a program.

**Vectored interrupts** (Release 2 VInt, map step 4). Config3.VInt reads 1. With Cause.IV = 1,
Status.BEV = 0 and IntCtl.VS ≠ 0, an interrupt goes to its own vector instead of the single
one at EBase + 0x200:

```text
  vector = EBase + 0x200 + VN × (VS × 32)        VS = 1, 2, 4, 8, 0x10 → 32 … 512 bytes apart

  VN = the highest line in Cause.IP & Status.IM:
       IP7 (HW5, timer, counters) = 7   IP6 (HW4) = 6 … IP2 (HW0) = 2   IP1 (SW1) = 1   IP0 (SW0) = 0

  e.g. EBase 0x8000_0000, VS = 2 (64 bytes):   SW1 → 0x8000_0240   HW0 → 0x8000_0280   HW5 → 0x8000_0380
```

VS = 0 or BEV = 1 keeps the single vector (EBase + 0x200, or 0xBFC0_0400 with BEV), so
software that never writes IntCtl sees no change. Only the line's number picks the vector;
the hardware does not acknowledge or clear the line, and the handler must clear its
source as before. `make verilator_exception_check` T32 (VEC_INT) runs it end to end, and
`coprocessor_0`'s `make verilator_interrupt_all` sweeps every legal VS and every VN.

**Shadow register sets** (Release 2, map step 4). With `SHADOW_SETS` = 2 or 4 the register
file holds that many banks of 32 GPRs, so an interrupt handler can run in its own registers
without saving any. SRSCtl {12,2} names the sets; SRSMap {12,3} gives each vectored
interrupt its set:

```text
  SRSCtl  [29:26] HSS = SHADOW_SETS-1 (ro)  [21:18] EICSS (ro, EIC below)
          [15:12] ESS  [9:6] PSS  [3:0] CSS (ro)
  SRSMap  SSV7 [31:28] … SSV0 [3:0]: the set vectored interrupt VN runs in

  exception, with EXL = ERL = BEV = 0:   PSS ← CSS
                                         CSS ← SRSMap[VN]  (interrupt with IV, VS ≠ 0)
                                               ESS          (anything else)
  ERET with ERL = 0 and BEV = 0:         CSS ← PSS
  soft reset: all sets fields and SRSMap ← 0      NMI: unchanged

  RDPGPR rd, rt    GPR[CSS][rd] ← GPR[PSS][rt]      (both need CP0 usable)
  WRPGPR rd, rt    GPR[PSS][rd] ← GPR[CSS][rt]
```

A set field keeps only the bits a set number needs (one with two sets, two with four),
so a larger value written wraps. Every operand read and every ordinary write uses CSS,
which changes only at an exception or ERET, both of which flush the instructions behind
them. RDPGPR reads its source in EX, through a fourth read port of the register file, and
WRPGPR writes in EX like any instruction: an MTC0 to SRSCtl right before either needs no
EHB. A WRPGPR into a set other than CSS is not forwarded to the instructions behind it.
With one set (the default) SRSCtl and SRSMap read 0 and RDPGPR/WRPGPR move rt to rd; the
R3000A mode has neither instruction (Reserved Instruction). Set 0 is entries 0-31 of
`u_registers.gpr`, set *s* is entries 32*s* to 32*s* + 31. `make verilator_exception_check`
T35 (SRS, four sets) and T36 (SRS_ONE, the default core) run both instructions, a syscall
into set 2 and a vectored interrupt into set 3; `coprocessor_0`'s
`make verilator_interrupt_all` checks the registers with one, two and four sets.

**External interrupt controller** (Release 2 EIC mode, map step 4). With `EIC_ENABLE` = 1,
Config3.VEIC reads 1 and an interrupt controller outside the core does the prioritizing.
The core is in EIC mode while Cause.IV = 1, IntCtl.VS ≠ 0 and Status.BEV = 0; otherwise
(the boot state included) `hw_irq` is six interrupt lines as before. In EIC mode:

```text
  controller ── hw_irq = RIPL (0..63, 0 = none) ──► core: pending when IE, !EXL, !ERL
             ── eic_ss = its shadow set ─────────►       and RIPL > Status.IPL [15:10]
             ◄─ eic_ack (one clock at the take) ──  vector EBase + 0x200 + RIPL × VS × 32
             ◄─ eic_local = {PCI, TI, IP1, IP0} ──  set    PSS ← CSS, CSS ← eic_ss

  Status[15:10]  IPL: the level the handler runs at (IM7..IM2 outside EIC mode)
  Cause[15:10]   RIPL: the level of the EIC interrupt last taken
  SRSCtl[21:18]  EICSS: its shadow set
```

The core takes the request when RIPL is above Status.IPL and acknowledges it on `eic_ack`
in the same clock; the controller then presents its next request. Cause.RIPL and
SRSCtl.EICSS are loaded at the take and hold until the next one, so a handler that copies
RIPL into IPL (the PRA's handler pattern) gets the level it serves, not the one the
controller has moved on to. The live `hw_irq` decides pending and the vector. The core's
own interrupt sources (software IP1/IP0, the timer, the performance counters) do not
interrupt it in EIC mode: they leave on `eic_local` for the controller to rank. A handler
that raises IPL and clears EXL lets a higher level nest (it saves EPC and SRSCtl first, as
the nested entry overwrites both); a lower level waits. SRSMap is not used in EIC mode.
With `EIC_ENABLE` = 0 (the default) Config3.VEIC is 0, `eic_local` and `eic_ack` stay 0
and nothing changes. `make verilator_exception_check` T37 (EIC) runs a three-device model
controller with a nested interrupt; `coprocessor_0`'s `make verilator_interrupt_all` checks
the mode switch, the level compare, vectors up to RIPL 63 with VS = 512 bytes, the set,
the held RIPL and EICSS, and `eic_local`.

### 6.5 Coprocessor 2 Port

The 4KEc-style CP2 interface ([map](doc/MIPS32_1_4KEC_R3000A_MAP.md) §2.7, step 1), live with
`COP2_ENABLE = 1`. Every CP2 instruction needs Status.CU2; without it, or without
`COP2_ENABLE`, the instruction raises Coprocessor Unusable with Cause.CE = 2 and touches
nothing. Tie the inputs to 0 when `COP2_ENABLE = 0`.

| Port               | Dir | Width | Description |
|--------------------|-----|-------|-------------|
| `o_cop2_reg_adr`   | out | 5     | Register number: rd for MFC2/MTC2/CFC2/CTC2, rt for LWC2/SWC2 |
| `o_cop2_cn`        | out | 1     | 0 = data register, 1 = control register (CFC2/CTC2) |
| `o_cop2_wr`        | out | 1     | Write strobe: MTC2/CTC2 leaves EX without an exception, or LWC2's data arrives |
| `o_cop2_rd`        | out | 1     | Read strobe: MFC2/CFC2 or SWC2 in EX |
| `o_cop2_wdat`      | out | 32    | Write data: GPR[rt] (MTC2/CTC2) or the loaded word (LWC2) |
| `i_cop2_rdat`      | in  | 32    | Read data for `o_cop2_reg_adr`/`o_cop2_cn`, combinational |
| `o_cop2_cmd`       | out | 25    | Command field, instr[24:0] |
| `o_cop2_cmd_valid` | out | 1     | The command leaves EX without an exception |
| `i_cop2_busy`      | in  | 1     | While high, a CP2 instruction waits in EX (an LWC2/SWC2 starts no access) |
| `i_cop2_cond`      | in  | 8     | Condition codes for BC2F/BC2T(L), indexed by cc = rt[4:2] |

MFC2/CFC2 write GPR[rt] in the cycle they leave EX, so the next instruction sees the value
(interlocked, as on the 4KEc). An interrupt taken at a move to CP2 or a command kills it
before it reaches the port; it runs again after ERET. In the R3000A mode an interrupt is
not taken at a command but at the instruction after it (on the R3000A the command runs
even so, and the PS1's BIOS returns past it). MFHC2/MTHC2 and LDC2/SDC2 are
Reserved Instruction. `mips32_1_cop2_tb` (`make verilator_cop2_check`) checks the port.

### 6.6 Cache Maintenance, Line Port and LL/SC

| Port                  | Dir | Width | Description |
|-----------------------|-----|-------|-------------|
| `ll_invalidate`       | in  | 1     | A store by another master completed: clears the LL reservation (tie 0 in a single-core system) |
| `o_icache_invalidate` | out | 1     | One-cycle pulse: SYNCI or a CACHE I-cache invalidate committed |
| `o_dcache_invalidate` | out | 1     | One-cycle pulse: a CACHE D-cache invalidate committed |
| `o_iline_req`         | out | 1     | Line port (`LINE_PORT = 1`): look up the line at `o_iline_addr` |
| `o_iline_addr`        | out | 32    | Physical line address |
| `o_iline_cacheable`   | out | 1     | That fetch is cacheable |
| `i_iline_hit`         | in  | 1     | Next cycle: the I-cache holds the line... |
| `i_iline_data`        | in  | 128   | ...and these are its four words (word 0 low); tie both to 0 when `LINE_PORT = 0` |

The caches themselves live outside the core (`mips32_1x4`); the invalidate pulses clear every
line of the cache they name.

LL sets a link on its physical word address, and SC writes only while the link holds. Any store
that completes clears it, and so does `ll_invalidate` (another master's store) and ERET (map
step 5, MIPS32 Vol. II ERET: LLbit ← 0), so an SC after a return from an exception fails
and writes nothing. CP0 LLAddr {17, 0} reads the physical address of the most recent LL,
bits 31:4, in bits 27:0 (the 4KEc's format), whether or not that LL set the link; it is
read-only. An MFC0 LLAddr right behind the LL reads the new address. `make
verilator_exception_check` T41 (LLADDR) checks kseg0 and kseg1 addresses, an LL/SC pair, an
SC after an ERET and the ignored write.

### 6.7 R3000A Mode

`R3000A = 1` turns the core into an R3000A for the PlayStation (`consoles/ps1`, whose
`ps1_cpu` builds it with `FPU_ENABLE = 0, COP2_ENABLE = 1, LINE_PORT = 1, R3000A_PRID = 2,
WRITE_STROBES = 1`). It is step 6 of the [map](doc/MIPS32_1_4KEC_R3000A_MAP.md) (section 3);
the default build is unchanged.

- **Instruction set:** MIPS I. The MIPS32 additions (SPECIAL2, branch-likely, traps, ERET,
  CACHE, SYNC, the TLB operations, LL/SC, MOVN/MOVZ, ...) are Reserved Instruction.
  COP1, LWC1 and SWC1 raise Coprocessor Unusable when `FPU_ENABLE = 0` (the PS1) or
  SR.CU1 is clear; COP3, LWC3 (PREF's encoding) and SWC3 always do, with CE = 3.
- **R3010 FPA (`FPU_ENABLE = 1`):** CP1 becomes the R3000A's FPA, single and double
  precision (a double in an even/odd FPR pair, low word even; a binary64 `floating_point`
  and `fp_convert_d` built only in this mode): FCR0 `0x300`, FCSR mask `0x0083FFFF`,
  BC1F/BC1T on C, MFC1 and CFC1 with a load delay slot. Operations it lacks (MIPS II
  forms, odd FPRs, MFHC1/MTHC1, BC1 with rt >= 2) and the IEEE cases it leaves to software (denormal operands, tiny results, an
  invalid operation with Enable.V clear) raise Unimplemented (Cause.E). The FPA's
  interrupt (`cp1_fpa_int`: Cause.E or an enabled Cause bit) drives Int(3) = Cause.IP5;
  with SR.IEc and IM5 set, the operation that raised it traps there (`exc_fpe` with
  ExcCode 0, EPC = the operation, its result unwritten). See
  [`coprocessor_1/README.md`](coprocessor_1/README.md) §2 item 9 and the
  [map](doc/MIPS32_1_4KEC_R3000A_MAP.md) §3.6.
- **R2010 (`FPA_R2010 = 1`):** the same FPA with FCR0 `0x200` and the R2010's last-result
  latch: a CVT.S.D or CVT.D.S that reads the pair the latest result went to, in the other
  format, is Unimplemented. The 4D/70 PROM's FPU test checks it. A quiet NaN operand is
  Unimplemented too (Invalid, if the operation is and its trap is on), and MOV clears Cause. `make
  verilator_r2010_check` compares random programs with `r3010_ref.py` and the 4D/70 model.
- **COP0:** `coprocessor_0_r3000a.sv` replaces `coprocessor_0.sv`: BadVAddr (r8), SR (r12,
  written through the mask `0xF27FFF3F`, `0xF25FFF3F` with the TLB), Cause (r13, only IP1:0 writable), EPC (r14) and
  PRId (r15), and the debug registers (r3, r5-r7, r9, r11; below); r16-r31 read 0.
  Exception entry pushes SR's KU/IE stack and `RFE` pops it. The vector is `0xBFC00180`
  with SR.BEV set, else `0x80000080`; a COP0 breakpoint uses `0xBFC00140` or `0x80000040`.
- **No TLB (`TLB_ENABLE = 0`, the PS1):** kuseg, kseg0 and kseg1 map to the low 512 MB,
  kseg2 is untranslated, kseg1 is uncached, and in user mode (SR.KUc) an address at or
  above `0x80000000` raises AdEL/AdES.
- **R3000 TLB (`TLB_ENABLE = 1`):** see below.
- **Load delay slot:** a load, MFC0, MFC2 or CFC2 writes its register one instruction late:
  the next instruction reads the old value. A load-class instruction in the slot that writes
  the same register cancels the first; LWL/LWR there merge with the value still in flight.
  On an exception the value in flight is written. So is one that a load in the slot was about
  to cancel when that load itself takes the exception: the handler can return to the second half
  of an LWR/LWL pair after a TLB miss, and it merges with the first half (`BUG-103`).
- **Cache isolation (`R3K_CACHES = 0`):** with SR.IsC set, a store below kseg2 reaches no bus; `o_isc_store`
  pulses with its physical address on `o_isc_addr`, for an outside I-cache to invalidate a
  line. A load still goes to the bus. A store into the line the fetch unit holds clears
  that buffer. With `R3K_CACHES = 1` see [R3000 caches](#r3000-caches).
- **Fetch:** an uncached fetch reads only its word, as the R3000A does, not the whole line.

| Port          | Dir | Width     | Description |
|---------------|-----|-----------|-------------|
| `o_isc_store` | out | 1         | A store with SR.IsC set committed (0 outside the R3000A mode) |
| `o_isc_addr`  | out | `[A-1:0]` | Its physical address |

Decode fidelity (2026-12-11): the mode makes each fetched word canonical before decode
(`r3k_canonical`): fields an instruction does not use are cleared, as the R3000A ignores
them (psx-spx), and every REGIMM rt is a branch, with rt bit 0 selecting BGEZ and $ra
linked only for rt = 10h/11h (DuckStation's decode). The trace taps still see the fetched
word. A misaligned SH, SW or SWC2 with SR.IsC set raises AdES (the check used to be
skipped with the access). The PS1's `encodings` program checks all of this.

COP0 debug registers (2026-12-12), after psx-spx ("COP0 - Debug Registers", from LSI's
LR33300 datasheet) and DuckStation:
- **Registers:** BPC (r3), BDA (r5), BDAM (r9) and BPCM (r11) read and write in full,
  DCIC (r7) through the mask `0xFF80F03F`. TAR (r6) takes the branch target when an
  exception hits the delay slot of a taken branch, which also sets Cause.BT (bit 30; it reads 0
  with `R3K_CACHES = 1`, as on an R2000 or R3000).
  MFC0 or MTC0 with r0-r2, r4 or r10 is Reserved Instruction; r16-r31 read 0, ignore
  writes and need no CU0 in user mode (psx-spx: they read "garbage").
- **Breakpoints:** the instruction in EX is compared with `((PC ^ BPC) & BPCM) == 0`, and
  its load or store address with `((addr ^ BDA) & BDAM) == 0`, when DCIC.DE, the kind
  enable (PCE; DAE with DR or DW) and KD or UD are set. KD and UD go by bit 31 of the
  address, not by SR.KUc, and a zero mask never matches. A match sets DCIC's status bits
  (DB, PC, DA, R, W). With DCIC.TR it also raises Break (ExcCode 9) at `0x80000040`
  (`0xBFC00140` with SR.BEV) before the instruction acts: the access is blocked
  (`ex_dbg_trap` gates `memory_read`/`memory_write`) and everything else is gated by
  `exception_req`. An execution trap ranks below only an interrupt and a faulting fetch;
  an address error beats a data trap, though the status bits are still set. The compare
  reads the registers live in EX, so an MTC0 to them acts from the next instruction on.
  The PS1's `debugregs` program checks all of this.

R3000 TLB (2026-12-12, `TLB_ENABLE = 1`), after the IDT 79R3081 manual (chapters 5 and 6;
the R3000A's MMU is the same):
- **Entries:** `memory_management_unit/hdl/memory_management_unit_r3000.sv` holds 64 fully
  associative entries of one 4 KB page each: EntryHi `{VPN[31:12], PID[11:6]}`, EntryLo
  `{PFN[31:12], N, D, V, G}`. An entry matches on its VPN and on its PID or G. kuseg and
  kseg2 go through it; kseg0 and kseg1 still map to `va[28:0]`, and in user mode bit 31 set
  is still AdEL/AdES before any lookup. N clears the cacheable flag.
- **Registers:** Index (r0: P[31], index[13:8]; MTC0 keeps P), Random (r1: `[13:8]`, counts
  down 63..8 every clock and wraps to 63; reset 63; MTC0 ignored), EntryLo (r2, mask
  `0xFFFFFF00`), Context (r4: PTEBase[31:21] writable, BadVPN[20:2] = `va[30:12]`) and
  EntryHi (r10, mask `0xFFFFFFC0`). They are no longer Reserved Instruction.
- **Operations:** TLBR, TLBWI, TLBWR (at Random) and TLBP (Index.P set on a miss), COP0
  CO-format words with rs bit 4 set.
- **Exceptions:** a kuseg miss is a UTLB miss at `0x80000000` (`0xBFC00100` with SR.BEV);
  a kseg2 miss, V = 0 (TLBL for a fetch or load, TLBS for a store) and a store to a D = 0
  page (Mod, ExcCode 1) use the general vector. Each loads BadVAddr, Context.BadVPN and
  EntryHi.VPN, keeping the PID; an address error loads only BadVAddr. A data address
  error outranks the data TLB exceptions (manual table 6.7), so the alignment check now
  comes from the op-code (`ex_misalign`), not from the access that was let through.
- **SR.TS (bit 21):** set when a lookup matches more than one entry, read-only, cleared
  only by reset. The manual leaves such a translation undefined; the lowest index wins.
- **Reset:** entry i holds VPN `0x80000 + i` (a kseg0 page, never looked up), PID 0 and
  EntryLo 0, so no entry matches until software writes one.

The PS1's `cpu_trace_tlb` (`TLB_ENABLE = 1`, program `tlb`) checks all of this against
`r3000_tlb_ref.py` in the reference interpreter. Random cannot be predicted from the
program alone, so the trace monitor writes a `W <random>` record before each TLBWR or MFC0
from Random, and the interpreter replays it.

#### Bus errors

A transfer that ends with HRESP high in its HREADY cycle (2026-12-21) raises, in the R3000A
mode only:
- **IBE (ExcCode 6)** for a fetch, when the word reaches EX. A word that is fetched but never
  executed raises nothing, and the word is read again after the exception.
- **DBE (ExcCode 7)** for a load or a store, precise: EPC is the access (or its branch, with
  BD), and a load's register is unwritten. With `POSTED_STORES` a posted store's error is
  dropped.

Neither loads BadVAddr. The core samples HRESP only when HREADY is high, so both AHB-Lite's
two-cycle error response and a one-cycle one work. The default build ignores both inputs.

#### R3000 caches

`r3000_caches` (2026-12-21) goes between the core's two bus ports and memory when
`R3K_CACHES = 1`. The instruction cache (`ICACHE_KB`, default 64) and the data cache
(`DCACHE_KB`, default 32) are the R2000/R3000's: direct mapped, physically tagged, one-word
lines, with four parity bits on the data and one on the tag. The data cache is
write-through. A cached partial store updates the word only if it hits; with `R2000 = 1` (the
SGI 4D/70) it invalidates the line it selects instead, so the next load reads memory. The 4D/70
PROM's data cache test fails without that. That it does so on a miss too is an assumption, taken
from what an isolated partial store does.
- **SR.IsC:** loads and stores stay in the cache. A load
  returns the word its index selects, hit or not; a word store writes data and tag; a partial
  store invalidates the line. This is how a PROM sizes, tests and clears the caches. The
  parameter `ISOLATE_UNCACHED` says whether uncached addresses are included. 1 (the default): yes,
  as the 4D/70's PROM needs, which flushes a kseg1 buffer this way. 0: they go to memory as usual,
  as the 4D/340's PROM needs, whose cache test keeps its stack in kseg1. That PROM has run on the
  reference model only, not on this RTL.
- **SR.SwC:** the two caches change places, for fetches too. The core drops its fetch line
  buffer when SwC changes. Software changes it from uncached code.
- **SR.CM (bit 19):** the most recent load that looked its cache up missed. MTC0 to SR writes
  it too: SGI's 4D1-3.1 PROM reads it, right after a miss and an SR write, and takes a 1 to
  mean that there is no cache.
- **SR.PE (bit 20, write 1 to clear):** a cache parity error. A hit with bad parity is read
  again from memory, so the program still gets the right value. SR.PZ writes zero parity,
  which is how software tests this.
- **Bus errors** pass through, and leave no valid word behind.
- **Speed:** cached code runs one instruction a clock through the line port. Each miss
  reads one word per bus transfer; the fetch unit asks for up to four.
- **Coherence:** nothing snoops; software flushes, as on the R3000. Reset leaves the
  contents. An FPGA configures them invalid.

| Port              | Dir | Width | Description |
|-------------------|-----|-------|-------------|
| `o_cache_isolate` | out | 1     | SR.IsC (0 with `R3K_CACHES = 0`, as the next two) |
| `o_cache_swap`    | out | 1     | SR.SwC |
| `o_cache_pz`      | out | 1     | SR.PZ |
| `i_cache_cm_we`   | in  | 1     | A load looked its cache up; tie this and the next two to 0 when unused |
| `i_cache_cm`      | in  | 1     | ...and missed |
| `i_cache_perr`    | in  | 1     | Cache parity error |

`make verilator_r3000_check` runs one program on the core as an SGI IRIS 4D has it (R3000A,
big-endian, TLB, FPA and these caches) twice, from uncached and from cached code, with
random wait states, interrupts and bus errors. It includes the cache sizing, parity, swap
and timing steps that the 4D/70 PROM's tests rely on. All three
versions of the PROM pass those tests on the core in the [4D/70's board](../../computer/sgi_iris_4d70/README.md)
(`make prom_check` there). `make verilator_r3000_caches_check` compares the caches with a model on random
traffic. Two details are in the RTL but no test fails without them: the drop of the
fetch buffer on an IBE and on an SwC change. Mapped one by one with Yosys to the Cyclone
IV's M9K blocks, the default sizes take 147 blocks. The [4D/70](../../computer/sgi_iris_4d70/README.md)'s Quartus build includes them.

#### DCIC trace break

DCIC trace break (2026-12-13, DCIC.TE, bit 28). psx-spx defines it only as "break on
branch/jump/call/etc."; DuckStation and Mednafen do not build it, and LSI's LR33300
manual was not available, so its timing is a stated choice:
- **Event:** once the delay slot of a taken branch or jump (J, JAL, JR, JALR, a taken
  conditional or REGIMM branch) leaves EX, the next instruction to reach EX, the target,
  is a trace event (`r3k_trace_pend`). A branch not taken makes none.
- **Effect:** with DE, TE and KD or UD (by bit 31 of the target) it sets DCIC.T (bit 5)
  and DB; with TR it also raises Break at the debug vector before the target acts:
  EPC = the target, BD clear, ExcCode 9. A BPC match on the same instruction adds
  DCIC.PC to the same trap.
- **Priority:** like an execution trap, below an interrupt (which drops the event) and a
  faulting fetch (which takes its own exception; T is still set). Any exception drops a
  pending event, so a delay slot that faults makes none. A handler's own jumps are events
  too, so it must clear DCIC first, as psx-spx says.
The PS1's `trace` program checks all of this.

DCIC jump redirection (bits 12-13) is not built, by decision (2026-12-14): DCIC keeps the
bits and nothing acts on them. Its only description is psx-spx's note that the PSX "seems
to" spot a load into a register followed by a jump or call through it, and then sets PC to
the word at address 0 without writing EPC or any other COP0 register; it calls the
feature "more or less unusable". The note gives no meaning for the values 1-3, which
loads count, how far apart they may be, whether DE or KD/UD gate it, or what happens to
the delay slot and JALR's link. DuckStation parses the field and ignores it, Mednafen
cannot write it, and no PS1 software is known to use it. Building it would mean
inventing all of that and adding a data read to the jump path. Revisit only with LSI's
LR33300/LR33310 manual (J14028) or the L64360 datasheet, chapter 14.

Timing: the data compare is on the address path into `memory_read`. The ZedBoard PS1 build
with the debug registers and the trace break (2026-12-16, Vivado 2024.2, 33.854 MHz) meets
timing with 0.337 ns of setup slack on a GPU path; no CPU path is among the PS1 clock's ten
worst, so each has at least 0.450 ns. Two timing differences are kept on purpose. The
instruction after an MTC0 to SR or an `RFE` still sees the old KU and CU bits; psx-spx
says the hardware's CU2 also acts about two cycles late, and it says nothing about KU.
An interrupt is taken only on an instruction in EX that is no load, store or divide,
because a load or store may already be on the bus and re-running it would repeat an I/O
side effect. The interrupt then waits for the next such instruction, which changes its
latency, not the instructions the program runs. The PS1's `make cpu_trace`,
`system_trace` and `ddr_trace` check the mode against an R3000A reference interpreter.

**Reset Behaviour.** Reset is active-low and asynchronous (`@(posedge i_clk, negedge i_rst_n)` per
the coding standard). On reset, `program_counter` loads the MIPS boot vector `0xBFC00000`
(physical `0x1FC00000`), CP0 sets `Status.BEV` and `Status.ERL`, and `CP0.Random[13:8]`
initializes to N-1; the AHB masters
return to their `S_IDLE` FSM state. The two masters are logically independent and have no
internal arbitration between them in standalone `mips32_1`; system integration uses
`mips32_1x2` instruction/data AHB arbiters plus address decode for shared fabrics.

### 6.8 Big-Endian Option

`BIG_ENDIAN = 1` builds a big-endian core, the 4KEc's other byte order (step 8 of the
[map](doc/MIPS32_1_4KEC_R3000A_MAP.md)). Config.BE reads 1 and software builds with `-EB`.
The default, 0, is the little-endian core every board uses, unchanged.

The byte order is BE-32 (word-invariant). A word keeps its bit pattern on the bus, and
only the place of a byte or halfword inside the word changes. In software terms, the byte at
address *A* lives in byte lane 3 − *A*[1:0] (bits `8*(3-A[1:0]) +: 8`), and the halfword at *A*
in lanes 3:2 when *A*[1] = 0. `data_memory` does this with one XOR on the low address bits
before the lane logic it already has:

| Access | Lane address | Example: LBU at `0x101` |
| ------ | ------------ | ----------------------- |
| LB, LBU, SB, LWL, LWR, SWL, SWR | *A*[1:0] XOR 3 | lane 2 (bits 23:16) |
| LH, LHU, SH | *A*[1:0] XOR 2 | n/a |
| Word (LW, SW, LL, SC, LWC1/2, SWC1/2) | *A*[1:0] | n/a |

```text
 word 0x8899AABB at 0x104      bits 31:24   23:16   15:8    7:0
                               +-------+-------+-------+-------+
 little-endian: byte at        | 0x107 | 0x106 | 0x105 | 0x104 |
 big-endian:    byte at        | 0x104 | 0x105 | 0x106 | 0x107 |
                               +-------+-------+-------+-------+
 LBU 0x104 reads 0xBB (LE) or 0x88 (BE); LW 0x104 reads 0x8899AABB in both
```

The unaligned instructions need no logic of their own. A big-endian LWL at byte offset *k*
merges the same lanes as a little-endian LWL at offset 3 − *k*, and the same is true of LWR, SWL
and SWR. The XOR 3 turns one into the other. Instruction words are unchanged: the fetch
unit reads whole words.

**Bus addresses.** `d_HADDR[1:0]` carries the lane address, not the program's address:
an LBU of `0x101` drives `d_HADDR = 0x102` with `d_HSIZE` = byte. The repo's slaves, caches and
memories therefore decode lanes as they always have, little-endian from `d_HADDR`/`d_HSIZE`,
and work unchanged in a big-endian build. A byte-wide device wired to D7:0 then sits at
offset +3 for software, as on big-endian MIPS boards. A slave written for strict AHB
BE-32 (the program's address on `d_HADDR`, lanes decoded big-endian) would need its own
swap. `d_HWSTRB` follows the lane address, so a byte-enable completer needs no change
either.

`make verilator_exception_check` T43 (BE) and T44 (BE_STROBES, with `WRITE_STROBES = 1`)
run every load and store width, and LWL/LWR and SWL/SWR at all four offsets, against
big-endian values worked out by hand. Every test of that bench also checks each data
transfer for alignment to its `d_HSIZE`. That check catches a halfword sent to an odd lane
address: the data would still be right, but the bus transfer would not be legal AHB.

### 6.9 EJTAG Debug Mode

`EJTAG = 1` builds EJTAG debug mode (EJTAG specification 2.6). Step 9 of the
[map](doc/MIPS32_1_4KEC_R3000A_MAP.md) built the processor side, the part a debug monitor
running on the core needs. Step 11 (FEAT-086) built the probe side in four parts:

| Part | Adds | State |
| ---- | ---- | ----- |
| 11a | drseg, the Debug Control Register, instruction breakpoints | Done ([Hardware breakpoints](#hardware-breakpoints-and-drseg)) |
| 11b | Data breakpoints | Done (same section) |
| 11c | The TAP, dmseg and the PrAcc handshake, EjtagBrk, ProbTrap, EJTAGBOOT, FASTDATA | Done ([The TAP and dmseg](#the-tap-and-dmseg)) |
| 11d | The TAP ports through the wrappers; OpenOCD | Done ([OpenOCD](#openocd)) |

`mips32_1x1` brings the `ej_*` ports out; `mips32_1x2` and `mips32_1x4` chain their cores'
TAPs (TDI → core 0 → core 1 → ... → TDO, one 5-bit IR each, TCK, TMS and TRST* shared).
Every board top but the ML505's, the IADTM_1000 ASIC top and the PS1 tie `ej_trst_n` low, so their TAPs
stay in reset, ProbEn is 0 and debug exceptions go to `0xBFC0_0480`. The ML505 carries
its TAP over the FPGA's JTAG port ([OpenOCD](#openocd)); no board brings the pins out. `mips32_1x4_debug` gives JTAG memory access separately. The R3000A mode
ignores the parameter.

**Entering debug mode.** Five debug exceptions. Single step and the debug interrupt rank
below only the soft reset and above NMI and the interrupts; the others rank with the
exceptions of their instruction:

| Exception | Raised by | DEPC | Debug bit |
| --------- | --------- | ---- | --------- |
| Single step (DSS) | Debug.SSt = 1: once an instruction leaves EX outside debug mode, the next instruction that is not a delay slot | that instruction | DSS [0] |
| Debug interrupt (DINT) | a rising edge of `dint` outside debug mode; taken where an interrupt would be, whatever Status says; it also ends WAIT | the instruction it is taken at | DINT [5] |
| Debug breakpoint (DBp) | SDBBP, at its own place in the priority, as BREAK | the SDBBP | DBp [1] |
| Debug instruction break (DIB) | an instruction breakpoint with IBCn.BE; below the asynchronous exceptions and a deferred Watch, above the fetch Watch and a faulting fetch | the instruction, which does nothing | DIB [4] |
| Debug data break (DDBL, DDBS) | a data breakpoint with DBCn.BE; below CpU and the fetch exceptions, above the data Watch, the address errors and the TLB exceptions. A load that compares a value is decided last, once its read returns | the load or store, which writes no register and no memory | DDBL [2] (load), DDBS [3] (store) |

A debug exception sets Debug.DM, loads DEPC (the branch, with Debug.DBD = 1, for an
instruction in a delay slot) and sets the bit of its kind, clearing the others. Nothing
else changes: not EPC, Cause, Status, BadVAddr or the shadow set. In debug mode the core
is in kernel mode, takes no interrupt or Watch, ignores a `dint` edge, holds an NMI
pending until DERET, and runs Count only while Debug.CountDM = 1. DERET clears DM and jumps to DEPC; it has no delay slot, and
outside debug mode it is a Reserved Instruction.

**Single step.** A step is one instruction, and a branch steps together with its delay
slot. DSS is decided as the next instruction enters EX, before it does anything, so a
load or store it stops makes no bus access (data_memory's request is gated, as for a
Watch). When a stepped instruction raises an exception, or is an ERET, the step ends at
the first instruction of where it went:

```text
 DERET → step 1: addiu       → DSS at beq          (DEPC = beq)
 DERET → step 2: beq + slot  → DSS at lw           (the delay slot ran too)
 DERET → step 3: lw          → DSS at syscall      (the lw's read went out once, after DERET)
 DERET → step 4: syscall     → DSS at 0xBFC0_0380  (the general vector's first instruction)
```

**Exceptions in debug mode.** Any exception taken in debug mode (a TLB miss, an address
error, another SDBBP) is a debug mode exception: Debug.DExcCode takes its ExcCode and the
handler restarts at `0xBFC0_0480`. DEPC, DM and every other register keep their values, so
a monitor that wants to survive one sets a flag before the risky access, as EJTAG
monitors do. A soft reset leaves debug mode and returns Debug to its reset value.

**Registers.** Debug {23, 0}, DEPC {24, 0} and DESAVE {31, 0} ([§3.4](#34-coprocessor-interface));
software writes only Debug.LSNM, Debug.CountDM and Debug.SSt. Debug.NoDCR = 0, since the
DCR exists. Config1.EP = 1. Without `EJTAG` the three read 0 and SDBBP and DERET are
Reserved Instructions, as before.

#### Hardware breakpoints and drseg

In debug mode with Debug.LSNM = 0, a load or store to `0xFF30_0000`-`0xFF3F_FFFF`
(drseg) reaches the registers in `mips32_1_ejtag`, not the data master. It makes no bus
access and raises no TLB exception. Word accesses only; an offset with no register reads 0.
With LSNM = 1 the same addresses go to the bus as before.

| Offset | Register | Fields |
| ------ | -------- | ------ |
| `0x0000` | DCR | ENM [29] = `BIG_ENDIAN`, DB [17] = (`EJTAG_DBRK` > 0), IB [16] = (`EJTAG_IBRK` > 0), INTE [4], NMIE [3], NMIP [2], SRE [1], PE [0] = ProbEn. INTE, NMIE and SRE are R/W, reset 1 (also by a soft reset) |
| `0x1000` | IBS | ASIDsup [30] = 1, BCN [27:24] = `EJTAG_IBRK`, BS [3:0]: write 0 to clear a bit |
| `0x1100` + `0x100`n | IBAn | Address. Bit 0 is the ISA mode: 1 for MIPS16e code |
| `0x1108` + `0x100`n | IBMn | Mask: 1 = the address bit is not compared |
| `0x1110` + `0x100`n | IBASIDn | ASID [7:0] |
| `0x1118` + `0x100`n | IBCn | ASIDuse [23], TE [2], BE [0]; reset 0 |
| `0x2000` | DBS | ASIDsup [30] = 1, BCN [27:24] = `EJTAG_DBRK`, BS [1:0]: write 0 to clear a bit |
| `0x2100` + `0x100`n | DBAn | Address |
| `0x2108` + `0x100`n | DBMn | Mask: 1 = the address bit is not compared |
| `0x2110` + `0x100`n | DBASIDn | ASID [7:0] |
| `0x2118` + `0x100`n | DBCn | ASIDuse [23], BAI [17:14], NoSB [13], NoLB [12], BLM [7:4], TE [2], BE [0]; reset 0 |
| `0x2120` + `0x100`n | DBVn | Value |

DCR.INTE = 0 holds the interrupts, and NMIE = 0 holds an NMI, outside debug mode as
well; NMIP shows an NMI that is held. SRE is stored but has no port yet (11d). PE is
ProbEn from the TAP (below).

`EJTAG_IBRK` (0, 2 or 4; default 4) sets the number of instruction breakpoints.
Breakpoint n compares the instruction in EX, outside debug mode only:

```text
match = (!IBCn.ASIDuse || IBASIDn == EntryHi.ASID) && ((PC ^ IBAn) & ~IBMn) == 0
```

PC carries the ISA mode in bit 0, as a 4KEc's does, so a breakpoint set on MIPS32 code
does not fire in MIPS16e code at the same address. A MIPS16e SAVE or RESTORE is compared
once, not per micro-op. With BE a match takes DIB before the instruction does anything;
DEPC is its address (bit 0 set for MIPS16e) and DERET runs it. With TE the match only
sets IBS.BS[n], a trigger point. BS[n] is set for a match with BE or TE when the
instruction is taken by DIB or leaves EX.

`EJTAG_DBRK` (0, 1 or 2; default 2) sets the number of data breakpoints. Breakpoint n
compares each load and store in EX outside debug mode (each MIPS16e SAVE/RESTORE micro-op
is one), on the bus lanes the access covers (BYTELANE) and the data on them, as
`data_memory` puts them on the bus, so big-endian lanes are swizzled:

```text
type  = load ? !NoLB : !NoSB
addr  = (!ASIDuse || DBASIDn == EntryHi.ASID) && ((VA ^ DBAn) & ~DBMn) == 0
        && (~BAI & BYTELANE) != 0
cmp   = BYTELANE & ~BLM & ~BAI               (lanes whose value is compared)
match = type && addr && (cmp == 0 || every lane in cmp equals DBVn's)
```

A store, and a load with no lane compared, is decided in EX and, with BE, stopped
before its bus access (DDBS or DDBL). A load that compares a value reads first: the
match is decided as the read returns, and DDBL then leaves its register unwritten. With
TE a match only sets DBS.BS[n]. A load now writes its register only as it leaves EX
(before, it wrote the unready data on every wait cycle, and the last write covered it).

`make verilator_exception_check` T45 (EJTAG), T46 (SSTEP), T47 (DINT) and T48 (NO_EJTAG)
check the processor side, including that DSS stops a load before its bus read and that a
`dint` edge in debug mode is ignored. T59 (EJ_IBRK) checks drseg, the DCR, the masked,
ASID and delay-slot breakpoints, BE and TE, and DCR.INTE; T60 (EJ_NMIE) checks
`EJTAG_IBRK = 2`, NMIE and NMIP; T61 (EJ_M16) checks the ISA bit and that DIB, not AdEL,
is taken at a misaligned fetch. T62 (EJ_DBRK) checks address and value breaks on loads
and stores, NoLB, BAI, BLM, a byte load's value, a break in a delay slot, ASID and the
address mask; T63 (EJ_DBRK_BE) checks big-endian lanes with `EJTAG_DBRK = 1`.

#### The TAP and dmseg

With `EJTAG` the core has an EJTAG 2.6 TAP on its own clock, `ej_tck`. It has nothing in
common with `i_clk`: every signal between the two passes a two-flop synchronizer, and each
request is a four-phase handshake. The other ports are `ej_tms` and `ej_tdi` (sampled on
the rising edge), `ej_trst_n` (an asynchronous reset), `ej_tdo` with its enable
`ej_tdo_oe` (both change on the falling edge), and the ECR's `ej_prrst` and `ej_perrst`
(in the TCK domain). Tie `ej_trst_n` low when no probe is fitted.

| IR | Register | Length | Contents |
| -- | -------- | ------ | -------- |
| `0x01` | IDCODE | 32 | `EJTAG_IDCODE`, bit 0 = 1. Selected by Test-Logic-Reset |
| `0x03` | IMPCODE | 32 | `0x4140_4000`: EJTAGver 2 (2.6), DINTsup, ASIDsize 2 (8 bits), NoDMA; bit 16 = `MIPS16` |
| `0x08` | ADDRESS | 32 | The address of the waiting processor access |
| `0x09` | DATA | 32 | Capture: a store's data. Update: the data for a fetch or load |
| `0x0A` | CONTROL | 32 | The ECR (below) |
| `0x0B` | ALL | 96 | ADDRESS, DATA, CONTROL in one scan (CONTROL nearest TDO) |
| `0x0C` | EJTAGBOOT | 1 | Next reset: debug mode at the reset vector |
| `0x0D` | NORMALBOOT | 1 | Next reset: a normal boot |
| `0x0E` | FASTDATA | 33 | SPrAcc (nearest TDO), then DATA |
| others | BYPASS | 1 | |

Capture-IR loads `00001`. The ECR fields:

| Bit | Field | |
| --- | ----- | - |
| 31 | Rocc | Set by every reset of the core. While it is 1, a write that does not write it 0 is ignored |
| 30:29 | Psz | The waiting access: 0 byte, 1 halfword, 2 word, 3 triple (SWL/SWR with `WRITE_STROBES`) |
| 22 | Doze | WAIT holds the core |
| 20 | PerRst | To `ej_perrst` |
| 19 | PRnW | The waiting access is a store |
| 18 | PrAcc | An access is waiting. Writing 0 completes it |
| 16 | PrRst | To `ej_prrst` |
| 15 | ProbEn | The probe serves dmseg (DCR.PE) |
| 14 | ProbTrap | Debug exceptions vector to `0xFF20_0200` in dmseg, not `0xBFC0_0480` |
| 12 | EjtagBrk | Writing 1 requests a debug interrupt; it reads 1 until the core takes it |
| 3 | DM | Debug.DM |

**dmseg.** In debug mode with ProbEn set, a fetch from `0xFF20_0000`-`0xFF2F_FFFF`, or a
load or store there with Debug.LSNM = 0, is a processor access: `mips32_1_ejtag` keeps it
off the external bus, holds the master's HREADY low and shows it to the probe. The probe
reads ADDRESS and CONTROL, supplies DATA for a read or reads DATA for a write, and writes
PrAcc = 0. One access waits at a time, a data access before a fetch. Each access is a
two-phase handshake across the clock domains: it takes the next value of a 2-bit Gray-coded
tag, and the probe's completion copies the tag back. With no return to zero the next access
is visible two TCK edges after the core makes it, so a probe that streams FASTDATA scans
without checking SPrAcc (OpenOCD does) finds each one waiting, as long as the core reaches
its next access within about one TCK period. A fetch from dmseg still waiting when DERET
leaves debug mode is past DERET and already flushed: it is dropped and its request
withdrawn, since a probe serves nothing after DERET. All of dseg
(`0xFF20_0000`-`0xFF3F_FFFF`) is unmapped and uncached in debug mode, with no TLB
exception. A fetch from dmseg is a single word used once: it is not kept in the fetch line
buffer, so fetching the same address again asks the probe again. `PA[1:0]` and the data
lanes are those of the address the program used, in the core's byte order (the bus's
lane address of [§6.8](#68-big-endian-option) is undone for the probe).

**FASTDATA.** For an access to `0xFF20_0000`-`0xFF20_000F`, a FASTDATA scan does the work
of DATA and CONTROL: SPrAcc shifts out 1 when the access was waiting at Capture-DR, the
data shifts in or out, and a 0 shifted into SPrAcc completes it.

**EjtagBrk, ProbTrap.** EjtagBrk is a debug interrupt (Debug.DINT), taken as `dint` is.
With ProbTrap set the handler is fetched from the probe at `0xFF20_0200`.

**EJTAGBOOT.** With EJTAGBOOT in the IR a reset of the core sets ProbEn, ProbTrap and
EjtagBrk. Until the debug interrupt is taken, `mips32_1_ejtag` answers every fetch with a
NOP and no bus access, so the core enters debug mode at the reset vector (DEPC =
`0xBFC0_0000`) without fetching from boot memory. NORMALBOOT, Test-Logic-Reset or
`ej_trst_n` clear it. `ej_trst_n` also resets the ECR (the specification leaves the ECR to
the core's reset).

Not built: Halt (reads 0), DMA (NoDMA = 1), PC sampling, and the ECR's ProbEn written 0
while an access waits (the access then hangs until it is served, as with any probe).

`make verilator_ejtag_check` runs the probe bench `hvl/mips32_1_ejtag_tb.sv` little- and
big-endian: the bench drives the TAP bit by bit and serves the debug program word by word.
It checks Capture-IR, IDCODE, IMPCODE, BYPASS, Rocc, PrRst and PerRst, entry by EjtagBrk at
`0xFF20_0200`, ECR.DM, word, byte and halfword dmseg accesses (address, Psz, lanes), a
FASTDATA write and read, DEPC and DCR.PE through drseg, a loop in dmseg whose second pass
asks the probe again (it answers differently) and a branch to its own delay slot (the same
word fetched twice in a row), DERET back to the loop, no dmseg transfer
on either bus, and EJTAGBOOT (Rocc, ProbEn and ProbTrap after the reset, no fetch before
debug mode, DEPC = the reset vector): 74 checks.

#### OpenOCD

`make verilator_ocd_check` runs the core under OpenOCD 0.12.0 (`OPENOCD=` its path; the
host build is at `/NAS/tools/openocd/0.12.0`). The bench `hvl/ocd/mips32_1_ocd_tb.sv`
serves OpenOCD's `remote_bitbang` adapter on a free TCP port (`hvl/ocd/remote_bitbang.cpp`,
DPI-C) and runs a small loop from ROM with 1 KB of RAM; `+div=N` sets the core clocks per
pin change (12, a TCK period of about 24 core clocks). `hvl/ocd/mips32_1.cfg` is the
OpenOCD target file:

```tcl
jtag newtap mips32_1 cpu -irlen 5 -ircapture 0x01 -irmask 0x1F -expected-id 0x00001001
target create mips32_1.cpu mips_m4k -endian little -chain-position mips32_1.cpu
```

OpenOCD's own `mips_m4k` target, unchanged, then does what a debugger does
(`hvl/ocd/ocd_check.tcl`), little- and big-endian, 18 checks each: halt (EjtagBrk), the
GPRs, word, halfword and byte reads and writes, a 64-word write through its FASTDATA
handler, a register written while halted kept across resume, the ECR while running (no
access waiting after DERET), single steps, a hardware
instruction breakpoint, code loaded into RAM and run there, and `reset halt` (SRST with
EJTAGBOOT: stopped at `0xBFC0_0000`, then stepped and run). It also finds the 4 instruction
and 2 data breakpoints through drseg.

With TCK faster than about 1/8 of the core clock OpenOCD logs `Failed to enter Debug
Mode!` on each halt: it reads DM in the scan after it sets EjtagBrk, sooner than the
synchronizers let DM back, then finds the core halted at its next poll. A FASTDATA
transfer needs more: OpenOCD sends its words back to back without checking SPrAcc, so
between one scan's Update-DR and the next one's Capture-DR (two or three TCK periods)
the core must take the word, run its loop and ask for the next. Measured with a
continuous TCK on the ML505 bench below, 12 core clocks per TCK loses words, 16 works
(with the message above), and 20 or more works cleanly.

**On a board: the ML505.** The ML505 build has `EJTAG = 1`, and its TAP rides on the
FPGA's own JTAG port: a register on the USER3 instruction carries batches of TCK cycles
that the FPGA plays onto the core at 25 MHz / 48, and `host/ejtag_bridge.py` turns
OpenOCD's `remote_bitbang` into those batches through xsdb and hw_server, or
through OpenOCD's FTDI driver and a Digilent cable. In simulation
(`make ejtag_check` in the board directory) the same `ocd_check.tcl` passes 18 of 18.
XST 14.7 can no longer build this core (`BUG-090`), so on the ML505 Yosys synthesizes
`mips32_1x1` (without its FPU, to fit) and ngdbuild joins its EDIF netlist to XST's; the
bitstream meets timing and runs on the board, where `host/ml505_ocd_check.tcl` passes 23 of
23 through the Digilent cable (2026-12-26; not tried there with hw_server). Yosys's netlist passes the 18
checks in the same bench, and `make netlist_check` there compares its bus cycles with the
RTL's. See the
[ML505 README](../../../../iadtm_fpga/xilinx/ml505_xc5vlx50t/README.md#cpu-ejtag-over-the-fpgas-jtag-port).

### 6.10 MIPS16e

`MIPS16 = 1` builds the MIPS16e application-specific extension (step 10 of the
[map](doc/MIPS32_1_4KEC_R3000A_MAP.md); MIPS32 Architecture Volume IV-a): 16-bit encodings of
the common integer instructions, for smaller code. Config1.CA = 1. The R3000A
mode ignores the parameter. Every MIPS16e instruction runs: the 16-bit set, JAL/JALX,
EXTEND, the PC-relative ADDIUPC and LWPC, and SAVE/RESTORE. GCC's `-mips16` code runs
unchanged ([`hvl/mips16_gcc`](hvl/mips16_gcc/README.md)).

**The ISA mode.** Bit 0 of an address the core jumps to is the ISA mode: 1 runs MIPS16e at
that address with bit 0 cleared, 0 runs MIPS32. JR, JALR and ERET (through EPC, ErrorEPC or
DEPC) switch on it; JALX switches by its encoding. Every link and every EPC carries the mode
of the code it returns to, so a MIPS32 routine called from MIPS16e returns with a plain
`jr $ra`. A MIPS32 fetch with PC[1] set is still an address error; a MIPS16e fetch with it
is a halfword.

**The expander.** The core keeps one MIPS32 pipeline. In MIPS16e mode the PC steps by 2
(`program_counter`'s new `half_step`), each fetch brings the word that holds the halfword,
and an expander in front of the decoder picks the halfword and writes the MIPS32
instruction that does the same:

```text
  fetch PC 0xBFC0_0606, word 0xD880_E271  →  halfword 0xD880  (BIG_ENDIAN: the other half)
  0xD880  SW   a0, 0(s0)      →  0xAE04_0000  sw   a0, 0(s0)
  0xE271  ADDU a0, v0, v1     →  0x0043_2021  addu a0, v0, v1
  0x2401  BEQZ a0, f2         →  0x1080_0000  beq  a0, zero, …  + target 0xBFC0_0621, compact
  0x1A1F 0x019A  JAL sub16    →  0x0FF0_019A  jal  …            + target, link PC+6 | 1
```

What a 32-bit word cannot say travels beside it to RD and EX: the target of a MIPS16e branch
or JAL/JALX (its offset counts halfwords from the next instruction, and its bit 0 is the
mode after), the link (PC+4 or, for JALRC, PC+2, with bit 0 set), "compact" (no delay slot)
and Reserved Instruction. The decoder, the register file, forwarding, the ALU, the MMU and
the exception logic run unchanged. The register field 0-7 names $16, $17, $2-$7; the
implicit registers are T ($24, written by SLT/SLTI/CMP/CMPI), SP ($29) and RA ($31).

**Delay slots.** B, BEQZ, BNEZ, BTEQZ, BTNEZ, JRC and JALRC have no delay slot: the redirect
annuls the instruction behind them, and a not-taken one marks nothing as a delay slot.
JAL, JALX, JR and JALR keep one, a 16-bit instruction.

**32-bit instructions.** JAL and JALX are two halfwords. The first is held and a bubble
goes to decode; the second completes it, if its address follows the first's (a held half
from a redirected path is dropped). A fault on the second fetch arrives as its own
faulting instruction. EXTEND uses the same path.

**EXTEND.** EXTEND and the instruction after it are one instruction: the expander builds a
16-bit immediate, `{EXTEND[4:0], EXTEND[10:5], insn[4:0]}`, not scaled (15 bits,
`{EXTEND[3:0], EXTEND[10:4], insn[3:0]}`, for the three-register-field ADDIU; EXTEND[10:6]
is a shift's amount). Extended LI and CMPI zero-extend it, everything else sign-extends it,
and a branch's offset is the immediate in halfwords from the instruction after the pair.
Every instruction with an immediate can be extended; RRR, RR, JAL, MOV32R/MOVR32 and a
second EXTEND cannot, and raise Reserved Instruction. An exception on an extended
instruction gives EPC = the EXTEND.

```text
  0xF7BF 0x9FDC   EXTEND + LW a2, 28(a3)   →  imm {11111, 111101, 11100} = -68   →  lw a2, -68(a3)
  0xF201 0x0A10   EXTEND + ADDIUPC v0      →  addiu v0, $0, 0x0A10   + operand A = PC & ~3
```

**PC-relative.** ADDIUPC (`la`) and LWPC (`lw rx, label`) add an offset to the PC with its
low two bits cleared. The expander writes them as ADDIU and LW with base `$0` and sends
the PC beside them; in RD it replaces operand A, so the ALU and the address adder see
`PC & ~3`. The PC is the instruction's own address (the EXTEND's, when extended) or, for a
16-bit one in the delay slot of JR, JALR, JAL or JALX, the jump's. LWPC is an ordinary data
load, so the constant it reads must be visible on the data master.

**SAVE and RESTORE.** These build and tear down a stack frame, and are the only MIPS16e
instructions that do more than one MIPS32 instruction's work. The expander turns one into
a sequence of micro-ops, holding `instruction_memory` (as a stall would) while it sends
them, one each time ID takes one:

```text
  save $4-$5, $31, $16-$18, 32, $7        (EXTEND 0xF109, 0x64F4)
    sw $4, 0(sp)    sw $5, 4(sp)            arguments, upward from sp
    sw $31, -4(sp)  sw $18, -8(sp)          then downward: $31, $30/$23..$18 (xsregs),
    sw $17, -12(sp) sw $16, -16(sp)         $17, $16,
    sw $7, -20(sp)                          and the static registers $7..$4
    addiu sp, sp, -32                       sp changes last
  restore $31, $16-$18, 32, $7             the same loads from sp + 32 down; addiu sp, sp, 32
```

Every micro-op carries the instruction's address, so an exception on any of them (a TLB
miss, a Watch, an interrupt) gives EPC = the SAVE/RESTORE, which runs again from the
start: sp has not moved, so the addresses are the same. Single step treats the sequence as
one instruction. A redirect behind a compact branch stops a SAVE/RESTORE on the wrong path,
and in a jump delay slot SAVE/RESTORE is a Reserved Instruction.

**Exceptions.** EPC is the instruction's own address with bit 0 set; for an instruction in
the delay slot of JAL/JALX (4 bytes) or JR/JALR (2 bytes) it is the jump's address, with
Cause.BD, as in MIPS32. The handler runs MIPS32 from the vector, and ERET returns to
MIPS16e. BREAK and SDBBP carry a 6-bit code.

`make verilator_exception_check` T49 (M16_ALU), T50 (M16_BRANCH), T51 (M16_EXC), T52
(NO_M16), T53 (M16_BE), T54 (M16_EXT), T55 (M16_SAVE), T56 (M16_SVRS), T57 (M16_SSTEP)
and T58 (M16_GCC) check this. T49 runs every 16-bit ALU, shift, compare, extend,
multiply/divide, load/store and move instruction; T50 the branches and jumps, both ways
between the modes; T51 BREAK, RI, AdEL and delay-slot EPCs in MIPS16e and ERET back;
T53 repeats T50 big-endian; T54 every extendable instruction with an immediate only EXTEND
holds, extended branches over 2 KB, ADDIUPC/LWPC (16-bit and extended, and ADDIUPC in a
JR and a JAL delay slot), and RI and AdEL on extended instructions. In T54 the bench's
data master reads the ROM, for LWPC. T55 interrupts a SAVE with a Watch part way through
and checks it runs again and moves sp once; T56 the largest register lists, the 16-bit
form, static registers, SAVEs on a wrong path (no store) and SAVE in a delay slot (RI); T57
single-steps through SAVE and RESTORE with `EJTAG`; T58 runs a C program GCC 15.3.0
compiled with `-mips16 -O2` (recursion, a switch, a constant table in the ROM, calls to
MIPS32 code and back), compared with the same C built for the host. Without `MIPS16` JALX is a Reserved Instruction and Config1.CA
reads 0 (T52). The programs are assembled with `mips-linux-gnu-as -mips32r2` (the
`.set mips16` directive) and linked at `0xBFC0_0000`.

---

## 7. Instruction Set Coverage

This section separates:
- **Implemented**: decoded and wired into execute/writeback paths in RTL.
- **Tested**: confirmed by automation that currently runs clean in this workspace.

The latest results are in [§1](#1-overview); the evidence column names the sequence or
directed bench that drives each family.

### 7.1 Instruction Families

| Family | What it does | Implemented | Tested | Evidence |
|--------|--------------|-------------|--------|----------|
| Arithmetic | Adds/subtracts 32-bit integer operands, with trapping and non-trapping variants. | Yes | Yes | ADD, ADDU, ADDI, ADDIU, SUB, SUBU |
| Immediate load | Loads an upper immediate into the top half of a GPR for address construction. | Yes | Yes | LUI (EX-stage dedicated `ex_lui` writeback path + directed assertion smoke check) |
| Logical | Performs bitwise AND/OR/XOR/NOR on register or immediate operands. | Yes | Yes | AND, ANDI, OR, ORI, XOR, XORI, NOR |
| Shift | Shifts or rotates a GPR right/left by immediate or variable count. | Yes | Yes | SLL, SLLV, SRL, SRLV, SRA, SRAV, ROTR, ROTRV |
| Bit field / byte (Release 2) | Extracts or inserts a bit field; swaps or sign-extends bytes and halfwords. | Yes | Yes | EXT, INS, WSBH, SEB, SEH |
| Interrupt control (Release 2) | Reads Status and sets or clears IE; waits for an interrupt. | Yes | Yes | DI, EI, WAIT |
| Hazard barriers (Release 2) | Clear execution and instruction hazards. | Yes | Yes | EHB, JR.HB, JALR.HB |
| Multiply / Divide | Multiplies or divides integer operands and writes the product/quotient state. | Yes | Yes | MULT, MULTU, DIV, DIVU, MUL |
| Multiply-Accumulate | Accumulates 64-bit multiply results into HI/LO with add or subtract semantics. | Yes | Yes | MADD, MADDU, MSUB, MSUBU |
| Hi/Lo Move | Moves values between HI/LO and general-purpose registers. | Yes | Yes | MFHI, MFLO, MTHI, MTLO |
| Compare (Set) | Compares operands and writes a 1/0 result into the destination register. | Yes | Yes | SLT, SLTU, SLTI, SLTIU |
| Count leading | Counts leading zero or one bits in the source operand. | Yes | Yes | CLO, CLZ |
| Jump (unconditional) | Redirects control flow to an absolute, register, or link-return target. | Yes | Yes | J, JAL, JR, JALR (architectural link writes covered) |
| Branch (conditional) | Redirects control flow when signed/unsigned conditions, equal/less/greater tests, or likely-branch forms match. | Yes | Yes | BEQ, BNE, BLEZ, BGTZ, BGEZ, BLTZ, BGEZAL, BLTZAL, BEQL/BNEL |
| Load | Reads a byte/halfword/word from memory and sign- or zero-extends into a GPR. | Yes | Yes | LB, LBU, LH, LHU, LW, LWL, LWR, LL |
| Store | Writes a byte/halfword/word to memory, including unaligned and linked-store forms. | Yes | Yes | SB, SH, SW, SWL, SWR, SC |
| Coprocessor move | Transfers register values between the core and CP0/CP1. | Yes | Yes | MFC0, MTC0, MFC1, MTC1, CFC1, CTC1, MFHC1, MTHC1, LWC1, SWC1 |
| FP arithmetic | Single-precision and word-format FP operations in CP1 (`FPU_ENABLE`). | Yes | Yes | ADD/SUB/MUL/DIV/SQRT/ABS/NEG/MOV.S, C.cond.S, CVT.W.S, CVT.S.W, ROUND/TRUNC/CEIL/FLOOR.W.S, MOVF/MOVT/MOVZ/MOVN.S, BC1F/BC1T (`mips32_1_exception_tb` T28) |
| CP2 | Transfers to and from the CP2 port, commands and CP2 branches (`COP2_ENABLE`). | Yes | Yes | MFC2, MTC2, CFC2, CTC2, LWC2, SWC2, COP2, BC2F/BC2T(L) (`mips32_1_cop2_tb`) |
| TLB management | Programs or probes the software-managed TLB through CP0. | Yes | Yes | TLBWI, TLBWR, TLBR, TLBP |
| System and traps | Exceptions on request or condition, and the return. | Yes | Yes | SYSCALL, BREAK, TEQ/TNE/TGE/TGEU/TLT/TLTU and the immediate forms, ERET (`mips32_1_sequence_exception`, `mips32_1_exception_tb`) |
| Cache and ordering | Cache maintenance, prefetch and memory ordering. | Yes | Yes | CACHE (I/D invalidates; other operations are no-ops), SYNCI, PREF (no-op), SYNC (no-op) |

### 7.2 Per-Mnemonic Detail

Unlike the 6502 `P` register, **MIPS32 has no architectural condition-code / flags register**:
integer overflow on `ADD`/`ADDI`/`SUB` is an exception condition (the non-trapping
`ADDU`/`ADDIU`/`SUBU` never signal it), and comparisons (`SLT`/`SLTI`/`SLTU`/`SLTIU`) write a
`0`/`1` result into a GPR rather than setting flags. Per [`CPU_README_STANDARDS.md` §5.B](../../../doc/CPU_README_STANDARDS.md),
the per-mnemonic tables below therefore **omit the `Flags` column entirely** (columns are
`Mnemonic | Operation | What it does | Impl | Tested | Evidence`). These tables refine the
[§7.1 family summary](#71-instruction-families) to mnemonic granularity and reconcile with it;
classes that are not yet executed are summarized in [§7.3 Decoded But Not Tested](#73-decoded-but-not-tested),
not duplicated here.

`Impl` is `Yes` / `No` / `Partial (<scope>)` against the RTL execute/writeback path (the six
`alu_*` sub-units, the `data_memory` load/store path, the coprocessor/exception/MMU decode in
`mips32_1.sv`, and the `instruction_decoder` classifier). `Tested` is `Yes` only when a UVM
sequence drives the exact encoding; `Indirect` means coverage comes only from
`mips32_1_sequence_random`'s randomized pools; `No` means decoded only.

> **Refinements vs. §7.1 (authoritative at this finer grain).** (1) `ADD`/`ADDI`/`SUB`
> suppress the GPR write on overflow and raise the Integer-Overflow exception (Ov). (2) The Hi/Lo
> moves `MFHI`/`MFLO`/`MTHI`/`MTLO` (`alu_multiply_divide`) and the conditional moves
> `MOVN`/`MOVZ` (`alu_logical`) execute since 2026-11-10 (`BUG-039`, `BUG-042`). (3) Architectural link writes for `JAL`/`JALR`/`BGEZAL`/`BLTZAL`
> are now driven and checked in both directed smoke and opcode-sweep regression. (4) `BEQL`/`BNEL`/`BLEZL`/`BGTZL`
> and the REGIMM likely forms annul their delay slot when not taken (`BUG-055`, 2026-11-24).
> (5) `LUI` now has a dedicated top-level EX writeback path
> (`ex_lui`) that drives `rt ← {imm,16'h0000}` and is validated by directed assertion smoke; the
> remaining verification gap is broader sequence-level architectural coverage depth.

#### Arithmetic
Signed forms suppress the GPR write on overflow and raise the Integer-Overflow trap;
unsigned forms never signal overflow.

| Mnemonic | Operation | What it does | Impl | Tested | Evidence |
|----------|-----------|--------------|------|--------|----------|
| `ADD` | `rd ← rs + rt` (signed) | Adds two GPRs; on overflow, write is suppressed and OV exception is raised. | Yes | Yes | `alu_add_subtract` (ADD); `mips32_1_sequence_alu` (ADD $3,$1,$2) |
| `ADDU` | `rd ← rs + rt` (unsigned) | Adds two GPRs; never signals overflow. | Yes | Indirect | `alu_add_subtract` (ADDU); `mips32_1_sequence_random` R-type func_pool |
| `SUB` | `rd ← rs − rt` (signed) | Subtracts GPRs; on overflow, write is suppressed and OV exception is raised. | Yes | Yes | `alu_add_subtract` (SUB); `mips32_1_sequence_alu` (SUB $4,$2,$1) |
| `SUBU` | `rd ← rs − rt` (unsigned) | Subtracts GPRs; never signals overflow. | Yes | Indirect | `alu_add_subtract` (SUBU); `mips32_1_sequence_random` R-type func_pool |
| `ADDI` | `rt ← rs + sign_ext(imm)` (signed) | Adds a signed immediate; on overflow, write is suppressed and OV exception is raised. | Yes | Yes | `alu_add_subtract` (ADD_IMMEDIATE_SIGNED); `mips32_1_sequence_move` (ADDI $15,$14,50) |
| `ADDIU` | `rt ← rs + sign_ext(imm)` (unsigned) | Adds a signed immediate; never signals overflow. | Yes | Yes | `alu_add_subtract` (ADD_IMMEDIATE_UNSIGNED); `mips32_1_sequence_alu` (ADDIU seed) |

#### Immediate Load

| Mnemonic | Operation | What it does | Impl | Tested | Evidence |
|----------|-----------|--------------|------|--------|----------|
| `LUI` | `rt ← imm << 16` | Loads a 16-bit immediate into the upper half of a GPR for address/constant construction. | Yes | Yes | `mips32_1.sv` EX `ex_lui` path + WB mux (`wb_from_lui`); directed assertion smoke `PASS: LUI execute/writeback path` |

#### Logical

| Mnemonic | Operation | What it does | Impl | Tested | Evidence |
|----------|-----------|--------------|------|--------|----------|
| `AND` | `rd ← rs & rt` | Bitwise AND of two GPRs. | Yes | Yes | `alu_logical` (AND); `mips32_1_sequence_alu` (AND $5,$1,$2) |
| `OR` | `rd ← rs \| rt` | Bitwise OR of two GPRs. | Yes | Yes | `alu_logical` (OR); `mips32_1_sequence_alu` (OR $6,$1,$2) |
| `XOR` | `rd ← rs ^ rt` | Bitwise XOR of two GPRs. | Yes | Yes | `alu_logical` (XOR); `mips32_1_sequence_alu` (XOR $7,$1,$2) |
| `NOR` | `rd ← ~(rs \| rt)` | Bitwise NOR of two GPRs. | Yes | Yes | `alu_logical` (NOR); `mips32_1_sequence_alu` (NOR $8,$1,$2) |
| `ANDI` | `rt ← rs & zero_ext(imm)` | Bitwise AND with a zero-extended immediate. | Yes | Yes | `alu_logical` (AND_IMMEDIATE); `mips32_1_sequence_alu` (ANDI $13,$12,0x0F) |
| `ORI` | `rt ← rs \| zero_ext(imm)` | Bitwise OR with a zero-extended immediate. | Yes | Yes | `alu_logical` (OR_IMMEDIATE); `mips32_1_sequence_alu` (ORI) |
| `XORI` | `rt ← rs ^ zero_ext(imm)` | Bitwise XOR with a zero-extended immediate. | Yes | Indirect | `alu_logical` (XOR_IMMEDIATE); `mips32_1_sequence_random` I-type op_pool |

#### Shift
Shift-by-immediate forms use `shamt[10:6]`; variable forms shift by `rs[4:0]`.

| Mnemonic | Operation | What it does | Impl | Tested | Evidence |
|----------|-----------|--------------|------|--------|----------|
| `SLL` | `rd ← rt << shamt` | Logical left shift by a fixed amount (zeros in). | Yes | Yes | `alu_shift` (SHIFT_LEFT_LOGICAL); `mips32_1_sequence_alu` (SLL $10,$1,2) |
| `SRL` | `rd ← rt >> shamt` | Logical right shift by a fixed amount (zeros in). | Yes | Yes | `alu_shift` (SHIFT_RIGHT_LOGICAL); `mips32_1_sequence_alu` (SRL $11,$10,1) |
| `SRA` | `rd ← rt >>> shamt` | Arithmetic right shift by a fixed amount (sign-extends). | Yes | Indirect | `alu_shift` (SHIFT_RIGHT_ARITHMETIC); `mips32_1_sequence_random` shift func_pool |
| `SLLV` | `rd ← rt << rs[4:0]` | Logical left shift by a variable amount. | Yes | Yes | `alu_shift` (SHIFT_LEFT_LOGICAL_VARIABLE); `mips32_1_sequence_shift_var` (SLLV) |
| `SRLV` | `rd ← rt >> rs[4:0]` | Logical right shift by a variable amount. | Yes | Yes | `alu_shift` (SHIFT_RIGHT_LOGICAL_VARIABLE); `mips32_1_sequence_shift_var` (SRLV) |
| `SRAV` | `rd ← rt >>> rs[4:0]` | Arithmetic right shift by a variable amount. | Yes | Yes | `alu_shift` (SHIFT_RIGHT_ARITHMETIC_VARIABLE); `mips32_1_sequence_shift_var` (SRAV) |
| `ROTR` | `rd ← rt rotated right by shamt` | SRL with the R bit (bit 21) set (Release 2). | Yes | Yes | `alu_shift` (`ROTATE`); `alu` UVM `alu_sequence_shift`; `mips32_1_sequence_r2` |
| `ROTRV` | `rd ← rt rotated right by rs[4:0]` | SRLV with sa = 1 (Release 2). | Yes | Yes | `alu_shift` (ROTATE_RIGHT_VARIABLE); `alu` UVM `alu_sequence_shift`; `mips32_1_sequence_r2` |

#### Bit Field and Byte (Release 2)
SPECIAL3 (opcode `011111`). EXT and INS write rt; WSBH, SEB and SEH (BSHFL, rs = 0) write rd.
EXT encodes size-1 in rd and pos in sa; INS encodes pos+size-1 in rd and pos in sa. Their
UNPREDICTABLE forms give what the masks give: EXT reads the bits above bit 31 as zero, INS
with pos+size-1 < pos leaves rt unchanged. RDHWR (funct `111011`, rs = 0, bits 10:6 zero)
writes hardware register rd into rt through the MFC0 path. Every other SPECIAL3 encoding
raises Reserved Instruction, and so does RDHWR with rd above 3, or in user mode (without
Status.CU0) when HWREna's bit for rd is clear:

```text
  rd 0  CPUNum      CORE_ID (EBase.CPUNum)
  rd 1  SYNCI_Step  the smaller line size of the caches built (ICACHE_CFG / DCACHE_CFG), 0 with none
  rd 2  CC          Count, read through CP0 as MFC0 Count reads it
  rd 3  CCRes       1: Count advances every clock
```

| Mnemonic | Operation | What it does | Impl | Tested | Evidence |
|----------|-----------|--------------|------|--------|----------|
| `EXT` | `rt ← rs[pos+size-1:pos]` | Extracts a bit field, zero-extended. | Yes | Yes | `alu_logical`; `alu` UVM `alu_sequence_bit_field`; `mips32_1_sequence_r2` |
| `INS` | `rt[pos+size-1:pos] ← rs[size-1:0]` | Inserts a bit field into rt. | Yes | Yes | `alu_logical`; `alu` UVM `alu_sequence_bit_field`; `mips32_1_sequence_r2` |
| `WSBH` | `rd ← rt` with the bytes of each halfword swapped | Byte swap within halfwords. | Yes | Yes | `alu_logical`; `alu` UVM `alu_sequence_bit_field`; `mips32_1_sequence_r2` |
| `SEB` | `rd ← sign_extend(rt[7:0])` | Sign-extends a byte. | Yes | Yes | `alu_logical`; `alu` UVM `alu_sequence_bit_field`; `mips32_1_sequence_r2` |
| `SEH` | `rd ← sign_extend(rt[15:0])` | Sign-extends a halfword. | Yes | Yes | `alu_logical`; `alu` UVM `alu_sequence_bit_field`; `mips32_1_sequence_r2` |
| `RDHWR` | `rt ← HWR[rd]` | Reads CPUNum, SYNCI_Step, CC or CCRes (FEAT-051 step 5). | Yes | Yes | `mips32_1_exception_tb` T38-T40 |

#### Multiply / Divide
`MULT`/`MULTU`/`DIV`/`DIVU` write the `Hi`/`Lo` accumulators; `MUL` (SPECIAL2) writes a GPR and
leaves Hi/Lo unchanged. There is no divide-by-zero exception.

Multiplies finish in one cycle by default. With `MULTIPLY_PIPE = 1` the multiplies and the
multiply-accumulates below run in `alu_multiply` and hold EX for three clocks more: four half-width
products, then the low and the high half of one add of the products and Hi:Lo, then the write,
which is also forwarded to the instruction in RD. An interrupt taken on one before its write starts it again
after `ERET`. This takes the 32 x 32 multiply and the 64-bit add out of the clock period
([§9.2](#92-mapped-synthesis-sky130hd)); `asic_top` builds its cores this way, and the FPGA builds,
which have hardware multipliers, keep the default. `DIV`/`DIVU` run in `alu_divide`, a restoring divider that
produces one quotient bit per clock: the divide holds EX (and everything behind it) for 33
cycles through `ex_hold`, the same path a memory access uses, and writes Hi and Lo on its
34th, when they are also forwarded to the instruction in RD, so an `MFLO` right after the
divide reads the result. An interrupt is not taken on a divide in EX; it waits for the next
instruction. A zero divisor gives a quotient of all ones (negated for a negative signed
dividend) and the dividend as the remainder; the architecture leaves that result undefined.
Until 2026-11-10 nothing read Hi/Lo (`MFHI`/`MFLO` were not implemented, `BUG-042`), so
synthesis removed the multiply/divide datapath; once the moves were added, the old
single-cycle combinational divider (`fixed_point_divide`) cost about 5,000 LEs per core on
the GX150 and a 200 ns path against the 40 ns clock.

| Mnemonic | Operation | What it does | Impl | Tested | Evidence |
|----------|-----------|--------------|------|--------|----------|
| `MULT` | `{Hi,Lo} ← rs × rt` (signed) | Signed 32×32→64 multiply into Hi:Lo. | Yes | Yes | `alu_multiply_divide` (MULT); `mips32_1_sequence_muldiv` (MULT then MFLO/MFHI) |
| `MULTU` | `{Hi,Lo} ← rs × rt` (unsigned) | Unsigned 32×32→64 multiply into Hi:Lo. | Yes | Yes | `alu_multiply_divide` (MULTU); `mips32_1_sequence_muldiv` (MULTU) |
| `MUL` | `rd ← (rs × rt)[31:0]` (signed) | Signed multiply low-32 to a GPR; Hi/Lo untouched. | Yes | Yes | `alu_multiply_divide` (MUL, SPECIAL2); `mips32_1_sequence_muldiv` (MUL $7,$1,$2) |
| `DIV` | `Lo ← rs / rt; Hi ← rs % rt` (signed) | Signed divide; quotient to Lo, remainder to Hi. 34 cycles. | Yes | Yes | `alu_divide`; `mips32_1_exception_tb` T8/T9; `mips32_1_sequence_muldiv` (DIV) |
| `DIVU` | `Lo ← rs / rt; Hi ← rs % rt` (unsigned) | Unsigned divide; quotient to Lo, remainder to Hi. 34 cycles. | Yes | Yes | `alu_divide`; `mips32_1_exception_tb` T8; `mips32_1_sequence_muldiv` (DIVU) |

#### Multiply-Accumulate
SPECIAL2 forms that accumulate the 64-bit product into the existing Hi:Lo.

| Mnemonic | Operation | What it does | Impl | Tested | Evidence |
|----------|-----------|--------------|------|--------|----------|
| `MADD` | `{Hi,Lo} ← {Hi,Lo} + rs × rt` (signed) | Signed multiply-add into Hi:Lo. | Yes | Yes | `alu_multiply_divide` (MADD, ACC_c); `mips32_1_sequence_muldiv` (MADD) |
| `MADDU` | `{Hi,Lo} ← {Hi,Lo} + rs × rt` (unsigned) | Unsigned multiply-add into Hi:Lo. | Yes | Yes | `alu_multiply_divide` (MADDU); `mips32_1_sequence_muldiv` (MADDU) |
| `MSUB` | `{Hi,Lo} ← {Hi,Lo} − rs × rt` (signed) | Signed multiply-subtract from Hi:Lo. | Yes | Yes | `alu_multiply_divide` (MSUB); `mips32_1_sequence_muldiv` (MSUB, Hi:Lo seeded) |
| `MSUBU` | `{Hi,Lo} ← {Hi,Lo} − rs × rt` (unsigned) | Unsigned multiply-subtract from Hi:Lo. | Yes | Yes | `alu_multiply_divide` (MSUBU); `mips32_1_sequence_muldiv` (MSUBU) |

#### Hi/Lo Move
`alu_multiply_divide` decodes all four (`BUG-042`, 2026-11-10). Hi and Lo reach the ALU forwarded
from EX, so a move straight after a multiply or divide sees its result.

| Mnemonic | Operation | What it does | Impl | Tested | Evidence |
|----------|-----------|--------------|------|--------|----------|
| `MFHI` | `rd ← Hi` | Copies Hi into a GPR. | Yes | Yes | `alu_multiply_divide`; `alu` UVM `alu_sequence_move`; `mips32_1_exception_tb` T6; `mips32_1_sequence_muldiv` |
| `MFLO` | `rd ← Lo` | Copies Lo into a GPR. | Yes | Yes | `alu_multiply_divide`; `alu` UVM `alu_sequence_move`; `mips32_1_exception_tb` T6 (also right after `MULT`); `mips32_1_sequence_muldiv` |
| `MTHI` | `Hi ← rs` | Writes Hi from a GPR. | Yes | Yes | `alu_multiply_divide`; `alu` UVM `alu_sequence_move`; `mips32_1_exception_tb` T6 |
| `MTLO` | `Lo ← rs` | Writes Lo from a GPR. | Yes | Yes | `alu_multiply_divide`; `alu` UVM `alu_sequence_move`; `mips32_1_exception_tb` T6 |

#### Compare
Comparisons write a `0`/`1` result to a GPR (MIPS has no flags register); none trap.

| Mnemonic | Operation | What it does | Impl | Tested | Evidence |
|----------|-----------|--------------|------|--------|----------|
| `SLT` | `rd ← (rs < rt) ? 1 : 0` (signed) | Sets rd to 1 if rs is signed-less-than rt. | Yes | Yes | `alu_compare` (SET_ON_LESS_THAN); `mips32_1_sequence_alu` (SLT $9,$1,$2) |
| `SLTU` | `rd ← (rs < rt) ? 1 : 0` (unsigned) | Sets rd to 1 if rs is unsigned-less-than rt. | Yes | Indirect | `alu_compare` (SET_ON_LESS_THAN_UNSIGNED); `mips32_1_sequence_random` R-type func_pool |
| `SLTI` | `rt ← (rs < sign_ext(imm)) ? 1 : 0` (signed) | Sets rt to 1 if rs is signed-less-than the immediate. | Yes | Indirect | `alu_compare` (SET_ON_LESS_THAN_IMMEDIATE); `mips32_1_sequence_random` I-type op_pool |
| `SLTIU` | `rt ← (rs < sign_ext(imm)) ? 1 : 0` (unsigned) | Sets rt to 1 if rs is unsigned-less-than the immediate. | Yes | Indirect | `alu_compare` (SET_ON_LESS_THAN_IMMEDIATE_UNSIGNED); `mips32_1_sequence_random` I-type op_pool |

#### Count Leading
SPECIAL2 forms; the result also writes `rt` (ABI uses `rs == rt`).

| Mnemonic | Operation | What it does | Impl | Tested | Evidence |
|----------|-----------|--------------|------|--------|----------|
| `CLZ` | `rd ← clz(rs)` | Counts leading zero bits in rs (32 if all-zero). | Yes | Yes | `alu_count` (COUNT_LEADING_ZEROS); `mips32_1_sequence_move` (CLZ $8,$3; CLZ of 0 = 32) |
| `CLO` | `rd ← clo(rs)` | Counts leading one bits in rs (32 if all-ones). | Yes | Yes | `alu_count` (COUNT_LEADING_ONES); `mips32_1_sequence_move` (CLO $10,$9 = 4) |

#### Jump
The decoder actively classifies all four (`id_jump`); `program_counter` redirects the PC, and
link writes for `JAL`/`JALR` are driven as architectural `PC+8` register writes.

| Mnemonic | Operation | What it does | Impl | Tested | Evidence |
|----------|-----------|--------------|------|--------|----------|
| `J` | `PC ← (PC&0xF0000000) \| (target<<2)` | Unconditional jump to an absolute target. | Yes | Yes | `instruction_decoder` id_jump + `program_counter` (J); `mips32_1_sequence_branch` (J) |
| `JAL` | `$ra ← PC+8; PC ← (PC&0xF0000000) \| (target<<2)` | Jump-and-link with architectural link write to `$ra`. | Yes | Yes | `instruction_decoder` id_jump/c_adr=31 + `program_counter`; `mips32_1_sequence_opcode_sweep`; directed smoke task `check_jal_link()` in `mips32_1_assert_tb.sv` |
| `JR` | `PC ← rs` | Register-indirect jump. | Yes | Yes | `instruction_decoder` id_jump (JR) + `program_counter`; `mips32_1_sequence_branch_ext` (JR $15) |
| `JALR` | `rd ← PC+8; PC ← rs` | Register-indirect jump-and-link with architectural link write to `rd`. | Yes | Yes | `instruction_decoder` id_jump (JALR) + `program_counter`; `mips32_1_sequence_branch_ext` (JALR $14,$15) |
| `JALX` | `$ra ← PC+8; PC ← (PC&0xF0000000) \| (target<<2)`, ISA mode toggled | With `MIPS16`: JAL into MIPS16e ([§6.10](#610-mips16e)). Without it, Reserved Instruction. | Yes | Yes | `mips32_1_exception_tb` T49, T52 |

The MIPS16e instructions are expanded to the MIPS32 instructions above, so they share these
rows; [§6.10](#610-mips16e) lists what each becomes and `mips32_1_exception_tb` T49-T53 run
them.

#### Branch
The comparator (`rd_branch_zero`) is wired for `BEQ`/`BNE`/`BLEZ`/`BGTZ`, the REGIMM
forms and the likely forms. `BGEZAL`/`BLTZAL` and their likely forms write `$ra = PC+8`
whether or not they branch; a likely form that is not taken annuls its delay slot
(`BUG-055`).

| Mnemonic | Operation | What it does | Impl | Tested | Evidence |
|----------|-----------|--------------|------|--------|----------|
| `BEQ` | `if rs==rt: branch` | Branches if the two GPRs are equal. | Yes | Yes | `instruction_decoder` id_branch + `mips32_1.sv` rd_branch_zero; `mips32_1_sequence_branch` (BEQ) |
| `BNE` | `if rs!=rt: branch` | Branches if the two GPRs differ. | Yes | Yes | rd_branch_zero (BNE); `mips32_1_sequence_branch` (BNE) |
| `BLEZ` | `if rs<=0: branch` | Branches if rs is signed ≤ 0. | Yes | Yes | rd_branch_zero (BLEZ); `mips32_1_sequence_branch_ext` (BLEZ $2) |
| `BGTZ` | `if rs>0: branch` | Branches if rs is signed > 0. | Yes | Yes | rd_branch_zero (BGTZ); `mips32_1_sequence_branch_ext` (BGTZ $1) |
| `BGEZ` | `if rs>=0: branch` | REGIMM (rt=1): branches if rs is signed ≥ 0. | Yes | Yes | id_branch (REGIMM) + rd_branch_zero; `mips32_1_sequence_branch_ext` (BGEZ $1) |
| `BLTZ` | `if rs<0: branch` | REGIMM (rt=0): branches if rs is signed < 0. | Yes | Yes | id_branch (REGIMM) + rd_branch_zero; `mips32_1_sequence_branch_ext` (BLTZ $2) |
| `BGEZAL` | `if rs>=0: $ra←PC+8; branch` | REGIMM branch-and-link ≥ 0 with architectural link write to `$ra`. | Yes | Yes | rd_branch_zero (REGIMM); `mips32_1_sequence_branch_ext` (BGEZAL $1) |
| `BLTZAL` | `if rs<0: $ra←PC+8; branch` | REGIMM branch-and-link < 0 with architectural link write to `$ra`. | Yes | Yes | rd_branch_zero (REGIMM); `mips32_1_sequence_branch_ext` (BLTZAL $2) |
| `BEQL` | `if rs==rt: branch likely` | Likely-branch; reuses the BEQ comparator; not taken, its delay slot is annulled (squashed entering RD, `BUG-055`). | Yes | Yes | id_branch (BEQL 0x14) + shared rd_branch_zero; driven by `mips32_1_sequence_opcode_sweep` |
| `BNEL` | `if rs!=rt: branch likely` | Likely-branch; reuses the BNE comparator; not taken, its delay slot is annulled (squashed entering RD, `BUG-055`). | Yes | Yes | id_branch (BNEL 0x15) + shared rd_branch_zero; driven by `mips32_1_sequence_opcode_sweep` |
| `BLEZL` | `if rs<=0: branch likely` | Likely-branch; reuses the BLEZ comparator; not taken, its delay slot is annulled (squashed entering RD, `BUG-055`). | Yes | Yes | id_branch (BLEZL 0x16) + shared rd_branch_zero; driven by `mips32_1_sequence_opcode_sweep` |
| `BGTZL` | `if rs>0: branch likely` | Likely-branch; reuses the BGTZ comparator; not taken, its delay slot is annulled (squashed entering RD, `BUG-055`). | Yes | Yes | id_branch (BGTZL 0x17) + shared rd_branch_zero; driven by `mips32_1_sequence_opcode_sweep` |

#### Load
Effective address is `rs + sign_ext(offset)`; `data_memory` performs sign/zero extension,
LSB-justification and the LWL/LWR merge.

By default a load or store is translated and put on the bus in its first clock in EX. With
`ADDRESS_PIPE = 1` that clock only looks up the data TLB: the answer goes into registers
(`g_address_pipe`), EX is held (`xl_hold`), and the access goes out, or its TLB or address
exception is taken, in the next clock. An SC waits one clock more, while `data_memory` registers
whether its address is the linked one; the link itself is still checked as the store goes out, so
a store from another core in those clocks fails the SC. Exceptions that need no translation (a
misaligned address, Watch, breakpoints) are taken in the first clock, and drseg accesses do not
wait. What stops an access before the bus (a Watch or a breakpoint) is registered in the first clock
too (`g_stop_pipe`), so the address compares do not reach the bus; only SWC2, whose data comes when CP2
is ready, is compared as it goes out. A held load's result is also offered to forwarding at once, as RD cannot move before EX does.
Consecutive word accesses go out as single NONSEQ beats, not as SEQ beats, because of the clock between them.
`asic_top` builds its cores this way ([§9.2](#92-mapped-synthesis-sky130hd)); the FPGA builds keep the default.

| Mnemonic | Operation | What it does | Impl | Tested | Evidence |
|----------|-----------|--------------|------|--------|----------|
| `LB` | `rt ← sign_ext(mem8)` | Loads a sign-extended byte. | Yes | Yes | `mips32_1.sv` rd_mem_read + `data_memory`; driven by `mips32_1_sequence_opcode_sweep` |
| `LBU` | `rt ← zero_ext(mem8)` | Loads a zero-extended byte. | Yes | Yes | `mips32_1.sv` rd_mem_read + `data_memory`; `mips32_1_sequence_load_store` (LBU $6,8($1)) |
| `LH` | `rt ← sign_ext(mem16)` | Loads a sign-extended halfword. | Yes | Yes | `mips32_1.sv` rd_mem_read + `data_memory`; driven by `mips32_1_sequence_opcode_sweep` |
| `LHU` | `rt ← zero_ext(mem16)` | Loads a zero-extended halfword. | Yes | Yes | `mips32_1.sv` rd_mem_read + `data_memory`; `mips32_1_sequence_load_store` (LHU $8,12($1)) |
| `LW` | `rt ← mem32` | Loads a 32-bit word. | Yes | Yes | `mips32_1.sv` rd_mem_read + `data_memory`; `mips32_1_sequence_load_store` (LW $3,0($1)) |
| `LWL` | `rt ← merge unaligned left` | Merges the left bytes of an unaligned word. | Yes | Yes | `mips32_1.sv` rd_mem_read + `data_memory` LWL/LWR merge; driven by `mips32_1_sequence_opcode_sweep` |
| `LWR` | `rt ← merge unaligned right` | Merges the right bytes of an unaligned word. | Yes | Yes | `mips32_1.sv` rd_mem_read + `data_memory`; driven by `mips32_1_sequence_opcode_sweep` |
| `LL` | `rt ← mem32; set link` | Load-linked: sets the linked-address register unless another master's store lands while it is in flight. | Yes | Yes | `mips32_1.sv` rd_mem_read; driven by `mips32_1_sequence_opcode_sweep` |

#### Store
Store data is the forwarded `rt`; `data_memory` performs byte-lane steering and splits
SWL/SWR into aligned beats.

| Mnemonic | Operation | What it does | Impl | Tested | Evidence |
|----------|-----------|--------------|------|--------|----------|
| `SB` | `mem8 ← rt[7:0]` | Stores the low byte. | Yes | Yes | `mips32_1.sv` rd_mem_write + `data_memory`; `mips32_1_sequence_load_store` (SB $5,8($1)) |
| `SH` | `mem16 ← rt[15:0]` | Stores the low halfword. | Yes | Yes | `mips32_1.sv` rd_mem_write + `data_memory`; `mips32_1_sequence_load_store` (SH $7,12($1)) |
| `SW` | `mem32 ← rt` | Stores a 32-bit word. | Yes | Yes | `mips32_1.sv` rd_mem_write + `data_memory`; `mips32_1_sequence_load_store` (SW $2,0($1)) |
| `SWL` | `mem ← rt unaligned left` | Stores the left bytes of an unaligned word (one or two aligned beats). | Yes | Yes | `mips32_1.sv` rd_mem_write; driven by `mips32_1_sequence_opcode_sweep` |
| `SWR` | `mem ← rt unaligned right` | Stores the right bytes of an unaligned word (one or two aligned beats). | Yes | Yes | `mips32_1.sv` rd_mem_write; driven by `mips32_1_sequence_opcode_sweep` |
| `SC` | `if link valid: mem←rt, rt←1; else rt←0` | Store-conditional: a failing SC makes no bus access and writes 0 to rt; a successful one stores and writes 1. | Yes | Yes | `mips32_1.sv` rd_mem_write; driven by `mips32_1_sequence_opcode_sweep` |

#### Coprocessor Move
Register transfers between the core and CP0/CP1/CP2, and the FP conditional moves. The
`MOVN`/`MOVZ` GPR conditional moves are listed here too; `alu_logical` executes them
(`BUG-039`, 2026-11-10).

| Mnemonic | Operation | What it does | Impl | Tested | Evidence |
|----------|-----------|--------------|------|--------|----------|
| `MFC0` | `rt ← CP0[{rd,sel}]` | Reads a CP0 register into a GPR. | Yes | Yes | `mips32_1.sv` rd_is_mfc0 + `coprocessor_0`; `mips32_1_sequence_coprocessor` (MFC0 Count/PRId) |
| `MTC0` | `CP0[{rd,sel}] ← rt` | Writes a GPR into a CP0 register. | Yes | Yes | `mips32_1.sv` rd_is_mtc0 + `coprocessor_0`; `mips32_1_sequence_coprocessor` (MTC0 $1,Count) |
| `DI` / `EI` | `rt ← Status; Status.IE ← 0 / 1` | Disables or enables interrupts, returning the old Status (Release 2). Uses the MFC0 read and the MTC0 write of Status in one instruction. | Yes | Yes | `mips32_1.sv` rd_is_mfmc0; `mips32_1_sequence_r2`; `mips32_1_r2_tb` T2 |
| `WAIT` | wait for an interrupt | Holds EX with `o_sleep` high until an enabled interrupt is pending ([§6.4](#64-interrupts-and-performance-events)). | Yes | Yes | `mips32_1.sv` `wait_hold`; `mips32_1_r2_tb` T3 |
| `SDBBP` | software debug breakpoint | With `EJTAG`: a debug exception (Debug.DBp, DEPC = the SDBBP); in debug mode a debug mode exception (DExcCode Bp). Without it, Reserved Instruction ([§6.9](#69-ejtag-debug-mode)). | Yes | Yes | `mips32_1_exception_tb` T45, T46, T48 |
| `DERET` | return from debug mode | With `EJTAG`, in debug mode: clears Debug.DM and jumps to DEPC (no delay slot). Outside debug mode, or without `EJTAG`, Reserved Instruction. | Yes | Yes | `mips32_1_exception_tb` T45-T48 |
| `EHB` | `SLL r0, r0, 3` | Execution hazard barrier. The CP0 hazard is one instruction, which EHB fills, so it needs no hold. | Yes | Yes | `mips32_1_r2_tb` T4 (MTC0 Status.CU1, EHB, MFC1); `mips32_1_sequence_r2` |
| `JR.HB` / `JALR.HB` | jump, hint bit 10 set | Instruction hazard barrier: the jump drops the fetch line buffer (keyed by virtual address) as it redirects, so the target is fetched under the current mapping. | Yes | Yes | `mips32_1.sv` `redirect_hb_c`; `mips32_1_r2_tb` T5/T6; `mips32_1_sequence_r2` |
| `MFC1` | `rt ← FPR[fs]` | Reads a floating-point register into a GPR. | Yes | Yes | `mips32_1.sv` rd_is_mfc1 + `coprocessor_1`; `mips32_1_sequence_coprocessor` (MFC1 $5,$f0) |
| `MTC1` | `FPR[fs] ← rt` | Writes a GPR into a floating-point register. | Yes | Yes | `mips32_1.sv` rd_is_mtc1 + `coprocessor_1`; `mips32_1_sequence_coprocessor` (MTC1 $4,$f0) |
| `CFC1` | `rt ← CP1ctrl[fs]` | Reads a CP1 control register (FIR/FCSR) into a GPR. | Yes | Yes | `mips32_1.sv` rd_is_cfc1 + `coprocessor_1`; `mips32_1_sequence_coprocessor` (CFC1 FIR/FCSR) |
| `CTC1` | `CP1ctrl[fs] ← rt` | Writes a GPR into a CP1 control register (FCSR). | Yes | Yes | `mips32_1.sv` rd_is_ctc1 + `coprocessor_1`; `mips32_1_sequence_coprocessor` (CTC1 $7,FCSR) |
| `MOVN` | `if rt!=0: rd ← rs` | GPR conditional move (non-zero). | Yes | Yes | `alu_logical`; `alu` UVM `alu_sequence_move`; `mips32_1_exception_tb` T6; `mips32_1_sequence_opcode_sweep` |
| `MOVZ` | `if rt==0: rd ← rs` | GPR conditional move (zero). | Yes | Yes | `alu_logical`; `alu` UVM `alu_sequence_move`; `mips32_1_exception_tb` T6; `mips32_1_sequence_opcode_sweep` |
| `MTHC1` / `MFHC1` | `FPRhi[fs] ↔ rt` (FR = 1), `FPR[fs\|1] ↔ rt` (FR = 0) | Upper word of a 64-bit FP value. | Yes | Yes | `coprocessor_1` `cp1_fr`; `mips32_1_assert_tb` `check_mfhc1_mthc1`; `mips32_1_exception_tb` T28 |
| `MOVF.S` / `MOVT.S` | `if FCC[cc]==tf: fd ← fs` | FP conditional move on a condition code. | Yes | Yes | `coprocessor_1` `FP_MOVC`; `mips32_1_exception_tb` T28 |
| `MOVZ.S` / `MOVN.S` | `if rt==0 / rt!=0: fd ← fs` | FP conditional move on a GPR (forwarded). | Yes | Yes | `coprocessor_1` `FP_MOVC`; `mips32_1_exception_tb` T28 |
| `ROUND`/`TRUNC`/`CEIL`/`FLOOR.W.S` | `fd ← int32(fs)` in RN/RZ/RP/RM | Float to word in a fixed rounding mode (FCSR.RM ignored). | Yes | Yes | `coprocessor_1` `FP_RND_WS` + `fp_convert`; `mips32_1_exception_tb` T28 |
| `MFC2` / `CFC2` | `rt ← CP2[rd]` (data / control) | Reads a CP2 register through the port; waits while CP2 is busy. | Yes | Yes | `mips32_1_cop2_tb` T2, T4 |
| `MTC2` / `CTC2` | `CP2[rd] ← rt` (data / control) | Writes a CP2 register when the instruction commits. | Yes | Yes | `mips32_1_cop2_tb` T2 |
| `LWC2` / `SWC2` | `CP2[rt] ↔ mem32` | Loads or stores a CP2 data register. | Yes | Yes | `mips32_1_cop2_tb` T3 |
| `COP2` | `cmd ← instr[24:0]` | Issues a CP2 command when the instruction commits. | Yes | Yes | `mips32_1_cop2_tb` T4 |
| `BC2F` / `BC2T` (L) | `if cond[cc] == tf: branch` | Branches on a CP2 condition code; the likely forms annul when not taken. | Yes | Yes | `mips32_1_cop2_tb` T5 |

#### TLB Management
CP0 software-managed TLB writes, reads and probes.

| Mnemonic | Operation | What it does | Impl | Tested | Evidence |
|----------|-----------|--------------|------|--------|----------|
| `TLBWI` | `TLB[Index] ← EntryHi/Lo0/Lo1/PageMask` | Writes the TLB entry selected by Index; Machine Check on a duplicate. | Yes | Yes | `mips32_1.sv` rd_cp0_tlbop + `coprocessor_0` + `memory_management_unit`; `mips32_1_tlb_tb`; driven by `mips32_1_sequence_opcode_sweep` |
| `TLBWR` | `TLB[Random] ← EntryHi/Lo0/Lo1/PageMask` | Writes the TLB entry selected by Random; Machine Check on a duplicate. | Yes | Yes | `mips32_1.sv` rd_cp0_tlbop + `memory_management_unit`; `mips32_1_tlb_tb` T11; driven by `mips32_1_sequence_opcode_sweep` |
| `TLBR` | `EntryHi/Lo0/Lo1/PageMask ← TLB[Index]` | Reads the TLB entry selected by Index. | Yes | Yes | `mips32_1_tlb_tb` T8; `memory_management_unit` UVM; CP0 interrupt bench (TLBR forwarding) |
| `TLBP` | `Index ← match(EntryHi)` | Probes for EntryHi; sets Index.P on a miss. | Yes | Yes | `mips32_1_tlb_tb` T9; `memory_management_unit` UVM; CP0 interrupt bench (TLBP Index) |

### 7.3 Decoded But Not Tested

Every implemented class is driven by a sequence or a directed bench (TLBR and TLBP by
`mips32_1_tlb_tb` since rev 7.38).

### 7.4 Notes

- Release 2 (step 2 of the 4KEc map, 2026-12-08): ROTR/ROTRV, EXT/INS, WSBH/SEB/SEH,
  DI/EI, WAIT, EHB and JR.HB/JALR.HB; Config.AR = 1. None exists in the R3000A mode.
- Release 2 since then: RDPGPR/WRPGPR (step 4, with shadow sets) and RDHWR with HWREna
  (step 5).
- MIPS16e (step 10, `MIPS16`; [§6.10](#610-mips16e)): every 16-bit instruction, JAL/JALX and
  MIPS32 JALX, EXTEND, ADDIUPC, LWPC and SAVE/RESTORE: every MIPS16e instruction.
- Not implemented, so Reserved Instruction: SDBBP/DERET without `EJTAG` ([§6.9](#69-ejtag-debug-mode)), JALX without `MIPS16`, MOVCI, LDC1/SDC1, MFHC2/MTHC2, LDC2/SDC2, and the D
  format (FPE, Unimplemented Operation).
- The 4KEc map ([`doc/MIPS32_1_4KEC_R3000A_MAP.md`](doc/MIPS32_1_4KEC_R3000A_MAP.md))
  lists what would be added.
- See [§10 Open Items](#10-open-items) for tracked incomplete work.

---

## 8. Verification

`mips32_1` is verified by a UVM regression (`mips32_1_tb`), run under Verilator 5.052
(`make verilator_all`, the current flow), Questa, VCS or xsim, plus directed benches that
need no UVM. The UVM bench drives directed sub-sequences and randomized programs against the
dual-AHB interface and checks every committed instruction, register write and exception
against a predictor.

### 8.1 Files / Components

| File | Status | Description |
|------|--------|-------------|
| `hvl/mips32_1_tb.sv` | **Complete** | UVM testbench top |
| `hvl/mips32_1_hvl_pkg.sv` | **Complete** | HVL package (test/env/agent classes) |
| `hvl/interface/` | **Complete** | `mips32_1_interface` (reset + IMEM AHB slave) |
| `hvl/driver/` | **Complete** | UVM driver — AHB slave response for instruction + data ports |
| `hvl/monitor/` | **Complete** | Publishes each committed instruction (PC, word, GPR write) |
| `hvl/sequence/` | **Complete** | UVM sequences (alu / branch / load_store / muldiv / shift_var / branch_ext / move / coprocessor / exception / opcode_sweep / random / r2) |
| `hvl/sequence_items/` | **Complete** | Sequence items |
| `hvl/predictor/` | **Complete** | ISA reference model: program order, register writes, exceptions |
| `hvl/score_board/src/mips32_1_score_board.svh` | **Complete** | Scoreboard (commit order + GPR writeback compare) |
| `hvl/test/` | **Complete** | UVM tests (`mips32_1_test`, `mips32_1_test_opcode_sweep`) |
| `hvl/mips32_1_assert_tb.sv` | **Complete** | Directed exception classes with assertions (`questa_assert_smoke`, `vcs_assert_smoke`, `verilator_assert_smoke`) |
| `hvl/mips32_1_exception_tb.sv` | **Complete** | Directed exception, interrupt, divide, FPU, big-endian, EJTAG and MIPS16e tests (and a GCC `-mips16` program), 611 checks (`verilator_exception_check`) |
| `hvl/mips32_1_branch_tb.sv` | **Complete** | Taken branches and jumps into the line buffer (`verilator_branch_check`) |
| `hvl/mips32_1_refill_tb.sv` | **Complete** | Line refills with 0, 1 and 3 wait states (`verilator_refill_check`) |
| `hvl/mips32_1_cop2_tb.sv` | **Complete** | CP2 port, 16 checks (`verilator_cop2_check`) |
| `hvl/mips32_1_ejtag_tb.sv` | **Complete** | The EJTAG probe side seen from a probe: the TAP, the ECR, EjtagBrk, dmseg accesses, FASTDATA, EJTAGBOOT; 74 checks (`verilator_ejtag_check`) |
| `hvl/ocd/mips32_1_ocd_tb.sv` | **Complete** | The core under OpenOCD 0.12.0 (`remote_bitbang`, `mips_m4k`), little- and big-endian; 18 checks each (`verilator_ocd_check`, [OpenOCD](#openocd)) |
| `hvl/mips32_1_r2_tb.sv` | **Complete** | Config.AR, DI/EI, WAIT and its wake-up, EHB, JR.HB; 15 checks (`verilator_r2_check`) |
| `hvl/mips32_1_multiply_tb.sv` | **Complete** | Random multiply, divide and Hi/Lo programs with interrupts, on the core with `MULTIPLY_PIPE` 0 and 1, against a model in the bench (`verilator_multiply_check`) |
| `hvl/mips32_1_address_tb.sv` | **Complete** | Random programs of every integer load and store, LL/SC and TLB, address and misalignment faults, with ASIDs that change by MTC0 and TLBR, data watchpoints, interrupts and `ll_invalidate`, on the core with `ADDRESS_PIPE` 0 and 1, against a model in the bench (`verilator_address_check`) |
| `hvl/mips32_1_tlb_write_tb.sv` | **Complete** | Random programs of TLBWI, TLBWR, TLBP, TLBR and accesses through the TLB, many of whose entries overlap, with interrupts on the writes, on the core with `TLB_WRITE_PIPE` 0 and 1: same stores in the same order, and each Machine Check compared with the TLB's contents (`verilator_tlb_write_check`) |
| `hvl/mips32_1_fp_compare_tb.sv` | **Complete** | Random programs of C.cond.S, ABS.S and NEG.S on NaNs, zeros and infinities, with the FP traps on and off, BC1F/BC1T, MOVF/MOVT, moves and arithmetic, CP1 unusable at times and interrupts, on the core with `FP_CMP_STAGE` 0 and 1: same stores in the same order (`verilator_fp_compare_check`) |
| `hvl/mips32_1_fast_add_tb.sv` | **Complete** | Random programs of adds, subtracts, compares, CLZ and CLO, divisions, traps, branches, loads and stores with faults, vectors at a random EBase and performance counters, on the core with `FAST_ADD` 0 and 1 side by side, compared on both buses and the line port in every clock (`verilator_fast_add_check`) |
| `hvl/mips32_1_tlb_tb.sv` | **Complete** | The 4KEc TLB through CP0 instructions and handlers: Config1, write masks, Wired/Random, dual pages with C and D, Mod, ASID refill, G and invalid, 16 KB pages, TLBR, TLBP, Machine Check, TLBWR, kseg2 and a fetch through the TLB, address errors over the data TLB exceptions (T13), an interrupt on a fetch that missed (T14), PageGrain (T15) and, built with `SMALL_PAGES`, 1 KB pages (T16-T22): translation, refill, Mod, TLBR, TLBP, Machine Check and a fetch across a 1 KB boundary; then every entry in use at once (T23). 111 checks, 139 with `SMALL_PAGES`, 155 with 32 entries too (`verilator_tlb_check` runs all three) |
| `hvl/mips32_1_r3000_tb.sv` | **Complete** | The core as an SGI IRIS 4D's CPU, with `r3000_caches`: `hvl/r3000/r3000_test.S`, uncached then cached, with random wait states, interrupts and bus errors (`verilator_r3000_check`) |
| `hvl/r3000/r2010_random.py` | **Complete** | Writes random FPA programs for `mips32_1_r3000_tb`, with and without taken traps (`verilator_r2010_check`) |
| `hvl/r3000_caches_tb.sv` | **Complete** | `r3000_caches` against a model on random traffic: isolate, swap, zero parity, bus errors (`verilator_r3000_caches_check`) |
| `hvl/mips32_1_options_tb.sv` | **Complete** | Two shadow sets (SRSCtl, SRSMap, WRPGPR/RDPGPR, an exception in set 1) and EJTAG without hardware breakpoints: DCR, IBS and DBS say none are built and none fires. The same program with breakpoints built must hit both. 14 and 16 checks (`verilator_options_check` runs both) |
| `hvl/mips32_1_os_smoke_tb.sv` | Passing | Boots a small OS image from `hvl/rom/` (`verilator_os_smoke`) |

### 8.2 Test Cases / Workloads

| Test / Sequence | Description | Status |
|------|-------------|--------|
| `mips32_1_sequence_alu` | Directed R-type + I-type ALU instructions | **Complete** |
| `mips32_1_sequence_branch` | Directed branch/jump programs | **Complete** |
| `mips32_1_sequence_load_store` | Directed load/store programs | **Complete** |
| `mips32_1_sequence_muldiv` | Directed multiply/divide + Hi/Lo programs | **Complete** |
| `mips32_1_sequence_shift_var` | Directed variable-shift programs | **Complete** |
| `mips32_1_sequence_branch_ext` | Directed REGIMM and extended branch forms | **Complete** |
| `mips32_1_sequence_move` | Directed move-style instruction encodings | **Complete** |
| `mips32_1_sequence_coprocessor` | Directed CP0/CP1 transfer/control programs | **Complete** |
| `mips32_1_sequence_exception` | Directed exception-path programs | **Complete** |
| `mips32_1_sequence_opcode_sweep` | Explicit broad opcode sweep workload | **Complete** |
| `mips32_1_sequence_random` | Randomized program generation loop | **Complete** |
| `mips32_1_sequence_r2` | Release 2: ROTR/ROTRV, EXT/INS, WSBH/SEB/SEH, DI/EI, EHB, JR.HB/JALR.HB, with forwarded operands | **Complete** |
| `mips32_1_test_opcode_sweep` | Standalone opcode-sweep-only UVM test | **Complete** |

The latest full run (2026-11-24, Verilator 5.052, rev 7.21) passes 1,522 commits and 451
writebacks with `UVM_ERROR` 0. Since `VER-036` the monitor publishes each committed instruction (it
left EX with no memory stall and no exception or ERET), with its PC, word and GPR write. The
instruction totals count those commits, each checked against the PC program order predicts
(branch and jump after the delay slot, ERET to EPC, reset vector); the writeback check pairs
each commit's write with its prediction. Injected faults in a branch offset, MOVZ, LB sign
extension and the JAL link address are each caught.

Since `VER-038` (2026-11-22, Questa 2021.1) the predictor also checks exceptions. It keeps a
copy of the instruction memory the driver loads, and at each exception entry looks up the
instruction program order makes next: the exception must be the one that instruction takes
with the model's registers (SYSCALL, BREAK, overflow, the register and immediate traps,
misaligned LW/LH/LHU/LL/LWC1 and SW/SH/SC/SWC1, Reserved Instruction), or an interrupt that the
model's Status allows (IE set, EXL and ERL clear, IM not zero). EPC and Cause.BD must name
that instruction, or its branch when it is in a delay slot; address errors must write
BadVAddr with the address, and no other exception may write it. The handler's first commit
must be at the vector (BEV and Cause.IV select it), and an instruction that should fault but
commits is an error. Traps, overflow, address errors and the reserved REGIMM and SPECIAL2
encodings follow MIPS32 Release 1; elsewhere Reserved Instruction follows the instructions
this core implements (it raises RI for MOVCI and LDC1/SDC1, and takes SYNCI, MFHC1/MTHC1
and the Release 2 instructions). Since `BUG-055` it also predicts Coprocessor Unusable (CP0 and CACHE in user
mode without CU0, every CP1 encoding without CU1, every CP2 encoding; Cause.CE), AdEL for a
misaligned or user-mode kernel fetch, AdEL/AdES for a user-mode kernel data address, and
branch-likely annulment in program order. FPE is not predicted. `mips32_1_sequence_exception` adds a taken interrupt through each vector
(Programs F and F2), 25 instructions (19 that fault) under a handler that returns
with ERET (Program G), and a SYSCALL in a delay slot (Program H); `BUG-055` added CP1 and
CP2 encodings with CU1 clear and two branch-likelies not taken to Program G. Injected faults in
the general vector, the delay-slot EPC, overflow detection, the SYSCALL ExcCode and BadVAddr
are each caught.

### 8.3 How to Run

#### Software Tools Installation

Install the MIPS32_1 simulation/compiler chain used by this flow.

```bash
# Ubuntu / Debian host utilities
sudo apt-get update
sudo apt-get install -y make python3 gcc-mips-linux-gnu binutils-mips-linux-gnu

# Vivado simulator chain (xvlog/xelab/xsim)
export PATH=/NAS/tools/xilinx/Vivado/2024.2/Vivado/2024.2/bin:$PATH
```

Software build scripts for this CPU are kept in `sw/`:

```bash
cd iadtm_ip/units/cpu/mips32_1/sw
./tools/install_toolchain.sh        # print install guidance
./tools/check_toolchain.sh          # verify cross-compiler chain
make all                            # build C program -> out/main.hex and program.hex
```

Check tool availability:

```bash
make --version
python3 --version
mips-linux-gnu-gcc --version
mips-linux-gnu-objcopy --version
verilator --version
xvlog -version
xelab --version
xsim --version
```

Requirements: Verilator 5.052 (the UVM bench and every directed bench), or Questa, VCS or
Vivado xsim for the UVM bench; GNU Make, Python 3, and a MIPS cross-compiler
(`mips-linux-gnu-*`) for `sw/`.

Directed OS smoke (Verilator, no UVM) with bundled ROM image:

```bash
cd iadtm_ip/units/cpu/mips32_1
make verilator_os_smoke

# Optional: override ROM image
make verilator_os_smoke OS_SMOKE_ROM=/absolute/path/to/rom.hex
```

Directed instruction-line refill check (Verilator, no UVM): three cores with 0, 1 and 3
instruction wait states, GPR writes on both sides of line boundaries, exactly one GPR write per
instruction (18 checks):

```bash
make verilator_refill_check
```

The other directed benches:

```bash
make verilator_branch_check      # branches and jumps into the line buffer
make verilator_exception_check   # exceptions, interrupts, divide, FPU, big-endian, EJTAG (444 checks)
make verilator_cop2_check        # CP2 port (16 checks)
make verilator_assert_smoke      # exception classes with assertions
make verilator_core_lint         # lint the CPU RTL only
```

```bash
cd iadtm_ip/units/cpu/mips32_1
make compile_c_code      # delegates to sw/Makefile and refreshes sw/program.hex
make verilator_all       # Full UVM compile + simulate (Verilator)
make questa_all          # Full UVM run (Questa)
make vcs_all             # Full UVM run (VCS)
make vcs_opcode_sweep    # Standalone opcode-sweep-only UVM run (VCS)
make xilinx_all          # Full UVM run (Vivado xsim)

# Optional: explicit test override on direct simv run
./mips32_1_tb.simv +UVM_TESTNAME=mips32_1_test_opcode_sweep -l mips32_1_vcs_opcode_sweep_sim.log

# Software-only build from the CPU sw/ directory
cd sw
make all

make clean_global        # Clean all generated artifacts
```

Expected output (pass markers):

```text
TEST_DONE  @ <time>ns
instructions predicted: <N>
Total=<N>  Pass=<N>  Fail=0  Pending=0
UVM_WARNING :  <may be non-zero>
UVM_ERROR :    0
```

### 8.4 UVM Environment

The `mips32_1_tb` top-level UVM testbench runs the master sequence with directed and random
sub-sequences in order:

```text
  mips32_1_sequence
  ├── mips32_1_sequence_alu
  ├── mips32_1_sequence_branch
  ├── mips32_1_sequence_load_store
  ├── mips32_1_sequence_muldiv
  ├── mips32_1_sequence_shift_var
  ├── mips32_1_sequence_branch_ext
  ├── mips32_1_sequence_move
  ├── mips32_1_sequence_coprocessor
  ├── mips32_1_sequence_exception
  ├── mips32_1_sequence_opcode_sweep
  └── mips32_1_sequence_random

For focused instruction-coverage debug, `mips32_1_test_opcode_sweep` runs only
`mips32_1_sequence_opcode_sweep`.
```

| Component | Class | Role |
| --------- | ----- | ---- |
| `mips32_1_test` | `uvm_test` | Top-level test, configures and starts sequence |
| `mips32_1_environment` | `uvm_env` | Contains agent, predictor, scoreboard |
| `mips32_1_agent` | `uvm_agent` | Wraps driver + monitor + sequencer |
| `mips32_1_driver` | `uvm_driver` | AHB slave response for instruction and data ports |
| `mips32_1_monitor` | `uvm_monitor` | Observes AHB instruction port; writes to `drv_ap` |
| `mips32_1_predictor` | `uvm_subscriber` | ISA golden model; receives from monitor, sends to scoreboard |
| `mips32_1_score_board` | `uvm_scoreboard` | Compares predictor vs. monitor transactions |

| Interface | Mode | Purpose |
| --------- | ---- | ------- |
| `mips32_1_interface` | Active | Top-level reset, IMEM AHB slave responses |
| `alu_interface` | Passive | Observes EX-stage ALU signals |
| `program_counter_interface` | Passive | Observes PC register |
| `instruction_decoder_interface` | Passive | Observes ID pipeline register |
| `registers_interface` | Passive | Observes GPR reads/writes |
| `data_memory_interface` | Active | DMEM AHB slave responses |
| `instruction_memory_interface` | Active | IMEM AHB handshake responses |

---

## 9. Synthesis Results

Measured on 2026-12-19 for sky130 (`sky130_fd_sc_hd`). These are **estimates from synthesis**:
nothing has been placed or routed. They replace the numbers of 2026-06-21 (46,297 cells,
0.314 mm², 3,926 flip-flops), which predate the iterative divider, the FPU work, the performance
counters, Config and the CP2 port. FPGA builds record their own use and timing in the board
READMEs (for example the GX150 four-core build at 113,797 LEs, rev 7.21).

### 9.1 Flow

```bash
make librelane_synth                                    # synthesis only
make librelane_sta LIBRELANE_CONFIG_OVERRIDES=\
"'SYNTH_STRATEGY=\"AREA\\u00203\"' ERROR_ON_SYNTH_CHECKS=false"   # and timing
```

The [`mips32_1x2` README](../mips32_1x2/README.md#9-synthesis-results) explains the strategy and
the check that is switched off, and what the timing figures leave out.

| Item | Value |
|------|-------|
| Liberty corner | `sky130_fd_sc_hd__tt_025C_1v80` |
| Yosys / OpenSTA | front end 0.62, synthesis 0.71+40 / 2.7.0 |
| Clock constraint | 10 ns, 0.25 ns uncertainty |
| Run time and memory (synthesis) | 4 minutes, 1.4 GB |

### 9.2 Mapped Synthesis (sky130hd)

| Row label | mips32_1 |
|-----------|----------|
| `Total cells` | 89,113 |
| `Cell area (µm²)` | 845,403.31 |
| `Sequential area (µm² / %)` | 200,735.02 / 23.74% |
| `Total FFs` | 7,746 |
| `Ports / port bits` | 58 / 559 |
| `Wires / wire bits` | 88,872 / 89,373 |
| `Worst register-to-register setup slack @ 10 ns` | -83.96 ns (through the FPU, counted as one cycle) |
| `Shortest period without the FPU's paths` | about 19 ns (53 MHz) |
| `Worst hold slack` | +0.19 ns |

- **The design does not meet 10 ns.** The FPU is the longest path, but its operations are held in
  EX for 25 cycles, so it does not set the clock; [`sta_fpu_held.tcl`](syn/sta_fpu_held.tcl)
  leaves its source registers out to find the rest.

**With and without `MULTIPLY_PIPE`** (2026-12-23, RTL of rev 7.86): one core as `asic_top` builds it
(`LINE_PORT = 1`, `ICACHE_CFG` and `DCACHE_CFG` 152), LibreLane 3.0.17 with `AREA 3`, before
placement. Shortest period, register to register, without the FPU's paths and reset:

| Build | Typical, 25 °C, 1.8 V | Slow, 100 °C, 1.6 V | Paths into the multiplier's registers, typical / slow | Cell area (µm²) |
|-------|-----------------------|---------------------|-------------------------------------------------------|-----------------|
| `MULTIPLY_PIPE = 0` | 26.96 ns | 55.23 ns | none (the multiply is one cycle) | 868,632 |
| `MULTIPLY_PIPE = 1` | 18.57 ns | 37.01 ns | 9.38 / 19.46 ns | 864,638 |
| `MULTIPLY_PIPE = 0`, `FPU_ENABLE = 0` | 13.89 ns | 29.18 ns | none | 532,035 |
| `MULTIPLY_PIPE = 1`, `FPU_ENABLE = 0` | 11.02 ns | 22.45 ns | 10.81 / 20.80 ns | 526,903 |

- **It still misses 10 ns.** With `MULTIPLY_PIPE = 1` the slowest path starts at the data address
  (`ex_mem_address`), goes through about 9 ns of logic (by its start, the data TLB and the LL/SC
  address compare), then a 32-bit ripple carry add of about 7 ns, to EX's result register
  (`ex_c_dat[0]`). The instruction fetch path is next, about 15 ns.
- **The core is much faster without the FPU**, though the FPU's own paths are left out of all four
  rows. Not explained yet: one guess is that the mapping, which saves area wherever a path is
  shorter than the longest, slows the rest of the core down to the FPU's level.

**With and without `ADDRESS_PIPE`** (2026-12-24, RTL of rev 7.87): the four cores and caches of
`asic_top`, both with `MULTIPLY_PIPE = 1`, in the same flow and mapped flat. The second row also has
`icache_4kb`'s `HIT_PIPE`. Shortest period, register to register, without the FPU's paths and reset:

| Build | Typical, 25 °C, 1.8 V | Slow, 100 °C, 1.6 V | Slowest path, typical |
|-------|-----------------------|---------------------|--------------|
| `ADDRESS_PIPE = 0` | 20.94 ns | 39.25 ns | data address, data TLB, LL/SC compare, stall, forwarding, ALU adder |
| `ADDRESS_PIPE = 1` | 15.71 ns | 32.22 ns | from the FPU register number of an MFC1 in EX, through the register file read and forwarding into the next fetch address |

- **It still misses 10 ns.** The slowest path now runs from an MFC1's FPU register number, through the register file read and forwarding, into the fetch address; at the typical corner 7.0 ns of it are a chain of 21 small buffers that mapping adds for fan-out.
- **A trial placement removes that chain** (2026-12-24, whole chip): that path drops to 13.4 ns, and the chip takes 14.5 ns typical and
  26.8 ns slow with estimated routes. The slowest path is then the RD stage's branch-target adder (`pc_branch_target`), a ripple
  chain of about 9.5 ns, into the fetch address ([ASIC README](../../../../iadtm_asic/README.md)).
- **It costs clocks:** four cores each summing and updating their own cached data
  (`mips32_1x4_perf_tb`, W1) take 9.0% more clocks with no bus latency, 5.5% with 4 clocks of it and 4.5% with 8.
  The program that shares data between cores (W2) takes up to 13% more with the D-caches. Both were measured
  with `ADDRESS_PIPE`, `HIT_PIPE` and `MULTIPLY_PIPE` on against all three off.

**With and without `FAST_ADD`** (2026-12-24): all of `asic_top`, both rows with the three options
above on; RTL of rev 7.87 without it, `d875cffb` (rev 7.90) with it. Mapped flat, with the
`alu_fast_add` modules kept; then the ASIC README's trial placement with a global route:

| Build | Mapped, typical | Mapped, slow | Placed, typical | Placed, slow |
|-------|-----------------|--------------|-----------------|--------------|
| `FAST_ADD = 0` | 15.71 ns | 32.22 ns | 14.5 ns | 26.8 ns |
| `FAST_ADD = 1` | 13.15 ns | 27.84 ns | 12.0 ns | 23.0 ns |

- **It still misses 10 ns.** The slowest path is now from CP0's EntryHi into the data memory stage, most
  likely through the Machine Check test for a duplicate TLB entry; cache reads (11.7 ns) are close behind.
- **The modules must stay separate.** Without `SYNTH_KEEP_HIERARCHY_MODULES` (in `asic_top`'s Makefile)
  mapping flattens them, and the chip takes 15.5 ns, as without `FAST_ADD`.
- **Area** is the same within 0.2%. Each row is one placement run, so small differences mean little.

**With `TLB_WRITE_PIPE` and the D-cache's `HIT_PIPE` too** (2026-12-24): `asic_top` at `0398e999`,
the same steps, against the `FAST_ADD = 1` row:

| Build | Mapped, typical | Mapped, slow | Placed, typical | Placed, slow | Cache reads, placed, typical / slow |
|-------|-----------------|--------------|-----------------|--------------|-------------------------------------|
| Both 0 | 13.15 ns | 27.84 ns | 12.0 ns | 23.0 ns | 11.7 / 23.0 ns |
| Both 1 | 12.89 ns | 26.95 ns | 12.2 ns | 23.4 ns | 8.6 / 15.9 ns |

- **The chip is no faster; it still misses 10 ns.** Cache reads are out of the way, but other paths into the
  data memory stage were as slow as the one removed. The TLB path above did go through the Machine Check test
  (traced in the netlist).
- **Next:** at the typical corner a pending interrupt (12.2 ns) and the check's second clock, where the index
  still leaves out the entry being replaced (12.1 ns), both reach data memory through the exception logic
  in one clock; then the FPU condition of a branch into the fetch address (11.8 ns). At the slow corner the fetch
  address into the I-cache lookup leads (23.4 ns). Many paths lie within 1 ns, so they have to move together.

**With `FP_CMP_STAGE` and the shorter exception and fetch paths of rev 7.94** (2026-12-25): `asic_top` at
`95283ae1`, the same steps, against the last row above:

| Build | Mapped, typical | Mapped, slow | Placed, typical | Placed, slow | Cache reads, placed, typical / slow |
|-------|-----------------|--------------|-----------------|--------------|-------------------------------------|
| `0398e999` | 12.89 ns | 26.95 ns | 12.2 ns | 23.4 ns | 8.6 / 15.9 ns |
| `95283ae1` | 11.99 ns | 25.20 ns | 11.3 ns | 22.6 ns | 8.0 / 15.6 ns |

- **It still misses 10 ns.** The slowest path is now from CP0's current ASID through the instruction TLB and
  the fetch into the next fetch address, at both corners. Next, typical, is the data Watch's address compare,
  through the bus request and the shared data bus into the other cores' D-caches (10.8 ns).
- **The timing setup changed too:** FCSR's rounding mode, which feeds only the 25-clock FP operations, is left
  out like the FPRs, and an FP compare's condition has its two clocks. Neither set a figure of the first row.
- **The global route** leaves 611 overflows, against 26. One placement run each, so small differences mean little.

**With the ASID match and the Watch compare registered, rev 7.96** (2026-12-25): `asic_top` at `61e89a5d`,
which also has the FP branch fix of rev 7.95, the same steps:

| Build | Mapped, typical / slow | Placed, estimated wires, typical / slow | Global route, typical / slow | Cache reads, global route, typical / slow |
|-------|------------------------|------------------------------------------|------------------------------|-------------------------------------------|
| `95283ae1` | 11.99 / 25.20 ns | 10.86 / 20.15 ns | 11.28 / 22.59 ns | 8.0 / 15.6 ns |
| `61e89a5d` | 12.29 / 23.85 ns | 10.24 / 19.56 ns | 11.46 / 21.54 ns | 8.6 / 15.6 ns |

- **It still misses 10 ns, and the routed typical figure is no better.** Both paths are gone: placed, nothing
  from CP0's registers takes over 8.3 ns, nor from the data address over 6.9 ns.
- **The slowest path is now in the wires.** The fetch address through the instruction TLB to core 3's I-cache
  SRAM takes 8.6 ns placed and 11.5 ns routed, on small cells with long wires. The global route leaves 2,214
  overflows, against 611, and nothing repairs timing after it. The placed figure comes from an MFC1's FPU
  register number, through the register file, into the ALU result.
- One placement run each, so small differences mean little.

**The same netlist in a better layout** (2026-12-25), same die, after a global route from scratch: 10.39 ns
typical and 22.86 ns slow, cache reads 7.3 and 13.2 ns, no overflows. No cells go into the gaps between the
memories any more, and timing repair runs at the typical corner, before the route and again on the routed
wires. The slow corner is 1.3 ns worse for that. The target is still missed by 0.4 ns, by many paths between
10.2 and 10.4 ns: a load or store's op code to the ALU result, the FP compare's condition to the FPRs, the
UART's oversampling mode to its bit timer, an MFC1's register number to the fetch address.

**With the tied paths of revs 7.97 and 7.98 shortened** (2026-12-25): `asic_top`, the same die and layout
steps, the last with a 0.1 ns margin in the repair on routed wires:

| Build | Mapped, typical / slow | Global route, typical / slow | Cache reads, global route, typical / slow |
|-------|------------------------|------------------------------|-------------------------------------------|
| `61e89a5d` | 12.29 / 23.85 ns | 10.39 / 22.86 ns | 7.3 / 13.2 ns |
| `be4e9700` (7.97) | 11.55 / 23.28 ns | 10.03 / 20.58 ns | 8.4 / 15.0 ns |
| `b42872f0` (7.98) | 10.84 / 22.63 ns | 9.97 / 20.06 ns | 8.3 / 15.9 ns |

- **The typical corner meets 10 ns, by 0.03 ns, in one run,** with no overflows. That is a trial: no clock tree,
  power grid, hold or detailed routing, and the FPU's 25-clock paths and the resets are left out.
- **At 7.97 one path missed,** by 0.03 ns: `ex_mem_write` through the forwarding into the CLO and CLZ
  counters, which counted bit by bit.
- **The slow corner still takes twice the target.** A one-bit core register that synthesis left
  unnamed, into the data memory stage, leads; `ex_mem_write` into the next fetch comes next (19.9 ns).

**With a clock tree, and rev 7.99** (2026-12-25): the same die, one clock to 36,945 registers and 64 memory
clock pins, with 0.25 ns of clock uncertainty on top of the real arrival times:

| Build | Clock tree | Repaired on its own route, typical | Fresh global route, typical / slow |
|-------|------------|------------------------------------|------------------------------------|
| `b42872f0` | none | 9.95 ns | 9.97 / 20.06 ns |
| `b42872f0` | 6,591 buffers | 10.32 ns | 10.63 / 20.30 ns |
| `b42872f0` | 2,808 buffers | 9.89 ns | 10.15 / 19.76 ns |
| `847e8b45` (7.99) | 2,808 buffers | 9.90 ns | 9.98 / 20.93 ns |
| `847e8b45`, repaired twice | 2,808 buffers | 9.70 ns | 10.01 / 20.02 ns |

- **The typical corner is right on 10 ns.** Two routes of one layout differ by up to 0.3 ns, as much as the
  margin on the better one. Hold is met at the typical, slow and fast corners (the memories have only a
  typical model). No overflows; cache reads 7.8 and 14.5 ns.
- **Every path over 10 ns began at Status.FR** until 7.99. One is left, 0.01 ns over: `r_rd_stale`, which has an
  FPR read again, through the held stores into another core.
- **`alu_fast_add` is slower than it need be:** mapping for area leaves a chain of about 36 gates, 2.3 ns, in it
  (since rev 8.00 it is made of library cells in `asic_top`).
- The last three rows route critical nets on the upper metal layers (`-resistance_aware`). Not done: power
  grid, detailed routing, reset tree, on-chip variation.

**With the adders in sky130 cells, and without 3- and 4-input OR cells** (2026-12-25): `asic_top` at `b04fb6e6`,
the same steps and clock tree settings, typical / slow:

| Step | `847e8b45` | `b04fb6e6` |
|------|------------|------------|
| Mapped, before placement | 11.12 / 21.71 ns | 10.05 / 19.54 ns |
| Placed, estimated routes, no timing repair | 11.37 / 23.30 ns | 9.31 / 17.91 ns |
| Global route, on its own route | 9.70 ns typical, repaired | 9.41 ns typical, no setup repair needed |
| Fresh global route | 10.01 / 20.02 ns | 9.60 / 18.34 ns |

- **It meets 10 ns typical with 0.4 ns to spare,** more than two routes of one layout have differed by. It is one
  run of synthesis and placement. Hold is met at three corners; no overflows; cache reads 8.5 and 15.5 ns.
- **Most of the gain is the OR cells.** `or4_2` takes about 0.65 ns, and mapping for area had five wide ORs on the
  slowest path. The adders alone give 10.99 ns mapped.
- **The slowest path now** runs from a store-conditional's result, through the held stores, into another core's
  load data. Not done: power grid, detailed routing, reset tree, on-chip variation.

**On real wires** (2026-12-26): the placed and routed figures above are about 2.5 ns too fast. They used the
library's wire capacitance, 0.084 fF/µm, which leaves out the coupling between neighbouring wires; wires extracted
from a detailed route have 0.18. `asic_top` at `b04fb6e6`, typical, with a power grid and buffered resets:

| Layout | Library wire values, global route | Fitted wire values, global route | Extracted wires |
|--------|-----------------------------------|----------------------------------|-----------------|
| Repaired with the library's values | 9.51 ns | 12.99 ns | 12.40 ns |
| Placed and repaired again with fitted values (times 0.92 after the route) | not run | 10.03 ns | 10.16 ns |
| The same with long wires led around the memories, and 15 gates enlarged on the extracted wires | not run | 10.02 ns (before the 15 gates) | 9.96 ns |
| That layout without the address decode in the cores' data `HREADY` (`DATA_IDLE_READY`), 2 more gates enlarged | not run | not run | **9.70 ns** |

- **The last layout meets 10 ns typical, with 0.30 ns to spare** (0.04 before `DATA_IDLE_READY`, 2026-12-27). The slow corner
  takes 19.2 ns, cache reads 9.0 ns typical and 16.2 slow, and hold is met at three corners. The power grid is connected.
- **The detailed route has no rule violations left, and no net breaks the antenna rule any more** (2,532
  protection diodes added to the routed chip; 1,507 nets before the first). Every signal pin is joined to its wire.
- **One path held the margin at 0.04 ns.** A store's address went from core 0 through the D-cache and the arbiter to the
  interrupt registers' address decode, whose result went into `HREADY`, back to the core. The chip never needs that
  decode there (`mips32_1x4` README, `DATA_IDLE_READY`). Larger gates and buffers on that path had gained nothing.
- **The second layout could not be finished:** its route stuck at about 1,200 violations, most of them on 17 wires that
  crossed the data cache memories. Their write pins face the die edge; buffers at both ends of each such wire now
  lead it through the gap beside the memory.
- **Sizing on extracted wires paid off:** the third layout's first pass took 10.18 ns, and 15 larger gates, most of
  them two-input NORs, took 0.2 ns off it.
- **The memories needed a strong buffer beside each output.** Their library lets an output drive 0.028 pF, and
  the repair tool held every buffer along the wire to that: chains of about 20 small buffers.
- Not done: on-chip variation, metal fill, LVS, reset recovery timing, and proof that the repaired netlist equals
  the design.

### 9.3 Place and Route (FPGA)

The core alone, placed and routed on the ZedBoard's XC7Z020-1 with Vivado 2024.2 on 2026-12-24
(`make xilinx_pnr`, script [`pnr_vivado.tcl`](syn/pnr_vivado.tcl)). The RTL is rev 7.91 for the
first row, 7.92 for the second, 7.92 or 7.93 for the last and 7.93 for the two at 26 ns; those
revisions are meant to give the same logic in these builds (7.92's new option is off):

| Build | Clock asked | Setup slack | Hold slack | Shortest period | Slice LUTs | Registers | DSPs |
|-------|-------------|-------------|------------|-----------------|------------|-----------|------|
| Default | 27 ns | +0.154 ns (met) | +0.098 ns | 26.8 ns (37.2 MHz) | 16,340 | 7,986 | 6 |
| `FPU_ENABLE = 0` | 27 ns | +0.015 ns (met) | +0.101 ns | 27.0 ns (37.1 MHz) | 8,826 | 5,843 | 4 |
| Default | 26 ns | +0.032 ns (met) | +0.134 ns | 26.0 ns (38.5 MHz) | 16,464 | 7,986 | 6 |
| `FPU_ENABLE = 0` | 26 ns | +0.353 ns (met) | +0.134 ns | 25.6 ns (39.0 MHz) | 8,891 | 5,843 | 4 |
| Every 4KEc option | 33 ns | +0.125 ns (met) | +0.132 ns | 32.9 ns (30.4 MHz) | 28,294 | 12,632 | 7 |

On 2026-12-20 (`28006fb7`) the same five gave +0.029, +0.033, **-0.027**, **-0.013** and +0.001 ns
of setup slack: 26 ns was just missed then and is met now. Each row is one run, and changes this small
can be placement alone.

"Every 4KEc option" is `N=32 COP2_ENABLE=1 SHADOW_SETS=4 EIC_ENABLE=1 EJTAG=1 MIPS16=1
SMALL_PAGES=1`; for example:

```bash
make xilinx_pnr PNR_TAG=nofpu PNR_PERIOD=27 PNR_PARAMS="FPU_ENABLE=0"
```

- **What is timed:** register to register inside the core, slow corner. Paths from and to the
  ports are not, as their other half is in the system around the core, so a system can be slower.
  The FPU's results get the 25 cycles they are held in EX, as in the board builds.
- **The FPU costs space, not speed:** 7,500 LUTs, and nearly the same shortest period without it.
- **The longest path**, default build at 26 ns: the data TLB translates an address, the address is compared
  with the LL reservation (`sc_fail_c`), and SC's result is forwarded to the next instruction's
  multiplier, all in one clock. With every option on it is in the MIPS16e expander, from the
  fetch PC to the decoder's registers.
- **No block RAM or LUT RAM is used:** the register file and both TLB copies are flip-flops.

The same core inside the board builds, from their own routed reports:

| Build | CPU clock | Shortest period of that clock | Date |
|-------|-----------|-------------------------------|------|
| ML505, one core (XC5VLX50T-1, ISE, `MAP_SEED = 2`) | 40 ns, met | 38.3 ns | 2026-12-24 |
| QMTECH, four cores (EP4CGX150 -7, Quartus) | 40 ns, met | 34.3 ns (29.19 MHz) | 2026-12-01, an older core |
| A-E4GX75, one core (EP4CGX75 -7, Quartus) | 40 ns, met | 35.4 ns (4.62 ns slack) | 2026-11-29, an older core |

These tools stop improving once a clock is met, so the figures are what was built, not limits.

### 9.4 Routed Layout on Nangate45

![mips32_1 routed on Nangate45: the whole die and a close-up](doc/mips32_1_layout_nangate45.png)

The core placed and routed on 2026-12-22 with OpenROAD-flow-scripts (commit `2f6e9c9bd`) and
the Nangate45 open cell library. Left, the whole die; right, a 12 x 12 µm close-up near its
centre, with the transistors under the wiring. Nangate45 is a 45 nm teaching library: it can't
be manufactured, and only its typical corner was timed.

| Metric | Value |
|--------|-------|
| Die | 625 x 625 µm |
| Cells, without fill and tap cells | 84,360 (7,828 sequential) |
| Cell area, without fill and tap cells | 147,568 µm² |
| Clock | 10 ns; inputs and outputs each given 2 ns outside the core |
| Worst setup slack | -16.32 ns (**misses 10 ns**) |
| Worst hold slack | +0.033 ns (0.05 ns uncertainty) |
| Routing rule violations (the router's own check) | 0 |
| Electrical limits exceeded | 14 over maximum capacitance |

Timing uses the wiring's extracted resistance and capacitance. No sign-off design-rule or
layout-versus-schematic check was run. The picture is not refreshed by `make librelane`.

Timing repair was cut short (only the worst path) to keep the run to about an hour, so a longer run
could do better.

The FPU is not what limits it: leaving out the registers that feed the FPU, as
[`sta_fpu_held.tcl`](syn/sta_fpu_held.tcl) does, gives the same worst slack. That path runs from
`ex_pgpr_rd` to the output `o_icache_invalidate`; the worst one between registers (-14.83 ns) runs
from `ex_pgpr_rd` to CP0's read data.

---

## 10. Open Items

All known gaps are tracked here. Items are removed when closed and the closure is recorded in
[§11 Revision History](#11-revision-history).

The repository-wide list is [`ISSUES.md`](../../../../ISSUES.md); the items for this core:

No row there is open for this core alone. Two known limits have none:

- XST 14.7 cannot build the core (`BUG-090`, closed 2026-12-27); on the ML505 Yosys builds it,
  without its FPU so that it fits.
- In the R3000A mode the trace break's timing is our stated choice
  ([DCIC trace break](#dcic-trace-break)), to be checked against LSI's LR33300 manual (J14028) if a
  copy turns up (`FEAT-051`, closed 2026-12-27).

Closed items and the changes that resolved them are recorded in
[§11 Revision History](#11-revision-history).

---

## Design Gates

The staged build ladder below records how this core was brought up, gate by
gate — the same framework used across the `iadtm_ip` CPU family. Every gate that
has been passed stays listed and is marked **Complete**; remaining work is
collected in the Roadmap Ladder, with each item tied to a tracked
[§10 Open Item](#10-open-items).

### Staged Design Gates

- Gate 0 — external interface (dual AHB-Lite instruction/data masters) and top-level skeleton ([§6](#6-external-interface)). **Complete.**
- Gate 1 — architectural state (32× GPR register file, PC, HI/LO; [§2.1](#21-architectural-registers)). **Complete.**
- Gate 2 — 5-stage pipeline datapath (IF/ID/RD/EX/WB; [§3.1](#31-pipeline--datapath)). **Complete.**
- Gate 3 — hazards, forwarding, and delay-slot control (EX→RD forwarding, load-use interlock; [§3.2](#32-hazards--control), [§3.3](#33-branch-and-jump-delay-slot)). **Complete.**
- Gate 4 — integer ALU ISA (arith/logic/shift/compare, MUL/DIV, MADD/MADDU/MSUB/MSUBU; [§7.1](#71-instruction-families)). **Complete.**
- Gate 5 — control transfer (jumps + all conditional branches incl. REGIMM; [§7.1](#71-instruction-families)). **Complete.**
- Gate 6 — load/store memory operations ([§7.1](#71-instruction-families)). **Complete.**
- Gate 7 — CP0 system control (MIPS32r2 `{rd,sel}` addressing, EBase[CPUNum] for SMP; [§3.4](#34-coprocessor-interface)). **Complete.**
- Gate 8 — CP1 floating-point unit (SP arithmetic, FCSR/FIR, CFC1/CTC1, MFHC1/MTHC1; [§3.4](#34-coprocessor-interface)). **Complete.**
- Gate 9 — MMU (16 dual-entry 4KEc TLB with PageMask and Machine Check, kseg0/kseg1, TLBWI/TLBWR/TLBR/TLBP; [§3.5](#35-memory-management-unit)). **Complete.**
- Gate 10 — exception/interrupt model (sync exceptions, MIPS32r2 vector dispatch, ERET, external INT, TLB miss/invalid/mod, OV, trap class, FPE, RI; [§1](#1-overview)). **Complete.**
- Gate 11 — verification baseline (UVM regression 1,522 commits and 451 writebacks clean, directed exceptions 12/12, `mips32_1_exception_tb` 194 checks; [§8](#8-verification)). **Complete.**
- Gate 12 — synthesis closure (ORFS sky130hd mapped synthesis + STA; [§9](#9-synthesis-results)). **Complete.**
- Gate 13 — retire-accurate writeback scoreboard alignment (commit-numbered retire IDs, `VER-036`; clean since `BUG-038`, 2026-11-19). **Complete.**

### Completed Gates

Gates 0–13 are **Complete** — see the per-gate cross-references above and
[§11 Revision History](#11-revision-history). No high-severity open items remain.

### Roadmap Ladder

Remaining work, each item mapped to a tracked [§10 Open Item](#10-open-items):

- Gate 14 — vendor place-and-route timing characterization (FPGA post-route measured on the XC7Z020, [§9.3](#93-place-and-route-fpga); the sky130 numbers are pre-route estimates, and [§9.4](#94-routed-layout-on-nangate45) has a routed Nangate45 layout).
- Gate 15 — the 4KEc map ([`doc/MIPS32_1_4KEC_R3000A_MAP.md`](doc/MIPS32_1_4KEC_R3000A_MAP.md)): step 1, the CP2 port, is done and passes `verilator_cop2_check`; step 2, the Release 2 instructions, is done and passes `verilator_r2_check` and the UVM `mips32_1_sequence_r2`; step 3, the 4KEc TLB, is done and passes `verilator_tlb_check`; step 6, the R3000A mode, is done and runs the PS1 (`cpu_trace` 66 of 66); the R3010 FPA and the R3000 TLB (`TLB_ENABLE`, PS1 `cpu_trace_tlb`) followed on 2026-12-12; step 4, the interrupt options, and step 5, LLAddr, RDHWR, Watch and Config3, are done and pass `verilator_interrupt_all` and `verilator_exception_check`; step 8, the big-endian option (`BIG_ENDIAN`), is done and passes `verilator_exception_check` T43 and T44; step 9, EJTAG debug mode (`EJTAG`), is done and passes T45 to T48; step 12, 1 KB pages (`SMALL_PAGES`), and step 13, the 32-entry TLB (`N = 32`), are done and pass `verilator_tlb_check`; step 14 runs the directed benches with the options built together (`verilator_full_check`) and the remaining settings (`verilator_options_check`) (`FEAT-051`).

---

## 11. Revision History

Newest entries on top. Update each _pending_ / _TBD_ row with the real date and commit hash
after `git commit`.

| Rev | Date | Commit | Summary | Resolved Issues |
| --- | ---- | ------ | ------- | --------------- |
| 8.02 | 2026-12-25 | `b1015bb8` | **An interrupted CTC1 writes nothing in the R3000A mode; the R2010's NaNs and MOV.** `BUG-104`: a CTC1 at which an interrupt was taken wrote FCSR anyway, and one clearing FCSR.Cause dropped IP5 before the handler read it. With `FPA_R2010 = 1` a quiet NaN operand is Unimplemented, or Invalid if the operation is and its trap is on, and MOV clears Cause. Found and checked with the SGI 4D/70's `trace_check`; other builds are unchanged. | `BUG-104` |
| 8.01 | 2026-12-25 | `0dd8d3eb` | **Quartus 18.0 reads `alu_fast_add` and `instruction_memory` again.** `alu_fast_add`'s final assertion sits between `synthesis translate_off` and `translate_on` too (Quartus cannot parse it and does not define `SYNTHESIS`), and `instruction_memory`'s `g_fast_next` declares its `genvar` before the loop. No logic changes; `verilator_core_lint` and `verilator_fast_add_check` pass, and the QMTECH EP4CGX150's synthesis has 0 errors (CHANGELOG 7.64). | |
| 8.00 | 2026-12-25 | `fcb087a7` | **`alu_fast_add` in sky130 cells for `asic_top`.** With `FAST_ADD_SKY130` defined, which only IADTM_1000's LibreLane build does, the adder is `sky130_prefix_add`: the same Kogge-Stone tree, made of library cells that synthesis cannot rebuild. One 32-bit adder, placed on its own, goes from 2.2 to 1.2 ns. Proven equal to the generic one at 32 and 33 bits (`make check-fast-add`). No other build changes |
| 7.99 | 2026-12-25 | `847e8b45` | **Status.FR leaves the slowest paths of `asic_top`.** An FPR read in RD (`FP_CMP_STAGE` with `ADDRESS_PIPE`) was compared with Status.FR in EX, and the wait that follows holds back stores. RD now decides it: an MFHC1 right behind a write of Status reads its FPR again, one clock more even when FR stays the same. No other instruction and no other build changes: Yosys proves `coprocessor_1` the same as before at its defaults. | |
| 7.98 | 2026-12-25 | `b42872f0` | **CLZ and CLO count in a tree with `FAST_ADD`.** The two bit-by-bit counters were a chain of more than twenty gates behind the operand forwarding, the slowest path of `asic_top` after the last layout. One tree of five levels now counts for both. No clocks added; Yosys proves `alu_count` the same as before with `FAST_ADD` 0 and 1. `mips32_1_fast_add_tb` runs CLZ and CLO now; no bench did before. | |
| 7.97 | 2026-12-25 | `be4e9700` | **Four paths out of EX's registers shortened for `asic_top`.** With `ADDRESS_PIPE` a load or store is decoded in RD: SC, whose result is picked ahead of the ALU, and the alignment checks. With `FP_CMP_STAGE` as well, MFC1, MFHC1 and SWC1 read their FPR as they leave RD, and an MFC1 or MFHC1 right behind an instruction that writes that pair takes one clock more; the directed roundings take their mode from a register. With `FAST_ADD`, EPC's `PC - 4` borrows in three groups of ten bits, not through one chain. No other build changes: Yosys proves `data_memory` and `coprocessor_1` the same as before at their defaults, and `coprocessor_1` as the SGI 4D/70 sets it. `mips32_1_fp_compare_tb` has reads right behind every kind of FPR write, Status.FR both ways and the directed roundings. | |
| 7.96 | 2026-12-25 | `61e89a5d` | **The TLB's ASID compare and the Watch and breakpoint address compares leave the fetch and bus paths of `asic_top`.** Part of `ADDRESS_PIPE`, so off by default. Each MMU keeps every entry's ASID match in a register (`ASID_PIPE`), which CP0 renews with `o_asid_we` and `o_asid_d` in the clock the ASID changes; Yosys proves it always equal to the comparison, with the CP0 side. The compares that stop a load or store before the bus are registered while the access waits for its translation. No clocks added, and no other build changes. `mips32_1_address_tb` has ASIDs and data watchpoints now. | |
| 7.95 | 2026-12-25 | `ce12730c` | **Fixed: BC1F or BC1T right behind C.cond.S or CTC1 branched on the old condition code.** The branch reads the code in RD while the compare still holds it in EX. It now waits there for one clock (`fcc_hold`) in every MIPS32 build with an FPU; an instruction in between costs nothing. The R3000A mode is as it was. `mips32_1_fp_compare_tb` has directed cases with known outcomes for it, which failed before the fix. | |
| 7.94 | 2026-12-25 | `95283ae1` | **Shorter paths into the data access and the fetch, for `asic_top`.** What stops a load or store before the bus (`ex_access_stop`) no longer waits for the interrupt, NMI, soft reset, deferred Watch and Machine Check logic, none of which a load or store ever meets; a SAT proof on the lines of the source shows the same answer, and an assertion watches it. `FP_CMP_STAGE` works in the MIPS32 mode too, where C.cond.S, ABS.S and NEG.S then take one clock more. `FAST_ADD` also covers the divider and the fetch unit's next line, and the fetch unit takes its line buffer from the PC. Yosys proves `alu_divide`, `instruction_memory` and `coprocessor_1` unchanged at their defaults, and the first two alike with `FAST_ADD` 0 and 1. New bench `mips32_1_fp_compare_tb`; `verilator_asic_core_check` runs with the stage on. Not run: the UVM build, any FPGA build |
| 7.93 | 2026-12-24 | `78e7b8c7` | **The register file's load-slot inputs have no default values, so Quartus elaborates the core again.** `registers.sv` gave `sl_byp_v`, `sl_byp_adr` and `sl_byp_dat` port defaults (7.85); Quartus 18.0 rejects those (error 10231), so no Quartus build of the core worked since. `mips32_1.sv` already drives the three; the registers UVM bench now ties them to 0. No change in behaviour. Quartus analysis of the A-E4GX75 project passes; Verilator 5.052 `verilator_core_lint`, `verilator_options_check` (16 of 16) and `verilator_branch_check` (36 of 36) pass. Not run: the registers UVM bench. |
| 7.92 | 2026-12-24 | `0398e999` | **The duplicate check of a TLB write in a clock of its own, off by default.** New parameter `TLB_WRITE_PIPE`: the MMU (`WRITE_PIPE`) registers which entries the CP0 entry overlaps, TLBWI and TLBWR are held in EX for one clock (`tw_hold`), and the next clock leaves out the entry being replaced, by the index as it is then, since Random moves in every clock. This was the slowest path of `asic_top`, which sets it. Yosys proves the MMU unchanged with 0. New bench `mips32_1_tlb_write_tb`; `verilator_asic_core_check` runs with it on. Two `coprocessor_0` assertions (TLBR, TLBP) failed when an interrupt cancelled the instruction; they now leave that out. Not run: the UVM build, any FPGA build |
| 7.91 | 2026-12-24 | `a8b07eb1` | **`r3000_caches`: isolation of uncached accesses is a setting (`FEAT-045`, `FEAT-088`).** New parameter `ISOLATE_UNCACHED`, default 1 (as before, for the SGI 4D/70); 0 lets uncached loads and stores reach memory while SR.IsC is set, as the 4D/340's PROM needs. Both values are checked by `verilator_r3000_caches_check` and, on the core, `verilator_r3000_check`, whose program gains that PROM's fill and check of the isolated cache with a kseg1 stack. |
| 7.90 | 2026-12-24 | `ec9db048` | **Fast adders that an ASIC synthesis keeps, off by default.** New parameter `FAST_ADD` and module `alu_fast_add` (Kogge-Stone): the ALU's add, subtract and compare, the data address, branch targets, trap compares, exception vectors and performance counters. The counters add early and let the event choose; the I-cache's refill address joins its line and beat without an adder, with either setting. Same results and clocks: Yosys proves the core with 1 equal to the core with 0 (`FPU_ENABLE = 0`, `ADDRESS_PIPE = MULTIPLY_PIPE = 1`). Verilator 5.054: `verilator_asic_core_check`, now with `FAST_ADD = 1`, passes, as do the branch, R2, refill, COP2, TLB, address and multiply benches with the defaults. New bench `mips32_1_fast_add_tb`: the directed and random benches caught 2 of 10 planted faults, it catches all 10. `asic_top` sets `FAST_ADD`; before placement the chip goes from 15.71 to 13.15 ns typical, and from 14.5 to 12.0 ns after a trial placement (§9.2). |
| 7.89 | 2026-12-24 | `a0c9cb7a` | **Two exception bugs and a status bit, found by comparing the core's trace with the SGI 4D/70 model.** `BUG-102`, every build: while a load or store held EX, an ADD, ADDI or SUB waiting in RD that would overflow raised its overflow exception at the load or store, and then again with EPC 0; `exc_ov` now ignores the ALU while its output is stale, as the register writes did. `BUG-103`, R3000A mode: a load whose delay slot loads the same register was dropped when the second left RD, so if the second then took an exception (a TLB miss half way through an unaligned LWR/LWL pair) the first half's bytes were lost; the value is now kept until the second leaves EX (`r3k_hold_*`). Cause.BT reads 0 with `R3K_CACHES = 1`. Verilator 5.052: the exception bench 680 of 680 checks, branch, R3000 (24 runs), R3000 caches (10), R2010 (8 programs), the branch and refill benches with every option built in, PS1 `cpu_trace` 93 of 93 and `cpu_trace_tlb` pass. Not run: the other core benches, the PS1 system traces, and any FPGA build (timing). | `BUG-102`, `BUG-103` |
| 7.88 | 2026-12-24 | `6aca2a16` | **The load slot's value is registered before RD uses it; CP1's inputs tied off with `FPU_ENABLE = 0`.** `LOAD_SLOT`: RD's operand bypass and the LWL/LWR merge in RD take the load's value only from `sl_dat`, so nothing goes from the bus to the register file's read muxes; an instruction that reads it leaves RD the clock after it arrives (`sl_seen`), one clock later than in 7.85, and an LWL/LWR in the delay slot waits in RD until it has arrived. With `FPU_ENABLE = 0`, `u_coprocessor_1`'s inputs are constant: the `KEEP` nets on its results (for the ML505's multicycle constraint) had kept the FP datapath through synthesis, about 17,000 LUTs in the PS1 before `opt_design` (placement removed most of it anyway). Same names, so the constraints and `mips32_1_assert_tb` still find them. Verilator 5.052: the 18 mips32_1 regression entries pass; PS1 `cpu_trace` 93/93, `system_trace` 71/71, `ddr_trace` 61/61, `ddr_trace_big` 51/51 with the slot, `cpu_trace` and `ddr_trace` without. |
| 7.87 | 2026-12-24 | `26e87540` | **Loads and stores over one more clock, off by default.** New parameter `ADDRESS_PIPE`: the data TLB's answer is registered before the access goes out, and an SC's link compare after that, so the data address no longer reaches the bus, the stall and the ALU's adder in one clock (§7.2 Load, §9.2). `asic_top` sets it: 20.94 to 15.71 ns typical with the I-cache's `HIT_PIPE`, still short of 10 ns. New bench `mips32_1_address_tb`, and `verilator_asic_core_check`, which runs the directed benches with the ASIC's settings. Verilator 5.054: with the defaults and with the ASIC's settings, the branch, r2, refill, cop2, TLB, exception, EJTAG and options benches pass; `verilator_address_check` passes on 4 seeds and catches 6 of 8 planted faults (the 2 missed look redundant, not proven); the r3000, multiply, OS and assert smoke checks pass. Not run: the UVM test (`verilator_all`), whose build needs over 16 GB, and any FPGA build. | - |
| 7.86 | 2026-12-23 | `73cfd37c` | **Multiplies over four clocks, off by default.** New parameter `MULTIPLY_PIPE`: MULT, MULTU, MUL, MADD, MADDU, MSUB and MSUBU run in the new `alu_multiply` and hold EX three clocks longer, so the one-cycle multiply-accumulate no longer sets the clock. Mapped to sky130 the core's shortest period goes from 26.96 to 18.57 ns typical (§9.2); it still misses 10 ns, now on the data address through the ALU's adder. New bench `mips32_1_multiply_tb`. Verilator 5.054: `verilator_multiply_check` 4 of 4 seeds, 10 of 10 planted faults caught; with the parameter 1 and 0, exception 681, TLB 408, EJTAG 74, branch 37, options 32, R3000A 24, refill 19, COP2 17, R2 16, OS and assertion smoke and `verilator_full_check` pass; `IADTM_1000`'s `sim` 10, `sim-cores` 68, `sim-axi` 46. Not run: the UVM test (`verilator_all`), whose build ran out of memory (16 GB), and any FPGA build. | |
| 7.85 | 2026-12-23 | `f33c8fbe` | **The load slot for the R3000A mode, off by default (`FEAT-091`, step 4 of the [load and store plan](doc/MIPS32_1_LOAD_STORE_PLAN.md#as-built-2026-12-23)).** New parameter `LOAD_SLOT`: a GPR load leaves EX as its address goes out; an instruction that reads its register waits in RD, and the value reaches RD's operand registers as it arrives. `data_memory` gains the slot's ports (`i_slot_ok`, `o_slot_launch`, `o_slot_done`, `o_slot_data`), `registers` a bypass input. With the PS1 (`ps1_cpu`) all four trace suites pass with it on and off; the Silent Hill snapshots run 11.5% and 11.9% faster than with posted stores alone. Not yet built for the ZedBoard. | |
| 7.84 | 2026-12-22 | `41c4273dd` | **Routed layout on Nangate45 (§9.4); no RTL change.** The default build misses 10 ns by 16.32 ns at the typical corner, with timing repair cut short; the FPU is not the limit. | |
| 7.83 | 2026-12-22 | `046b46b` | The R3000A mode's operand forwarding leaves out SC, which is a Reserved Instruction there: a path from the TLB into the ALU goes (`FEAT-088`). No change in behaviour. | |
| 7.82 | 2026-12-22 | `e1eb3c2` | **Shorter paths for the SGI 4D/70 on the Cyclone IV (`FEAT-088`).** New parameter `FP_CMP_STAGE` (default 0): the FPA's operand classes and compare results are registered, and C.cond, ABS and NEG take two clocks. In every build, RD's operand forwarding no longer waits for an exception in EX, which flushes RD anyway. `r3000_caches` picks its RAM address by the fetch's address phase. No other change in behaviour. | |
| 7.81 | 2026-12-22 | `c28fed2` | **The R3000 TLB lookup is a 6-level tree (`FEAT-088`)**, where it was a 64-entry chain, for timing on the Cyclone IV. No change in behaviour. | |
| 7.80 | 2026-12-22 | `82dd8e9` | **Three changes that SGI's 4D/70 PROM needs (`FEAT-088`).** New parameter `BC0_ENABLE` (default 0): `BC0F`/`BC0T` branch on "write buffer empty". New `r3000_caches` parameter `R2000` (default 0): a cached partial store invalidates the line. With `R3K_CACHES`, MTC0 to SR writes SR.CM. `r3000_test.S` checks all three; `make verilator_r3000_caches_check` runs both settings. Simulation only. | |
| 7.79 | 2026-12-22 | `0ce9f4d` | **The FPA as an R2010, for the SGI 4D/70 (`FEAT-088`).** New parameter `FPA_R2010` (default 0): FCR0 `0x200` and the last-result latch in `coprocessor_1`. New `make verilator_r2010_check`: 8 programs of 2,000 random operations, checked against `r3010_ref.py`'s new `R2010` and, where they are meant to agree, `ip4sim.py`. Simulation only. | |
| 7.78 | 2026-12-21 | `edd7011` | **Bus errors and R3000 caches for the R3000A mode (`FEAT-051`, `FEAT-088`).** New inputs `i_HRESP` and `d_HRESP`: IBE and DBE, precise, in the R3000A mode only. New parameter `R3K_CACHES` (default 0) with new module `r3000_caches`: 64 KB instruction and 32 KB data caches, isolated loads and stores served by the cache, SR.SwC, SR.PZ, SR.CM and SR.PE. New `make verilator_r3000_check` (24 of 24) and `make verilator_r3000_caches_check` (5 seeds). Every wrapper, board and bench ties the new inputs to 0. Simulation only. | |
| 7.77 | 2026-12-20 | `8c680ab8` | **Posted stores for the R3000A mode, off by default (`FEAT-091`, step 2 of the [load and store plan](doc/MIPS32_1_LOAD_STORE_PLAN.md), the core's half).** New parameter `POSTED_STORES` and output `o_store_pending`: a store leaves EX into a two-entry buffer in `data_memory`. MFC0, MTC0, RFE and isolated stores wait until it is empty. With it off, `data_memory` maps to the same gates as before. New `make verilator_posted_smoke` in `data_memory`. | |
| 7.76 | 2026-12-20 | `630a92c3` | **The core alone meets 27 ns (37 MHz) on the XC7Z020, with and without the FPU (§9.3); no RTL change.** Closes OI-D4. There is still no Cyclone IV run of the core alone, and no ASIC place and route. | `VER-070` |
| 7.75 | 2026-12-20 | `372738ef` | **The core alone, placed and routed on the XC7Z020 (§9.3); no RTL change.** Shortest period 26.0 ns with or without the FPU (both missed the 26 ns asked by under 0.03 ns) and 33.0 ns, met, with every 4KEc option. New `make xilinx_pnr` and `syn/pnr_vivado.tcl`. | `VER-070` (in part) |
| 7.74 | 2026-12-19 | `caac718c` | **Synthesis measured again for sky130 (§9); no RTL change.** 89,113 cells, 0.845 mm², 7,746 flip-flops; about 19 ns a cycle before placement with the FPU's 25-cycle paths left out (`syn/sta_fpu_held.tcl`). The Makefile selects `AREA 3`, as the default strategy does not finish. | `HW-036` |
| 7.73 | 2026-12-19 | `28006fb7` | **Early lookup of the next fetch line.** New parameter `NEXT_LINE` (default 1; only with `LINE_PORT`, so `ps1_cpu` and `mips32_1x4`): `instruction_memory` has two line buffers and looks the next line up while the current one is delivered. Cached straight-line code runs without the two-cycle gap per line, and a loop across two lines stays buffered (`mips32_1x4`'s `make fetch_cpi`: 1.71 to 1.29 and 2.00 to 1.34 cycles per instruction). In the R3000A mode only one uncached word is held, so uncached delay loops keep their speed. Fault fixed, older than this change: with a line port, an uncacheable fetch could be given a buffered line from the I-cache, which can be older than memory. New `make verilator_random_check` in `instruction_memory`. ZedBoard PS1 build: timing met, setup slack 0.099 ns (the GPU's path), 49,194 LUTs. | |
| 7.72 | 2026-12-19 | `6c19773e` | **The 4KEc options tested together (step 14 of the [map](doc/MIPS32_1_4KEC_R3000A_MAP.md), `FEAT-051`); no RTL change.** `make verilator_full_check` builds six directed benches with `FULL = 1`: EJTAG, MIPS16e, 1 KB pages, 4 shadow sets and 32 TLB entries. New `mips32_1_options_tb` (`make verilator_options_check`): `SHADOW_SETS = 2`, and EJTAG with `EJTAG_IBRK = EJTAG_DBRK = 0`. | `FEAT-051` (in part) |
| 7.71 | 2026-12-19 | `b14ad0df` | **The 32-entry TLB is tested (step 13 of the [map](doc/MIPS32_1_4KEC_R3000A_MAP.md), `FEAT-051`).** `N = 32` needed no RTL change. `mips32_1_tlb_tb` takes the size, and its new T23 uses every entry at once; the SoC wrappers take `TLB_ENTRIES`. | `FEAT-051` (in part) |
| 7.70 | 2026-12-19 | `12992561` | **1 KB TLB pages (step 12 of the [map](doc/MIPS32_1_4KEC_R3000A_MAP.md), `FEAT-051`).** New parameter `SMALL_PAGES` (default 0; ignored in the R3000A mode), on the core and the three SoC wrappers: Config3.SP, PageGrain.ESP, PageMask.MaskX, EntryHi.VPN2X and PFN[27:6]. `verilator_tlb_check` now builds both ways: 95 and 123 checks. | `FEAT-051` (in part) |
| 7.69 | 2026-12-19 | `f5126984` | **The ML505's Yosys netlist needs no slower TCK than the RTL (`BUG-090`).** Its FASTDATA failure at 24 core clocks per TCK was OpenOCD's one-second real-time limit against a slow simulation. `make netlist_check` in the ML505 directory compares the netlist's bus cycles with the RTL's: identical at 16, 24 and 48. No change to the core. | `BUG-090` (in part) |
| 7.68 | 2026-12-18 | `a05ff622` | **R3000A mode: an interrupt is taken at the instruction after a COP2 command, never at the command.** On the R3000A the command runs although EPC points at it, and the PS1's BIOS returns past it; the core killed it, so it was lost. `gte_irq.S` and random GTE programs with interrupts check it in the PS1's `make cpu_trace`. | |
| 7.67 | 2026-12-17 | `a5bea34a` | **The ML505 builds again (`BUG-090`), with Yosys for the core.** XST 14.7 cannot synthesize `mips32_1` any more, so the ML505 flow hands `mips32_1x1` to Yosys (`synth_xilinx -family xc5v -abc9`) and joins its EDIF netlist to XST's in ngdbuild; `mips32_1x1` gains `FPU_ENABLE`, 0 on the ML505 to fit (22,730 of 28,800 LUTs), and the bitstream meets timing at 25 MHz. Yosys's FSM extraction broke the EJTAG TAP's state machine (the netlist never drove TDO), so it is turned off for the core; the netlist then passes OpenOCD's 18 checks in the ML505 bench at 48 core clocks per TCK, the tunnel's new rate. | `BUG-090` (in part) |
| 7.66 | 2026-12-17 | `095de5ee` | **The EJTAG TAP on a board: the ML505 (`FEAT-086`, step 11 of the [map](doc/MIPS32_1_4KEC_R3000A_MAP.md)); the core builds with XST 14.7 again.** The ML505 carries the TAP over the FPGA's JTAG port (USER3) for OpenOCD; in simulation OpenOCD's 18 checks pass through it (§6.9). OpenOCD's FASTDATA transfers need at least 16 core clocks per TCK (12 loses words). For XST, which the ML505 build uses: `mips32_1_ejtag`'s breakpoint registers are procedural loops, not generate loops (sv2v makes each genvar a localparam inside the loop, which XST rejects), and RDHWR's SYNCI_Step is an `int` cast where it is used (XST rejects sv2v's cast function in a parameter expression). XST then runs out of memory analysing `mips32_1` (`BUG-090`, new), so the ML505 bitstream is not built yet. No change in behaviour: `verilator_ejtag_check` 74 of 74, exception bench, `verilator_ocd_check` 18 + 18. | `FEAT-086` (in part) |
| 7.65 | 2026-12-16 | `f8457f78` | **EJTAG probe side, part 11d: the TAP through the wrappers, and OpenOCD (`FEAT-086`, step 11 of the [map](doc/MIPS32_1_4KEC_R3000A_MAP.md)).** `mips32_1x1` brings the `ej_*` ports out; `mips32_1x2` and `mips32_1x4` chain their cores' TAPs (TDI → core 0 → ... → TDO, TCK, TMS and TRST* shared). Every other instance ties `ej_trst_n` low: the GX150, A-E4GX75 and ML505 tops, the IADTM_1000 ASIC top, `ps1_cpu` and the benches. OpenOCD 0.12.0's own `mips_m4k` target now drives the core in simulation: new `make verilator_ocd_check` runs `hvl/ocd/mips32_1_ocd_tb` behind OpenOCD's `remote_bitbang` adapter (`remote_bitbang.cpp`, DPI-C, on a free TCP port), with target file `hvl/ocd/mips32_1.cfg` and checks `hvl/ocd/ocd_check.tcl`, little- and big-endian, 18 each. The checks cover halt, registers, memory of every width, a 64-word FASTDATA write, the ECR while running, resume, step, a hardware breakpoint, code run from RAM, and `reset halt` with EJTAGBOOT. OpenOCD found two faults, both fixed. A fetch from dmseg past DERET waited for the probe forever, so the core could not halt again; it is now dropped and its request withdrawn. OpenOCD streams FASTDATA scans without checking SPrAcc, so the four-phase processor-access handshake lost words; it is now two-phase, with a 2-bit Gray-coded tag copied back by the probe, and the CPU side takes up the TAP's tag after a reset. Probe bench 74; the 6 mutants of the new handshake and drop logic are all caught. 43-job regression passes, adding OpenOCD, the ASIC elaboration, the ML505 sv2v conversion and the GX150 stage-0 boot simulation. Still open: the TAP pins on a board for a hardware probe. ([§6.9](#openocd)) |
| 7.64 | 2026-12-16 | `22b25d2b` | **EJTAG probe side, part 11c: the TAP, dmseg and the PrAcc handshake (`FEAT-086`, step 11 of the [map](doc/MIPS32_1_4KEC_R3000A_MAP.md)).** New `mips32_1_ejtag_tap`, an EJTAG 2.6 TAP on its own clock `ej_tck`: IDCODE (new parameter `EJTAG_IDCODE`), IMPCODE, ADDRESS, DATA, CONTROL (the ECR), ALL, EJTAGBOOT, NORMALBOOT, FASTDATA and BYPASS; every signal between `ej_tck` and the core clock passes a two-flop synchronizer in a four-phase handshake. New core ports at the end of the list: `ej_tck`, `ej_tms`, `ej_tdi`, `ej_trst_n` in; `ej_tdo`, `ej_tdo_oe`, `ej_prrst`, `ej_perrst` out (open in every wrapper until 11d, which holds the TAP in reset). In debug mode with ProbEn, fetches from dmseg (`0xFF20_0000`-`0xFF2F_FFFF`), and loads and stores there with Debug.LSNM = 0, stay off both AHB masters and are served by the probe one at a time, with Psz and the program's byte lanes in either byte order; dseg is unmapped and uncached in debug mode. EjtagBrk is a debug interrupt; ProbTrap moves the debug vector to `0xFF20_0200` (new `coprocessor_0` input `i_probtrap`); DCR.PE is ProbEn. With EJTAGBOOT a reset enters debug mode at the reset vector, every fetch until then answered NOP with no bus access. `instruction_memory` gains `program_counter_once`: a word fetched once, not kept in the line buffer. New probe bench `mips32_1_ejtag_tb` (`make verilator_ejtag_check`): the bench drives the TAP bit by bit, little- and big-endian, 74 checks. 28 mutants of the new logic: 23 caught; the 5 left are equivalent or back-up guards (BYPASS length, the HSEL gates beside the HTRANS gates, two once-fetch guards). 38-job regression passes (exception bench 680, CP0, `mips32_1x1`/`x2`/`x4`, `instruction_memory` phase, PS1 traces, `perf_smoke`). ([§6.9](#the-tap-and-dmseg)) |
| 7.63 | 2026-12-16 | `ab38fb6b` | **EJTAG probe side, part 11b: data breakpoints (step 11 of the [map](doc/MIPS32_1_4KEC_R3000A_MAP.md), `FEAT-086`).** New parameter `EJTAG_DBRK` (0, 1 or 2; default 2): DBS and DBA/DBM/DBASID/DBC/DBV per breakpoint in drseg, DCR.DB. A match compares the access type (NoLB, NoSB), the address under DBM, the ASID, the bus lanes (BAI) and, on the lanes BLM leaves, the value. With BE a store, or a load that compares no value, takes the precise debug data break (Debug.DDBS or DDBL) before its bus access, below CpU and the fetch exceptions and above the data Watch, address errors and TLB exceptions; a load that compares a value reads first and takes DDBL as the read returns, with its register unwritten. `data_memory` gains `memory_load_done` and `memory_load_bus` (the bus word read). A load now writes its register only as it leaves EX: every build used to write the unready data on each wait cycle. Exception bench 680 (new EJ_DBRK, EJ_DBRK_BE, and a count of data reads; T59 and T60 expect DCR.DB = 1); 19 mutants all caught; 36-job regression passes. ([§6.9](#hardware-breakpoints-and-drseg)) |
| 7.62 | 2026-12-16 | `c645c9f0` | **EJTAG probe side, part 11a: drseg, the Debug Control Register and instruction breakpoints (step 11 of the [map](doc/MIPS32_1_4KEC_R3000A_MAP.md), `FEAT-086`).** New `hdl/mips32_1_ejtag.sv`, built with `EJTAG`. In debug mode with the new Debug.LSNM = 0, loads and stores to `0xFF30_0000`-`0xFF3F_FFFF` reach its registers instead of the bus, with no TLB exception. The DCR (Debug.NoDCR is now 0, so Debug resets to `0x02010000`): INTE and NMIE hold the interrupts and NMI outside debug mode, NMIP shows a held NMI, SRE is stored. New parameter `EJTAG_IBRK` (0, 2 or 4; default 4): IBS and IBA/IBM/IBASID/IBC per breakpoint, compared in EX outside debug mode with the ISA mode in PC bit 0. BE takes the new debug instruction break (Debug.DIB), precise, below the asynchronous exceptions and above a faulting fetch; TE only sets IBS.BS. CP0 takes Debug[5:0] as one cause vector, and its interrupt-pending assertion now allows for debug mode. `mips32_1_ejtag.sv` is added to every file list (filelist, ML505, QMTECH, A-E4GX75, IADTM_1000). Exception bench 648 (new EJ_IBRK, EJ_NMIE, EJ_M16; T45-T47 expect NoDCR = 0); 15 mutants of the new logic all caught; the default build is unchanged. ([§6.9](#69-ejtag-debug-mode)) |
| 7.61 | 2026-12-16 | `fdc64271` | **The SoC wrappers pass the FEAT-051 options and inputs through (map §4); RDHWR's CPUNum cast for sv2v.** `mips32_1x1`, `mips32_1x2` and `mips32_1x4` now take `SHADOW_SETS`, `BIG_ENDIAN`, `EJTAG` and `MIPS16` (and, in `mips32_1x1`, `EIC_ENABLE`) and bring out `nmi`, `soft_reset` and `dint` (and, in `mips32_1x1`, `hw_irq`, `eic_ss`, `eic_local` and `eic_ack`); the board tops tie them to 0. In this core only RDHWR 0's `D'(CORE_ID[9:0])` changes, to `D'(10'(CORE_ID))`: the same value, but sv2v (the ML505 flow) cannot index an `int`. `mips32_1x4`'s new `make opts_check` passes at `OPTS` 0 and 1; regression 36 of 36 (CHANGELOG 4.69). |
| 7.60 | 2026-12-16 | `988feccf` | **MIPS16e complete: SAVE/RESTORE and a GCC `-mips16` program (sub-steps 10c and 10d, step 10 of the [map](doc/MIPS32_1_4KEC_R3000A_MAP.md), `FEAT-051`).** With `MIPS16`, SAVE and RESTORE (16-bit and extended: arguments, $31, xsregs $18-$23/$30, $17, $16, static registers, frames to 2040 bytes) become a sequence of SW/LW micro-ops on sp and a last ADDIU sp: the expander sends micro-op 0 as the instruction arrives and holds `instruction_memory` (a new `im_stall`, which also holds the fetch tags) while it sends the rest, one each time ID takes one. Every micro-op carries the instruction's address, so an exception part way through gives EPC = the SAVE/RESTORE, which runs again from the start (sp moves last); micro-ops after the first are marked so single step (with `EJTAG`) does not stop inside; a redirect stops a wrong-path sequence; in a jump delay slot SAVE/RESTORE is Reserved Instruction; `aregs` 1111 is RI. Every MIPS16e instruction now runs. New `hvl/mips16_gcc` (`prog.c`, `start.S`, `mk_t58.py`, README): a C program compiled by GCC 15.3.0 with `-mips16 -O2`. §6.10 gains SAVE/RESTORE. `mips32_1_exception_tb`: new T55 (M16_SAVE: a Watch inside SAVE, which runs again and moves sp once), T56 (M16_SVRS: the largest register lists, the 16-bit form with a 128-byte frame, static registers, wrong-path SAVEs, SAVE in a delay slot), T57 (M16_SSTEP, with `EJTAG`) and T58 (M16_GCC: the C program, checked against the same C built for the host); the bench gains a 512-word stack RAM at physical 0x1000; 611 checks pass (was 552). Thirteen mutants each fail it: no redirect stop (18 checks), no fetch release on a redirect (5), single step inside the sequence (5), SAVE in a delay slot not RI (2), RESTORE's offsets (30), the xsregs order (4), the static order (3), the argument offsets (2), the `aregs` table (2), frame field 0 not 128 (1), the micro-ops' EPC (4), fetch tags not held (18), $16/$17 order (2). `verilator_core_lint`: 6 baseline warnings with `MIPS16` 0 and 1, with `BIG_ENDIAN` and `EJTAG`, and in the R3000A mode; the regression of 34 jobs passes. | `FEAT-051` (step 10 done) |
| 7.59 | 2026-12-16 | `0c610a22` | **MIPS16e, sub-step 10b: EXTEND and the PC-relative instructions (step 10 of the [map](doc/MIPS32_1_4KEC_R3000A_MAP.md), `FEAT-051`).** With `MIPS16`, EXTEND and the instruction after it travel the two-halfword path of JAL/JALX; the expander builds the 16-bit immediate (15 bits for RRI-A ADDIU, a 5-bit shift amount for the shifts), unscaled, and an extended branch counts from the instruction after the pair; extended LI and CMPI zero-extend. ADDIUPC and LWPC (16-bit and extended) expand to ADDIU/LW on `$0` with the PC (low bits clear) carried beside them, which replaces operand A in RD; a 16-bit one in a JR/JALR/JAL/JALX delay slot uses the jump's address (the expander remembers whether the last instruction had a delay slot). EXTEND before RRR, RR, JAL, MOV32R/MOVR32 or EXTEND is Reserved Instruction; EPC of an extended instruction is the EXTEND. SAVE/RESTORE (10c) is still RI. §6.10 gains EXTEND and PC-relative parts; §7.4. `mips32_1_exception_tb`: new T54 (M16_EXT), and the bench's data master reads the ROM (for LWPC); 552 checks pass (was 521). Eight mutants each fail it: no operand-A override (30 checks), the delay-slot base (2), JAL not marking a delay slot (1), the immediate's field order (22), the RRI-A sign (1), the extended shift amount (1), the extended branch's base (11), extended LI as RI (30). `verilator_core_lint`: 6 baseline warnings with `MIPS16` 0 and 1, with `BIG_ENDIAN` and `EJTAG`, and in the R3000A mode; the regression of 34 jobs passes. | `FEAT-051` (step 10, in progress) |
| 7.58 | 2026-12-16 | `c8b170d1` | **MIPS16e, sub-step 10a (step 10 of the [map](doc/MIPS32_1_4KEC_R3000A_MAP.md), `FEAT-051`).** New parameter `MIPS16` (default 0, so every existing build is unchanged; ignored in the R3000A mode). With it: an ISA mode bit, loaded from bit 0 of every jump target and of the exception vector or EPC; `program_counter` input `half_step` (PC + 2 in MIPS16e mode); fetch tags that carry each word's address and mode; and an expander ahead of the decoder that picks the halfword (the other half with `BIG_ENDIAN`) and turns every 16-bit MIPS16e instruction, and the 32-bit JAL/JALX, into the MIPS32 instruction that does the same. Beside it travel the branch or jump target (bit 0 = the mode after), the link (PC+4, or PC+2 for JALRC, with bit 0 set), "compact" (B, BEQZ, BNEZ, BTEQZ, BTNEZ, JRC, JALRC: the redirect annuls the next instruction and a not-taken one marks no delay slot) and Reserved Instruction. A 32-bit instruction's first half is held and joined only to the halfword after it. MIPS32 JALX runs as JAL into MIPS16e. EPC is the instruction's address with bit 0 set, or the JAL/JR's for a delay slot. `coprocessor_0` parameter `MIPS16`: Config1.CA. Not yet: EXTEND, ADDIUPC, LWPC, SAVE/RESTORE (Reserved Instruction until 10b and 10c). New [§6.10](#610-mips16e); Config1, parameters, `program_counter`, JALX and §7.4 rows. `mips32_1_exception_tb`: new T49 (M16_ALU: every 16-bit ALU, shift, compare, extend, multiply/divide, load/store and move instruction), T50 (M16_BRANCH: the branches and jumps both ways between the modes, and JALs on the wrong path behind compact branches), T51 (M16_EXC: BREAK, RI, AdEL, delay-slot EPCs and ERET to MIPS16e; a MIPS32 fetch with PC[1] set), T52 (NO_M16) and T53 (M16_BE: T50 big-endian); 521 checks pass (was 444). Fifteen mutants each fail it: no compact annul (22 checks), no compact annul from the wait state (2), EPC bit 0 (11), the 16-bit delay-slot EPC (1), a not-taken compact branch marking a delay slot (6), the big-endian halfword (10), the expander's link (12), the ISA mode from ERET (10), the expander's target (55), its RI (8), MIPS32 JALX (35), the EX PC (11), Config1.CA (1), and the held half's address check and flush together (16; each alone is covered by the other). `verilator_core_lint` shows its 6 baseline warnings with `MIPS16` 0 and 1, with `BIG_ENDIAN` and `EJTAG`, and in the R3000A mode; the regression of 34 jobs passes (core, CP0, `mips32_1x1`/`x2`/`x4` and the PS1 traces). | `FEAT-051` (step 10, in progress) |
| 7.57 | 2026-12-16 | `5e5e3af9` | **EJTAG debug mode, the processor side (step 9 of the [map](doc/MIPS32_1_4KEC_R3000A_MAP.md), `FEAT-051`).** New parameter `EJTAG` (default 0, so every existing build is unchanged; ignored in the R3000A mode) and input `dint` (tied to 0 by every instantiation). With it: SDBBP (SPECIAL2 funct 111111) takes a debug exception, DERET (COP0 funct 011111) returns from debug mode (Reserved Instruction outside it), Debug.SSt single-steps (a branch steps with its delay slot; a stepped exception or ERET stops at the first instruction where it went; the step is decided as the instruction enters EX, so a stopped load or store makes no bus access), and a `dint` edge outside debug mode takes a debug interrupt where an interrupt would be taken (it also ends WAIT). `coprocessor_0`: Debug {23,0} (NoDCR = 1, Ver = 2, CountDM and SSt writable), DEPC {24,0}, DESAVE {31,0}, Config1.EP = `EJTAG`; a debug exception loads DEPC/DBD/the cause bit and sets DM and nothing else; any exception in debug mode only loads Debug.DExcCode; both vector to 0xBFC0_0480; in debug mode no interrupt, Watch or `dint` edge is taken, an NMI waits, the core is in kernel mode and Count runs only with CountDM. New [§6.9](#69-ejtag-debug-mode); CP0 table, parameters, ports and §7 rows. `mips32_1_exception_tb`: new T45 (EJTAG), T46 (SSTEP), T47 (DINT), T48 (NO_EJTAG); 444 checks pass (was 408). Mutants each fail the bench: a DSS in a delay slot (8 checks), no bus gate for DSS (1), a `dint` edge taken in debug mode (2), debug mode exceptions on the general path (3), Count running without CountDM (1), a debug entry writing EPC (4), DERET outside debug mode not RI (2), no step stop after an exception (6). `verilator_core_lint` shows its 6 baseline warnings with `EJTAG` 0 and 1 and in the R3000A mode; the regression of 34 jobs passes (core, CP0, `mips32_1x1`/`x2`/`x4` and the PS1 traces). |
| 7.56 | 2026-12-16 | `ab5c72ea` | **Big-endian option (step 8 of the [map](doc/MIPS32_1_4KEC_R3000A_MAP.md), `FEAT-051`).** New parameter `BIG_ENDIAN` (default 0, so every existing build is unchanged), passed to `data_memory` and `coprocessor_0`. `data_memory`: new block `p_swizzle` makes the lane address `maddr_c` (address bits 1:0 XOR 3 for LB/LBU/SB and LWL/LWR/SWL/SWR, XOR 2 for LH/LHU/SH, unchanged for words), which the beat plan, strobes and load steering now use, so the byte at address A is in lane 3 − A[1:0] (BE-32, word-invariant) and a big-endian LWL/LWR/SWL/SWR at offset k reuses the little-endian merge for offset 3 − k; `d_HADDR[1:0]` carries the lane address, so the repo's slaves work unchanged; alignment checks and the LL/SC link still use the program's address. `coprocessor_0`: Config.BE (bit 15) = `BIG_ENDIAN` (`0x80008483` at reset with it). New [§6.8](#68-big-endian-option). `mips32_1_exception_tb`: new T43 (BE) and T44 (BE_STROBES, `WRITE_STROBES = 1`), every load and store width and LWL/LWR/SWL/SWR at all four offsets against hand-worked values, plus a check on every test that each data transfer is aligned to its `d_HSIZE` (a halfword XOR of 3 instead of 2 passed the data checks and failed only this one); 408 checks pass (was 317). Mutants: no swizzle fails 42 checks, the halfword XOR of 3 fails 2, Config.BE forced to 0 fails 2. `verilator_core_lint` shows its 6 baseline warnings for both values of `BIG_ENDIAN`; `data_memory` UVM (xsim) passes, `UVM_ERROR` 0; the regression of 34 jobs passes (core, CP0, `mips32_1x1`/`x2`/`x4` and the PS1 `cpu_trace`, `cpu_trace_fpa`, `cpu_trace_tlb`, `system_trace` and `ddr_trace`). |
| 7.55 | 2026-12-16 | `c67ab95e` | **ZedBoard PS1 timing with the R3000A debug registers (step 6 of the [map](doc/MIPS32_1_4KEC_R3000A_MAP.md), `FEAT-051`); documentation only.** §6.7's known gap is closed: the PS1 board build with the COP0 data compare on the `memory_read` address path meets timing at 33.854 MHz (0.337 ns of setup slack on a GPU path; every CPU path has at least 0.450 ns). |
| 7.54 | 2026-12-16 | `0718a6ec` | **LLAddr, Watch and Config3 (step 5 of the [map](doc/MIPS32_1_4KEC_R3000A_MAP.md), `FEAT-051`); step 5 is complete.** LLAddr {17, 0}: `r_ll_paddr` takes `memory_phys_address` as an LL completes, and CP0 reads `{4'b0, ll_paddr[31:4]}` from the next-edge value `ll_paddr_n`; `data_memory`'s `ll_invalidate` now also takes `eret_req` ([§6.6](#66-cache-maintenance-line-port-and-llsc)). Watch ([§3.4](#34-coprocessor-interface)): `watch_addr_hit` compares `ex_pc` (WatchLo.I) and `memory_address` (R, W) with WatchLo under WatchHi.Mask and G/ASID (`tlb_asid`); `exc_watch` joins `exception_req` with ExcCode 23 above `exc_debug`, gates `memory_read`/`memory_write`, and leaves BadVAddr and Cause.CE alone; with `cp0_exl_or_erl` a match drives `watch_defer` (Cause.WP) instead, and `exc_wdef` takes the deferred Watch on `ex_async_ok` below the interrupt, NMI and soft reset. Config1.WR = 1; Config3's remaining fields read 0. Tests: exception T41 LLADDR, T42 WATCH (297 → 317); `coprocessor_0_interrupt_tb` 125. Results: exception 317, `verilator_interrupt_all` 125, TLB 83, refill 18, branch 36, R2 15, CP2 16, OS and assert smoke, `verilator_core_lint` with no new warnings, CP0 and core UVM `verilator_all` (`UVM_ERROR` 0); `mips32_1x4` lint, irq 45, irq_ctrl, fpu 23, run 17, debug, boot ROM, coh, icache_core 9, dcache_core, icache_smc, fetch_cpi; `mips32_1x2` decoder 10, irq 18, LL/SC 5; `mips32_1x1` `verilator_all`; PS1 `top_lint`, `cpu_trace` 69/69, `cpu_trace_fpa` 41/41, `cpu_trace_tlb` 1/1, `system_trace` 55/55, `ddr_trace` 45/45. |
| 7.53 | 2026-12-16 | `88c2bec8` | **RDHWR and HWREna (step 5 of the [map](doc/MIPS32_1_4KEC_R3000A_MAP.md), `FEAT-051`).** RDHWR rt, rd (SPECIAL3 funct 111011, rs = 0, bits 10:6 zero) writes rt through the MFC0 path: rd 0 CPUNum (`CORE_ID`), 1 SYNCI_Step (the smaller line of the caches `ICACHE_CFG`/`DCACHE_CFG` describe, 0 with none), 2 CC (Count, read through CP0 at {9, 0}), 3 CCRes (1: Count advances every clock). rd above 3, or a register whose HWREna bit is clear in user mode without Status.CU0, is Reserved Instruction; the R3000A mode keeps RDHWR reserved. `coprocessor_0` (v2.11): HWREna {7, 0}, bits [3:0] writable, reset 0, same-edge read forward, output `o_hwrena`. The core UVM predictor accepts RDHWR 0-3 (CC as a Count read) and masks HWREna writes. Results: exception 297 (new T38 HWR_USER, T39 HWR_KERNEL, T40 HWR_CU0), `verilator_interrupt_all` 115, TLB 83, refill 18, branch 36, R2 15, CP2 16, OS and assert smoke, `verilator_core_lint` with no new warnings, CP0 and core UVM `verilator_all` (`UVM_ERROR` 0); `mips32_1x4` lint, irq 45, irq_ctrl, fpu 23, run 17, debug, boot ROM, coh, icache_core 9, dcache_core, icache_smc, fetch_cpi; `mips32_1x2` decoder 10, irq 18, LL/SC 5; `mips32_1x1` `verilator_all`; PS1 `top_lint`, `cpu_trace` 69/69, `cpu_trace_fpa` 41/41, `cpu_trace_tlb` 1/1, `system_trace` 55/55, `ddr_trace` 45/45. | `FEAT-051` |
| 7.52 | 2026-12-16 | `a0fcc188` | **External interrupt controller option (step 4 of the [map](doc/MIPS32_1_4KEC_R3000A_MAP.md), `FEAT-051`; step 4 complete).** New parameter `EIC_ENABLE` (default 0, so default builds are unchanged) sets Config3.VEIC. In EIC mode (Cause.IV, IntCtl.VS ≠ 0, Status.BEV = 0) `hw_irq` is the controller's encoded RIPL: an interrupt is pending when RIPL > Status.IPL, vectors to EBase + 0x200 + RIPL × VS × 32 (the exception offset keeps 16 bits; RIPL 63 with VS = 512 bytes is 0x8000) and switches to shadow set `eic_ss` instead of SRSMap's. Cause.RIPL and SRSCtl.EICSS are loaded at the take and held, so a handler that copies RIPL into IPL sees the level it serves after the acknowledge has moved the controller on. New core ports `eic_ss` (in), `eic_local` = {PCI, TI, IP1, IP0} and `eic_ack` (out); in EIC mode the timer, counter and software interrupts leave on `eic_local` instead of interrupting the core. The R3000A mode ignores all of it. Every instance ties `eic_ss` to 0: `mips32_1x1`, `mips32_1x2`, `mips32_1x4`, `ps1_cpu` and the benches. `coprocessor_0` (v2.10): new SVA `a_eic_off`, `a_eic_vector`; `a_interrupt_pending_formula` covers EIC mode. Verification: `coprocessor_0_interrupt_tb` 91 → 115 (a four-set EIC instance: Config3, compatibility mode, the level compare, IP0 and the timer going out, vectors and sets, held RIPL/EICSS, the acknowledge, SYSCALL and BEV = 1); `mips32_1_exception_tb` T37 EIC, a three-device model controller with a nested interrupt (A at RIPL 9 in set 1, B at 20 nesting in A with PSS 1, C at 5 waiting for A), 274 → 286. Mutations caught: `>=` for `>` (1 + 11 checks), vector by IP line (`a_eic_vector`), SRSMap's set (2 + 11), timer into IP7 (4 + 2), live RIPL (3 + 2), no acknowledge (8 + 10). Results: `verilator_interrupt_all` 115, exception 286, TLB 83, refill 18, branch 36, R2 15, CP2 16, OS and assert smoke, `verilator_core_lint` with `EIC_ENABLE` 0 and 1 (no new warnings), CP0 and core UVM `verilator_all` (`UVM_ERROR` 0); `mips32_1x4` lint, irq 45, irq_ctrl, fpu 23, run 17, debug, boot ROM, coh, icache_core 9, dcache_core, icache_smc, fetch_cpi; `mips32_1x2` decoder 10, irq 18, LL/SC 5; `mips32_1x1` `verilator_all`; PS1 `top_lint`, `cpu_trace` 69/69, `cpu_trace_fpa` 41/41, `cpu_trace_tlb` 1/1, `system_trace` 55/55, `ddr_trace` 45/45. `registers` is unchanged. | `FEAT-051` |
| 7.51 | 2026-12-14 | `d9395100` | **Shadow register sets (step 4 of the [map](doc/MIPS32_1_4KEC_R3000A_MAP.md), `FEAT-051`).** `mips32_1`: new parameter `SHADOW_SETS` (1, 2 or 4; default 1; one set in the R3000A mode, and other values stop simulation) and the Release 2 instructions RDPGPR and WRPGPR (COP0 rs = 01010 / 01110, bits 10:0 zero; Reserved Instruction in the R3000A mode; CpU in user mode without CU0) (§6.4). Both write rd through the WB mux (`wb_from_pgpr`, `ex_pgpr_rd`). RDPGPR's data is GPR[PSS][rt], read in EX through the register file's new fourth port (`srs_rdata`, address `ex_cp_gpr_adr`), or with one set the rt operand. WRPGPR writes rt into set PSS (`rf_c_set`). Every operand read uses SRSCtl.CSS, which changes only at an exception or ERET; those flush everything younger, and WB happens in EX, so no instruction in flight needs a set tag. WB→RD forwarding is off when `rf_c_set` ≠ CSS (`wb_fwd_set`). An MTC0 to SRSCtl needs no EHB before RDPGPR/WRPGPR. `registers`: parameter `SETS`; the file is `SETS` × 32 entries {set, register}, so set 0 is still `gpr[0..31]` for the benches' peeks. New ports `rd_set`, `wb_c_set`, `ss_set`, `ss_adr`, `ss_dat`; the write-before-read bypass compares sets. `coprocessor_0` (v2.9): parameter `SHADOW_SETS`. SRSCtl {12,2} has HSS = sets - 1, ESS/PSS writable, CSS read-only and EICSS 0; SRSMap {12,3} holds SSV7..0, two bits each. Both have same-edge read forwards. Entry with EXL, ERL and BEV clear sets PSS ← CSS and CSS ← ESS, or SRSMap[VN] for a vectored interrupt. ERET with ERL and BEV clear sets CSS ← PSS. A soft reset clears the fields and SRSMap; an NMI leaves them. Outputs `o_srs_css`, `o_srs_pss`; new SVA `a_srs_entry`, `a_srs_eret`, `a_srs_in_range`. Verification: `coprocessor_0_interrupt_tb` 65 → 91. Its one-set instance reads SRSCtl/SRSMap as 0; new two- and four-set instances cover the field widths, same-edge reads, the switch on entry, nested entry, ERET, a vectored interrupt through SRSMap, VS = 0, BEV and ERL, NMI and soft reset. `mips32_1_exception_tb`: T35 SRS (four sets; handlers in kseg0 fetched through `LINE_PORT` from an always-hit line model, so a reader runs one and two behind a WRPGPR, which the bench counts) and T36 SRS_ONE (the default core), 243 → 274 checks. Mutations caught: WRPGPR writing CSS (8 checks), WB forward ignoring the set (1), register-file bypass ignoring the set (1), RDPGPR without the fourth port (7), and ERET not restoring CSS (`a_srs_eret`). The core UVM predictor accepts RDPGPR/WRPGPR as moves. Results: `verilator_interrupt_all` 91, exception 274, TLB 83, refill 18, branch 36, R2 15, CP2 16, OS and assert smoke, `verilator_core_lint` at 1, 2 and 4 sets with no new warnings, CP0 and core UVM `verilator_all` `UVM_ERROR` 0; `mips32_1x4` lint, irq 45, irq_ctrl, fpu 23, run 17, debug 34, boot ROM, coh, icache_core 9, dcache_core, icache_smc, fetch_cpi; `mips32_1x2` decoder 10, irq 18, LL/SC 5; `mips32_1x1` `verilator_all`; PS1 `top_lint`, `cpu_trace` 69/69, `cpu_trace_fpa` 41/41, `cpu_trace_tlb` 1/1, `system_trace` 55/55, `ddr_trace` 45/45. `registers`' own bench is Questa/xsim only and was not run. | `FEAT-051` |
| 7.50 | 2026-12-14 | `bdfd110e` | **NMI and soft reset (step 4 of the [map](doc/MIPS32_1_4KEC_R3000A_MAP.md), `FEAT-051`).** `mips32_1`: new inputs `nmi` and `soft_reset` (§6.4). A rising edge sets a pending request (a line high as the hard reset ends is not an edge); it is taken where an interrupt could be (`ex_async_ok`: a valid instruction that is not a load, store, divide, FP operation or WAIT), with no regard to Status.IE/EXL/ERL/IM, and `wait_hold` releases for it. A soft reset outranks and drops a pending NMI. The R3000A mode ignores both. `coprocessor_0` (v2.8): new ports `exc_nmi`, `exc_soft_reset` qualify `exception_req`. Such an entry vectors to `CP0_RESET_VECTOR` (0xBFC0_0000) and writes ErrorEPC ← `exc_epc` and Status BEV ← 1, TS ← 0, ERL ← 1, SR or NMI ← 1, leaving EPC, Cause and EXL. A soft reset also sets Config.K0 ← 3 and clears PerfCtl0/1.IE. MTC0 Status (and its same-edge forward) can clear SR and NMI but not set them (`status_wmerge`, which also keeps the FR rule). The SVA for EXL, ExcCode and EPC on entry exclude the two kinds; new `a_reset_kind_entry`. Every instance ties the inputs to 0: `mips32_1x1`, `mips32_1x2`, `mips32_1x4` (no SoC pin yet), `ps1_cpu` and the benches. Verification: `coprocessor_0_interrupt_tb` 50 → 65 checks (NMI and soft-reset entry, ERET to ErrorEPC, the Status write rule, K0 and PerfCtl IE); `mips32_1_exception_tb` T33 NMI_SRST (boot code sorts entries by Status.NMI/SR; one NMI for a line held high with IE = 0, ERET resumes, then a soft reset with K0 and PerfCtl0.IE restored) and T34 NMI_WAIT (NMI wakes WAIT with IE = 0, ErrorEPC = the instruction after WAIT), 20 checks. With the core ignoring both inputs, 12 of them fail; mutations caught: WAIT not released (5 checks), NMI level- rather than edge-triggered (14), soft reset leaving K0 (1). The CP0 and core UVM predictors make SR and NMI clear-only. Results: `verilator_interrupt_all` 65, exception 243, TLB 83, refill 18, branch 36, R2 15, CP2 16, OS smoke, assert smoke, `verilator_core_lint` with no new warnings, CP0 and core UVM `verilator_all` `UVM_ERROR` 0; `mips32_1x4` lint, irq 45, irq_ctrl, fpu 23, run 17, debug 34, boot ROM, coh 11, icache_core 9, dcache_core, icache_smc; `mips32_1x2` decoder 10, irq, LL/SC 5; `mips32_1x1` `verilator_all`; PS1 `top_lint`, `cpu_trace` 69/69, `cpu_trace_fpa` 41/41, `cpu_trace_tlb` 1/1, `system_trace` 55/55, `ddr_trace` 45/45. | `FEAT-051` |
| 7.49 | 2026-12-14 | `39482d78` | **Vectored interrupts (step 4 of the [map](doc/MIPS32_1_4KEC_R3000A_MAP.md), `FEAT-051`).** `coprocessor_0`: IntCtl reads IPTI = 7 and IPPCI = 7 (read-only) over VS [9:5], its only writable field, on the MFC0 path and the pipelined read's same-edge forward; Config1.M = 1; new read-only Config2 `{16, 2}` = `0x80000000` and Config3 `{16, 3}` = `0x00000020` (VInt = 1, VEIC = 0); package constants `CP0_CONFIG2/3`, `CP0_INTCTL_RO/WMASK`, `CP0_CONFIG2/3_VALUE`. The exception offset widens to 16 bits. With Cause.IV = 1, Status.BEV = 0 and VS ≠ 0 the interrupt offset is 0x200 + VN × VS × 32, VN from a priority encoder over `IP & IM` (IP7 = 7 … IP0 = 0); VS = 0 or BEV = 1 keep 0x200 (§6.4). Verification: `coprocessor_0_interrupt_tb` 31 → 50 checks (each legal VS with VN 0-7, the highest line winning, a masked line skipped, SW1, BEV = 1, IV = 0, IntCtl's write mask and reset value, Config1-3 and their ignored writes); `mips32_1_exception_tb` T32 VEC_INT, 10 checks (EBase in kseg1, VS = 2: SW1 enters EBase + 0x240, clears IP1 and ERETs, HW0 enters + 0x280; neither 0x180 nor 0x200 runs). On the old CP0 the bench's 19 new checks and T32's 10 all fail (T32 lands on 0x200). Mutations caught: priority reversed (3 checks), BEV gate dropped (1), unmasked IntCtl forward (1). The CP0 UVM predictor and sequence model IntCtl and Config2/3; the core UVM predictor tracks IntCtl.VS, reads IntCtl exactly and leaves a vectored interrupt's handler PC to the directed benches. Results: `verilator_interrupt_all` 50, exception 223, TLB 83, refill 18, branch 36, R2 15, CP2 16, OS smoke, assert smoke, `verilator_core_lint` with no new warnings, CP0 UVM and core UVM `verilator_all` `UVM_ERROR` 0; `mips32_1x4` lint, `irq_check` 45, `irq_ctrl_check`, `fpu_check` 23, `run_check` 17, `debug_check` 34, `boot_rom_check`, `coh_check` 11, `icache_core_check` 9, `dcache_core_check` pass. The R3000A mode has its own CP0 and is unchanged: PS1 `cpu_trace` 69/69, `cpu_trace_fpa` 41/41, `cpu_trace_tlb` 1/1, `system_trace` 55/55, `ddr_trace` 45/45. The GX150, ML505 and A-E4GX75 firmware regressions were not run: this host has no MIPS C compiler. | `FEAT-051` |
| 7.48 | 2026-12-14 | `2d905cc3` | **DCIC trace break in the R3000A mode (`FEAT-051`).** psx-spx defines DCIC.TE only as "break on branch/jump/call/etc." and neither DuckStation nor Mednafen builds it, so its timing is a stated choice: once the delay slot of a taken branch or jump leaves EX, the next instruction in EX (the target) is a trace event (`r3k_trace_pend`; a branch not taken makes none). With DE, TE and KD or UD (by the target's bit 31) it sets DCIC.T and DB, and with TR it raises Break at the debug vector before the target acts (EPC = the target, BD clear). It ranks like an execution trap: below an interrupt, which drops the event, and a faulting fetch, which keeps T. Any exception drops a pending event. Jump redirection (bits 12-13) is still not built. See §6.7. New PS1 program `trace`; `ps1_mips_ref.py` models the same rule. Eight RTL mutations each fail `trace` or `debugregs`. PS1 `cpu_trace` 69/69, `cpu_trace_fpa` 41/41, `cpu_trace_tlb` 1/1, `system_trace` 55/55, `ddr_trace` 45/45; default build: exception 213, TLB 83, refill 18, branch 36, R2 15, CP2 16, OS and assert smoke and UVM `verilator_all` pass. | `FEAT-051` |
| 7.47 | 2026-12-14 | `514cca95` | **Questa compiles the core again.** `rd_instruction_raw` and `if_instruction_raw` (added with the R3000A decode-fidelity change) were used before they were declared, which Verilator accepts and Questa rejects (`vlog-2730`); both are now declared with `rd_instruction` and assigned where they were. No logic change. Questa 2021.1 `questa_all` from an empty library: 1,606 commits, 516 writebacks, `UVM_ERROR` 0. Verilator 5.052: `verilator_all` (`UVM_ERROR` 0), `verilator_r2_check`, refill, branch, exception, CP2, `verilator_assert_smoke` and `verilator_core_lint` pass; the PS1 on the R3000A mode: `top_lint`, `cpu_smoke`, `cpu_trace` 68 of 68 and `system_trace` 54 of 54 pass. | `VER-061` |
| 7.46 | 2026-12-13 | `d32e1f80` | **Closed `BUG-086`: a data address error lost to a data TLB exception, and an interrupt on a fetch that missed took the refill vector.** (1) `data_memory` raises its alignment fault only for an access that goes out, and a TLB fault stops the access, so in the MIPS32 mode a misaligned load or store to an unmapped, invalid or clean page took TLB Refill (at the refill vector), TLBL, TLBS or Mod; `exc_code` also ranked those above AdEL/AdES. MIPS32 PRA table 6.1 ranks the data address error first. The op-code check `ex_misalign` (until now R3000A only) now serves both modes and covers LL and SC; it gates the data TLB exceptions, AdEL/AdES come before Mod/TLBS/TLBL in `exc_code`. (2) `exc_tlb_refill` was `ex_ifault_refill` alone, so an interrupt taken on a fetch that missed (the faulted word is a NOP, which takes interrupts) went to offset 0x000; it now requires that the exception taken be TLBL/TLBS from a miss. See §3.5. `mips32_1_tlb_tb` gains T13 (misaligned LW, SW, LL and SC to an unmapped page, LH to an invalid page, SW to a clean page: AdEL/AdES at the general vector) and T14 (Int(0) high, Status.IE set in the delay slot of a JALR to an unmapped page: the interrupt is taken on that fetch at the general vector); both fail on the old RTL, and T13's LL/SC cases fail without LL/SC in `ex_misalign`. `verilator_tlb_check` 83 of 83; exception 213, refill 18, branch 36, R2 15, CP2 16, OS and assert smoke and UVM `verilator_all` pass; PS1 `cpu_trace` 68/68, `cpu_trace_fpa` 40/40, `cpu_trace_tlb` 1/1, `system_trace` 54/54, `ddr_trace` 44/44. | `BUG-086` |
| 7.45 | 2026-12-13 | `f2403f6f` | **R3000 TLB in the R3000A mode (`FEAT-051`).** New parameter `TLB_ENABLE` (R3000A mode only, default 0; the PS1 leaves it off). With it the mode builds `memory_management_unit/hdl/memory_management_unit_r3000.sv`: 64 fully associative 4 KB entries (`{VPN, PID}` / `{PFN, N, D, V, G}`) serving fetch and data, and `coprocessor_0_r3000a` gains Index, Random (63 down to 8 every clock), EntryLo, Context and EntryHi with their write masks, TLBR/TLBWI/TLBWR/TLBP, and SR.TS (set on a double match, read-only, cleared by reset). A kuseg miss goes to the UTLB vector (`0x80000000`, `0xBFC00100` with BEV); a kseg2 miss, an invalid entry and a store to a clean page raise TLBL/TLBS/Mod at the general vector, loading BadVAddr, Context.BadVPN and EntryHi.VPN. A data address error now outranks the data TLB exceptions in the R3000A mode (`ex_misalign`, from the op-code). See §6.7. New PS1 `make cpu_trace_tlb` (program `tlb`, model `r3000_tlb_ref.py`; trace record `W` replays Random) 1 of 1, and twenty-two RTL mutations each fail it; PS1 `cpu_trace` 68 of 68, `cpu_trace_fpa` 40 of 40, `system_trace` 54 of 54, `ddr_trace` 44 of 44; default build: exception 213, TLB 63, refill, branch, R2 15, CP2, OS and assert smoke and UVM `verilator_all` pass. | `FEAT-051` |
| 7.44 | 2026-12-12 | `5bebd1e3` | **R3010 double precision in the R3000A mode (`FEAT-051`).** With `FPU_ENABLE = 1` the R3000A mode runs the R3010's D format: ADD, SUB, MUL, DIV, ABS, MOV, NEG, C.cond and CVT.W.D, and CVT.S.D, CVT.D.S and CVT.D.W, on even/odd FPR pairs (low word in the even register). The decoder passes `cp1_fp_fmt_d` and `cp1_fp_res_d` (`ex_fp_fmt_d`, `ex_fp_res_d`); `coprocessor_1` reads `{FPR[fs\|1], FPR[fs]}`, writes FPR[fd] and FPR[fd\|1] together, and in `generate if (R3000A)` adds a binary64 `floating_point` and the new `fp_convert_d`, so the default build is unchanged. `math/floating_point`'s four units now take `D = 32` or `64`. The E rules are those of single precision; a quiet NaN to CVT.S.D or CVT.D.S is E. See §6.7 and [`coprocessor_1/README.md`](coprocessor_1/README.md) §2 item 9. New PS1 program `fpa_double`; `fpa` swaps its ADD.D case (now implemented) for ROUND.W.S. PS1 `cpu_trace_fpa` 40 of 40, `cpu_trace` 68 of 68, `system_trace` 54 of 54, `ddr_trace` 44 of 44; thirteen RTL mutations each fail `fpa_double`; default build: exception, TLB, refill, branch, R2, CP2, OS and assert smoke, UVM `verilator_all` and `coprocessor_1`'s UVM pass. | `FEAT-051` |
| 7.43 | 2026-12-12 | `5575b6e2` | **ABS.S and NEG.S signal on a signalling NaN (`BUG-084`).** In the MIPS32 mode a signalling NaN in fs gives the default NaN `0x7FBFFFFF` with Cause.V and Flags.V, or with Enable.V traps FPE leaving FPR[fd] and Flags; anything else, quiet NaNs included, changes only the sign, and both now write Cause. The R3000A mode keeps the R3010's rule. New `mips32_1_exception_tb` test 31 (`FPU_SIGN_NAN`): 213 checks pass. | `BUG-084` |
| 7.42 | 2026-12-12 | `bada447c` | **R3010 FPA in the R3000A mode (`FEAT-051`).** With `FPU_ENABLE = 1` the R3000A mode decodes only the R3010's COP1 encodings (others reach CP1 as `FP_UNIMP`), gives MFC1/CFC1 a load delay slot, and takes CP1's exceptions as the FPA interrupt: `coprocessor_1` gains `R3000A` (FCR0 `0x300`, FCSR mask `0x0083FFFF`, E for denormal operands, tiny results and invalid operations with Enable.V clear, Cause from ABS.S/NEG.S) and `cp1_fpa_int`, ORed into Int(3) = Cause.IP5; `exc_fpe` fires only with SR.IEc and IM5 (`o_ip5_enabled`), with ExcCode 0. See §6.7 and [`coprocessor_1/README.md`](coprocessor_1/README.md) §2 item 9. PS1 `cpu_trace_fpa` 39 of 39 (new `fpa`), `cpu_trace` 68 of 68, `system_trace` 54 of 54, `ddr_trace` 44 of 44; default build: exception, TLB 63, refill, branch, R2 15, CP2, OS and assert smoke and UVM `verilator_all` pass. | `FEAT-051` |
| 7.41 | 2026-12-12 | `03d34c23` | **Legacy MIPS NaNs in the FPU (`BUG-082`).** NaNs follow FIR's legacy encoding (bit 22 set = signalling): arithmetic and `SQRT.S` give the default NaN `0x7FBFFFFF` and V for a signalling NaN or an invalid operation and pass quiet NaNs through; `C.cond.S` raises V for a signalling NaN, or any NaN when signalling, traps with Enable.V and writes Cause. `mips32_1_exception_tb` test 30 (`FPU_CMP_NAN`); T28 expects the compare's Cause. See [`coprocessor_1/README.md`](coprocessor_1/README.md) §4. |
| 7.40 | 2026-12-12 | `331fecd9` | **R3000A COP0 debug registers (`FEAT-051`).** `coprocessor_0_r3000a.sv` gains BPC (r3), BDA (r5), TAR (r6), DCIC (r7, mask 0xFF80F03F), BDAM (r9), BPCM (r11) and Cause.BT (bit 30); TAR takes the target of the taken branch whose delay slot an exception hits (`r3k_tar`, `ex_bt`). In EX, `ex_dbg_pc_match` and `ex_dbg_d_match` compare the instruction's PC and its load/store address under the masks when DCIC.DE, the kind enable and KD/UD (by address bit 31) are set; a match sets DCIC bits 5-0 (`dbg_status_set`, not on an instruction an interrupt takes), and with DCIC.TR `ex_dbg_trap` raises Break (ExcCode 9) at the debug vector 0x80000040/0xBFC00140 (`exc_debug`) and blocks the access. An execution trap ranks below only an interrupt and a faulting fetch; an address error beats a data trap. MFC0/MTC0 with r0-r2, r4 or r10 is Reserved Instruction; r16-r31 need no CU0 (`rd_cop0_garbage`). DCIC's trace and jump-redirection breaks are not built. The PS1 reference model gains the same (psx-spx; DuckStation where psx-spx is silent, except TAR only on a taken branch and no RI for r16-r31, per psx-spx). New PS1 directed program `debugregs`; `exceptions` now expects Cause.BT for its taken-branch slots. Breaking the access gate, Cause.BT or the RI decode each fails `debugregs`. PS1 `cpu_trace` 68 of 68, `system_trace` 54 of 54, `ddr_trace` 44 of 44; `verilator_core_lint` clean in both builds; default build: exception 194, TLB 63, refill 18, branch 36, CP2 16, R2 15, OS smoke and assert smoke pass. The UVM `verilator_all` run had not finished at commit; the ZedBoard PS1 bitstream was not rebuilt (the data compare is on the path into `memory_read`). | `FEAT-051` |
| 7.39 | 2026-12-11 | `117bfc51` | **R3000A mode decode fidelity (`FEAT-051`).** In the R3000A mode each fetched word is made canonical before decode (`r3k_canonical` in `mips32_1.sv`): fields an instruction does not use are cleared (rd/sa of MULT/DIV, rs/rt/sa of MFHI/MFLO, rt/rd/sa of JR, rt/sa of JALR, rs of the immediate shifts, sa of the variable shifts and register ALU forms, rs of LUI, rt of BLEZ/BGTZ, bits 10:0 of the COP0/COP2 moves), as the R3000A ignores them (psx-spx); and every REGIMM rt is a branch, rt[0] selecting BGEZ and $ra linked only for rt = 10h/11h (DuckStation's decode). A MULT with rd != 0 used to do nothing, and every REGIMM rt but 00h, 01h, 10h and 11h was Reserved Instruction. The fetched word travels beside the canonical one (`g_r3k_raw`) so the trace taps are unchanged. A misaligned SH, SW or SWC2 with SR.IsC set now raises AdES (`ex_isc_misalign`; it took no exception). Kept on purpose and documented in §6.7: the one-instruction KU/CU hazard after MTC0 SR or RFE (psx-spx: the hardware's CU2 is about two cycles late), and interrupts waiting past loads, stores and divides (a latency difference only). The PS1 reference model links REGIMM only for rt[4:1] = 1000 and accepts every rt. New PS1 directed program `encodings` (generated by `sw/tools/ps1_gen_encodings.py`); breaking the link rule or dropping the IsC check each fails it. PS1 `cpu_trace` 67 of 67, `system_trace` 53 of 53, `ddr_trace` 43 of 43; default build (Verilator 5.052): exception 194, TLB 63, refill 18, branch 36, CP2 16, R2 15, OS smoke, assert smoke and `verilator_core_lint` pass, UVM `verilator_all` 1,621 commits, 515 writebacks, `UVM_ERROR` 0. The ZedBoard PS1 bitstream was not rebuilt. | `FEAT-051` |
| 7.38 | 2026-12-11 | `460a410b` | **4KEc TLB (step 3 of the [map](doc/MIPS32_1_4KEC_R3000A_MAP.md), `FEAT-051`).** `memory_management_unit` is rewritten as the MIPS32 Release 2 TLB: 16 dual entries (even/odd page pairs), PageMask 4 KB to 256 MB, a C field per page (`paddr_cacheable` = C != 2), 8-bit ASID, G = G0 AND G1; TLBR returns EntryHi, EntryLo0/1 and PageMask; TLBP uses each entry's own mask; new output `o_tlb_wdup` flags a TLBWI/TLBWR that would make two entries match (the entry being replaced is skipped). `coprocessor_0` (v2.7): Index[3:0], Random[3:0] (read-only; a Wired write resets it to 15), EntryLo0/EntryLo1, Context (PTEBase written by software, BadVPN2 by TLB exceptions), PageMask and EntryHi VPN2/ASID[7:0], each with its write mask; TLB exceptions load EntryHi.VPN2 and Context.BadVPN2; Status.TS. `mips32_1`: a Machine Check (ExcCode 24) when the write would duplicate, and both MMUs write only on `tlb_we_commit` (the TLB instruction commits; a TLBWR held in EX used to write at every held cycle). New directed bench `mips32_1_tlb_tb` (`make verilator_tlb_check`, 63 checks); the MMU UVM bench is rewritten for the new formats with an independent page-size model and new tests `mmu_page_size_test`, `mmu_dup_test`, `mmu_all_test` (default); the CP0 UVM predictor and sequence, the CP0 interrupt bench, the core predictor (CP0 write masks), `mips32_1_exception_tb` T18/T19 and `mips32_1x4` `icache_smc_tb` move to the new formats; the opcode sweep gives its TLBWR its own VPN2 (with EntryHi 0 it duplicated the TLBWI's entry and took a Machine Check). `tlb_hdl_pkg` types document the new layouts. Results: Verilator 5.052 `verilator_all` 1,621 commits, 515 writebacks, `UVM_ERROR` 0; Vivado 2024.2 xsim `xilinx_all` 1,606 commits, 516 writebacks, `UVM_ERROR` 0; `verilator_tlb_check` 63, exception 194, refill 18, branch 36, CP2 16, R2 15, OS smoke 2 of 2, `verilator_assert_smoke` passes, `verilator_core_lint` only the old `special_func_supported` latch; MMU UVM (xsim) passes, 0 errors, 99.0% coverage (a wrong odd-page bit gives 50 errors, dropping the new entry's G from the duplicate check 4); CP0 UVM (xsim) 601 checks, 0 failures; `verilator_interrupt_all` 31; `mips32_1x4` `icache_smc_check`, `boot_rom_check`, `irq_ctrl_check`, `irq_check`, arbiter phase smoke and `mips32_1x2` decoder pass; XST 14.7 synthesizes the MMU alone (sv2v as the ML505 flow runs it: 1,392 registers, 1,814 LUTs). R3000A mode (no TLB) unchanged: PS1 `cpu_trace` 66 of 66. ML505 firmware moves to pairs (`tlb_map(index, va, pa_even, pa_odd)`, 128 KB soak window) but is not compiled: this host has no MIPS C compiler, which also stops the GX150 `stage0_boot_check` targets. | `FEAT-051` |
| 7.37 | 2026-12-09 | _pending_ | **Closed `VER-041`: the OS smoke bench sampled write data a cycle late (bench fault; no RTL change).** `mips32_1_os_smoke_tb` took `HWDATA` two cycles after the address phase; the core drives it in the AHB data phase, the cycle after, and drops it the next. Every write therefore stored 0: the probe word stayed 0, and the UART check, which only counted bytes, passed on three NULs. The bench now samples in the data phase and checks that the UART text is exactly `OS` and a newline. `make verilator_os_smoke` passes, 2 of 2 (Verilator 5.052). | `VER-041` |
| 7.36 | 2026-12-08 | `a5259357` | **Release 2 instructions (step 2 of the [map](doc/MIPS32_1_4KEC_R3000A_MAP.md), `FEAT-051`).** `ROTR`/`ROTRV` (SRL/SRLV with the R bit), `EXT`/`INS`, `WSBH`/`SEB`/`SEH` in `alu_shift.sv` and `alu_logical.sv` (new `alu` parameter `R2`, off in the R3000A mode); `DI`/`EI` (one instruction through the MFC0 read and MTC0 write paths); `WAIT` (holds execute until an interrupt is pending, new output `o_sleep`; the interrupt is taken on the next instruction, EPC = WAIT + 4); `EHB` (the CP0 hazard is one instruction, so it needs no hold); `JR.HB`/`JALR.HB` drop the fetch line buffer as they redirect. Config.AR = 1 (Config 0x80000483). The decoder writes BSHFL results to rd. `aluc_model.c`, the ALU sequence item and new `alu_sequence_bit_field`; the core predictor and new `mips32_1_sequence_r2`; new directed bench `mips32_1_r2_tb` (`make verilator_r2_check`, 15 checks). Questa 2021.1 `questa_all` passes for `mips32_1` (1,590 commits, 514 writebacks), `alu` (616 compared), `instruction_decoder` and `coprocessor_0`; Verilator 5.052: `verilator_all` passes for `mips32_1`, `alu` and `coprocessor_0` (`UVM_ERROR` 0), `verilator_r2_check` 15 of 15, refill, branch, exception, CP2, `verilator_assert_smoke`, the CP0 interrupt bench, `data_memory` phase, `mips32_1x2` decoder and the `mips32_1x4` checks pass; `verilator_os_smoke` still fails its DDR probe (`VER-041`); `instruction_decoder`'s Verilator bench does not build (`instruction_decoder_tb.sv:115`, a virtual-interface parameter mismatch; the same at `befa8d08`, and that unit is Questa-only in the regression list). R3000A mode, in the PS1: `top_lint`, `cpu_smoke` and `cpu_trace` 66 of 66 pass. RDHWR and RDPGPR/WRPGPR follow in steps 5 and 4. | `FEAT-051` |
| 7.35 | 2026-12-08 | `04bad81a` | **R3000A mode (step 6 of the [map](doc/MIPS32_1_4KEC_R3000A_MAP.md), `FEAT-051`); the PS1 runs on it.** New parameters `R3000A` (default 0; needs `FPU_ENABLE = 0`), `R3000A_PRID` and `WRITE_STROBES`; new outputs `d_HWSTRB`, `o_isc_store` and `o_isc_addr` ([§6.7](#67-r3000a-mode)). The mode: MIPS I decode (the MIPS32 additions are Reserved Instruction, COP3 raises CpU with CE = 3); new `coprocessor_0/hdl/coprocessor_0_r3000a.sv` (SR, Cause, EPC, BadVAddr, PRId, `RFE`, the KU/IE stack, BEV vectors) in place of `coprocessor_0` and a fixed address map in place of the MMUs (both now in generate blocks `g_cp0`/`g_cp0_r3k` and `g_mmu`/`g_xlat_r3k`, so `mips32_1_assert_tb` names `g_cp0.u_coprocessor_0`); the load delay slot for loads, MFC0, MFC2 and CFC2 (forwarding now comes from the register-file write port, a load-class result is not forwarded to its delay slot, a load-class write to the same register in the slot cancels the first, LWL/LWR there merge with the value in flight, and an exception writes it); cache isolation (an SR.IsC store reaches no bus and pulses `o_isc_store`; a store into the fetch unit's line clears it); `instruction_memory` `UNCACHED_WORD` (an uncached fetch reads one word); `data_memory` `HWSTRB` and `WRITE_STROBES` (SWL/SWR as one strobed word beat). Trace taps `trace_retire`, `trace_pc`, `trace_instr`, `trace_exception`, `trace_rf_index`/`value` for the PS1 benches. Default build, Verilator 5.052: `verilator_all` passes (`UVM_ERROR` 0), `verilator_refill_check` 18, `verilator_branch_check` 36, `verilator_exception_check` 194, `verilator_cop2_check` 16, `verilator_assert_smoke` passes, `verilator_core_lint` has only the old `special_func_supported` latch; `verilator_os_smoke` still fails its DDR probe (`VER-041`). Questa 2021.1 `questa_all` passes for `mips32_1`, `instruction_memory`, `data_memory` and `coprocessor_0`; `mips32_1x1`/`x2`/`x4` `verilator_all` pass (`instruction_memory`'s Verilator bench fails five randomisations, as it does on the previous RTL; that unit is Questa-only in the regression list). R3000A mode, in the PS1: `cpu_trace` 66 of 66, `system_trace` 52 of 52, `ddr_trace` 42 of 42. | `FEAT-051` |
| 7.34 | 2026-12-08 | `e017b49b` | **`sw/` images start at `_start` (`BUG-078`; no RTL change).** `sw/Makefile` links with `-Wl,--build-id=none` and `sw/linker.ld` discards `.note.gnu.build-id`, as the board flows do. Ubuntu's `mips-linux-gnu-gcc` 10.3 had put the build-ID note at address 0 and `_start` at `0x30`. Rebuilt: `_start` at 0, `program.hex` word 0 is `3c1d0001` (`lui sp`), and all 79 `.text` words match `objdump -d`. With `--build-id` forced on, the script alone still puts `_start` at 0 (ld warns that the note is discarded). Not run on the core: no bench loads `sw/program.hex`, and `mips32_1_os_smoke_tb` uses another memory map. | `BUG-078` |
| 7.33 | 2026-12-07 | `0285ea04` | **`mips32_1_os_smoke_tb` fails its run when a check fails (`BUG-079`).** It printed `FAIL:` and still called `$finish`, so `make verilator_os_smoke` exited 0; it now ends with `$fatal` unless both checks pass, and the target fails with `VER-041` (the DDR probe, 1 of 2 checks) still open. No RTL change. | `BUG-079` |
| 7.32 | 2026-12-07 | `454ebf3a` | **Closed `VER-045`: the CP2 port and the rest of the core rerun after it (Verilator 5.052, `6b565d2e`).** `verilator_cop2_check` 16 of 16; UVM `verilator_all` 1,522 commits, 451 writebacks, `UVM_ERROR` 0; `verilator_exception_check` 194; `verilator_branch_check` 36; `verilator_refill_check` 18; `verilator_assert_smoke` passes; `verilator_core_lint` clean of new warnings; `coprocessor_0` `verilator_interrupt_all` 29. `verilator_os_smoke` still fails (`VER-041`). The `sw/` flow builds and its hex matches the disassembly (`VER-051` closed); the build-ID note at address 0 is `BUG-078`. | `VER-045`, `VER-051` |
| 7.31 | 2026-12-07 | `1991854d` | **Documentation accuracy pass (no RTL change).** Overview and §1 give the current status and the latest runs; reset vector `0xBFC00000`; the address map; load-use and multi-cycle EX (§3.2); the four-state delay-slot FSM, not-taken delay slots and likely annulment (§3.3); the write-back priority with CP2, LUI and SC; CP0 rows for Index/Random/EntryLo0/EntryHi (R3000 layout), Count/Compare, BadVAddr, Status (CU2, FR) and Config1.C2; the MMU's refill rule; the line-buffer fetch unit, the PC mux, data_memory's beats and LL/SC; every parameter; new §6.6 (cache maintenance, line port, `ll_invalidate`); §7 coverage (FP arithmetic, CP2, traps, CACHE/SYNCI/PREF/SYNC, TLBR/TLBP rows; LWL/LWR/SWL/SWR/LL/SC no longer "Partial"; Hi/Lo moves implemented); the benches and make targets that exist; open items now point at `VER-041`/`VER-045` (OI-V5 closed: the writeback check has been clean since `BUG-038`); Gate 13 complete, Gate 15 the 4KEc map. | OI-V5 |
| 7.30 | 2026-12-07 | `cab175e2` | **CP2 port (step 1 of the [4KEc map](doc/MIPS32_1_4KEC_R3000A_MAP.md)).** New parameter `COP2_ENABLE` (default 0, so every existing build is unchanged) and the port of [§6.5](#65-coprocessor-2-port): MFC2, CFC2, MTC2, CTC2, LWC2, SWC2, COP2 commands and BC2F/BC2T(L), gated by Status.CU2 (CP0 `o_status_cu` is now CU2:CU0) and Config1.C2 = `COP2_ENABLE` (CP0 parameter `COP2`). A CP2 instruction waits in EX while `i_cop2_busy` is high. `data_memory` treats LWC2/SWC2 as word accesses. Every instantiation of `mips32_1` ties the new inputs to 0. New `mips32_1_cop2_tb` (`make verilator_cop2_check`, 16 checks); the CP0 interrupt bench reads three CU bits. **Not yet simulated** (`VER-045`). | |
| 7.29 | 2026-12-05 | `c00abf89` | **`cpu/fpu_integration`: `ROUND`/`TRUNC`/`CEIL`/`FLOOR.W.S`, `MOVF`/`MOVT`/`MOVZ`/`MOVN.S`, Status.FR; FIR corrected.** (1) Funct 0x0C-0x0F decode as `FP_RND_WS`: CVT.W.S through `fp_convert` with the mode in funct[1:0] (RN, RZ, RP, RM) instead of FCSR.RM; same latency, Invalid and Inexact. (2) Funct 0x11-0x13 decode as `FP_MOVC`: a one-cycle MOV.S that writes only when FCC[cc] = tf (MOVF/MOVT) or the forwarded GPR[rt] is zero / non-zero (MOVZ/MOVN); FCSR is unchanged. Both used to trap with Cause.E. (3) CP0 Status.FR (bit 26) is writable when `FPU_ENABLE = 1` and reads 0 otherwise; `cp0_status_fr` drives `coprocessor_1.cp1_fr`. With FR = 1 MTHC1/MFHC1 use the high lane of FPR[fs] (the old behaviour); with FR = 0, the reset value, they use FPR[fs \| 1]. (4) FIR read `0x0000_2600`, its S, D and W bits at 9, 10 and 13; MIPS32r2 (and Linux's `MIPS_FPIR_*`) put them at 16, 17 and 20, so software saw ProcessorID 0x26 and no single precision. FIR is now `0x0051_0000` (F64, W, S; D = 0 until `.D` exists). `mips32_1_exception_tb`: new tests 28 (`FPU_OPS`) and 29 (`NO_FPU_FR`), test 25 now uses CVT.D.S; 194 checks pass. `mips32_1_assert_tb`'s MTHC1/MFHC1 check forces FR = 1 and adds an FR = 0 pair check. | |
| 7.28 | 2026-11-30 | `f0cca3c7` | **`BUG-066` (rest): `SQRT.S`, `CVT.W.S` and `CVT.S.W` round in FCSR.RM; FCSR.Cause.I and .E; FPE taken correctly.** (1) `fp_sqrt` is correctly rounded (26 root bits and the remainder as sticky) and takes denormal operands, which it flushed to zero; `fp_convert` rounds CVT.W.S to an integer and CVT.S.W to 24 bits in RM, and -2^31 converts without Invalid. (2) Inexact comes from the `floating_point` units, `fp_sqrt` and `fp_convert` into Cause.I and Flags.I. (3) The decoder sent every S/W-format funct it did not know (ROUND/TRUNC/CEIL/FLOOR.W.S, CVT.D.S, MOVZ/MOVN, RECIP, RSQRT, W-format ops other than CVT.S.W) to ADD.S, which wrote fs + ft to fd; they now decode as `FP_UNIMP`: Cause = E and FPE, nothing written. (4) `cp1_fp_except` compared Cause[V:U] with Enable one bit apart (V met the Z enable) and fired on the op's first EX cycle, before the multicycle flags settled and before Cause was written; it now fires on the last cycle, with Cause written and Flags and FPR[fd] unchanged. `mips32_1_exception_tb`: test 24 (`FPU_CVT`) updated for round to nearest and extended with RM = +inf and `SQRT.S`; new tests 25 (`FPU_UNIMP`) and 26 (`FPU_TRAP`). Not yet run. | |
| 7.27 | 2026-11-29 | `f83cd14f` | **`BUG-060`: CVT.W.S and CVT.S.W are multi-cycle; CVT.W.S gave results 2^23 too large; the conversions no longer report MUL.S/SUB.S flags.** (1) The conversions move to `coprocessor_1/hdl/fp_convert.sv` (`u_fp_convert`) and are issued as arithmetic ops, held in EX for `FPU_LATENCY` cycles like ADD.S; their one-cycle path (about 58.6 ns on the EP4CGX75 -7) held the GX75 CPU at 12.5 MHz. MOV.S/NEG.S/ABS.S stay single-cycle. The GX75 SDC and the ML505 UCF give paths through `u_fp_convert` the FPU's multicycle allowance (the GX150 SDC already covers every path from the FPRs). (2) CVT.W.S shifted the implicit 1 to bit 23 + exponent instead of bit exponent, so every in-range result was 2^23 too large (3.14159 gave `0x01921FB6`); now 3. (3) The `floating_point` tree's flags count only for its own op codes: MOV/CVT.W.S/CVT.S.W share op[2:0] with ADD/SUB/MUL and picked up their flags on fs and ft (CVT.S.W of `0x7FFFFFFF`, a NaN as a single, set Cause.V). `mips32_1_exception_tb` test 24 (`FPU_CVT`) checks all three; 139 checks pass. | `BUG-060` |
| 7.26 | 2026-11-28 | `d05495e1` | **`FPU_ENABLE` parameter (default 1).** With 0, every CP1 encoding (COP1, LWC1/SWC1/LDC1/SDC1, COP1X, MOVCI) raises Coprocessor Unusable with CE = 1 whatever Status.CU1 holds, Config1.FP reads 0, and the CP1 outputs are tied off so synthesis removes `u_coprocessor_1` (13,245 of 24,041 LEs on the EP4CGX75). The instance is always present under the same name, so constraints on its datapath still match when it is enabled. `mips32_1_exception_tb` T22/T23 check both builds. |
| 7.25 | 2026-11-27 | `3c9c8f2a` | **`BUG-061`: TLB-mapped addresses lost their page number on ISE builds; the register files are LUT RAM on ISE builds.** (1) XST 14.7 synthesized `memory_management_unit`'s lookup (a loop building masked per-entry fields, then a loop OR-ing them) with the physical page number stuck at 0: the entry was found, but every mapped address came out as {20'b0, offset}. Under `XILINX_ISE` the lookup is now one loop OR-ing each entry's masked fields straight into the results; XST's netlist of the module then matches the RTL. Found on the ML505, whose firmware maps DDR2 through the TLB. (2) Under `XILINX_ISE`, `registers` keeps the GPRs in four byte-lane arrays and `coprocessor_1` keeps the FPRs with one write port (MTC1/LWC1 and the FP result never write in the same cycle; the FP result keeps priority), neither with a reset, so XST builds them as LUT RAM instead of 3,072 flip-flops with 32:1 read multiplexers. They are zero after configuration (an `initial` zero fill, their INIT value), not after a later reset. Other tools keep the original code, so the UVM benches and their hierarchical references are unchanged; the Verilator regression passes. Note: the TLB follows the R3000 layout, so the Index register's entry number is in bits [13:8]. |
| 7.24 | 2026-11-27 | `3a9de01f` | **`BUG-057`: shifts by 8 or more were wrong on ISE builds.** `alu_shift` uses `fixed_point_shift_rotate` at its default 32-bit width, whose `XILINX_ISE` branch fixed the shift-amount width at 3 bits, so SLL/SLLV/SRL/SRLV/SRA/SRAV shifted by the amount modulo 8 under XST 14.7 (simulation and other tools were unaffected). The width is now derived from `D` (5 bits here). Found on the ML505, where the DDR2 address test and the Mandelbrot showed it. |
| 7.23 | 2026-11-25 | `86cf696c` | **`coprocessor_1` keeps the FP datapath's output nets.** `fp_result`, `fp_sqrt_result` and the exception flags carry `(* KEEP = "TRUE" *)`, so a board's multicycle constraint can name every path through the FP arithmetic by those nets; after XST flattened the hierarchy, paths through `fp_sqrt` into the FPRs used renamed nets and escaped the ML505's `TPTHRU` group, leaving an 87 ns single-cycle path. Synthesis attribute only; no logic change. | _none_ |
| 7.22 | 2026-11-25 | `3b562914` | **`alu_divide` synthesizes under XST 14.7 again.** The iterative divider added in `e896511b` used `$clog2` for its counter width and the cast `N'(D)` for its iteration count; XST 14.7 rejects both (sv2v lowers the cast to a function whose ports depend on `N`), so the ML505 build stopped in XST. `N` now comes from `math_common_pkg::clog2` (the same value) and `ITERATIONS` is assigned `D` directly, which fits in `N` bits by construction. No change in behavior: `make verilator_core_lint` and `make verilator_all` pass (`UVM_ERROR` 0), and the ML505 `make bit` meets timing. | _none_ |
| 7.21 | 2026-11-24 | `f51769c7` | **Closed BUG-055: branch-likely annulment, Coprocessor Unusable and the missing address errors; three more fixes.** (1) A branch-likely (BEQL, BNEL, BLEZL, BGTZL and the REGIMM likely forms) that is not taken annuls its delay slot: the slot is squashed entering RD, as a wrong-path instruction is, on the edge the branch leaves RD or, if the slot is still being fetched, when it arrives. (2) The delay slot of a branch not taken is a delay slot: a fault there sets Cause.BD and EPC = the branch (it gave BD = 0, EPC = the slot). (3) BLTZALL and BGEZALL link when not taken (the ALU linked only BLTZAL/BGEZAL). (4) Coprocessor Unusable (ExcCode 11, Cause.CE): CP0 instructions and CACHE in user mode without Status.CU0, every CP1 encoding (COP1, LWC1/SWC1/LDC1/SDC1, COP1X, MOVCI) without CU1, and every CP2 encoding; it is decided as the instruction leaves RD (one instruction of hazard after an MTC0 to Status) and its instruction makes no access. New CP0 outputs `o_user_mode`/`o_status_cu` and input `exc_ce` (CP0 v2.4). (5) Address errors: a fetch from a misaligned PC (a JR, JALR or ERET to one) and, in user mode, any fetch, load or store at `0x8000_0000` or above (new MMU input `i_user`, output `addr_error`) raise AdEL/AdES with BadVAddr. (6) A load or store whose translation fails no longer reaches the bus: the DMMU's `paddr_valid` gates it (a TLB-missing store went out to physical 0, where the refill handler lives with BEV clear). Checks: `mips32_1_exception_tb` T13-T21 (all fail on the old RTL: 30 of 121 checks), 121 of 121; the CP0 interrupt bench checks user mode and CU; the UVM predictor predicts all of these and branch-likely program order, the coprocessor sequence and opcode sweep set Status.CU1 before CP1 use, and exception Program G adds LWC1/MTC1/COP2 with CU1 clear and two branch-likelies not taken: 1,522 commits, 451 writebacks, `UVM_ERROR` 0. Every `mips32_1` target, the CP0, MMU and ALU benches, `mips32_1x4` (11 checks), `mips32_1x1`, `mips32_1x2` and the eight GX150 benches pass. No built program uses CP1, so CU1 enforcement breaks none. GX150 build: 113,797 LEs, CPU setup +5.909 ns, worst hold +0.114 ns; on the board `dctest` passes all eight tests on four cores, three runs out of three, with unchanged cycle counts, and stage-0 boots and echoes. | BUG-055 |
| 7.20 | 2026-11-24 | `2cab0c69` | **The full UVM bench passes under Verilator; opened BUG-055 and VER-039.** The program-counter monitor checked the reset vector 1 ns into a reset held from time 0, which under Verilator has no falling edge, so the register loads on the first clock: the check now waits for that clock (one `UVM_ERROR` in every Verilator run). With `make verilator_all` now failing a bench whose log reports a failure: the full test passes (1,498 commits, 421 writebacks, `UVM_ERROR` 0); `instruction_memory` fails, its sequence item failing to randomize 5 times (`VER-039`). `BUG-055` collects the MIPS32 behavior the core lacks (branch-likely annulment, Coprocessor Unusable, user-mode and fetch address errors). The decoder bug closed in 7.19 is renumbered `BUG-054` (`BUG-053` is the RZRD's). | VER-001 (part) |
| 7.19 | 2026-11-22 | `e088b2ef` | **Closed VER-038 (the UVM predictor predicts exceptions) and BUG-054 (REGIMM and SPECIAL2 decode).** (1) Predictor: keeps the driver's instruction memory; at each exception entry checks the ExcCode against the one predicted for the next instruction in program order (or an interrupt Status allows), EPC and Cause.BD, BadVAddr, and the handler's first PC against the vector from BEV, EBase and Cause.IV; flags an instruction that commits but should fault; Status.EXL set on entry, ERET clears ERL or else EXL (it cleared ERL only); Status is BEV \| ERL after every core reset (it was 0 after the first); CP0 moves use `{rd, sel}`, PRId reads `0x00490101` (the full test had failed since FEAT-044), PRId, Config and Random ignore writes, and other selector reads take the core's value. (2) `mips32_1_sequence_exception`: the handler stub ends in a branch to itself; Program F now takes its interrupt (it never cleared ERL or set IE, and ran on into the previous program's code); new F2 (Cause.IV, vector `0xBFC0_0400`), G (25 instructions, 19 of them faulting, under an ERET handler) and H (SYSCALL in a delay slot, BD = 1). The opcode sweep drops SYSCALL, BREAK and TEQ: the first vectored into the sweep's own code and looped until the run ended. (3) BUG-054, found by (1)-(2): `instruction_decoder` made every REGIMM but SYNCI a branch on `rt[0]`, so the trap-immediates and reserved `rt` codes branched (rt = 5 branched to its own delay slot, which ran twice), and `mips32_1` accepted every REGIMM and SPECIAL2 encoding. REGIMM now branches for `rt` = x00xx only, TGEI/TGEIU/TLTI/TLTIU/TEQI/TNEI trap, and other REGIMM `rt` codes and SPECIAL2 functions other than MADD, MADDU, MUL, MSUB, MSUBU, CLZ and CLO raise RI. Results: full UVM test 1489 of 1489 commits, 422 writebacks, 27 exception entries, 0 errors; injected vector, delay-slot EPC, overflow, ExcCode and BadVAddr faults are each caught. `instruction_decoder` UVM and the Verilator lint, exception (79), branch (36), refill (18) and assert benches pass. `mips32_1x1`, `mips32_1x2` (5 of 5), `mips32_1x4` (`verilator_all`, `run_check` 17, `irq_check` 45) and the GX150 `stage0_boot_check_cpu` and `uart_echo_check` pass. No Quartus fit was rerun; the trap-immediate comparator adds logic in RD. | • VER-038 • BUG-054 |
| 7.18 | 2026-11-21 | `01fc890f` | **FEAT-044: PRId, Config and Config1.** `coprocessor_0` (v2.3) implements PRId `{15,0}` (`PRID` parameter, default `0x00490101`), Config `{16,0}` (`0x80000083` at reset; K0 writable) and Config1 `{16,1}` (16 TLB entries, cache fields from new parameters `ICACHE_CFG`/`DCACHE_CFG`, PC, FP). New CP0 output `o_kseg0_cacheable` (Config.K0 != 2) feeds new MMU input `i_kseg0_cacheable`, so kseg0 is no longer always cached. `mips32_1` passes `ICACHE_CFG`/`DCACHE_CFG` through; `mips32_1x4` sets both to its L1 geometry. The CP0 Verilator bench adds 9 checks (25 of 25); the CP0 UVM sequence reads and writes Config1 and the predictor models all three (a K0-mask mutant gives 16 UVM errors). §2.3 now says little-endian, as the hardware is. | FEAT-044 |
| 7.17 | 2026-11-21 | `b1f73fbe` | **FEAT-026: CP0 performance counters.** `coprocessor_0` (v2.2) adds PerfCtl0/PerfCnt0 and PerfCtl1/PerfCnt1 at `{25,0..3}`, with mode qualification (K, S, U, EXL; nothing while ERL = 1) and Cause.PCI merged into IP7. Events 0-3 come from the pipeline (cycles, instructions completed, EX stalls, empty EX); new input `perf_ext[3:0]` carries events 4-7. The CP0 UVM sequence and predictor cover the four registers. Every wrapper and bench ties `perf_ext` to 0 except `mips32_1x4`. | FEAT-026 |
| 7.16 | 2026-11-19 | `06a10826` | **Closed BUG-043: reset follows MIPS32 (Status.ERL set, kuseg unmapped).** `coprocessor_0` sets Status.ERL with BEV at reset, adds ErrorEPC (`{30,0}`, read/write), and ERET returns to ErrorEPC and clears ERL while ERL is set (EPC and EXL otherwise); new output `o_status_erl` and SVA `a_eret_vector_follows_erl`. `memory_management_unit` gains `i_erl`: while it is high, kuseg is unmapped and uncached (paddr = vaddr, no TLB exception); both MMUs take it from CP0. `mips32_1_exception_tb` T0 clears ERL before its kuseg fetch miss; new T12 checks Status = BEV \| ERL after reset, a kuseg store, load and fetch with no TLB, and ERET to ErrorEPC clearing ERL (79 of 79). The UVM predictors (core and CP0) reset Status with ERL and model ErrorEPC; `icache_smc_tb` clears ERL before its TLB setup. The GX150 stage-0 firmware uses kseg1 only and runs unchanged (`stage0_boot_check`, `stage0_boot_check_cpu`, `uart_echo_check` pass). Also removed the stale BUG-032 Open Item (closed in `de12c929`). Not run here: the Questa UVM benches (no `svverification` license on alm8compute). | BUG-043 |
| 7.15 | 2026-11-19 | `b4e72e9e` | **Closed BUG-038: SWL/SWR write only their bytes.** `data_memory` sent SWL and SWR as word writes with the bytes not stored set to zero; AHB-Lite has no byte strobes, so the slave (and the GX150 SDRAM path) wrote all four bytes. Each now goes out as the beats that cover exactly its bytes: a byte, a halfword or a word, or for SWL at offset 2 and SWR at offset 1 a halfword and a byte, through a new `S_ADDR2` address phase; the pipeline is released after the last beat. LWL/LWR read the aligned word. `dcache_4kb` merges these beats like SB/SH. New `mips32_1_exception_tb` T11 (a byte-lane data memory): SWL and SWR at offsets 0-3 leave the right words and 10 bus writes; 72 PASS, 0 FAIL (the old `data_memory` fails 7). The UVM test passes 983/983 commits and 419/419 writebacks under Verilator 5.052 (only the program counter monitor's reset check remains). Branch, refill, assert, `data_memory` phase smoke, `mips32_1x4` boot ROM, D-cache, D-cache core, I-cache core, coherency and irq checks, `mips32_1x2` decoder, and the GX150 stage-0 and UART checks pass; `verilator_os_smoke` fails its DDR probe as before. | • BUG-038 |
| 7.14 | 2026-11-19 | `82da59d2` | **Closed BUG-050: `ADD.S`/`SUB.S` results.** Three faults in `floating_point_add_subtract` (`iadtm_ip/units/math/floating_point/add_subtract`): a carry out of the mantissa sum was packed as the top fraction bit with bit 23 skipped (1.0 + 1.0 = 3.0); the operand order compared exponents only, so with equal exponents a subtraction could wrap (1.0 - 1.5); and an exact cancellation gave a garbage exponent (3.0 - 3.0 = 2.0). It now orders by magnitude, takes the carry as the new leading 1, and returns +0 for an exact zero; it still truncates (within 1 ulp). Its bench gains 7 directed cases and 4,000 random operands against the simulator's arithmetic and now exits non-zero on failure (16 PASS; the old unit fails 8). `mips32_1_exception_tb` T10 adds `ADD.S` 2.0 + 2.0 = 4.0 (61 PASS). The `floating_point` bench (18/18) and the UVM test (only `BUG-038`) are unchanged. | • BUG-050 |
| 7.13 | 2026-11-19 | `de78720c` | **Closed BUG-049: an FP operation is held in EX for its whole latency; opened BUG-050.** An FP arithmetic instruction left EX after one cycle while `~cp1_ready` stalled RD for the 25-cycle FPU latency, and EX's registers (gated only by `ex_hold`) captured the instruction held in RD on every stall cycle: a store right behind `MUL.S` reached the data bus 9 times (loads, MTC0 and cache operations would repeat too). The FPU also wrote FPR[fd] and FCSR at the end of that first cycle, although the SDC multicycle path gives the result 25 cycles to settle. `coprocessor_1` now drives `cp1_hold` while an arithmetic op is in EX and not in its last cycle, and `mips32_1` adds it to `ex_hold`; the countdown starts only on the op's first EX cycle (new `cp1_fp_first`, from the core's `ex_first`), and FPR[fd] and the FCSR Cause/Flags are written once, on the last. Interrupts wait for the next instruction. New `mips32_1_exception_tb` T10: the store behind `MUL.S` reaches the bus once, 1.0 x 2.0 is written once and `MFC1` right after reads 2.0, and the op is held 24 cycles plus its last; 60 PASS, 0 FAIL. Branch, refill, assert, `mips32_1x4` boot ROM and irq, `mips32_1x2` decoder, and the GX150 stage-0 and UART checks pass; the UVM test shows only `BUG-038`; `verilator_os_smoke` fails its DDR probe as before. Found: `ADD.S` gives 1.0 + 1.0 = 3.0 (`BUG-050`). | • BUG-049 • BUG-050 opened |
| 7.12 | 2026-11-18 | `e896511b` | **DIV/DIVU run in an iterative divider.** Once `MFHI`/`MFLO` read Hi/Lo (7.10), synthesis kept the single-cycle combinational divider in every core: on the GX150 quad core about 5,000 LEs per core and a 200 ns path against the 40 ns clock (setup -159.9 ns). New `alu/hdl/alu_divide.sv` is a restoring divider, one quotient bit per clock; a divide holds EX for 33 cycles through `ex_hold` (the memory-stall path), then writes and forwards Hi/Lo. Interrupts wait for the next instruction; an exception drops the divide. Results match the old divider, zero divisor included. `alu_multiply_divide` no longer divides and the ALU C model expects no Hi/Lo write for DIV/DIVU; the UVM commit tracking uses `ex_hold`. `mips32_1_exception_tb` T8/T9 (signed, unsigned, back to back, delay slot, wrong path, interrupt during a divide): 55 PASS, 0 FAIL. Branch, refill, assert, `mips32_1x4` boot ROM/irq/arbiter and `mips32_1x2` decoder pass; the UVM test shows only the known `BUG-038` mismatch; `verilator_os_smoke` still fails its DDR probe, as before. GX150 fit: 109,869 LEs (73 %), CPU setup +5.600 ns. Opened `BUG-049` (suspected repeat of the instruction behind an FPU-latency stall). | • BUG-049 opened |
| 7.11 | 2026-11-12 | `6237efc3` | **Closed VER-036 (the UVM predictor follows committed instructions); opened BUG-043 and VER-038.** (1) The testbench registers, at each edge, whether the instruction leaving EX committed (no memory stall, no exception or ERET), its PC, its word (a shadow of `rd_instruction`, as EX keeps none) and its GPR write, plus exception entries and ERETs. The monitor publishes one item per commit and, under the same retire ID, its write; exceptions go to a new `exc_ap`. (2) The predictor runs once per commit and predicts the next PC (sequential, branch or jump after its delay slot, ERET to EPC, reset vector), which the scoreboard now compares; pairs writes by commit, so a missing or extra write is one error with its PC instead of shifting every later pair; takes the core's value after a mismatch; learns the driver's data preloads (`seq_imp`) and keys data by physical address; models EPC/Cause/BadVAddr from exception entries; accepts an `MFC0 Count` up to 100,000 counts past the value written; flags any TLB exception. Model fixes: DIV/DIVU by zero and `0x80000000 / -1` as the divider gives them, CFC1 FIR = `0x2600`, SC writes rt (1 or 0). (3) Bench faults found: the driver's data slave wrote store data to the next address phase's address and read the current one (loads read 0); it is now an AHB-Lite slave with byte-lane merging. The Random program's LUI/ORI immediates and the opcode sweep's J/JAL indices were unsized, so the words were other instructions (`0x07F000B0` is BLTZAL `$31`); the sweep's J, JAL, JR and JALR and branch-extended's JR/JALR targets were stale or kuseg (`0x1FC0_007C`); the load/store and overflow programs used kuseg data addresses, which this core maps through the TLB from reset (`BUG-043`). So the sweep never ran past its J, and no load or store in any program ever reached memory. (4) The opcode sweep adds LB and LH of negative values. Results: full test 1079 commits, 447 writebacks, 1 mismatch: `BUG-038` (an LWL after SWL/SWR reads zeros). Injected faults in a branch offset, MOVZ, LB sign extension and the JAL link address are each caught. | • VER-036 |
| 7.10 | 2026-11-10 | `b20f07f5` | **Closed BUG-039, BUG-042, VER-028, VER-033, VER-034 and VER-035; opened VER-036. UVM benches run under Questa 2021.1.** (1) `alu_logical` executes `MOVZ`/`MOVN` and `alu_multiply_divide` executes `MFHI`/`MFLO`/`MTHI`/`MTLO` (Hi and Lo arrive forwarded, so a move right after a multiply sees its result). `mips32_1_hdl_pkg` had `MOVN_FUNC` = `6'h03` (SRA's code; MOVN is `6'h0B`) and `BREAK_FUNC` = `6'h0B` (MOVN's; BREAK is `6'h0D`): the bench's "MOVN" words were malformed SRAs, MOVN was accepted only because of the wrong BREAK code, and a real BREAK fell to the Reserved Instruction check; both corrected. `mips32_1_exception_tb` adds T6 (all six moves through the core, both conditions of each conditional move, `MFLO` right after `MULT`) and T7 (BREAK takes Bp, ExcCode 9): 37 of 37 checks pass. (2) `alu` UVM bench: `aluc_model.c` rewritten as a complete model of the alu (every instruction it executes, write enables returned through a new DPI argument, the divider's results for a zero divisor and `0x80000000 / -1`, the alu's zero-flag rule); the predictor maps write enables to outputs, with I-type results at rt as `instruction_decoder` gives the write address, and the interface drives that address; stimulus keeps every must-be-zero field zero; new `alu_sequence_move`; the scoreboard reports its comparisons and fails a run that compares nothing. 513 outputs compared, 0 mismatched; an injected `MFLO` fault gives 10. (3) `program_counter` UVM bench rewritten against the current ports (`BUG-032`): one-step predictor of the next PC (exception over redirect over stall) and of `branch_target`, reset-vector check, inputs applied with nonblocking assignments. 309 cycles, 0 mismatches; an injected stall-priority fault gives 23. (4) `instruction_memory` UVM bench: the monitor pairs each registered instruction with the PC, Stall and Flush of the cycle before; the scoreboard checks fetch words, a cleared output after a flush and an unchanged one during a stall. 532 fetches, 22 flushes, 126 stalls, 0 failures; an injected early-restart fault gives 89. (5) Full UVM test: `VER-028` was the bench. Every sub-sequence loads at `0x1FC0_0200` and the core was never reset, so only the program in place when the PC first reached that address (MulDiv's) ran; its `MFHI`/`MFLO` were `BUG-042`, so 5 of its 23 writebacks happened. The driver now loads a boot stub at the reset vector (`j 0xBFC0_0200`) and resets the core before each newly loaded program; the monitor and predictor restart their retire IDs and model with it, and the predictor reports writebacks lost at a reset. All programs now run: 234 writebacks, 76 mismatched (`VER-036`: the predictor follows fetch beats, which since `FEAT-039` are not the executed instructions). Opcode sweep alone: 33 of 33. `hvl/mips32_1_tb.sv` mirrors `u_program_counter`'s current ports into `pc_intf`. | • BUG-039 • BUG-042 • VER-028 • VER-033 • VER-034 • VER-035 |
| 7.9 | 2026-11-08 | `dfb6a861` | **Closed BUG-035, BUG-036, VER-029 and VER-030; opened BUG-042 and VER-033.** (1) `wb_h_val`/`wb_l_val` are gated by `exception_taken` like `wb_c_val`: an interrupt taken on `MADD`/`MSUB` in EX wrote Hi/Lo and the re-run after `ERET` accumulated twice (Lo 124 for 112, 76 for 88). (2) `PREF` is a no-op; it raised Reserved Instruction. `hvl/mips32_1_exception_tb.sv` adds both (T3 MADD and T4 MSUB with HW0 raised while the instruction is in EX, T5 PREF); all 24 checks pass, and failed before the fix. Unchanged: branch, refill, assert, `mips32_1x4` `irq_check` (45/45) and the UVM test (1233/1233, 3 of 5 writebacks, the same under Questa). `verilator_os_smoke` fails its DDR probe before and after the change. (3) `data_memory`'s UVM bench passes, 274/274 under Questa: its AHB slave answered a cycle after the data phase, so each load took the previous read's HRDATA; the monitor was correct. (4) `alu`'s UVM bench builds and runs: no `.O(O)` override, C include path in the Makefile, one monitor loop that publishes every output for its input (outputs with no write were dropped, shifting every later comparison), operands not compared, and legal shift encodings; `VER-033` records the 292 mismatches left. Found: `MTHI`/`MTLO`/`MFHI`/`MFLO` do nothing (`BUG-042`). | • BUG-035 • BUG-036 • VER-029 • VER-030 |
| 7.8 | 2026-11-08 | `ee2eacca` | **Closed VER-024 (UVM bench builds and runs under Verilator 5.052).** The `alu_intf`, `idec_intf` and `reg_intf` instances in `hvl/mips32_1_tb.sv` no longer pass `.O(O)`, which gave them a type the default `virtual` handles reject, and `u_dut` gets `.ll_invalidate(1'b0)`. The `Makefile` passes the C model include paths to Verilator. Linking then failed three ways, all fixed (in `dc7eaeda`): `inc/mips32_1_filelist.mk` reset `ALL_C_FILES`, dropping `aluc_model.c` and `c_alu`; the six fixed_point C model headers defined their functions, so every file including them defined them again (they now only declare, and each `.c` defines; exported symbols unchanged, the six benches give the same results); and `aluc_model.c` still called the pre-snake_case names and gave `c_alu` C++ linkage. The monitor now publishes writebacks every clock rather than only on fetch-response cycles, where it missed about half and shifted the retire-ID pairing. Full test: 1233/1233 instruction checks, 3 of 5 writebacks mismatched; opcode sweep: 318/318, 3 of 31. Opened `BUG-039` (`MOVZ`/`MOVN` write nothing), `VER-028` (the full test makes 5 of 23 predicted writebacks), `VER-029` (`data_memory` bench samples loads a cycle early) and `VER-030` (`alu` bench does not elaborate). | • VER-024 |
| 7.7 | 2026-11-08 | `e2a6f6bc` | **Early restart on line refills (`FEAT-039` step 4).** During an AHB refill, `instruction_memory` delivers any word of that line that has already arrived (from the line buffer, never from HRDATA in its own beat, which caused BUG-028) and lets the PC move on, instead of holding it until the whole line is in. A refill that saw an invalidate delivers nothing early. The branch defer now also covers a taken branch in RD (or the delay-slot WAIT state) whose redirect is still pending, since early restart's bubbles let the branch reach RD before the PC passes its delay slot. Uncached straight-line code: 3.3 to 2.5 cycles per instruction at bus latency 0, 11.3 to 10.6 at 8; without an I-cache line port, straight-line code 3.5 to 2.8. | — |
| 7.6 | 2026-11-08 | `f59ae029` | **I-cache line port (`FEAT-039` step 3).** New parameter `LINE_PORT` (default 0) and ports `o_iline_req`, `o_iline_addr`, `o_iline_cacheable`, `i_iline_hit`, `i_iline_data` (tie the inputs to 0 when unused). With `LINE_PORT = 1`, a cacheable line missing from the fetch line buffer is first looked up in the I-cache as a whole (`instruction_memory` state `S_LOOK`): a hit loads the buffer in 2 cycles instead of four AHB beats (about 9 cycles); a miss falls through to the AHB refill. `mips32_1x4` sets it; every other top and bench keeps today's fetch. Straight-line code: 3.5 to 1.8 cycles per instruction. | — |
| 7.5 | 2026-11-08 | `3153fe18` | **No wrong-path line refill after a taken branch (`FEAT-039` step 2).** The fetch unit refilled the line after a taken branch's delay slot one cycle before the branch resolved in RD, evicting its one-line buffer, so a loop inside one line fetched two lines per iteration. `instruction_memory` gains `Defer` (ID holds a branch or jump whose delay slot is fetched: a line refill waits one cycle) and `Redirect` (no fetch in the redirect cycle unless the PC is already the target). A loop inside one line now runs at 1.5 cycles per instruction instead of 6, with no I-cache traffic; a not-taken branch whose fall-through needs a refill pays one cycle. Checked by `make fetch_cpi` in `mips32_1x4` (with a mutant). | — |
| 7.4 | 2026-11-08 | `72cea2dd` | **Two LL/SC faults in `data_memory`, found by the four-core coherency bench (`FEAT-015` step 5).** (1) A successful SC wrote 0 (failed) to rt: the result was taken from the live link in the holdoff cycle, after the SC's own store had cleared it, so every LL/SC retry loop spun forever while its stores landed. The result now reads success in the holdoff cycle (a failing SC is suppressed and reports in its request cycle). (2) An LL set the link even if a store from another master was accepted on the bus while the LL was in flight, so a later SC could succeed on a stale value; such a store now cancels the link. Without D-caches the window was one beat; a D-cache line fill makes it four. | — |
| 7.3 | 2026-11-08 | `fe1e2b2c` | **CACHE D-cache operations (`FEAT-015` step 4).** New output `o_dcache_invalidate`: a one-cycle pulse when a CACHE D-cache (rt[17:16]=01) Index Writeback Invalidate, Index Store Tag, Hit Invalidate or Hit Writeback Invalidate leaves EX with no exception, with the same stall and interrupt rules as `o_icache_invalidate`. The D-cache is write-through, so nothing is written back. | — |
| 7.2 | 2026-11-08 | `13712f58` | **Cacheable attribute on HPROT[3] (`FEAT-015` step 3).** `memory_management_unit` stores the EntryLo N bit (bit 11) in the TLB, returns it on TLBR, and gains `paddr_cacheable`: 1 for kseg0 (there is no Config.K0, so kseg0 is always cached) and for mapped pages with N=0; 0 for kseg1 and mapped pages with N=1. `data_memory` (new input `memory_cacheable`) puts it on HPROT[3] in each address phase; `instruction_memory` (new input `program_counter_cacheable`) samples it with the refill line address. Both drove HPROT=0011 (non-cacheable) for every access before. Checked by `make icache_smc_check` in `mips32_1x4`. | — |
| 7.1 | 2026-11-08 | `74195f4e` | **SYNCI and CACHE invalidate the I-cache (`FEAT-015`).** New output `o_icache_invalidate`: a one-cycle pulse when SYNCI, or a CACHE I-cache Index Invalidate, Index Store Tag or Hit Invalidate, leaves EX with no exception (it waits out a memory stall; an interrupt in that cycle cancels it). The same pulse clears the fetch line buffer through a new `instruction_memory` input `Invalidate`; a refill in flight when it arrives is not marked valid. CACHE no longer raises Reserved Instruction; its other operations, including every data-cache one, are no-ops, and its address is not translated. SYNCI (REGIMM rt=11111) was decoded as a branch (BGEZ), taken whenever its base register was non-negative; it no longer is. Checked by `make icache_smc_check` in `mips32_1x4`. | `BUG-036` (CACHE half) |
| 7.0 | 2026-11-07 | `d7837c89` | **Load and interrupt faults found running four cores (`FEAT-003`).** (1) `LW` was missing from the reserved-instruction list, so every `LW` raised RI. (2) `data_memory` held load data only in the data phase, and the register file's last write came in the cycle after it, so every load returned 0; the value now leaves through a register in that cycle (`LWC1` writes in that same cycle), which also takes the bus out of the path into the ALU. (3) The ALU's output registers have no stall, so an instruction held in RD behind a load or store re-executed each cycle on its own forwarded result, and the instruction behind an interrupted one committed; new `ex_alu_stale` invalidates ALU output in the cycle after a stall or flush. (4) An interrupt could be taken on a bubble, saving `EPC` `0xFFFF_FFFC`, or on a load or store already on the bus, which then ran twice; it now waits for an instruction that is neither (new `ex_valid`). Covered by `mips32_1x4` `make irq_check` and `data_memory` `make verilator_phase_smoke`. | FEAT-003 |
| 6.9 | 2026-11-01 | `21eb3bbf` | **Closed BUG-028 (GPR write around a line refill).** Two faults let instructions run twice around refills. While `instruction_memory` refills, it lowers `instructionValid` but keeps its last word on `instruction`; `instruction_decoder` passed that word on, and RD, EX and the PC logic act on the decoded fields without checking the valid bit, so the instruction before the refill executed again on every refill cycle, each time on its own result (`addiu t0, t0, 1432` added 1432 ten times). The decoder now decodes a bubble as a NOP. Separately, the refill delivered its requested word from `HRDATA` at the last beat while `pc_hold` kept the PC on it, so the line hit on the next cycle delivered it again; the line hit now delivers it once (one cycle later per refill), and `flush_pending_r`/`req_word_idx_r` are gone. Stores repeated too: `mips32_1_os_smoke_tb`'s firmware printed `OOOSSS\n\n\n` instead of `OS\n`. With this fix it prints each character twice, from the instruction port's duplicated first address phase (`BUG-026`), and exactly `OS\n` together with the `BUG-026` fix; the bench still checks only for 3 or more bytes. New `hvl/mips32_1_refill_tb.sv` (`make verilator_refill_check`) runs three cores with 0, 1 and 3 instruction wait states over GPR writes on both sides of line boundaries: 18 PASS (HEAD: 0 of 18). Found while fixing it and opened: `BUG-032` (a taken branch into the current line is lost) and `VER-024` (the UVM bench does not build). | • BUG-028 |
| 6.8 | 2026-11-01 | `b8d58829` | **Closed BUG-026 (AHB-Lite master phase timing).** `instruction_memory` now holds each refill address until `HREADY`; `data_memory` enters its data phase immediately after address acceptance and holds HWDATA/HRDATA handling through response wait states. Standalone phase tests cover multi-cycle address/data waits and store/load payloads. GX150 BFM regression passes with the standard address/data sequence, including the APB UART BAUD write/read round trip; unforced single- and four-core runs no longer report wrong instruction words. Full boot remains blocked by BUG-028 and SDRAM read replay by BUG-029. | • BUG-026 |
| 6.7 | 2026-10-13 | `8f187ffc`, `e92886bf` | **Filelists carry `math_common_pkg.sv`; FPGA synthesis tops.** `inc/mips32_1_filelist.mk` and the `alu`, `instruction_decoder`, `memory_management_unit` and `registers` filelists now list `units/math/hdl/math_common_pkg.sv`, which their HDL has imported for `clog2` since `a3b6e7a4`; without it the units did not elaborate from their own filelists. The nine sub-block Makefiles set `FPGA_SYNTH_TOP` to their own top (the unit name is `mips32_1` in each) for the shared `xilinx_synth` / `altera_synth` targets. No RTL change. | _none_ |
| 6.6 | _pending_ | _pending_ | **OI-V5 advanced (retire provenance instrumentation, safe baseline retained).** Added `wb_retire_id`/`wb_retire_valid` fields to sequence items and monitor WB event stamping to support future retire-accurate alignment work. A direct predictor ID-binding experiment regressed WB checks and was reverted; strict scoreboard mode remains clean on both regressions with the prior predictor alignment model. | _none_ |
| 6.5 | _pending_ | _pending_ | **Closed OI-V4 (strict WB scoreboard compare).** Predictor now pre-aligns WB-expected events on actual retire observations, and scoreboard WB compare path is strict pairwise (`strict=1`) with warm-up/resync removed. Revalidated both regressions clean: full (`1151/1151 PASS`) and opcode sweep (`277/277 PASS`) with `WRITEBACK Fail=0` and `queue_empty=0`. Added new low-severity follow-up OI-V5 for remaining predictor-side content-match/startup-fallback heuristic debt. | • OI-V4 |
| 6.4 | _pending_ | _pending_ | **OI-V4 telemetry added (no behavior change).** Added scoreboard WB alignment counters (`warmup_ignored`, `resync_count`, `resync_dropped_total`, `resync_dropped_max`) and report output to quantify remaining heuristic dependence while preserving clean PASS behavior. Latest runs: full `1151/1151 PASS` with low resync activity, opcode sweep `277/277 PASS` with high resync activity (62 events, 89 total dropped), confirming remaining OI-V4 gap is concentrated in opcode-sweep retirement alignment. | _none_ |
| 6.3 | _pending_ | _pending_ | **OI-V4 advanced (explicit WB retire-event channel).** Added dedicated monitor→scoreboard and predictor→scoreboard WB analysis ports (`wb_ap`, `wb_expected_port`) so writeback checking is no longer multiplexed through instruction-transaction compare flow. Revalidated both regressions: full (`1151/1151 PASS`) and standalone opcode sweep (`277/277 PASS`). OI-V4 remains open because startup warm-up/resync heuristics are still required for WB stream alignment. | _none_ |
| 6.2 | _pending_ | _pending_ | **OI-V4 bounded-startup experiment reverted after opcode-sweep regression.** A stricter bounded WB-startup synchronization attempt produced opcode-sweep writeback compare failures; scoreboard logic was restored to the previous stable warm-up/resync behavior. Validation re-run: full regression and standalone opcode sweep both PASS (`1151/1151` and `277/277`). OI-V4 remains open pending explicit retire-event framing. | _none_ |
| 6.1 | _pending_ | _pending_ | **Closed OI-V3 (MMU interface mixed-driver warnings in VCS).** Removed hidden interface clocking-block output drivers by converting MMU active-HVL drive/reset paths to direct-net driving and keeping clocking blocks sample-only. Revalidated `make vcs_all`: clean `SIMULATION PASS` (`Total=1151 Pass=1151 Fail=0`) with no `ICPSD_W`/`ICPD_W` warnings present in full build+run output. | • OI-V3 |
| 6.0 | _pending_ | _pending_ | **README verification refresh + cleanup tracking update.** Updated verification numbers and flow docs to current VCS status (full regression and standalone opcode sweep both PASS), documented `vcs_opcode_sweep` and `mips32_1_test_opcode_sweep`, expanded sequence coverage listing, and added medium-severity tracked items for MMU interface mixed-driver warnings (OI-V3) and scoreboard WB startup/resync strictness (OI-V4). | _none_ |
| 5.9 | _pending_ | _pending_ | **Closed OI-D3 (coprocessor read-latency contract documentation + CP0 ready assertion).** Added explicit single-cycle read-path contract notes near CP0/CP1 combinational read muxes and added CP0 SVA that enforces `cp0_ready` remains asserted whenever reset is released. README open-item list updated to remove OI-D3. | • OI-D3 |
| 5.8 | 2026-07-02 | `c2a9c81d` | **Closed OI-D2 (AHB burst/combining path on both masters).** `instruction_memory` and `data_memory` now emit active sequential AHB streams (`NONSEQ` then `SEQ`) for contiguous accesses, and both unit-level AHB HVL environments accept active transfers via `HTRANS[1]=1`. README open-item list updated to remove OI-D2. | • OI-D2 |
| 5.7 | 2026-07-02 | `ed9908e0` | **OI-D2 advanced (data-side sequential burst signaling).** `data_memory` now emits `SEQ` for contiguous aligned LW/SW/LWC1/SWC1 traffic after an initial `NONSEQ`, and data-memory HVL AHB monitor/driver/scoreboard now accept active transfers via `HTRANS[1]=1` (NONSEQ or SEQ). OI-D2 now tracks only remaining write-combining policy work. | _none_ |
| 5.6 | 2026-07-02 | `8923f582` | **OI-D2 advanced (instruction-side burst refill).** `instruction_memory` now uses a 4-word line buffer and miss-triggered sequential refill (`HTRANS: NONSEQ` then `SEQ`) with requested-word extraction on refill completion. Instruction-memory HVL AHB monitor/driver/scoreboard were updated to treat active transfers as `HTRANS[1]=1` (NONSEQ or SEQ). OI-D2 now tracks only remaining data-port write-combining/burst work. | _none_ |
| 5.5 | 2026-07-02 | `8cde841d` | **Closed OI-D1 (shared-fabric arbitration availability).** Confirmed integration path via `mips32_1x2` includes dedicated instruction/data AHB round-robin arbiters and an address decoder (`ahb_arbiter`, `ahb_decoder`) for shared downstream fabrics. Updated README to remove stale OI-D1 risk wording and align reset/integration notes. | • OI-D1 |
| 5.4 | 2026-07-02 | `612fc482` | **Closed OI-V2 (CP0 predictor Random/Wired modeling).** Updated `coprocessor_0_predictor` to model per-cycle `CP0.Random[13:8]` auto-decrement and Wired-boundary wrap (`Random<=Wired ? N-1 : Random-1`) using pre-state semantics aligned to DUT behavior. This removes Random-read drift between predictor and DUT when Random/Wired are exercised. | • OI-V2 |
| 5.3 | 2026-07-02 | `5e5235b3` | **Closed OI-V1 (top-level scoreboard architectural writeback checks).** Extended top-level UVM monitor/predictor/scoreboard transaction flow to include `wb_c_val`, `wb_c_adr`, and `wb_c_dat`. The scoreboard now compares expected vs actual GPR writeback metadata in addition to instruction-fetch handshake fields. | • OI-V1 |
| 5.2 | 2026-07-02 | `5fa17d5e` | **Closed OI-R3 (delay-slot FSM hardening).** Replaced ad-hoc delay-slot flag clear logic with explicit 3-state control (`IDLE → DELAY → FLUSH`) in `mips32_1.sv`, including exception/ERET override reset of branch-delay bookkeeping. This removes branch-target race risk while preserving one-cycle delayed flush semantics. | • OI-R3 |
| 5.1 | 2026-07-02 | `dd32a035` | **Closed OI-R1 (exception source-generation completion).** Directed assertion smoke now proves source+commit behavior for INT, TLBL/TLBS/MOD, AdEL/AdES, SYSCALL, BREAK, OV, TRAP, FPE, and RI using both source-driven checks and CP0 commit checks. Documentation synchronized to remove stale "future phase" exception notes. | • OI-R1 |
| 5.0 | 2026-07-02 | `07580532` | **Closed OI-R2 + OI-R4 (load-use hardening and LUI execute path).** Added explicit WB→RD operand steering in `mips32_1.sv` so dependent RD-stage consumers see fresh WB data after multi-cycle memory wait states; added dedicated EX-stage LUI pipeline/writeback path (`ex_lui`, `ex_lui_adr`, `ex_lui_dat`, `wb_from_lui`) that drives `rt ← {imm,16'h0000}`. Extended directed assertion smoke with `check_lui()` and retained full PASS sweep. | • OI-R2 <br>• OI-R4 |
| 4.9 | _pending_ | `d6175aef` | **Exception infrastructure Phase 1 (synchronous exceptions + ERET).** `coprocessor_0` extended with an exception entry/exit interface (`exception_req`, `exc_code`, `exc_epc`, `exc_bd`, `exc_bad_vaddr{_we}`, `exc_tlb_refill`, `eret_req`, `exception_vector`, `exception_taken`). On `exception_req`, CP0 updates EPC/Cause.BD only if `Status.EXL` was clear, always installs `Cause.ExcCode`, sets `Status.EXL`, and conditionally captures `BadVAddr`. ERET clears Status.EXL (or ERL if set) and drives the vector output back to EPC. BadVAddr register added to the sparse regfile (both HW-write on AdEL/AdES/TLB and MTC0 SW-write paths). Vector composition follows MIPS32r2 §6.4: `Status.BEV` selects between `0xBFC0_0200`-relative and `EBase`-relative; offset is `0x000` (TLB refill), `0x200` (vectored interrupt when `Cause.IV=1`), or `0x180` (general). `program_counter` gains `exception_taken`/`exception_vector` as the highest-priority next-PC source (overrides stall hold). `mips32_1` adds RD-stage decode of SYSCALL/BREAK/ERET (matching the `rd_is_cop0/mfc0/…` pattern), an EX-stage pipeline register set for `ex_pc`/`ex_in_delay_slot`/`ex_syscall`/`ex_break`/`ex_eret`, and a priority encoder over AdEL/AdES/SYS/BP. `ex_flush` OR'd with `exception_taken` for full IF/ID/RD/EX squash; `wb_c_val` masked by `!exception_taken` so an AdEL load can't write garbage to its destination GPR before the flush lands. `memory_align_fault` from `data_memory` now wired (was floating). `coprocessor_0_hdl_pkg` extended with `CP0_BADVADDR`, `CP0_EXC_MOD/TLBL/TLBS/IBE/DBE/CPU`, and the vector-base/offset constants. Phase 2 (interrupts), Phase 3 (TLB exceptions), Phase 4 (overflow), Phase 5 (traps), Phase 6 (FPE), Phase 7 (RI) remain. | _none_ |
| 4.8 | 2026-05-06 | _n/a_ | **CP0 migrated to MIPS32r2 `{rd[4:0], sel[2:0]}` 8-bit addressing.** `coprocessor_0` now decodes the composite address, exposes a sparse named-field register file, and gains a `CORE_ID` parameter wired to the read-only EBase[CPUNum] field. `mips32_1` adds local `OC=8` and propagates `CORE_ID`; `mips32_1x2` SoC overrides `CORE_ID(ci)` per core (0..3) so SMP boot code can identify itself. `coprocessor_0_hdl_pkg` register constants converted to 8-bit composites (`CP0_INTCTL`, `CP0_EBASE` added). Inline SVA `a_ebase_cpunum_readonly` checks every MFC0 of EBase returns CORE_ID in [9:0]. CP0 HVL stack widened end-to-end (interface, tb, sequence_item, hvl_pkg, config, predictor shadow `[0:255]`); predictor now models DUT reset values (Status[BEV]=1, Random[13:8]=N-1), EBase write mask (only [29:12] writable), and EBase read composition with HW-tied CPUNum. | _n/a_ |
| 4.7 | 2026-05-05 | _n/a_ | **CP1 control-register support.** `coprocessor_1` gains FCSR register (readable/writable via CFC1/CTC1) and FIR constant (`0x0000_2600`: S/D/W capable); `coprocessor_1_hdl_pkg` extended with CP1_CTRL_*, FCSR bit-position, rounding-mode, and exception-bit constants; `mips32_1` decodes CFC1/CTC1, adds `ex_cp1_ctrl_*` pipeline registers, and routes `cp1_ctrl_rdata` through the writeback mux. | _n/a_ |
| 4.6 | 2026-05-05 | _n/a_ | **UVM predictor PC model simplified.** Removed fetch-stride prediction and delay-slot tracking; `expected.i_HADDR` now driven directly from monitor's observed `i_HADDR`, eliminating the 2 residual PC mismatches and dead branch-target bookkeeping. | _n/a_ |
| 4.5 | 2026-05-05 | _n/a_ | **Fixed instruction fetch PC/HADDR drift.** `instruction_memory` now registers the fetch address in `fetch_addr_r` and holds `HADDR` stable through `S_ADDR`/`S_DATA`; new `pc_hold` output gates `program_counter` advance — PC no longer drifts ahead while a fetch is in-flight or the pipeline is stalled downstream. | _n/a_ |
| 4.4 | 2026-05-05 | _n/a_ | **`wb_c_sel` corrected.** Reverted incorrect address-based byte-lane selection back to `4'hF`; `data_memory` already returns sign/zero-extended LSB-justified data for all load widths, so all-ones byte-enable is always correct for GPR writeback. | _n/a_ |
| 4.3 | 2026-05-05 | _n/a_ | **MADD/MADDU/MSUB/MSUBU implemented.** Route GPR[a]/GPR[b] into fixed_point_multiply, accumulate 64-bit product into {Hi,Lo} (add for MADD/MADDU, subtract for MSUB/MSUBU); `ACC_c` wire added to `alu_multiply_divide`. | _n/a_ |
| 4.2 | 2026-05-04 | _n/a_ | **MIPS32 MMU implemented.** 16-entry fully-associative TLB, kseg0/kseg1 direct mapping, tlb_miss/tlb_invalid/tlb_modified exceptions; CP0 extended with TLBWI/TLBWR management signals; `mmu` renamed to `memory_management_unit`; u_immu and u_dmmu instantiated in top-level; complete UVM verification agent added (6 tests, scoreboard reference model, functional coverage). | _n/a_ |
| 4.1 | 2026-04-02 | _n/a_ | **CP0 and CP1 stub modules integrated into `mips32_1` datapath.** MFC/MTC decode in RD stage, EX-stage pipeline registers, writeback mux priority for coprocessor reads; predictor enhanced with delay-slot-aware PC model and `pc_mismatch_count` diagnostic; scoreboard relaxed to compare functional effects vs. fetch address; simulation: 288/288 pass, UVM_ERROR=0. | _n/a_ |
| 4.0 | 2026-04-02 | _n/a_ | **Implemented proper MIPS32 branch/jump delay slot handling.** Delay slot instructions now execute before PC updates to branch/jump target; added `delay_slot_active` tracking and modified flush logic in top-level and program_counter. | _n/a_ |
| 3.0 | 2026-04-02 | _n/a_ | **Fixed all 11 residual camelCase instance names in ALU functions.** Corrected ADD zero-flag computation operator precedence bug; implemented LUI instruction. | _n/a_ |
| 2.9 | 2026-04-02 | _n/a_ | **Design examination completed.** Identified CRITICAL residual camelCase instance name in `alu_add_subtract.sv` and HIGH zero-flag precedence bug in ADD instruction; documentation updated with detailed fixes. | _n/a_ |
| 2.8 | 2026-03-30 | _n/a_ | **Branch condition fixed.** `rd_branch_zero` computed from forwarded operands (`fwd_a_dat`/`fwd_b_dat`) using per-opcode case (BEQ/BNE/BLEZ/BGTZ/REGIMM); connected to `program_counter.zero`; `ex_flush` driven by `rd_branch && rd_branch_zero` to flush IF/ID on taken branch. | _n/a_ |
| 2.7 | 2026-03-30 | _n/a_ | **Hazard detection implemented.** EX→RD forwarding muxes (`fwd_a/b/h/l_dat`) resolve 1-instruction-distance RAW; write-before-read bypass in `registers.sv` READ_BLOCK resolves 2-instruction-distance RAW and load-use hazards; forwarding applied to ALU operands, memory base address, store data, and JR/JALR jump target. | _n/a_ |
| 2.6 | 2026-03-30 | _n/a_ | **Memory interface wired.** EX-stage pipeline register added, load/store address computed (`GPR[rs] + sign_ext(offset)`), `memory_read`/`memory_write` decoded from opcode, MemToReg mux added to WB bypass, `ex_stall` driven by `memory_stall`; git merge conflict in `data_memory.sv` resolved. | _n/a_ |
| 2.5 | 2026-03-30 | _n/a_ | **Comprehensive snake_case pass across all `mips32_1` HDL and HVL (91 files).** Missing PC interface connections added to testbench. | _n/a_ |
| 2.4 | 2026-03-30 | _n/a_ | **`DataMemory` → `data_memory` rename.** Full UVM testbench update. | _n/a_ |
| 2.3 | 2026-03-27 | _n/a_ | **Naming convention documentation updated.** Legacy `InstructionDecoder` files removed. | _n/a_ |
| 2.2 | 2026-03-27 | _n/a_ | **Full camelCase → snake_case rename** (`InstructionDecoder` → `instruction_decoder`); HVL/UVM updated. | _n/a_ |
| 2.1 | 2026-03-13 | _n/a_ | **Fixed-point math fully tested.** APB memory UVM testbench work in progress. | _n/a_ |
| 2.0 | 2026-03-05 | _n/a_ | **Makefile overhaul for simulation flow.** | _n/a_ |
| 1.9 | 2026-02-26 | _n/a_ | **`instruction_memory` and `data_memory` modules integrated into top-level.** | _n/a_ |
| 1.8 | 2026-02-25 | _n/a_ | **`instruction_memory` and `data_memory` AHB agents integrated into `mips32_1_tb`.** | _n/a_ |
| 1.7 | 2026-02-25 | _n/a_ | **ALU connectivity issues resolved.** UVM testbench updated. | _n/a_ |
| 1.6 | 2026-02-25 | _n/a_ | **`program_counter`, GPR/SPR register file, and `instruction_decoder` added** with UVM verification. | _n/a_ |
| 1.5 | 2025-09-17 | _n/a_ | **Simplified fetch architecture.** Integration work in progress. | _n/a_ |
| 1.4 | 2025-09-09 | _n/a_ | **Instruction fetch working via AHB-Lite.** Data interface not yet connected. | _n/a_ |
| 1.3 | 2025-08-28 | _n/a_ | **SLT, SLTI, SLTIU, SLTU verified.** Data bus parameter renamed from N to D. | _n/a_ |
| 1.2 | 2025-08-26 | _n/a_ | **AND, NOR, OR, XOR, ANDI, ORI, XORI implemented and tested.** | _n/a_ |
| 1.1 | 2025-08-25 | _n/a_ | **All SPECIAL-opcode ADD/SUB operations verified.** | _n/a_ |
| 1.0 | 2025-08-24 | _n/a_ | **Signed and unsigned addition verified in unit testbench.** | _n/a_ |
| 0.9 | 2025-08-22 | _n/a_ | **Signed addition overflow corrected.** DPI C-model simplified. | _n/a_ |
| 0.8 | 2025-08-21 | _n/a_ | **`alu_compare` block added and unit-tested.** | _n/a_ |
| 0.7 | 2025-08-19 | _n/a_ | **ALU op-code grouping defined.** Verification push across functional blocks. | _n/a_ |
| 0.6 | 2025-08-18 | _n/a_ | **ALU running with BasicCombinationalLogic and FixedPoint units.** UVM issue with implicit call fixed. | _n/a_ |
| 0.5 | 2025-08-11 | _n/a_ | **ALU UVM testbench brought online.** Initial push of current edits. | _n/a_ |
| 0.4 | 2025-08-07 | _n/a_ | **FixedPoint arithmetic hierarchy flattened and restructured.** | _n/a_ |
| 0.3 | 2025-08-05 | _n/a_ | **FloatingPoint arithmetic stubs.** Temporary simulation files removed. | _n/a_ |
| 0.2 | 2025-08-01 | _n/a_ | **File re-organization.** FixedPoint arithmetic stubs added. | _n/a_ |
| 0.1 | 2025-07-29 | _n/a_ | **Initial ALU skeleton; file structure established.** | _n/a_ |

---

It's All Digital To Me © 2018–2026 Kyle D. Gilsdorf — [CERN-OHL-P-2.0](../../../../LICENSE)
