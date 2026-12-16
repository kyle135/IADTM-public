# registers — MIPS32 General Purpose Register File

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

## Overview

The **registers** module implements the MIPS32 General Purpose Register (GPR) file with an integrated ID→RD pipeline register stage. It provides the core register-read and register-write infrastructure for the MIPS32\_1 processor pipeline.

### Key Capabilities

| Feature | Description |
|---|---|
| **GPR File** | 32 × 32-bit general purpose registers (`$zero`–`$ra`) |
| **Hi/Lo registers** | Two 32-bit special purpose registers for multiply/divide results |
| **R0 Protection** | Architectural guarantee: `$zero` (R0) always reads as zero |
| **Triple-Port Read** | Three simultaneous read ports (A, B, C) for rs, rt, rd operands |
| **Byte-Select Write** | Per-byte write enables via `wb_c_sel[3:0]` |
| **Pipeline Stage** | ID→RD pipeline register for decoded instruction fields |
| **Stall Support** | `rd_stall` holds the pipeline register; write-back still happens, and the operands are re-read every cycle so a held instruction sees writes made while it waits |
| **Flush Support** | `rd_flush` invalidates pipeline register outputs (overrides stall) |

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
| `SETS` | 1 | Shadow register sets: 1, 2 or 4 (MIPS32 Release 2, FEAT-051 step 4). The file holds `SETS` × `R` registers, entry {set, register}, so set 0 is entries 0..R-1 |

---

## Port Map

### Global Signals

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `clk` | Input | 1 | System clock |
| `rst_n` | Input | 1 | Active-low asynchronous reset |

### Pipeline Control

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `rd_stall` | Input | 1 | Stall from downstream — freezes all registered outputs and blocks writes |
| `rd_flush` | Input | 1 | Flush from downstream — clears pipeline registers (overrides stall) |
| `id_stall` | Output | 1 | Stall passthrough to upstream (`= rd_stall`) |
| `id_flush` | Output | 1 | Flush passthrough to upstream (`= rd_flush`) |

### Decoded instruction Inputs (from ID Stage)

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `id_instruction` | Input | D | instruction word |
| `id_instruction_valid` | Input | 1 | instruction valid flag |
| `id_a_adr` | Input | O | GPR A read address (rs) |
| `id_b_adr` | Input | O | GPR B read address (rt) |
| `id_c_adr` | Input | O | GPR C read address (rd) |
| `id_immediate` | Input | I | Sign-extended immediate field |
| `id_program_counter` | Input | A | Program counter value |
| `id_zero` | Input | 1 | instruction-is-zero flag |
| `id_jump` | Input | 1 | jump instruction flag |
| `id_target` | Input | T | jump target address field |
| `id_branch` | Input | 1 | branch instruction flag |

### Pipeline Register Outputs (to RD/EX Stage)

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `rd_instruction` | Output | D | Latched instruction word |
| `rd_instruction_valid` | Output | 1 | Latched valid flag |
| `rd_a_adr` | Output | O | Latched GPR A address |
| `rd_b_adr` | Output | O | Latched GPR B address |
| `rd_c_adr` | Output | O | Latched GPR C address |
| `rd_immediate` | Output | I | Latched immediate value |
| `rd_program_counter` | Output | A | Latched program counter |
| `rd_zero` | Output | 1 | Latched zero flag |
| `rd_jump` | Output | 1 | Latched jump flag |
| `rd_target` | Output | T | Latched target address |
| `rd_branch` | Output | 1 | Latched branch flag |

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

### Shadow Register Sets

