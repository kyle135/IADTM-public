# ALU — MIPS32 Release 1 Arithmetic Logic Unit

## Overview

The ALU implements the integer execution pipeline for a MIPS32 Release 1 processor. It accepts a decoded instruction word together with register-file read data, executes the operation in a single clock cycle, and produces write-back data plus overflow and zero flags.

## Supported Instructions

| Sub-block        | Instructions |
|------------------|--------------|
| **AddSubtract**  | `ADD`, `ADDI`, `ADDIU`, `ADDU`, `SUB`, `SUBU` |
| **Logical**      | `AND`, `ANDI`, `NOR`, `OR`, `ORI`, `XOR`, `XORI` |
| **Shift**        | `SLL`, `SLLV`, `SRA`, `SRAV`, `SRL`, `SRLV` |
| **Compare**      | `SLT`, `SLTI`, `SLTIU`, `SLTU` |
| **Count**        | `CLO`, `CLZ` |
| **MultiplyDivide** | `MUL`, `MULT`, `MULTU`, `MADD`, `MADDU`, `MSUB`, `MSUBU`, `DIV`, `DIVU` |

**Total: 34 instructions**

## Architecture

```mermaid
flowchart TB
    subgraph Inputs
        INSTR["rd_Instruction[D-1:0]"]
        REGS["rd_a_dat / rd_b_dat / rd_c_dat\nrd_h_dat / rd_l_dat"]
    end

    subgraph ALU["ALU"]
        direction TB
        subgraph SubBlocks["Sub-Blocks (parallel decode)"]
            ADDSUB[ALU_AddSubtract\nADD ADDI ADDIU ADDU SUB SUBU]
            LOGIC[ALU_Logical\nAND ANDI NOR OR ORI XOR XORI]
            SHIFT[ALU_Shift\nSLL SLLV SRA SRAV SRL SRLV]
            CMP[ALU_Compare\nSLT SLTI SLTIU SLTU]
            CNT[ALU_Count\nCLO CLZ]
            MULDIV[ALU_MultiplyDivide\nMUL MULT MULTU MADD MADDU\nMSUB MSUBU DIV DIVU]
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
| `T`       | 26      | Jump target field width (bits) |
| `R`       | 32      | Number of GPR registers |
| `O`       | `$clog2(R)` | GPR address width (bits) |

## Port Map

### Inputs

| Port                | Width | Description |
|---------------------|-------|-------------|
| `clk`               | 1     | Core clock |
| `rstn`              | 1     | Active-low asynchronous reset |
| `rd_Instruction`    | D     | Instruction word |
| `rd_InstructionValid` | 1   | Instruction valid |
| `rd_a_adr`          | O     | GPR source A address |
| `rd_b_adr`          | O     | GPR source B address |
| `rd_c_adr`          | O     | GPR destination address |
| `rd_Immediate`      | I     | Immediate value |
| `rd_ProgramCounter` | A     | Program counter |
| `rd_Zero`           | 1     | Instruction is zero |
| `rd_Jump`           | 1     | Jump flag |
| `rd_Target`         | T     | Jump target |
| `rd_Branch`         | 1     | Branch flag |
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
| `ex_z_val`  | 1     | Zero flag |

## Directory Structure

```mermaid
flowchart TD
    ROOT[ALU/] --> MK[Makefile]
    ROOT --> RM[README.md]
    ROOT --> HDL[hdl/]
    ROOT --> HVL[hvl/]
    ROOT --> INC[inc/]
    ROOT --> SYN[syn/]

    HDL --> ALU_SV[ALU.sv — Top-level]
    HDL --> AS[ALU_AddSubtract.sv]
    HDL --> CP[ALU_Compare.sv]
    HDL --> CT[ALU_Count.sv]
    HDL --> LG[ALU_Logical.sv]
    HDL --> MD[ALU_MultiplyDivide.sv]
    HDL --> SH[ALU_Shift.sv]
    HDL --> HP[ALU_hdl_pkg.sv]
    HDL --> US[ALU_Unsorted.sv]

    HVL --> PKG[ALU_hvl_pkg.sv]
    HVL --> TB[ALU_tb.sv]
    HVL --> AGT[Agent/src/ — ALU_Agent.svh]
    HVL --> CM[CModel/src/ — ALUCModel.c]
    HVL --> CFG[Config/src/ — ALU_Config.svh]
    HVL --> DRV[Driver/src/ — ALU_Driver.svh]
    HVL --> ENV[Environment/src/ — ALU_Environment.svh]
    HVL --> INTF[Interface/src/ — ALU_Interface.sv]
    HVL --> MON[Monitor/src/ — ALU_Monitor.svh]
    HVL --> PRE[Predictor/src/ — ALU_Predictor.svh]
    HVL --> SBD[ScoreBoard/src/ — ALU_ScoreBoard.svh]
    HVL --> SEQ[Sequence/src/ — ALU_Sequence*.svh]
    HVL --> SI[SequenceItems/src/ — ALU_SequenceItem.svh]
    HVL --> SQR[Sequencer/src/ — ALU_Sequencer.svh]
    HVL --> TST[Test/src/ — ALU_Test.svh]

    INC --> FL[ALU_filelist.mk]
