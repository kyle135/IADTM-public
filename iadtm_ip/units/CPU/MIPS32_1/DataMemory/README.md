# DataMemory — MIPS32 AHB-Lite Data Memory Interface

## Overview

The `DataMemory` module is the data-side memory controller for the MIPS32_1 CPU. It bridges the CPU's execute/memory pipeline stage to an external AHB-Lite bus, translating MIPS load/store operations into proper AHB-Lite protocol transactions with byte-lane management, sign/zero extension, and atomic operation support.

## Features

| Feature | Description |
|---------|-------------|
| **Sub-word Access** | Full support for LB, LBU, LH, LHU, SB, SH with correct HSIZE encoding |
| **Byte-lane Steering** | Positions store data on correct byte lanes based on `MemoryAddress[1:0]` |
| **Sign/Zero Extension** | LB sign-extends, LBU zero-extends, LH sign-extends, LHU zero-extends |
| **Unaligned Access** | LWL/LWR/SWL/SWR with register merge for partial-word transfers |
| **Atomic Operations** | LL/SC with linked-address register for lock-free synchronization |
| **Alignment Detection** | Faults on LH/SH with odd address, LW/SW with non-word-aligned address |
| **AHB-Lite 2-Phase** | Address phase → Data phase FSM; supports slave wait states via HREADY |
| **HSEL Gating** | Bus select only asserted during active transactions (reduces switching) |
| **Little-Endian** | Standard little-endian byte ordering |

## Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `A` | 32 | Address bus width in bits |
| `D` | 32 | Data bus width in bits |

## Port Description

### CPU Pipeline Interface

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `clk` | Input | 1 | Core clock |
| `rstn` | Input | 1 | Asynchronous reset, active-low |
| `MemoryOpCode` | Input | 6 | Instruction opcode (from `MIPS32_1_hdl_pkg`) |
| `MemoryAddress` | Input | A | Effective address (base + offset from ALU) |
| `MemoryWriteData` | Input | D | Store data from register file (GPR[rt]) |
| `MemoryRegData` | Input | D | Current register value for LWL/LWR merge |
| `MemoryRead` | Input | 1 | Load request |
| `MemoryWrite` | Input | 1 | Store request |
| `MemoryReadData` | Output | D | Loaded data (extended/merged per opcode) |
| `MemoryStall` | Output | 1 | Pipeline stall — transaction in progress |
| `MemoryAlignFault` | Output | 1 | Alignment exception pulse |
| `MemorySCFail` | Output | 1 | Store-Conditional failure pulse |

### AHB-Lite Bus Interface

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `HSEL` | Output | 1 | Slave select (gated) |
| `HWRITE` | Output | 1 | Write enable |
| `HTRANS` | Output | 2 | Transfer type (IDLE / NONSEQ) |
| `HSIZE` | Output | 3 | Transfer size (byte/half/word) |
| `HPROT` | Output | 4 | Protection (fixed: data, non-priv) |
| `HADDR` | Output | A | Address |
| `HWDATA` | Output | D | Write data (byte-steered) |
| `HRDATA` | Input | D | Read data |
| `HREADY` | Input | 1 | Slave ready |

## Architecture

