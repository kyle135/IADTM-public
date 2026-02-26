# InstructionMemory — MIPS32 AHB-Lite Instruction Fetch Unit

## Overview

The `InstructionMemory` module is the instruction-side memory controller for the MIPS32_1 CPU. It translates instruction fetch requests from the program counter into AHB-Lite bus transactions, handles pipeline stall/flush interactions, and provides a registered instruction hold register so fetched instructions survive downstream stalls.

## Features

| Feature | Description |
|---------|-------------|
| **AHB-Lite 2-Phase Protocol** | Proper address phase → data phase FSM with HREADY wait-state support |
| **HSEL Gating** | Bus select only asserted during active fetch requests (reduces switching power) |
| **Instruction Hold Register** | Latches fetched instruction — holds value during pipeline stalls |
| **Flush Suppression** | In-flight fetches discarded when flush arrives mid-transaction |
| **Qualified InstructionValid** | Valid signal properly accounts for stall, flush, and FSM state |
| **Word-Alignment Enforcement** | Forces `HADDR[1:0] = 00` regardless of PC input |
| **Registered Outputs** | Pipeline outputs driven from flip-flops for timing closure |
| **Read-Only** | `HWRITE` permanently tied to `0`; `HWDATA` tied to zero |

## Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `A` | 32 | Address bus width in bits |
| `D` | 32 | Data bus width in bits (instruction width) |

## Port Description

### Pipeline Control

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `clk` | Input | 1 | Core clock |
| `rstn` | Input | 1 | Asynchronous reset, active-low |
| `Stall` | Input | 1 | Hold current instruction, suppress new fetch |
| `Flush` | Input | 1 | Discard in-flight fetch, invalidate output |
| `ProgramCounter` | Input | A | Instruction address from PC unit |

### AHB-Lite Interface

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `HSEL` | Output | 1 | Slave select (gated by fetch state) |
| `HWRITE` | Output | 1 | Write enable (always 0 — read-only) |
| `HTRANS` | Output | 2 | Transfer type (IDLE / NONSEQ) |
| `HSIZE` | Output | 3 | Transfer size (always word = `3'b010`) |
| `HPROT` | Output | 4 | Protection (instruction fetch, non-priv) |
| `HADDR` | Output | A | Word-aligned fetch address |
| `HWDATA` | Output | D | Write data (always 0) |
| `HRDATA` | Input | D | Read data from instruction memory |
| `HREADY` | Input | 1 | Slave ready |

### Pipeline Outputs

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `InstructionValid` | Output | 1 | Fetched instruction is valid and ready |
| `Instruction` | Output | D | The fetched instruction word |

## Architecture

```mermaid
graph TD
    subgraph CPU["CPU Pipeline"]
        PC["ProgramCounter<br/>(A-bit)"]
        STALL_IN["Stall"]
        FLUSH_IN["Flush"]
    end

    subgraph IFU["InstructionMemory Module"]
        DECODE["p_ahb_outputs<br/>HSEL / HTRANS /<br/>HADDR generation"]
        FSM["p_fsm_next / p_fsm_state<br/>AHB 2-Phase FSM<br/>(S_IDLE→S_ADDR→S_DATA)"]
        CAPTURE["p_capture<br/>Latch fetch addr +<br/>track flush_pending"]
        HOLD["p_instr_hold<br/>Instruction Hold<br/>Register"]
        FLUSH_LOGIC["Flush Suppression<br/>(flush_pending_r)"]
    end

    subgraph OUTS["Pipeline Outputs"]
        IVAL["InstructionValid"]
        INST["Instruction<br/>(D-bit)"]
    end

    subgraph BUS["AHB-Lite Bus"]
        HSEL2["HSEL"]
        HTRANS2["HTRANS"]
        HADDR2["HADDR"]
        HRDATA2["HRDATA"]
        HREADY2["HREADY"]
    end

    PC --> DECODE
    STALL_IN --> FSM
    FLUSH_IN --> FSM
    FLUSH_IN --> FLUSH_LOGIC
    FLUSH_IN --> HOLD

    DECODE --> FSM
    FSM --> CAPTURE
    FSM --> DECODE
    FSM --> HOLD
    CAPTURE --> FLUSH_LOGIC

    DECODE --> HSEL2
    DECODE --> HTRANS2
    DECODE --> HADDR2

    HRDATA2 --> HOLD
    HREADY2 --> FSM

    FLUSH_LOGIC --> HOLD
    HOLD --> IVAL
    HOLD --> INST
```

### FSM State Diagram

```mermaid
stateDiagram-v2
    [*] --> S_IDLE

    S_IDLE --> S_ADDR : ~Stall & ~Flush<br/>(start fetch)
    S_IDLE --> S_IDLE : Stall | Flush<br/>(suppress fetch)

    S_ADDR --> S_DATA : Always<br/>(address phase latched)

    S_DATA --> S_IDLE : HREADY = 1<br/>(fetch complete)
    S_DATA --> S_DATA : HREADY = 0<br/>(slave wait state)
```

