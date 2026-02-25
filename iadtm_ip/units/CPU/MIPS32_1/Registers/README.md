# Registers — MIPS32 General Purpose Register File

## Overview

The **Registers** module implements the MIPS32 General Purpose Register (GPR) file with an integrated ID→RD pipeline register stage. It provides the core register-read and register-write infrastructure for the MIPS32\_1 processor pipeline.

### Key Capabilities

| Feature | Description |
|---|---|
| **GPR File** | 32 × 32-bit general purpose registers (`$zero`–`$ra`) |
| **Hi/Lo Registers** | Two 32-bit special purpose registers for multiply/divide results |
| **R0 Protection** | Architectural guarantee: `$zero` (R0) always reads as zero |
| **Triple-Port Read** | Three simultaneous read ports (A, B, C) for rs, rt, rd operands |
| **Byte-Select Write** | Per-byte write enables via `wb_c_sel[3:0]` |
| **Pipeline Stage** | ID→RD pipeline register for decoded instruction fields |
| **Stall Support** | `rd_Stall` freezes all outputs and blocks write-back |
| **Flush Support** | `rd_Flush` invalidates pipeline register outputs (overrides stall) |

---

## Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `D` | 32 | Data path width in bits |
| `A` | 32 | Address width in bits |
| `I` | 16 | Immediate field width in bits |
| `T` | 26 | Target field width in bits |
| `R` | 32 | Number of GPR registers |
| `O` | `$clog2(R)` = 5 | GPR address width in bits |

---

## Port Map

### Global Signals

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `clk` | Input | 1 | System clock |
| `rstn` | Input | 1 | Active-low asynchronous reset |

### Pipeline Control

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `rd_Stall` | Input | 1 | Stall from downstream — freezes all registered outputs and blocks writes |
| `rd_Flush` | Input | 1 | Flush from downstream — clears pipeline registers (overrides stall) |
| `id_Stall` | Output | 1 | Stall passthrough to upstream (`= rd_Stall`) |
| `id_Flush` | Output | 1 | Flush passthrough to upstream (`= rd_Flush`) |

### Decoded Instruction Inputs (from ID Stage)

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `id_Instruction` | Input | D | Instruction word |
| `id_InstructionValid` | Input | 1 | Instruction valid flag |
| `id_a_adr` | Input | O | GPR A read address (rs) |
| `id_b_adr` | Input | O | GPR B read address (rt) |
| `id_c_adr` | Input | O | GPR C read address (rd) |
| `id_Immediate` | Input | I | Sign-extended immediate field |
| `id_ProgramCounter` | Input | A | Program counter value |
| `id_Zero` | Input | 1 | Instruction-is-zero flag |
| `id_Jump` | Input | 1 | Jump instruction flag |
| `id_Target` | Input | T | Jump target address field |
| `id_Branch` | Input | 1 | Branch instruction flag |

### Pipeline Register Outputs (to RD/EX Stage)

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `rd_Instruction` | Output | D | Latched instruction word |
| `rd_InstructionValid` | Output | 1 | Latched valid flag |
| `rd_a_adr` | Output | O | Latched GPR A address |
| `rd_b_adr` | Output | O | Latched GPR B address |
| `rd_c_adr` | Output | O | Latched GPR C address |
| `rd_Immediate` | Output | I | Latched immediate value |
| `rd_ProgramCounter` | Output | A | Latched program counter |
| `rd_Zero` | Output | 1 | Latched zero flag |
| `rd_Jump` | Output | 1 | Latched jump flag |
| `rd_Target` | Output | T | Latched target address |
| `rd_Branch` | Output | 1 | Latched branch flag |

### Register Read Outputs

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `rd_a_dat` | Output | D | GPR A data (`registers[id_a_adr]`) |
| `rd_b_dat` | Output | D | GPR B data (`registers[id_b_adr]`) |
| `rd_c_dat` | Output | D | GPR C data (`registers[id_c_adr]`) |
| `rd_h_dat` | Output | D | Hi register data |
| `rd_l_dat` | Output | D | Lo register data |

### Write-Back Inputs (from WB Stage)

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `wb_c_adr` | Input | O | GPR destination address |
| `wb_c_dat` | Input | D | GPR write data |
| `wb_c_val` | Input | 1 | GPR write enable |
| `wb_c_sel` | Input | 4 | Byte-lane select: bit 0 → `[7:0]`, bit 1 → `[15:8]`, bit 2 → `[23:16]`, bit 3 → `[31:24]` |
| `wb_h_dat` | Input | D | Hi register write data |
| `wb_h_val` | Input | 1 | Hi register write enable |
| `wb_l_dat` | Input | D | Lo register write data |
| `wb_l_val` | Input | 1 | Lo register write enable |