```mermaid
graph TD
    subgraph CPU["CPU Pipeline"]
        OP["MemoryOpCode<br/>(6-bit)"]
        ADDR["MemoryAddress<br/>(A-bit)"]
        WDATA["MemoryWriteData<br/>(D-bit)"]
        REGDATA["MemoryRegData<br/>(D-bit)"]
        RD_CTRL["MemoryRead"]
        WR_CTRL["MemoryWrite"]
    end

    subgraph DM["DataMemory Module"]
        DECODE["p_op_decode<br/>HSIZE select +<br/>Alignment check"]
        STEER["p_byte_steer<br/>Byte-lane steering<br/>(SB/SH/SWL/SWR)"]
        FSM["p_fsm_next / p_fsm_state<br/>AHB 2-Phase FSM<br/>(S_IDLE→S_ADDR→S_DATA)"]
        CAPTURE["p_capture<br/>Latch request params<br/>(op, addr, wdata, reg)"]
        EXTRACT["p_load_extract<br/>Sign/zero ext +<br/>LWL/LWR merge"]
        LLSC["p_ll_sc<br/>Linked-address<br/>register"]
        AHB_OUT["p_ahb_outputs<br/>HSEL/HTRANS/HADDR<br/>HWRITE/HWDATA"]
    end

    subgraph OUTS["CPU Response"]
        RDATA["MemoryReadData<br/>(D-bit)"]
        STALL["MemoryStall"]
        FAULT["MemoryAlignFault"]
        SCFAIL["MemorySCFail"]
    end

    subgraph BUS["AHB-Lite Bus"]
        HSEL2["HSEL"]
        HTRANS2["HTRANS"]
        HADDR2["HADDR"]
        HWDATA2["HWDATA"]
        HRDATA2["HRDATA"]
        HREADY2["HREADY"]
    end

    OP --> DECODE
    ADDR --> DECODE
    ADDR --> STEER
    WDATA --> STEER
    RD_CTRL --> FSM
    WR_CTRL --> FSM
    REGDATA --> CAPTURE

    DECODE --> FSM
    DECODE --> FAULT
    DECODE --> SCFAIL
    STEER --> CAPTURE
    FSM --> CAPTURE
    FSM --> AHB_OUT
    FSM --> STALL
    CAPTURE --> AHB_OUT
    CAPTURE --> EXTRACT
    CAPTURE --> LLSC

    AHB_OUT --> HSEL2
    AHB_OUT --> HTRANS2
    AHB_OUT --> HADDR2
    AHB_OUT --> HWDATA2

    HRDATA2 --> EXTRACT
    HREADY2 --> FSM

    EXTRACT --> RDATA
    LLSC --> DECODE
```

### FSM State Diagram

```mermaid
stateDiagram-v2
    [*] --> S_IDLE

    S_IDLE --> S_ADDR : MemoryRead | MemoryWrite<br/>(no fault, no SC fail)
    S_IDLE --> S_IDLE : No request OR<br/>align fault OR SC fail

    S_ADDR --> S_DATA : Always<br/>(address phase latched)

    S_DATA --> S_IDLE : HREADY = 1<br/>(transaction complete)
    S_DATA --> S_DATA : HREADY = 0<br/>(slave wait state)
```

### AHB-Lite Protocol Timing

```
                    ┌─── Address Phase ───┐┌─── Data Phase ────┐
           ________                        ________________________
  HSEL    ________|████████████████████████|████████████████████████|________
           ________
  HTRANS  ________|  NONSEQ  |    IDLE    |       IDLE            |________
           ________                        ________________________
  HADDR   ________|  Address  |    ---    |        ---            |________
           ________________________        ________________________
  HWDATA  ________________________|  Data  |        ---            |________
                                                    ________
  HREADY  ──────────────────────────────────────────|        |──────────────
```

### LL/SC Atomic State Machine

```mermaid
stateDiagram-v2
    [*] --> UNLINKED
    UNLINKED --> LINKED : LL completes<br/>(set ll_valid, record addr)
    LINKED --> UNLINKED : Any store completes<br/>(clear ll_valid)
    LINKED --> LINKED : LL to new addr<br/>(update ll_addr)

    state LINKED {
        [*] --> CheckSC
        CheckSC --> SC_PASS : SC addr == ll_addr
        CheckSC --> SC_FAIL : SC addr != ll_addr
    }

    state UNLINKED {
        [*] --> NoLink
        NoLink --> SC_SUPPRESSED : SC attempted<br/>(MemorySCFail = 1)
    }
```

### Store Byte-Lane Steering

