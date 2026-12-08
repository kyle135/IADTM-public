# axim_axis_dma

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

> AXI4 Memory-Mapped to AXI-Stream DMA Bridge

## Overview

The **axim_axis_dma** module implements a DMA-style bridge that reads data from an AXI4 Memory-Mapped (AXI-MM) slave via burst read transactions and streams the data out through an AXI-Stream (AXIS) master interface. An asynchronous FIFO provides clock-domain crossing (CDC) between the AXI-MM read domain and the AXI-Stream output domain. Timing-optimization buffer stages are inserted on both sides of the FIFO.

---

## Architecture

### Block Diagram

```mermaid
graph LR
    subgraph "AXI-MM clock (m_axim_clk)"
        CTRL["DMA control<br/>addr / length / start<br/>busy / done"]
        ATF["axim_fifo<br/>(AXI4 read master)"]
    end

    subgraph "CDC"
        AFIFO["fifo_asynchronous<br/>(Gray-code pointers)<br/>Depth: AXSAMPLE"]
    end

    subgraph "AXI-Stream clock (m_axis_clk)"
        RA["Read-ahead<br/>(rd_held)"]
        FTA["fifo_to_axis<br/>(axis_buffer)"]
    end

    CTRL --> ATF
    ATF -->|"wena / wdata"| AFIFO
    AFIFO -->|"rena / rdata"| RA
    RA -->|"rena / rdata / empty"| FTA
    FTA --> AXIS_OUT["m_axis_tdata / tvalid / tready"]
    AXI_SLAVE["AXI slave"] <-->|"AR / R"| ATF
```

`axim_fifo` issues one INCR burst per start, writes each accepted R beat into the
asynchronous FIFO, and drops `RREADY` while the FIFO is full. `fifo_asynchronous`
registers its read data (it arrives the clock after the read enable), while
`fifo_to_axis` expects first-word-fall-through data, so a one-word read-ahead stage
(`rd_held`) keeps the next word in the FIFO's read register and reads again when nothing
is held or the held word is consumed.

### AXI Read Burst Protocol

1. A start pulse while idle latches `m_axim_read_addr` and `m_axim_read_length` and
   raises `ARVALID`, which holds until `ARREADY` (it does not wait for `ARREADY`).
2. `RREADY` is high while the burst is in progress and the FIFO is not full; each
   accepted beat is written to the FIFO in the same clock.
3. The burst ends on beat `ARLEN` (counted, not taken from `RLAST`); `busy` falls and
   `done` rises. `ARSIZE` is the full data width; `ARBURST` is INCR.

---

## Sub-Module Hierarchy

| Instance | Module | Clock | Description |
|---|---|---|---|
| `u_AXIM_To_FIFO` | `axim_fifo` | `m_axim_clk` | AXI4 read master; writes R beats to the FIFO |
| `u_fifo_asynchronous` | `fifo_asynchronous` | both | Clock-domain crossing FIFO, depth `AXSAMPLE` (default 8192) |
| `READ_AHEAD` (logic) | — | `m_axis_clk` | One-word read-ahead for the registered FIFO read |
| `u_FIFO_To_AXIS` | `fifo_to_axis` | `m_axis_clk` | FIFO read port to AXI-Stream, through `axis_buffer` |

---

## Parameters

| Parameter | Default | Description |
|---|---|---|
| `AXI` | 1 | AXI User ID width (bits) |
| `AXA` | 32 | AXI address bus width (bits) |
| `AXL` | 8 | AXI burst length field width (bits) — max burst = 2^AXL = 256 beats |
| `AXS` | 3 | AXI burst size field width (bits) |
| `AXT` | 2 | AXI burst type field width (bits) |
| `AXP` | 3 | AXI protection flags width (bits) |
| `AXC` | 3 | AXI cache flags width (bits) |
| `AXD` | 64 | AXI data bus width (bits) |
| `AXB` | `AXD/8` | Byte strobe width (derived) |
| `AXR` | 2 | AXI response field width (bits) |
| `AXSAMPLE` | 8192 | Asynchronous FIFO depth (number of elements) |

---

## Port Map

### AXI Memory-Mapped Interface (axim_clk domain)

