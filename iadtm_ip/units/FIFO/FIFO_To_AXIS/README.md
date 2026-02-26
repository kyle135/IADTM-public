# FIFO\_To\_AXIS

A parameterizable bridge that reads data from a standard FIFO interface and outputs it on an AXI-Stream (AXIS) interface with proper `tvalid`/`tready` handshaking. Uses an internal `AXIS_Buffer` for single-word pipeline buffering, ensuring zero-bubble throughput when the downstream slave is always ready.

## Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `AXD`     | 32      | Data bus width in bits (FIFO and AXI-Stream) |

## Port Map

| Port          | Direction | Width       | Description |
|---------------|-----------|-------------|-------------|
| `clk`         | input     | 1           | Core clock (shared by FIFO read and AXI-Stream domains) |
| `rstn`        | input     | 1           | Active-low asynchronous reset |
| `fifo_rena`   | output    | 1           | FIFO read enable — asserted when FIFO is not empty and buffer can accept |
| `fifo_rdata`  | input     | `[AXD-1:0]`| FIFO read data |
| `fifo_empty`  | input     | 1           | FIFO empty flag |
| `axis_tready` | input     | 1           | AXI-Stream downstream ready |
| `axis_tvalid` | output    | 1           | AXI-Stream data valid |
| `axis_tdata`  | output    | `[AXD-1:0]`| AXI-Stream data |

## Architecture

The module is a thin adapter layer: it generates `fifo_rena` from FIFO status and buffer readiness, then delegates all AXI-Stream valid/ready handshaking to the `AXIS_Buffer` sub-module.

```mermaid
flowchart LR
    subgraph FIFO_To_AXIS
        rena_logic["fifo_rena =\n~fifo_empty &\nfifo_ready"]
        BUF["AXIS_Buffer"]
    end

    FIFO["Upstream\nFIFO"] -- "fifo_rdata[AXD-1:0]" --> BUF
    FIFO -- "fifo_empty" --> rena_logic
    rena_logic -- "fifo_rena" --> FIFO
    BUF -- "fifo_ready\n(axis_in_ready)" --> rena_logic
    BUF -- "axis_tdata[AXD-1:0]\naxis_tvalid" --> Slave["Downstream\nAXIS Slave"]
    Slave -- "axis_tready" --> BUF
```

### Data Flow

```mermaid
flowchart LR
    A[FIFO\nfifo_rdata] -->|~fifo_empty| B[AXIS_Buffer\naxis_in]
    B -->|axis_in_ready\nfifo_ready| C{fifo_rena\nlogic}
    C -->|fifo_rena| A
    B -->|axis_out_valid\naxis_tvalid| D[AXI-Stream\nOutput]
    B -->|axis_out_data\naxis_tdata| D
    D -->|axis_tready| B
```

### AXIS\_Buffer State Machine

The `AXIS_Buffer` sub-module implements a 2-state FSM for single-word pipeline buffering:

```mermaid
stateDiagram-v2
    [*] --> IDLE : rstn = 0

    IDLE --> STORE : in_valid & in_ready\n& ~store_valid
    IDLE --> IDLE : ~in_valid\n(no data)

    STORE --> STORE : in_valid & out_ready\n(pipeline: accept new,\nsend stored)
    STORE --> IDLE : ~in_valid & out_ready\n(drain stored word)
    STORE --> STORE : ~out_ready\n(backpressure:\nhold stored data)
```

### Signal Timing

```mermaid
sequenceDiagram
    participant FIFO as Upstream FIFO
    participant Bridge as FIFO_To_AXIS
    participant Buffer as AXIS_Buffer
    participant Slave as AXIS Slave

    Note over FIFO: fifo_empty deasserts
    FIFO->>Bridge: fifo_empty = 0, fifo_rdata = D0
    Bridge->>Buffer: axis_in_valid = 1, axis_in_data = D0
    Buffer-->>Bridge: axis_in_ready = 1 (fifo_ready)
    Bridge->>FIFO: fifo_rena = 1

    Note over Buffer: Stores D0 (IDLE→STORE)

    Slave->>Buffer: axis_tready = 1
    Buffer->>Slave: axis_tvalid = 1, axis_tdata = D0

    Note over Buffer: Handshake complete
```

## Sub-Module Hierarchy

```mermaid
graph TD
    A[FIFO_To_AXIS] --> B[AXIS_Buffer]
    B --> B1["2-state FSM\n(IDLE / STORE)"]
    B --> B2["Single-word\ndata register"]
```

## FIFO Read Enable Logic

The read enable is generated combinationally:

```
fifo_rena = ~fifo_empty & fifo_ready
```

Where `fifo_ready` is the `axis_in_ready` output of the `AXIS_Buffer`:

```
axis_in_ready = ~axis_store_valid | (axis_out_ready & axis_store_valid)
```

This ensures the FIFO is only read when:
1. The FIFO has data (`~fifo_empty`), **AND**
2. The buffer can accept it (`fifo_ready`): either the buffer is empty, or the buffer is full but the downstream slave is consuming the stored word this cycle.

## UVM Verification Testbench

### UVM Topology

