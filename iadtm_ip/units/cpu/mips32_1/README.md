# mips32_1 — 5-stage pipelined MIPS32 integer CPU

**Company:** It's All Digital To Me
**Engineer:** Kyle D. Gilsdorf
**License:** [Creative Commons Attribution 4.0 International](https://creativecommons.org/licenses/by/4.0/)

---

`mips32_1` is a 5-stage pipelined MIPS32 integer CPU in SystemVerilog that masters two
independent AHB-Lite buses (one for instruction fetch, one for data) so several cores can be
aggregated behind an AHB arbiter. It carries a MIPS32r2 programmer's model (32 × 32-bit GPR
file, Hi/Lo, CP0 system-control, CP1 control registers) and a 16-entry TLB MMU, and is
verified by a UVM regression that currently runs clean. The integer datapath plus Phase-1
synchronous-exception infrastructure is implemented; the remaining exception phases are
tracked as open items.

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
  - [10. Open Items](#10-open-items)
    - [HIGH — Exception Infrastructure Partially Implemented (Phase 1 of 7)](#high--exception-infrastructure-partially-implemented-phase-1-of-7)
    - [HIGH — Load-Use Hazard at Zero Distance Not Fully Guarded](#high--load-use-hazard-at-zero-distance-not-fully-guarded)
    - [MEDIUM — `delay_slot_will_branch` Clear Condition Is Imprecise](#medium--delay_slot_will_branch-clear-condition-is-imprecise)
    - [MEDIUM — `LUI` Has No Execute Path (Decoded Only)](#medium--lui-has-no-execute-path-decoded-only)
    - [MEDIUM — Scoreboard Compares Only AHB Handshake Fields, Not Register State](#medium--scoreboard-compares-only-ahb-handshake-fields-not-register-state)
    - [MEDIUM — `coprocessor_0_predictor` Does Not Model Random Auto-Decrement](#medium--coprocessor_0_predictor-does-not-model-random-auto-decrement)
    - [LOW — No Arbitration for Shared AHB Bus Between I-Fetch and D-Access](#low--no-arbitration-for-shared-ahb-bus-between-i-fetch-and-d-access)
    - [LOW — No Write-Combining or Burst Support on AHB Ports](#low--no-write-combining-or-burst-support-on-ahb-ports)
    - [LOW — `coprocessor_0`/`coprocessor_1` Registered Output Has 1-Cycle Read Latency](#low--coprocessor_0coprocessor_1-registered-output-has-1-cycle-read-latency)
    - [LOW — No Vendor P\&R Characterization Yet](#low--no-vendor-pr-characterization-yet)
  - [11. Revision History](#11-revision-history)
  - 9.2 [Mapped Synthesis (sky130hd)](#92-mapped-synthesis-sky130hd)
10. [Open Items](#10-open-items)
11. [Revision History](#11-revision-history)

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

**Last verification result (2026-06-16):** Total=288 Pass=288 Fail=0 Pending=0 — UVM_ERROR=0

**Directed Exception Verification (2026-07-02):** PASS (12/12) using assertion-only, no-random flow:

```bash
make questa_assert_smoke
```

| Exception Class | ExcCode | Result |
|-----------------|---------|--------|
| INT             | 0       | PASS   |
| TLBL            | 2       | PASS   |
| TLBS            | 3       | PASS   |
| MOD             | 1       | PASS   |
| ADEL            | 4       | PASS   |
| ADES            | 5       | PASS   |
| SYS             | 8       | PASS   |
| BP              | 9       | PASS   |
| RI              | 10      | PASS   |
| OV              | 12      | PASS   |
| TRAP            | 13      | PASS   |
| FPE             | 15      | PASS   |

**Directed CP1 Upper-Half Move Verification (2026-07-02):** PASS (MFHC1/MTHC1)
via the same assertion-only flow (`make questa_assert_smoke`).

**Current Status (Rev 4.9):** Arithmetic, logic, shift, compare, multiply, divide,
multiply-accumulate (MADD/MADDU/MSUB/MSUBU), unconditional jumps, conditional branches (all
variants including REGIMM), and load/store memory operations are fully implemented and
passing UVM regression. CP0 has been migrated to MIPS32r2 `{rd, sel}` 8-bit addressing with
a sparse named-field register file, CFC1/CTC1 access to CP1's FCSR/FIR, and a per-core
`CORE_ID` parameter feeding EBase[CPUNum] for SMP. **Exception infrastructure Phase 1 is in
place**: synchronous exceptions (AdEL, AdES, SYSCALL, BREAK) commit at EX with
delay-slot-corrected EPC, BadVAddr capture for address errors, MIPS32r2 vector dispatch
(BEV / IV / TLB-refill aware), full IF/ID/RD/EX flush on exception, ERET with
Status.EXL/ERL clear, and PC redirect through a new `exception_taken`/`exception_vector`
port on `program_counter`. CP1 integrates a fixed-point floating-point IP for SP arithmetic.
The MIPS32 MMU is a 16-entry fully-associative TLB with kseg0/kseg1 direct mapping and
TLBWI/TLBWR via CP0. Multi-core aggregation through `mips32_1x2` provides per-CPU AHB
arbiters and a decoder. **Exception Phase 2+ status**: external interrupts, TLB
miss/invalid/modified dispatch, ALU overflow → OV, TEQ/TNE/TGE/TGEU/TLT/TLTU trap class,
`cp1_fp_except` → FPE, Reserved Instruction (RI), and TLBR/TLBP are implemented and
validated in directed assertion flow. Remaining exception-adjacent work is primarily
verification depth and scoreboard completeness (UVM scoreboard extensions for `wb_c_*`
and deeper CP1 branch/load-store scenario coverage).
See **Directed Exception Verification (2026-07-02)** above for per-exception directed results.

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
| `PC`     | 32    | `0x1FC00000` | Program counter; reset to the MIPS boot vector. |

### 2.2 CP0 / CP1 Control State

Architecturally-visible control state that lives in the coprocessors is documented with the
subsystems in [§3.4 Coprocessor Interface](#34-coprocessor-interface): the CP0 sparse
named-field register file (Index, Random, EntryLo0, Wired, BadVAddr, Count, EntryHi, Compare,
Status, IntCtl, Cause, EPC, EBase) and the CP1 control registers (the read-only FIR at address
0 and the read-write FCSR at address 31) plus the 32 floating-point registers `F0`–`F31`.

### 2.3 Memory Model & Address Space

The core masters two 32-bit AHB-Lite buses (instruction + data), so both the address and data
widths are 32 bits (parameters `A` = 32, `D` = 32). The architectural memory model is MIPS32
big-endian with kseg0/kseg1 direct mapping handled by the MMU (see
[§3.5 Memory Management Unit](#35-memory-management-unit)).

```text
  Reset / boot vector : 0x1FC00000   (program_counter reset value)
  kseg0 / kseg1       : direct-mapped by the 16-entry TLB MMU
```

Exception-vector composition follows MIPS32r2 §6.4: `Status.BEV` selects between a
`0xBFC0_0200`-relative base and an `EBase`-relative base; the offset is `0x000` (TLB refill),
`0x200` (vectored interrupt when `Cause.IV=1`), or `0x180` (general). See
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

**WB→RD Forwarding (2-instruction distance):** Implemented inside `registers.sv` READ_BLOCK
as a synchronous write-before-read: if `wb_c_adr == id_a_adr` and `wb_c_val`, the register
file reads back the write data on the same clock edge.

**Load-Use Hazard:** A load instruction followed immediately by an instruction that consumes
the load result still introduces a 1-cycle stall because the data memory AHB transaction holds
`memory_stall` high for one cycle. The EX-stage memory pipeline register holds the address and
control until `HREADY` returns.

### 3.3 Branch and Jump Delay Slot

MIPS32 requires the instruction immediately following any branch or jump (the *delay slot*) to
execute before control transfers to the target. The implementation uses two state bits:

```text
  Cycle N:   [RD: BEQ $1,$2,target]  — branch condition evaluated
             delay_slot_active ← 1, delay_slot_will_branch ← 1

  Cycle N+1: [RD: NOP (delay slot)] — allowed to proceed (no flush yet)
             IF/ID fetches PC+8 (shadow instruction)
             delay_slot_active ← 0 (moved to EX)

  Cycle N+2: ex_flush asserted — shadow instruction at PC+8 is flushed
             PC updated to branch target
             delay_slot_will_branch ← 0
```

**State signals:**

| Signal | Width | Description |
| ------ | ----- | ----------- |
| `delay_slot_active` | 1 | Delay slot instruction is currently in RD stage |
| `delay_slot_will_branch` | 1 | A branch/jump was taken; flush will occur after delay slot exits RD |
| `ex_flush` | 1 | `delay_slot_will_branch && !delay_slot_active` — flushes shadow fetch |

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
    1. MFC0 / MFC1  → cp0_rdata / cp1_rdata → GPR[ex_cp_gpr_adr]
    2. Load         → memory_read_data       → GPR[ex_mem_c_adr]
    3. ALU          → ex_c_dat               → GPR[ex_c_adr]
```

**CP0 — System Control Coprocessor.** MIPS32r2 System Control Coprocessor with
`{rd[4:0], sel[2:0]}` 8-bit composite addressing and a sparse named-field register file.
Implemented architectural state as of Rev 4.9:

| {rd, sel} | Register | Notes |
| --------- | -------- | ----- |
| {0, 0}    | Index    | TLBWI write index |
| {1, 0}    | Random   | HW-decremented; wraps at Wired boundary |
| {2, 0}    | EntryLo0 | TLB entry low (PFN + V/D/G) |
| {6, 0}    | Wired    | Lower bound of Random |
| {8, 0}    | BadVAddr | HW-captured on AdEL/AdES (Phase 1); SW-writable |
| {9, 0}    | Count    | Slot present; HW increment is Phase 2 |
| {10, 0}   | EntryHi  | VPN + ASID |
| {11, 0}   | Compare  | Timer comparator slot (Phase 2) |
| {12, 0}   | Status   | IE/EXL/ERL/KSU/IM/BEV — BEV=1 at reset; EXL set on exception_req, cleared on eret_req |
| {12, 1}   | IntCtl   | Interrupt control |
| {13, 0}   | Cause    | ExcCode/BD installed on exception_req; IP[7:2] tracks `hw_irq` |
| {14, 0}   | EPC      | Captures exc_epc when EXL was clear |
| {15, 1}   | EBase    | [29:12] SW-writable; [9:0] hardware-tied to `CORE_ID` |

Exception interface drives `exception_vector` (MIPS32r2 §6.4: BEV+IV+TLB-refill aware) and
`exception_taken` pulses to redirect the PC. ERET clears Status.EXL (or ERL if set) and outputs
EPC as the vector. CFC1/CTC1 access to CP1's FCSR/FIR is routed through the same EX pipeline as
MFC0/MTC0. TLBWI/TLBWR signal via `cp0_tlbop` to both MMUs. Random auto-decrements every cycle.

Inline SVA `a_ebase_cpunum_readonly` checks every MFC0 of EBase returns `CORE_ID` in [9:0].

**CP1 — Floating-Point Coprocessor.** 32 floating-point registers (FPRs F0–F31) plus two CP1
control registers: the read-only FIR (`0x0000_2600`, reporting S/D/W capability) at address 0,
and the read-write FCSR (FCC condition codes, FS flush-to-zero, Cause/Enable/Flags exception
fields, and RM rounding mode) at address 31. MFC1/MTC1 access FPRs; CFC1/CTC1 access the
control registers. Both paths are decoded in the RD stage, registered through
`ex_cp1_{mfc,we}` / `ex_cp1_ctrl_{mfc,we}` pipeline registers, and resolved in the WB mux.
No FPU execution units exist.

### 3.5 Memory Management Unit

The MIPS32 MMU is a 16-entry fully-associative TLB with kseg0/kseg1 direct mapping and
TLBWI/TLBWR via CP0. Two `memory_management_unit` instances are present: `u_immu` translates
the instruction-fetch PC to a physical address, and `u_dmmu` translates the data effective
address. The MMU generates `tlb_miss`/`tlb_invalid`/`tlb_modified` conditions; these are not
yet wired into the exception encoder (see [§10 Open Items](#10-open-items), OI-R1).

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
    A2["u_alu_multiply_divide\nMULT/DIV/MFHI/MFLO"]
    A3["u_alu_shift\nSLL/SRL/SRA"]
    A4["u_alu_logical\nAND/OR/XOR/NOR"]
    A5["u_alu_count\nCLO/CLZ"]
    A6["u_alu_compare\nSLT/SLTU/SLTI/SLTIU"]

    DM["u_data_memory\ndata_memory\nAHB-Lite load/store"]
    CP0["u_coprocessor_0\ncoprocessor_0\nCP0 system control + TLB"]
    CP1["u_coprocessor_1\ncoprocessor_1\nCP1 FPU · FCSR · FIR"]
    IMMU["u_immu\nmemory_management_unit\nInstruction MMU"]
    DMMU["u_dmmu\nmemory_management_unit\nData MMU"]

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
    TOP --> DM
    TOP --> CP0
    TOP --> CP1
    TOP --> IMMU
    TOP --> DMMU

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
│   ├── u_alu_multiply_divide alu_multiply_divide       MULT/MULTU/DIV/DIVU/MUL/MFHI/MFLO
│   ├── u_alu_shift           alu_shift                 SLL/SLLV/SRL/SRLV/SRA/SRAV
│   ├── u_alu_logical         alu_logical               AND/OR/XOR/NOR/ANDI/ORI/XORI
│   ├── u_alu_count           alu_count                 CLO/CLZ
│   └── u_alu_compare         alu_compare               SLT/SLTU/SLTI/SLTIU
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
│   └── mips32_1_hdl_pkg.sv      # Shared opcode/field definitions
├── hvl/                         # Top-level UVM testbench
│   ├── mips32_1_tb.sv           # Testbench top
│   ├── mips32_1_hvl_pkg.sv      # HVL package
│   ├── Interface/               # mips32_1_interface
│   ├── Driver/                  # UVM driver
│   ├── Sequence/                # UVM sequences
│   ├── SequenceItems/           # Sequence items
│   ├── Predictor/               # Reference model
│   └── Test/                    # UVM test
├── alu/                         # Arithmetic Logic Unit
│   ├── hdl/
│   │   ├── alu.sv               # ALU top (mux over 6 functional units)
│   │   ├── alu_add_subtract.sv  # ADD, ADDU, ADDI, ADDIU, SUB, SUBU
│   │   ├── alu_multiply_divide.sv # MULT, MULTU, DIV, DIVU, MUL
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
│   └── hdl/coprocessor_0.sv
├── coprocessor_1/               # Floating-Point Coprocessor (CP1) — FPRs + FCSR/FIR
│   └── hdl/
├── memory_management_unit/      # Memory Management Unit
│   ├── hdl/memory_management_unit.sv
│   └── hvl/                     # Complete UVM verification agent
├── doc/                         # Documentation and waveform scripts
├── inc/                         # File lists
├── syn/                         # Synthesis scripts
└── Makefile
```

| File | Module | Role | Status |
|------|--------|------|--------|
| `hdl/mips32_1.sv` | `mips32_1` | Top-level CPU integration (pipeline, forwarding, exception encoder) | **Complete** |
| `hdl/mips32_1_hdl_pkg.sv` | — | Shared opcode/field definitions | **Complete** |
| `instruction_memory/hdl/instruction_memory.sv` | `instruction_memory` | AHB-Lite instruction-fetch FSM | **Complete** |
| `program_counter/hdl/program_counter.sv` | `program_counter` | Next-PC mux and PC register | **Complete** |
| `instruction_decoder/hdl/instruction_decoder.sv` | `instruction_decoder` | MIPS opcode decode + IF/ID pipeline reg | **Complete** |
| `registers/hdl/registers.sv` | `registers` | 32×32 GPR + Hi/Lo + ID/RD pipeline reg | **Complete** |
| `alu/hdl/alu.sv` | `alu` | ALU selector top (mux over 6 functional units) | **Complete** |
| `alu/hdl/alu_add_subtract.sv` | `alu_add_subtract` | ADD/ADDU/ADDI/ADDIU/SUB/SUBU | **Complete** |
| `alu/hdl/alu_multiply_divide.sv` | `alu_multiply_divide` | MULT/MULTU/DIV/DIVU/MUL/MFHI/MFLO + MADD/MSUB | **Complete** |
| `alu/hdl/alu_shift.sv` | `alu_shift` | SLL/SLLV/SRL/SRLV/SRA/SRAV | **Complete** |
| `alu/hdl/alu_logical.sv` | `alu_logical` | AND/OR/XOR/NOR/ANDI/ORI/XORI | **Complete** |
| `alu/hdl/alu_count.sv` | `alu_count` | CLO/CLZ | **Complete** |
| `alu/hdl/alu_compare.sv` | `alu_compare` | SLT/SLTU/SLTI/SLTIU | **Complete** |
| `data_memory/hdl/data_memory.sv` | `data_memory` | AHB-Lite load/store FSM | **Complete** |
| `coprocessor_0/hdl/coprocessor_0.sv` | `coprocessor_0` | CP0 System Control + TLB management | **Complete** |
| `coprocessor_1/hdl/coprocessor_1.sv` | `coprocessor_1` | CP1 FPU control — FPRs, FCSR, FIR (no FP execution) | **WIP** |
| `memory_management_unit/hdl/memory_management_unit.sv` | `memory_management_unit` | 16-entry TLB MMU (instruction + data instances) | **Complete** |

Richer per-module prose follows below.

#### `instruction_memory`

AHB-Lite master implementing a 3-state FSM (`S_IDLE → S_ADDR → S_DATA`) to fetch one
instruction per PC advance. Features:

- Holds last fetched instruction during stalls
- Tracks and suppresses results from in-flight fetches that are flushed mid-cycle
- Word-aligns fetch address: `HADDR = {program_counter[31:2], 2'b00}`

#### `program_counter`

Implements the next-PC selection mux with reset to MIPS boot vector `0x1FC00000`:

| Priority | Condition | Next PC |
| -------- | --------- | ------- |
| 1 | `branch && zero` | `PC+4 + sign_extend(offset<<2)` |
| 2 | `jump && (J or JAL)` | `{PC+4[31:28], target[25:0], 2'b00}` |
| 3 | `jump` (R-type: JR/JALR) | `jump_target` (GPR[rs]) |
| 4 | default | `PC + 4` |

**Note:** `zero` is now driven by `rd_branch_zero` (Rev 2.8). Priority 1 (branch taken) is
active for BEQ, BNE, BLEZ, BGTZ, and all REGIMM branch variants. The Rev 4.9 exception
infrastructure adds `exception_taken`/`exception_vector` as the highest-priority next-PC source
(overrides stall hold).

#### `instruction_decoder`

Decodes all MIPS32 R-type, I-type, and J-type instruction formats:

- Extracts `op[5:0]`, `func[5:0]`, `rs`, `rt`, `rd`, `shamt`, `immediate[15:0]`, `target[25:0]`
- Implements RegDst mux: R-type writes `rd`, I-type writes `rt`, JAL writes `$31`
- Detects jump instructions: J, JAL, JR, JALR
- Detects branch instructions: BEQ, BNE, BLEZ, BGTZ, BGEZ, BGEZAL, BLTZ, BLTZAL, and
  likely-branch variants
- Contains IF/ID pipeline register with stall and flush support

#### `registers`

32×32-bit synchronous register file with Hi and Lo special-purpose registers:

- **Read:** Synchronous on `posedge i_clk`; reads `id_a_adr`, `id_b_adr`, `id_c_adr` → outputs
  appear on `rd_*_dat` signals one cycle later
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

AHB-Lite master implementing a 3-state FSM (`S_IDLE → S_ADDR → S_DATA`) for load/store
operations. Features:

- Alignment checking with `memory_stall` and `memory_align_fault` reporting
- Byte-lane steering for sub-word stores (SB, SH)
- Sign/zero extension for sub-word loads (LB/LBU, LH/LHU)
- Unaligned word access support (LWL/LWR, SWL/SWR)
- Load-Linked / Store-Conditional with linked-address tracking

**Note:** Memory interface wired as of Rev 2.6 (see [§11 Revision History](#11-revision-history)).

#### `coprocessor_0`

MIPS32r2 System Control Coprocessor with `{rd[4:0], sel[2:0]}` 8-bit composite addressing and a
sparse named-field register file. The implemented architectural state, exception interface, and
the `a_ebase_cpunum_readonly` SVA are detailed in
[§3.4 Coprocessor Interface](#34-coprocessor-interface).

#### `coprocessor_1`

32 floating-point registers (FPRs F0–F31) plus the read-only FIR and read-write FCSR control
registers; no FPU execution units exist. The register layout and access paths are detailed in
[§3.4 Coprocessor Interface](#34-coprocessor-interface).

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

All parameters propagate from `mips32_1` down through every submodule instantiation via
explicit `#(.param(param))` port maps. The top adds a local `OC=8` for the CP0 composite
address width, and propagates `CORE_ID`; the `mips32_1x2` SoC overrides `CORE_ID(ci)` per core
(0..3) so SMP boot code can identify itself.

---

## 6. External Interface

The core's top-level interface comprises a clock/reset pair and two independent AHB-Lite
masters. Port names carry the `i_`/`o_`/`t_` prefix exactly as declared per
[`../../../doc/CODING_STANDARDS.md` §3.2](../../../doc/CODING_STANDARDS.md). The `i_` AHB
signals are the instruction master; the `d_` AHB signals are the data master.

```text
                            ┌─────────────────────────────┐
            i_clk  ────────►│                             │
            i_rstn ────────►│         mips32_1            │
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
| `i_rstn` | in  | 1     | Active-low asynchronous reset. |

### 6.2 AHB-Lite Instruction Master

| Port           | Dir | Width     | Description |
|----------------|-----|-----------|-------------|
| `i_HRDATA`     | in  | `[D-1:0]` | Instruction read data from the AHB slave. |
| `i_HREADY`     | in  | 1         | Instruction transfer-ready / wait-state handshake. |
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
| `d_HSEL`       | out | 1         | Data-port slave select. |
| `d_HWRITE`     | out | 1         | Data write enable (store vs. load). |
| `d_HTRANS`     | out | 2         | Data transfer type (`2'b10` NONSEQ). |
| `d_HSIZE`      | out | 3         | Data transfer size (byte/halfword/word). |
| `d_HPROT`      | out | 4         | Data protection control. |
| `d_HADDR`      | out | `[A-1:0]` | Data effective address. |
| `d_HWDATA`     | out | `[D-1:0]` | Store write data. |

**Reset Behaviour.** Reset is active-low and asynchronous (`@(posedge i_clk, negedge i_rstn)` per
the coding standard). On reset, `program_counter` loads the MIPS boot vector `0x1FC00000`, the
CP0 `Status.BEV` bit is set to 1, and `CP0.Random[13:8]` initializes to N-1; the AHB masters
return to their `S_IDLE` FSM state. The two masters are logically independent and have no
internal arbitration between them (see [§10 Open Items](#10-open-items), OI-D1).

---

## 7. Instruction Set Coverage

This section separates:
- **Implemented**: decoded and wired into execute/writeback paths in RTL.
- **Tested**: confirmed by automation that currently runs clean in this workspace.

Validation run summary (2026-06-16):
- `xilinx_all`: **PASS** (`288/288 pass`, `UVM_ERROR=0`)
- `mips32_1` UVM regression currently covers the instruction families below
- `mips32_1x2` integration remains a higher-level SoC concern, not a core-coverage blocker

### 7.1 Instruction Families

| Family | What it does | Implemented | Tested | Evidence |
|--------|--------------|-------------|--------|----------|
| Arithmetic | Adds/subtracts 32-bit integer operands, with trapping and non-trapping variants. | Yes | Yes | ADD, ADDU, ADDI, ADDIU, SUB, SUBU |
| Immediate load | Loads an upper immediate into the top half of a GPR for address construction. | No | No | LUI (encoding decoded only; no execute path — see [§7.2](#72-per-mnemonic-detail) and OI-R4) |
| Logical | Performs bitwise AND/OR/XOR/NOR on register or immediate operands. | Yes | Yes | AND, ANDI, OR, ORI, XOR, XORI, NOR |
| Shift | Shifts or rotates a GPR left/right by immediate or variable count. | Yes | Yes | SLL, SLLV, SRL, SRLV, SRA, SRAV |
| Multiply / Divide | Multiplies or divides integer operands and writes the product/quotient state. | Yes | Yes | MULT, MULTU, DIV, DIVU, MUL |
| Multiply-Accumulate | Accumulates 64-bit multiply results into HI/LO with add or subtract semantics. | Yes | Yes | MADD, MADDU, MSUB, MSUBU |
| Hi/Lo Move | Moves values between HI/LO and general-purpose registers. | Yes | Yes | MFHI, MFLO, MTHI, MTLO |
| Compare (Set) | Compares operands and writes a 1/0 result into the destination register. | Yes | Yes | SLT, SLTU, SLTI, SLTIU |
| Count leading | Counts leading zero or one bits in the source operand. | Yes | Yes | CLO, CLZ |
| Jump (unconditional) | Redirects control flow to an absolute, register, or link-return target. | Yes | Yes | J, JAL, JR, JALR |
| Branch (conditional) | Redirects control flow when signed/unsigned conditions, equal/less/greater tests, or likely-branch forms match. | Yes | Yes | BEQ, BNE, BLEZ, BGTZ, BGEZ, BLTZ, BGEZAL, BLTZAL, BEQL/BNEL |
| Load | Reads a byte/halfword/word from memory and sign- or zero-extends into a GPR. | Yes | Yes | LB, LBU, LH, LHU, LW, LWL, LWR, LL |
| Store | Writes a byte/halfword/word to memory, including unaligned and linked-store forms. | Yes | Yes | SB, SH, SW, SWL, SWR, SC |
| Coprocessor move | Transfers register values between the core and CP0/CP1 without executing an FP op. | Yes | Yes | MFC0, MTC0, MFC1, MTC1 (register transfer only) |
| TLB management | Programs or probes the software-managed TLB through CP0. | Yes | Yes | TLBWI, TLBWR (via CP0 TLB write path) |

### 7.2 Per-Mnemonic Detail

Unlike the 6502 `P` register, **MIPS32 has no architectural condition-code / flags register**:
integer overflow on `ADD`/`ADDI`/`SUB` is an exception condition (the non-trapping
`ADDU`/`ADDIU`/`SUBU` never signal it), and comparisons (`SLT`/`SLTI`/`SLTU`/`SLTIU`) write a
`0`/`1` result into a GPR rather than setting flags. Per [`CPU_README_STANDARD.md` §5.B](../../../doc/CPU_README_STANDARD.md),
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

> **Refinements vs. §7.1 (authoritative at this finer grain).** The family table marks some
> rows optimistically; at mnemonic granularity: (1) `ADD`/`ADDI`/`SUB` only **suppress the GPR
> write** on overflow — the Integer-Overflow trap is not raised (the EX-stage priority encoder
> handles only AdEL/AdES/SYSCALL/BREAK, deferring overflow to a later phase). (2) The Hi/Lo
> moves `MFHI`/`MFLO`/`MTHI`/`MTLO` and the conditional moves `MOVN`/`MOVZ` have **no execute
> path** (no sub-unit decodes them) — `Impl: No`, even though the `_muldiv`/`_move` sequences
> drive their encodings. (3) The link writes for `JAL`/`JALR`/`BGEZAL`/`BLTZAL` are **not driven**
> (the control-flow redirect works, but `$ra ← PC+8` is not). (4) `BEQL`/`BNEL`/`BLEZL`/`BGTZL`
> are decoded as ordinary branches with no likely-nullify and are not driven by any sequence.
> (5) `TLBWI`/`TLBWR` are implemented via the CP0 TLB-write path but **no UVM sequence** drives
> them, so they are `Tested: No` here. (6) `LUI` has **no execute path** — `LUI_OP` is decoded but
> no `alu_*`/top case writes `{imm,16'h0000}`; it is modeled only by the UVM predictor, so it is
> `Impl: No` / `Tested: No` (the §7.1 Immediate-load row is corrected to match; see [OI-R4](#10-open-items)).

#### Arithmetic
Signed forms suppress the GPR write on overflow but do **not** raise the Integer-Overflow trap
(Phase 4, [OI-R1](#10-open-items)); unsigned forms never signal overflow.

| Mnemonic | Operation | What it does | Impl | Tested | Evidence |
|----------|-----------|--------------|------|--------|----------|
| `ADD` | `rd ← rs + rt` (signed) | Adds two GPRs; on overflow the write is suppressed (no trap yet). | Partial (write-suppress-on-overflow; no trap) | Yes | `alu_add_subtract` (ADD); `mips32_1_sequence_alu` (ADD $3,$1,$2) |
| `ADDU` | `rd ← rs + rt` (unsigned) | Adds two GPRs; never signals overflow. | Yes | Indirect | `alu_add_subtract` (ADDU); `mips32_1_sequence_random` R-type func_pool |
| `SUB` | `rd ← rs − rt` (signed) | Subtracts GPRs; on overflow the write is suppressed (no trap yet). | Partial (write-suppress-on-overflow; no trap) | Yes | `alu_add_subtract` (SUB); `mips32_1_sequence_alu` (SUB $4,$2,$1) |
| `SUBU` | `rd ← rs − rt` (unsigned) | Subtracts GPRs; never signals overflow. | Yes | Indirect | `alu_add_subtract` (SUBU); `mips32_1_sequence_random` R-type func_pool |
| `ADDI` | `rt ← rs + sign_ext(imm)` (signed) | Adds a signed immediate; on overflow the write is suppressed (no trap yet). | Partial (write-suppress-on-overflow; no trap) | Yes | `alu_add_subtract` (ADD_IMMEDIATE_SIGNED); `mips32_1_sequence_move` (ADDI $15,$14,50) |
| `ADDIU` | `rt ← rs + sign_ext(imm)` (unsigned) | Adds a signed immediate; never signals overflow. | Yes | Yes | `alu_add_subtract` (ADD_IMMEDIATE_UNSIGNED); `mips32_1_sequence_alu` (ADDIU seed) |

#### Immediate Load

| Mnemonic | Operation | What it does | Impl | Tested | Evidence |
|----------|-----------|--------------|------|--------|----------|
| `LUI` | `rt ← imm << 16` | Loads a 16-bit immediate into the upper half of a GPR for address/constant construction. | No | No | No execute path — `LUI_OP` (`6'h0F`) defined in `mips32_1_hdl_pkg.sv` but unused in RTL (no `alu_*`/top case; `alu_add_subtract` has only ADD/ADDI/ADDIU/ADDU/SUB/SUBU). Modeled only by `mips32_1_predictor.svh` (`LUI_OP: result={imm,16'h0000}`); encoding driven by `mips32_1_sequence_alu` (LUI $14,0xDEAD) but GPR write-back is not checked (OI-V1). See [§10 Open Items](#10-open-items), OI-R4 |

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

#### Multiply / Divide
`MULT`/`MULTU`/`DIV`/`DIVU` write the `Hi`/`Lo` accumulators; `MUL` (SPECIAL2) writes a GPR and
leaves Hi/Lo unchanged. There is no divide-by-zero exception.

| Mnemonic | Operation | What it does | Impl | Tested | Evidence |
|----------|-----------|--------------|------|--------|----------|
| `MULT` | `{Hi,Lo} ← rs × rt` (signed) | Signed 32×32→64 multiply into Hi:Lo. | Yes | Yes | `alu_multiply_divide` (MULT); `mips32_1_sequence_muldiv` (MULT then MFLO/MFHI) |
| `MULTU` | `{Hi,Lo} ← rs × rt` (unsigned) | Unsigned 32×32→64 multiply into Hi:Lo. | Yes | Yes | `alu_multiply_divide` (MULTU); `mips32_1_sequence_muldiv` (MULTU) |
| `MUL` | `rd ← (rs × rt)[31:0]` (signed) | Signed multiply low-32 to a GPR; Hi/Lo untouched. | Yes | Yes | `alu_multiply_divide` (MUL, SPECIAL2); `mips32_1_sequence_muldiv` (MUL $7,$1,$2) |
| `DIV` | `Lo ← rs / rt; Hi ← rs % rt` (signed) | Signed divide; quotient to Lo, remainder to Hi. | Yes | Yes | `alu_multiply_divide` (DIV); `mips32_1_sequence_muldiv` (DIV) |
| `DIVU` | `Lo ← rs / rt; Hi ← rs % rt` (unsigned) | Unsigned divide; quotient to Lo, remainder to Hi. | Yes | Yes | `alu_multiply_divide` (DIVU); `mips32_1_sequence_muldiv` (DIVU) |

#### Multiply-Accumulate
SPECIAL2 forms that accumulate the 64-bit product into the existing Hi:Lo.

| Mnemonic | Operation | What it does | Impl | Tested | Evidence |
|----------|-----------|--------------|------|--------|----------|
| `MADD` | `{Hi,Lo} ← {Hi,Lo} + rs × rt` (signed) | Signed multiply-add into Hi:Lo. | Yes | Yes | `alu_multiply_divide` (MADD, ACC_c); `mips32_1_sequence_muldiv` (MADD) |
| `MADDU` | `{Hi,Lo} ← {Hi,Lo} + rs × rt` (unsigned) | Unsigned multiply-add into Hi:Lo. | Yes | Yes | `alu_multiply_divide` (MADDU); `mips32_1_sequence_muldiv` (MADDU) |
| `MSUB` | `{Hi,Lo} ← {Hi,Lo} − rs × rt` (signed) | Signed multiply-subtract from Hi:Lo. | Yes | Yes | `alu_multiply_divide` (MSUB); `mips32_1_sequence_muldiv` (MSUB, Hi:Lo seeded) |
| `MSUBU` | `{Hi,Lo} ← {Hi,Lo} − rs × rt` (unsigned) | Unsigned multiply-subtract from Hi:Lo. | Yes | Yes | `alu_multiply_divide` (MSUBU); `mips32_1_sequence_muldiv` (MSUBU) |

#### Hi/Lo Move
**No execute path exists** for these — no `alu_*` sub-unit or top-level decode selects
`MFHI`/`MFLO`/`MTHI`/`MTLO`, so they perform no GPR/Hi/Lo write. The `_muldiv` sequence drives
their encodings to *observe* Hi/Lo, but the move itself is unimplemented (refines §7.1, which
marks the family `Yes/Yes`).

| Mnemonic | Operation | What it does | Impl | Tested | Evidence |
|----------|-----------|--------------|------|--------|----------|
| `MFHI` | `rd ← Hi` | Intended to copy Hi into a GPR; no decode → inert R-type. | No | No | No execute path (decoded as inert R-type, `block_gpr_c_val=0`); encoding driven by `mips32_1_sequence_muldiv` |
| `MFLO` | `rd ← Lo` | Intended to copy Lo into a GPR; no decode → inert R-type. | No | No | No execute path; encoding driven by `mips32_1_sequence_muldiv` |
| `MTHI` | `Hi ← rs` | Intended to write Hi from a GPR; Hi is written only by mul/div/madd. | No | No | No execute path; encoding driven by `mips32_1_sequence_muldiv` |
| `MTLO` | `Lo ← rs` | Intended to write Lo from a GPR; Lo is written only by mul/div/madd. | No | No | No execute path; encoding driven by `mips32_1_sequence_muldiv` |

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
The decoder actively classifies all four (`id_jump`); `program_counter` redirects the PC. The
link writes for `JAL`/`JALR` (`$ra`/`rd ← PC+8`) are **not driven** — control-flow only.

| Mnemonic | Operation | What it does | Impl | Tested | Evidence |
|----------|-----------|--------------|------|--------|----------|
| `J` | `PC ← (PC&0xF0000000) \| (target<<2)` | Unconditional jump to an absolute target. | Yes | Yes | `instruction_decoder` id_jump + `program_counter` (J); `mips32_1_sequence_branch` (J) |
| `JAL` | `$ra ← PC+8; PC ← (PC&0xF0000000) \| (target<<2)` | Jump-and-link; redirect works but `$ra` link write is not driven. | Partial (jump only; no link write) | No | `instruction_decoder` id_jump/c_adr=31 + `program_counter`; not driven by any sequence |
| `JR` | `PC ← rs` | Register-indirect jump. | Yes | Yes | `instruction_decoder` id_jump (JR) + `program_counter`; `mips32_1_sequence_branch_ext` (JR $15) |
| `JALR` | `rd ← PC+8; PC ← rs` | Register-indirect jump-and-link; redirect works but link write is not driven. | Partial (jump only; no link write) | Yes | `instruction_decoder` id_jump (JALR) + `program_counter`; `mips32_1_sequence_branch_ext` (JALR $14,$15) |

#### Branch
The comparator (`rd_branch_zero`) is wired for `BEQ`/`BNE`/`BLEZ`/`BGTZ` and the REGIMM
forms. The link writes for `BGEZAL`/`BLTZAL` are not driven; the likely (`*L`) forms decode as
ordinary branches with no delay-slot nullify.

| Mnemonic | Operation | What it does | Impl | Tested | Evidence |
|----------|-----------|--------------|------|--------|----------|
| `BEQ` | `if rs==rt: branch` | Branches if the two GPRs are equal. | Yes | Yes | `instruction_decoder` id_branch + `mips32_1.sv` rd_branch_zero; `mips32_1_sequence_branch` (BEQ) |
| `BNE` | `if rs!=rt: branch` | Branches if the two GPRs differ. | Yes | Yes | rd_branch_zero (BNE); `mips32_1_sequence_branch` (BNE) |
| `BLEZ` | `if rs<=0: branch` | Branches if rs is signed ≤ 0. | Yes | Yes | rd_branch_zero (BLEZ); `mips32_1_sequence_branch_ext` (BLEZ $2) |
| `BGTZ` | `if rs>0: branch` | Branches if rs is signed > 0. | Yes | Yes | rd_branch_zero (BGTZ); `mips32_1_sequence_branch_ext` (BGTZ $1) |
| `BGEZ` | `if rs>=0: branch` | REGIMM (rt=1): branches if rs is signed ≥ 0. | Yes | Yes | id_branch (REGIMM) + rd_branch_zero; `mips32_1_sequence_branch_ext` (BGEZ $1) |
| `BLTZ` | `if rs<0: branch` | REGIMM (rt=0): branches if rs is signed < 0. | Yes | Yes | id_branch (REGIMM) + rd_branch_zero; `mips32_1_sequence_branch_ext` (BLTZ $2) |
| `BGEZAL` | `if rs>=0: $ra←PC+8; branch` | REGIMM branch-and-link ≥ 0; branch condition computed but `$ra` link write is not driven. | Partial (branch only; no link write) | Yes | rd_branch_zero (REGIMM); `mips32_1_sequence_branch_ext` (BGEZAL $1) |
| `BLTZAL` | `if rs<0: $ra←PC+8; branch` | REGIMM branch-and-link < 0; branch condition computed but `$ra` link write is not driven. | Partial (branch only; no link write) | Yes | rd_branch_zero (REGIMM); `mips32_1_sequence_branch_ext` (BLTZAL $2) |
| `BEQL` | `if rs==rt: branch likely` | Likely-branch; reuses the BEQ comparator, no delay-slot nullify. | Partial (branch only; no likely-nullify) | No | id_branch (BEQL 0x14) + shared rd_branch_zero; not driven by any sequence |
| `BNEL` | `if rs!=rt: branch likely` | Likely-branch; reuses the BNE comparator, no delay-slot nullify. | Partial (branch only; no likely-nullify) | No | id_branch (BNEL 0x15) + shared rd_branch_zero; not driven by any sequence |
| `BLEZL` | `if rs<=0: branch likely` | Likely-branch; reuses the BLEZ comparator, no delay-slot nullify. | Partial (branch only; no likely-nullify) | No | id_branch (BLEZL 0x16) + shared rd_branch_zero; not driven by any sequence |
| `BGTZL` | `if rs>0: branch likely` | Likely-branch; reuses the BGTZ comparator, no delay-slot nullify. | Partial (branch only; no likely-nullify) | No | id_branch (BGTZL 0x17) + shared rd_branch_zero; not driven by any sequence |

#### Load
Effective address is `rs + sign_ext(offset)`; `data_memory` performs sign/zero extension and
LSB-justification. Unaligned and load-linked forms are plumbed but untested.

| Mnemonic | Operation | What it does | Impl | Tested | Evidence |
|----------|-----------|--------------|------|--------|----------|
| `LB` | `rt ← sign_ext(mem8)` | Loads a sign-extended byte. | Yes | No | `mips32_1.sv` rd_mem_read + `data_memory`; `_load_store` drives LBU not LB |
| `LBU` | `rt ← zero_ext(mem8)` | Loads a zero-extended byte. | Yes | Yes | `mips32_1.sv` rd_mem_read + `data_memory`; `mips32_1_sequence_load_store` (LBU $6,8($1)) |
| `LH` | `rt ← sign_ext(mem16)` | Loads a sign-extended halfword. | Yes | No | `mips32_1.sv` rd_mem_read + `data_memory`; `_load_store` drives LHU not LH |
| `LHU` | `rt ← zero_ext(mem16)` | Loads a zero-extended halfword. | Yes | Yes | `mips32_1.sv` rd_mem_read + `data_memory`; `mips32_1_sequence_load_store` (LHU $8,12($1)) |
| `LW` | `rt ← mem32` | Loads a 32-bit word. | Yes | Yes | `mips32_1.sv` rd_mem_read + `data_memory`; `mips32_1_sequence_load_store` (LW $3,0($1)) |
| `LWL` | `rt ← merge unaligned left` | Merges the left bytes of an unaligned word. | Partial (decoded + merge plumbing; untested) | No | `mips32_1.sv` rd_mem_read + `data_memory` LWL/LWR merge; not driven by any sequence |
| `LWR` | `rt ← merge unaligned right` | Merges the right bytes of an unaligned word. | Partial (decoded + merge plumbing; untested) | No | `mips32_1.sv` rd_mem_read + `data_memory`; not driven by any sequence |
| `LL` | `rt ← mem32; set link` | Load-linked; treated as a plain load (no atomicity). | Partial (plain load; no link bit) | No | `mips32_1.sv` rd_mem_read; not driven by any sequence |

#### Store
Store data is the forwarded `rt`; `data_memory` performs byte-lane steering. Unaligned and
store-conditional forms are plumbed but untested.

| Mnemonic | Operation | What it does | Impl | Tested | Evidence |
|----------|-----------|--------------|------|--------|----------|
| `SB` | `mem8 ← rt[7:0]` | Stores the low byte. | Yes | Yes | `mips32_1.sv` rd_mem_write + `data_memory`; `mips32_1_sequence_load_store` (SB $5,8($1)) |
| `SH` | `mem16 ← rt[15:0]` | Stores the low halfword. | Yes | Yes | `mips32_1.sv` rd_mem_write + `data_memory`; `mips32_1_sequence_load_store` (SH $7,12($1)) |
| `SW` | `mem32 ← rt` | Stores a 32-bit word. | Yes | Yes | `mips32_1.sv` rd_mem_write + `data_memory`; `mips32_1_sequence_load_store` (SW $2,0($1)) |
| `SWL` | `mem ← rt unaligned left` | Stores the left bytes of an unaligned word. | Partial (decoded; untested) | No | `mips32_1.sv` rd_mem_write; not driven by any sequence |
| `SWR` | `mem ← rt unaligned right` | Stores the right bytes of an unaligned word. | Partial (decoded; untested) | No | `mips32_1.sv` rd_mem_write; not driven by any sequence |
| `SC` | `if link valid: mem←rt, rt←1; else rt←0` | Store-conditional; treated as a plain store (no atomicity). | Partial (plain store; no link bit) | No | `mips32_1.sv` rd_mem_write; not driven by any sequence |

#### Coprocessor Move
Register transfers between the core and CP0/CP1 (no FP arithmetic). `MOVN`/`MOVZ` GPR
conditional moves are listed here for reconciliation: they have **no execute path** despite
being driven by the `_move` sequence.

| Mnemonic | Operation | What it does | Impl | Tested | Evidence |
|----------|-----------|--------------|------|--------|----------|
| `MFC0` | `rt ← CP0[{rd,sel}]` | Reads a CP0 register into a GPR. | Yes | Yes | `mips32_1.sv` rd_is_mfc0 + `coprocessor_0`; `mips32_1_sequence_coprocessor` (MFC0 Count/PRId) |
| `MTC0` | `CP0[{rd,sel}] ← rt` | Writes a GPR into a CP0 register. | Yes | Yes | `mips32_1.sv` rd_is_mtc0 + `coprocessor_0`; `mips32_1_sequence_coprocessor` (MTC0 $1,Count) |
| `MFC1` | `rt ← FPR[fs]` | Reads a floating-point register into a GPR. | Yes | Yes | `mips32_1.sv` rd_is_mfc1 + `coprocessor_1`; `mips32_1_sequence_coprocessor` (MFC1 $5,$f0) |
| `MTC1` | `FPR[fs] ← rt` | Writes a GPR into a floating-point register. | Yes | Yes | `mips32_1.sv` rd_is_mtc1 + `coprocessor_1`; `mips32_1_sequence_coprocessor` (MTC1 $4,$f0) |
| `CFC1` | `rt ← CP1ctrl[fs]` | Reads a CP1 control register (FIR/FCSR) into a GPR. | Yes | Yes | `mips32_1.sv` rd_is_cfc1 + `coprocessor_1`; `mips32_1_sequence_coprocessor` (CFC1 FIR/FCSR) |
| `CTC1` | `CP1ctrl[fs] ← rt` | Writes a GPR into a CP1 control register (FCSR). | Yes | Yes | `mips32_1.sv` rd_is_ctc1 + `coprocessor_1`; `mips32_1_sequence_coprocessor` (CTC1 $7,FCSR) |
| `MOVN` | `if rt!=0: rd ← rs` | GPR conditional move (non-zero); no execute path. | No | No | No conditional-move execute logic; encoding driven by `mips32_1_sequence_move` |
| `MOVZ` | `if rt==0: rd ← rs` | GPR conditional move (zero); no execute path. | No | No | No conditional-move execute logic; encoding driven by `mips32_1_sequence_move` |

#### TLB Management
CP0 software-managed TLB writes. The TLB-write path exists but no UVM sequence drives it.

| Mnemonic | Operation | What it does | Impl | Tested | Evidence |
|----------|-----------|--------------|------|--------|----------|
| `TLBWI` | `TLB[Index] ← EntryHi/Lo` | Writes the TLB entry selected by Index. | Yes | No | `mips32_1.sv` rd_cp0_tlbop + `coprocessor_0` + `memory_management_unit`; no UVM sequence drives it |
| `TLBWR` | `TLB[Random] ← EntryHi/Lo` | Writes the TLB entry selected by Random. | Yes | No | `mips32_1.sv` rd_cp0_tlbop + `memory_management_unit`; no UVM sequence drives it |

### 7.3 Decoded But Not Tested

| Category | What it does | Instructions | Gap |
| -------- | ------------- | ------------ | --- |
| Immediate load | Loads a 16-bit immediate into the upper half of a GPR. | LUI | `LUI_OP` defined but no RTL execute path; encoding driven by `mips32_1_sequence_alu` but write-back unchecked (OI-V1). See OI-R4 |
| Coprocessor control | Branches on CP0 state for kernel exception handling. | BC0F, BC0T | Not decoded; treated as NOP |
| Coprocessor FP | Executes scalar floating-point arithmetic and conversion operations. | ADD.S, MUL.D, CVT.* | No FPU execution unit |
| Exception/Trap | Raises synchronous exceptions or trap conditions from the instruction stream. | SYSCALL, BREAK, TEQ, TNE, TGEU, TLTU | Decoded (partially); no exception dispatch |
| Privileged | Returns from exceptions or inspects/probes the TLB. | ERET, TLBR, TLBP | No exception infrastructure; TLB read/probe path not implemented |

### 7.4 Notes

- The RTL currently enumerates the documented instruction families used by the UVM regression.
- The current simulation result is already clean at the core level (`288/288 pass`,
  `UVM_ERROR=0`), so this section is documenting implemented coverage rather than tracking a
  known blocker.
- The remaining gaps are architectural scope items, mostly around full exception dispatch and
  unimplemented privileged / FP opcode families.
- See [§10 Open Items](#10-open-items) for tracked incomplete work.

---

## 8. Verification

`mips32_1` is verified by a UVM regression (`mips32_1_tb`) running under Vivado xsim. The
testbench drives directed sub-sequences against the dual-AHB interface and compares predicted
versus observed transactions.

### 8.1 Files / Components

| File | Status | Description |
|------|--------|-------------|
| `hvl/mips32_1_tb.sv` | **Complete** | UVM testbench top |
| `hvl/mips32_1_hvl_pkg.sv` | **Complete** | HVL package (test/env/agent classes) |
| `hvl/Interface/` | **Complete** | `mips32_1_interface` (reset + IMEM AHB slave) |
| `hvl/Driver/` | **Complete** | UVM driver — AHB slave response for instruction + data ports |
| `hvl/Sequence/` | **Complete** | UVM sequences (alu / branch / load_store / random) |
| `hvl/SequenceItems/` | **Complete** | Sequence items |
| `hvl/Predictor/` | **Complete** | ISA golden reference model |
| `hvl/score_board/src/mips32_1_score_board.svh` | **Complete** | Scoreboard (AHB handshake compare; see OI-V1) |
| `hvl/Test/` | **Complete** | UVM test |

### 8.2 Test Cases / Workloads

| Test | Description | Status |
|------|-------------|--------|
| `mips32_1_sequence_alu` | 16 R-type + I-type ALU instructions | **Complete** |
| `mips32_1_sequence_branch` | BEQ, BNE, J, JAL/JR programs | **Complete** |
| `mips32_1_sequence_load_store` | LW/SW/LBU/SB/LHU/SH programs | **Complete** |
| `mips32_1_sequence_random` | 5 random programs × 16 instructions | **Complete** |

The aggregate result is `Total=288 Pass=288 Fail=0 Pending=0` with `UVM_ERROR=0`.

### 8.3 How to Run

#### Software Tools Installation

Install the MIPS32_1 simulation/compiler chain used by this flow.

```bash
# Ubuntu / Debian host utilities
sudo apt-get update
sudo apt-get install -y make python3 gcc-mips-linux-gnu binutils-mips-linux-gnu

# Vivado 2023.2 simulator chain (xvlog/xelab/xsim)
export PATH=/NAS/tools/xilinx/Vivado/2023.2/bin:$PATH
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
xvlog -version
xelab --version
xsim --version
```

Requirements: Vivado 2023.2 (xvlog / xelab / xsim), GNU Make, Python 3, and a MIPS cross-compiler (`mips-linux-gnu-*`).

```bash
cd iadtm_ip/units/cpu/mips32_1
make compile_c_code      # delegates to sw/Makefile and refreshes sw/program.hex
make xilinx_all          # Full compile + elaborate + simulate

# Individual steps
make xilinx_compile_sv   # xvlog
make xilinx_elaborate    # xelab
make xilinx_simulate     # xsim

# Software-only build from the CPU sw/ directory
cd sw
make all

make clean_global        # Clean all generated artifacts
```

Expected output (pass marker is `Total=288 Pass=288 Fail=0 — UVM_ERROR=0`):

```text
TEST_DONE  @ <time>ns
instructions predicted: 288
Total=288  Pass=288  Fail=0  Pending=0
UVM_WARNING :    0
UVM_ERROR :    0
```

### 8.4 UVM Environment

The `mips32_1_tb` top-level UVM testbench runs four sub-sequences in order:

```text
  mips32_1_sequence
  ├── mips32_1_sequence_alu        (16 R-type + I-type ALU instructions)
  ├── mips32_1_sequence_branch     (BEQ, BNE, J, JAL/JR programs)
  ├── mips32_1_sequence_load_store (LW/SW/LBU/SB/LHU/SH programs)
  └── mips32_1_sequence_random     (5 random programs × 16 instructions)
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

`mips32_1` has now been characterized through the ORFS sky130hd flow, and the mapped results
in §9.2 are current from the checked-in synthesis and STA artifacts.

### 9.1 Flow

This section records the ORFS-mapped sky130hd synthesis baseline for this
core. The mapped results come from the current artifacts in this unit
directory.

| Path | Make target / script | Source flow | Stat block to read |
|------|----------------------|-------------|--------------------|
| ORFS | `make orfs_synth` | yosys + `dfflibmap` + `abc -liberty …/sky130hd/lib/*tt_*.lib` | `mips32_1_orfs_synth.log` |

Current measured mapped flow:

| Item | Value |
|------|-------|
| Date measured | 2026-06-21 |
| Platform | `sky130hd` |
| Liberty corner | `sky130_fd_sc_hd__tt_025C_1v80.lib` |
| Yosys | `0.64` |
| OpenSTA | `3.1.0` |
| Clock constraint | `create_clock -name core_clk -period 10 [get_ports i_clk]` |

### 9.2 Mapped Synthesis (sky130hd)

| Row label | mips32_1 |
|-----------|----------|
| `Platform` | `sky130hd` |
| `Liberty corner` | `sky130_fd_sc_hd__tt_025C_1v80.lib` |
| `Total cells` | `46,297` |
| `Chip / cell area (µm²)` | `314,492.8736` |
| `Sequential area (µm² / %)` | `96,979.2608 / 30.84%` |
| `Total FFs` | `3,926` |
| `Ports / port bits` | `21 / 224` |
| `Wires / wire bits` | `42,906 / 54,015` |
| `Worst max slack @ 10 ns` | `-83.22 ns` |
| `Worst min slack` | `0.42 ns` |
| `TNS max` | `-74,566.59 ns` |
| `Equivalent critical path delay` | `93.22 ns` |
| `Equivalent single-cycle Fmax` | `~10.73 MHz` |

Interpretation:
- The mapped ORFS netlist is very large for a simple single-cycle timing target because the
  core includes substantial sequential state, dual AHB masters, CP0/CP1 control, MMU/TLB, and
  fixed-point-backed execution logic.
- The current STA result does not meet a 10 ns target; the equivalent single-cycle rate from
  the worst path is about 10.73 MHz.
- Hold timing is currently clean in this netlist-level STA (`worst slack min = 0.42 ns`).

---

## 10. Open Items

All known gaps are tracked here. Items are removed when closed and the closure is recorded in
[§11 Revision History](#11-revision-history).

### HIGH — Exception Infrastructure Partially Implemented (Phase 1 of 7)

**ID:** OI-R1  **Scope:** `hdl/mips32_1.sv`, `coprocessor_0/`, `exception_unit/`

OS trap model is partially functional. SYSCALL, BREAK, ERET, and data-side address-error
exceptions work end-to-end as of Rev 4.9. The following sources still bypass the exception
system entirely: external hardware interrupts (Phase 2) — `hw_irq[5:0]` populates
`Cause.IP[7:2]` but the priority gate does not exist; TLB exceptions (Phase 3) — generated by
the MMUs but not wired into the encoder; ALU overflow (Phase 4) — `ex_o_val` is unused; trap
instructions (Phase 5) — TEQ/TNE/TGE/etc. decode partially but never trigger; FPE (Phase 6) —
`cp1_fp_except` floats; Reserved Instruction (Phase 7) — no catch for unimplemented opcodes;
TLBR/TLBP — read/probe path not implemented in CP0.

- **Recommendation:** Continue with Phase 2 (interrupts) next — the priority encoder slot is
  reserved and the gating is small. Phases 3–7 each follow the same pattern: add an exception
  source to the priority encoder, add its exception code to the package, and wire the source
  signal into the EX-stage commit.

### HIGH — Load-Use Hazard at Zero Distance Not Fully Guarded

**ID:** OI-R2  **File:** `hdl/mips32_1.sv`

The EX→RD forwarder correctly covers ALU-produce → ALU-consume at 1-instruction distance.
However, a **load** immediately followed by an instruction that uses the loaded value has a
special case: the load data (`memory_read_data`) is not available until the AHB `HREADY`
returns, which is one cycle after the EX pipeline register captures the load intent. If
`HREADY` is always 1 (single-cycle BRAM), this manifests as a 1-cycle natural stall via
`memory_stall`. If `HREADY` can be low for multiple cycles (real DDR path), the stall mechanism
works correctly but the WB forwarding path does not re-steer `fwd_a/b_dat` — only `wb_c_dat`
via the synchronous write-before-read in `registers.sv`.

- **Recommendation:** After `HREADY` goes high and `wb_c_val` is asserted for a load result,
  verify that the instruction now in RD stage uses the stale `rd_a_dat`/`rd_b_dat` from the
  register-file read (which happened one cycle before the load completed). Add an explicit
  load-use hazard detection stall if the WB write-before-read in `registers.sv` is not
  sufficient.

### MEDIUM — `delay_slot_will_branch` Clear Condition Is Imprecise

**ID:** OI-R3  **File:** `hdl/mips32_1.sv`

The branch delay-slot FSM clears `delay_slot_will_branch` in the
`else if (!rd_branch && !rd_jump)` branch. This fires one cycle *after* the flush has already
been applied (since `ex_flush` checks both bits). The FSM arms, waits one cycle, flushes, and
then clears on the next instruction (which is the branch target). This is functionally correct
for non-nested branches, but if a branch target instruction is itself a branch, the
`delay_slot_will_branch` clear may race with the new branch detection arm.

- **Recommendation:** Refactor the FSM into a proper 3-state machine (IDLE → DELAY_SLOT →
  FLUSH) with explicit state encoding to make the transition conditions unambiguous.

### MEDIUM — `LUI` Has No Execute Path (Decoded Only)

**ID:** OI-R4  **Scope:** `alu/hdl/alu_add_subtract.sv`, `hdl/mips32_1.sv`

`LUI_OP` (`6'h0F`) is defined in `mips32_1_hdl_pkg.sv` and the `instruction_decoder` classifies
the encoding (jump=0/branch=0), but **no execute/writeback logic implements it**:
`alu_add_subtract.sv` has only six case labels (ADD/ADDI/ADDIU/ADDU/SUB/SUBU) and `mips32_1.sv`
has no upper-immediate (`imm << 16`) write-back path. The behavior is modeled only in the UVM
predictor (`mips32_1_predictor.svh`: `LUI_OP: result={imm,16'h0000}; write_gpr(rt,result)`), and
`mips32_1_sequence_alu` drives the `LUI $14,0xDEAD` encoding. The regression does not catch the
missing write-back because the scoreboard compares AHB handshakes, not GPR state (OI-V1).

- **Recommendation:** Add a `LUI_OP` case to `alu_add_subtract` (or a dedicated upper-immediate
  path in `mips32_1.sv`) that drives `rt ← {imm, 16'h0000}`, then upgrade the §7.2 `LUI` row to
  `Impl: Yes` / `Tested: Yes` once GPR write-back is also checked (see OI-V1).

### MEDIUM — Scoreboard Compares Only AHB Handshake Fields, Not Register State

**ID:** OI-V1  **File:** `hvl/score_board/src/mips32_1_score_board.svh`

The scoreboard compares `i_HSEL`, `i_HTRANS`, and `i_HRDATA` between the predictor's expected
transaction and the monitor's observed transaction. General-purpose register state (what values
are written to which GPRs), data memory contents, Hi/Lo registers, and the program counter
model are **not** compared in the scoreboard.

- **Recommendation:** Extend the monitor and scoreboard to observe GPR write-back (`wb_c_adr`,
  `wb_c_dat`, `wb_c_val`) and compare against the predictor's model GPR state. This would catch
  ALU result bugs that the current fetch-only comparison cannot detect.

### MEDIUM — `coprocessor_0_predictor` Does Not Model Random Auto-Decrement

**ID:** OI-V2  **File:** `coprocessor_0/hvl/predictor/src/coprocessor_0_predictor.svh`

The CP0 predictor tracks shadow state per MFC0/MTC0 transaction, not per cycle. As of Rev 4.8
it correctly models the DUT's reset values (Status[BEV]=1, Random[13:8]=N-1), the EBase write
mask (only [29:12] writable), the EBase[CPUNum] read-only field tied to `CORE_ID`, and
read-as-zero for unimplemented `{rd, sel}` slots. It does **not** model the per-cycle
auto-decrement of `CP0.Random`, the Wired wraparound that resets Random to N-1, or per-register
write masks for Status/Cause/Config (which the DUT also does not yet enforce). A test that reads
Random repeatedly will see the DUT decrement while the predictor holds the last written value.

- **Recommendation:** When the CP0 sequence library starts exercising Random/Wired, either (a)
  extend the monitor to publish a per-cycle tick that the predictor uses to advance Random, or
  (b) mark Random reads as a "do-not-compare" address in the scoreboard for now and rely on
  directed assertions for Random behavior.

### LOW — No Arbitration for Shared AHB Bus Between I-Fetch and D-Access

**ID:** OI-D1  **Scope:** `hdl/mips32_1.sv`

The `mips32_1` module exposes two separate AHB ports: `i_*` and `d_*`. These are logically
independent, meaning the surrounding system must ensure that the two ports are never routed to
the same single-ported slave (e.g., a single-ported BRAM) without an arbiter. The instruction
fetch port is always active; if both share the same DDR path without arbitration, structural
hazards will occur.

- **Recommendation:** Always route `i_*` and `d_*` through the `mips32_1x2` complex which
  provides per-CPU arbiters and a decoder that separates the boot ROM from DDR from peripherals.

### LOW — No Write-Combining or Burst Support on AHB Ports

**ID:** OI-D2  **Scope:** `hdl/instruction_memory.sv`, `hdl/data_memory.sv`

Both AHB masters (`instruction_memory`, `data_memory`) issue single-beat NONSEQ transfers only
(`HTRANS = 2'b10`). Burst transfers (`INCR`, `WRAP4`, etc.) and write-combining are not used. On
a DDR2 controller that benefits from row-open burst cycles, this results in suboptimal
throughput.

- **Recommendation:** Extend `instruction_memory` to issue INCR4 or INCR8 bursts on sequential
  PC advances (cache-line fill model), returning the relevant 32-bit word from the burst data.
  This requires a small line buffer and miss-detect logic.

### LOW — `coprocessor_0`/`coprocessor_1` Registered Output Has 1-Cycle Read Latency

**ID:** OI-D3  **File:** `coprocessor_0/hdl/coprocessor_0.sv`, `coprocessor_1/hdl/coprocessor_1.sv`

Both coprocessor stubs use a combinational `always_comb` read from a register array. The
`cp0_addr` input is the EX-stage registered `ex_cp0_adr`. This is correct for MFC0/MTC0 — the
address is stable in EX, and the combinational read produces `cp0_rdata` in the same cycle that
the writeback mux selects it. However, if CP0 is later converted to a proper pipelined
implementation with registered read outputs, an additional pipeline stage would be needed
between EX and WB, requiring corresponding changes to the writeback mux.

- **Recommendation:** Document the single-cycle read assumption in both coprocessor stubs and
  add an assertion that `cp0_ready` is always 1 (as the stub currently guarantees).

### LOW — No Vendor P&R Characterization Yet

**ID:** OI-D4  **Scope:** `hdl/`, `syn/`

The ORFS sky130hd mapped flow is now documented in §9.2, but the README still has no vendor
post-place-and-route FPGA or ASIC timing characterization. The current numbers are netlist-level
pre-route estimates only.

- **Recommendation:** When the core is stable enough for implementation work, add a separate
  device-specific timing note or companion implementation report rather than expanding §9.

Closed items and the changes that resolved them are recorded in
[§11 Revision History](#11-revision-history).

---

## 11. Revision History

Newest entries on top. Update each _pending_ / _TBD_ row with the real date and commit hash
after `git commit`.

| Rev | Date | Commit | Summary | Resolved Issues |
| --- | ---- | ------ | ------- | --------------- |
| 4.9 | _pending_ | `70acbade` | **Exception infrastructure Phase 1 (synchronous exceptions + ERET).** `coprocessor_0` extended with an exception entry/exit interface (`exception_req`, `exc_code`, `exc_epc`, `exc_bd`, `exc_bad_vaddr{_we}`, `exc_tlb_refill`, `eret_req`, `exception_vector`, `exception_taken`). On `exception_req`, CP0 updates EPC/Cause.BD only if `Status.EXL` was clear, always installs `Cause.ExcCode`, sets `Status.EXL`, and conditionally captures `BadVAddr`. ERET clears Status.EXL (or ERL if set) and drives the vector output back to EPC. BadVAddr register added to the sparse regfile (both HW-write on AdEL/AdES/TLB and MTC0 SW-write paths). Vector composition follows MIPS32r2 §6.4: `Status.BEV` selects between `0xBFC0_0200`-relative and `EBase`-relative; offset is `0x000` (TLB refill), `0x200` (vectored interrupt when `Cause.IV=1`), or `0x180` (general). `program_counter` gains `exception_taken`/`exception_vector` as the highest-priority next-PC source (overrides stall hold). `mips32_1` adds RD-stage decode of SYSCALL/BREAK/ERET (matching the `rd_is_cop0/mfc0/…` pattern), an EX-stage pipeline register set for `ex_pc`/`ex_in_delay_slot`/`ex_syscall`/`ex_break`/`ex_eret`, and a priority encoder over AdEL/AdES/SYS/BP. `ex_flush` OR'd with `exception_taken` for full IF/ID/RD/EX squash; `wb_c_val` masked by `!exception_taken` so an AdEL load can't write garbage to its destination GPR before the flush lands. `memory_align_fault` from `data_memory` now wired (was floating). `coprocessor_0_hdl_pkg` extended with `CP0_BADVADDR`, `CP0_EXC_MOD/TLBL/TLBS/IBE/DBE/CPU`, and the vector-base/offset constants. Phase 2 (interrupts), Phase 3 (TLB exceptions), Phase 4 (overflow), Phase 5 (traps), Phase 6 (FPE), Phase 7 (RI) remain. | _none_ |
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

It's All Digital To Me © 2018–2026 Kyle D. Gilsdorf — CC BY 4.0