```mermaid
graph LR
    subgraph INPUT["GPR rt"]
        B3["Byte 3<br/>[31:24]"]
        B2["Byte 2<br/>[23:16]"]
        B1["Byte 1<br/>[15:8]"]
        B0["Byte 0<br/>[7:0]"]
    end

    subgraph SB_MUX["SB Steering (addr 1:0)"]
        S00["00 → Lane 0"]
        S01["01 → Lane 1"]
        S10["10 → Lane 2"]
        S11["11 → Lane 3"]
    end

    subgraph HWDATA_OUT["HWDATA"]
        L3["Lane 3<br/>[31:24]"]
        L2["Lane 2<br/>[23:16]"]
        L1["Lane 1<br/>[15:8]"]
        L0["Lane 0<br/>[7:0]"]
    end

    B0 --> S00 --> L0
    B0 --> S01 --> L1
    B0 --> S10 --> L2
    B0 --> S11 --> L3
```

### Load Data Extraction

```mermaid
graph LR
    subgraph HRDATA["HRDATA from slave"]
        M3["Byte 3<br/>[31:24]"]
        M2["Byte 2<br/>[23:16]"]
        M1["Byte 1<br/>[15:8]"]
        M0["Byte 0<br/>[7:0]"]
    end

    subgraph EXTRACTOR["Extraction Logic"]
        LB_EXT["LB: sign-ext selected byte"]
        LBU_EXT["LBU: zero-ext selected byte"]
        LH_EXT["LH: sign-ext selected half"]
        LHU_EXT["LHU: zero-ext selected half"]
        LW_EXT["LW/LL: pass full word"]
        LWL_EXT["LWL: merge upper bytes with GPR"]
        LWR_EXT["LWR: merge lower bytes with GPR"]
    end

    subgraph RESULT["MemoryReadData"]
        RD["32-bit result"]
    end

    M0 --> LB_EXT
    M1 --> LB_EXT
    M2 --> LB_EXT
    M3 --> LB_EXT
    LB_EXT --> RD
    LBU_EXT --> RD
    LH_EXT --> RD
    LHU_EXT --> RD
    LW_EXT --> RD
    LWL_EXT --> RD
    LWR_EXT --> RD
```

## Supported MIPS Instructions

### Load Instructions

| Instruction | Opcode | HSIZE | Behavior |
|-------------|--------|-------|----------|
| `LB` | `6'h20` | Byte | Load byte, sign-extend to 32-bit |
| `LBU` | `6'h24` | Byte | Load byte, zero-extend to 32-bit |
| `LH` | `6'h21` | Half | Load halfword, sign-extend (must be 2-aligned) |
| `LHU` | `6'h25` | Half | Load halfword, zero-extend (must be 2-aligned) |
| `LW` | `6'h23` | Word | Load word (must be 4-aligned) |
| `LL` | `6'h30` | Word | Load linked — sets link register for SC |
| `LWL` | `6'h22` | Word | Load word left — merge upper bytes |
| `LWR` | `6'h26` | Word | Load word right — merge lower bytes |

### Store Instructions

| Instruction | Opcode | HSIZE | Behavior |
|-------------|--------|-------|----------|
| `SB` | `6'h28` | Byte | Store byte to addressed lane |
| `SH` | `6'h29` | Half | Store halfword (must be 2-aligned) |
| `SW` | `6'h2B` | Word | Store word (must be 4-aligned) |
| `SC` | `6'h38` | Word | Store conditional — succeeds only if link valid |
| `SWL` | `6'h2A` | Word | Store word left — partial upper bytes |
| `SWR` | `6'h2E` | Word | Store word right — partial lower bytes |

## Byte-Lane Steering (Little-Endian)

### Store Byte (SB)

```
addr[1:0] = 00 → HWDATA = {24'b0, rt[7:0]}       → writes byte 0
addr[1:0] = 01 → HWDATA = {16'b0, rt[7:0], 8'b0}  → writes byte 1
addr[1:0] = 10 → HWDATA = { 8'b0, rt[7:0], 16'b0} → writes byte 2
addr[1:0] = 11 → HWDATA = {rt[7:0], 24'b0}         → writes byte 3
```

