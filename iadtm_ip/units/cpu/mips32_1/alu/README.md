# alu — MIPS32 Release 2 Arithmetic Logic Unit

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

## Overview

The alu implements the integer execution pipeline for a MIPS32 Release 2 processor (the Release 1 set plus the Release 2 rotates, bit-field and byte instructions; `R2 = 0` leaves those out for the R3000A mode). It accepts a decoded instruction word together with register-file read data, executes the operation in a single clock cycle, and produces write-back data plus overflow and zero flags.

## Supported instructions

| Sub-block        | instructions |
|------------------|--------------|
| **AddSubtract**  | `ADD`, `ADDI`, `ADDIU`, `ADDU`, `SUB`, `SUBU` |
| **Logical**      | `AND`, `ANDI`, `NOR`, `OR`, `ORI`, `XOR`, `XORI`, `MOVZ`, `MOVN`; Release 2 SPECIAL3: `EXT`, `INS` (write rt), `WSBH`, `SEB`, `SEH` (write rd) |
| **Shift**        | `SLL`, `SLLV`, `SRA`, `SRAV`, `SRL`, `SRLV`; Release 2: `ROTR` (SRL with bit 21 set), `ROTRV` (SRLV with sa = 1) |
| **compare**      | `SLT`, `SLTI`, `SLTIU`, `SLTU` |
| **Count**        | `CLO`, `CLZ` |
| **MultiplyDivide** | `MUL`, `MULT`, `MULTU`, `MADD`, `MADDU`, `MSUB`, `MSUBU`, `MFHI`, `MTHI`, `MFLO`, `MTLO`; `DIV`, `DIVU` are decoded but write nothing here |
| **Link**         | `JAL`, `JALR`, `BLTZAL`, `BGEZAL` and their likely forms write `PC + 8` (`alu.sv`) |

**Total: 47 instructions** (plus the link writes). EXT encodes size-1 in rd and pos in sa;
INS encodes pos+size-1 in rd and pos in sa. Their UNPREDICTABLE forms give what the masks
give: EXT reads the bits above bit 31 as zero, INS with pos+size-1 < pos leaves rt
unchanged. `DIV`/`DIVU` run in `alu_divide.sv`, an
iterative divider that `mips32_1` instantiates beside the ALU and holds in EX for 33 cycles.
With `MULTIPLY_PIPE = 1` (default 0) the multiplies do the same in `alu_multiply.sv`, for four
clocks, and `alu_multiply_divide` keeps only the moves to and from Hi and Lo. With
`FAST_ADD = 1` (default 0) add, subtract and compare use `alu_fast_add.sv`, a prefix adder in a
module that an ASIC synthesis keeps, in place of the ripple-carry one (IADTM_1000's LibreLane build
defines `FAST_ADD_SKY130`, which makes it of sky130 cells), and CLZ and CLO count in
one tree of five levels, not bit by bit.

## Architecture

```mermaid
flowchart TB
    subgraph Inputs
        INSTR["rd_instruction[D-1:0]"]
        REGS["rd_a_dat / rd_b_dat / rd_c_dat\nrd_h_dat / rd_l_dat"]
    end

    subgraph alu["alu"]
        direction TB
        subgraph SubBlocks["Sub-Blocks (parallel decode)"]
            ADDSUB[alu_add_subtract\nADD ADDI ADDIU ADDU SUB SUBU]
            LOGIC[alu_logical\nAND ANDI NOR OR ORI XOR XORI\nEXT INS WSBH SEB SEH]
            SHIFT[alu_shift\nSLL SLLV SRA SRAV SRL SRLV\nROTR ROTRV]
            CMP[alu_compare\nSLT SLTI SLTIU SLTU]
            CNT[alu_count\nCLO CLZ]
            MULDIV[alu_multiply_divide\nMUL MULT MULTU MADD MADDU\nMSUB MSUBU DIV DIVU]
        end
        MUX[One-hot result mux]
    end

    subgraph Outputs
        EX_C["ex_c_adr / ex_c_dat / ex_c_val"]
        EX_HL["ex_h_dat / ex_h_val\nex_l_dat / ex_l_val"]
        FLAGS["ex_o_val / ex_z_val"]
    end

    INSTR --> SubBlocks
    REGS --> SubBlocks
    ADDSUB & LOGIC & SHIFT & CMP & CNT & MULDIV --> MUX
    MUX --> EX_C & EX_HL & FLAGS
```