### AHB-Lite Protocol Timing (Normal Fetch)

```
              ┌─ Address Phase ─┐┌── Data Phase ──┐
     ________                    ____________________
HSEL ________|████████████████████████████████████████|________
     ________
HTRANS______|  NONSEQ  |   IDLE  |      IDLE       |________
     ________                    ____________________
HADDR ______|   PC     |   ---   |       ---       |________
                                          ________
HREADY ──────────────────────────────────|        |──────────
                                          ________
InstrValid ______________________________|████████|__________
```

### Pipeline Interaction

```mermaid
flowchart TD
    A[S_IDLE: Check Stall & Flush] --> B{Stall or Flush?}
    B -->|Yes| A
    B -->|No| C[S_ADDR: Present HADDR + HTRANS=NONSEQ]
    C --> D[S_DATA: Wait for HREADY]
    D --> E{HREADY?}
    E -->|No| D
    E -->|Yes| F{Flush pending?}
    F -->|Yes| G[Discard HRDATA, InstrValid=0]
    F -->|No| H[Latch HRDATA, InstrValid=1]
    G --> A
    H --> I{Stall?}
    I -->|Yes| J[Hold instruction in register]
    I -->|No| A
    J --> I
```

### Flush Suppression State Machine

```mermaid
stateDiagram-v2
    [*] --> NO_FLUSH
    NO_FLUSH --> FLUSH_PENDING : Flush arrives during<br/>S_ADDR or S_DATA
    NO_FLUSH --> NO_FLUSH : Normal fetch<br/>(no flush)

    FLUSH_PENDING --> NO_FLUSH : Fetch completes<br/>(HRDATA discarded)
    FLUSH_PENDING --> FLUSH_PENDING : Still in S_ADDR<br/>or S_DATA

    state NO_FLUSH {
        [*] --> Normal
        Normal --> Capture : S_DATA + HREADY<br/>(latch instruction)
    }

    state FLUSH_PENDING {
        [*] --> Suppress
        Suppress --> Discard : S_DATA + HREADY<br/>(clear instr_valid)
    }
```

## Stall / Flush Behavior

| Condition | Effect |
|-----------|--------|
| `Stall = 1` at S_IDLE | No new fetch issued; FSM stays in S_IDLE |
| `Stall = 1` at S_DATA complete | Instruction latched in hold register; `InstructionValid` stays high |
| `Flush = 1` at S_IDLE | No new fetch; held instruction invalidated |
| `Flush = 1` during S_ADDR/S_DATA | `flush_pending_r` set; result discarded on completion |
| Both Stall and Flush | Flush takes priority — instruction invalidated |

## UVM Verification Environment

A complete UVM testbench verifies all InstructionMemory features using a dual-agent architecture.

### Testbench Architecture

```mermaid
graph TD
    subgraph TB["InstructionMemory_uvm_tb"]
        CLK["Clock / Reset<br/>Generation"]
        DUT["InstructionMemory<br/>DUT"]
        INTF["InstructionMemoryInterface"]

        CLK --> INTF
        INTF --> DUT
    end

    subgraph TEST["InstructionMemoryTest"]
        CFG["InstructionMemoryConfig"]

        subgraph ENV["InstructionMemoryEnvironment"]
            subgraph CPU_AGT["CPU Agent (Active)"]
                CPU_SQR["Sequencer"]
                CPU_DRV["CPU Driver"]
                CPU_MON["CPU Monitor"]
                CPU_SQR --> CPU_DRV
            end

            subgraph AHB_AGT["AHB Agent (Reactive)"]
                AHB_DRV["AHB Driver<br/>(Slave Memory)"]
                AHB_MON["AHB Monitor"]
            end

            SCB["ScoreBoard<br/>+ Coverage"]

            CPU_MON -- "cpu_ap" --> SCB
            AHB_MON -- "ahb_ap" --> SCB
        end
    end

    CPU_DRV -- "drive PC/Stall/Flush" --> INTF
    INTF -- "observe" --> CPU_MON
    AHB_DRV -- "slave response" --> INTF
    INTF -- "observe" --> AHB_MON
```

### Testbench Components