### Store Halfword (SH)

```
addr[1] = 0 → HWDATA = {16'b0, rt[15:0]}     → writes bytes [1:0]
addr[1] = 1 → HWDATA = {rt[15:0], 16'b0}      → writes bytes [3:2]
```

## Load Data Extraction (Little-Endian)

### Load Byte (LB / LBU)

```
addr[1:0] = 00 → result = sign/zero_ext(HRDATA[ 7: 0])
addr[1:0] = 01 → result = sign/zero_ext(HRDATA[15: 8])
addr[1:0] = 10 → result = sign/zero_ext(HRDATA[23:16])
addr[1:0] = 11 → result = sign/zero_ext(HRDATA[31:24])
```

## LL/SC Atomic Operations

The linked-address register tracks LL (Load Linked) and SC (Store Conditional) for lock-free synchronization:

1. **LL** sets `ll_valid_r = 1` and records word address in `ll_addr_r`
2. **SC** checks that `ll_valid_r == 1` AND `ll_addr_r == target_word_address`
   - **Pass**: SC proceeds as a normal store, `MemorySCFail = 0`
   - **Fail**: SC is suppressed (no bus transaction), `MemorySCFail = 1`
3. Any completing store (including a successful SC) clears the link

## Alignment Rules

| Access Type | Constraint | Fault Condition |
|-------------|-----------|-----------------|
| Byte (LB/LBU/SB) | None | Never |
| Halfword (LH/LHU/SH) | 2-byte aligned | `addr[0] != 0` |
| Word (LW/SW/LL/SC) | 4-byte aligned | `addr[1:0] != 00` |
| Unaligned (LWL/LWR/SWL/SWR) | None | Never |

## UVM Verification Environment

A complete UVM testbench verifies all DataMemory features using a dual-agent architecture.

### Testbench Architecture

```mermaid
graph TD
    subgraph TB["DataMemory_uvm_tb"]
        CLK["Clock / Reset<br/>Generation"]
        DUT["DataMemory<br/>DUT"]
        INTF["DataMemoryInterface"]

        CLK --> INTF
        INTF --> DUT
    end

    subgraph TEST["DataMemoryTest"]
        CFG["DataMemoryConfig"]

        subgraph ENV["DataMemoryEnvironment"]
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

    CPU_DRV -- "drive requests" --> INTF
    INTF -- "observe" --> CPU_MON
    AHB_DRV -- "slave response" --> INTF
    INTF -- "observe" --> AHB_MON
```

### Testbench Components

| Component | File | Description |
|-----------|------|-------------|
| **Interface** | `hvl/Interface/src/DataMemoryInterface.sv` | SV interface carrying CPU + AHB signals with drive/reset tasks |
| **Config** | `hvl/Config/src/DataMemoryConfig.svh` | `uvm_object` with DUT parameters and test iteration counts |
| **CPU Seq Item** | `hvl/SequenceItems/src/DataMemoryCPUSequenceItem.svh` | Randomized opcode/address/data with alignment and opcode constraints |
| **AHB Seq Item** | `hvl/SequenceItems/src/DataMemoryAHBSequenceItem.svh` | AHB bus transaction with randomized wait states |
| **CPU Driver** | `hvl/Driver/src/DataMemoryCPUDriver.svh` | Active driver: gets items from sequencer, waits for stall deassert |
| **AHB Driver** | `hvl/Driver/src/DataMemoryAHBDriver.svh` | Reactive AHB slave with byte-addressable memory, random wait states |
| **CPU Monitor** | `hvl/Monitor/src/DataMemoryCPUMonitor.svh` | Observes CPU requests and responses, detects faults/SC-fail |
| **AHB Monitor** | `hvl/Monitor/src/DataMemoryAHBMonitor.svh` | Captures AHB address and data phases |
| **CPU Agent** | `hvl/Agent/src/DataMemoryCPUAgent.svh` | Active agent with sequencer, driver, monitor |
| **AHB Agent** | `hvl/Agent/src/DataMemoryAHBAgent.svh` | Reactive agent (no sequencer) with driver and monitor |
| **ScoreBoard** | `hvl/ScoreBoard/src/DataMemoryScoreBoard.svh` | Reference model with load prediction, store tracking, LL/SC, coverage |
| **Environment** | `hvl/Environment/src/DataMemoryEnvironment.svh` | Instantiates agents and scoreboard, connects analysis ports |
| **Sequences** | `hvl/Sequence/src/DataMemorySequence.svh` | 6 sequence classes (directed, sub-word, unaligned, atomic, fault, random) |
| **Test** | `hvl/Test/src/DataMemoryTest.svh` | 6-phase test exercising all DUT features |
| **Package** | `hvl/DataMemoryHDL_pkg.sv` | UVM package with all includes in dependency order |
| **TB Top** | `hvl/DataMemory_uvm_tb.sv` | Top-level module: clock/reset, DUT, config_db, `run_test` |

