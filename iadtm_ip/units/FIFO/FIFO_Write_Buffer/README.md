# FIFO_Write_Buffer

A parameterizable pipeline buffer that sits between an upstream data producer and a downstream FIFO write port. It decouples timing paths by registering write-enable, write-data, and full signals, enabling timing closure in high-speed designs. Implements a small circular buffer with configurable depth.

## Parameters

| Parameter      | Default | Description |
|----------------|---------|-------------|
| `AXD`          | 64      | Data bus width in bits |
| `BUFFER_DEPTH` | 2       | Number of buffer stages (1 = single-register, 2 = double-buffered, etc.) |

## Port Map

| Port            | Direction | Width        | Description |
|-----------------|-----------|--------------|-------------|
| `clk`           | input     | 1            | Core clock |
| `rstn`          | input     | 1            | Active-low asynchronous reset |
| `in_fifo_wena`  | input     | 1            | Upstream write enable |
| `in_fifo_wdata` | input     | `[AXD-1:0]` | Upstream write data |
| `in_fifo_full`  | output    | 1            | Backpressure to upstream — asserted when buffer is full or downstream FIFO is full |
| `out_fifo_wena` | output    | 1            | Downstream write enable (registered) |
| `out_fifo_wdata`| output    | `[AXD-1:0]` | Downstream write data (registered) |
| `out_fifo_full` | input     | 1            | Downstream FIFO full flag |

## Architecture

The buffer uses a circular array of `BUFFER_DEPTH` stages, managed by `write_ptr`, `read_ptr`, and `count` registers. Data flows from the upstream interface into the buffer array and is read out toward the downstream FIFO one element at a time.

```mermaid
flowchart LR
    subgraph FIFO_Write_Buffer
        BUF["Circular Buffer\nbuffer_stages[0:DEPTH-1]"]
        WP["write_ptr"]
        RP["read_ptr"]
        CNT["count"]
        CTRL["Write/Read\nControl Logic"]
        OUT["Output\nRegisters"]
    end

    UP["Upstream\nProducer"] -- "in_fifo_wena" --> CTRL
    UP -- "in_fifo_wdata[AXD-1:0]" --> BUF

    CTRL -- "buffer_write_en" --> BUF
    CTRL -- "buffer_read_en" --> OUT
    WP -- "index" --> BUF
    RP -- "index" --> BUF

    BUF -- "wdata" --> OUT
    OUT -- "out_fifo_wena" --> DN["Downstream\nFIFO"]
    OUT -- "out_fifo_wdata[AXD-1:0]" --> DN

    DN -- "out_fifo_full" --> CTRL
    CTRL -- "in_fifo_full" --> UP
```

### Buffer Control

The buffer supports four simultaneous cases on each clock edge, selected by `{buffer_write_en, buffer_read_en}`:

| Case   | Write | Read | Action |
|--------|-------|------|--------|
| `2'b00`| No    | No   | No operation — pointers and count unchanged |
| `2'b01`| No    | Yes  | Read only — `read_ptr` advances, `count` decrements |
| `2'b10`| Yes   | No   | Write only — `write_ptr` advances, `count` increments |
| `2'b11`| Yes   | Yes  | Simultaneous — both pointers advance, count unchanged |

### Pointer Wraparound

Pointers use comparison-based wrapping for synthesis-friendly operation:

```
next_ptr = (ptr == BUFFER_DEPTH - 1) ? 0 : ptr + 1
```

### Backpressure

The `in_fifo_full` signal is a combinational OR of the buffer being full and the downstream FIFO being full:

```
in_fifo_full = buffer_full || out_fifo_full
```

This ensures the upstream producer stops immediately when either the buffer or the downstream path cannot accept data.

```mermaid
stateDiagram-v2
    [*] --> EMPTY : rstn = 0

    EMPTY --> PARTIAL : buffer_write_en\n(first write)
    PARTIAL --> PARTIAL : write and/or read\n(not at boundary)
    PARTIAL --> EMPTY : buffer_read_en\n(last item read)
    PARTIAL --> FULL : buffer_write_en\n(buffer_depth reached)
    FULL --> PARTIAL : buffer_read_en\n(space freed)
```

### Pipeline Timing

```mermaid
sequenceDiagram
    participant UP as Upstream
    participant BUF as Buffer
    participant DN as Downstream FIFO

    UP->>BUF: in_fifo_wena + wdata
    Note over BUF: Store in buffer_stages[write_ptr]
    BUF->>DN: out_fifo_wena + wdata (next cycle)
    DN-->>BUF: out_fifo_full
    BUF-->>UP: in_fifo_full
    Note over UP: Stops writing when full
```

## File Structure

```
FIFO_Write_Buffer/
├── hdl/
│   └── FIFO_Write_Buffer.sv          # RTL source
└── hvl/
    ├── FIFOWriteBufferHDL_pkg.sv      # UVM package (all includes)
    ├── FIFO_Write_Buffer_uvm_tb.sv    # Top-level testbench
    ├── Agent/src/
    │   ├── FIFOWriteBufferWriteAgent.svh
    │   └── FIFOWriteBufferReadAgent.svh
    ├── Config/src/
    │   └── FIFOWriteBufferConfig.svh
    ├── Driver/src/
    │   ├── FIFOWriteBufferWriteDriver.svh
    │   └── FIFOWriteBufferReadDriver.svh
    ├── Environment/src/
    │   └── FIFOWriteBufferEnvironment.svh
    ├── Interface/src/
    │   └── FIFOWriteBufferInterface.sv
    ├── Monitor/src/
    │   ├── FIFOWriteBufferWriteMonitor.svh
    │   └── FIFOWriteBufferReadMonitor.svh
    ├── ScoreBoard/src/
    │   └── FIFOWriteBufferScoreBoard.svh
    ├── Sequence/src/
    │   └── FIFOWriteBufferSequence.svh
    ├── SequenceItems/src/
    │   ├── FIFOWriteBufferWriteSequenceItem.svh
    │   └── FIFOWriteBufferReadSequenceItem.svh
    ├── Sequencer/src/
    │   └── FIFOWriteBufferSequencer.svh
    └── Test/src/
        └── FIFOWriteBufferTest.svh
```

## UVM Testbench

The UVM environment uses a dual-agent architecture:

- **Write Agent (active):** Drives `in_fifo_wena` and `in_fifo_wdata` from sequences. Monitors accepted writes (when `in_fifo_wena && !in_fifo_full`).
- **Read Agent (active):** Controls `out_fifo_full` to simulate downstream backpressure. Monitors downstream output (`out_fifo_wena && !out_fifo_full`).
- **Scoreboard:** FIFO-ordered comparison — data entering the buffer must exit in the same order. Includes functional coverage groups and a `report_phase` summary.

### Test Phases

1. **Directed writes** — Boundary values, walking ones
2. **Random concurrent** — Simultaneous random writes with no backpressure
3. **Backpressure stress** — Random writes with random downstream stalls
4. **Drain** — Wait for buffer to empty and verify all data matched