| Component | File | Description |
|-----------|------|-------------|
| **Interface** | `hvl/Interface/src/InstructionMemoryInterface.sv` | SV interface carrying pipeline + AHB signals with drive/reset tasks |
| **Config** | `hvl/Config/src/InstructionMemoryConfig.svh` | `uvm_object` with DUT parameters and test iteration counts |
| **CPU Seq Item** | `hvl/SequenceItems/src/InstructionMemoryCPUSequenceItem.svh` | Randomized PC/stall/flush with word-alignment constraints |
| **AHB Seq Item** | `hvl/SequenceItems/src/InstructionMemoryAHBSequenceItem.svh` | AHB bus transaction with randomized wait states |
| **CPU Driver** | `hvl/Driver/src/InstructionMemoryCPUDriver.svh` | Active driver: drives ProgramCounter, Stall, Flush |
| **AHB Driver** | `hvl/Driver/src/InstructionMemoryAHBDriver.svh` | Reactive AHB slave with word-addressable instruction memory model |
| **CPU Monitor** | `hvl/Monitor/src/InstructionMemoryCPUMonitor.svh` | Observes InstructionValid/Instruction and flush events |
| **AHB Monitor** | `hvl/Monitor/src/InstructionMemoryAHBMonitor.svh` | Captures AHB address and data phases |
| **CPU Agent** | `hvl/Agent/src/InstructionMemoryCPUAgent.svh` | Active agent with sequencer, driver, monitor |
| **AHB Agent** | `hvl/Agent/src/InstructionMemoryAHBAgent.svh` | Reactive agent (no sequencer) with driver and monitor |
| **ScoreBoard** | `hvl/ScoreBoard/src/InstructionMemoryScoreBoard.svh` | Reference instruction memory, fetch verification, AHB protocol checks, coverage |
| **Environment** | `hvl/Environment/src/InstructionMemoryEnvironment.svh` | Instantiates agents and scoreboard, connects analysis ports |
| **Sequences** | `hvl/Sequence/src/InstructionMemorySequence.svh` | 5 sequence classes (directed, stall, flush, wait-state, random) |
| **Test** | `hvl/Test/src/InstructionMemoryTest.svh` | 5-phase test exercising all DUT features |
| **Package** | `hvl/InstructionMemoryHDL_pkg.sv` | UVM package with all includes in dependency order |
| **TB Top** | `hvl/InstructionMemory_uvm_tb.sv` | Top-level module: clock/reset, DUT, config_db, `run_test` |

### Test Phases

```mermaid
graph LR
    P1["Phase 1<br/>Directed Sequential<br/>Fetch"]
    P2["Phase 2<br/>Pipeline Stall<br/>Hold Register"]
    P3["Phase 3<br/>Pipeline Flush<br/>Suppression"]
    P4["Phase 4<br/>AHB Wait<br/>States"]
    P5["Phase 5<br/>Random Stress<br/>Test"]

    P1 --> P2 --> P3 --> P4 --> P5
```

### Scoreboard Verification Flow

```mermaid
graph TD
    CPU_ITEM["CPU Seq Item<br/>from CPU Monitor"]

    CPU_ITEM --> CHK_FLUSH{"Flush<br/>active?"}

    CHK_FLUSH -- "Yes" --> VERIFY_FLUSH["Verify InstructionValid = 0<br/>(flush invalidates)"]
    CHK_FLUSH -- "No" --> CHK_VALID{"InstructionValid?"}

    CHK_VALID -- "Yes" --> PREDICT["Lookup ref_instr_mem<br/>at PC address"]
    CHK_VALID -- "No" --> LOG_IDLE["Log idle cycle<br/>(no action)"]

    PREDICT --> COMPARE["Compare DUT<br/>Instruction vs<br/>expected"]

    COMPARE --> PASS_FAIL["PASS / FAIL"]
    VERIFY_FLUSH --> PASS_FAIL
    LOG_IDLE --> PASS_FAIL

    AHB_ITEM["AHB Seq Item<br/>from AHB Monitor"]

    AHB_ITEM --> PROTO_CHK["Protocol Checks:<br/>HSEL=1, HTRANS=NONSEQ,<br/>HWRITE=0, HSIZE=word,<br/>HADDR word-aligned"]
    AHB_ITEM --> REF_STORE["Store address→instruction<br/>in ref_instr_mem"]

    PROTO_CHK --> PASS_FAIL
    REF_STORE --> PASS_FAIL
```

### Functional Coverage

The scoreboard collects functional coverage across:

| Coverpoint | Bins | Description |
|------------|------|-------------|
| `cp_instr_valid` | 2 | Instruction valid / not valid |
| `cp_stall` | 2 | Pipeline stalled / not stalled |
| `cp_flush` | 2 | Pipeline flushed / not flushed |
| `cp_addr_offset` | 4 | PC word offset `PC[3:2]` = 00, 01, 10, 11 |
| `cp_ahb_wait` | 5 | AHB wait state count (0, 1, 2, 3, 4+) |
| `cx_stall_valid` | cross | Stall × InstructionValid cross coverage |
| `cx_flush_valid` | cross | Flush × InstructionValid cross coverage |

## Differences from Previous Version