```mermaid
graph TD
    TB["FIFO_To_AXIS_uvm_tb"]
    TB --> INTF["FIFO_To_AXISInterface"]
    TB --> FIFO_INST["AsynchronousFIFO\n(stimulus FIFO)"]
    TB --> DUT["FIFO_To_AXIS\n(DUT)"]
    TB --> UVM["run_test\n(FIFO_To_AXISTest)"]

    UVM --> ENV["FIFO_To_AXISEnvironment"]
    ENV --> WR_AGT["FIFO_To_AXISWriteAgent"]
    ENV --> RD_AGT["FIFO_To_AXISReadAgent"]
    ENV --> SCB["FIFO_To_AXISScoreBoard"]

    WR_AGT --> WR_SQR["WriteSequencer"]
    WR_AGT --> WR_DRV["WriteDriver\n(wena/wdat)"]
    WR_AGT --> WR_MTR["WriteMonitor\n(wr_ap)"]

    RD_AGT --> RD_SQR["ReadSequencer"]
    RD_AGT --> RD_DRV["ReadDriver\n(axis_tready)"]
    RD_AGT --> RD_MTR["ReadMonitor\n(rd_ap)"]

    WR_MTR -- "analysis port" --> SCB
    RD_MTR -- "analysis port" --> SCB
```

### HVL Directory Structure

```
hvl/
├── FIFO_To_AXIS_tb.sv                          (Original basic testbench)
├── FIFO_To_AXIS_uvm_tb.sv                      (UVM TB top module)
├── FIFO_To_AXISHDL_pkg.sv                       (Package — dependency-ordered includes)
├── Interface/src/
│   └── FIFO_To_AXISInterface.sv                 (SV interface — compiled separately)
├── Config/src/
│   └── FIFO_To_AXISConfig.svh
├── SequenceItems/src/
│   ├── FIFO_To_AXISWriteSequenceItem.svh
│   └── FIFO_To_AXISReadSequenceItem.svh
├── Sequence/src/
│   └── FIFO_To_AXISSequence.svh
├── Sequencer/src/
│   └── FIFO_To_AXISSequencer.svh
├── Driver/src/
│   ├── FIFO_To_AXISWriteDriver.svh              (Drives wena/wdat into FIFO)
│   └── FIFO_To_AXISReadDriver.svh               (Drives axis_tready backpressure)
├── Monitor/src/
│   ├── FIFO_To_AXISWriteMonitor.svh             (Captures FIFO writes)
│   └── FIFO_To_AXISReadMonitor.svh              (Captures AXIS handshakes)
├── Agent/src/
│   ├── FIFO_To_AXISWriteAgent.svh
│   └── FIFO_To_AXISReadAgent.svh
├── ScoreBoard/src/
│   └── FIFO_To_AXISScoreBoard.svh
├── Environment/src/
│   └── FIFO_To_AXISEnvironment.svh
└── Test/src/
    └── FIFO_To_AXISTest.svh
```

### Test Phases

| Phase | Description |
|-------|-------------|
| **Phase 1** | Directed writes (boundary patterns, walking ones) followed by always-ready reads — serial data integrity check |
| **Phase 2** | Concurrent random writes and always-ready reads — sustained throughput stress test |
| **Phase 3** | Concurrent random writes with randomized backpressure reads — flow-control stress test with `tready` toggling |
| **Drain** | Final wait to ensure all pipeline stages are flushed and scoreboard queue is empty |

### Scoreboard Operation

The scoreboard maintains an internal SystemVerilog queue as a golden reference model:

- **On FIFO write** (from `WriteMonitor`): Push `wdat` to the back of the reference queue
- **On AXIS handshake** (from `ReadMonitor`): Pop from the front of the reference queue and compare with `tdata`
- **Coverage**: Tracks data boundary values (all-zeros, all-ones, walking ones), queue occupancy levels, and full/empty conditions

### Functional Coverage Groups

| Coverpoint | Bins | Description |
|------------|------|-------------|
| `cp_wdat_boundary` | zero, all_ones, alt_10, alt_01, msb_only, lsb_only, others | Data pattern coverage |
| `cp_occupancy` | empty, low, mid, high, full | Reference queue depth distribution |
| `cp_full` | 0, 1 | FIFO full condition observed |
| `cp_empty` | 0, 1 | FIFO empty condition observed |

## Design Notes

1. **AXIS\_Buffer Decoupling**: The `axis_tvalid` output is driven entirely by the `AXIS_Buffer`. It does **not** depend on the current FIFO `empty` state. Once data enters the buffer, it remains valid until consumed by a downstream handshake — even if the FIFO becomes empty in the meantime.

2. **FIFO Interface Assumption**: The module assumes a **First-Word-Fall-Through (FWFT)** FIFO interface where `fifo_rdata` is valid whenever `fifo_empty = 0`, and asserting `fifo_rena` consumes the current word and advances the read pointer. If using a registered-output FIFO, an additional pipeline stage or read-ahead logic may be required.

3. **Single-Clock Read Domain**: The FIFO read port and the AXI-Stream interface share the same clock (`clk`) and reset (`rstn`). Clock domain crossing, if needed, must be handled by the upstream FIFO (e.g., `AsynchronousFIFO`).

4. **No `tlast` / `tkeep` / `tstrb`**: This minimal adapter only bridges the data channel. If packet framing is needed, `axis_tlast` support should be added via sideband signals from the FIFO or an external controller.

5. **Backpressure Propagation**: When the downstream slave deasserts `axis_tready`, the buffer fills and `fifo_ready` (`axis_in_ready`) deasserts. This in turn deasserts `fifo_rena`, halting FIFO reads. Backpressure propagates from the AXI-Stream slave all the way through to the FIFO in a single combinational path.
