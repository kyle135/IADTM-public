# ProgramCounter

## Overview

The **ProgramCounter** module is a synchronous register that holds the current PC value and computes the next program counter each cycle. It is instantiated as a sub-module within the **Registers** module (see [../Registers/README.md](../Registers/README.md)), which forms the ID/RD pipeline stage of the MIPS32_1 CPU.

### Next PC Modes

| Mode | Condition | Next PC |
|------|-----------|---------|
| Sequential | No branch/jump | `PC + 4` |
| Branch Taken | `Branch && Zero` | `PC + 4 + sign_extend(imm16) << 2` |
| Jump (J) | `Jump && opcode == J_OP` | `{PC[31:28], target26, 2'b00}` |
| Jump and Link (JAL) | `Jump && opcode == JAL_OP` | `{PC[31:28], target26, 2'b00}` |

Reset vector: `0x1FC00000` (standard MIPS boot vector).

## Block Diagram

```mermaid
block-beta
    columns 3

    block:inputs:1
        columns 1
        clk2["clk"]
        rstn2["rstn"]
        Instruction["Instruction[A-1:0]"]
        Zero["Zero"]
        Jump["Jump"]
        Branch["Branch"]
    end

    PC["ProgramCounter\n(Next PC Logic)"]:1

    block:outputs:1
        columns 1
        ProgramCounter["ProgramCounter[A-1:0]"]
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
| `Instruction`    | Input     | A     | Current instruction word                      |
| `Zero`           | Input     | 1     | ALU zero flag (branch taken condition)        |
| `Jump`           | Input     | 1     | Jump instruction flag                         |
| `Branch`         | Input     | 1     | Branch instruction flag                       |
| `ProgramCounter` | Output    | A     | Current program counter value (registered)    |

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
        Increment : nextPC = PC + 4
    }

    Sequential --> BranchTaken : Branch && Zero
    Sequential --> JumpTarget : Jump && (J_OP || JAL_OP)
    Sequential --> Sequential : else

    state BranchTaken {
        [*] --> ComputeBranch
        ComputeBranch : offset = sign_ext(imm16) << 2
        ComputeBranch : nextPC = PC + 4 + offset
    }

    state JumpTarget {
        [*] --> ComputeJump
        ComputeJump : nextPC = {PC[31:28], target26, 2'b00}
    }

    BranchTaken --> Sequential
    JumpTarget --> Sequential
```

### Combinational Datapath

```mermaid
flowchart LR
    PC["ProgramCounter\n(Register)"]
    ADD4["+4"]
    SE["Sign Extend\nInstruction[15:0]"]
    SHL2A["<< 2"]
    ADDB["+"]
    MUX{"Next PC\nMux"}
    JT["Jump Target\n{PC[31:28],\nInstr[25:0],\n2'b00}"]

    PC --> ADD4
    PC --> JT
    ADD4 --> ADDB
    SE --> SHL2A --> ADDB
    ADDB --> |"Branch & Zero"| MUX
    JT --> |"Jump & (J or JAL)"| MUX
    ADD4 --> |"else"| MUX
    MUX --> |"nextPC"| PC
```

## UVM Verification Environment

### Testbench Architecture

```mermaid
flowchart TD
    subgraph TB["ProgramCounter_tb"]
        CLK["Clock Gen\n(10ns period)"]
        RST["Reset Gen"]
        DUT_I["ProgramCounter\n(DUT)"]
        INTF["ProgramCounter_Interface"]
    end

    subgraph UVM["UVM Environment"]
        TEST["ProgramCounter_Test"]
        ENV["ProgramCounter_Environment"]

        subgraph Agent["ProgramCounter_Agent"]
            SQR["Sequencer"]
            DRV["Driver"]
            MON["Monitor"]
        end

        SEQ["ProgramCounter_Sequence"]
        PRE["ProgramCounter_Predictor\n(Stateful Golden Model)"]
        SBD["ProgramCounter_ScoreBoard"]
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

Unlike combinational predictors, the **ProgramCounter_Predictor** maintains internal state (`expected_pc`) that mirrors the DUT's registered program counter. Each time it receives an input transaction, it:

1. Computes `nextPC` from `expected_pc` and the input signals (same logic as RTL)
2. Emits an expected item with `pc_out = nextPC`
3. Updates `expected_pc = nextPC` for the next cycle

### Sequence Categories

| Sequence File | Description |
|---------------|-------------|
| `ProgramCounter_Sequence_Sequential.svh` | PC+4 sequential increments; verifies no-branch/no-jump path |
| `ProgramCounter_Sequence_Branch.svh` | Branch taken (forward/backward offsets, edge cases) |
| `ProgramCounter_Sequence_Jump.svh` | J and JAL jump instructions with various targets |
| `ProgramCounter_Sequence_Random.svh` | Fully random stimulus across all paths |

## Bug Fixes Applied

### ProgramCounter.sv

| # | Bug | Fix |
|---|-----|-----|
| 1 | Hardcoded `32'h00000004` increment — width mismatch if `A≠32` | Replaced with `localparam PC_INCREMENT = {{(A-3){1'b0}}, 3'b100}` |
| 2 | Hardcoded `{16{Instruction[15]}}` sign extension — wrong if `A≠32` | Changed to `{{(A-16){Instruction[15]}}, Instruction[15:0]}` |
| 3 | Hardcoded `ProgramCounter[31:28]` bit select — wrong if `A≠32` | Changed to `ProgramCounter[A-1:A-4]` |
| 4 | Hardcoded `32'h1FC00000` reset vector — wrong width if `A≠32` | Replaced with `localparam RESET_VECTOR = 'h1FC00000` |
| 5 | Redundant J/JAL cases with identical logic; missing precedence parens | Combined into single `else if` with explicit `&&` and `\|\|` |

## Directory Structure

```
ProgramCounter/
├── hdl/
│   └── ProgramCounter.sv              # Program Counter RTL
├── hvl/
│   ├── ProgramCounter_hvl_pkg.sv      # UVM HVL package
│   ├── ProgramCounter_tb.sv           # Testbench top module
│   ├── Agent/src/
│   │   └── ProgramCounter_Agent.svh
│   ├── Config/src/
│   │   └── ProgramCounter_Config.svh
│   ├── Driver/src/
│   │   └── ProgramCounter_Driver.svh
│   ├── Environment/src/
│   │   └── ProgramCounter_Environment.svh
│   ├── Interface/src/
│   │   └── ProgramCounter_Interface.sv
│   ├── Monitor/src/
│   │   └── ProgramCounter_Monitor.svh
│   ├── Predictor/src/
│   │   └── ProgramCounter_Predictor.svh
│   ├── ScoreBoard/src/
│   │   └── ProgramCounter_ScoreBoard.svh
│   ├── Sequence/src/
│   │   ├── ProgramCounter_Sequence.svh
│   │   ├── ProgramCounter_Sequence_Branch.svh
│   │   ├── ProgramCounter_Sequence_Jump.svh
│   │   ├── ProgramCounter_Sequence_Random.svh
│   │   └── ProgramCounter_Sequence_Sequential.svh
│   ├── SequenceItems/src/
│   │   └── ProgramCounter_SequenceItem.svh
│   ├── Sequencer/src/
│   │   └── ProgramCounter_Sequencer.svh
│   └── Test/src/
│       └── ProgramCounter_Test.svh
├── inc/
│   └── ProgramCounter_filelist.mk
└── README.md
```

## License

It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under Creative Commons Attribution 4.0 International.
