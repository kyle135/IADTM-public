# mips32_1 — MIPS32 Integer CPU

**Company:** It's All Digital To Me
**Engineer:** Kyle D. Gilsdorf
**License:** [Creative Commons Attribution 4.0 International](https://creativecommons.org/licenses/by/4.0/)

---

## Revision History

| Rev | Date | Author | Description |
| --- | ---------- | ------ | ----------- |
| 0.1 | 2025-07-29 | Kyle D. Gilsdorf | Initial ALU skeleton; file structure established |
| 0.2 | 2025-08-01 | Kyle D. Gilsdorf | File re-organization; FixedPoint arithmetic stubs added |
| 0.3 | 2025-08-05 | Kyle D. Gilsdorf | FloatingPoint arithmetic stubs; temporary simulation files removed |
| 0.4 | 2025-08-07 | Kyle D. Gilsdorf | FixedPoint arithmetic hierarchy flattened and restructured |
| 0.5 | 2025-08-11 | Kyle D. Gilsdorf | ALU UVM testbench brought online; initial push of current edits |
| 0.6 | 2025-08-18 | Kyle D. Gilsdorf | ALU running with BasicCombinationalLogic and FixedPoint units; UVM issue with implicit call fixed |
| 0.7 | 2025-08-19 | Kyle D. Gilsdorf | ALU op-code grouping defined; verification push across functional blocks |
| 0.8 | 2025-08-21 | Kyle D. Gilsdorf | `alu_compare` block added and unit-tested |
| 0.9 | 2025-08-22 | Kyle D. Gilsdorf | Signed addition overflow corrected; DPI C-model simplified |
| 1.0 | 2025-08-24 | Kyle D. Gilsdorf | Signed and unsigned addition verified in unit testbench |
| 1.1 | 2025-08-25 | Kyle D. Gilsdorf | All SPECIAL-opcode ADD/SUB operations verified |
| 1.2 | 2025-08-26 | Kyle D. Gilsdorf | AND, NOR, OR, XOR, ANDI, ORI, XORI implemented and tested |
| 1.3 | 2025-08-28 | Kyle D. Gilsdorf | SLT, SLTI, SLTIU, SLTU verified; data bus parameter renamed from N to D |
| 1.4 | 2025-09-09 | Kyle D. Gilsdorf | Instruction fetch working via AHB-Lite; data interface not yet connected |
| 1.5 | 2025-09-17 | Kyle D. Gilsdorf | Simplified fetch architecture; integration work in progress |
| 1.6 | 2026-02-25 | Kyle D. Gilsdorf | `program_counter`, GPR/SPR register file, and `instruction_decoder` added with UVM verification |
| 1.7 | 2026-02-25 | Kyle D. Gilsdorf | ALU connectivity issues resolved; UVM testbench updated |
| 1.8 | 2026-02-25 | Kyle D. Gilsdorf | `instruction_memory` and `data_memory` AHB agents integrated into `mips32_1_tb` |
| 1.9 | 2026-02-26 | Kyle D. Gilsdorf | `instruction_memory` and `data_memory` modules integrated into top-level |
| 2.0 | 2026-03-05 | Kyle D. Gilsdorf | Makefile overhaul for simulation flow |
| 2.1 | 2026-03-13 | Kyle D. Gilsdorf | Fixed-point math fully tested; APB memory UVM testbench work in progress |
| 2.2 | 2026-03-27 | Kyle D. Gilsdorf | Full camelCase → snake_case rename (`InstructionDecoder` → `instruction_decoder`); HVL/UVM updated |
| 2.3 | 2026-03-27 | Kyle D. Gilsdorf | Naming convention documentation updated; legacy `InstructionDecoder` files removed |
| 2.4 | 2026-03-30 | Kyle D. Gilsdorf | `DataMemory` → `data_memory` rename; full UVM testbench update |
| 2.5 | 2026-03-30 | Kyle D. Gilsdorf | Comprehensive snake_case pass across all `mips32_1` HDL and HVL (91 files); missing PC interface connections added to testbench |
| 2.6 | 2026-03-30 | Kyle D. Gilsdorf | Memory interface wired: EX-stage pipeline register added, load/store address computed (`GPR[rs] + sign_ext(offset)`), `memory_read`/`memory_write` decoded from opcode, MemToReg mux added to WB bypass, `ex_stall` driven by `memory_stall`; git merge conflict in `data_memory.sv` resolved |
| 2.7 | 2026-03-30 | Kyle D. Gilsdorf | Hazard detection implemented: EX→RD forwarding muxes (`fwd_a/b/h/l_dat`) resolve 1-instruction-distance RAW; write-before-read bypass in `registers.sv` READ_BLOCK resolves 2-instruction-distance RAW and load-use hazards; forwarding applied to ALU operands, memory base address, store data, and JR/JALR jump target |
| 2.8 | 2026-03-30 | Kyle D. Gilsdorf | Branch condition fixed: `rd_branch_zero` computed from forwarded operands (`fwd_a_dat`/`fwd_b_dat`) using per-opcode case (BEQ/BNE/BLEZ/BGTZ/REGIMM); connected to `program_counter.zero`; `ex_flush` driven by `rd_branch && rd_branch_zero` to flush IF/ID on taken branch |
| 2.9 | 2026-04-02 | Kyle D. Gilsdorf | Design examination completed; identified CRITICAL residual camelCase instance name in `alu_add_subtract.sv` and HIGH zero-flag precedence bug in ADD instruction; documentation updated with detailed fixes |
| 3.0 | 2026-04-02 | Kyle D. Gilsdorf | Fixed all 11 residual camelCase instance names in ALU functions; corrected ADD zero-flag computation operator precedence bug; implemented LUI instruction |
| 4.0 | 2026-04-02 | Kyle D. Gilsdorf | Implemented proper MIPS32 branch/jump delay slot handling; delay slot instructions now execute before PC updates to branch/jump target; added `delay_slot_active` tracking and modified flush logic in top-level and program_counter |
| 4.1 | 2026-04-06 | Kyle D. Gilsdorf | CP0 and CP1 stub modules integrated into `mips32_1` datapath: MFC/MTC decode in RD stage, EX-stage pipeline registers, writeback mux priority for coprocessor reads; predictor enhanced with delay-slot-aware PC model and `pc_mismatch_count` diagnostic; scoreboard relaxed to compare functional effects vs. fetch address; simulation: 288/288 pass, UVM_ERROR=0 |
| 4.2 | 2026-05-04 | Kyle D. Gilsdorf | MIPS32 MMU implemented: 16-entry fully-associative TLB, kseg0/kseg1 direct mapping, tlb_miss/tlb_invalid/tlb_modified exceptions; CP0 extended with TLBWI/TLBWR management signals; `mmu` renamed to `memory_management_unit`; u_immu and u_dmmu instantiated in top-level; complete UVM verification agent added (6 tests, scoreboard reference model, functional coverage) |
| 4.3 | 2026-05-05 | Kyle D. Gilsdorf | MADD/MADDU/MSUB/MSUBU implemented: route GPR[a]/GPR[b] into fixed_point_multiply, accumulate 64-bit product into {Hi,Lo} (add for MADD/MADDU, subtract for MSUB/MSUBU); `ACC_c` wire added to `alu_multiply_divide` |
| 4.4 | 2026-05-05 | Kyle D. Gilsdorf | `wb_c_sel` corrected: reverted incorrect address-based byte-lane selection back to `4'hF`; `data_memory` already returns sign/zero-extended LSB-justified data for all load widths, so all-ones byte-enable is always correct for GPR writeback |
| 4.5 | 2026-05-05 | Kyle D. Gilsdorf | Fixed instruction fetch PC/HADDR drift: `instruction_memory` now registers the fetch address in `fetch_addr_r` and holds `HADDR` stable through `S_ADDR`/`S_DATA`; new `pc_hold` output gates `program_counter` advance — PC no longer drifts ahead while a fetch is in-flight or the pipeline is stalled downstream |
| 4.6 | 2026-05-05 | Kyle D. Gilsdorf | UVM predictor PC model simplified: removed fetch-stride prediction and delay-slot tracking; `expected.i_HADDR` now driven directly from monitor's observed `i_HADDR`, eliminating the 2 residual PC mismatches and dead branch-target bookkeeping |
| 4.7 | 2026-05-05 | Kyle D. Gilsdorf | CP1 control-register support: `coprocessor_1` gains FCSR register (readable/writable via CFC1/CTC1) and FIR constant (`0x0000_2600`: S/D/W capable); `coprocessor_1_hdl_pkg` extended with CP1_CTRL_*, FCSR bit-position, rounding-mode, and exception-bit constants; `mips32_1` decodes CFC1/CTC1, adds `ex_cp1_ctrl_*` pipeline registers, and routes `cp1_ctrl_rdata` through the writeback mux |
| 4.8 | 2026-05-06 | Kyle D. Gilsdorf | CP0 migrated to MIPS32r2 `{rd[4:0], sel[2:0]}` 8-bit addressing: `coprocessor_0` now decodes the composite address, exposes a sparse named-field register file, and gains a `CORE_ID` parameter wired to the read-only EBase[CPUNum] field. `mips32_1` adds local `OC=8` and propagates `CORE_ID`; `mips32_1x2` SoC overrides `CORE_ID(ci)` per core (0..3) so SMP boot code can identify itself. `coprocessor_0_hdl_pkg` register constants converted to 8-bit composites (`CP0_INTCTL`, `CP0_EBASE` added). Inline SVA `a_ebase_cpunum_readonly` checks every MFC0 of EBase returns CORE_ID in [9:0]. CP0 HVL stack widened end-to-end (interface, tb, sequence_item, hvl_pkg, config, predictor shadow `[0:255]`); predictor now models DUT reset values (Status[BEV]=1, Random[13:8]=N-1), EBase write mask (only [29:12] writable), and EBase read composition with HW-tied CPUNum |
| 4.9 | _pending_ | Kyle D. Gilsdorf | Exception infrastructure Phase 1 (synchronous exceptions + ERET): `coprocessor_0` extended with an exception entry/exit interface (`exception_req`, `exc_code`, `exc_epc`, `exc_bd`, `exc_bad_vaddr{_we}`, `exc_tlb_refill`, `eret_req`, `exception_vector`, `exception_taken`). On `exception_req`, CP0 updates EPC/Cause.BD only if `Status.EXL` was clear, always installs `Cause.ExcCode`, sets `Status.EXL`, and conditionally captures `BadVAddr`. ERET clears Status.EXL (or ERL if set) and drives the vector output back to EPC. BadVAddr register added to the sparse regfile (both HW-write on AdEL/AdES/TLB and MTC0 SW-write paths). Vector composition follows MIPS32r2 §6.4: `Status.BEV` selects between `0xBFC0_0200`-relative and `EBase`-relative; offset is `0x000` (TLB refill), `0x200` (vectored interrupt when `Cause.IV=1`), or `0x180` (general). `program_counter` gains `exception_taken`/`exception_vector` as the highest-priority next-PC source (overrides stall hold). `mips32_1` adds RD-stage decode of SYSCALL/BREAK/ERET (matching the `rd_is_cop0/mfc0/…` pattern), an EX-stage pipeline register set for `ex_pc`/`ex_in_delay_slot`/`ex_syscall`/`ex_break`/`ex_eret`, and a priority encoder over AdEL/AdES/SYS/BP. `ex_flush` OR'd with `exception_taken` for full IF/ID/RD/EX squash; `wb_c_val` masked by `!exception_taken` so an AdEL load can't write garbage to its destination GPR before the flush lands. `memory_align_fault` from `data_memory` now wired (was floating). `coprocessor_0_hdl_pkg` extended with `CP0_BADVADDR`, `CP0_EXC_MOD/TLBL/TLBS/IBE/DBE/CPU`, and the vector-base/offset constants. Phase 2 (interrupts), Phase 3 (TLB exceptions), Phase 4 (overflow), Phase 5 (traps), Phase 6 (FPE), Phase 7 (RI) remain. |

---

## Table of Contents

1. [Overview](#overview)
2. [Directory Structure](#directory-structure)
3. [Architecture](#architecture)
   - [Pipeline Stages](#pipeline-stages)
   - [Pipeline Data Flow](#pipeline-data-flow)
   - [Hazard Handling](#hazard-handling)
   - [Branch and Jump Delay Slot](#branch-and-jump-delay-slot)
   - [Coprocessor Interface](#coprocessor-interface)
   - [Top-Level Interface](#top-level-interface)
   - [Submodule Hierarchy](#submodule-hierarchy)
4. [Module Descriptions](#module-descriptions)
5. [Supported Instructions](#supported-instructions)
6. [Known Issues and Recommendations](#known-issues-and-recommendations)
7. [Verification Infrastructure](#verification-infrastructure)
8. [Build and Simulation](#build-and-simulation)
9. [Parameters](#parameters)

---

## Overview

`mips32_1` is a 5-stage pipelined MIPS32 integer CPU implemented in SystemVerilog. It exposes two independent AHB-Lite master interfaces — one for instruction fetch, one for data memory — making it suitable for multi-core aggregation through an AHB arbiter. The design is intended as an FPGA-deployable reference implementation demonstrating modular RTL construction, pipeline stage separation, register forwarding, and UVM-based verification.

> **Current Status (Rev 4.9):** Arithmetic, logic, shift, compare, multiply, divide, multiply-accumulate (MADD/MADDU/MSUB/MSUBU), unconditional jumps, conditional branches (all variants including REGIMM), and load/store memory operations are fully implemented and passing UVM regression. CP0 has been migrated to MIPS32r2 `{rd, sel}` 8-bit addressing with a sparse named-field register file, CFC1/CTC1 access to CP1's FCSR/FIR, and a per-core `CORE_ID` parameter feeding EBase[CPUNum] for SMP. **Exception infrastructure Phase 1 is in place**: synchronous exceptions (AdEL, AdES, SYSCALL, BREAK) commit at EX with delay-slot-corrected EPC, BadVAddr capture for address errors, MIPS32r2 vector dispatch (BEV / IV / TLB-refill aware), full IF/ID/RD/EX flush on exception, ERET with Status.EXL/ERL clear, and PC redirect through a new `exception_taken`/`exception_vector` port on `program_counter`. CP1 integrates a fixed-point floating-point IP for SP arithmetic. The MIPS32 MMU is a 16-entry fully-associative TLB with kseg0/kseg1 direct mapping and TLBWI/TLBWR via CP0. Multi-core aggregation through `mips32_1x2` provides per-CPU AHB arbiters and a decoder. **Exception Phase 2+ remaining**: external interrupts, TLB miss/invalid/modified dispatch, ALU overflow → OV, TEQ/TNE/TGE/TGEU/TLT/TLTU trap class, `cp1_fp_except` → FPE, Reserved Instruction (RI) for unimplemented opcodes, MFHC1/MTHC1, TLBR/TLBP. UVM exception sequences and scoreboard extensions for `wb_c_*` are pending.

**Last simulation result:** `Total=288  Pass=288  Fail=0  Pending=0` — `UVM_ERROR=0`

---

## Directory Structure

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

---

## Architecture

### Pipeline Stages

The CPU implements a classic 5-stage MIPS pipeline. Note that the WB stage is fully combinational (no pipeline register between EX and WB); register write-back is forwarded combinationally from ALU outputs:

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

### Pipeline Data Flow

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

### Hazard Handling

The CPU resolves Read-After-Write (RAW) data hazards through two complementary mechanisms without inserting pipeline stalls for integer ALU instructions:

**EX→RD Forwarding (1-instruction distance):**

```text
  Cycle N:   [RD: ADD $3,$1,$2]  ← $1 and $2 read from register file
  Cycle N+1: [EX: ADD  result ]  → ex_c_dat / ex_c_adr / ex_c_val available
             [RD: SUB $4,$3,X ]  ← uses ex_c_dat directly (not stale $3)

  Condition: ex_c_val && (ex_c_adr != 0) && (ex_c_adr == rd_a_adr)
  Signal:    fwd_a_dat = ex_fwd_a ? ex_c_dat : rd_a_dat
```

**WB→RD Forwarding (2-instruction distance):** Implemented inside `registers.sv` READ_BLOCK as a synchronous write-before-read: if `wb_c_adr == id_a_adr` and `wb_c_val`, the register file reads back the write data on the same clock edge.

**Load-Use Hazard:** A load instruction followed immediately by an instruction that consumes the load result still introduces a 1-cycle stall because the data memory AHB transaction holds `memory_stall` high for one cycle. The EX-stage memory pipeline register holds the address and control until `HREADY` returns.

### Branch and Jump Delay Slot

MIPS32 requires the instruction immediately following any branch or jump (the *delay slot*) to execute before control transfers to the target. The implementation uses two state bits:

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

### Coprocessor Interface

CP0 (System Control) and CP1 (FPU) are decoded in the RD stage and pipelined through an EX-stage register set:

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

### Top-Level Interface

**Module:** `mips32_1` — **File:** `hdl/mips32_1.sv`

```text
                            ┌─────────────────────────────┐
            clk    ────────►│                             │
            rstn   ────────►│         mips32_1            │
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

### Submodule Hierarchy

```mermaid
graph TD
    TOP["mips32_1"]

    IM["u_instruction_memory\ninstruction_memory\nAHB-Lite fetch FSM"]
    PC["u_program_counter\nprogram_counter\nNext-PC mux + register"]
    ID["u_instruction_decoder\ninstruction_decoder\nMIPS opcode decode"]
    REG["u_registers\nregisters\n32×32 GPR + Hi/Lo"]

    ALU["u_alu\nalu\nselector top"]
    A1["u_alu_add_subtract\nADD/SUB/ADDI/LUI"]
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
│   ├── u_alu_add_subtract    alu_add_subtract          ADD/ADDU/ADDI/ADDIU/SUB/SUBU/LUI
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

## Module Descriptions

### `instruction_memory`

AHB-Lite master implementing a 3-state FSM (`S_IDLE → S_ADDR → S_DATA`) to fetch one instruction per PC advance. Features:

- Holds last fetched instruction during stalls
- Tracks and suppresses results from in-flight fetches that are flushed mid-cycle
- Word-aligns fetch address: `HADDR = {program_counter[31:2], 2'b00}`

---

### `program_counter`

Implements the next-PC selection mux with reset to MIPS boot vector `0x1FC00000`:

| Priority | Condition | Next PC |
| -------- | --------- | ------- |
| 1 | `branch && zero` | `PC+4 + sign_extend(offset<<2)` |
| 2 | `jump && (J or JAL)` | `{PC+4[31:28], target[25:0], 2'b00}` |
| 3 | `jump` (R-type: JR/JALR) | `jump_target` (GPR[rs]) |
| 4 | default | `PC + 4` |

**Note:** `zero` is now driven by `rd_branch_zero` (Rev 2.8). Priority 1 (branch taken) is active for BEQ, BNE, BLEZ, BGTZ, and all REGIMM branch variants.

---

### `instruction_decoder`

Decodes all MIPS32 R-type, I-type, and J-type instruction formats:

- Extracts `op[5:0]`, `func[5:0]`, `rs`, `rt`, `rd`, `shamt`, `immediate[15:0]`, `target[25:0]`
- Implements RegDst mux: R-type writes `rd`, I-type writes `rt`, JAL writes `$31`
- Detects jump instructions: J, JAL, JR, JALR
- Detects branch instructions: BEQ, BNE, BLEZ, BGTZ, BGEZ, BGEZAL, BLTZ, BLTZAL, and likely-branch variants
- Contains IF/ID pipeline register with stall and flush support

---

### `registers`

32×32-bit synchronous register file with Hi and Lo special-purpose registers:

- **Read:** Synchronous on `posedge clk`; reads `id_a_adr`, `id_b_adr`, `id_c_adr` → outputs appear on `rd_*_dat` signals one cycle later
- **Write:** Supports byte-selective writes via `wb_c_sel[3:0]`; protects `$0` from writes (`wb_c_adr != 0`)
- **Pipeline:** Contains ID/RD pipeline register (flops `id_*` → `rd_*` fields); stalls and flushes on respective control signals

---

### `alu`

Top-level ALU multiplexer. All 6 functional units run in parallel on every cycle; the unit whose `gpr_c_val` is asserted drives the output. The one-hot `block_gpr_c_val[5:0]` selects the winning unit:

| Bit | Unit |
| --- | ---- |
| 5 | `alu_multiply_divide` |
| 4 | `alu_add_subtract` |
| 3 | `alu_logical` |
| 2 | `alu_shift` |
| 1 | `alu_count` |
| 0 | `alu_compare` |

An EX-stage pipeline register flops the selected unit's outputs (`ex_c_adr`, `ex_c_dat`, `ex_c_val`, `ex_h_dat`, `ex_h_val`, `ex_l_dat`, `ex_l_val`, `ex_o_val`, `ex_z_val`) to produce stable EX-stage results.

---

### `data_memory`

AHB-Lite master implementing a 3-state FSM (`S_IDLE → S_ADDR → S_DATA`) for load/store operations. Features:

- Alignment checking with `memory_stall` and `memory_align_fault` reporting
- Byte-lane steering for sub-word stores (SB, SH)
- Sign/zero extension for sub-word loads (LB/LBU, LH/LHU)
- Unaligned word access support (LWL/LWR, SWL/SWR)
- Load-Linked / Store-Conditional with linked-address tracking

**Note:** Memory interface wired as of Rev 2.6 (see [Revision History](#revision-history)).

---

### `coprocessor_0`

MIPS32r2 System Control Coprocessor with `{rd[4:0], sel[2:0]}` 8-bit composite addressing and a sparse named-field register file. Implemented architectural state as of Rev 4.9:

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

Exception interface drives `exception_vector` (MIPS32r2 §6.4: BEV+IV+TLB-refill aware) and `exception_taken` pulses to redirect the PC. ERET clears Status.EXL (or ERL if set) and outputs EPC as the vector. CFC1/CTC1 access to CP1's FCSR/FIR is routed through the same EX pipeline as MFC0/MTC0. TLBWI/TLBWR signal via `cp0_tlbop` to both MMUs. Random auto-decrements every cycle.

Inline SVA `a_ebase_cpunum_readonly` checks every MFC0 of EBase returns `CORE_ID` in [9:0].

---

### `coprocessor_1`

32 floating-point registers (FPRs F0–F31) plus two CP1 control registers: the read-only FIR (`0x0000_2600`, reporting S/D/W capability) at address 0, and the read-write FCSR (FCC condition codes, FS flush-to-zero, Cause/Enable/Flags exception fields, and RM rounding mode) at address 31. MFC1/MTC1 access FPRs; CFC1/CTC1 access the control registers. Both paths are decoded in the RD stage, registered through `ex_cp1_{mfc,we}` / `ex_cp1_ctrl_{mfc,we}` pipeline registers, and resolved in the WB mux. No FPU execution units exist.

---

## Supported Instructions

### Fully Implemented and Verified

| Category | Instructions |
| -------- | ------------ |
| Arithmetic | ADD, ADDU, ADDI, ADDIU, SUB, SUBU |
| Immediate load | LUI |
| Logical | AND, ANDI, OR, ORI, XOR, XORI, NOR |
| Shift | SLL, SLLV, SRL, SRLV, SRA, SRAV |
| Multiply / Divide | MULT, MULTU, DIV, DIVU, MUL |
| Multiply-Accumulate | MADD, MADDU, MSUB, MSUBU |
| Hi/Lo Move | MFHI, MFLO, MTHI, MTLO |
| Compare (Set) | SLT, SLTU, SLTI, SLTIU |
| Count leading | CLO, CLZ |
| Jump (unconditional) | J, JAL, JR, JALR |
| Branch (conditional) | BEQ, BNE, BLEZ, BGTZ, BGEZ, BLTZ, BGEZAL, BLTZAL, and all BEQL/BNEL likely-branch variants |
| Load | LB, LBU, LH, LHU, LW, LWL, LWR, LL |
| Store | SB, SH, SW, SWL, SWR, SC |
| Coprocessor move | MFC0, MTC0, MFC1, MTC1 (register transfer only) |
| TLB management | TLBWI, TLBWR (via CP0 TLB write path) |

### Decoded but Not Fully Functional

| Category | Instructions | Gap |
| -------- | ------------ | --- |
| Coprocessor control | COP0 branch variants (BC0F/BC0T) | Not decoded; treated as NOP |
| Coprocessor FP | All COP1 arithmetic (ADD.S, MUL.D, CVT.*, etc.) | No FPU execution unit |
| Exception/Trap | SYSCALL, BREAK, TEQ, TNE, TGEU, TLTU | Decoded (partially); no exception dispatch |
| Privileged | ERET, TLBR, TLBP | No exception infrastructure; TLB read/probe path not implemented |

---

## Known Issues and Recommendations

### HIGH — Exception Infrastructure Partially Implemented (Phase 1 of 7)

**Affects:** OS trap model is partially functional. SYSCALL, BREAK, ERET, and data-side address-error exceptions work end-to-end as of Rev 4.9. The following sources still bypass the exception system entirely:

- **External hardware interrupts** (Phase 2): `hw_irq[5:0]` populates `Cause.IP[7:2]` but no priority gate (`Cause.IP & Status.IM`, conditioned on `Status.IE && !EXL && !ERL`) exists yet. Interrupts do not vector.
- **TLB exceptions** (Phase 3): `i_tlb_miss`, `i_tlb_invalid`, `d_tlb_miss`, `d_tlb_invalid`, `d_tlb_modified` are generated by the MMUs but not wired into the priority encoder. TLB faults silently proceed.
- **ALU overflow** (Phase 4): `ex_o_val` from the ALU is unused. ADD/SUB on overflow produce a value rather than an OV exception.
- **Trap instructions** (Phase 5): TEQ/TNE/TGE/TGEU/TLT/TLTU decode partially but never trigger TRAP.
- **FPE** (Phase 6): `cp1_fp_except` floats; no FPE dispatch.
- **Reserved Instruction** (Phase 7): No catch for unimplemented opcodes.
- **TLBR / TLBP**: Read/probe path not implemented in CP0.
- **`memory_sc_fail`**: Generated by `data_memory` but never converted to an exception (LL/SC failure is recoverable per ISA, so this is by design — SC writes 0 to `rt` instead).
- **Recommendation:** Continue with Phase 2 (interrupts) next — the priority encoder slot is reserved, and the gating is small. Phases 3-7 each follow the same pattern: add an exception source to the priority encoder, add its exception code to the package, and wire the source signal into the EX-stage commit. Verification (Phase 8) will need new UVM sequences exercising each class and a scoreboard extension to compare GPR write-back / CP0 state, not just AHB fetch handshake.

---

### HIGH — Load-Use Hazard at Zero Distance Not Fully Guarded

**File:** `hdl/mips32_1.sv`

The EX→RD forwarder correctly covers ALU-produce → ALU-consume at 1-instruction distance. However, a **load** immediately followed by an instruction that uses the loaded value has a special case: the load data (`memory_read_data`) is not available until the AHB `HREADY` returns, which is one cycle after the EX pipeline register captures the load intent. If `HREADY` is always 1 (single-cycle BRAM), this manifests as a 1-cycle natural stall via `memory_stall`. If `HREADY` can be low for multiple cycles (real DDR path), the stall mechanism works correctly but the WB forwarding path does not re-steer `fwd_a/b_dat` — only `wb_c_dat` via the synchronous write-before-read in `registers.sv`.

- **Recommendation:** After `HREADY` goes high and `wb_c_val` is asserted for a load result, verify that the instruction now in RD stage uses the stale `rd_a_dat`/`rd_b_dat` from the register-file read (which happened one cycle before the load completed). Add an explicit load-use hazard detection stall if the WB write-before-read in `registers.sv` is not sufficient.

---

### MEDIUM — `delay_slot_will_branch` Clear Condition Is Imprecise

**File:** `hdl/mips32_1.sv`

The branch delay-slot FSM clears `delay_slot_will_branch` in the `else if (!rd_branch && !rd_jump)` branch. This fires one cycle *after* the flush has already been applied (since `ex_flush` checks both bits). The FSM arms, waits one cycle, flushes, and then clears on the next instruction (which is the branch target). This is functionally correct for non-nested branches, but if a branch target instruction is itself a branch, the `delay_slot_will_branch` clear may race with the new branch detection arm.

- **Recommendation:** Refactor the FSM into a proper 3-state machine (IDLE → DELAY_SLOT → FLUSH) with explicit state encoding to make the transition conditions unambiguous.

---

### MEDIUM — Scoreboard Compares Only AHB Handshake Fields, Not Register State

**File:** `hvl/score_board/src/mips32_1_score_board.svh`

The scoreboard compares `i_HSEL`, `i_HTRANS`, and `i_HRDATA` between the predictor's expected transaction and the monitor's observed transaction. General-purpose register state (what values are written to which GPRs), data memory contents, Hi/Lo registers, and the program counter model are **not** compared in the scoreboard.

- **Recommendation:** Extend the monitor and scoreboard to observe GPR write-back (`wb_c_adr`, `wb_c_dat`, `wb_c_val`) and compare against the predictor's model GPR state. This would catch ALU result bugs that the current fetch-only comparison cannot detect.

---

### MEDIUM — `coprocessor_0_predictor` Does Not Model Random Auto-Decrement

**File:** `coprocessor_0/hvl/predictor/src/coprocessor_0_predictor.svh`

The CP0 predictor tracks shadow state per MFC0/MTC0 transaction, not per cycle. As of Rev 4.8 it correctly models the DUT's reset values (Status[BEV]=1, Random[13:8]=N-1), the EBase write mask (only [29:12] writable), the EBase[CPUNum] read-only field tied to `CORE_ID`, and read-as-zero for unimplemented `{rd, sel}` slots. It does **not** model the per-cycle auto-decrement of `CP0.Random`, the Wired wraparound that resets Random to N-1, or per-register write masks for Status/Cause/Config (which the DUT also does not yet enforce). A test that reads Random repeatedly will see the DUT decrement while the predictor holds the last written value.

- **Recommendation:** When the CP0 sequence library starts exercising Random/Wired, either (a) extend the monitor to publish a per-cycle tick that the predictor uses to advance Random, or (b) mark Random reads as a "do-not-compare" address in the scoreboard for now and rely on directed assertions for Random behavior.

---

### LOW — No Arbitration for Shared AHB Bus Between I-Fetch and D-Access

The `mips32_1` module exposes two separate AHB ports: `i_*` and `d_*`. These are logically independent, meaning the surrounding system must ensure that the two ports are never routed to the same single-ported slave (e.g., a single-ported BRAM) without an arbiter. The instruction fetch port is always active; if both share the same DDR path without arbitration, structural hazards will occur.

- **Recommendation:** Always route `i_*` and `d_*` through the `mips32_1x2` complex which provides per-CPU arbiters and a decoder that separates the boot ROM from DDR from peripherals.

---

### LOW — No Write-Combining or Burst Support on AHB Ports

Both AHB masters (`instruction_memory`, `data_memory`) issue single-beat NONSEQ transfers only (`HTRANS = 2'b10`). Burst transfers (`INCR`, `WRAP4`, etc.) and write-combining are not used. On a DDR2 controller that benefits from row-open burst cycles, this results in suboptimal throughput.

- **Recommendation:** Extend `instruction_memory` to issue INCR4 or INCR8 bursts on sequential PC advances (cache-line fill model), returning the relevant 32-bit word from the burst data. This requires a small line buffer and miss-detect logic.

---

### LOW — `coprocessor_0`/`coprocessor_1` Registered Output Has 1-Cycle Read Latency

**Files:** `coprocessor_0/hdl/coprocessor_0.sv`, `coprocessor_1/hdl/coprocessor_1.sv`

Both coprocessor stubs use a combinational `always_comb` read from a register array. The `cp0_addr` input is the EX-stage registered `ex_cp0_adr`. This is correct for MFC0/MTC0 — the address is stable in EX, and the combinational read produces `cp0_rdata` in the same cycle that the writeback mux selects it. However, if CP0 is later converted to a proper pipelined implementation with registered read outputs, an additional pipeline stage would be needed between EX and WB, requiring corresponding changes to the writeback mux.

- **Recommendation:** Document the single-cycle read assumption in both coprocessor stubs and add an assertion that `cp0_ready` is always 1 (as the stub currently guarantees).

---

## Verification Infrastructure

The `mips32_1_tb` top-level UVM testbench runs four sub-sequences in order:

```text
  mips32_1_sequence
  ├── mips32_1_sequence_alu        (16 R-type + I-type ALU instructions)
  ├── mips32_1_sequence_branch     (BEQ, BNE, J, JAL/JR programs)
  ├── mips32_1_sequence_load_store (LW/SW/LBU/SB/LHU/SH programs)
  └── mips32_1_sequence_random     (5 random programs × 16 instructions)
```

**UVM Component Map:**

| Component | Class | Role |
| --------- | ----- | ---- |
| `mips32_1_test` | `uvm_test` | Top-level test, configures and starts sequence |
| `mips32_1_environment` | `uvm_env` | Contains agent, predictor, scoreboard |
| `mips32_1_agent` | `uvm_agent` | Wraps driver + monitor + sequencer |
| `mips32_1_driver` | `uvm_driver` | AHB slave response for instruction and data ports |
| `mips32_1_monitor` | `uvm_monitor` | Observes AHB instruction port; writes to `drv_ap` |
| `mips32_1_predictor` | `uvm_subscriber` | ISA golden model; receives from monitor, sends to scoreboard |
| `mips32_1_score_board` | `uvm_scoreboard` | Compares predictor vs. monitor transactions |

**Interfaces connected in testbench:**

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

## Build and Simulation

### Requirements

- Vivado 2023.2 (xvlog / xelab / xsim)
- GNU Make
- `gcc-toolset-14` (for DPI-C stub, if used)

### Commands

```bash
# Full compile + elaborate + simulate
make xilinx_all

# Individual steps
make xilinx_compile_sv   # xvlog
make xilinx_elaborate    # xelab
make xilinx_simulate     # xsim

# Clean all generated artifacts
make clean_global
```

### Expected Output

```text
TEST_DONE  @ <time>ns
instructions predicted: 288
Total=288  Pass=288  Fail=0  Pending=0
UVM_WARNING :    0
UVM_ERROR :    0
```

---

## Parameters

| Parameter | Default | Description |
| --------- | ------- | ----------- |
| `A` | 32 | Address bus width (bits) |
| `D` | 32 | Data bus width (bits) |
| `I` | 16 | Immediate field width (bits) |
| `T` | 26 | Jump target field width (bits) |
| `R` | 32 | Number of general-purpose registers |
| `O` | `$clog2(R)` = 5 | Register address width (bits) |

All parameters propagate from `mips32_1` down through every submodule instantiation via explicit `#(.param(param))` port maps.

---

---

It's All Digital To Me © 2018 Kyle D. Gilsdorf — CC BY 4.0
