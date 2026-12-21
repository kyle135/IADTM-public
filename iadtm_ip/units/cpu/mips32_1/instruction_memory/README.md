# instruction_memory — MIPS32 AHB-Lite instruction Fetch Unit

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

## Overview

The `instruction_memory` module is the instruction-fetch unit of the mips32_1 CPU. It keeps a
4-word (16-byte) line buffer: a fetch whose line is in the buffer is delivered in one cycle;
a miss refills the whole line over AHB-Lite in four beats (NONSEQ, then SEQ), and words that
have already arrived are delivered while the rest come in (early restart). With
`LINE_PORT = 1` a cacheable miss is first looked up in an outside I-cache, which answers with
the whole line the next cycle; it then also keeps a second line buffer and looks the next line
up early, so cached straight-line code runs without a gap between lines. The unit also holds its output through pipeline stalls,
discards it on a flush, and avoids refills a branch is about to make useless.

## Features

| Feature | Description |
|---------|-------------|
| **Line buffer** | Four words, one line (`line_base_r`, `line_data_r`); a hit costs no bus traffic |
| **4-beat refill** | NONSEQ + 3 SEQ word reads with HREADY wait states; HPROT[3] carries the cacheable attribute sampled for the line |
| **Early restart** | During a refill, a fetch of a word already captured is delivered at once (never from HRDATA in its arrival beat, `BUG-028`) |
| **Line port** | `LINE_PORT = 1`: `o_line_req`/`o_line_addr`/`o_line_cacheable` ask an I-cache; `i_line_hit`/`i_line_data` answer next cycle (`S_LOOK`) |
| **Next line** | `LINE_PORT = 1` and `NEXT_LINE = 1`: two line buffers, chosen by address bit 4. While word 2 (or 3) of a cacheable line is delivered, the next line is looked up on the line port and goes to the other buffer. The answer is dropped while a branch resolves and after a jump or backward branch, so a loop across two lines keeps both |
| **Redirect / Defer** | No fetch in a taken-branch redirect cycle; a refill is held one cycle while ID's branch resolves, so a loop inside one line does not refill (FEAT-039) |
| **Invalidate** | A CACHE I-invalidate or SYNCI drops the buffer; a refill in flight is poisoned and does not mark its line valid |
| **Hold register** | The delivered instruction is held during stalls; a flush clears it |
| **`pc_hold`** | Tells `program_counter` to hold the PC while a refill is in flight or the pipeline stalls |
| **Read-only** | `HWRITE` tied to 0, `HSIZE` word, `HWDATA` zero |

## Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `A` | 32 | Address bus width in bits |
| `D` | 32 | Data bus width in bits (instruction width) |
| `LINE_PORT` | 0 | 1: look a missing cacheable line up on the line port first |
| `NEXT_LINE` | 1 | 1: with `LINE_PORT`, two line buffers and the early lookup; no effect without it |
| `UNCACHED_WORD` | 0 | 1: an uncacheable miss reads only the word fetched, and only one such word is held, so an uncached delay loop reaches the bus on every pass, as on the R3000A |

## Port Description

### Pipeline Control

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `i_clk` | Input | 1 | Core clock |
| `i_rst_n` | Input | 1 | Asynchronous reset, active-low |
| `Stall` | Input | 1 | Hold the current instruction; start no fetch |
| `Flush` | Input | 1 | Invalidate the output (an exception) |
| `Invalidate` | Input | 1 | Drop the line buffers (one-cycle pulse) |
| `Redirect` | Input | 1 | Taken branch or jump this cycle: the PC is on the wrong path |
| `Defer` | Input | 1 | ID holds a branch or jump: hold a refill one cycle |
| `program_counter` | Input | A | Physical fetch address (after the IMMU) |
| `program_counter_cacheable` | Input | 1 | That address is cacheable (IMMU) |
| `program_counter_once` | Input | 1 | Fetch that word alone from the bus and use it once (EJTAG dmseg and EJTAGBOOT, FEAT-086): one beat, not kept in the line buffer, dropped by `Flush` |

### AHB-Lite Interface

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `HSEL` | Output | 1 | Asserted during refill address and data phases |
| `HWRITE` | Output | 1 | Always 0 |
| `HTRANS` | Output | 2 | NONSEQ for beat 0, SEQ for beats 1-3, IDLE otherwise |
| `HSIZE` | Output | 3 | Always word (`3'b010`) |
| `HPROT` | Output | 4 | `{cacheable, 3'b011}` (opcode fetch) |
| `HADDR` | Output | A | Line base + beat × 4 |
| `HWDATA` | Output | D | Always 0 |
| `HRDATA` | Input | D | Read data |
| `HREADY` | Input | 1 | Slave ready |
| `HRESP` | Input | 1 | Bus error, sampled with `HREADY` |