Each sub-block independently decodes the instruction and asserts its result valid signal when the instruction belongs to it. The top-level mux selects the active sub-block's result, registers it on the rising clock edge, and drives the output ports.

## Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `D`       | 32      | Data-path width (bits) |
| `A`       | 32      | Address width (bits) |
| `I`       | 16      | Immediate field width (bits) |
| `T`       | 26      | jump target field width (bits) |
| `R`       | 32      | Number of GPR registers |
| `O`       | `$clog2(R)` | GPR address width (bits) |
| `R2`      | 1       | Release 2: ROTR/ROTRV (`alu_shift` `ROTATE`) and EXT/INS/WSBH/SEB/SEH (`alu_logical` `BIT_FIELD`). `mips32_1` passes `!R3000A`; with 0, SRL ignores its rs field as MIPS I does |

## Port Map

### Inputs

| Port                | Width | Description |
|---------------------|-------|-------------|
| `clk`               | 1     | Core clock |
| `rst_n`              | 1     | Active-low asynchronous reset |
| `rd_instruction`    | D     | instruction word |
| `rd_instruction_valid` | 1   | instruction valid |
| `rd_a_adr`          | O     | GPR source A address |
| `rd_b_adr`          | O     | GPR source B address |
| `rd_c_adr`          | O     | GPR destination address |
| `rd_immediate`      | I     | Immediate value |
| `rd_program_counter` | A     | Program counter |
| `rd_zero`           | 1     | instruction is zero |
| `rd_jump`           | 1     | jump flag |
| `rd_target`         | T     | jump target |
| `rd_branch`         | 1     | branch flag |
| `rd_a_dat`          | D     | GPR A read data |
| `rd_b_dat`          | D     | GPR B read data |
| `rd_c_dat`          | D     | GPR C read data |
| `rd_h_dat`          | D     | HI register read data |
| `rd_l_dat`          | D     | LO register read data |

### Outputs

| Port        | Width | Description |
|-------------|-------|-------------|
| `ex_c_adr`  | O     | GPR destination write-back address |
| `ex_c_dat`  | D     | GPR destination write-back data |
| `ex_c_val`  | 1     | GPR destination write-back enable |
| `ex_h_dat`  | D     | HI register write-back data |
| `ex_h_val`  | 1     | HI register write-back enable |
| `ex_l_dat`  | D     | LO register write-back data |
| `ex_l_val`  | 1     | LO register write-back enable |
| `ex_o_val`  | 1     | Overflow flag |
| `ex_z_val`  | 1     | zero flag |

## Directory Structure

