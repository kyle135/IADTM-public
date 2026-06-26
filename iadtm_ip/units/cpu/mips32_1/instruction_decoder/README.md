# instruction_decoder

## Overview

The **instruction_decoder** is a synchronous pipeline register with instruction decode logic in the mips32_1 CPU pipeline. It sits between the instruction Fetch (IF) stage and the instruction Decode / Register Read (ID/RD) stage. On each clock cycle it latches the fetched instruction and program counter, extracts register address fields, the immediate value, and the jump target, and computes control flags for jump and branch instructions.

## Block Diagram

```mermaid
block-beta
    columns 3

    block:inputs:1
        columns 1
        clk["clk"]
        rstn["rstn"]
        if_instruction["if_instruction[D-1:0]"]
        if_instruction_valid["if_instruction_valid"]
        if_program_counter["if_program_counter[A-1:0]"]
        rd_stall["rd_stall"]
        rd_flush["rd_flush"]
    end

    DUT["instruction_decoder\n(IF/ID Pipeline Register)"]:1

    block:outputs:1
        columns 1
        id_instruction["id_instruction[D-1:0]"]
        id_instruction_valid["id_instruction_valid"]
        id_a_adr["id_a_adr[O-1:0] (rs)"]
        id_b_adr["id_b_adr[O-1:0] (rt)"]
        id_c_adr["id_c_adr[O-1:0] (RegDst)"]
        id_immediate["id_immediate[I-1:0]"]
        id_program_counter["id_program_counter[A-1:0]"]
        id_zero["id_zero"]
        id_jump["id_jump"]
        id_target["id_target[T-1:0]"]
        id_branch["id_branch"]
        if_stall["if_stall (passthrough)"]
        if_flush["if_flush (passthrough)"]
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
| `rd_stall` | Input     | 1     | Stall request from ID/RD stage         |
| `rd_flush` | Input     | 1     | Flush request from ID/RD stage         |
| `if_stall` | Output    | 1     | Stall passthrough to IF stage (`= rd_stall`) |
| `if_flush` | Output    | 1     | Flush passthrough to IF stage (`= rd_flush`) |

### IF Stage Inputs

| Port                 | Direction | Width | Description                |
|----------------------|-----------|-------|----------------------------|
| `if_instruction`     | Input     | D     | Fetched instruction word   |
| `if_instruction_valid`| Input     | 1     | instruction valid flag     |
| `if_program_counter`  | Input     | A     | Program counter value      |

### ID Stage Outputs (Decoded)

| Port                 | Direction | Width | Description                          |
|----------------------|-----------|-------|--------------------------------------|
| `id_instruction`     | Output    | D     | Latched instruction word             |
| `id_instruction_valid`| Output    | 1     | Latched instruction valid flag       |
| `id_a_adr`           | Output    | O     | RS field `[25:21]` — source reg A    |
| `id_b_adr`           | Output    | O     | RT field `[20:16]` — source reg B    |
| `id_c_adr`           | Output    | O     | Write-back register (RegDst mux)     |
| `id_immediate`       | Output    | I     | Immediate field `[15:0]`             |
| `id_program_counter`  | Output    | A     | Latched program counter              |
| `id_zero`            | Output    | 1     | `1` if instruction word is all zeros |
| `id_jump`            | Output    | 1     | `1` if instruction is a jump         |
| `id_target`          | Output    | T     | Target field `[25:0]` for jumps      |
| `id_branch`          | Output    | 1     | `1` if instruction is a branch       |

## Functional Description

### Pipeline Control State Machine

```mermaid
stateDiagram-v2
    [*] --> Reset
    Reset --> Normal : rstn rises
    Normal --> Flush : rd_flush = 1
    Normal --> Stall : rd_stall = 1
    Normal --> Normal : rd_stall = 0, rd_flush = 0
    Flush --> Normal : rd_flush = 0
    Flush --> Flush : rd_flush = 1
    Stall --> Normal : rd_stall = 0
    Stall --> Flush : rd_flush = 1 (priority)
    Stall --> Stall : rd_stall = 1, rd_flush = 0

    state Reset {
        [*] --> Allzero
        Allzero : All outputs = 0
        Allzero : id_zero = 1
    }

    state Flush {
        [*] --> InsertBubble
        InsertBubble : All outputs = 0
        InsertBubble : id_zero = 1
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
        Decode : Compute id_zero, id_jump, id_branch
    }
