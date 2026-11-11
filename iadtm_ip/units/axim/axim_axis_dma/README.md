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
    subgraph "AXI-MM Clock Domain (axim_clk)"
        CTRL["DMA Control<br/>addr / length / start<br/>busy / done"]
        ATF["axim_fifo<br/>(3-State FSM)"]
        FWB["FIFO_Write_Buffer<br/>(Timing Buffer)"]
    end

    subgraph "CDC"
        AFIFO["AsynchronousFIFO<br/>(Gray-Code CDC)<br/>Depth: AXSAMPLE"]
    end

    subgraph "AXI-Stream Clock Domain (axis_clk)"
        FRB["FIFO_Read_Buffer<br/>(Timing Buffer)"]
        FTA["fifo_to_axis<br/>(AXIS Master)"]
        AXIS_OUT["AXIS Output<br/>tdata / tvalid / tready"]
    end

    CTRL --> ATF
    ATF -->|"wena / wdata"| FWB
    FWB -->|"wena / wdata"| AFIFO
    AFIFO -->|"rena / rdata"| FRB
    FRB -->|"rena / rdata"| FTA
    FTA --> AXIS_OUT

    AXI_SLAVE["AXI Slave<br/>(External Memory)"] <-->|"AR / R Channels"| ATF
```

### Data Flow

```mermaid
sequenceDiagram
    participant Host as Host / CPU
    participant DMA as axim_axis_dma
    participant MEM as AXI Slave Memory
    participant FIFO as Async FIFO (CDC)
    participant AXIS as AXI-Stream Consumer

    Host->>DMA: read_addr, read_length, read_start
    DMA->>DMA: read_busy = 1
    DMA->>MEM: AR Channel (araddr, arlen, arvalid)
    MEM->>DMA: R Channel (rdata, rvalid, rlast)
    DMA->>FIFO: Write data beats (wena, wdata)
    Note over FIFO: Gray-code CDC<br/>axim_clk → axis_clk
    FIFO->>AXIS: Read data beats (tdata, tvalid)
    AXIS-->>FIFO: tready (backpressure)
    DMA->>Host: read_done = 1
```

### AXI Read Burst Protocol

```mermaid
sequenceDiagram
    participant FSM as axim_fifo FSM
    participant AR as AR Channel
    participant R as R Channel
    participant FIFO as FIFO Write Port

    Note over FSM: State: RESET (8 cycles)
    FSM->>FSM: Initialize all outputs

    Note over FSM: State: IDLE
    FSM->>AR: araddr, arlen, arsize, arburst, arvalid=1
    AR-->>FSM: arready=1 (address accepted)

    Note over FSM: State: DATA
    loop For each beat (arlen+1 times)
        R-->>FSM: rdata, rvalid=1
        FSM->>FIFO: wdata=rdata, wena=1
        Note right of FSM: rready=1 when !fifo_full
    end
    R-->>FSM: rlast=1 (final beat)
    FSM->>FSM: read_done=1, → RESET
```

---

## Sub-Module Hierarchy

```mermaid
graph TD
    TOP["axim_axis_dma"]

    TOP --> ATF["u_AXIM_To_FIFO<br/>axim_fifo"]
    TOP --> FWB["u_FIFO_Write_Buffer<br/>FIFO_Write_Buffer"]
    TOP --> AF["u_AsynchronousFIFO<br/>AsynchronousFIFO"]
    TOP --> FRB["u_FIFO_Read_Buffer<br/>FIFO_Read_Buffer"]
    TOP --> FTA["u_FIFO_To_AXIS<br/>fifo_to_axis"]
    FTA --> AB["axis_buffer<br/>(internal)"]

    style TOP fill:#2d5986,color:#fff
    style ATF fill:#4a7fb5,color:#fff
    style FWB fill:#4a7fb5,color:#fff
    style AF  fill:#8b4513,color:#fff
    style FRB fill:#4a7fb5,color:#fff
    style FTA fill:#4a7fb5,color:#fff
    style AB  fill:#6b8e6b,color:#fff
