# InstructionDecoder

## Overview

The **InstructionDecoder** is a synchronous pipeline register with instruction decode logic in the MIPS32_1 CPU pipeline. It sits between the Instruction Fetch (IF) stage and the Instruction Decode / Register Read (ID/RD) stage. On each clock cycle it latches the fetched instruction and program counter, extracts register address fields, the immediate value, and the jump target, and computes control flags for jump and branch instructions.

## Block Diagram

```mermaid
block-beta
    columns 3

    block:inputs:1
        columns 1
        clk["clk"]
        rstn["rstn"]
        if_Instruction["if_Instruction[D-1:0]"]
        if_InstructionValid["if_InstructionValid"]
        if_ProgramCounter["if_ProgramCounter[A-1:0]"]
        rd_Stall["rd_Stall"]
        rd_Flush["rd_Flush"]
    end

    DUT["InstructionDecoder\n(IF/ID Pipeline Register)"]:1

    block:outputs:1
        columns 1
        id_Instruction["id_Instruction[D-1:0]"]
        id_InstructionValid["id_InstructionValid"]
        id_a_adr["id_a_adr[O-1:0] (rs)"]
        id_b_adr["id_b_adr[O-1:0] (rt)"]
        id_c_adr["id_c_adr[O-1:0] (RegDst)"]
        id_Immediate["id_Immediate[I-1:0]"]
        id_ProgramCounter["id_ProgramCounter[A-1:0]"]
        id_Zero["id_Zero"]
        id_Jump["id_Jump"]
        id_Target["id_Target[T-1:0]"]
        id_Branch["id_Branch"]
        if_Stall["if_Stall (passthrough)"]
        if_Flush["if_Flush (passthrough)"]
    end

    inputs --> DUT --> outputs
```

## Parameters

| Parameter | Default      | Description                        |
|-----------|--------------|------------------------------------|
| `D`       | 32           | Data path width in bits            |
| `A`       | 32           | Address width in bits              |
| `I`       | 16           | Immediate field width in bits      |
| `T`       | 26           | Target field width in bits         |
| `R`       | 32           | Number of GPR registers            |
| `O`       | `$clog2(R)`  | GPR address width in bits          |
| `Op`      | 6            | OpCode field width in bits         |
| `Fu`      | 6            | Function code field width in bits  |

## Port Map

### Global Signals

| Port   | Direction | Width | Description                              |
|--------|-----------|-------|------------------------------------------|
| `clk`  | Input     | 1     | Core clock                               |
| `rstn` | Input     | 1     | Active-low asynchronous reset            |

### Pipeline Control

| Port       | Direction | Width | Description                            |
|------------|-----------|-------|----------------------------------------|
| `rd_Stall` | Input     | 1     | Stall request from ID/RD stage         |
| `rd_Flush` | Input     | 1     | Flush request from ID/RD stage         |
| `if_Stall` | Output    | 1     | Stall passthrough to IF stage (`= rd_Stall`) |
| `if_Flush` | Output    | 1     | Flush passthrough to IF stage (`= rd_Flush`) |

### IF Stage Inputs

| Port                 | Direction | Width | Description                |
|----------------------|-----------|-------|----------------------------|
| `if_Instruction`     | Input     | D     | Fetched instruction word   |
| `if_InstructionValid`| Input     | 1     | Instruction valid flag     |
| `if_ProgramCounter`  | Input     | A     | Program counter value      |

### ID Stage Outputs (Decoded)

| Port                 | Direction | Width | Description                          |
|----------------------|-----------|-------|--------------------------------------|
| `id_Instruction`     | Output    | D     | Latched instruction word             |
| `id_InstructionValid`| Output    | 1     | Latched instruction valid flag       |
| `id_a_adr`           | Output    | O     | RS field `[25:21]` — source reg A    |
| `id_b_adr`           | Output    | O     | RT field `[20:16]` — source reg B    |
| `id_c_adr`           | Output    | O     | Write-back register (RegDst mux)     |
| `id_Immediate`       | Output    | I     | Immediate field `[15:0]`             |
| `id_ProgramCounter`  | Output    | A     | Latched program counter              |
| `id_Zero`            | Output    | 1     | `1` if instruction word is all zeros |
| `id_Jump`            | Output    | 1     | `1` if instruction is a jump         |
| `id_Target`          | Output    | T     | Target field `[25:0]` for jumps      |
| `id_Branch`          | Output    | 1     | `1` if instruction is a branch       |

## Functional Description

### Pipeline Control State Machine

```mermaid
stateDiagram-v2
    [*] --> Reset
    Reset --> Normal : rstn rises
    Normal --> Flush : rd_Flush = 1
    Normal --> Stall : rd_Stall = 1
    Normal --> Normal : rd_Stall = 0, rd_Flush = 0
    Flush --> Normal : rd_Flush = 0
    Flush --> Flush : rd_Flush = 1
    Stall --> Normal : rd_Stall = 0
    Stall --> Flush : rd_Flush = 1 (priority)
    Stall --> Stall : rd_Stall = 1, rd_Flush = 0

    state Reset {
        [*] --> AllZero
        AllZero : All outputs = 0
        AllZero : id_Zero = 1
    }

    state Flush {
        [*] --> InsertBubble
        InsertBubble : All outputs = 0
        InsertBubble : id_Zero = 1
        InsertBubble : (priority over stall)
    }

    state Stall {
        [*] --> Hold
        Hold : All outputs hold
        Hold : No register update
    }

    state Normal {
        [*] --> Decode
        Decode : Latch instruction, PC
        Decode : Extract rs, rt, rd, imm, target
        Decode : Compute id_Zero, id_Jump, id_Branch
    }
```

