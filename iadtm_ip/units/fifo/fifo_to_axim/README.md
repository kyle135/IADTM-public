# fifo_to_axim

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

A DMA bridge module that transfers data from a FIFO to an AXI4 Memory-Mapped write interface. Implements full AXI4 write-channel protocol compliance with configurable burst lengths, data widths, and address widths. A four-state FSM manages the address, data, and response phases of each burst transaction.

## Parameters

| Parameter   | Default    | Description |
|-------------|------------|-------------|
| `AXI`       | 1          | AXI user ID width |
| `AXA`       | 32         | AXI address bus width in bits |
| `AXL`       | 8          | AXI burst length bus width in bits |
| `AXS`       | 3          | AXI burst size bus width in bits |
| `AXT`       | 2          | AXI burst type bus width in bits |
| `AXP`       | 3          | AXI protection flags bus width in bits |
| `AXC`       | 3          | AXI cache flags bus width in bits |
| `AXD`       | 64         | AXI data bus width in bits |
| `AXB`       | `AXD / 8`  | AXI write byte strobe width (derived) |
| `AXR`       | 2          | AXI response bus width in bits |
| `AXSAMPLE`  | 8192       | Number of elements in FIFO |

## Port Map

### Global Signals

| Port   | Direction | Width | Description |
|--------|-----------|-------|-------------|
| `clk`  | input     | 1     | Core clock |
| `rst_n` | input     | 1     | Active-low asynchronous reset |

### FIFO Read Interface

| Port         | Direction | Width        | Description |
|--------------|-----------|--------------|-------------|
| `fifo_rena`  | output    | 1            | FIFO read enable |
| `fifo_rdata` | input     | `[AXD-1:0]` | FIFO read data |
| `fifo_empty` | input     | 1            | FIFO empty flag |

### DMA Control Interface

| Port                    | Direction | Width        | Description |
|-------------------------|-----------|--------------|-------------|
| `m_axim_write_addr`     | input     | `[31:0]`     | DMA base address for write operations |
| `m_axim_write_start`    | input     | 1            | Start write operation signal |
| `m_axim_write_length`   | input     | `[AXL-1:0]` | Burst length in beats |
| `m_axim_write_busy`     | output    | 1            | Write operation in progress |
| `m_axim_write_done`     | output    | 1            | Write operation complete (idle) |

### AXI Write Address Channel

| Port              | Direction | Width        | Description |
|-------------------|-----------|--------------|-------------|
| `m_axim_awaddr`   | output    | `[AXA-1:0]` | Write address |
| `m_axim_awlen`    | output    | `[AXL-1:0]` | Burst length |
| `m_axim_awsize`   | output    | `[AXS-1:0]` | Burst size |
| `m_axim_awburst`  | output    | `[AXT-1:0]` | Burst type (INCR) |
| `m_axim_awvalid`  | output    | 1            | Address valid |
| `m_axim_awready`  | input     | 1            | Address ready |

### AXI Write Data Channel

| Port             | Direction | Width        | Description |
|------------------|-----------|--------------|-------------|
| `m_axim_wready`  | input     | 1            | Write data ready |
| `m_axim_wvalid`  | output    | 1            | Write data valid |
| `m_axim_wlast`   | output    | 1            | Last write in burst |
| `m_axim_wdata`   | output    | `[AXD-1:0]` | Write data |
| `m_axim_wstrb`   | output    | `[AXB-1:0]` | Write byte strobes |

### AXI Write Response Channel

| Port             | Direction | Width        | Description |
|------------------|-----------|--------------|-------------|
| `m_axim_bresp`   | input     | `[AXR-1:0]` | Write response |
| `m_axim_bvalid`  | input     | 1            | Response valid |
| `m_axim_bready`  | output    | 1            | Response ready |

## Architecture

The module bridges two interfaces: an upstream FIFO (read port) and a downstream AXI4 Memory-Mapped write bus. Data flows from the FIFO through the state machine onto the AXI write channels.