| Port | Direction | Width | Description |
|---|---|---|---|
| `m_axim_clk` | Input | 1 | AXI-MM clock |
| `m_axim_rst_n` | Input | 1 | AXI-MM reset (active-low) |

#### DMA Control Signals

| Port | Direction | Width | Description |
|---|---|---|---|
| `m_axim_read_addr` | Input | `AXA` | Start address for DMA read |
| `m_axim_read_length` | Input | `AXL` | Burst length (number of beats - 1) |
| `m_axim_read_start` | Input | 1 | Pulse to initiate DMA transfer |
| `m_axim_read_busy` | Output | 1 | High while transfer is in progress |
| `m_axim_read_done` | Output | 1 | Idle level (complement of busy); its rising edge marks completion |

#### AXI Read Address Channel (AR)

| Port | Direction | Width | Description |
|---|---|---|---|
| `m_axim_araddr` | Output | `AXA` | AXI read address |
| `m_axim_arlen` | Output | `AXL` | Burst length |
| `m_axim_arsize` | Output | `AXS` | Burst size |
| `m_axim_arburst` | Output | `AXT` | Burst type |
| `m_axim_arvalid` | Output | 1 | Address valid |
| `m_axim_arready` | Input | 1 | Address ready |

#### AXI Read Data Channel (R)

| Port | Direction | Width | Description |
|---|---|---|---|
| `m_axim_rdata` | Input | `AXD` | Read data |
| `m_axim_rresp` | Input | `AXR` | Read response |
| `m_axim_rlast` | Input | 1 | Last beat indicator |
| `m_axim_rvalid` | Input | 1 | Data valid |
| `m_axim_rready` | Output | 1 | Data ready |

### AXI-Stream Interface (axis_clk domain)

| Port | Direction | Width | Description |
|---|---|---|---|
| `m_axis_clk` | Input | 1 | AXI-Stream clock |
| `m_axis_rst_n` | Input | 1 | AXI-Stream reset (active-low) |
| `m_axis_tdata` | Output | `AXD` | Stream data |
| `m_axis_tvalid` | Output | 1 | Stream data valid |
| `m_axis_tready` | Input | 1 | Stream data ready (backpressure) |

---

## UVM Verification Environment

### Testbench Architecture

```mermaid
graph TD
    subgraph "UVM Test"
        TEST["axim_axis_dma_test"]
    end

    subgraph "UVM Environment"
        ENV["axim_axis_dma_environment"]

        subgraph "Agent (UVM_ACTIVE)"
            SEQ["Sequencer"]
            DRV["Driver"]
            MON["Monitor"]
        end

        PRED["Predictor<br/>(Golden Model)"]
        SB["ScoreBoard<br/>(Queue-Based)"]
    end

    subgraph "TB Top"
        INTF["Interface<br/>(backdoor_mem[])"]
        SLAVE["Behavioral<br/>AXI Read Slave"]
        DUT["axim_axis_dma<br/>(DUT)"]
    end

    TEST --> ENV
    SEQ -->|"Sequence Items"| DRV
    DRV -->|"drive signals"| INTF
    INTF <--> DUT
    INTF <--> SLAVE

    MON -->|"drv_ap<br/>(DMA_CMD items)"| PRED
    MON -->|"mon_ap<br/>(AXIS_BEAT items)"| SB
    PRED -->|"expected_port<br/>(AXIS_BEAT items)"| SB
    DRV -->|"drv_ap"| MON

    style TEST fill:#8b0000,color:#fff
    style ENV fill:#2d5986,color:#fff
    style DRV fill:#4a7fb5,color:#fff
    style MON fill:#4a7fb5,color:#fff
    style SEQ fill:#4a7fb5,color:#fff
    style PRED fill:#6b8e6b,color:#fff
    style SB fill:#6b8e6b,color:#fff
    style DUT fill:#8b4513,color:#fff
```

### Verification Components