```

| Instance | Module | Domain | Description |
|---|---|---|---|
| `u_AXIM_To_FIFO` | `axim_fifo` | `axim_clk` | 3-State FSM (RESET → IDLE → DATA). Issues AXI4 read bursts, writes received data to FIFO. |
| `u_FIFO_Write_Buffer` | `FIFO_Write_Buffer` | `axim_clk` | Circular buffer (depth=2) for FIFO write-side timing optimization. |
| `u_AsynchronousFIFO` | `AsynchronousFIFO` | CDC | Gray-code pointer CDC FIFO. Depth = `AXSAMPLE` (default 8192). |
| `u_FIFO_Read_Buffer` | `FIFO_Read_Buffer` | `axis_clk` | Circular buffer (depth=2) for FIFO read-side timing optimization. |
| `u_FIFO_To_AXIS` | `fifo_to_axis` | `axis_clk` | Converts buffered FIFO read port to AXI-Stream interface (with internal `axis_buffer`). |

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
| `m_axim_read_done` | Output | 1 | Pulsed high when transfer completes |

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

```mermaid
graph LR
    subgraph "axim_clk (250 MHz, 4ns period)"
        A1["axim_fifo"]
        A2["FIFO_Write_Buffer"]
    end

    subgraph "CDC (Gray-Code)"
        CDC["AsynchronousFIFO"]
    end

    subgraph "axis_clk (100 MHz, 10ns period)"
        B1["FIFO_Read_Buffer"]
        B2["fifo_to_axis"]
    end

    A2 --> CDC --> B1
```

---

## Bug Fixes Applied

The following issues were identified and corrected in the RTL:

| # | File | Issue | Fix |
|---|---|---|---|
| 1 | `axim_axis_dma.sv` | `m_axim_read_addr` port declared as `[31:0]` (hardcoded) | Changed to `[AXA-1:0]` for proper parameterization |
| 2 | `axim_axis_dma.sv` | `FIFO_Write_Buffer` instantiation used `.AXD(64)` (hardcoded) | Changed to `.AXD(AXD)` to propagate the parameter |
| 3 | `axim_axis_dma.sv` | `FIFO_Read_Buffer` instantiation used `.AXD(64)` (hardcoded) | Changed to `.AXD(AXD)` to propagate the parameter |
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
│   ├── Agent/src/
│   │   └── axim_axis_dma_agent.svh
│   ├── Config/src/
│   │   └── axim_axis_dma_config.svh
│   ├── Driver/src/
│   │   └── axim_axis_dma_driver.svh
│   ├── Environment/src/
│   │   └── axim_axis_dma_environment.svh
│   ├── Interface/src/
│   │   └── axim_axis_dma_interface.sv
│   ├── Monitor/src/
│   │   └── axim_axis_dma_monitor.svh
│   ├── Predictor/src/
│   │   └── axim_axis_dma_predictor.svh
│   ├── ScoreBoard/src/
│   │   └── axim_axis_dma_score_board.svh
│   ├── Sequence/src/
│   │   ├── axim_axis_dma_sequence.svh
│   │   ├── axim_axis_dma_sequence_back_to_back.svh
│   │   ├── axim_axis_dma_sequence_random.svh
│   │   └── axim_axis_dma_sequence_single_burst.svh
│   ├── SequenceItems/src/
│   │   └── axim_axis_dma_sequence_item.svh
│   ├── Sequencer/src/
│   │   └── axim_axis_dma_sequencer.svh
│   └── Test/src/
│       └── axim_axis_dma_test.svh
└── inc/
    └── axim_axis_dma_filelist.mk               ← Build file list
```

---

## Known Sub-Module Observations

| Module | Observation | Impact |
|---|---|---|
| `axim_fifo` | Uses blocking assignments (`=`) in sequential block for `m_axim_rready`, `fifo_wdata`, `fifo_wena` during `AXI_READ_RESET` state | May cause simulation-synthesis mismatch in edge cases |
| `axim_fifo` | `m_axim_rready` is not deasserted when `fifo_full` is high during `AXI_READ_DATA` state | Potential data loss if FIFO backpressures during an active burst |
| `axim_fifo` | FSM transitions through `AXI_READ_RESET` (8 cycles) after every burst | Intentional — designed for Xilinx AXI IP compatibility |

---

## License

It's All Digital To Me © 2025 by Kyle D. Gilsdorf is licensed under [Creative Commons Attribution 4.0 International](https://creativecommons.org/licenses/by/4.0/).
