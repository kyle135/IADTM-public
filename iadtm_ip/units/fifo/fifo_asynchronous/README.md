# AsynchronousFIFO

A parameterizable dual-clock asynchronous FIFO using Gray code pointer synchronization for safe clock domain crossing (CDC). Implements the classic Cummings-style architecture with independent write and read clock domains.

## Parameters

| Parameter   | Default | Description |
|-------------|---------|-------------|
| `D`         | 32      | Data bus width in bits |
| `N`         | 1024    | FIFO depth (must be power of 2) |
| `SYNC_READ` | `1`     | `1` = registered read output (1-cycle latency); `0` = combinational read output |
| `A`         | `$clog2(N)` | Address width (derived) |
| `P`         | `A + 1` | Pointer width with wrap bit (derived) |

## Port Map

| Port        | Direction | Width       | Domain | Description |
|-------------|-----------|-------------|--------|-------------|
| `i_wclk`    | input     | 1           | Write  | Write clock |
| `i_wrst_n`  | input     | 1           | Write  | Write reset (active-low, asynchronous) |
| `i_wena`    | input     | 1           | Write  | Write enable |
| `i_wdat`    | input     | `[D-1:0]`   | Write  | Write data |
| `o_full`    | output    | 1           | Write  | FIFO full flag |
| `i_rclk`    | input     | 1           | Read   | Read clock |
| `i_rrst_n`  | input     | 1           | Read   | Read reset (active-low, asynchronous) |
| `i_rena`    | input     | 1           | Read   | Read enable |
| `o_rdat`    | output    | `[D-1:0]`   | Read   | Read data (`SYNC_READ=1`: registered 1-cycle latency; `SYNC_READ=0`: combinational) |
| `o_empty`   | output    | 1           | Read   | FIFO empty flag |

## Architecture

```mermaid
graph LR
    subgraph "Write Clock Domain (wclk)"
        WE[wena / wdat] --> CNT_W["counter<br/>(dwptr)"]
        CNT_W --> GCE_W["GrayCodeEncode<br/>(gwptr)"]
        CNT_W -->|"dwptr[A-1:0]"| MEM["SimpleDualPort<br/>Memory"]
        WE -->|wdat| MEM
        GCD_WR["GrayCodeDecode<br/>(wclk_drptr)"] --> FULL{"full = <br/>addr match &<br/>MSB differ"}
        CNT_W --> FULL
    end

    subgraph "Read Clock Domain (rclk)"
        RE[rena] --> CNT_R["counter<br/>(drptr)"]
        CNT_R --> GCE_R["GrayCodeEncode<br/>(grptr)"]
        CNT_R -->|"drptr[A-1:0]"| MEM
        MEM -->|rdat| ROUT[rdat]
        GCD_RW["GrayCodeDecode<br/>(rclk_dwptr)"] --> EMPTY{"empty = <br/>pointers<br/>equal"}
        CNT_R --> EMPTY
    end

    subgraph "CDC: Write → Read"
        GCE_W -->|gwptr| SYNC_WR["TwoStage<br/>Synchronizer"] -->|rclk_gwptr| GCD_RW
    end

    subgraph "CDC: Read → Write"
        GCE_R -->|grptr| SYNC_RW["TwoStage<br/>Synchronizer"] -->|wclk_grptr| GCD_WR
    end

    style MEM fill:#f9f,stroke:#333
    style FULL fill:#fbb,stroke:#333
    style EMPTY fill:#bbf,stroke:#333
```

## Pointer Synchronization Flow

The FIFO uses Gray code encoding for safe multi-bit pointer crossing between clock domains. Gray code guarantees only one bit changes per counter increment, preventing metastability-induced corruption in the synchronizer.

The bundled `two_stage_synchronizer` instances include an active-low asynchronous reset (`i_drst_n`) to ensure the synchronizer flip-flops initialize to a known-zero state on reset rather than X. The write-to-read synchronizer (`u_sync_gwptr_to_rclk`) is reset by `i_rrst_n`; the read-to-write synchronizer (`u_sync_grptr_to_wclk`) is reset by `i_wrst_n`.

```mermaid
sequenceDiagram
    participant WC as Write counter
    participant GE as GrayCodeEncode
    participant SYNC as TwoStageSynchronizer
    participant GD as GrayCodeDecode
    participant FLAG as Full/Empty Logic

    WC->>GE: Binary pointer (dwptr)
    GE->>SYNC: Gray pointer (gwptr)
    Note over SYNC: 2 flip-flop stages<br/>on destination clock
    SYNC->>GD: Synchronized gray ptr
    GD->>FLAG: Decoded binary ptr
    FLAG->>FLAG: compare with local ptr
```

## Full and Empty Flag Logic

```
full  = (dwptr[A-1:0] == wclk_drptr[A-1:0]) & (dwptr[A] ^ wclk_drptr[A])
         └── address bits match ──────────┘   └── wrap bits differ ──────┘

empty = (rclk_dwptr[P-1:0] == drptr[P-1:0])
         └── all pointer bits match ───────┘
```

- **Full** (write domain): Address portions are equal but MSB wrap bits differ — write pointer has wrapped one more time than the read pointer, meaning the FIFO is full.
- **Empty** (read domain): All pointer bits are equal — write and read pointers point to the same location, meaning the FIFO has no data.

## Sub-Module Hierarchy

