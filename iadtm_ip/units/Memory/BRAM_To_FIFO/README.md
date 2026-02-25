# BRAM\_To\_FIFO

Reads all **N** entries from a synchronous BRAM (1-cycle read latency) and writes them sequentially into a FIFO.
The transfer is initiated by holding `arm` high and runs autonomously until all N words have been written.

## Block Diagram

```
                                 Direction of data                     \
                ------------------------------------------------------- \
                ------------------------------------------------------- /
               XILINX BRAM                      BRAM_To_FIFO          /       FIFO
       .------------------------.        .------------------------.        .---------
       | bram_addr    bram_addr |<-------| bram_addr   fifo_wena  |------->| wena
       | bram_rdata  bram_rdata |------->| bram_rdata  fifo_wdat  |------->| wdat
       | bram_wdata  bram_wdata |<-------| bram_wdata  fifo_full  |<-------| full
       | bram_ena      bram_ena |<-------| bram_ena               |        |
       | bram_wena    bram_wena |<-------| bram_wena              |        |
       |                        |        |            arm         |        |
  .----|> bram_clk              |    .---|> clk                   |    .---|> wclk
  |    |        bram_rstn       |    |   |          rstn          |    |   |
  |    '------------o-----------'    |   '------------o-----------'    |   '---------
  |                 |                |                |                |
--+-----------------|----------------'----------------|----------------'
                    |                                 |
--------------------'---------------------------------'-------------------------------
```

## Parameters

| Parameter | Type  | Default | Description                        |
|-----------|-------|---------|------------------------------------|
| `D`       | `int` | 32      | Data bus width in bits              |
| `A`       | `int` | 32      | Address bus width in bits           |
| `B`       | `int` | 4       | Byte-enable bus width in bits       |
| `N`       | `int` | 4096    | Number of BRAM entries to transfer  |

## Port Map

### Global

| Port   | Dir | Width | Description                              |
|--------|-----|-------|------------------------------------------|
| `clk`  | in  | 1     | Core clock                               |
| `rstn` | in  | 1     | Active-low asynchronous reset            |
| `arm`  | in  | 1     | Start / continue transfer (level-sensitive). Must be held high for the duration of the transfer; deasserting aborts the operation. |

### BRAM Interface

| Port         | Dir | Width | Description                                                  |
|--------------|-----|-------|--------------------------------------------------------------|
| `bram_addr`  | out | A     | BRAM address                                                 |
| `bram_rdata` | in  | D     | BRAM read data (valid 1 cycle after `bram_ena` is asserted)  |
| `bram_wdata` | out | D     | BRAM write data (permanently tied to zero — unused)          |
| `bram_ena`   | out | 1     | BRAM chip-enable                                             |
| `bram_wena`  | out | B     | BRAM byte write-enable (permanently zero — read-only)        |

### FIFO Write Interface

| Port        | Dir | Width | Description                    |
|-------------|-----|-------|--------------------------------|
| `fifo_wena` | out | 1     | FIFO write enable              |
| `fifo_wdat` | out | D     | FIFO write data                |
| `fifo_full` | in  | 1     | FIFO full flag (backpressure)  |

## State Machine

```mermaid
stateDiagram-v2
    [*] --> IDLE
    IDLE --> PREFETCH : arm
    PREFETCH --> STREAM : arm held
    PREFETCH --> IDLE : ~arm
    STREAM --> STREAM : ~fifo_full & addr < N-1
    STREAM --> STREAM : fifo_full (stall)
    STREAM --> LAST_WRITE : ~fifo_full & addr == N-1
    STREAM --> IDLE : ~arm
    LAST_WRITE --> DONE : ~fifo_full (final word written)
    LAST_WRITE --> LAST_WRITE : fifo_full (stall)
    LAST_WRITE --> IDLE : ~arm
    DONE --> IDLE
    DONE --> [*]
```

### State Descriptions

| State        | Purpose                                                                                                                                 |
|--------------|-----------------------------------------------------------------------------------------------------------------------------------------|
| `IDLE`       | All outputs deasserted. Waits for `arm` to go high.                                                                                     |
| `PREFETCH`   | Issues the first BRAM read (`bram_ena=1`, `bram_addr=0`). No FIFO write — `bram_rdata` is stale. Fills the read pipeline.               |
| `STREAM`     | Steady-state. `bram_rdata` now holds valid data from the previous cycle's read — write it to FIFO and issue the next read simultaneously.|
| `LAST_WRITE` | The final BRAM read result is on `bram_rdata`. Write it to the FIFO. No new BRAM reads are issued.                                      |
| `DONE`       | Transfer complete. Returns unconditionally to `IDLE`.                                                                                   |

## Timing — Normal Transfer (no backpressure)

