# Registers / ProgramCounter

## Overview

The **Registers** module is the ID/RD (Instruction Decode / Register Read) stage of the MIPS32_1 CPU pipeline. It contains the **General Purpose Register (GPR) file** (32 × 32-bit registers with byte-select write-back), the **Hi/Lo** special-purpose registers (for multiply/divide results), and a sub-module **ProgramCounter** that computes the next program counter value based on sequential increment, branch offsets, and jump targets.

### ProgramCounter

The **ProgramCounter** sub-module is a synchronous register that holds the current PC value and computes the next PC each cycle:

| Mode | Condition | Next PC |
|------|-----------|---------|
| Sequential | No branch/jump | `PC + 4` |
| Branch Taken | `Branch && Zero` | `PC + 4 + sign_extend(imm16) << 2` |
| Jump (J) | `Jump && opcode == J_OP` | `{PC[31:28], target26, 2'b00}` |
| Jump and Link (JAL) | `Jump && opcode == JAL_OP` | `{PC[31:28], target26, 2'b00}` |

Reset vector: `0x1FC00000` (standard MIPS boot vector).

## Block Diagram — Registers (Top)

```mermaid
block-beta
    columns 3

    block:inputs:1
        columns 1
        clk["clk"]
        rstn["rstn"]
        id_Instruction["id_Instruction[D-1:0]"]
        id_InstructionValid["id_InstructionValid"]
        id_a_adr["id_a_adr[O-1:0]"]
        id_b_adr["id_b_adr[O-1:0]"]
        id_c_adr["id_c_adr[O-1:0]"]
        id_Immediate["id_Immediate[I-1:0]"]
        id_ProgramCounter["id_ProgramCounter[A-1:0]"]
        id_Zero["id_Zero"]
        id_Jump["id_Jump"]
        id_Target["id_Target[T-1:0]"]
        id_Branch["id_Branch"]
        wb_c_adr["wb_c_adr[O-1:0]"]
        wb_c_dat["wb_c_dat[D-1:0]"]
        wb_c_val["wb_c_val"]
        wb_c_sel["wb_c_sel[3:0]"]
        wb_h_dat["wb_h_dat[D-1:0]"]
        wb_h_val["wb_h_val"]
        wb_l_dat["wb_l_dat[D-1:0]"]
        wb_l_val["wb_l_val"]
    end

    DUT["Registers\n(ID/RD Pipeline Stage)"]:1

    block:outputs:1
        columns 1
        rd_Instruction["rd_Instruction[D-1:0]"]
        rd_InstructionValid["rd_InstructionValid"]
        rd_a_adr_o["rd_a_adr[O-1:0]"]
        rd_b_adr_o["rd_b_adr[O-1:0]"]
        rd_c_adr_o["rd_c_adr[O-1:0]"]
        rd_Immediate_o["rd_Immediate[I-1:0]"]
        rd_ProgramCounter["rd_ProgramCounter[A-1:0]"]
        rd_Zero_o["rd_Zero"]
        rd_Jump_o["rd_Jump"]
        rd_Target_o["rd_Target[T-1:0]"]
        rd_Branch_o["rd_Branch"]
        rd_a_dat["rd_a_dat[D-1:0]"]
        rd_b_dat["rd_b_dat[D-1:0]"]
        rd_c_dat["rd_c_dat[D-1:0]"]
        rd_h_dat["rd_h_dat[D-1:0]"]
        rd_l_dat["rd_l_dat[D-1:0]"]
    end

    inputs --> DUT --> outputs
```

## Block Diagram — ProgramCounter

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

### Registers (Top)

| Parameter | Default     | Description                        |
|-----------|-------------|------------------------------------|
| `D`       | 32          | Data path width in bits            |
| `A`       | 32          | Address width in bits              |
| `I`       | 16          | Immediate field width in bits      |
| `T`       | 26          | Target field width in bits         |
| `R`       | 32          | Number of GPR registers            |
| `O`       | `$clog2(R)` | GPR address width in bits          |

### ProgramCounter