```

### Decode Logic

```mermaid
flowchart LR
    subgraph Input
        INSTR["if_instruction[31:0]"]
    end

    subgraph FieldExtraction["Field Extraction"]
        OP["OpCode [31:26]"]
        RS["rs [25:21] → id_a_adr"]
        RT["rt [20:16] → id_b_adr"]
        RD["RegDst mux → id_c_adr"]
        IMM["imm [15:0] → id_immediate"]
        TGT["target [25:0] → id_target"]
        func["funct [5:0]"]
    end

    subgraph RegDstMux["RegDst Mux → id_c_adr"]
        RD_MUX["SPECIAL/SPECIAL2 → rd[15:11]\nJAL → $ra (R31)\nI-type → rt[20:16]"]
    end

    subgraph jumpDecode["jump Decode → id_jump"]
        J_DEC["J | JAL |\nSPECIAL+JR | SPECIAL+JALR"]
    end

    subgraph branchDecode["branch Decode → id_branch"]
        B_DEC["BEQ | BNE | BLEZ | BGTZ |\nREGIMM | BEQL | BNEL |\nBLEZL | BGTZL"]
    end

    subgraph zeroDecode["zero Detect → id_zero"]
        Z_DEC["if_instruction == 0"]
    end

    INSTR --> OP & RS & RT & RD & IMM & TGT & func
    OP --> RD_MUX
    OP --> J_DEC
    func --> J_DEC
    OP --> B_DEC
    INSTR --> Z_DEC
```

### Passthrough Signals
- `if_stall = rd_stall` (combinational)
- `if_flush = rd_flush` (combinational)

## RTL Bugs Found and Fixed

| # | Severity | Description | Fix |
|---|----------|-------------|-----|
| 1 | **CRITICAL** | `if_op` and `if_func` assigns were commented out, causing `id_jump` and `id_branch` to always be `0` | Uncommented the two `assign` statements |
| 2 | **MISSING DECODE** | branch detection only checked `BEQ`, `BNE`, `BLEZ`, `BGTZ` — missing REGIMM family and likely branches | Added `REGIMM`, `BEQL`, `BNEL`, `BLEZL`, `BGTZL` to branch decode |
| 3 | **MINOR** | `id_target` reset hardcoded as `26'b0` instead of parameterized width | Changed to `{T{1'b0}}` |
| 4 | **MINOR** | Duplicate `import mips32_1_hdl_pkg::*;` — once at file scope and once inside module body | Removed the redundant import inside the module |
| 5 | **COMMENT** | instruction encoding table had jump=0 for J/JAL/JR/JALR (should be 1) and branch=0 for all branch instructions (should be 1) | Corrected jump and branch columns |
| 6 | **COMMENT** | LW encoding showed opcode `101000` (SB's opcode), should be `100011` | Fixed to `100011` |
| 7 | **COMMENT** | LB/LBU/LH/LHU/SB/SH/SW showed `bbbbbbbbbb` (10 b's) instead of `aaaaabbbbb` (base + rt fields) | Fixed field letters |
| 8 | **COMMENT** | MTHI/MTLO encoding labels were swapped (MTHI had func=010011=MTLO, MTLO had func=010001=MTHI) | Swapped to correct values |
| 9 | **COMMENT** | BGEZAL/BLTZAL/MOVF/MOVT/BEQL/BNEL/BLEZL/BGTZL missing from table; LL/SWL/SWR had incomplete encodings | Added all missing encodings |
| 10 | **COMMENT** | SLL/SRL/SRA used `aaaaa` for shamt field [10:6] (misleading since `a` = rs [25:21]) | Changed to `hhhhh` for shamt |
| 11 | **COMMENT** | Removed unused control signal columns (Immediate, Unsigned, RegWrite, MemRead, MemWrite, IorD, IRWrite, PCWrite, PCWriteCond, Op, Funct) — not computed by this module | Simplified table to jump/branch only |
| 12 | **CRITICAL** | `id_c_adr` always extracted bits `[15:11]` (rd) for all instruction types. For I-type instructions (ADDI, ANDI, loads, etc.) the write destination is `rt [20:16]`; for JAL it should be `$ra (R31)` | Added RegDst mux: R-type→rd, I-type→rt, JAL→$ra |
| 13 | **BUG** | `JR_FUNC` parameter in `mips32_1_hdl_pkg.sv` was `6'h00` (wrong); MIPS JR function code is `6'h08`. Decoder uses enum (correct), but parameter was misleading | Fixed `JR_FUNC` to `6'h08` |