| Component | File | Description |
|---|---|---|
| **Interface** | `hvl/interface/src/axim_axis_dma_interface.sv` | Dual-clock interface with `backdoor_mem[]` array for AXI slave model and predictor access. Contains drive/capture tasks. |
| **SequenceItem** | `hvl/sequence_items/src/axim_axis_dma_sequence_item.svh` | Dual-purpose item (`DMA_CMD` or `AXIS_BEAT`) with full UVM field automation. |
| **Config** | `hvl/config/src/axim_axis_dma_config.svh` | Configuration object with `is_active` field. |
| **Sequencer** | `hvl/sequencer/src/axim_axis_dma_sequencer.svh` | Standard `uvm_sequencer` parameterized with the sequence item type. |
| **Driver** | `hvl/driver/src/axim_axis_dma_driver.svh` | Preloads `backdoor_mem`, drives DMA control signals, waits for `read_done`. |
| **Monitor** | `hvl/monitor/src/axim_axis_dma_monitor.svh` | Two concurrent threads: DMA control (axim_clk) and AXIS beats (axis_clk). |
| **Agent** | `hvl/agent/src/axim_axis_dma_agent.svh` | Standard agent: Monitor always active; Sequencer + Driver when `UVM_ACTIVE`. |
| **Predictor** | `hvl/predictor/src/axim_axis_dma_predictor.svh` | Golden model reading `backdoor_mem[]` to generate expected AXIS beat items. |
| **ScoreBoard** | `hvl/score_board/src/axim_axis_dma_score_board.svh` | Queue-based comparison with `check_phase` for unmatched items. |
| **Environment** | `hvl/environment/src/axim_axis_dma_environment.svh` | Connects Monitor → Predictor → ScoreBoard. |
| **Test** | `hvl/test/src/axim_axis_dma_test.svh` | Creates environment, starts master sequence. |
| **HVL Package** | `hvl/axim_axis_dma_hvl_pkg.sv` | Package with parameters and ordered includes. |
| **TB Top** | `hvl/axim_axis_dma_tb.sv` | Top-level module with behavioral AXI slave, DUT, clocks, and `run_test()`. |

### Verification Data Flow

```mermaid
flowchart LR
    SEQ["Sequence<br/>(DMA_CMD items)"]
    DRV["Driver"]
    BD["backdoor_mem[]"]
    DUT["DUT"]
    MON_DRV["Monitor<br/>(DMA control)"]
    MON_AXIS["Monitor<br/>(AXIS output)"]
    PRED["Predictor"]
    SB["ScoreBoard"]

    SEQ -->|"1. DMA_CMD"| DRV
    DRV -->|"2. preload"| BD
    DRV -->|"3. start DMA"| DUT
    BD -->|"4. AXI reads"| DUT
    DUT -->|"5. AXIS beats"| MON_AXIS
    MON_DRV -->|"6. DMA_CMD"| PRED
    PRED -->|"7. expected<br/>AXIS_BEAT"| SB
    MON_AXIS -->|"8. actual<br/>AXIS_BEAT"| SB
    SB -->|"9. compare"| SB
```

### Test Sequences

| Sequence | Description |
|---|---|
| **SingleBurst** | Small (4-beat), medium (16-beat), full (256-beat), and alternating-pattern bursts. |
| **BackToBack** | Sequential bursts, overwrite at same address, and varying lengths (1, 2, 4, 8, 16 beats). |
| **Random** | 10 fully random transfers, 5 single-beat, and 3 maximum-length (256-beat) transfers. |

---

## Clock Domains

The bench runs `m_axim_clk` at 250 MHz and `m_axis_clk` at 100 MHz; the two are
independent, crossing only through `fifo_asynchronous`.

---

## Bug Fixes Applied

The following issues were identified and corrected in the RTL:

| # | File | Issue | Fix |
|---|---|---|---|
| 1 | `axim_axis_dma.sv` | `m_axim_read_addr` port declared as `[31:0]` (hardcoded) | Changed to `[AXA-1:0]` for proper parameterization |
| 2 | `axim_axis_dma.sv` | `FIFO_Write_Buffer` instantiation used `.AXD(64)` (hardcoded) | Changed to `.AXD(AXD)` to propagate the parameter |
| 3 | `axim_axis_dma.sv` | `FIFO_Read_Buffer` instantiation used `.AXD(64)` (hardcoded) | Changed to `.AXD(AXD)` to propagate the parameter |
| 5 | `hvl/` (bench) | Under Verilator every beat failed ("No predicted item in queue", 1,157 errors) while Questa passed: Verilator ignores the size and `foreach` constraints on the item's dynamic `mem_data`, so nothing was preloaded and every beat read 0; and the monitor took a command on `read_start && !read_busy` 1 ns after the edge, which raced the driver's blocking `read_start`, so the Predictor never saw one | `mem_data` is no longer `rand`: `post_randomize()` sizes it to `length + 1` with random words, and the directed sequences write their patterns after `randomize()`. The monitor takes a command when `read_busy` rises (2026-12-07). Both simulators pass |
| 4 | `axim_axis_dma.sv` | Every stream beat came out one beat late, the first as X (1,456 scoreboard errors, `VER-023`): `fifo_to_axis` needs a first-word-fall-through FIFO, data valid while not empty, but `fifo_asynchronous` registers its read data, which arrives the clock after the read enable | A read-ahead stage (`rd_held`, stream clock) keeps the next word in the FIFO's read register and reads again when nothing is held or the held word is consumed (2026-11-10). The UVM test also waits, up to 100 µs, for the 100 MHz stream side to drain before it ends. Questa: 1,461 beats, 0 failures |

---

## Directory Structure

```
axim_axis_dma/
├── README.md                                      ← This file
├── hdl/
│   └── axim_axis_dma.sv                       ← RTL source (top-level)
├── hvl/
│   ├── axim_axis_dma_hvl_pkg.sv               ← UVM package
│   ├── axim_axis_dma_tb.sv                     ← Testbench top
│   ├── agent/src/
│   │   └── axim_axis_dma_agent.svh
│   ├── config/src/
│   │   └── axim_axis_dma_config.svh
│   ├── driver/src/
│   │   └── axim_axis_dma_driver.svh
│   ├── environment/src/
│   │   └── axim_axis_dma_environment.svh
│   ├── interface/src/
│   │   └── axim_axis_dma_interface.sv
│   ├── monitor/src/
│   │   └── axim_axis_dma_monitor.svh
│   ├── predictor/src/
│   │   └── axim_axis_dma_predictor.svh
│   ├── score_board/src/
│   │   └── axim_axis_dma_score_board.svh
│   ├── sequence/src/
│   │   ├── axim_axis_dma_sequence.svh
│   │   ├── axim_axis_dma_sequence_back_to_back.svh
│   │   ├── axim_axis_dma_sequence_random.svh
│   │   └── axim_axis_dma_sequence_single_burst.svh
│   ├── sequence_items/src/
│   │   └── axim_axis_dma_sequence_item.svh
│   ├── sequencer/src/
│   │   └── axim_axis_dma_sequencer.svh
│   └── test/src/
│       └── axim_axis_dma_test.svh
└── inc/
    └── axim_axis_dma_filelist.mk               ← Build file list
```

---

## Known Issues / TODO

- `RRESP` is captured by `axim_fifo` (`m_axim_read_resp`) but not brought out of this
  module, and there is no `TLAST`.
- One burst at a time; the next start waits for the previous burst's last beat.

Until 2026-12-07 `axim_fifo` raised `ARVALID` only while `ARREADY` was already high and
dropped it a clock later whether or not it was accepted, kept `RREADY` high while the
FIFO was full (beats written into a full FIFO), could hang if the `RLAST` beat arrived
while the FIFO was full, drove `ARSIZE` as 8 bytes for any width, and waited 8 clocks
after each burst (`BUG-075`). This README listed the `RREADY` problem as an observation.
The bench's slave keeps `ARREADY` high while idle and the FIFO is 8192 deep, so none of
this showed. With the fix the bench passes in Verilator 5.052 (34 transfers, 1,531 beats) and
Questa 2021.1 (34 transfers, 1,404 beats), `UVM_ERROR` 0 (2026-12-07); the beat counts differ
because the random lengths do.

---

## License

It's All Digital To Me © 2025 by Kyle D. Gilsdorf is licensed under [Creative Commons Attribution 4.0 International](https://creativecommons.org/licenses/by/4.0/).