### Pipeline Outputs and Line Port

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `instructionValid` | Output | 1 | `instruction` holds a fetched word |
| `instruction` | Output | D | The fetched instruction word |
| `instructionError` | Output | 1 | That word's read ended in a bus error (`instruction` is then 0, a NOP) |
| `pc_hold` | Output | 1 | Hold the PC |
| `o_line_req` | Output | 1 | Look up the line at `o_line_addr` this cycle |
| `o_line_addr` | Output | A | Line address of the miss, or of the next line |
| `o_line_cacheable` | Output | 1 | That fetch is cacheable |
| `i_line_hit` | Input | 1 | Next cycle: the I-cache holds the line |
| `i_line_data` | Input | 4×D | Its four words, word 0 low |
| `o_line_base`, `o_line_base2` | Output | A | The lines buffered or being refilled, for snooping stores (the same line with one buffer) |

## Architecture

### FSM State Diagram

```mermaid
stateDiagram-v2
    [*] --> S_IDLE
    S_IDLE --> S_LOOK : miss, LINE_PORT and cacheable
    S_IDLE --> S_ADDR : miss (fetch requested, line not buffered, not deferred)
    S_IDLE --> S_IDLE : hit, stall, flush or redirect
    S_LOOK --> S_IDLE : i_line_hit (whole line loaded)
    S_LOOK --> S_ADDR : no hit
    S_ADDR --> S_DATA : HREADY (beat address accepted)
    S_DATA --> S_ADDR : HREADY, beats 0-2 done
    S_DATA --> S_IDLE : HREADY, beat 3 done (line valid unless poisoned)
    S_DATA --> S_DATA : HREADY = 0 (wait state)
```

A fetch is requested when there is no stall, flush or redirect. After a refill completes,
the next cycle's line hit delivers the requested word (`pc_hold` kept the PC on it).

An early lookup leaves the state in `S_IDLE`: the line port is idle while the buffer delivers.

| Cycle | 0 | 1 | 2 | 3 | 4 |
|---|---|---|---|---|---|
| PC | word 0 | word 1 | word 2 | word 3 | next line, word 0 |
| Line port | | | asks for the next line | answers | |
| Other buffer | | | | | holds the next line: a hit |

Asked at word 3 (a branch to the last word of a line), the answer comes while the PC waits on
the new line, which costs one cycle instead of two. With a line port, a line fetched as
cacheable never serves an uncacheable fetch, since the I-cache can be older than memory.

## Stall / Flush Behavior

| Condition | Effect |
|-----------|--------|
| `Stall = 1` | No new fetch; `instruction`/`instructionValid` hold |
| `Flush = 1` | Output invalidated; a refill in flight finishes filling its line, and the next fetch is for the new PC |
| `Redirect = 1` | No fetch this cycle (the buffered line survives) |
| `Invalidate = 1` | Line buffer dropped; a refill in flight does not mark its line valid |
| No stall, no new word | `instructionValid` clears, so a word is never delivered twice |

## UVM Verification Environment

A UVM testbench verifies fetches through stalls, flushes and wait states with a dual-agent
architecture; it ties `Invalidate`, `Redirect`, `Defer` and the line port off, so those paths
are covered at the core level (`mips32_1_refill_tb`, `mips32_1_branch_tb`, the `mips32_1x4`
I-cache benches). `make verilator_phase_smoke` runs `hvl/instruction_memory_phase_tb.sv`, a
directed check without UVM. `make verilator_random_check` runs
`hvl/instruction_memory_random_tb.sv`: random stalls, flushes, redirects, deferrals and stores
against a model of the PC, the I-cache and memory, with both buffers, one buffer and no line
port. Every word must arrive once, in order, and never be stale.

### Testbench Architecture