```mermaid
flowchart TD
    ROOT[alu/] --> MK[Makefile]
    ROOT --> RM[README.md]
    ROOT --> HDL[hdl/]
    ROOT --> HVL[hvl/]
    ROOT --> INC[inc/]

    HDL --> ALU_SV[alu.sv — Top-level]
    HDL --> AS[alu_add_subtract.sv]
    HDL --> CP[alu_compare.sv]
    HDL --> CT[alu_count.sv]
    HDL --> LG[alu_logical.sv]
    HDL --> MD[alu_multiply_divide.sv]
    HDL --> SH[alu_shift.sv]
    HDL --> DV[alu_divide.sv — iterative DIV/DIVU, used by mips32_1]
    HDL --> MP[alu_multiply.sv — four-clock multiplies, used by mips32_1]
    HDL --> FA[alu_fast_add.sv — prefix adder for FAST_ADD, also used by mips32_1]
    HDL --> HP[alu_hdl_pkg.sv]

    HVL --> PKG[alu_hvl_pkg.sv]
    HVL --> TB[alu_tb.sv]
    HVL --> AGT[agent/src/ — alu_agent.svh]
    HVL --> CM[c_model/ — aluc_model.c]
    HVL --> CFG[config/src/ — alu_config.svh]
    HVL --> DRV[driver/src/ — alu_driver.svh]
    HVL --> ENV[environment/src/ — alu_environment.svh]
    HVL --> INTF[interface/src/ — alu_interface.sv]
    HVL --> MON[monitor/src/ — alu_monitor.svh]
    HVL --> PRE[predictor/src/ — alu_predictor.svh]
    HVL --> SBD[score_board/src/ — alu_score_board.svh]
    HVL --> SEQ[sequence/src/ — alu_sequence*.svh]
    HVL --> SI[sequence_items/src/ — alu_sequence_item.svh]
    HVL --> SQR[sequencer/src/ — alu_sequencer.svh]
    HVL --> TST[test/src/ — alu_test.svh]
    HVL --> COV[coverage_collector/src/ — alu_coverage_collector.svh]

    INC --> FL[alu_filelist.mk]
```

## UVM Testbench Architecture

```mermaid
flowchart TB
    subgraph Test["alu_test"]
        subgraph Env["alu_environment"]
            subgraph Agent["alu_agent"]
                SEQ[Sequencer]
                DRV[Driver]
                MON[Monitor]
            end
            PRE["Predictor\n(DPI-C: c_alu() golden model)"]
            SBD[ScoreBoard]
        end
    end

    SEQ -->|seq_item| DRV
    DRV -->|drive_inputs| INTF((alu_interface))
    INTF -->|capture| MON
    MON -->|drv_ap\ncaptured inputs| PRE
    MON -->|mon_ap\nactual outputs| SBD
    PRE -->|expected_port\npredicted outputs| SBD
    SBD -->|do_compare| RESULT{PASS / FAIL}

    INTF <-->|signals| DUT[alu DUT]
```

- **Sequences** generate constrained-random and directed MIPS instructions, split into per-category files (AddSubtract, Logic, Shift with ROTR/ROTRV, BitField, compare, Count, MultiplyDivide). The 2026-12-08 Questa run compares 616 outputs with 0 mismatches.
- **Driver** drives instruction and register data through the `alu_interface` into the DUT.
- **Monitor** captures DUT outputs every clock cycle and publishes `alu_sequence_item` transactions.
- **Predictor** calls a DPI-C golden model (`c_alu()` compiled from `aluc_model.c`) to compute expected results, then maps them to the alu output signals based on opcode/function.
- **ScoreBoard** compares predicted vs. actual results using `do_compare()` on the `ex_*` output fields.

## Building & Running

```bash
# From the alu directory
make clean              # Remove build artifacts
make xilinx_all         # Compile + simulate (Xilinx/xsim flow)
make questa_all         # Compile + simulate (Questa)
```

The Makefile sources file lists from `inc/alu_filelist.mk` and tool recipes from `$(IADTM_IP_DIRECTORY)/inc/tools.mk`.

## Known Limitations

- None open. I-type instructions (ADDI, ADDIU, ANDI, ORI, SLTI, SLTIU, XORI) produce
  their result on the sub-blocks' `gpr_b` outputs; `alu.sv` merges each block's `gpr_b`
  and `gpr_c` results (`*_w_val`, `*_w_dat`), so they write back through `ex_c_dat` with
  `ex_c_val` like R-type results.

## License

It's All Digital To Me © 2018 by Kyle D. Gilsdorf — Licensed under [CERN-OHL-P-2.0](../../../../../LICENSE).