```mermaid
graph TD
    AFIFO[AsynchronousFIFO] --> CNT1["counter<br/>(u_Counter_dwptr)"]
    AFIFO --> CNT2["counter<br/>(u_Counter_rwptr)"]
    AFIFO --> GCE1["GrayCodeEncode<br/>(GrayCodeEncode_wptr)"]
    AFIFO --> GCE2["GrayCodeEncode<br/>(GrayCodeEncode_rptr)"]
    AFIFO --> SYNC1["TwoStageSynchronizer<br/>(u_TwoStageSynchronizer_gwptr)"]
    AFIFO --> SYNC2["TwoStageSynchronizer<br/>(u_TwoStageSynchronizer_grptr)"]
    AFIFO --> GCD1["GrayCodeDecode<br/>(GrayCodeDecode_rclk_dwptr)"]
    AFIFO --> GCD2["GrayCodeDecode<br/>(GrayCodeDecode_wclk_rptr)"]
    AFIFO --> MEM["simple_dual_port_memory<br/>(u_SimpleDualPortMemory)"]

    style AFIFO fill:#ffd,stroke:#333
    style MEM fill:#f9f,stroke:#333
```

## UVM Verification Testbench

The UVM testbench uses a dual-agent architecture to independently drive and monitor the write and read clock domains.

```mermaid
graph TD
    subgraph "UVM Test"
        TEST[asynchronous_fifo_test]
    end

    subgraph "UVM Environment"
        TEST --> ENV[asynchronous_fifo_environment]
        ENV --> WR_AGT
        ENV --> RD_AGT
        ENV --> SCB[asynchronous_fifo_score_board<br/>Reference Queue Model]

        subgraph "Write Agent"
            WR_AGT[WriteAgent] --> WR_SQR[WriteSequencer]
            WR_AGT --> WR_DRV[WriteDriver]
            WR_AGT --> WR_MTR[WriteMonitor]
            WR_SQR --> WR_DRV
        end

        subgraph "Read Agent"
            RD_AGT[ReadAgent] --> RD_SQR[ReadSequencer]
            RD_AGT --> RD_DRV[ReadDriver]
            RD_AGT --> RD_MTR[ReadMonitor]
            RD_SQR --> RD_DRV
        end

        WR_MTR -->|"wr_ap (write data)"| SCB
        RD_MTR -->|"rd_ap (read data)"| SCB
    end

    subgraph "DUT"
        WR_DRV -->|"wclk domain"| DUT[AsynchronousFIFO]
        RD_DRV -->|"rclk domain"| DUT
        DUT -->|"wclk domain"| WR_MTR
        DUT -->|"rclk domain"| RD_MTR
    end

    style TEST fill:#efe,stroke:#333
    style SCB fill:#fbb,stroke:#333
    style DUT fill:#ffd,stroke:#333
```

### Test Phases

| Phase | Description |
|-------|-------------|
| **Phase 1** | Directed writes (boundary patterns, walking ones) followed by serial reads |
| **Phase 2** | Concurrent random writes and reads (stress test with clock domain asymmetry) |
| **Drain** | Final wait to ensure all pipeline stages are flushed |

### Scoreboard Operation

The scoreboard maintains an internal SystemVerilog queue as a golden reference model:
- **On write**: Push `wdat` to the back of the reference queue
- **On read**: Pop from the front of the reference queue and compare with `rdat`
- **Coverage**: Tracks data boundary values, FIFO occupancy levels, and full/empty conditions

### File Structure

```
hvl/
├── asynchronous_fifo_tb.sv                          (UVM TB top)
├── asynchronous_fifo_tb_basic.sv                    (Original basic TB backup)
├── asynchronous_fifohdl_pkg.sv                      (UVM package)
├── Interface/src/asynchronous_fifo_interface.sv       (SV interface)
├── Config/src/asynchronous_fifo_config.svh            (Config object)
├── SequenceItems/src/
│   ├── asynchronous_fifo_write_sequence_item.svh
│   └── asynchronous_fifo_read_sequence_item.svh
├── Sequence/src/asynchronous_fifo_sequence.svh        (Directed + Random + Read)
├── Sequencer/src/asynchronous_fifo_sequencer.svh      (Write + Read typedefs)
├── Driver/src/
│   ├── asynchronous_fifo_write_driver.svh
│   └── asynchronous_fifo_read_driver.svh
├── Monitor/src/
│   ├── asynchronous_fifo_write_monitor.svh
│   └── asynchronous_fifo_read_monitor.svh
├── Agent/src/
│   ├── asynchronous_fifo_write_agent.svh
│   └── asynchronous_fifo_read_agent.svh
├── ScoreBoard/src/asynchronous_fifo_score_board.svh
├── Environment/src/asynchronous_fifo_environment.svh
└── Test/src/asynchronous_fifo_test.svh
```

## Design Notes

1. **Read Latency**: `simple_dual_port_memory` has a registered read output, so `rdat` is valid **one `rclk` cycle after** `rena` is asserted. The read monitor accounts for this pipeline delay.

2. **No Full/Empty Protection**: The DUT does **not** internally gate writes when `full=1` or reads when `empty=1`. It is the user's responsibility to check these flags before asserting `wena`/`rena`.

3. **TwoStageSynchronizer has no reset**: After reset, synchronized pointers are indeterminate for up to 2 destination clock cycles. The FIFO must not be accessed until both resets have been deasserted and at least 2 clock cycles of each domain have elapsed.

4. **counter Direction**: The `counter` sub-module decrements (`cnt - 1`). Both write and read pointers follow the same decrementing sequence, preserving FIFO ordering. The full/empty logic remains correct under modular arithmetic for power-of-2 depths.