### Decode Logic

```mermaid
flowchart LR
    subgraph Input
        INSTR["if_Instruction[31:0]"]
    end

    subgraph FieldExtraction["Field Extraction"]
        OP["OpCode [31:26]"]
        RS["rs [25:21] → id_a_adr"]
        RT["rt [20:16] → id_b_adr"]
        RD["RegDst mux → id_c_adr"]
        IMM["imm [15:0] → id_Immediate"]
        TGT["target [25:0] → id_Target"]
        FUNC["funct [5:0]"]
    end

    subgraph RegDstMux["RegDst Mux → id_c_adr"]
        RD_MUX["SPECIAL/SPECIAL2 → rd[15:11]\nJAL → $ra (R31)\nI-type → rt[20:16]"]
    end

    subgraph JumpDecode["Jump Decode → id_Jump"]
        J_DEC["J | JAL |\nSPECIAL+JR | SPECIAL+JALR"]
    end

    subgraph BranchDecode["Branch Decode → id_Branch"]
        B_DEC["BEQ | BNE | BLEZ | BGTZ |\nREGIMM | BEQL | BNEL |\nBLEZL | BGTZL"]
    end

    subgraph ZeroDecode["Zero Detect → id_Zero"]
        Z_DEC["if_Instruction == 0"]
    end

    INSTR --> OP & RS & RT & RD & IMM & TGT & FUNC
    OP --> RD_MUX
    OP --> J_DEC
    FUNC --> J_DEC
    OP --> B_DEC
    INSTR --> Z_DEC
```

### Passthrough Signals
- `if_Stall = rd_Stall` (combinational)
- `if_Flush = rd_Flush` (combinational)

## RTL Bugs Found and Fixed

