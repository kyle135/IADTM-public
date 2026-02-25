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

```
                         rd_Instruction
                              |
            .-----------------+-----------------.
            |                ALU                 |
            |                                    |
            |  .-----------.  .-----------.      |
            |  | AddSubtract| |  Logical   |     |
            |  '-----------'  '-----------'      |
            |  .-----------.  .-----------.      |
            |  |   Shift   |  |  Compare  |      |
            |  '-----------'  '-----------'      |
            |  .-----------.  .-----------.      |
            |  | MulDivide |  |   Count   |      |
            |  '-----------'  '-----------'      |
            |                                    |
            |         One-hot result mux         |
            '------------|------|----------------'
                     ex_c_dat  ex_h_dat/ex_l_dat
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

```
ALU/
├── Makefile                  # Build & simulation recipes
├── README.md                 # This file
├── hdl/                      # RTL source
│   ├── ALU.sv                # Top-level module
│   ├── ALU_AddSubtract.sv    # ADD/ADDI/ADDIU/ADDU/SUB/SUBU
│   ├── ALU_Compare.sv        # SLT/SLTI/SLTIU/SLTU
│   ├── ALU_Count.sv          # CLO/CLZ
│   ├── ALU_Logical.sv        # AND/ANDI/NOR/OR/ORI/XOR/XORI
│   ├── ALU_MultiplyDivide.sv # MUL/MULT/MULTU/MADD/MADDU/MSUB/MSUBU/DIV/DIVU
│   ├── ALU_Shift.sv          # SLL/SLLV/SRA/SRAV/SRL/SRLV
│   ├── ALU_hdl_pkg.sv        # HDL package (reserved)
│   └── ALU_Unsorted.sv       # WIP / unsorted operations
├── hvl/                      # UVM verification
│   ├── ALU_hvl_pkg.sv        # HVL package (DPI-C import, includes)
│   ├── ALU_tb.sv             # Testbench top module
│   ├── Agent/src/            # ALU_Agent.svh
│   ├── CModel/src/           # ALUCModel.c (DPI-C golden model)
│   ├── Config/src/           # ALU_Config.svh
│   ├── Driver/src/           # ALU_Driver.svh
│   ├── Environment/src/      # ALU_Environment.svh
│   ├── Interface/src/        # ALU_Interface.sv
│   ├── Monitor/src/          # ALU_Monitor.svh
│   ├── Predictor/src/        # ALU_Predictor.svh
│   ├── ScoreBoard/src/       # ALU_ScoreBoard.svh
│   ├── Sequence/src/         # ALU_Sequence.svh + per-category sequences
│   ├── SequenceItems/src/    # ALU_SequenceItem.svh
│   ├── Sequencer/src/        # ALU_Sequencer.svh
│   └── Test/src/             # ALU_Test.svh
├── inc/                      # File lists for build
└── syn/                      # Synthesis scripts
```

## UVM Testbench Architecture

```
 ┌──────────────────────────────────────────────────────┐
 │                    ALU_Test                           │
 │  ┌────────────────────────────────────────────────┐  │
 │  │               ALU_Environment                  │  │
 │  │  ┌──────────────────────────────┐              │  │
 │  │  │          ALU_Agent           │              │  │
 │  │  │  ┌──────────┐ ┌───────────┐ │              │  │
 │  │  │  │ Sequencer│ │  Driver   │ │              │  │
 │  │  │  └──────────┘ └───────────┘ │              │  │
 │  │  │  ┌───────────┐              │              │  │
 │  │  │  │  Monitor  │──┐           │              │  │
 │  │  │  └───────────┘  │           │              │  │
 │  │  └─────────────────│───────────┘              │  │
 │  │                    │                           │  │
 │  │                    ├──► Predictor ──► ScoreBoard│  │
 │  │                    │                  (compare) │  │
 │  │                    └──────────────► ScoreBoard  │  │
 │  └────────────────────────────────────────────────┘  │
 └──────────────────────────────────────────────────────┘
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