```mermaid
sequenceDiagram
    participant ARM as arm
    participant FSM as BRAM_To_FIFO
    participant BRAM as BRAM
    participant FIFO as FIFO

    Note over FSM: IDLE
    ARM->>FSM: arm = 1
    Note over FSM: PREFETCH
    FSM->>BRAM: ena=1, addr=0
    Note over FSM: STREAM (cycle 2)
    BRAM-->>FSM: rdata = data[0]
    FSM->>FIFO: wena=1, wdat=data[0]
    FSM->>BRAM: ena=1, addr=1
    Note over FSM: STREAM (cycle 3)
    BRAM-->>FSM: rdata = data[1]
    FSM->>FIFO: wena=1, wdat=data[1]
    FSM->>BRAM: ena=1, addr=2
    Note over FSM: ... continues ...
    Note over FSM: STREAM (addr == N-1)
    BRAM-->>FSM: rdata = data[N-2]
    FSM->>FIFO: wena=1, wdat=data[N-2]
    FSM->>BRAM: ena=1, addr=N-1
    Note over FSM: LAST_WRITE
    BRAM-->>FSM: rdata = data[N-1]
    FSM->>FIFO: wena=1, wdat=data[N-1]
    Note over FSM: DONE → IDLE
```

**Throughput:** After the 1-cycle PREFETCH latency, data is transferred at 1 word/cycle (line rate).
Total transfer takes **N + 2 clock cycles** (1 PREFETCH + N STREAM/LAST_WRITE + 1 DONE).

## Timing — Backpressure (fifo\_full stall)

```mermaid
sequenceDiagram
    participant FSM as BRAM_To_FIFO
    participant BRAM as BRAM
    participant FIFO as FIFO

    Note over FSM: STREAM, addr_r=K
    FSM->>BRAM: ena=1, addr=K
    FSM->>FIFO: wena=1, wdat=data[K-1]
    Note over FIFO: fifo_full asserts!
    Note over FSM: STREAM, addr_r=K+1, fifo_full=1
    Note over FSM: STALL: ena=0, wena=0
    Note right of BRAM: bram_rdata holds data[K]
    Note over FSM: (fifo_full remains)
    Note over FSM: STALL continues...
    Note over FIFO: fifo_full deasserts
    Note over FSM: STREAM, addr_r=K+1, fifo_full=0
    FSM->>BRAM: ena=1, addr=K+1
    FSM->>FIFO: wena=1, wdat=data[K] (held)
    Note over FSM: STREAM resumes normally
```

**Key:** During a stall, `bram_ena` is deasserted so the BRAM holds `bram_rdata` with the previously-read word. When the FIFO drains and `fifo_full` deasserts, the held data is written and normal streaming resumes with zero data loss.

## Waveform (Cycle-Accurate)

The table below shows a cycle-accurate trace of the first few and last words transferred (N=4 example, no backpressure).

| Cycle | `state_r`  | `bram_ena` | `bram_addr` | `bram_rdata` | `fifo_wena` | `fifo_wdat` | `addr_r` (next) |
|-------|------------|------------|-------------|--------------|-------------|-------------|------------------|
| 0     | IDLE       | 0          | 0           | —            | 0           | 0           | 0                |
| 1     | PREFETCH   | 1          | 0           | —            | 0           | 0           | 1                |
| 2     | STREAM     | 1          | 1           | data\[0\]    | 1           | data\[0\]   | 2                |
| 3     | STREAM     | 1          | 2           | data\[1\]    | 1           | data\[1\]   | 3                |
| 4     | STREAM     | 1          | 3           | data\[2\]    | 1           | data\[2\]   | 4                |
| 5     | LAST_WRITE | 0          | 4           | data\[3\]    | 1           | data\[3\]   | 4                |
| 6     | DONE       | 0          | 0           | —            | 0           | 0           | 0                |

## Design Assumptions

1. **Synchronous BRAM with 1-cycle read latency** — `bram_rdata` is valid on the clock edge *after* `bram_ena` and `bram_addr` are asserted (standard Xilinx BRAM behavior).
2. **BRAM holds output** — When `bram_ena` is deasserted, the BRAM retains the previous `bram_rdata` value (Xilinx primitive default, `READ_FIRST` or `NO_CHANGE` mode).
3. **`arm` is level-sensitive** — Must be held high for the entire transfer. Deasserting `arm` in any state aborts and returns to `IDLE`.
4. **Single clock domain** — BRAM and FIFO write port are assumed to share the same clock as this module.

## Revision History

| Date       | Author            | Description                                                                                            |
|------------|-------------------|--------------------------------------------------------------------------------------------------------|
| 2026-02-25 | GitHub Copilot    | Fixed 6 bugs: wrong data source, pipeline latency, backpressure data loss, latch, undriven port, width |