---

## Internal Architecture

```mermaid
block-beta
    columns 3

    block:inputs:1
        columns 1
        rd_Stall["rd_Stall"]
        rd_Flush["rd_Flush"]
        space
        id_Instruction["id_Instruction"]
        id_InstructionValid["id_InstructionValid"]
        id_a_adr["id_a_adr"]
        id_b_adr["id_b_adr"]
        id_c_adr["id_c_adr"]
        id_Immediate["id_Immediate"]
        id_ProgramCounter["id_ProgramCounter"]
        id_Zero["id_Zero"]
        id_Jump["id_Jump"]
        id_Target["id_Target"]
        id_Branch["id_Branch"]
        space
        wb_c_adr["wb_c_adr"]
        wb_c_dat["wb_c_dat"]
        wb_c_val["wb_c_val"]
        wb_c_sel["wb_c_sel"]
        wb_h_dat["wb_h_dat"]
        wb_h_val["wb_h_val"]
        wb_l_dat["wb_l_dat"]
        wb_l_val["wb_l_val"]
    end

    block:module["Registers Module"]:1
        columns 1
        COMB["Combinational\nid_Stall = rd_Stall\nid_Flush = rd_Flush"]
        PIPE["PIPELINE REGS\n(Sync Reset + Flush)\nif ~rstn||Flush → clear\nelif ~Stall → latch id→rd"]
        GPR["GPR FILE\nregisters 32 x D\n(Async Reset)\n3-port read · byte-sel write\nR0 write-lock"]
        HILO["Hi / Lo Registers\n(Async Reset)"]
    end

    block:outputs:1
        columns 1
        id_Stall_o["id_Stall"]
        id_Flush_o["id_Flush"]
        space
        rd_Instruction_o["rd_Instruction"]
        rd_InstructionValid_o["rd_InstructionValid"]
        rd_a_adr_o["rd_a_adr"]
        rd_b_adr_o["rd_b_adr"]
        rd_c_adr_o["rd_c_adr"]
        rd_Immediate_o["rd_Immediate"]
        rd_ProgramCounter_o["rd_ProgramCounter"]
        rd_Zero_o["rd_Zero"]
        rd_Jump_o["rd_Jump"]
        rd_Target_o["rd_Target"]
        rd_Branch_o["rd_Branch"]
        space
        rd_a_dat_o["rd_a_dat"]
        rd_b_dat_o["rd_b_dat"]
        rd_c_dat_o["rd_c_dat"]
        rd_h_dat_o["rd_h_dat"]
        rd_l_dat_o["rd_l_dat"]
    end

    rd_Stall --> COMB
    rd_Flush --> COMB
    COMB --> id_Stall_o
    COMB --> id_Flush_o

    id_Instruction --> PIPE
    id_InstructionValid --> PIPE
    id_a_adr --> PIPE
    id_b_adr --> PIPE
    id_c_adr --> PIPE
    id_Immediate --> PIPE
    id_ProgramCounter --> PIPE
    id_Zero --> PIPE
    id_Jump --> PIPE
    id_Target --> PIPE
    id_Branch --> PIPE

    PIPE --> rd_Instruction_o
    PIPE --> rd_InstructionValid_o
    PIPE --> rd_a_adr_o
    PIPE --> rd_b_adr_o
    PIPE --> rd_c_adr_o
    PIPE --> rd_Immediate_o
    PIPE --> rd_ProgramCounter_o
    PIPE --> rd_Zero_o
    PIPE --> rd_Jump_o
    PIPE --> rd_Target_o
    PIPE --> rd_Branch_o

    id_a_adr --> GPR
    id_b_adr --> GPR
    id_c_adr --> GPR
    wb_c_adr --> GPR
    wb_c_dat --> GPR
    wb_c_val --> GPR
    wb_c_sel --> GPR

    GPR --> rd_a_dat_o
    GPR --> rd_b_dat_o
    GPR --> rd_c_dat_o

    wb_h_dat --> HILO
    wb_h_val --> HILO
    wb_l_dat --> HILO
    wb_l_val --> HILO

    HILO --> rd_h_dat_o
    HILO --> rd_l_dat_o

    style module fill:#1a1a2e,stroke:#e94560,color:#eee
    style PIPE fill:#16213e,stroke:#0f3460,color:#eee
    style GPR fill:#16213e,stroke:#0f3460,color:#eee
    style HILO fill:#16213e,stroke:#0f3460,color:#eee
    style COMB fill:#16213e,stroke:#0f3460,color:#eee
```

