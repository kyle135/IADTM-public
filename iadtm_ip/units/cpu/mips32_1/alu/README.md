# alu — MIPS32 Release 1 Arithmetic Logic Unit

## Overview

The alu implements the integer execution pipeline for a MIPS32 Release 1 processor. It accepts a decoded instruction word together with register-file read data, executes the operation in a single clock cycle, and produces write-back data plus overflow and zero flags.

## Supported instructions

| Sub-block        | instructions |
|------------------|--------------|
| **AddSubtract**  | `ADD`, `ADDI`, `ADDIU`, `ADDU`, `SUB`, `SUBU` |
| **Logical**      | `AND`, `ANDI`, `NOR`, `OR`, `ORI`, `XOR`, `XORI` |
| **Shift**        | `SLL`, `SLLV`, `SRA`, `SRAV`, `SRL`, `SRLV` |
| **compare**      | `SLT`, `SLTI`, `SLTIU`, `SLTU` |
| **Count**        | `CLO`, `CLZ` |
| **MultiplyDivide** | `MUL`, `MULT`, `MULTU`, `MADD`, `MADDU`, `MSUB`, `MSUBU`, `DIV`, `DIVU` |

**Total: 34 instructions**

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
            LOGIC[alu_logical\nAND ANDI NOR OR ORI XOR XORI]
            SHIFT[alu_shift\nSLL SLLV SRA SRAV SRL SRLV]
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

## Port Map

### Inputs

| Port                | Width | Description |
|---------------------|-------|-------------|
| `clk`               | 1     | Core clock |
| `rstn`              | 1     | Active-low asynchronous reset |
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
    ROOT --> SYN[syn/]

    HDL --> ALU_SV[alu.sv — Top-level]
    HDL --> AS[alu_add_subtract.sv]
    HDL --> CP[alu_compare.sv]
    HDL --> CT[alu_count.sv]
    HDL --> LG[alu_logical.sv]
    HDL --> MD[alu_multiply_divide.sv]
    HDL --> SH[alu_shift.sv]
    HDL --> HP[alu_hdl_pkg.sv]

    HVL --> PKG[alu_hvl_pkg.sv]
    HVL --> TB[alu_tb.sv]
    HVL --> AGT[Agent/src/ — alu_agent.svh]
    HVL --> CM[CModel/src/ — aluc_model.c]
    HVL --> CFG[Config/src/ — alu_config.svh]
    HVL --> DRV[Driver/src/ — alu_driver.svh]
    HVL --> ENV[Environment/src/ — alu_environment.svh]
    HVL --> INTF[Interface/src/ — alu_interface.sv]
    HVL --> MON[Monitor/src/ — alu_monitor.svh]
    HVL --> PRE[Predictor/src/ — alu_predictor.svh]
    HVL --> SBD[ScoreBoard/src/ — alu_score_board.svh]
    HVL --> SEQ[Sequence/src/ — alu_sequence*.svh]
    HVL --> SI[SequenceItems/src/ — alu_sequence_item.svh]
    HVL --> SQR[Sequencer/src/ — alu_sequencer.svh]
    HVL --> TST[Test/src/ — alu_test.svh]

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

- **Sequences** generate constrained-random and directed MIPS instructions, split into per-category files (AddSubtract, Logic, Shift, compare, Count, MultiplyDivide).
- **Driver** drives instruction and register data through the `alu_interface` into the DUT.
- **Monitor** captures DUT outputs every clock cycle and publishes `alu_sequence_item` transactions.
- **Predictor** calls a DPI-C golden model (`c_alu()` compiled from `aluc_model.c`) to compute expected results, then maps them to the alu output signals based on opcode/function.
- **ScoreBoard** compares predicted vs. actual results using `do_compare()` on the `ex_*` output fields.

## Building & Running

```bash
# From the alu directory
make clean              # Remove build artifacts
make xilinx_all         # Compile + simulate (Xilinx/xsim flow)
```

The Makefile sources file lists from `inc/alu_filelist.mk` and tool recipes from `$(IADTM_IP_DIRECTORY)/inc/tools.mk`.

## Known Limitations

- **I-type result routing**: I-type instructions (ADDI, ADDIU, ANDI, ORI, SLTI, SLTIU, XORI) compute their result into the sub-block's `gpr_b` output, but the top-level alu only routes `gpr_c` to `ex_c_dat`. As a result, these instructions execute internally but `ex_c_val` is not asserted. This must be addressed in the pipeline integration or alu top-level mux.

## License

It's All Digital To Me © 2018 by Kyle D. Gilsdorf — Licensed under [Creative Commons Attribution 4.0 International](https://creativecommons.org/licenses/by/4.0/).

## Software Tools Installation

Install the required host tools before running this flow.

```bash
# Ubuntu / Debian
sudo apt-get update
sudo apt-get install -y make python3 iverilog sdcc

# If this flow uses Xilinx simulators (xvlog/xelab/xsim), add Vivado 2023.2:
export PATH=/NAS/tools/xilinx/Vivado/2023.2/bin:$PATH
```

Check tool availability:

```bash
make --version
python3 --version
iverilog -V
sdcc --version
xvlog -version || true
xelab --version || true
xsim --version || true
```
# Ubuntu / Debian
sudo apt-get update
sudo apt-get install -y make

# Vivado 2023.2 is required for xvlog/xelab/xsim in this CPU family flow.
export PATH=/NAS/tools/xilinx/Vivado/2023.2/bin:$PATH
```

Check tool availability:

```bash
make --version
xvlog -version
xelab --version
xsim --version
```