```mermaid
graph TD
    subgraph TB["instruction_memory_tb"]
        CLK["Clock / Reset<br/>Generation"]
        DUT["instruction_memory<br/>DUT"]
        INTF["instruction_memory_interface"]

        CLK --> INTF
        INTF --> DUT
    end

    subgraph TEST["instruction_memory_test"]
        CFG["instruction_memory_config"]

        subgraph ENV["instruction_memory_environment"]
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
| **Interface** | `hvl/interface/src/instruction_memory_interface.sv` | SV interface carrying pipeline + AHB signals with drive/reset tasks |
| **Config** | `hvl/config/src/instruction_memory_config.svh` | `uvm_object` with DUT parameters and test iteration counts |
| **CPU Seq Item** | `hvl/sequence_items/src/instruction_memory_cpu_sequence_item.svh` | Randomized PC/stall/flush with word-alignment constraints |
| **AHB Seq Item** | `hvl/sequence_items/src/instruction_memory_ahb_sequence_item.svh` | AHB bus transaction with randomized wait states |
| **CPU Driver** | `hvl/driver/src/instruction_memory_cpu_driver.svh` | Active driver: drives program_counter, Stall, Flush |
| **AHB Driver** | `hvl/driver/src/instruction_memory_ahb_driver.svh` | Reactive AHB slave with word-addressable instruction memory model |
| **CPU Monitor** | `hvl/monitor/src/instruction_memory_cpu_monitor.svh` | Observes instructionValid/instruction and flush events |
| **AHB Monitor** | `hvl/monitor/src/instruction_memory_ahb_monitor.svh` | Captures AHB address and data phases |
| **CPU Agent** | `hvl/agent/src/instruction_memory_cpu_agent.svh` | Active agent with sequencer, driver, monitor |
| **AHB Agent** | `hvl/agent/src/instruction_memory_ahb_agent.svh` | Reactive agent (no sequencer) with driver and monitor |
| **ScoreBoard** | `hvl/score_board/src/instruction_memory_score_board.svh` | Reference instruction memory, fetch verification, AHB protocol checks, coverage |
| **Environment** | `hvl/environment/src/instruction_memory_environment.svh` | Instantiates agents and scoreboard, connects analysis ports |
| **Sequences** | `hvl/sequence/src/instruction_memory_sequence.svh` | 5 sequence classes (directed, stall, flush, wait-state, random) |
| **Test** | `hvl/test/src/instruction_memory_test.svh` | 5-phase test |
| **Package** | `hvl/instruction_memory_hdl_pkg.sv` | UVM package with all includes in dependency order |
| **TB Top** | `hvl/instruction_memory_tb.sv` | Top-level module: clock/reset, DUT, config_db, `run_test` |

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

    CHK_FLUSH -- "Yes" --> VERIFY_FLUSH["Verify instructionValid = 0<br/>(flush invalidates)"]
    CHK_FLUSH -- "No" --> CHK_VALID{"instructionValid?"}

    CHK_VALID -- "Yes" --> PREDICT["Lookup ref_instr_mem<br/>at PC address"]
    CHK_VALID -- "No" --> LOG_IDLE["Log idle cycle<br/>(no action)"]

    PREDICT --> COMPARE["compare DUT<br/>instruction vs<br/>expected"]

    COMPARE --> PASS_FAIL["PASS / FAIL"]
    VERIFY_FLUSH --> PASS_FAIL
    LOG_IDLE --> PASS_FAIL

    AHB_ITEM["AHB Seq Item<br/>from AHB Monitor"]

    AHB_ITEM --> PROTO_CHK["Protocol Checks:<br/>HSEL=1, HTRANS=NONSEQ/SEQ,<br/>HWRITE=0, HSIZE=word,<br/>HADDR word-aligned"]
    AHB_ITEM --> REF_STORE["Store address→instruction<br/>in ref_instr_mem"]

    PROTO_CHK --> PASS_FAIL
    REF_STORE --> PASS_FAIL
```

### Functional Coverage

The scoreboard collects functional coverage across:

| Coverpoint | Bins | Description |
|------------|------|-------------|
| `cp_instr_valid` | 2 | instruction valid / not valid |
| `cp_stall` | 2 | Pipeline stalled / not stalled |
| `cp_flush` | 2 | Pipeline flushed / not flushed |
| `cp_addr_offset` | 4 | PC word offset `PC[3:2]` = 00, 01, 10, 11 |
| `cp_ahb_wait` | 5 | AHB wait state count (0, 1, 2, 3, 4+) |
| `cx_stall_valid` | cross | Stall × instructionValid cross coverage |
| `cx_flush_valid` | cross | Flush × instructionValid cross coverage |

## File Structure

```
instruction_memory/
├── README.md
├── Makefile
├── hdl/
│   └── instruction_memory.sv
├── hvl/
│   ├── instruction_memory_hdl_pkg.sv       # UVM package
│   ├── instruction_memory_tb.sv            # UVM testbench top
│   ├── instruction_memory_phase_tb.sv      # Directed smoke (make verilator_phase_smoke)
│   ├── agent/ config/ driver/ environment/ interface/ monitor/
│   └── score_board/ sequence/ sequence_items/ test/
└── inc/
    └── instruction_memory_filelist.mk
```

## Integration Notes

The module is instantiated in `mips32_1.sv` as `u_instruction_memory` with:
- `Stall` = `if_stall` and `Flush` = `if_flush` (an exception)
- `Invalidate` = `o_icache_invalidate`; `Redirect` and `Defer` from the delay-slot logic
- `program_counter` = the IMMU's physical PC, `program_counter_cacheable` its attribute
- `pc_hold` to `program_counter`'s `stall`
- AHB signals mapped to `i_HSEL`, `i_HWRITE`, `i_HTRANS`, etc.; the line port to `o_iline_*`/`i_iline_*`
- Outputs `if_instruction` and `if_instruction_valid` feed the instruction_decoder
