# program_counter

## Overview

The **program_counter** module is a synchronous register that holds the current PC value and computes the next program counter each cycle. It is instantiated as a sub-module within the **registers** module (see [../registers/README.md](../registers/README.md)), which forms the ID/RD pipeline stage of the mips32_1 CPU.

### Next PC Modes

| Mode | Condition | Next PC |
|------|-----------|---------|
| Sequential | No branch/jump | `PC + 4` |
| branch Taken | `branch && zero` | `PC + 4 + sign_extend(imm16) << 2` |
| jump (J) | `jump && opcode == J_OP` | `{PC[31:28], target26, 2'b00}` |
| jump and Link (JAL) | `jump && opcode == JAL_OP` | `{PC[31:28], target26, 2'b00}` |

Reset vector: `0x1FC00000` (standard MIPS boot vector).

## Block Diagram

```mermaid
block-beta
    columns 3

    block:inputs:1
        columns 1
        clk2["clk"]
        rstn2["rstn"]
        instruction["instruction[A-1:0]"]
        zero["zero"]
        jump["jump"]
        branch["branch"]
    end

    PC["program_counter\n(Next PC Logic)"]:1

    block:outputs:1
        columns 1
        program_counter["program_counter[A-1:0]"]
    end

    inputs --> PC --> outputs
```

## Parameters

| Parameter | Default | Description                        |
|-----------|---------|------------------------------------|
| `A`       | 32      | Address width in bits              |

## Port Map

| Port             | Direction | Width | Description                                   |
|------------------|-----------|-------|-----------------------------------------------|
| `clk`            | Input     | 1     | Core clock                                    |
| `rstn`           | Input     | 1     | Active-low asynchronous reset                 |
| `instruction`    | Input     | A     | Current instruction word                      |
| `zero`           | Input     | 1     | alu zero flag (branch taken condition)        |
| `jump`           | Input     | 1     | jump instruction flag                         |
| `branch`         | Input     | 1     | branch instruction flag                       |
| `program_counter` | Output    | A     | Current program counter value (registered)    |

## Functional Description

### Next PC State Machine

```mermaid
stateDiagram-v2
    [*] --> Reset
    Reset --> Sequential : rstn rises

    state Reset {
        [*] --> BootVector
        BootVector : PC = 0x1FC00000
    }

    state Sequential {
        [*] --> Increment
        Increment : next_pc = PC + 4
    }

    Sequential --> branchTaken : branch && zero
    Sequential --> jump_target : jump && (J_OP || JAL_OP)
    Sequential --> Sequential : else

    state branchTaken {
        [*] --> Computebranch
        Computebranch : offset = sign_ext(imm16) << 2
        Computebranch : next_pc = PC + 4 + offset
    }

    state jump_target {
        [*] --> Computejump
        Computejump : next_pc = {PC[31:28], target26, 2'b00}
    }

    branchTaken --> Sequential
    jump_target --> Sequential
```

### Combinational Datapath

```mermaid
flowchart LR
    PC["program_counter\n(Register)"]
    ADD4["+4"]
    SE["Sign Extend\ninstruction[15:0]"]
    SHL2A["<< 2"]
    ADDB["+"]
    MUX{"Next PC\nMux"}
    JT["jump Target\n{PC[31:28],\nInstr[25:0],\n2'b00}"]

    PC --> ADD4
    PC --> JT
    ADD4 --> ADDB
    SE --> SHL2A --> ADDB
    ADDB --> |"branch & zero"| MUX
    JT --> |"jump & (J or JAL)"| MUX
    ADD4 --> |"else"| MUX
    MUX --> |"next_pc"| PC
```

## UVM Verification Environment

### Testbench Architecture

