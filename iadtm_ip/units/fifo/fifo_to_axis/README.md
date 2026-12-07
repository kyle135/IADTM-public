# FIFO\_To\_AXIS

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

A parameterizable bridge that reads data from a standard FIFO interface and outputs it on an AXI-Stream (AXIS) interface with proper `tvalid`/`tready` handshaking. Uses an internal `axis_buffer` for single-word pipeline buffering, ensuring zero-bubble throughput when the downstream slave is always ready.

## Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `AXD`     | 32      | Data bus width in bits (FIFO and AXI-Stream) |

## Port Map

| Port          | Direction | Width       | Description |
|---------------|-----------|-------------|-------------|
| `clk`         | input     | 1           | Core clock (shared by FIFO read and AXI-Stream domains) |
| `rst_n`        | input     | 1           | Active-low asynchronous reset |
| `fifo_rena`   | output    | 1           | FIFO read enable — asserted when FIFO is not empty and buffer can accept |
| `fifo_rdata`  | input     | `[AXD-1:0]`| FIFO read data |
| `fifo_empty`  | input     | 1           | FIFO empty flag |
| `axis_tready` | input     | 1           | AXI-Stream downstream ready |
| `axis_tvalid` | output    | 1           | AXI-Stream data valid |
| `axis_tdata`  | output    | `[AXD-1:0]`| AXI-Stream data |

## Architecture

The module is a thin adapter layer: it generates `fifo_rena` from FIFO status and buffer readiness, then delegates all AXI-Stream valid/ready handshaking to the `axis_buffer` sub-module.

```mermaid
flowchart LR
    subgraph fifo_to_axis
        rena_logic["fifo_rena =\n~fifo_empty &\nfifo_ready"]
        BUF["axis_buffer"]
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
    A[FIFO\nfifo_rdata] -->|~fifo_empty| B[axis_buffer\naxis_in]
    B -->|axis_in_ready\nfifo_ready| C{fifo_rena\nlogic}
    C -->|fifo_rena| A
    B -->|axis_out_valid\naxis_tvalid| D[AXI-Stream\nOutput]
    B -->|axis_out_data\naxis_tdata| D
    D -->|axis_tready| B
```

### AXIS\_Buffer Pipeline Register

`axis_buffer` is a one-entry pipeline register: `axis_tvalid`/`axis_tdata` are registered,
the register loads a new word whenever it is empty or its word is accepted downstream in
the same clock, and a word on the output holds until `axis_tready` takes it. (Until
2026-12-07 it was a two-state FSM that could lose a word under back-pressure and
deadlock a sink that waits for `TVALID`; `BUG-074`.)

### Signal Timing

```mermaid
sequenceDiagram
    participant FIFO as Upstream FIFO
    participant Bridge as fifo_to_axis
    participant Buffer as axis_buffer
    participant Slave as AXIS Slave

    Note over FIFO: fifo_empty deasserts
    FIFO->>Bridge: fifo_empty = 0, fifo_rdata = D0
    Bridge->>Buffer: axis_in_valid = 1, axis_in_data = D0
    Buffer-->>Bridge: axis_in_ready = 1 (fifo_ready)
    Bridge->>FIFO: fifo_rena = 1

    Note over Buffer: Registers D0 at the next clock

    Buffer->>Slave: axis_tvalid = 1, axis_tdata = D0
    Slave->>Buffer: axis_tready = 1 (now or later; D0 holds)

    Note over Buffer: Handshake complete
```

## Sub-Module Hierarchy

```mermaid
graph TD
    A[fifo_to_axis] --> B[axis_buffer]
    B --> B1["One-entry pipeline register\n(valid + data)"]
```

## FIFO Read Enable Logic

The read enable is generated combinationally:

```
fifo_rena = ~fifo_empty & fifo_ready
```

Where `fifo_ready` is the `axis_in_ready` output of the `axis_buffer`:

```
axis_in_ready = ~axis_out_valid | axis_out_ready
```