With `SETS = 1` the set inputs are ignored and `ss_dat` reads 0; tie them to 0.

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `rd_set` | Input | 2 | Set the three operand reads use (SRSCtl.CSS) |
| `wb_c_set` | Input | 2 | Set the GPR C write goes to (SRSCtl.PSS for WRPGPR, else CSS) |
| `ss_set` | Input | 2 | Set of the fourth read (SRSCtl.PSS) |
| `ss_adr` | Input | O | Register of the fourth read (RDPGPR's rt, from EX) |
| `ss_dat` | Output | D | Fourth read, combinational: GPR[`ss_set`][`ss_adr`] |

---

## Internal Architecture

```mermaid
block-beta
    columns 3

    block:inputs:1
        columns 1
        rd_stall["rd_stall"]
        rd_flush["rd_flush"]
        space
        id_instruction["id_instruction"]
        id_instruction_valid["id_instruction_valid"]
        id_a_adr["id_a_adr"]
        id_b_adr["id_b_adr"]
        id_c_adr["id_c_adr"]
        id_immediate["id_immediate"]
        id_program_counter["id_program_counter"]
        id_zero["id_zero"]
        id_jump["id_jump"]
        id_target["id_target"]
        id_branch["id_branch"]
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

    block:module["registers Module"]:1
        columns 1
        COMB["Combinational\nid_stall = rd_stall\nid_flush = rd_flush"]
        PIPE["PIPELINE REGS\n(Sync Reset + Flush)\nif ~rst_n||Flush → clear\nelif ~Stall → latch id→rd"]
        GPR["GPR FILE\nregisters 32 x D\n(Async Reset)\n3-port read · byte-sel write\nR0 write-lock"]
        HILO["Hi / Lo registers\n(Async Reset)"]
    end

    block:outputs:1
        columns 1
        id_stall_o["id_stall"]
        id_flush_o["id_flush"]
        space
        rd_instruction_o["rd_instruction"]
        rd_instruction_valid_o["rd_instruction_valid"]
        rd_a_adr_o["rd_a_adr"]
        rd_b_adr_o["rd_b_adr"]
        rd_c_adr_o["rd_c_adr"]
        rd_immediate_o["rd_immediate"]
        rd_program_counter_o["rd_program_counter"]
        rd_zero_o["rd_zero"]
        rd_jump_o["rd_jump"]
        rd_target_o["rd_target"]
        rd_branch_o["rd_branch"]
        space
        rd_a_dat_o["rd_a_dat"]
        rd_b_dat_o["rd_b_dat"]
        rd_c_dat_o["rd_c_dat"]
        rd_h_dat_o["rd_h_dat"]
        rd_l_dat_o["rd_l_dat"]
    end

    rd_stall --> COMB
    rd_flush --> COMB
    COMB --> id_stall_o
    COMB --> id_flush_o

    id_instruction --> PIPE
    id_instruction_valid --> PIPE
    id_a_adr --> PIPE
    id_b_adr --> PIPE
    id_c_adr --> PIPE
    id_immediate --> PIPE
    id_program_counter --> PIPE
    id_zero --> PIPE
    id_jump --> PIPE
    id_target --> PIPE
    id_branch --> PIPE

    PIPE --> rd_instruction_o
    PIPE --> rd_instruction_valid_o
    PIPE --> rd_a_adr_o
    PIPE --> rd_b_adr_o
    PIPE --> rd_c_adr_o
    PIPE --> rd_immediate_o
    PIPE --> rd_program_counter_o
    PIPE --> rd_zero_o
    PIPE --> rd_jump_o
    PIPE --> rd_target_o
    PIPE --> rd_branch_o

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
| **Pipeline registers** | Synchronous + Flush | Latches `id_*` → `rd_*` on `posedge clk` unless stalled. Flush and reset both clear all outputs to zero. Flush overrides stall. |
| **READ\_BLOCK** | Asynchronous | Every `posedge clk` reads the GPRs at the ID addresses (the RD addresses while stalled) and `h`, `l`, taking `wb_c_dat`/`wb_h_dat`/`wb_l_dat` instead when the same register is written that edge (write-before-read bypass). |
| **WRITE\_BLOCK** | Asynchronous | Writes `registers[wb_c_adr]` with byte-select when `wb_c_val & wb_c_adr≠0`, and `h`/`l` when `wb_{h,l}_val`, whether or not RD is stalled. Under `XILINX_ISE` the GPRs are four byte-lane arrays with no reset so XST builds LUT RAM (zero after configuration). |
| **Combinational** | N/A | `id_stall = rd_stall`, `id_flush = rd_flush` passthrough. |

### Write-Before-Read Semantics

When a read and a write target the same register on the same clock edge, the read returns the **new** value: READ\_BLOCK forwards `wb_c_dat` (`wb_h_dat`, `wb_l_dat`) itself. With shadow sets it does so only when `wb_c_set` equals `rd_set`: a write into another set is a different register. `mips32_1` adds EX→RD and WB→RD forwarding in front of the ALU for results produced while the instruction is already in RD.

---

## Bug Fixes Applied

| # | Bug Description | Fix Applied |
|---|----------------|-------------|
| 1 | Hi/Lo registers (`h`, `l`) were not reset in `WRITE_BLOCK` — remained undefined (`X`) until first written | Added `h <= {D{1'b0}}; l <= {D{1'b0}};` to the reset branch of `WRITE_BLOCK` |
| 2 | Pipeline registers ignored `rd_flush` — stale/invalid instructions survived a flush signal | Changed pipeline register guard from `if (~rst_n)` to `if (~rst_n \|\| rd_flush)` so flush clears all pipeline outputs and overrides stall |

---

## UVM Verification Environment

### Architecture

```mermaid
block-beta
    columns 1

    block:test["registers_test"]
        columns 1

        block:env["registers_environment"]
            columns 2

            block:agent["registers_agent"]:1
                columns 2
                SQR["Sequencer\n(reg_sqr)"]:1
                DRV["Driver\ndrive_inputs()"]:1
                MON["Monitor\nmonitor_inputs() → drv_ap\nmonitor_outputs() → mon_ap"]:2
            end

            space:1

            block:pred["registers_predictor\n(Golden Model)\n• registers 32\n• h, l\n• pipeline state"]:1
            end

            block:sb["registers_score_board\nexpected vs. actual\ncompare all 18 outputs\nqueue-based matching"]:1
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

The `registers_predictor` maintains a cycle-accurate behavioral model:

- **Internal State**: `registers[32]`, `h`, `l`, 11 pipeline register values, 5 read data values
- **Execution Order**:
  1. Compute combinational outputs (`id_stall`, `id_flush`)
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
| `Registerzero` | Attempts to write R0 with various patterns — verifies it always reads as zero. Tests byte-select and full-word writes to R0. |
| `ByteSelect` | Exercises individual byte-lane writes (`wb_c_sel`). Verifies partial register updates preserve unwritten bytes. Tests no-enable writes (`sel=0`). |
| `Pipeline` | Sends complete decoded instruction patterns (add, branch, jump, NOP, max-width). Verifies all 11 pipeline register fields pass through correctly. |
| `StallFlush` | Tests stall holding behavior (outputs freeze, writes blocked), flush clearing behavior (pipeline zeroed), and flush-overrides-stall priority. |
| `Random` | 200 fully randomized transactions with default constraints (no stall/flush/write-back by default). |

---

## Design Notes

| Topic | Note |
|-------|------|
| **No Write-Through** | No forwarding from write-back to read ports. Hazard detection and data forwarding are handled by external pipeline logic. |
| **Write Gating** | Write-back operations are blocked during `rd_stall`. This freezes the entire module during a stall. |
| **Byte-Select Width** | `wb_c_sel[3:0]` and byte-lane ranges (`[7:0]`, `[15:8]`, etc.) are hardcoded for 32-bit (D=32). This is correct for MIPS32 but would need generalization for other data widths. |
| **Mixed Reset Styles** | Pipeline registers use synchronous reset; READ\_BLOCK and WRITE\_BLOCK use asynchronous reset. Both are valid; the pipeline block is purely speed-path while the register file uses async reset for reliable initialization. |

---

## Directory Structure

```
registers/
├── README.md
├── hdl/
│   └── registers.sv                           # RTL: GPR file + pipeline registers
├── hvl/
│   ├── registers_hvl_pkg.sv                    # UVM package (compilation unit)
│   ├── registers_tb.sv                         # Testbench top module
│   ├── agent/src/
│   │   └── registers_agent.svh                 # UVM Agent (sequencer + driver + monitor)
│   ├── config/src/
│   │   └── registers_config.svh                # Configuration object
│   ├── driver/src/
│   │   └── registers_driver.svh                # UVM Driver (drives 21 input signals)
│   ├── environment/src/
│   │   └── registers_environment.svh           # UVM Environment (agent + predictor + SB)
│   ├── interface/src/
│   │   └── registers_interface.sv              # SystemVerilog interface with tasks
│   ├── monitor/src/
│   │   └── registers_monitor.svh               # UVM Monitor (input + output capture)
│   ├── predictor/src/
│   │   └── registers_predictor.svh             # Stateful golden model
│   ├── RAL/
│   │   ├── general_purpose_register.svh          # UVM RAL register model (scaffold)
│   │   ├── general_purpose_register_adapter.svh   # UVM RAL adapter (scaffold)
│   │   └── general_purpose_register_block.svh     # UVM RAL block (scaffold)
│   ├── score_board/src/
│   │   └── registers_score_board.svh            # Queue-based scoreboard (18 output fields)
│   ├── sequence/src/
│   │   ├── registers_sequence.svh              # Main sequence (includes all sub-sequences)
│   │   ├── registers_sequence_byte_select.svh   # Byte-lane write tests
│   │   ├── registers_sequence_gpr_write_read.svh # GPR write/read verification
│   │   ├── registers_sequence_hi_lo_write_read.svh# Hi/Lo register tests
│   │   ├── registers_sequence_pipeline.svh     # Pipeline passthrough tests
│   │   ├── registers_sequence_random.svh       # Random stimulus (200 transactions)
│   │   ├── registers_sequence_register_zero.svh # R0 write-protection tests
│   │   └── registers_sequence_stall_flush.svh   # Stall/flush behavior tests
│   ├── sequence_items/src/
│   │   └── registers_sequence_item.svh          # Transaction (21 inputs + 18 outputs)
│   ├── sequencer/src/
│   │   └── registers_sequencer.svh             # Sequencer typedef
│   └── test/src/
│       └── registers_test.svh                  # UVM Test
└── inc/
    └── registers_filelist.mk                   # Build file list (HDL + HVL)
```