## UVM Verification Environment

### Architecture

```mermaid
flowchart TB
    subgraph Test["instruction_decoder_test"]
        subgraph Env["instruction_decoder_environment"]
            subgraph Agent["instruction_decoder_agent"]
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

    INTF <-->|signals| DUT[instruction_decoder\nDUT]
```

### Data Flow
1. **Sequence** generates `instruction_decoder_sequence_item` transactions (R-type, I-type, J-type, branch, Pipeline control)
2. **Driver** drives stimulus through the `instruction_decoder_interface`
3. **Monitor** captures inputs (→ `drv_ap`) and outputs (→ `mon_ap`)
4. **Predictor** (pure SystemVerilog golden model) receives captured inputs, computes expected outputs, writes to `expected_port`
5. **ScoreBoard** compares predicted vs actual outputs using `do_compare`

### Test Sequences

| Sequence | Description |
|----------|-------------|
| `instruction_decoder_sequence_r_type` | Directed + random R-type instructions (ADD, SUB, AND, OR, SLT, SLL, NOP) |
| `instruction_decoder_sequence_i_type` | Directed + random I-type instructions (ADDI, ADDIU, ANDI, ORI, XORI, SLTI, SLTIU, LUI, LW, SW) |
| `instruction_decoder_sequence_j_type` | Directed + random J-type instructions (J, JAL, JR, JALR) |
| `instruction_decoder_sequence_branch` | Directed + random branch instructions (BEQ, BNE, BLEZ, BGTZ, BGEZ, BLTZ, BEQL, BNEL) |
| `instruction_decoder_sequence_pipeline` | Pipeline control tests — flush, stall, flush-over-stall priority |

### File Structure

```mermaid
flowchart TD
    ROOT[instruction_decoder/] --> MK[Makefile]
    ROOT --> RM[README.md]
    ROOT --> HDL[hdl/]
    ROOT --> HVL[hvl/]
    ROOT --> INC[inc/]

    HDL --> IDEC_SV[instruction_decoder.sv]

    HVL --> PKG[instruction_decoder_hvl_pkg.sv]
    HVL --> TB[instruction_decoder_tb.sv]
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

    AGT_D --> AGT_F[instruction_decoder_agent.svh]
    CFG_D --> CFG_F[instruction_decoder_config.svh]
    DRV_D --> DRV_F[instruction_decoder_driver.svh]
    ENV_D --> ENV_F[instruction_decoder_environment.svh]
    INTF_D --> INTF_F[instruction_decoder_interface.sv]
    MON_D --> MON_F[instruction_decoder_monitor.svh]
    PRE_D --> PRE_F[instruction_decoder_predictor.svh]
    SBD_D --> SBD_F[instruction_decoder_score_board.svh]
    SEQ_D --> SEQ1[instruction_decoder_sequence.svh]
    SEQ_D --> SEQ2[Sequence_RType.svh]
    SEQ_D --> SEQ3[Sequence_IType.svh]
    SEQ_D --> SEQ4[Sequence_JType.svh]
    SEQ_D --> SEQ5[Sequence_branch.svh]
    SEQ_D --> SEQ6[Sequence_Pipeline.svh]
    SI_D --> SI_F[instruction_decoder_sequence_item.svh]
    SQR_D --> SQR_F[instruction_decoder_sequencer.svh]
    TST_D --> TST_F[instruction_decoder_test.svh]

    INC --> FL[instruction_decoder_filelist.mk]
```

## Dependencies

- `mips32_1_hdl_pkg.sv` — MIPS32 opcode/function code enums and field location macros
- UVM 1.2+ library

## Build & Run

```bash
make clean
make xilinx_all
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
