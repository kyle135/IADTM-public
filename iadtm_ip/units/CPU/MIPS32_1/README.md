# MIPS32_1 — 32-bit MIPS CPU (v1)

> **Licensing:** It's All Digital To Me © 2018 by Kyle D. Gilsdorf  
> Licensed under Creative Commons Attribution 4.0 International  
> **Engineer:** Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)

---

## Overview

MIPS32_1 is a 32-bit MIPS-I compatible CPU implemented in SystemVerilog. It features a 4-stage pipeline (IF → ID → RD → EX), AHB-Lite bus interfaces for instruction and data memory, and a modular ALU with six independent functional units.

### Key Parameters

| Parameter | Width | Description |
|-----------|-------|-------------|
| `A` | 32 | Address bus width |
| `D` | 32 | Data bus width |
| `I` | 16 | Immediate field width |
| `T` | 26 | Jump target field width |
| `R` | 32 | Number of GPR registers |
| `O` | 5 | Register address width (`$clog2(R)`) |

---

## Pipeline Architecture

```mermaid
graph LR
    subgraph IF["IF — Instruction Fetch"]
        IM["InstructionMemory<br/>(AHB-Lite)"]
        PC["ProgramCounter"]
    end

    subgraph ID["ID — Instruction Decode"]
        IDEC["instruction_decoder"]
    end

    subgraph RD["RD — Register Read"]
        REG["Registers<br/>(32 GPR + Hi/Lo)"]
    end

    subgraph EX["EX — Execute"]
        ALU["ALU<br/>(6 functional units)"]
    end

    subgraph WB["WB — Write Back"]
        WBMUX["WB Mux<br/>(TODO)"]
    end

    PC -->|HADDR| IM
    IM -->|Instruction| IDEC
    PC -->|ProgramCounter| IDEC
    IDEC -->|Decoded fields| REG
    REG -->|Operands| ALU
    ALU -->|Results| WBMUX
    WBMUX -->|wb_c_dat/adr/val| REG
```

## Pipeline Timing

```mermaid
sequenceDiagram
    participant IF as IF Stage
    participant ID as ID Stage
    participant RD as RD Stage
    participant EX as EX Stage
    participant WB as WB Stage

    Note over IF: Fetch instruction<br/>via AHB-Lite
    IF->>ID: if_Instruction<br/>if_ProgramCounter
    Note over ID: Decode opcode, extract<br/>rs/rt/rd/imm/target
    ID->>RD: id_a_adr, id_b_adr<br/>id_c_adr, id_Jump, id_Branch
    Note over RD: Read GPR[rs], GPR[rt]<br/>Pipeline register
    RD->>EX: rd_a_dat, rd_b_dat<br/>rd_Instruction
    Note over EX: Compute ALU result<br/>6 functional units
    EX->>WB: ex_c_dat, ex_c_adr<br/>ex_c_val
    Note over WB: Write back to<br/>register file
    WB->>RD: wb_c_dat, wb_c_adr<br/>wb_c_val, wb_c_sel
```

---

## Module Hierarchy

```mermaid
graph TD
    MIPS32_1["MIPS32_1<br/>(Top-Level CPU)"]

    MIPS32_1 --> IM["InstructionMemory<br/>AHB-Lite → Instruction"]
    MIPS32_1 --> PC["ProgramCounter<br/>Sequential / Branch / Jump"]
    MIPS32_1 --> IDEC["instruction_decoder<br/>Opcode → Control signals"]
    MIPS32_1 --> REG["Registers<br/>32 GPR + Hi/Lo"]
    MIPS32_1 --> ALU_TOP["ALU<br/>(Structural Top)"]
    MIPS32_1 --> DM["DataMemory<br/>AHB-Lite ↔ Data"]

    ALU_TOP --> AS["ALU_AddSubtract<br/>ADD/ADDU/SUB/SUBU<br/>ADDI/ADDIU"]
    ALU_TOP --> MD["ALU_MultiplyDivide<br/>MULT/MULTU/DIV/DIVU<br/>MADD/MSUB/MUL"]
    ALU_TOP --> SH["ALU_Shift<br/>SLL/SRL/SRA<br/>SLLV/SRLV/SRAV"]
    ALU_TOP --> LG["ALU_Logical<br/>AND/OR/XOR/NOR<br/>ANDI/ORI/XORI/LUI"]
    ALU_TOP --> CT["ALU_Count<br/>CLO/CLZ"]
    ALU_TOP --> CM["ALU_Compare<br/>SLT/SLTU<br/>SLTI/SLTIU"]
```

