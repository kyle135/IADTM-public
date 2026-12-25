# data_memory — MIPS32 AHB-Lite Data Memory Interface

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

## Overview

The `data_memory` module is the data-side memory controller for the mips32_1 CPU. It bridges the CPU's execute/memory pipeline stage to an external AHB-Lite bus, translating MIPS load/store operations into proper AHB-Lite protocol transactions with byte-lane management, sign/zero extension, and atomic operation support.

## Features

| Feature | Description |
|---------|-------------|
| **Sub-word Access** | Full support for LB, LBU, LH, LHU, SB, SH with correct HSIZE encoding |
| **Byte-lane Steering** | Positions store data on correct byte lanes based on `memory_address[1:0]` |
| **Sign/Zero Extension** | LB sign-extends, LBU zero-extends, LH sign-extends, LHU zero-extends |
| **Unaligned Access** | LWL/LWR/SWL/SWR with register merge for partial-word transfers |
| **Atomic Operations** | LL/SC with a linked-address register, cleared by any store and by `ll_invalidate` (another master's store) |
| **Alignment Detection** | Faults on LH/LHU/SH with an odd address and LW/SW/LL/SC/LWC1/SWC1/LWC2/SWC2 with a non-word-aligned address; a faulting access never reaches the bus |
| **AHB-Lite 2-Phase** | Address phase issued from `S_IDLE`, data phase in `S_DATA`, a second beat (`S_ADDR2`) for SWL/SWR when needed, then one holdoff cycle; HREADY wait states |
| **Sequential Bursts** | Back-to-back aligned word accesses to consecutive addresses go out as SEQ beats |
| **Cacheable Attribute** | HPROT[3] = `memory_cacheable` (the DMMU's attribute) |
| **HSEL Gating** | Bus select only asserted during active transactions (reduces switching) |
| **Byte Order** | Little-endian by default; `BIG_ENDIAN = 1` selects big-endian (BE-32) by swizzling the low address bits before the lane logic |

## Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `A` | 32 | Address bus width in bits |
| `D` | 32 | Data bus width in bits |
| `WRITE_STROBES` | 0 | 1: SWL/SWR go out as one word beat whose bytes `HWSTRB` names; 0: as AHB-Lite beats |
| `POSTED_STORES` | 0 | 1: a single-beat store leaves EX into a two-entry buffer; 2: and an address phase may overlap a posted store's data phase ([load and store plan](../doc/MIPS32_1_LOAD_STORE_PLAN.md#as-built-the-cores-half)). `make verilator_posted_smoke` tests all three |
| `BIG_ENDIAN` | 0 | 1: big-endian (BE-32) byte lanes ([Big-Endian Option](#big-endian-option)); 0: little-endian |

## Port Description

### CPU Pipeline Interface

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `clk` | Input | 1 | Core clock |
| `rst_n` | Input | 1 | Asynchronous reset, active-low |
| `ll_invalidate` | Input | 1 | Another master's store completed: clear the LL link |
| `memory_op_code` | Input | 6 | Instruction opcode (from `mips32_1_hdl_pkg`) |
| `memory_op_class` | Input | 3 | The opcode decoded beforehand: {SC, a word that must be aligned, a halfword}. Used with `ADDRESS_PIPE = 1` only |
| `memory_address` | Input | A | Physical address (after the DMMU) |
| `memory_cacheable` | Input | 1 | That address is cacheable (HPROT[3]) |
| `memory_write_data` | Input | D | Store data from register file (GPR[rt]) |
| `memory_reg_data` | Input | D | Current register value for LWL/LWR merge |
| `memory_read` | Input | 1 | Load request |
| `memory_write` | Input | 1 | Store request |
| `memory_read_data` | Output | D | Loaded data (extended/merged per opcode) |
| `memory_stall` | Output | 1 | Pipeline stall — transaction in progress |
| `memory_align_fault` | Output | 1 | Alignment exception pulse |
| `memory_sc_fail` | Output | 1 | Store-Conditional failure pulse |
| `memory_load_done` | Output | 1 | A load's read returned: its holdoff cycle, the one in which it leaves EX (for EJTAG data breakpoints) |
| `memory_load_bus` | Output | D | The bus word that load read, as on `HRDATA` (for EJTAG data breakpoints' value compare) |
| `memory_bus_error` | Output | 1 | In the holdoff cycle: a beat of the access ended with `HRESP` high (never for a posted store) |

### AHB-Lite Bus Interface

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `HSEL` | Output | 1 | Slave select (gated) |
| `HWRITE` | Output | 1 | Write enable |
| `HTRANS` | Output | 2 | Transfer type (IDLE / NONSEQ / SEQ) |
| `HSIZE` | Output | 3 | Transfer size (byte/half/word) |
| `HPROT` | Output | 4 | `{cacheable, 3'b011}` |
| `HADDR` | Output | A | Address |
| `HWDATA` | Output | D | Write data (byte-steered) |
| `HRDATA` | Input | D | Read data |
| `HREADY` | Input | 1 | Slave ready |
| `HRESP` | Input | 1 | Bus error, sampled with `HREADY` |

## Architecture

```mermaid
graph TD
    subgraph CPU["CPU Pipeline"]
        OP["memory_op_code<br/>(6-bit)"]
        ADDR["memory_address<br/>(A-bit)"]
        WDATA["memory_write_data<br/>(D-bit)"]
        REGDATA["memory_reg_data<br/>(D-bit)"]
        RD_CTRL["memory_read"]
        WR_CTRL["memory_write"]
    end

    subgraph DM["data_memory Module"]
        DECODE["p_op_decode<br/>HSIZE select +<br/>Alignment check"]
        STEER["p_byte_steer<br/>Byte-lane steering<br/>(SB/SH/SWL/SWR)"]
        FSM["p_fsm_next / p_fsm_state<br/>AHB 2-Phase FSM<br/>(S_IDLE→S_ADDR→S_DATA)"]
        CAPTURE["p_capture<br/>Latch request params<br/>(op, addr, wdata, reg)"]
        EXTRACT["p_load_extract<br/>Sign/zero ext +<br/>LWL/LWR merge"]
        LLSC["p_ll_sc<br/>Linked-address<br/>register"]
        AHB_OUT["p_ahb_outputs<br/>HSEL/HTRANS/HADDR<br/>HWRITE/HWDATA"]
    end

    subgraph OUTS["CPU Response"]
        RDATA["memory_read_data<br/>(D-bit)"]
        STALL["memory_stall"]
        FAULT["memory_align_fault"]
        SCFAIL["memory_sc_fail"]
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

    S_IDLE --> S_DATA : request, no fault, no SC fail,<br/>not the holdoff cycle, HREADY<br/>(address phase issued from S_IDLE)
    S_IDLE --> S_IDLE : No request OR<br/>align fault OR SC fail
    S_DATA --> S_ADDR2 : HREADY, SWL/SWR second beat needed
    S_ADDR2 --> S_DATA : HREADY<br/>(second address phase)
    S_DATA --> S_IDLE : HREADY, last beat<br/>(next cycle is the holdoff cycle)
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
        NoLink --> SC_SUPPRESSED : SC attempted<br/>(memory_sc_fail = 1)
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

    subgraph RESULT["memory_read_data"]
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

## Supported MIPS instructions

### Load instructions

| instruction | Opcode | HSIZE | Behavior |
|-------------|--------|-------|----------|
| `LB` | `6'h20` | Byte | Load byte, sign-extend to 32-bit |
| `LBU` | `6'h24` | Byte | Load byte, zero-extend to 32-bit |
| `LH` | `6'h21` | Half | Load halfword, sign-extend (must be 2-aligned) |
| `LHU` | `6'h25` | Half | Load halfword, zero-extend (must be 2-aligned) |
| `LW` | `6'h23` | Word | Load word (must be 4-aligned) |
| `LL` | `6'h30` | Word | Load linked — sets link register for SC |
| `LWL` | `6'h22` | Word | Load word left — merge upper bytes |
| `LWR` | `6'h26` | Word | Load word right — merge lower bytes |

### Store instructions

| instruction | Opcode | HSIZE | Behavior |
|-------------|--------|-------|----------|
| `SB` | `6'h28` | Byte | Store byte to addressed lane |
| `SH` | `6'h29` | Half | Store halfword (must be 2-aligned) |
| `SW` | `6'h2B` | Word | Store word (must be 4-aligned) |
| `SC` | `6'h38` | Word | Store conditional — succeeds only if link valid |
| `SWL` | `6'h2A` | Word | Store word left — partial upper bytes |
| `SWR` | `6'h2E` | Word | Store word right — partial lower bytes |

## Byte-Lane Steering (Little-Endian)

The tables below use the lane address. With `BIG_ENDIAN = 0` that is the program's address;
with `BIG_ENDIAN = 1` see [Big-Endian Option](#big-endian-option).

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

## Big-Endian Option

With `BIG_ENDIAN = 1`, block `p_swizzle` makes a lane address `maddr_c` from the
program's address before the beat plan, strobes and load steering see it:

| Access | Lane address |
|--------|--------------|
| LB, LBU, SB, LWL, LWR, SWL, SWR | `addr[1:0] ^ 2'b11` |
| LH, LHU, SH | `addr[1:0] ^ 2'b10` |
| Words | `addr[1:0]` |

The byte at address *A* is then in lane 3 − *A*[1:0], which is BE-32 (word-invariant). A
big-endian LWL/LWR/SWL/SWR at offset *k* merges the lanes of the little-endian instruction at
offset 3 − *k*, so the merge logic is shared. `HADDR[1:0]` carries the lane address, so
slaves that decode lanes little-endian from `HADDR`/`HSIZE` (every slave in this repo) need
no change. The alignment checks and the LL/SC link use the program's address. The core
README §6.8 has the details and the tests.

## LL/SC Atomic Operations

The linked-address register tracks LL (Load Linked) and SC (Store Conditional) for lock-free synchronization:

1. **LL** sets `ll_valid_r = 1` and records word address in `ll_addr_r`
2. **SC** checks that `ll_valid_r == 1` AND `ll_addr_r == target_word_address`
   - **Pass**: SC proceeds as a normal store, `memory_sc_fail = 0`
   - **Fail**: SC is suppressed (no bus transaction), `memory_sc_fail = 1`
3. Any completing store (including a successful SC) clears the link, and so does
   `ll_invalidate`; an LL during which another master's store lands does not take the link

## Alignment Rules

| Access Type | Constraint | Fault Condition |
|-------------|-----------|-----------------|
| Byte (LB/LBU/SB) | None | Never |
| Halfword (LH/LHU/SH) | 2-byte aligned | `addr[0] != 0` |
| Word (LW/SW/LL/SC) | 4-byte aligned | `addr[1:0] != 00` |
| Unaligned (LWL/LWR/SWL/SWR) | None | Never |

## UVM Verification Environment

A complete UVM testbench verifies all data_memory features using a dual-agent architecture.

### Testbench Architecture

```mermaid
graph TD
    subgraph TB["data_memory_tb"]
        CLK["Clock / Reset<br/>Generation"]
        DUT["data_memory<br/>DUT"]
        INTF["data_memory_interface"]

        CLK --> INTF
        INTF --> DUT
    end

    subgraph TEST["data_memory_test"]
        CFG["data_memory_config"]

        subgraph ENV["data_memory_environment"]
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
| **Interface** | `hvl/interface/src/data_memory_interface.sv` | SV interface carrying CPU + AHB signals with drive/reset tasks |
| **Config** | `hvl/config/src/data_memory_config.svh` | `uvm_object` with DUT parameters and test iteration counts |
| **CPU Seq Item** | `hvl/sequence_items/src/data_memory_cpu_sequence_item.svh` | Opcode/address/data with alignment and opcode constraints; `draw()` picks a legal random request with `$urandom` |
| **AHB Seq Item** | `hvl/sequence_items/src/data_memory_ahb_sequence_item.svh` | AHB bus transaction with randomized wait states |
| **CPU Driver** | `hvl/driver/src/data_memory_cpu_driver.svh` | Active driver: gets items from sequencer, waits for stall deassert |
| **AHB Driver** | `hvl/driver/src/data_memory_ahb_driver.svh` | Reactive AHB slave with byte-addressable memory, random wait states |
| **CPU Monitor** | `hvl/monitor/src/data_memory_cpu_monitor.svh` | Observes CPU requests and responses, detects faults/SC-fail |
| **AHB Monitor** | `hvl/monitor/src/data_memory_ahb_monitor.svh` | Captures AHB address and data phases |
| **CPU Agent** | `hvl/agent/src/data_memory_cpu_agent.svh` | Active agent with sequencer, driver, monitor |
| **AHB Agent** | `hvl/agent/src/data_memory_ahb_agent.svh` | Reactive agent (no sequencer) with driver and monitor |
| **ScoreBoard** | `hvl/score_board/src/data_memory_score_board.svh` | Reference model with load prediction, store tracking, LL/SC, coverage |
| **Environment** | `hvl/environment/src/data_memory_environment.svh` | Instantiates agents and scoreboard, connects analysis ports |
| **Sequences** | `hvl/sequence/src/data_memory_sequence.svh` | 6 sequence classes (directed, sub-word, unaligned, atomic, fault, random) |
| **Test** | `hvl/test/src/data_memory_test.svh` | 6-phase test exercising all DUT features |
| **Package** | `hvl/data_memory_hdl_pkg.sv` | UVM package with all includes in dependency order |
| **TB Top** | `hvl/data_memory_tb.sv` | Top-level module: clock/reset, DUT, config_db, `run_test` |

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

Phase 6 sends 200 random requests (idle, load or store, one in three each) at addresses in a
256-byte window, so random loads read back random stores. The items come from the sequence
item's `draw()`, which uses `$urandom`, not `randomize()`: Verilator's `randomize()` needs an
SMT solver (z3 or cvc5, named by `VERILATOR_SOLVER`) and fails every call without one, which
left this phase checking nothing (`VER-071`). The test reports how many requests the phase
checked and fails if it checked no loads or no stores; under Verilator 5.052 it checks 125
(68 loads, 47 stores).

### Scoreboard Verification Flow

```mermaid
graph TD
    CPU_ITEM["CPU Seq Item<br/>from CPU Monitor"]

    CPU_ITEM --> CHK_FAULT{"Alignment<br/>fault?"}

    CHK_FAULT -- "Yes" --> VERIFY_FAULT["compare with<br/>expected fault"]
    CHK_FAULT -- "No" --> CHK_SC{"SC opcode?"}

    CHK_SC -- "Yes" --> CHK_LINK{"Link valid &<br/>addr match?"}
    CHK_SC -- "No" --> CHK_DIR{"Load or<br/>Store?"}

    CHK_LINK -- "SC Pass" --> APPLY_SC["Apply store to<br/>ref memory +<br/>invalidate link"]
    CHK_LINK -- "SC Fail" --> LOG_SC["Log SC fail<br/>(no store)"]

    CHK_DIR -- "Load" --> PREDICT["predict_load()<br/>byte extract +<br/>sign/zero ext +<br/>LWL/LWR merge"]
    CHK_DIR -- "Store" --> APPLY_ST["apply_store()<br/>to ref memory +<br/>invalidate link"]

    PREDICT --> COMPARE["compare DUT<br/>read_data vs<br/>expected"]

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

The module imports `mips32_1_hdl_pkg` for load/store opcode constants (`LB_OP`, `SW_OP`, etc.). The top-level `mips32_1.sv` must provide:

- `memory_op_code` — the instruction opcode (`Instruction[31:26]`) piped through the EX stage
- `memory_address` — the DMMU's physical address for the effective address, with `memory_cacheable`
- `memory_write_data` — GPR[rt] value piped through the EX stage
- `memory_reg_data` — current GPR[rt] value needed for LWL/LWR register merge
- `memory_read` / `memory_write` — decoded from the opcode in the EX stage, gated by a valid translation
- `ll_invalidate` — from the SoC (a store accepted on the shared data bus), or 0

`memory_stall` is high from the request until the last data phase completes; in the next
(holdoff) cycle it is low and `memory_read_data` holds the loaded value, which is when the
pipeline takes it and the instruction leaves EX.

These signals are currently stubbed to zero in `mips32_1.sv` and need alu/pipeline enhancements to become functional.

## File Structure

```
data_memory/
├── README.md                                   # This file
├── hdl/
│   └── data_memory.sv                           # RTL source
├── hvl/
│   ├── data_memory_hdl_pkg.sv                    # UVM package (all includes)
│   ├── data_memory_tb.sv                    # Top-level testbench
│   ├── data_memory_phase_tb.sv              # Directed smoke (make verilator_phase_smoke)
│   ├── agent/
│   │   └── src/
│   │       ├── data_memory_cpu_agent.svh          # CPU agent (active)
│   │       └── data_memory_ahb_agent.svh          # AHB agent (reactive)
│   ├── config/
│   │   └── src/
│   │       └── data_memory_config.svh            # Configuration object
│   ├── driver/
│   │   └── src/
│   │       ├── data_memory_cpu_driver.svh         # CPU-side driver
│   │       └── data_memory_ahb_driver.svh         # AHB slave driver
│   ├── environment/
│   │   └── src/
│   │       └── data_memory_environment.svh       # UVM environment
│   ├── interface/
│   │   └── src/
│   │       └── data_memory_interface.sv          # SV interface
│   ├── monitor/
│   │   └── src/
│   │       ├── data_memory_cpu_monitor.svh        # CPU-side monitor
│   │       └── data_memory_ahb_monitor.svh        # AHB-side monitor
│   ├── score_board/
│   │   └── src/
│   │       └── data_memory_score_board.svh        # Scoreboard + coverage
│   ├── sequence/
│   │   └── src/
│   │       └── data_memory_sequence.svh          # All sequences
│   ├── sequence_items/
│   │   └── src/
│   │       ├── data_memory_cpu_sequence_item.svh   # CPU transaction item
│   │       └── data_memory_ahb_sequence_item.svh   # AHB transaction item
│   └── test/
│       └── src/
│           └── data_memory_test.svh              # UVM test
└── inc/                                        # Include files (if needed)
```

## Dependencies

- `mips32_1_hdl_pkg` — provides `LB_OP`, `LBU_OP`, `LH_OP`, `LHU_OP`, `LW_OP`, `LL_OP`, `LWL_OP`, `LWR_OP`, `SB_OP`, `SH_OP`, `SW_OP`, `SC_OP`, `SWL_OP`, `SWR_OP` opcode parameters