### Test Phases

```mermaid
graph LR
    P1["Phase 1<br/>Directed Word<br/>Store/Load"]
    P2["Phase 2<br/>Sub-Word Access<br/>LB/LBU/LH/LHU<br/>SB/SH"]
    P3["Phase 3<br/>Unaligned Access<br/>LWL/LWR<br/>SWL/SWR"]
    P4["Phase 4<br/>Atomic LL/SC<br/>Pass + Fail"]
    P5["Phase 5<br/>Alignment Fault<br/>Injection"]
    P6["Phase 6<br/>Random Stress<br/>Test"]

    P1 --> P2 --> P3 --> P4 --> P5 --> P6
```

### Scoreboard Verification Flow

```mermaid
graph TD
    CPU_ITEM["CPU Seq Item<br/>from CPU Monitor"]

    CPU_ITEM --> CHK_FAULT{"Alignment<br/>fault?"}

    CHK_FAULT -- "Yes" --> VERIFY_FAULT["Compare with<br/>expected fault"]
    CHK_FAULT -- "No" --> CHK_SC{"SC opcode?"}

    CHK_SC -- "Yes" --> CHK_LINK{"Link valid &<br/>addr match?"}
    CHK_SC -- "No" --> CHK_DIR{"Load or<br/>Store?"}

    CHK_LINK -- "SC Pass" --> APPLY_SC["Apply store to<br/>ref memory +<br/>invalidate link"]
    CHK_LINK -- "SC Fail" --> LOG_SC["Log SC fail<br/>(no store)"]

    CHK_DIR -- "Load" --> PREDICT["predict_load()<br/>byte extract +<br/>sign/zero ext +<br/>LWL/LWR merge"]
    CHK_DIR -- "Store" --> APPLY_ST["apply_store()<br/>to ref memory +<br/>invalidate link"]

    PREDICT --> COMPARE["Compare DUT<br/>read_data vs<br/>expected"]

    COMPARE --> PASS_FAIL["PASS / FAIL"]
    VERIFY_FAULT --> PASS_FAIL
    APPLY_SC --> PASS_FAIL
    LOG_SC --> PASS_FAIL
    APPLY_ST --> PASS_FAIL
```

### Functional Coverage

The scoreboard collects functional coverage across:

| Coverpoint | Bins | Description |
|------------|------|-------------|
| `cp_opcode` | 14 | All load/store opcodes (LB, LBU, LH, LHU, LW, LL, LWL, LWR, SB, SH, SW, SC, SWL, SWR) |
| `cp_byte_offset` | 4 | Address byte offset `addr[1:0]` = 00, 01, 10, 11 |
| `cp_align_fault` | 2 | Alignment fault triggered / not triggered |
| `cp_sc_fail` | 2 | SC pass / SC fail |
| `cp_direction` | 3 | Load, store, idle |
| `cp_ahb_wait` | 5 | AHB wait state count (0, 1, 2, 3, 4+) |
| `cx_op_offset` | cross | Opcode × byte offset cross coverage |