```

## UVM Testbench Architecture

```mermaid
flowchart TB
    subgraph Test["ALU_Test"]
        subgraph Env["ALU_Environment"]
            subgraph Agent["ALU_Agent"]
                SEQ[Sequencer]
                DRV[Driver]
                MON[Monitor]
            end
            PRE["Predictor\n(DPI-C: c_alu() golden model)"]
            SBD[ScoreBoard]
        end
    end

    SEQ -->|seq_item| DRV
    DRV -->|drive_inputs| INTF((ALU_Interface))
    INTF -->|capture| MON
    MON -->|drv_ap\ncaptured inputs| PRE
    MON -->|mon_ap\nactual outputs| SBD
    PRE -->|expected_port\npredicted outputs| SBD
    SBD -->|do_compare| RESULT{PASS / FAIL}

    INTF <-->|signals| DUT[ALU DUT]
```

- **Sequences** generate constrained-random and directed MIPS instructions, split into per-category files (AddSubtract, Logic, Shift, Compare, Count, MultiplyDivide).
- **Driver** drives instruction and register data through the `ALU_Interface` into the DUT.
- **Monitor** captures DUT outputs every clock cycle and publishes `ALU_SequenceItem` transactions.
- **Predictor** calls a DPI-C golden model (`c_alu()` compiled from `ALUCModel.c`) to compute expected results, then maps them to the ALU output signals based on opcode/function.
- **ScoreBoard** compares predicted vs. actual results using `do_compare()` on the `ex_*` output fields.

## Building & Running

```bash
# From the ALU directory
make clean              # Remove build artifacts
make xilinx_all         # Compile + simulate (Xilinx/xsim flow)
```

The Makefile sources file lists from `inc/ALU_filelist.mk` and tool recipes from `$(IADTM_IP_DIRECTORY)/inc/tools.mk`.

## Known Limitations

- **I-type result routing**: I-type instructions (ADDI, ADDIU, ANDI, ORI, SLTI, SLTIU, XORI) compute their result into the sub-block's `GPR_b` output, but the top-level ALU only routes `GPR_c` to `ex_c_dat`. As a result, these instructions execute internally but `ex_c_val` is not asserted. This must be addressed in the pipeline integration or ALU top-level mux.
- **ALU_Unsorted.sv** contains stub implementations of SEB, SEH, LW, SW, LUI, branch, and jump instructions that are not yet integrated into the sub-block architecture.

## License

It's All Digital To Me © 2018 by Kyle D. Gilsdorf — Licensed under [Creative Commons Attribution 4.0 International](https://creativecommons.org/licenses/by/4.0/).
