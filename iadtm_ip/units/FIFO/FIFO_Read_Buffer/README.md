# FIFO\_Read\_Buffer

A parameterizable circular buffer that sits between an upstream FIFO read port and a downstream consumer. It pre-fetches data from the upstream FIFO into local register stages, improving timing closure and providing pipeline decoupling. The buffer automatically reads from the upstream FIFO whenever it has space, and presents a standard FIFO-like empty/rdata/rena interface to the downstream consumer.

## Parameters

| Parameter      | Default | Description |
|----------------|---------|-------------|
| `AXD`          | 64      | Data bus width in bits |
| `BUFFER_DEPTH` | 2       | Number of buffer register stages (circular buffer depth) |

## Port Map

| Port            | Direction | Width       | Description |
|-----------------|-----------|-------------|-------------|
| `clk`           | input     | 1           | Core clock |
| `rstn`          | input     | 1           | Active-low asynchronous reset |
| `in_fifo_rena`  | output    | 1           | Read enable to upstream FIFO — asserted when buffer has space and FIFO is not empty |
| `in_fifo_rdata` | input     | `[AXD-1:0]`| Read data from upstream FIFO |
| `in_fifo_empty` | input     | 1           | Empty flag from upstream FIFO |
| `out_fifo_rena` | input     | 1           | Read enable from downstream consumer |
| `out_fifo_rdata`| output    | `[AXD-1:0]`| Buffered read data to downstream consumer |
| `out_fifo_empty`| output    | 1           | Buffered empty flag to downstream consumer |

## Architecture

The module implements a circular buffer with `write_ptr`, `read_ptr`, and `count` registers. It autonomously pulls data from the upstream FIFO whenever the buffer is not full, and presents stored data to the downstream consumer through a registered output.

```mermaid
flowchart LR
    subgraph FIFO_Read_Buffer
        CTRL["Control Logic\nwrite_ptr / read_ptr / count"]
        BUF["buffer_stages\n[0:BUFFER_DEPTH-1]"]
        OUT["Registered\nout_fifo_rdata"]
    end

    FIFO["Upstream\nFIFO"] -- "in_fifo_rdata[AXD-1:0]" --> BUF
    FIFO -- "in_fifo_empty" --> CTRL
    CTRL -- "in_fifo_rena\n(!full & !empty)" --> FIFO
    CTRL -- "write_ptr" --> BUF
    CTRL -- "read_ptr" --> BUF
    BUF -- "buffer_stages[read_ptr]" --> OUT
    OUT -- "out_fifo_rdata" --> DS["Downstream\nConsumer"]
    DS -- "out_fifo_rena" --> CTRL
    CTRL -- "out_fifo_empty\n(count == 0)" --> DS
```

### Circular Buffer Operation

The buffer uses a write pointer and read pointer that wrap around at `BUFFER_DEPTH - 1`. A separate `count` register tracks occupancy, deriving full and empty conditions:

```
buffer_empty = (count == 0)
buffer_full  = (count == BUFFER_DEPTH)
```

```mermaid
flowchart LR
    A["Upstream FIFO\nin_fifo_rdata"] -->|"!full & !empty"| B["buffer_stages\n[write_ptr]"]
    B --> C["buffer_stages\n[read_ptr]"]
    C -->|"registered"| D["out_fifo_rdata"]
    D --> E["Downstream\nConsumer"]
    E -->|"out_fifo_rena\n& !buffer_empty"| C
```

### Pointer State Machine

The buffer management logic handles four cases based on simultaneous read and write enables:

```mermaid
stateDiagram-v2
    [*] --> IDLE : rstn = 0\n(ptrs = 0, count = 0)

    IDLE --> WRITE_ONLY : buffer_write_en & ~buffer_read_en
    IDLE --> READ_ONLY : ~buffer_write_en & buffer_read_en
    IDLE --> READ_WRITE : buffer_write_en & buffer_read_en
    IDLE --> IDLE : ~buffer_write_en & ~buffer_read_en

    WRITE_ONLY --> IDLE : Next cycle eval
    READ_ONLY --> IDLE : Next cycle eval
    READ_WRITE --> IDLE : Next cycle eval

    note right of WRITE_ONLY
        write_ptr advances
        count increments
    end note

    note right of READ_ONLY
        read_ptr advances
        count decrements
    end note

    note right of READ_WRITE
        Both ptrs advance
        count unchanged
    end note
```

### Signal Timing

```mermaid
sequenceDiagram
    participant FIFO as Upstream FIFO
    participant BUF as FIFO_Read_Buffer
    participant DS as Downstream Consumer

    Note over FIFO: in_fifo_empty deasserts
    FIFO->>BUF: in_fifo_empty = 0, in_fifo_rdata = D0
    Note over BUF: buffer not full → auto-fetch
    BUF->>FIFO: in_fifo_rena = 1
    Note over BUF: buffer_stages[0] ← D0, count = 1

    FIFO->>BUF: in_fifo_rdata = D1
    BUF->>FIFO: in_fifo_rena = 1
    Note over BUF: buffer_stages[1] ← D1, count = 2 (full)

    BUF->>FIFO: in_fifo_rena = 0
    Note over BUF: Buffer full, stop fetching

    DS->>BUF: out_fifo_rena = 1
    BUF->>DS: out_fifo_rdata = D0, out_fifo_empty = 0
    Note over BUF: read_ptr advances, count = 1

    Note over BUF: Buffer has space → resume fetching
    BUF->>FIFO: in_fifo_rena = 1
```