This ensures the FIFO is only read when:
1. The FIFO has data (`~fifo_empty`), **AND**
2. The buffer can accept it (`fifo_ready`): either the buffer is empty, or the buffer is full but the downstream slave is consuming the stored word this cycle.

## UVM Verification Testbench

### UVM Topology

```mermaid
graph TD
    TB["fifo_to_axis_uvm_tb"]
    TB --> INTF["fifo_to_axis_interface"]
    TB --> FIFO_INST["fifo_asynchronous\n(stimulus FIFO)"]
    TB --> DUT["fifo_to_axis\n(DUT)"]
    TB --> UVM["run_test\n(fifo_to_axis_test)"]

    UVM --> ENV["fifo_to_axis_environment"]
    ENV --> WR_AGT["fifo_to_axis_write_agent"]
    ENV --> RD_AGT["fifo_to_axis_read_agent"]
    ENV --> SCB["fifo_to_axis_score_board"]

    WR_AGT --> WR_SQR["WriteSequencer"]
    WR_AGT --> WR_DRV["WriteDriver\n(i_wena/i_wdat)"]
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
├── fifo_to_axis_tb.sv                                 (Directed basic testbench)
├── fifo_to_axis_uvm_tb.sv                             (UVM TB top — instantiates fifo_asynchronous + DUT)
├── fifo_to_axis_hdl_pkg.sv                            (Package — dependency-ordered includes)
├── interface/src/
│   └── fifo_to_axis_interface.sv                      (SV interface — compiled separately)
├── config/src/
│   └── fifo_to_axis_config.svh
├── sequence_items/src/
│   ├── fifo_to_axis_write_sequence_item.svh
│   └── fifo_to_axis_read_sequence_item.svh
├── sequence/src/
│   └── fifo_to_axis_sequence.svh
├── sequencer/src/
│   └── fifo_to_axis_sequencer.svh
├── driver/src/
│   ├── fifo_to_axis_write_driver.svh                  (Drives i_wena/i_wdat into fifo_asynchronous)
│   └── fifo_to_axis_read_driver.svh                   (Drives axis_tready backpressure)
├── monitor/src/
│   ├── fifo_to_axis_write_monitor.svh                 (Captures FIFO writes)
│   └── fifo_to_axis_read_monitor.svh                  (Captures AXIS handshakes)
├── agent/src/
│   ├── fifo_to_axis_write_agent.svh
│   └── fifo_to_axis_read_agent.svh
├── score_board/src/
│   └── fifo_to_axis_score_board.svh
├── environment/src/
│   └── fifo_to_axis_environment.svh
└── test/src/
    └── fifo_to_axis_test.svh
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

1. **AXIS\_Buffer Decoupling**: The `axis_tvalid` output is driven entirely by the `axis_buffer`. It does **not** depend on the current FIFO `empty` state. Once data enters the buffer, it remains valid until consumed by a downstream handshake — even if the FIFO becomes empty in the meantime. (This holds since the 2026-12-07 `axis_buffer` rewrite; before it, a stalled word was dropped, `BUG-074`.)

2. **FIFO Interface Assumption**: The module assumes a **First-Word-Fall-Through (FWFT)** FIFO interface where `fifo_rdata` is valid whenever `fifo_empty = 0`, and asserting `fifo_rena` consumes the current word and advances the read pointer. If using a registered-output FIFO, an additional pipeline stage or read-ahead logic may be required.

3. **Single-Clock Read Domain**: The FIFO read port and the AXI-Stream interface share the same clock (`clk`) and reset (`rst_n`). Clock domain crossing, if needed, must be handled by the upstream FIFO (e.g., `AsynchronousFIFO`).

4. **No `tlast` / `tkeep` / `tstrb`**: This minimal adapter only bridges the data channel. If packet framing is needed, `axis_tlast` support should be added via sideband signals from the FIFO or an external controller.

5. **Backpressure Propagation**: When the downstream slave deasserts `axis_tready`, the buffer fills and `fifo_ready` (`axis_in_ready`) deasserts. This in turn deasserts `fifo_rena`, halting FIFO reads. Backpressure propagates from the AXI-Stream slave all the way through to the FIFO in a single combinational path.
