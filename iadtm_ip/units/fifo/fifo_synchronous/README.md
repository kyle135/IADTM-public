# SynchronousFIFO

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

A parameterizable single-clock-domain FIFO (First In, First Out) memory buffer. Uses Cummings-style pointer comparison with an extra MSB bit for full/empty detection. Internally composed of two `counter` modules (write pointer, read pointer) and a `simple_dual_port_memory` for data storage.

## Parameters

| Parameter | Default      | Description |
|-----------|--------------|-------------|
| `D`       | 32           | Data bus width in bits |
| `N`       | 1024         | FIFO depth in words (must be a power of 2) |
| `A`       | `$clog2(N)`  | Address width (derived) |

## Port Map

| Port          | Direction | Width      | Description |
|---------------|-----------|------------|-------------|
| `clk`         | input     | 1          | Core clock |
| `rst_n`        | input     | 1          | Active-low asynchronous reset |
| `fifo_wdata`  | input     | `[D-1:0]`  | Write data |
| `fifo_wena`   | input     | 1          | Write enable |
| `fifo_full`   | output    | 1          | FIFO full flag — asserted when no more writes can be accepted |
| `fifo_rdata`  | output    | `[D-1:0]`  | Read data (1-cycle latency, registered in memory) |
| `fifo_rena`   | input     | 1          | Read enable |
| `fifo_empty`  | output    | 1          | FIFO empty flag — asserted when no data is available |

## Architecture

The FIFO is built from three sub-modules sharing a single clock domain. Two counters track write and read positions using `P = A + 1` bit pointers (extra MSB for wrap-around detection). A `simple_dual_port_memory` stores the data.

```mermaid
flowchart LR
    subgraph SynchronousFIFO
        WCNT["counter\nu_Counter_dwptr\n(write pointer)"]
        RCNT["counter\nu_Counter_rwptr\n(read pointer)"]
        MEM["simple_dual_port_memory\nu_SimpleDualPortMemory"]
        LOGIC["Full / Empty\nComparison Logic"]
    end

    WR["Write\nInterface"] -- "fifo_wena" --> WCNT
    WR -- "fifo_wdata[D-1:0]" --> MEM
    WR -- "fifo_wena" --> MEM
    WCNT -- "wptr[A-1:0]" --> MEM
    WCNT -- "wptr[P-1:0]" --> LOGIC

    RD["Read\nInterface"] -- "fifo_rena" --> RCNT
    RD -- "fifo_rena" --> MEM
    RCNT -- "rptr[A-1:0]" --> MEM
    RCNT -- "rptr[P-1:0]" --> LOGIC

    MEM -- "fifo_rdata[D-1:0]" --> RD
    LOGIC -- "fifo_full" --> WR
    LOGIC -- "fifo_empty" --> RD
```

### Full / Empty Detection

The Cummings-style full/empty detection uses an extra MSB bit in each pointer. Both pointers are `P = A + 1` bits wide:

```
fifo_full  = (wptr[A-1:0] == rptr[A-1:0]) & (wptr[A] ^ rptr[A])
fifo_empty = (wptr[P-1:0] == rptr[P-1:0])
```

- **Empty:** All pointer bits match — write and read pointers point to the same location with the same wrap-around state
- **Full:** Lower address bits match but MSBs differ — the write pointer has wrapped around exactly once more than the read pointer, meaning `N` items have been written without being read

```mermaid
stateDiagram-v2
    [*] --> EMPTY : rst_n = 0

    EMPTY --> PARTIAL : fifo_wena\n(first write)
    PARTIAL --> PARTIAL : fifo_wena | fifo_rena\n(not at boundary)
    PARTIAL --> EMPTY : fifo_rena\n(last item read)
    PARTIAL --> FULL : fifo_wena\n(Nth write)
    FULL --> PARTIAL : fifo_rena\n(space freed)
```

### Data Flow

```mermaid
flowchart LR
    A["Producer\nfifo_wdata"] -->|"fifo_wena\n& ~fifo_full"| B["simple_dual_port_memory\nmem[wptr]"]
    B -->|"fifo_rena\n& ~fifo_empty"| C["Registered\nfifo_rdata"]
    C --> D["Consumer"]
```

### Signal Timing (Write then Read)

```mermaid
sequenceDiagram
    participant P as Producer
    participant FIFO as SynchronousFIFO
    participant C as Consumer

    Note over FIFO: fifo_empty = 1, fifo_full = 0

    P->>FIFO: fifo_wena = 1, fifo_wdata = D0
    Note over FIFO: wptr advances, count = 1
    FIFO-->>P: fifo_full = 0
    FIFO-->>C: fifo_empty = 0

    P->>FIFO: fifo_wena = 1, fifo_wdata = D1
    Note over FIFO: wptr advances, count = 2

    C->>FIFO: fifo_rena = 1
    Note over FIFO: rptr advances, count = 1
    Note over FIFO: 1-cycle read latency (registered memory)
    FIFO->>C: fifo_rdata = D0 (next cycle)

    C->>FIFO: fifo_rena = 1
    FIFO->>C: fifo_rdata = D1 (next cycle)
    Note over FIFO: fifo_empty = 1
```

## Sub-Module Hierarchy

```mermaid
graph TD
    A[SynchronousFIFO] --> B["counter\n(u_Counter_dwptr)\nWrite Pointer"]
    A --> C["counter\n(u_Counter_rwptr)\nRead Pointer"]
    A --> D["simple_dual_port_memory\n(u_SimpleDualPortMemory)\nData Storage"]
```

### counter Module

The `counter` module is a simple registered counter (width `C` bits). On each clock edge where `inc` is asserted, the counter advances. The counter resets to zero on active-low `rst_n`.