```mermaid
flowchart TD
    subgraph TB["program_counter_tb"]
        CLK["Clock Gen\n(10ns period)"]
        RST["Reset Gen"]
        DUT_I["program_counter\n(DUT)"]
        INTF["program_counter_interface"]
    end

    subgraph UVM["UVM Environment"]
        TEST["program_counter_test"]
        ENV["program_counter_environment"]

        subgraph Agent["program_counter_agent"]
            SQR["Sequencer"]
            DRV["Driver"]
            MON["Monitor"]
        end

        SEQ["program_counter_sequence"]
        PRE["program_counter_predictor\n(Stateful Golden Model)"]
        SBD["program_counter_score_board"]
    end

    SEQ --> SQR --> DRV
    DRV --> |"drive_inputs"| INTF
    INTF --> DUT_I
    MON --> |"capture_inputs\n(drv_ap)"| PRE
    MON --> |"capture_outputs\n(mon_ap)"| SBD
    PRE --> |"expected_port"| SBD
    CLK --> INTF
    RST --> INTF
```

### Predictor — Stateful Golden Model

Unlike combinational predictors, the **program_counter_predictor** maintains internal state (`expected_pc`) that mirrors the DUT's registered program counter. Each time it receives an input transaction, it:

1. Computes `next_pc` from `expected_pc` and the input signals (same logic as RTL)
2. Emits an expected item with `pc_out = next_pc`
3. Updates `expected_pc = next_pc` for the next cycle

### Sequence Categories

| Sequence File | Description |
|---------------|-------------|
| `program_counter_sequence_sequential.svh` | PC+4 sequential increments; verifies no-branch/no-jump path |
| `program_counter_sequence_branch.svh` | branch taken (forward/backward offsets, edge cases) |
| `program_counter_sequence_jump.svh` | J and JAL jump instructions with various targets |
| `program_counter_sequence_random.svh` | Fully random stimulus across all paths |

## Bug Fixes Applied

### program_counter.sv

| # | Bug | Fix |
|---|-----|-----|
| 1 | Hardcoded `32'h00000004` increment — width mismatch if `A≠32` | Replaced with `localparam PC_INCREMENT = {{(A-3){1'b0}}, 3'b100}` |
| 2 | Hardcoded `{16{instruction[15]}}` sign extension — wrong if `A≠32` | Changed to `{{(A-16){instruction[15]}}, instruction[15:0]}` |
| 3 | Hardcoded `program_counter[31:28]` bit select — wrong if `A≠32` | Changed to `program_counter[A-1:A-4]` |
| 4 | Hardcoded `32'h1FC00000` reset vector — wrong width if `A≠32` | Replaced with `localparam RESET_VECTOR = 'h1FC00000` |
| 5 | Redundant J/JAL cases with identical logic; missing precedence parens | Combined into single `else if` with explicit `&&` and `\|\|` |

## Directory Structure

```
program_counter/
├── hdl/
│   └── program_counter.sv              # Program counter RTL
├── hvl/
│   ├── program_counter_hvl_pkg.sv      # UVM HVL package
│   ├── program_counter_tb.sv           # Testbench top module
│   ├── Agent/src/
│   │   └── program_counter_agent.svh
│   ├── Config/src/
│   │   └── program_counter_config.svh
│   ├── Driver/src/
│   │   └── program_counter_driver.svh
│   ├── Environment/src/
│   │   └── program_counter_environment.svh
│   ├── Interface/src/
│   │   └── program_counter_interface.sv
│   ├── Monitor/src/
│   │   └── program_counter_monitor.svh
│   ├── Predictor/src/
│   │   └── program_counter_predictor.svh
│   ├── ScoreBoard/src/
│   │   └── program_counter_score_board.svh
│   ├── Sequence/src/
│   │   ├── program_counter_sequence.svh
│   │   ├── program_counter_sequence_branch.svh
│   │   ├── program_counter_sequence_jump.svh
│   │   ├── program_counter_sequence_random.svh
│   │   └── program_counter_sequence_sequential.svh
│   ├── SequenceItems/src/
│   │   └── program_counter_sequence_item.svh
│   ├── Sequencer/src/
│   │   └── program_counter_sequencer.svh
│   └── Test/src/
│       └── program_counter_test.svh
├── inc/
│   └── program_counter_filelist.mk
└── README.md
```

## License

It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under Creative Commons Attribution 4.0 International.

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