## Integration Notes

The module imports `MIPS32_1_hdl_pkg` for load/store opcode constants (`LB_OP`, `SW_OP`, etc.). The top-level `MIPS32_1.sv` must provide:

- `MemoryOpCode` — the instruction opcode (`Instruction[31:26]`) piped through the EX stage
- `MemoryAddress` — effective address from ALU (base register + sign-extended offset)
- `MemoryWriteData` — GPR[rt] value piped through the EX stage
- `MemoryRegData` — current GPR[rt] value needed for LWL/LWR register merge
- `MemoryRead` / `MemoryWrite` — decoded from the opcode in the EX stage

These signals are currently stubbed to zero in `MIPS32_1.sv` and need ALU/pipeline enhancements to become functional.

## File Structure

```
DataMemory/
├── README.md                                   # This file
├── hdl/
│   └── DataMemory.sv                           # RTL source
├── hvl/
│   ├── DataMemoryHDL_pkg.sv                    # UVM package (all includes)
│   ├── DataMemory_uvm_tb.sv                    # Top-level testbench
│   ├── Agent/
│   │   └── src/
│   │       ├── DataMemoryCPUAgent.svh          # CPU agent (active)
│   │       └── DataMemoryAHBAgent.svh          # AHB agent (reactive)
│   ├── Config/
│   │   └── src/
│   │       └── DataMemoryConfig.svh            # Configuration object
│   ├── Driver/
│   │   └── src/
│   │       ├── DataMemoryCPUDriver.svh         # CPU-side driver
│   │       └── DataMemoryAHBDriver.svh         # AHB slave driver
│   ├── Environment/
│   │   └── src/
│   │       └── DataMemoryEnvironment.svh       # UVM environment
│   ├── Interface/
│   │   └── src/
│   │       └── DataMemoryInterface.sv          # SV interface
│   ├── Monitor/
│   │   └── src/
│   │       ├── DataMemoryCPUMonitor.svh        # CPU-side monitor
│   │       └── DataMemoryAHBMonitor.svh        # AHB-side monitor
│   ├── ScoreBoard/
│   │   └── src/
│   │       └── DataMemoryScoreBoard.svh        # Scoreboard + coverage
│   ├── Sequence/
│   │   └── src/
│   │       └── DataMemorySequence.svh          # All sequences
│   ├── SequenceItems/
│   │   └── src/
│   │       ├── DataMemoryCPUSequenceItem.svh   # CPU transaction item
│   │       └── DataMemoryAHBSequenceItem.svh   # AHB transaction item
│   └── Test/
│       └── src/
│           └── DataMemoryTest.svh              # UVM test
└── inc/                                        # Include files (if needed)
```

## Dependencies

- `MIPS32_1_hdl_pkg` — provides `LB_OP`, `LBU_OP`, `LH_OP`, `LHU_OP`, `LW_OP`, `LL_OP`, `LWL_OP`, `LWR_OP`, `SB_OP`, `SH_OP`, `SW_OP`, `SC_OP`, `SWL_OP`, `SWR_OP` opcode parameters

## Improvement History

**Rev 0** (Original): Purely combinational pass-through. `HSIZE` hardcoded to word. `HSEL` always asserted. No sub-word access, no alignment checks, no LL/SC, no protocol compliance.

**Rev 1**: Full rewrite with AHB-Lite FSM, sub-word access, byte steering, sign extension, LWL/LWR/SWL/SWR, LL/SC atomics, alignment fault detection, and HSEL gating.

**Rev 2** (Current): Added complete UVM verification environment with dual-agent architecture (active CPU agent + reactive AHB slave), reference memory model scoreboard, functional coverage, and six directed/random test sequences.