| Port   | Direction | Width      | Description |
|--------|-----------|------------|-------------|
| `clk`  | input     | 1          | Clock |
| `rst_n` | input     | 1          | Active-low reset |
| `inc`  | input     | 1          | Advance counter |
| `cnt`  | output    | `[C-1:0]`  | counter value |

### simple_dual_port_memory Module

Independent write and read ports with registered read output (1-cycle latency).

| Port   | Direction | Width      | Description |
|--------|-----------|------------|-------------|
| `wclk` | input     | 1          | Write clock |
| `wadr` | input     | `[A-1:0]`  | Write address |
| `wena` | input     | 1          | Write enable |
| `wdat` | input     | `[D-1:0]`  | Write data |
| `rclk` | input     | 1          | Read clock |
| `radr` | input     | `[A-1:0]`  | Read address |
| `rena` | input     | 1          | Read enable |
| `rdat` | output    | `[D-1:0]`  | Read data (registered) |

## Design Notes

1. **Power-of-2 depth required:** `N` must be a power of 2 for the Cummings pointer-comparison technique to work correctly
2. **Read latency:** Read data appears one clock cycle after `fifo_rena` is asserted (registered output from `simple_dual_port_memory`)
3. **No overflow/underflow protection:** The caller is responsible for checking `fifo_full` before writing and `fifo_empty` before reading
4. **Single clock domain:** Both read and write ports share the same `clk`; for dual-clock designs, use `AsynchronousFIFO`

## sky130 Layout

`make librelane` stores the data in four `sky130_sram_1kbyte_1rw1r_32x256_8` macros (it
sets the define `SKY130_SRAM`, which selects them in `simple_dual_port_memory`), so it needs the
default `D = 32`, `N = 1024`. As flip-flops the same storage is 32,768 of them.
`syn/librelane.json` places the macros, the upper two
flipped so that the read data pins of all four face the middle of the die. The clock period is 18 ns: the macros
read on the falling edge, so the read data has half a period. The PDK has only a typical
timing model for the macro, so the slow-corner check uses slow logic but typical macro
timing.

## UVM Verification Testbench

### UVM Topology

```mermaid
graph TD
    TB["fifo_synchronous_uvm_tb"]
    TB --> INTF["fifo_synchronous_interface"]
    TB --> DUT["SynchronousFIFO\n(DUT)"]
    TB --> UVM["run_test\n(fifo_synchronous_test)"]

    UVM --> ENV["fifo_synchronous_environment"]
    ENV --> WR_AGT["fifo_synchronous_write_agent"]
    ENV --> RD_AGT["fifo_synchronous_read_agent"]
    ENV --> SCB["fifo_synchronous_score_board"]

    WR_AGT --> WR_SQR["WriteSequencer"]
    WR_AGT --> WR_DRV["WriteDriver\n(wena/wdat)"]
    WR_AGT --> WR_MTR["WriteMonitor\n(wr_ap)"]

    RD_AGT --> RD_SQR["ReadSequencer"]
    RD_AGT --> RD_DRV["ReadDriver\n(rena)"]
    RD_AGT --> RD_MTR["ReadMonitor\n(rd_ap)"]

    WR_MTR -- "analysis port" --> SCB
    RD_MTR -- "analysis port" --> SCB
```

### HVL Directory Structure

```
hvl/
├── fifo_synchronous_uvm_tb.sv                     (UVM TB top module)
├── fifo_synchronous_hvl_pkg.sv                      (Package — dependency-ordered includes)
├── Interface/src/
│   └── fifo_synchronous_interface.sv                (SV interface — compiled separately)
├── Config/src/
│   └── fifo_synchronous_config.svh
├── SequenceItems/src/
│   ├── fifo_synchronous_write_sequence_item.svh
│   └── fifo_synchronous_read_sequence_item.svh
├── Sequence/src/
│   └── fifo_synchronous_sequence.svh
├── Sequencer/src/
│   └── fifo_synchronous_sequencer.svh
├── Driver/src/
│   ├── fifo_synchronous_write_driver.svh             (Drives wena/wdat)
│   └── fifo_synchronous_read_driver.svh              (Drives rena backpressure)
├── Monitor/src/
│   ├── fifo_synchronous_write_monitor.svh            (Captures FIFO writes)
│   └── fifo_synchronous_read_monitor.svh             (Captures FIFO reads w/ 1-cycle latency)
├── Agent/src/
│   ├── fifo_synchronous_write_agent.svh
│   └── fifo_synchronous_read_agent.svh
├── ScoreBoard/src/
│   └── fifo_synchronous_score_board.svh
├── Environment/src/
│   └── fifo_synchronous_environment.svh
└── Test/src/
    └── fifo_synchronous_test.svh
```

### Test Phases

| Phase | Description |
|-------|-------------|
| **Phase 1** | Directed writes (boundary patterns, walking ones) followed by always-ready reads — serial data integrity check |
| **Phase 2** | Concurrent random writes and always-ready reads — sustained throughput stress test |
| **Phase 3** | Concurrent random writes with randomized backpressure reads — flow-control stress test with `rena` toggling |
| **Drain** | Final wait to ensure all pipeline stages are flushed and scoreboard queue is empty |

### Scoreboard Operation

The scoreboard maintains an internal SystemVerilog queue as a golden reference model:

- **On FIFO write** (from `WriteMonitor`): Push `wdat` to the back of the reference queue
- **On FIFO read** (from `ReadMonitor`): Pop from the front of the reference queue and compare with `rdat`
- **Read latency:** The `ReadMonitor` accounts for the 1-cycle registered memory latency using a `read_pending` flag — it detects `rena & ~empty` on cycle N, then captures `rdat` on cycle N+1
- **Coverage:** Tracks data boundary values (all-zeros, all-ones, alternating patterns), queue occupancy levels, and full/empty conditions