| Parameter | Default | Description                        |
|-----------|---------|------------------------------------|
| `A`       | 32      | Address width in bits              |

## Port Map

### ProgramCounter Ports

| Port             | Direction | Width | Description                                   |
|------------------|-----------|-------|-----------------------------------------------|
| `clk`            | Input     | 1     | Core clock                                    |
| `rstn`           | Input     | 1     | Active-low asynchronous reset                 |
| `Instruction`    | Input     | A     | Current instruction word                      |
| `Zero`           | Input     | 1     | ALU zero flag (branch taken condition)        |
| `Jump`           | Input     | 1     | Jump instruction flag                         |
| `Branch`         | Input     | 1     | Branch instruction flag                       |
| `ProgramCounter` | Output    | A     | Current program counter value (registered)    |

### Registers Ports — Pipeline Control

| Port        | Direction | Width | Description                              |
|-------------|-----------|-------|------------------------------------------|
| `id_Stall`  | Output    | 1     | Stall IF/ID stage (passthrough from `rd_Stall`) |
| `id_Flush`  | Output    | 1     | Flush IF/ID stage (passthrough from `rd_Flush`) |
| `rd_Stall`  | Input     | 1     | Stall from downstream pipeline           |
| `rd_Flush`  | Input     | 1     | Flush from downstream pipeline           |

### Registers Ports — Decoded Instruction I/O

| Port                  | Direction | Width | Description                      |
|-----------------------|-----------|-------|----------------------------------|
| `id_Instruction`      | Input     | D     | Instruction from ID stage        |
| `id_InstructionValid` | Input     | 1     | Valid flag                       |
| `id_a_adr`            | Input     | O     | GPR A address (rs)               |
| `id_b_adr`            | Input     | O     | GPR B address (rt)               |
| `id_c_adr`            | Input     | O     | GPR write address (rd)           |
| `id_Immediate`        | Input     | I     | Immediate value                  |
| `id_ProgramCounter`   | Input     | A     | Program Counter from ID          |
| `id_Zero`             | Input     | 1     | Instruction-is-zero flag         |
| `id_Jump`             | Input     | 1     | Jump instruction flag            |
| `id_Target`           | Input     | T     | Jump target address              |
| `id_Branch`           | Input     | 1     | Branch instruction flag          |

### Registers Ports — Register Read Outputs

| Port       | Direction | Width | Description                      |
|------------|-----------|-------|----------------------------------|
| `rd_a_dat` | Output    | D     | GPR A data (first ALU operand)   |
| `rd_b_dat` | Output    | D     | GPR B data (second ALU operand)  |
| `rd_c_dat` | Output    | D     | GPR C data (third operand)       |
| `rd_h_dat` | Output    | D     | Hi register data                 |
| `rd_l_dat` | Output    | D     | Lo register data                 |

### Registers Ports — Write-Back Inputs

| Port       | Direction | Width | Description                        |
|------------|-----------|-------|------------------------------------|
| `wb_c_adr` | Input     | O     | Write-back register address        |
| `wb_c_dat` | Input     | D     | Write-back data                    |
| `wb_c_val` | Input     | 1     | Write-back enable                  |
| `wb_c_sel` | Input     | 4     | Byte select for register writes    |
| `wb_h_dat` | Input     | D     | Hi register write data             |
| `wb_h_val` | Input     | 1     | Hi register write enable           |
| `wb_l_dat` | Input     | D     | Lo register write data             |
| `wb_l_val` | Input     | 1     | Lo register write enable           |

## Functional Description

### ProgramCounter — Next PC State Machine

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

### ProgramCounter — Combinational Datapath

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

### Registers — Internal Architecture