---

## Sub-Module Details

### ProgramCounter

Computes the next program counter based on three sources:

| Mode | Condition | Next PC |
|------|-----------|---------|
| Sequential | Default | `PC + 4` |
| Branch | `Branch && Zero` | `PC + 4 + SignExt(offset) << 2` |
| Jump (J/JAL) | `Jump && (op == J ∥ op == JAL)` | `{(PC+4)[31:28], target[25:0], 2'b00}` |
| Jump (JR/JALR) | `Jump && (op == SPECIAL)` | `JumpTarget` (GPR[rs]) |

- **Reset Vector:** `0x1FC00000`
- **Reset:** Asynchronous active-low

### instruction_decoder

Decodes the 32-bit instruction word into control signals for downstream pipeline stages.

```mermaid
graph LR
    subgraph Inputs
        INSTR["if_Instruction[31:0]"]
        PC_IN["if_ProgramCounter"]
    end

    subgraph Decode["Instruction Decode"]
        OP["Op = Instruction[31:26]"]
        RS["rs = Instruction[25:21] → id_a_adr"]
        RT["rt = Instruction[20:16] → id_b_adr"]
        RD_F["rd = Instruction[15:11]"]
        IMM["imm = Instruction[15:0] → id_Immediate"]
        TGT["target = Instruction[25:0] → id_Target"]
    end

    subgraph RegDst["RegDst Mux → id_c_adr"]
        R_TYPE["SPECIAL/SPECIAL2 → rd"]
        J_LINK["JAL → $ra (31)"]
        I_TYPE["Default → rt"]
    end

    subgraph Control["Control Signals"]
        JUMP["id_Jump (J/JAL/JR/JALR)"]
        BRANCH["id_Branch (BEQ/BNE/BLEZ/BGTZ/REGIMM/likely)"]
        ZERO_F["id_Zero (instruction == 0)"]
    end

    INSTR --> OP
    INSTR --> RS
    INSTR --> RT
    INSTR --> RD_F
    INSTR --> IMM
    INSTR --> TGT
    OP --> RegDst
    OP --> Control
```

**Supported Branch Instructions:** BEQ, BNE, BLEZ, BGTZ, BGEZ, BLTZ, BGEZAL, BLTZAL, BEQL, BNEL, BLEZL, BGTZL

### Registers

32 general-purpose registers plus Hi/Lo special-purpose registers.

| Feature | Detail |
|---------|--------|
| Register Count | 32 GPR (`$zero` through `$ra`) + Hi + Lo |
| Read Ports | 3 (a, b, c) — async read on `id_a_adr`, `id_b_adr`, `id_c_adr` |
| Write Port | 1 with byte-select (`wb_c_sel[3:0]`) |
| `$zero` Protection | Writes to register 0 are ignored |
| Pipeline Register | ID → RD stage (Instruction, addresses, control signals) |
| Stall/Flush | Full pipeline control propagation |
| Reset | Asynchronous active-low for all blocks |

### ALU

Structural top-level dispatching instructions to six independent functional units using one-hot valid-bit multiplexing.

```mermaid
graph TD
    INSTR["rd_Instruction"] --> AS["ALU_AddSubtract"]
    INSTR --> MD["ALU_MultiplyDivide"]
    INSTR --> SH["ALU_Shift"]
    INSTR --> LG["ALU_Logical"]
    INSTR --> CT["ALU_Count"]
    INSTR --> CM["ALU_Compare"]

    AS -->|"AddSub_GPR_c_val"| MUX["One-Hot Mux<br/>block_GPR_c_val[5:0]"]
    MD -->|"MulDiv_GPR_c_val"| MUX
    SH -->|"Shift_GPR_c_val"| MUX
    LG -->|"Logical_GPR_c_val"| MUX
    CT -->|"Count_GPR_c_val"| MUX
    CM -->|"Compare_GPR_c_val"| MUX

    MUX -->|"ex_c_dat<br/>ex_c_val<br/>ex_c_adr"| OUT["Execute Stage Output"]
```