### Functional Blocks

| Block | Reset Style | Description |
|-------|-------------|-------------|
| **Pipeline Registers** | Synchronous + Flush | Latches `id_*` → `rd_*` on `posedge clk` unless stalled. Flush and reset both clear all outputs to zero. Flush overrides stall. |
| **READ\_BLOCK** | Asynchronous | Reads `registers[id_{a,b,c}_adr]`, `h`, `l` on `posedge clk` unless stalled. Outputs hold previous value during stall. |
| **WRITE\_BLOCK** | Asynchronous | Writes `registers[wb_c_adr]` with byte-select when `wb_c_val & ~rd_Stall & wb_c_adr≠0`. Also writes `h`/`l` when `wb_{h,l}_val & ~rd_Stall`. |
| **Combinational** | N/A | `id_Stall = rd_Stall`, `id_Flush = rd_Flush` passthrough. |

### Read-Before-Write Semantics

When a read and a write target the same register in the same clock cycle, the read returns the **old** value (before the write). This matches non-blocking assignment semantics. Data forwarding is handled externally by the hazard detection unit.

---

## Bug Fixes Applied

| # | Bug Description | Fix Applied |
|---|----------------|-------------|
| 1 | Hi/Lo registers (`h`, `l`) were not reset in `WRITE_BLOCK` — remained undefined (`X`) until first written | Added `h <= {D{1'b0}}; l <= {D{1'b0}};` to the reset branch of `WRITE_BLOCK` |
| 2 | Pipeline registers ignored `rd_Flush` — stale/invalid instructions survived a flush signal | Changed pipeline register guard from `if (~rstn)` to `if (~rstn \|\| rd_Flush)` so flush clears all pipeline outputs and overrides stall |

---

## UVM Verification Environment

### Architecture

```mermaid
block-beta
    columns 1

    block:test["Registers_Test"]
        columns 1

        block:env["Registers_Environment"]
            columns 2

            block:agent["Registers_Agent"]:1
                columns 2
                SQR["Sequencer\n(reg_sqr)"]:1
                DRV["Driver\ndrive_inputs()"]:1
                MON["Monitor\nmonitor_inputs() → drv_ap\nmonitor_outputs() → mon_ap"]:2
            end

            space:1

            block:pred["Registers_Predictor\n(Golden Model)\n• registers 32\n• h, l\n• pipeline state"]:1
            end

            block:sb["Registers_ScoreBoard\nexpected vs. actual\ncompare all 18 outputs\nqueue-based matching"]:1
            end

        end
    end

    SQR --> DRV
    MON -- "drv_ap" --> pred
    pred -- "expected_port" --> sb
    MON -- "mon_ap\n(actual)" --> sb

    style test fill:#0d1117,stroke:#58a6ff,color:#c9d1d9
    style env fill:#161b22,stroke:#58a6ff,color:#c9d1d9
    style agent fill:#1a1a2e,stroke:#e94560,color:#eee
    style pred fill:#16213e,stroke:#0f3460,color:#eee
    style sb fill:#16213e,stroke:#0f3460,color:#eee
    style SQR fill:#233554,stroke:#0f3460,color:#eee
    style DRV fill:#233554,stroke:#0f3460,color:#eee
    style MON fill:#233554,stroke:#0f3460,color:#eee
```

### Predictor (Golden Model)

The `Registers_Predictor` maintains a cycle-accurate behavioral model:

- **Internal State**: `registers[32]`, `h`, `l`, 11 pipeline register values, 5 read data values
- **Execution Order**:
  1. Compute combinational outputs (`id_Stall`, `id_Flush`)
  2. Update pipeline registers (flush → clear; no stall → latch; stall → hold)
  3. Update read data (no stall → read from register file; stall → hold)
  4. Set expected output fields
  5. Apply write-back to state (for next cycle)
- **Key Property**: Reads use current state *before* writes — matching RTL non-blocking semantics

### Verification Sequences