```mermaid
flowchart LR
    subgraph fifo_to_axim
        FSM["4-State FSM\nRESET → IDLE →\nDATA → RESPONSE"]
        AW["AXI Write\nAddress Channel"]
        WD["AXI Write\nData Channel"]
        WR["AXI Write\nResponse Channel"]
        BURST["Burst counter\nwr_burst_cnt"]
    end

    FIFO["Upstream\nFIFO"] -- "fifo_rdata[AXD-1:0]" --> WD
    FIFO -- "fifo_empty" --> FSM
    FSM -- "fifo_rena" --> FIFO

    CTRL["DMA\nController"] -- "write_start\nwrite_addr\nwrite_length" --> FSM
    FSM -- "write_busy\nwrite_done" --> CTRL

    AW -- "awaddr, awlen\nawsize, awburst\nawvalid" --> AXI["AXI4\nInterconnect"]
    AXI -- "awready" --> AW
    WD -- "wdata, wvalid\nwlast, wstrb" --> AXI
    AXI -- "wready" --> WD
    AXI -- "bresp, bvalid" --> WR
    WR -- "bready" --> AXI
```

### State Machine

```mermaid
stateDiagram-v2
    [*] --> RESET : rst_n = 0

    RESET --> RESET : wr_rst_cnt < 8\n(AXI protocol hold)
    RESET --> IDLE : wr_rst_cnt == 8

    IDLE --> DATA : write_start &\n~write_busy &\nawready
    IDLE --> IDLE : waiting

    DATA --> DATA : burst in progress\n(wready & ~fifo_empty)
    DATA --> RESPONSE : wr_burst_cnt == 0\n(last beat sent)

    RESPONSE --> IDLE : bvalid\n(response received)
    RESPONSE --> RESPONSE : waiting for bvalid
```

### FIFO Read Enable

The FIFO is read only during the `AXI_WRITE_DATA` state and only when both the AXI slave is ready and the FIFO has data:

```
fifo_rena = m_axim_wready & m_axim_wvalid & ~fifo_empty & (state == AXI_WRITE_DATA)
```

### Burst Size Computation

The AXI burst size is automatically derived from the data bus width:

```
AXI_BURST_SIZE = $clog2(AXD / 8)
```

| `AXD` | `AXI_BURST_SIZE` | Bytes per beat |
|-------|------------------|----------------|
| 8     | 0 (1 byte)       | 1              |
| 16    | 1 (2 bytes)      | 2              |
| 32    | 2 (4 bytes)      | 4              |
| 64    | 3 (8 bytes)      | 8              |
| 128   | 4 (16 bytes)     | 16             |

### AXI Write Transaction Flow

```mermaid
sequenceDiagram
    participant CTRL as DMA Controller
    participant DUT as fifo_to_axim
    participant FIFO as Upstream FIFO
    participant AXI as AXI Slave

    CTRL->>DUT: write_start, write_addr, write_length
    Note over DUT: IDLE → DATA

    DUT->>AXI: awaddr, awlen, awsize, awburst, awvalid=1
    AXI-->>DUT: awready

    loop Each beat (burst_cnt > 0)
        FIFO-->>DUT: fifo_rdata, fifo_empty=0
        DUT->>FIFO: fifo_rena=1
        DUT->>AXI: wdata, wstrb, wvalid=1
        AXI-->>DUT: wready
        Note over DUT: burst_cnt--
    end

    DUT->>AXI: wlast=1 (final beat)
    Note over DUT: DATA → RESPONSE

    DUT->>AXI: bready=1
    AXI-->>DUT: bresp, bvalid=1
    Note over DUT: RESPONSE → IDLE

    DUT-->>CTRL: write_done=1
```

## File Structure

```
fifo_to_axim/
├── hdl/
│   └── fifo_to_axim.sv               # RTL source
└── hvl/
    └── fifo_to_axim_tb.sv             # Non-UVM testbench (existing)
```

## Existing Testbench

The module has an existing non-UVM testbench ([fifo_to_axim_tb.sv](hvl/fifo_to_axim_tb.sv)) that instantiates an `AsynchronousFIFO` as the upstream data source and an `axim_bram` as the AXI slave memory. The testbench fills the FIFO, triggers a DMA write, and reads back the BRAM contents for comparison.
