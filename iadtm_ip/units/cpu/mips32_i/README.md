# mips32_i — MIPS32 Integer CPU

**Company:** It's All Digital To Me
**Engineer:** Kyle D. Gilsdorf
**License:** Creative Commons Attribution 4.0 International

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
| 2.5 | 2026-03-30 | Kyle D. Gilsdorf | Comprehensive snake_case pass across all `mips32_i` HDL and HVL (91 files); missing PC interface connections added to testbench |
| 2.6 | 2026-03-30 | Kyle D. Gilsdorf | Memory interface wired: EX-stage pipeline register added, load/store address computed (`GPR[rs] + sign_ext(offset)`), `memory_read`/`memory_write` decoded from opcode, MemToReg mux added to WB bypass, `ex_stall` driven by `memory_stall`; git merge conflict in `data_memory.sv` resolved |
| 2.7 | 2026-03-30 | Kyle D. Gilsdorf | Hazard detection implemented: EX→RD forwarding muxes (`fwd_a/b/h/l_dat`) resolve 1-instruction-distance RAW; write-before-read bypass in `registers.sv` READ_BLOCK resolves 2-instruction-distance RAW and load-use hazards; forwarding applied to ALU operands, memory base address, store data, and JR/JALR jump target |
| 2.8 | 2026-03-30 | Kyle D. Gilsdorf | Branch condition fixed: `rd_branch_zero` computed from forwarded operands (`fwd_a_dat`/`fwd_b_dat`) using per-opcode case (BEQ/BNE/BLEZ/BGTZ/REGIMM); connected to `program_counter.zero`; `ex_flush` driven by `rd_branch && rd_branch_zero` to flush IF/ID on taken branch |
| 2.9 | 2026-04-02 | Claude Code Audit | Design examination completed; identified CRITICAL residual camelCase instance name in alu_add_subtract.sv and HIGH zero-flag precedence bug in ADD instruction; documentation updated with detailed fixes |
| 3.0 | 2026-04-02 | Claude Code Fix | Fixed all 11 residual camelCase instance names in ALU functions; corrected ADD zero-flag computation operator precedence bug; implemented LUI instruction |

---

## Table of Contents