## Internal Signals

| Signal            | Width            | Description |
|-------------------|------------------|-------------|
| `buffer_stages`   | struct array     | Circular buffer register array of depth `BUFFER_DEPTH` |
| `write_ptr`       | `BUFFER_BITS`    | Write pointer into `buffer_stages` |
| `read_ptr`        | `BUFFER_BITS`    | Read pointer into `buffer_stages` |
| `count`           | `BUFFER_BITS`    | Number of valid entries in the buffer |
| `buffer_empty`    | 1                | `count == 0` |
| `buffer_full`     | 1                | `count == BUFFER_DEPTH` |
| `upstream_read_en`| 1                | `!buffer_full && !in_fifo_empty` |
| `buffer_write_en` | 1                | Same as `upstream_read_en` |
| `buffer_read_en`  | 1                | `out_fifo_rena && !buffer_empty` |

## Sub-Module Hierarchy

```mermaid
graph TD
    A[FIFO_Read_Buffer] --> B["buffer_stages\n(register array)"]
    A --> C["Pointer Logic\n(write_ptr, read_ptr, count)"]
    A --> D["Output Register\n(out_fifo_rdata)"]
```

## Read Enable Logic

The upstream FIFO read enable is generated combinationally:

```
in_fifo_rena = !buffer_full && !in_fifo_empty
```

This ensures the upstream FIFO is read only when:
1. The buffer has room (`!buffer_full`), **AND**
2. The upstream FIFO has data (`!in_fifo_empty`)

The downstream empty signal directly reflects buffer occupancy:

```
out_fifo_empty = (count == 0)
```

## UVM Verification Testbench

### UVM Topology

```mermaid
graph TD
    TB["FIFO_Read_Buffer_uvm_tb"]
    TB --> INTF["FIFO_Read_BufferInterface"]
    TB --> FIFO_INST["SynchronousFIFO\n(upstream FIFO)"]
    TB --> DUT["FIFO_Read_Buffer\n(DUT)"]
    TB --> UVM["run_test\n(FIFO_Read_BufferTest)"]

    UVM --> ENV["FIFO_Read_BufferEnvironment"]
    ENV --> WR_AGT["FIFO_Read_BufferWriteAgent"]
    ENV --> RD_AGT["FIFO_Read_BufferReadAgent"]
    ENV --> SCB["FIFO_Read_BufferScoreBoard"]

    WR_AGT --> WR_SQR["WriteSequencer"]
    WR_AGT --> WR_DRV["WriteDriver\n(wena/wdat)"]
    WR_AGT --> WR_MTR["WriteMonitor\n(wr_ap)"]

    RD_AGT --> RD_SQR["ReadSequencer"]
    RD_AGT --> RD_DRV["ReadDriver\n(out_fifo_rena)"]
    RD_AGT --> RD_MTR["ReadMonitor\n(rd_ap)"]

    WR_MTR -- "analysis port" --> SCB
    RD_MTR -- "analysis port" --> SCB
```

### HVL Directory Structure

```
hvl/
├── FIFO_Read_Buffer_uvm_tb.sv                    (UVM TB top module)
├── FIFO_Read_BufferHDL_pkg.sv                     (Package — dependency-ordered includes)
├── Interface/src/
│   └── FIFO_Read_BufferInterface.sv               (SV interface — compiled separately)
├── Config/src/
│   └── FIFO_Read_BufferConfig.svh
├── SequenceItems/src/
│   ├── FIFO_Read_BufferWriteSequenceItem.svh
│   └── FIFO_Read_BufferReadSequenceItem.svh
├── Sequence/src/
│   └── FIFO_Read_BufferSequence.svh
├── Sequencer/src/
│   └── FIFO_Read_BufferSequencer.svh
├── Driver/src/
│   ├── FIFO_Read_BufferWriteDriver.svh            (Drives wena/wdat into upstream FIFO)
│   └── FIFO_Read_BufferReadDriver.svh             (Drives out_fifo_rena backpressure)
├── Monitor/src/
│   ├── FIFO_Read_BufferWriteMonitor.svh           (Captures FIFO writes)
│   └── FIFO_Read_BufferReadMonitor.svh            (Captures buffered reads)
├── Agent/src/
│   ├── FIFO_Read_BufferWriteAgent.svh
│   └── FIFO_Read_BufferReadAgent.svh
├── ScoreBoard/src/
│   └── FIFO_Read_BufferScoreBoard.svh
├── Environment/src/
│   └── FIFO_Read_BufferEnvironment.svh
└── Test/src/
    └── FIFO_Read_BufferTest.svh
```

### Test Phases

| Phase | Description |
|-------|-------------|
| **Phase 1** | Directed writes (boundary patterns, walking ones) followed by always-ready reads — serial data integrity check |
| **Phase 2** | Concurrent random writes and always-ready reads — sustained throughput stress test |
| **Phase 3** | Concurrent random writes with randomized backpressure reads — flow-control stress test with cycling `out_fifo_rena` |
| **Drain** | Final wait to ensure all buffer stages are flushed and scoreboard queue is empty |

### Scoreboard Operation

The scoreboard maintains an internal SystemVerilog queue as a golden reference model:

- **On FIFO write** (from `WriteMonitor`): Push `wdat` to the back of the reference queue
- **On buffered read** (from `ReadMonitor`): Pop from the front of the reference queue and compare with `out_fifo_rdata`
- **Coverage**: Tracks data boundary values (all-zeros, all-ones, alternating patterns), queue occupancy levels, and full/empty conditions