| Aspect | Before (Rev 0) | After (Rev 1) |
|--------|----------------|---------------|
| **Protocol** | Purely combinational | AHB-Lite 2-phase FSM (S_IDLE → S_ADDR → S_DATA) |
| **HSEL** | Always `1'b1` | Gated — only during active fetch |
| **HTRANS** | Combinational ternary | FSM-driven; NONSEQ in S_IDLE→S_ADDR only |
| **Instruction output** | `assign Instruction = HRDATA` | Registered hold register (`instr_r`) |
| **InstructionValid** | `assign InstructionValid = HREADY` | Qualified by FSM state, flush, stall |
| **Stall handling** | HTRANS → IDLE (but instruction lost) | Hold register preserves instruction during stall |
| **Flush handling** | HTRANS → IDLE (in-flight not cancelled) | `flush_pending_r` tracks and discards in-flight fetch |
| **Address alignment** | Raw PC passed through | `{PC[A-1:2], 2'b00}` enforces word alignment |
| **HPROT comment** | "Data Access" (misleading) | Instruction fetch (corrected documentation) |
| **Port typo** | "Reqeuster" | "Requester" |

## File Structure

```
InstructionMemory/
├── README.md                                       # This file
├── hdl/
│   └── InstructionMemory.sv                        # RTL source
├── hvl/
│   ├── InstructionMemoryHDL_pkg.sv                 # UVM package (all includes)
│   ├── InstructionMemory_uvm_tb.sv                 # Top-level testbench
│   ├── Agent/
│   │   └── src/
│   │       ├── InstructionMemoryCPUAgent.svh       # CPU agent (active)
│   │       └── InstructionMemoryAHBAgent.svh       # AHB agent (reactive)
│   ├── Config/
│   │   └── src/
│   │       └── InstructionMemoryConfig.svh         # Configuration object
│   ├── Driver/
│   │   └── src/
│   │       ├── InstructionMemoryCPUDriver.svh      # CPU-side driver
│   │       └── InstructionMemoryAHBDriver.svh      # AHB slave driver
│   ├── Environment/
│   │   └── src/
│   │       └── InstructionMemoryEnvironment.svh    # UVM environment
│   ├── Interface/
│   │   └── src/
│   │       └── InstructionMemoryInterface.sv       # SV interface
│   ├── Monitor/
│   │   └── src/
│   │       ├── InstructionMemoryCPUMonitor.svh     # CPU-side monitor
│   │       └── InstructionMemoryAHBMonitor.svh     # AHB-side monitor
│   ├── ScoreBoard/
│   │   └── src/
│   │       └── InstructionMemoryScoreBoard.svh     # Scoreboard + coverage
│   ├── Sequence/
│   │   └── src/
│   │       └── InstructionMemorySequence.svh       # All sequences
│   ├── SequenceItems/
│   │   └── src/
│   │       ├── InstructionMemoryCPUSequenceItem.svh # CPU transaction item
│   │       └── InstructionMemoryAHBSequenceItem.svh # AHB transaction item
│   └── Test/
│       └── src/
│           └── InstructionMemoryTest.svh           # UVM test
└── inc/                                            # Include files (if needed)
```

## Dependencies

None — the InstructionMemory module is self-contained. It interfaces with:
- **ProgramCounter** (upstream) — provides fetch address
- **InstructionDecoder** (downstream) — consumes `Instruction` and `InstructionValid`
- **External AHB-Lite instruction memory** — provides `HRDATA` and `HREADY`

## Integration Notes

The module is instantiated in `MIPS32_1.sv` as `u_InstructionMemory` with:
- `Stall` driven by `if_Stall` (from InstructionDecoder back-pressure)
- `Flush` driven by `if_Flush` (from branch/jump resolution)
- `ProgramCounter` driven by `if_ProgramCounter` (from ProgramCounter unit)
- AHB signals mapped to `i_HSEL`, `i_HWRITE`, `i_HTRANS`, etc.
- Outputs `if_Instruction` and `if_InstructionValid` feed the InstructionDecoder

## Improvement History

**Rev 0** (Original): Purely combinational pass-through. `HSEL` always asserted. `HTRANS` driven by ternary. Direct `HRDATA` → `Instruction` wire. No stall hold, no flush suppression, no protocol compliance.

**Rev 1**: Full rewrite with AHB-Lite 2-phase FSM, HSEL gating, instruction hold register, flush suppression with `flush_pending_r`, word-alignment enforcement, qualified `InstructionValid`.

**Rev 2** (Current): Added complete UVM verification environment with dual-agent architecture (active CPU pipeline agent + reactive AHB slave), reference instruction memory scoreboard, functional coverage, and five directed/random test sequences covering sequential fetch, stall hold, flush suppression, AHB wait states, and random stress.