```mermaid
flowchart TB
    subgraph Pipeline_Registers["Pipeline Registers (Sync Reset)"]
        PR["id_* → rd_*\n(latched on posedge clk\nwhen ~rd_Stall)"]
    end

    subgraph GPR_File["GPR File (32 × 32-bit)"]
        RF["registers[0..31]"]
        R0["Register 0\n(write-protected)"]
    end

    subgraph Special_Regs["Special Purpose Registers"]
        HI["Hi Register"]
        LO["Lo Register"]
    end

    subgraph Read_Block["READ_BLOCK (Async Reset)"]
        RA["rd_a_dat ← registers[id_a_adr]"]
        RB["rd_b_dat ← registers[id_b_adr]"]
        RC["rd_c_dat ← registers[id_c_adr]"]
        RH["rd_h_dat ← h"]
        RL["rd_l_dat ← l"]
    end

    subgraph Write_Block["WRITE_BLOCK (Async Reset)"]
        WC["registers[wb_c_adr] ← wb_c_dat\n(byte-select, if wb_c_val\nand wb_c_adr ≠ 0)"]
        WH["h ← wb_h_dat (if wb_h_val)"]
        WL["l ← wb_l_dat (if wb_l_val)"]
    end

    subgraph PC_Sub["ProgramCounter Sub-Module"]
        PCM["ProgramCounter\n(next PC logic)"]
    end

    RF --> Read_Block
    HI --> RH
    LO --> RL
    Write_Block --> RF
    Write_Block --> HI
    Write_Block --> LO
    PCM --> |"rd_ProgramCounter"| Pipeline_Registers
```

## UVM Verification Environment

The UVM testbench targets the **ProgramCounter** sub-module in isolation.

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

### RAL (Register Abstraction Layer)

The `hvl/RAL/` directory contains partial UVM RAL model files for the GPR register file:
- `GeneralPurposeRegister.svh` — Single GPR register model
- `GeneralPurposeRegisterBlock.svh` — Block containing all 32 GPR registers
- `GeneralPurposeRegisterAdapter.svh` — Bus adapter (placeholder — contains template references)

> **Note:** The RAL files are incomplete scaffolding and are not integrated into the ProgramCounter UVM testbench. They target the full Registers module for future register-level verification.

## Bug Fixes Applied

### ProgramCounter.sv

| # | Bug | Fix |
|---|-----|-----|
| 1 | Hardcoded `32'h00000004` increment — width mismatch if `A≠32` | Replaced with `localparam PC_INCREMENT = {{(A-3){1'b0}}, 3'b100}` |
| 2 | Hardcoded `{16{Instruction[15]}}` sign extension — wrong if `A≠32` | Changed to `{{(A-16){Instruction[15]}}, Instruction[15:0]}` |
| 3 | Hardcoded `ProgramCounter[31:28]` bit select — wrong if `A≠32` | Changed to `ProgramCounter[A-1:A-4]` |
| 4 | Hardcoded `32'h1FC00000` reset vector — wrong width if `A≠32` | Replaced with `localparam RESET_VECTOR = 'h1FC00000` |
| 5 | Redundant J/JAL cases with identical logic; missing precedence parens | Combined into single `else if` with explicit `&&` and `\|\|` |

### Registers.sv

| # | Bug | Fix |
|---|-----|-----|
| 1 | `wb_c_adr != {D{1'b0}}` — O-bit signal compared against D-bit zero | Changed to `{O{1'b0}}` (correct width for register address) |
| 2 | `rd_h_dat`/`rd_l_dat` only assigned during reset — `h`/`l` values never reach outputs | Moved `rd_h_dat`/`rd_l_dat` reads into `READ_BLOCK`; added `rd_h_dat <= h` and `rd_l_dat <= l` |

## Directory Structure

```
Registers/
├── hdl/
│   ├── ProgramCounter.sv          # Program Counter sub-module
│   └── Registers.sv               # GPR file + pipeline registers (top)
├── hvl/
│   ├── ProgramCounter_hvl_pkg.sv  # UVM HVL package
│   ├── ProgramCounter_tb.sv       # Testbench top module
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
│   ├── Test/src/
│   │   └── ProgramCounter_Test.svh
│   └── RAL/
│       ├── GeneralPurposeRegister.svh
│       ├── GeneralPurposeRegisterAdapter.svh
│       └── GeneralPurposeRegisterBlock.svh
└── inc/
    └── Registers_filelist.mk
```

## License

It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under Creative Commons Attribution 4.0 International.