| # | Severity | Description | Fix |
|---|----------|-------------|-----|
| 1 | **CRITICAL** | `if_Op` and `if_Func` assigns were commented out, causing `id_Jump` and `id_Branch` to always be `0` | Uncommented the two `assign` statements |
| 2 | **MISSING DECODE** | Branch detection only checked `BEQ`, `BNE`, `BLEZ`, `BGTZ` — missing REGIMM family and likely branches | Added `REGIMM`, `BEQL`, `BNEL`, `BLEZL`, `BGTZL` to branch decode |
| 3 | **MINOR** | `id_Target` reset hardcoded as `26'b0` instead of parameterized width | Changed to `{T{1'b0}}` |
| 4 | **MINOR** | Duplicate `import MIPS32_1_hdl_pkg::*;` — once at file scope and once inside module body | Removed the redundant import inside the module |
| 5 | **COMMENT** | Instruction encoding table had Jump=0 for J/JAL/JR/JALR (should be 1) and Branch=0 for all branch instructions (should be 1) | Corrected Jump and Branch columns |
| 6 | **COMMENT** | LW encoding showed opcode `101000` (SB's opcode), should be `100011` | Fixed to `100011` |
| 7 | **COMMENT** | LB/LBU/LH/LHU/SB/SH/SW showed `bbbbbbbbbb` (10 b's) instead of `aaaaabbbbb` (base + rt fields) | Fixed field letters |
| 8 | **COMMENT** | MTHI/MTLO encoding labels were swapped (MTHI had func=010011=MTLO, MTLO had func=010001=MTHI) | Swapped to correct values |
| 9 | **COMMENT** | BGEZAL/BLTZAL/MOVF/MOVT/BEQL/BNEL/BLEZL/BGTZL missing from table; LL/SWL/SWR had incomplete encodings | Added all missing encodings |
| 10 | **COMMENT** | SLL/SRL/SRA used `aaaaa` for shamt field [10:6] (misleading since `a` = rs [25:21]) | Changed to `hhhhh` for shamt |
| 11 | **COMMENT** | Removed unused control signal columns (Immediate, Unsigned, RegWrite, MemRead, MemWrite, IorD, IRWrite, PCWrite, PCWriteCond, Op, Funct) — not computed by this module | Simplified table to Jump/Branch only |
| 12 | **CRITICAL** | `id_c_adr` always extracted bits `[15:11]` (rd) for all instruction types. For I-type instructions (ADDI, ANDI, loads, etc.) the write destination is `rt [20:16]`; for JAL it should be `$ra (R31)` | Added RegDst mux: R-type→rd, I-type→rt, JAL→$ra |
| 13 | **BUG** | `JR_FUNC` parameter in `MIPS32_1_hdl_pkg.sv` was `6'h00` (wrong); MIPS JR function code is `6'h08`. Decoder uses enum (correct), but parameter was misleading | Fixed `JR_FUNC` to `6'h08` |

## UVM Verification Environment

### Architecture

```mermaid
flowchart TB
    subgraph Test["InstructionDecoder_Test"]
        subgraph Env["InstructionDecoder_Environment"]
            subgraph Agent["InstructionDecoder_Agent"]
                SEQ[Sequencer]
                DRV[Driver]
                MON[Monitor]
            end
            PRE[Predictor\nPure SV Golden Model]
            SBD[ScoreBoard]
        end
    end

    SEQ -->|seq_item| DRV
    DRV -->|drive_inputs| INTF((Interface))
    INTF -->|capture| MON
    MON -->|drv_ap\ncaptured inputs| PRE
    MON -->|mon_ap\nactual outputs| SBD
    PRE -->|expected_port\npredicted outputs| SBD
    SBD -->|do_compare| RESULT{PASS / FAIL}

    INTF <-->|signals| DUT[InstructionDecoder\nDUT]
```

### Data Flow
1. **Sequence** generates `InstructionDecoder_SequenceItem` transactions (R-type, I-type, J-type, Branch, Pipeline control)
2. **Driver** drives stimulus through the `InstructionDecoder_Interface`
3. **Monitor** captures inputs (→ `drv_ap`) and outputs (→ `mon_ap`)
4. **Predictor** (pure SystemVerilog golden model) receives captured inputs, computes expected outputs, writes to `expected_port`
5. **ScoreBoard** compares predicted vs actual outputs using `do_compare`

### Test Sequences

| Sequence | Description |
|----------|-------------|
| `InstructionDecoder_Sequence_RType` | Directed + random R-type instructions (ADD, SUB, AND, OR, SLT, SLL, NOP) |
| `InstructionDecoder_Sequence_IType` | Directed + random I-type instructions (ADDI, ADDIU, ANDI, ORI, XORI, SLTI, SLTIU, LUI, LW, SW) |
| `InstructionDecoder_Sequence_JType` | Directed + random J-type instructions (J, JAL, JR, JALR) |
| `InstructionDecoder_Sequence_Branch` | Directed + random branch instructions (BEQ, BNE, BLEZ, BGTZ, BGEZ, BLTZ, BEQL, BNEL) |
| `InstructionDecoder_Sequence_Pipeline` | Pipeline control tests — flush, stall, flush-over-stall priority |

### File Structure

```mermaid
flowchart TD
    ROOT[InstructionDecoder/] --> MK[Makefile]
    ROOT --> RM[README.md]
    ROOT --> HDL[hdl/]
    ROOT --> HVL[hvl/]
    ROOT --> INC[inc/]

    HDL --> IDEC_SV[InstructionDecoder.sv]

    HVL --> PKG[InstructionDecoder_hvl_pkg.sv]
    HVL --> TB[InstructionDecoder_tb.sv]
    HVL --> AGT_D[Agent/src/]
    HVL --> CFG_D[Config/src/]
    HVL --> DRV_D[Driver/src/]
    HVL --> ENV_D[Environment/src/]
    HVL --> INTF_D[Interface/src/]
    HVL --> MON_D[Monitor/src/]
    HVL --> PRE_D[Predictor/src/]
    HVL --> SBD_D[ScoreBoard/src/]
    HVL --> SEQ_D[Sequence/src/]
    HVL --> SI_D[SequenceItems/src/]
    HVL --> SQR_D[Sequencer/src/]
    HVL --> TST_D[Test/src/]

    AGT_D --> AGT_F[InstructionDecoder_Agent.svh]
    CFG_D --> CFG_F[InstructionDecoder_Config.svh]
    DRV_D --> DRV_F[InstructionDecoder_Driver.svh]
    ENV_D --> ENV_F[InstructionDecoder_Environment.svh]
    INTF_D --> INTF_F[InstructionDecoder_Interface.sv]
    MON_D --> MON_F[InstructionDecoder_Monitor.svh]
    PRE_D --> PRE_F[InstructionDecoder_Predictor.svh]
    SBD_D --> SBD_F[InstructionDecoder_ScoreBoard.svh]
    SEQ_D --> SEQ1[InstructionDecoder_Sequence.svh]
    SEQ_D --> SEQ2[Sequence_RType.svh]
    SEQ_D --> SEQ3[Sequence_IType.svh]
    SEQ_D --> SEQ4[Sequence_JType.svh]
    SEQ_D --> SEQ5[Sequence_Branch.svh]
    SEQ_D --> SEQ6[Sequence_Pipeline.svh]
    SI_D --> SI_F[InstructionDecoder_SequenceItem.svh]
    SQR_D --> SQR_F[InstructionDecoder_Sequencer.svh]
    TST_D --> TST_F[InstructionDecoder_Test.svh]

    INC --> FL[InstructionDecoder_filelist.mk]
```

## Dependencies

- `MIPS32_1_hdl_pkg.sv` — MIPS32 opcode/function code enums and field location macros
- UVM 1.2+ library

## Build & Run

```bash
make clean
make xilinx_all
```

## License

It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under Creative Commons Attribution 4.0 International.