| Sequence | Description |
|----------|-------------|
| `GPRWriteRead` | Writes unique data to GPR registers 1–31 via byte-select, reads back via all three ports. Tests simultaneous read/write (read-before-write). |
| `HiLoWriteRead` | Writes and reads Hi/Lo registers independently and simultaneously. Tests concurrent GPR + Hi/Lo writes. |
| `RegisterZero` | Attempts to write R0 with various patterns — verifies it always reads as zero. Tests byte-select and full-word writes to R0. |
| `ByteSelect` | Exercises individual byte-lane writes (`wb_c_sel`). Verifies partial register updates preserve unwritten bytes. Tests no-enable writes (`sel=0`). |
| `Pipeline` | Sends complete decoded instruction patterns (add, branch, jump, NOP, max-width). Verifies all 11 pipeline register fields pass through correctly. |
| `StallFlush` | Tests stall holding behavior (outputs freeze, writes blocked), flush clearing behavior (pipeline zeroed), and flush-overrides-stall priority. |
| `Random` | 200 fully randomized transactions with default constraints (no stall/flush/write-back by default). |

---

## Design Notes

| Topic | Note |
|-------|------|
| **No Write-Through** | No forwarding from write-back to read ports. Hazard detection and data forwarding are handled by external pipeline logic. |
| **Write Gating** | Write-back operations are blocked during `rd_Stall`. This freezes the entire module during a stall. |
| **Byte-Select Width** | `wb_c_sel[3:0]` and byte-lane ranges (`[7:0]`, `[15:8]`, etc.) are hardcoded for 32-bit (D=32). This is correct for MIPS32 but would need generalization for other data widths. |
| **Mixed Reset Styles** | Pipeline registers use synchronous reset; READ\_BLOCK and WRITE\_BLOCK use asynchronous reset. Both are valid; the pipeline block is purely speed-path while the register file uses async reset for reliable initialization. |

---

## Directory Structure

```
Registers/
├── README.md
├── hdl/
│   └── Registers.sv                           # RTL: GPR file + pipeline registers
├── hvl/
│   ├── Registers_hvl_pkg.sv                    # UVM package (compilation unit)
│   ├── Registers_tb.sv                         # Testbench top module
│   ├── Agent/src/
│   │   └── Registers_Agent.svh                 # UVM Agent (sequencer + driver + monitor)
│   ├── Config/src/
│   │   └── Registers_Config.svh                # Configuration object
│   ├── Driver/src/
│   │   └── Registers_Driver.svh                # UVM Driver (drives 21 input signals)
│   ├── Environment/src/
│   │   └── Registers_Environment.svh           # UVM Environment (agent + predictor + SB)
│   ├── Interface/src/
│   │   └── Registers_Interface.sv              # SystemVerilog interface with tasks
│   ├── Monitor/src/
│   │   └── Registers_Monitor.svh               # UVM Monitor (input + output capture)
│   ├── Predictor/src/
│   │   └── Registers_Predictor.svh             # Stateful golden model
│   ├── RAL/
│   │   ├── GeneralPurposeRegister.svh          # UVM RAL register model (scaffold)
│   │   ├── GeneralPurposeRegisterAdapter.svh   # UVM RAL adapter (scaffold)
│   │   └── GeneralPurposeRegisterBlock.svh     # UVM RAL block (scaffold)
│   ├── ScoreBoard/src/
│   │   └── Registers_ScoreBoard.svh            # Queue-based scoreboard (18 output fields)
│   ├── Sequence/src/
│   │   ├── Registers_Sequence.svh              # Main sequence (includes all sub-sequences)
│   │   ├── Registers_Sequence_ByteSelect.svh   # Byte-lane write tests
│   │   ├── Registers_Sequence_GPRWriteRead.svh # GPR write/read verification
│   │   ├── Registers_Sequence_HiLoWriteRead.svh# Hi/Lo register tests
│   │   ├── Registers_Sequence_Pipeline.svh     # Pipeline passthrough tests
│   │   ├── Registers_Sequence_Random.svh       # Random stimulus (200 transactions)
│   │   ├── Registers_Sequence_RegisterZero.svh # R0 write-protection tests
│   │   └── Registers_Sequence_StallFlush.svh   # Stall/flush behavior tests
│   ├── SequenceItems/src/
│   │   └── Registers_SequenceItem.svh          # Transaction (21 inputs + 18 outputs)
│   ├── Sequencer/src/
│   │   └── Registers_Sequencer.svh             # Sequencer typedef
│   └── Test/src/
│       └── Registers_Test.svh                  # UVM Test
└── inc/
    └── Registers_filelist.mk                   # Build file list (HDL + HVL)
```