| Functional Unit | Instructions |
|----------------|-------------|
| AddSubtract | ADD, ADDU, SUB, SUBU, ADDI, ADDIU |
| MultiplyDivide | MULT, MULTU, DIV, DIVU, MUL, MADD, MADDU, MSUB |
| Shift | SLL, SRL, SRA, SLLV, SRLV, SRAV |
| Logical | AND, OR, XOR, NOR, ANDI, ORI, XORI, LUI |
| Count | CLO, CLZ |
| Compare | SLT, SLTU, SLTI, SLTIU |

---

## Instruction Encoding

```mermaid
graph TD
    subgraph R["R-Type (op=SPECIAL/SPECIAL2)"]
        R1["op[31:26] | rs[25:21] | rt[20:16] | rd[15:11] | shamt[10:6] | funct[5:0]"]
    end

    subgraph I["I-Type"]
        I1["op[31:26] | rs[25:21] | rt[20:16] | immediate[15:0]"]
    end

    subgraph J["J-Type (J/JAL)"]
        J1["op[31:26] | target[25:0]"]
    end
```

---

## Bus Interfaces

Both instruction and data memory use **AHB-Lite** interfaces:

| Signal | Dir | Width | Description |
|--------|-----|-------|-------------|
| `HSEL` | O | 1 | Bus select |
| `HWRITE` | O | 1 | Write enable |
| `HTRANS` | O | 2 | Transfer type |
| `HSIZE` | O | 3 | Transfer size |
| `HPROT` | O | 4 | Protection control |
| `HADDR` | O | A | Address |
| `HWDATA` | O | D | Write data |
| `HRDATA` | I | D | Read data |
| `HREADY` | I | 1 | Transfer complete |

---

## UVM Verification Architecture

```mermaid
graph TD
    subgraph TB["MIPS32_1_tb"]
        DUT["MIPS32_1 (DUT)"]
        MIPS_IF["MIPS32_1_Interface<br/>(ACTIVE — AHB slave)"]
        ALU_IF["ALU_Interface<br/>(PASSIVE)"]
        PC_IF["ProgramCounter_Interface<br/>(PASSIVE)"]
        IDEC_IF["instruction_decoder_interface<br/>(PASSIVE)"]
        REG_IF["Registers_Interface<br/>(PASSIVE)"]
    end

    subgraph TEST["UVM Test"]
        subgraph ENV["MIPS32_1_Environment"]
            AGT["MIPS32_1_Agent<br/>(ACTIVE)"]
            PRED["MIPS32_1_Predictor<br/>(ISA golden model)"]
            SBD["MIPS32_1_ScoreBoard"]
            ALU_AGT["ALU_Agent (PASSIVE)"]
            PC_AGT["ProgramCounter_Agent (PASSIVE)"]
            IDEC_AGT["instruction_decoder_agent (PASSIVE)"]
            REG_AGT["Registers_Agent (PASSIVE)"]
        end
    end

    subgraph SEQ["Sequence Hierarchy"]
        MSEQ["MIPS32_1_Sequence"]
        MSEQ --> ALU_SEQ["Sequence_ALU"]
        MSEQ --> BR_SEQ["Sequence_Branch"]
        MSEQ --> LS_SEQ["Sequence_LoadStore"]
        MSEQ --> RND_SEQ["Sequence_Random"]
    end

    AGT -->|"drv_ap"| PRED
    PRED -->|"expected_port"| SBD
    AGT -->|"mon_ap"| SBD
```

### Standalone Sub-Module Testbenches

Each sub-module also has its own standalone UVM testbench:

| Sub-Module | Testbench | Test Sequences |
|------------|-----------|----------------|
| ProgramCounter | `ProgramCounter_tb.sv` | Sequential, Branch, Jump, Random |
| instruction_decoder | `instruction_decoder_tb.sv` | R-Type, I-Type, J-Type, Branch, Pipeline |
| Registers | `Registers_tb.sv` | GPR Write/Read, Hi/Lo, ByteSelect, StallFlush, Pipeline, RegisterZero, Random |
| ALU | `ALU_tb.sv` | AddSubtract, MultiplyDivide, Shift, Logic, Count, Compare |

---

## Directory Structure

```
MIPS32_1/
├── hdl/
│   ├── MIPS32_1_hdl_pkg.sv          # Opcodes, function codes, field macros
│   └── MIPS32_1.sv                   # Top-level structural CPU
├── hvl/
│   ├── MIPS32_1_hvl_pkg.sv          # UVM package (imports sub-module pkgs)
│   ├── MIPS32_1_tb.sv               # Top-level testbench
│   ├── common.vh                     # Register/instruction parameters
│   ├── Agent/src/                    # UVM Agent
│   ├── Config/src/                   # Configuration object
│   ├── CModel/                       # C golden model (TBD)
│   ├── Driver/src/                   # AHB slave driver (imem[]/dmem[])
│   ├── Environment/src/              # Environment (active + 4 passive agents)
│   ├── Interface/src/                # AHB-Lite interface
│   ├── Monitor/src/                  # Instruction + data bus monitor
│   ├── Predictor/src/                # ISA-level golden model (SystemVerilog)
│   ├── ScoreBoard/src/               # Queue-based comparator
│   ├── Sequence/src/                 # Master + ALU/Branch/LoadStore/Random subs
│   ├── SequenceItems/src/            # Transaction object
│   ├── Sequencer/src/                # UVM Sequencer
│   └── Test/src/                     # UVM Test
├── inc/
│   └── MIPS32_1_filelist.mk         # Build filelist (includes all sub-modules)
├── ProgramCounter/
│   ├── hdl/ProgramCounter.sv
│   ├── hvl/                           # Full UVM testbench
│   └── inc/ProgramCounter_filelist.mk
├── instruction_decoder/
│   ├── hdl/instruction_decoder.sv
│   ├── hvl/                           # Full UVM testbench
│   └── inc/instruction_decoder_filelist.mk
├── Registers/
│   ├── hdl/Registers.sv
│   ├── hvl/                           # Full UVM testbench (includes RAL)
│   └── inc/Registers_filelist.mk
├── ALU/
│   ├── hdl/ALU.sv                     # Structural top
│   ├── hdl/ALU_AddSubtract.sv
│   ├── hdl/ALU_MultiplyDivide.sv
│   ├── hdl/ALU_Shift.sv
│   ├── hdl/ALU_Logical.sv
│   ├── hdl/ALU_Count.sv
│   ├── hdl/ALU_Compare.sv
│   ├── hvl/                           # Full UVM testbench + CoverageCollector
│   └── inc/ALU_filelist.mk
├── InstructionMemory/
│   └── ...
├── DataMemory/
│   └── ...
└── README.md                          # This file
```

---

## Current Limitations & TODOs

| Item | Status | Description |
|------|--------|-------------|
| WriteBack Stage | **Stubbed** | ALU results bypass directly to register file; no `MemToReg` mux |
| Memory Interface | **Stubbed** | `MemoryRead`/`MemoryWrite` hardcoded to 0 |
| Branch Comparator | **Stubbed** | `Zero` input to ProgramCounter hardcoded to `1'b0`; branches never taken |
| Hazard Detection | **Stubbed** | `ex_Stall`/`ex_Flush` hardcoded to 0; no data forwarding |
| C Golden Model | **Empty** | `CModel/MIPS32_1CModel.c` exists but is empty |
| Load/Store | **Partial** | Instructions decoded but memory path not connected |

---

## Build

```bash
# From the MIPS32_1 directory:
make -f inc/MIPS32_1_filelist.mk
```

Uses the standard IADTM build system. See `iadtm_ip/inc/tools.mk` for simulator targets.