1. [Overview](#overview)
2. [Directory Structure](#directory-structure)
3. [Architecture](#architecture)
   - [Pipeline Stages](#pipeline-stages)
   - [Top-Level Interface](#top-level-interface)
   - [Submodule Hierarchy](#submodule-hierarchy)
4. [Module Descriptions](#module-descriptions)
5. [Supported Instructions](#supported-instructions)
6. [Known Issues and Deficiencies](#known-issues-and-deficiencies)
7. [Verification Infrastructure](#verification-infrastructure)
8. [Parameters](#parameters)

---

## Overview

`mips32_i` is a 5-stage pipelined MIPS32 integer CPU implemented in SystemVerilog. It uses an AHB-Lite bus interface for both instruction fetch and data memory access. The design is intended as an educational reference implementation demonstrating modular RTL construction, pipeline stage separation, and UVM-based verification.

> **Status:** Fully functional for arithmetic/logic/shift/compare/jump instructions including LUI; memory operations and conditional branches require register forwarding logic review (see [Known Issues](#known-issues-and-deficiencies)).

---

## Directory Structure

```text
mips32_i/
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
├── coprocessor_0/               # System Control Coprocessor (CP0) — STUB
│   └── hdl/coprocessor_0.sv
├── coprocessor_1/               # Floating-Point Coprocessor (CP1) — STUB
│   └── hdl/
├── doc/                         # Documentation and waveform scripts
├── inc/                         # File lists
├── syn/                         # Synthesis scripts
└── Makefile
```

---

## Architecture

### Pipeline Stages

The CPU implements a 5-stage pipeline:

```text
 ┌──────────────┐    ┌──────────────┐    ┌──────────────┐    ┌──────────────┐    ┌──────────────┐
 │      IF      │    │      ID      │    │      RD      │    │      EX      │    │      WB      │
 │  Instruction │ →  │  Instruction │ →  │   Register   │ →  │   Execute    │ →  │  Write Back  │
 │    Fetch     │    │    Decode    │    │     Read     │    │    (ALU)     │    │  (bypassed)  │
 └──────────────┘    └──────────────┘    └──────────────┘    └──────────────┘    └──────────────┘
  instruction_memory  instruction_decoder    registers            alu              (combinational
                                                                                   bypass — no WB
                                                                                   pipeline stage)
```

**Pipeline Registers:**

- IF/ID boundary: inside `instruction_decoder` (flops `if_*` → `id_*`)
- ID/RD boundary: inside `registers` (flops `id_*` → `rd_*`)
- EX/WB boundary: **not implemented** — ALU outputs feed directly to register write-back via combinational assigns

**Pipeline Control:**

| Signal | Direction | Description |
| ------ | --------- | ----------- |
| `if_stall` | `instruction_decoder` → `instruction_memory` | Hold IF stage |
| `if_flush` | `instruction_decoder` → `instruction_memory` | Flush IF stage |
| `id_stall` | `registers` → `instruction_decoder` | Hold ID stage (pass-through of `rd_stall`) |
| `id_flush` | `registers` → `instruction_decoder` | Flush ID stage (pass-through of `rd_flush`) |
| `rd_stall` | `memory_stall` → `registers` | Hold RD stage (driven by `ex_stall`) |
| `rd_flush` | external → `registers` | Flush RD stage |
| `ex_stall` | `data_memory.memory_stall` → `registers` | Stall all stages while AHB data transaction is in flight |
| `ex_flush` | **hardcoded `1'b0`** | EX stage flush — branch misprediction flush not yet implemented |

---

### Top-Level Interface

**Module:** `mips32_1`
**File:** `hdl/mips32_1.sv`

```text
                              ┌─────────────────────┐
              clk, rstn  ─── │                     │
                             │      mips32_1        │
     i_HRDATA[31:0]  ─────── │                     │ ── i_HSEL, i_HWRITE
           i_HREADY  ─────── │  (AHB-Lite Instr.)  │ ── i_HTRANS[1:0]
                             │                     │ ── i_HSIZE[2:0]
     d_HRDATA[31:0]  ─────── │                     │ ── i_HPROT[3:0]
           d_HREADY  ─────── │  (AHB-Lite Data)    │ ── i_HADDR[31:0]
                             │                     │ ── i_HWDATA[31:0]
                             │                     │
                             │                     │ ── d_HSEL, d_HWRITE
                             │                     │ ── d_HTRANS[1:0]
                             │                     │ ── d_HSIZE[2:0]
                             │                     │ ── d_HPROT[3:0]
                             │                     │ ── d_HADDR[31:0]
                             │                     │ ── d_HWDATA[31:0]
                             └─────────────────────┘
```

Two independent AHB-Lite interfaces: one for instruction fetch (`i_*`), one for data memory (`d_*`). The CPU is an AHB master on both buses.

---

### Submodule Hierarchy

```text
mips32_1
├── u_instruction_memory      instruction_memory    AHB-Lite instruction fetch FSM
├── u_program_counter         program_counter       PC next-address mux and register
├── u_instruction_decoder     instruction_decoder   MIPS opcode decode + IF/ID pipeline register
├── u_registers               registers             32×32 GPR file + Hi/Lo + ID/RD pipeline register
├── u_alu                     alu                   ALU mux top
│   ├── u_alu_add_subtract    alu_add_subtract      ADD/SUB family
│   ├── u_alu_multiply_divide alu_multiply_divide   MULT/DIV family
│   ├── u_alu_shift           alu_shift             Shift family
│   ├── u_alu_logical         alu_logical           Bitwise logic family
│   ├── u_alu_count           alu_count             CLO/CLZ
│   └── u_alu_compare         alu_compare           SLT family
├── u_data_memory             data_memory           AHB-Lite load/store FSM
└── u_coprocessor_0           coprocessor_0         System Control CP0 — STUB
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

System Control Coprocessor. **Entirely stubbed.** The file contains only commented-out pseudocode. No exception handling, TLB, Status/Cause registers, or interrupt support exists.

---

## Supported Instructions

### Fully Implemented

| Category | Instructions |
| -------- | ------------ |
| Arithmetic | ADD, ADDU, ADDI, ADDIU, SUB, SUBU |
| Immediate | LUI |
| Logical | AND, ANDI, OR, ORI, XOR, XORI, NOR |
| Shift | SLL, SLLV, SRL, SRLV, SRA, SRAV |
| Multiply / Divide | MULT, MULTU, DIV, DIVU, MUL |
| Hi/Lo Move | MFHI, MFLO, MTHI, MTLO |
| Compare (Set) | SLT, SLTU, SLTI, SLTIU |
| Count | CLO, CLZ |
| Jump (unconditional) | J, JAL, JR, JALR |

### Partially Implemented / Stubbed

| Category | Instructions | Status |
| -------- | ------------ | ------ |
| Multiply-Accumulate | MADD, MADDU, MSUB, MSUBU | Decoded; outputs zeroed |
| Load | LB, LBU, LH, LHU, LW, LWL, LWR, LL | `data_memory` FSM present; address/control not wired from top |
| Store | SB, SH, SW, SWL, SWR, SC | `data_memory` FSM present; address/control not wired from top |
| Branch (conditional) | BEQ, BNE, BLEZ, BGTZ, BGEZ, BLTZ, BGEZAL, BLTZAL | Decoded; `zero` input hardcoded to 0 |

### Not Implemented

| Category | Instructions | Notes |
| -------- | ------------ | ----- |
| Coprocessor | MFC0, MTC0, ERET, SYSCALL, BREAK | CP0 is a stub |
| Floating Point | All COP1 instructions | CP1 not instantiated |
| Traps | TEQ, TNE, TGE, TGEU, TLT, TLTU | No trap/exception infrastructure |

---

## Known Issues and Deficiencies

### ~~CRITICAL — Residual CamelCase Instance Names in ALU~~ — Fixed Rev 3.0

**File:** `alu/hdl/alu_add_subtract.sv, alu_compare.sv, alu_count.sv, alu_logical.sv, alu_multiply_divide.sv, alu_shift.sv`

All 11 residual camelCase module instance names have been corrected to snake_case:

- `u_FixedPointAddSubtract` → `u_fixed_point_add_subtract` (alu_add_subtract.sv:264)
- `u_FixedPointCompare` → `u_fixed_point_compare` (alu_compare.sv:213)
- `u_FixedPointCountLeadingzeros` → `u_fixed_point_count_leading_zeros` (alu_count.sv:157)
- `u_FixedPointCountLeadingOnes` → `u_fixed_point_count_leading_ones` (alu_count.sv:172)
- `u_BitWiseAND` → `u_bit_wise_and` (alu_logical.sv:249)
- `u_BitWiseNOR` → `u_bit_wise_nor` (alu_logical.sv:267)
- `u_BitWiseOR` → `u_bit_wise_or` (alu_logical.sv:285)
- `u_BitWiseXOR` → `u_bit_wise_xor` (alu_logical.sv:303)
- `u_FixedPointMultiply` → `u_fixed_point_multiply` (alu_multiply_divide.sv:291)
- `u_FixedPointDivide` → `u_fixed_point_divide` (alu_multiply_divide.sv:309)
- `u_FixedPointShiftRotate` → `u_fixed_point_shift_rotate` (alu_shift.sv:227)

---

### ~~BLOCKER — Unresolved Git Merge Conflict~~ — Fixed Rev 2.6

**File:** `data_memory/hdl/data_memory.sv`

Conflict markers removed. The two sides differed only in comment capitalization.

---

### ~~CRITICAL — Memory Interface Stubbed in Top Level~~ — Fixed Rev 2.6

**File:** `hdl/mips32_1.sv`

The RD-stage opcode is decoded combinatorially to produce `memory_read` and `memory_write` enables. The effective address `GPR[rs] + sign_extend(offset)` is computed from `rd_a_dat` and `rd_immediate`. An EX-stage pipeline register (`ex_mem_*`) captures these values one cycle later, aligned with the ALU's `ex_c_*` outputs. The memory interface is now driven from those registers. The pipeline stalls (`ex_stall = memory_stall`) while the AHB transaction is in flight.

---

### ~~CRITICAL — WriteBack Stage Not Implemented~~ — Partially Fixed Rev 2.6

**File:** `hdl/mips32_1.sv`

A MemToReg mux is now implemented in the WB bypass assigns:

```systemverilog
assign wb_c_adr = ex_mem_read ? ex_mem_c_adr     : ex_c_adr;
assign wb_c_dat = ex_mem_read ? memory_read_data  : ex_c_dat;
assign wb_c_val = ex_mem_read | ex_c_val;
```

Load instructions now write `memory_read_data` to the destination register (`rt`). A fully registered WB stage is still absent. `wb_c_sel` remains `4'hF` (full-word); sub-word byte-enable selection for LB/LH is a remaining TODO.

---

### ~~CRITICAL — No Hazard Detection Logic~~ — Fixed Rev 2.7

**Files:** `hdl/mips32_1.sv`, `registers/hdl/registers.sv`

Two forwarding paths now cover the full 2-instruction RAW hazard window:

**EX→RD forwarding** (1-instruction distance) — `mips32_1.sv`:

```systemverilog
assign ex_fwd_a  = ex_c_val && (ex_c_adr != {O{1'b0}}) && (ex_c_adr == rd_a_adr);
assign ex_fwd_b  = ex_c_val && (ex_c_adr != {O{1'b0}}) && (ex_c_adr == rd_b_adr);
assign fwd_a_dat = ex_fwd_a ? ex_c_dat : rd_a_dat;
assign fwd_b_dat = ex_fwd_b ? ex_c_dat : rd_b_dat;
```

`fwd_a/b_dat` (and `fwd_h/l_dat` for Hi/Lo) are wired to the ALU, the memory effective-address adder, the store-data register, and the JR/JALR jump-target input.

**Write-before-read bypass** (2-instruction distance) — `registers.sv` READ_BLOCK:

```systemverilog
rd_a_dat <= (wb_c_val && (wb_c_adr != {O{1'b0}}) && (wb_c_adr == id_a_adr))
            ? wb_c_dat : registers[id_a_adr];
```

When the WB stage writes a register at the same clock edge that a new instruction reads it, the bypass returns `wb_c_dat` directly, avoiding the read-before-write ordering issue of the synchronous register file. This also handles load-use hazards (the memory stall holds the pipeline until `memory_read_data` is valid; the bypass then forwards it on the same edge the dependent instruction reads the register file).

---

### ~~CRITICAL — Branch Condition Hardcoded to Zero~~ — Fixed Rev 2.8

**File:** `hdl/mips32_1.sv`

`rd_branch_zero` is now computed combinationally in the RD stage using forwarded operands and a per-opcode case statement:

```systemverilog
always_comb begin
    case (Op_t'(rd_instruction[31:26]))
        BEQ,  BEQL:  rd_branch_zero = (fwd_a_dat == fwd_b_dat);
        BNE,  BNEL:  rd_branch_zero = (fwd_a_dat != fwd_b_dat);
        BLEZ, BLEZL: rd_branch_zero = ($signed(fwd_a_dat) <= 0);
        BGTZ, BGTZL: rd_branch_zero = ($signed(fwd_a_dat) >  0);
        REGIMM:      rd_branch_zero = rd_instruction[16] ? ($signed(fwd_a_dat) >= 0)
                                                          : ($signed(fwd_a_dat) <  0);
        default:     rd_branch_zero = 1'b0;
    endcase
end
```

`rd_instruction[16]` (the LSB of the `rt` field) selects BGEZ-family (1) vs BLTZ-family (0) for all REGIMM variants. Forwarded operands are used so a RAW hazard on a branch source register does not corrupt the comparison.

`program_counter.zero` is now connected to `rd_branch_zero` instead of `1'b0`.

`ex_flush` is now driven by `rd_branch && rd_branch_zero`, which flushes the instructions in IF and ID for one cycle whenever a branch is taken, discarding the speculatively-fetched wrong-path instructions.

**Remaining limitation:** Branch delay slots are not implemented (see [No Branch Delay Slot](#medium--no-branch-delay-slot)). The instruction immediately following a branch or jump is flushed rather than executed.

---

### ~~HIGH — Zero Flag Bug in `alu_add_subtract`~~ — Fixed Rev 3.0

**File:** `alu/hdl/alu_add_subtract.sv:109`

The ADD instruction zero-flag computation had an operator precedence bug:

**Original code:**
```systemverilog
{gpr_o_val, gpr_z_val} = {1'(co), 1'(|gpr_c_dat == 1'b0)};
```

**Issue:** `|gpr_c_dat == 1'b0` is parsed as `|(gpr_c_dat == 1'b0)` due to comparison having higher precedence than bitwise OR. The comparison coerces the 32-bit operand to 1 bit before the OR, failing to correctly detect all-zero results.

**Fixed code:**
```systemverilog
{gpr_o_val, gpr_z_val} = {1'(co), ~|gpr_c_dat};
```

Uses NOR reduction to properly detect when all bits are zero. This matches the correct implementations in ADDI, ADDIU, ADDU, SUB, and SUBU.

### HIGH — MADD/MADDU/MSUB/MSUBU Stubbed

**File:** `alu/hdl/alu_multiply_divide.sv`

Multiply-accumulate instructions are decoded but produce all-zero outputs. These MIPS32 SPECIAL2 instructions accumulate a 64-bit product into Hi:Lo and are commonly used in DSP-style inner loops.

---

### HIGH — `coprocessor_0` Entirely Stubbed

**File:** `coprocessor_0/hdl/coprocessor_0.sv`

The entire module body is commented-out pseudocode. There is no:

- Status, Cause, or EPC register
- Exception/interrupt vector dispatch
- SYSCALL / BREAK handling
- TLB management
- Hardware interrupt inputs

Without CP0 the processor cannot handle any exceptions and cannot support privileged software.

---

### ~~MEDIUM — LUI Not Decoded~~ — Fixed Rev 3.0

`LUI` (Load Upper Immediate) instruction has been implemented in `alu_unsorted.sv`. The ALU now correctly loads the 16-bit immediate value into bits [31:16] and zeros bits [15:0], placing the result in the destination register.

**Implementation:**
```systemverilog
ALUOut <= {immediate[15:0], {16{1'b0}}};
```

---

### MEDIUM — No Branch Delay Slot

MIPS32 architecture requires that the instruction immediately following every branch or jump (the "delay slot") is always executed before the branch takes effect. This implementation does not model delay slots — the instruction after a branch is flushed rather than executed.

---

## Verification Infrastructure

The testbench (`hvl/mips32_1_tb.sv`) instantiates the DUT and connects seven UVM virtual interfaces:

| Interface | Variable | Mode | Purpose |
| --------- | -------- | ---- | ------- |
| `mips32_1_interface` | `mips_intf` | Active | Drives reset; top-level stimulus |
| `alu_interface` | `alu_intf` | Passive | Observes ALU EX-stage signals |
| `program_counter_interface` | `pc_intf` | Passive | Observes PC internals |
| `instruction_decoder_interface` | `idec_intf` | Passive | Observes ID pipeline register |
| `registers_interface` | `reg_intf` | Passive | Observes register reads/writes |
| `data_memory_interface` | `datamem_intf` | Active | AHB slave response for data memory |
| `instruction_memory_interface` | `instrmem_intf` | Active | AHB slave response for instruction memory |

Each submodule also has a standalone UVM testbench for unit-level testing (`alu/hvl/alu_tb.sv`, `program_counter/hvl/program_counter_tb.sv`, etc.).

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

All parameters propagate from `mips32_1` down through every submodule instantiation.
