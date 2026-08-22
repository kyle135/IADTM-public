# fifo_to_bram

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

A bridge module that reads data from a FIFO and writes it to a Block RAM (BRAM) interface at sequentially incrementing addresses. Transfer begins when the `arm` input is asserted and completes after `N` elements have been written, at which point the `done` output is raised. Deasserting `arm` resets the address counter and done flag, preparing for a new transfer.

## Parameters

| Parameter | Default  | Description |
|-----------|----------|-------------|
| `A`       | 32       | Address bus width in bits |
| `D`       | 32       | Data bus width in bits |
| `N`       | 4096     | Number of elements to transfer |
| `B`       | `D / 8`  | Byte enable width (derived from `D`) |

## Port Map

| Port         | Direction | Width      | Description |
|--------------|-----------|------------|-------------|
| `clk`        | input     | 1          | Core clock |
| `rst_n`       | input     | 1          | Active-low asynchronous reset |
| `arm`        | input     | 1          | Enable transfers — deasserting resets state |
| `done`       | output    | 1          | Transfer complete — asserted after `N` elements written |
| `fifo_rena`  | output    | 1          | FIFO read enable — asserted when actively transferring |
| `fifo_rdata` | input     | `[D-1:0]` | FIFO read data |
| `fifo_empty` | input     | 1          | FIFO empty flag |
| `bram_addr`  | output    | `[A-1:0]` | BRAM write address (increments from 0) |
| `bram_wdata` | output    | `[D-1:0]` | BRAM write data (directly from FIFO) |
| `bram_rdata` | input     | `[D-1:0]` | BRAM read data (unused, kept for interface compatibility) |
| `bram_ena`   | output    | 1          | BRAM enable |
| `bram_wena`  | output    | `[B-1:0]` | BRAM write byte enables |

## Architecture

The module acts as a simple DMA-style bridge between two memory-like interfaces. All signals are in a single clock domain. The core transfer logic is a combinational `active` signal gated by three conditions, plus a sequential block that tracks address and count.

```mermaid
flowchart LR
    subgraph fifo_to_bram
        ACTIVE["active =\narm & ~fifo_empty\n& ~done"]
        ADDR["bram_addr\nSequential counter"]
        XFER["xfer_count\nTransfer counter"]
        PASS["Data Pass-Through\nbram_wdata = fifo_rdata"]
    end

    FIFO["Upstream\nFIFO"] -- "fifo_rdata[D-1:0]" --> PASS
    FIFO -- "fifo_empty" --> ACTIVE
    ACTIVE -- "fifo_rena" --> FIFO

    CTRL["Control"] -- "arm" --> ACTIVE
    ACTIVE -- "done" --> CTRL

    PASS -- "bram_wdata[D-1:0]" --> BRAM["Block RAM"]
    ACTIVE -- "bram_ena" --> BRAM
    ACTIVE -- "bram_wena[B-1:0]" --> BRAM
    ADDR -- "bram_addr[A-1:0]" --> BRAM
```

### Transfer Logic

The `active` wire drives all output enables:

```
active    = arm & ~fifo_empty & ~done
fifo_rena = active
bram_ena  = active
bram_wena = {B{active}}
bram_wdata = fifo_rdata
```

On each active clock cycle, `bram_addr` and `xfer_count` increment. When `xfer_count` reaches `N - 1`, `done` is asserted and the transfer stops.

### Transfer Lifecycle

```mermaid
stateDiagram-v2
    [*] --> IDLE : rst_n = 0

    IDLE --> ACTIVE : arm asserted &\nFIFO not empty
    ACTIVE --> ACTIVE : each clock:\naddr++, count++
    ACTIVE --> DONE : xfer_count == N-1
    DONE --> IDLE : arm deasserted\n(resets addr, count, done)

    ACTIVE --> STALLED : fifo_empty asserted
    STALLED --> ACTIVE : fifo_empty deasserted
```

### Timing Diagram

```mermaid
sequenceDiagram
    participant CTRL as Controller
    participant DUT as fifo_to_bram
    participant FIFO as Upstream FIFO
    participant BRAM as Block RAM

    CTRL->>DUT: arm = 1
    loop Each clock (while active)
        FIFO-->>DUT: fifo_rdata, fifo_empty = 0
        DUT->>FIFO: fifo_rena = 1
        DUT->>BRAM: bram_ena, bram_wena, bram_wdata, bram_addr
        Note over DUT: addr++, count++
    end
    Note over DUT: xfer_count == N-1
    DUT-->>CTRL: done = 1
    CTRL->>DUT: arm = 0
    Note over DUT: addr=0, count=0, done=0
```

## File Structure

```
fifo_to_bram/
├── hdl/
│   └── fifo_to_bram.sv               # RTL source
└── hvl/
    ├── fifo_to_bramhdl_pkg.sv           # UVM package (all includes)
    ├── fifo_to_bram_uvm_tb.sv         # Top-level testbench
    ├── Agent/src/
    │   ├── fifo_to_bram_write_agent.svh   # Active agent (FIFO side)
    │   └── fifo_to_bram_read_agent.svh    # Passive agent (BRAM side)
    ├── Config/src/
    │   └── fifo_to_bram_config.svh
    ├── Driver/src/
    │   └── fifo_to_bram_write_driver.svh  # Emulates upstream FIFO
    ├── Environment/src/
    │   └── fifo_to_bram_environment.svh
    ├── Interface/src/
    │   └── fifo_to_bram_interface.sv
    ├── Monitor/src/
    │   ├── fifo_to_bram_write_monitor.svh # Captures FIFO reads
    │   └── fifo_to_bram_read_monitor.svh  # Captures BRAM writes
    ├── ScoreBoard/src/
    │   └── fifo_to_bram_score_board.svh
    ├── Sequence/src/
    │   └── fifo_to_bram_sequence.svh
    ├── SequenceItems/src/
    │   ├── fifo_to_bram_write_sequence_item.svh
    │   └── fifo_to_bram_read_sequence_item.svh
    ├── Sequencer/src/
    │   └── fifo_to_bram_sequencer.svh
    └── Test/src/
        └── fifo_to_bram_test.svh
```

## UVM Testbench

The UVM environment uses an asymmetric agent architecture:

- **Write Agent (active):** Drives `fifo_rdata` and `fifo_empty` to emulate an upstream FIFO. The monitor captures accepted read transactions (`fifo_rena && !fifo_empty`).
- **Read Agent (passive):** Monitor-only — observes BRAM outputs (`bram_ena && bram_wena != 0`) and captures address/data pairs. No driver needed since BRAM signals are driven by the DUT.
- **Scoreboard:** Verifies data integrity (FIFO data == BRAM data in order) and address sequencing (addresses increment from 0). Includes functional coverage and `report_phase` summary.

### Test Phases

1. **Directed writes** — Boundary values (0x0, 0xFFFF_FFFF, 0xAAAA_AAAA, etc.) and walking ones
2. **Random writes** — Configurable count of random data items with `arm` asserted
3. **Done verification** — Checks that `done` asserts after `N` transfers and that deasserting `arm` properly resets state
