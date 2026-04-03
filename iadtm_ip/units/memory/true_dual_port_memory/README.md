# TrueDualPortMemory

True Dual-Port RAM with **two fully independent read/write ports** (Port A and Port B). Each port has its own clock, address, write-enable, write-data, read-enable, and read-data. Both ports can simultaneously read and/or write to any address.

**WRITE_FIRST mode:** When a port writes, that port's read output reflects the newly-written data on the same clock edge (write-data forwarding).

This coding style infers Xilinx BRAM (RAMB36E1/RAMB18E1) and Intel M20K/M10K block RAM primitives.

## Architecture

```mermaid
flowchart LR
    subgraph "Port A (aclk)"
        AWDAT["awdat[D-1:0]"] --> PA["Port A\nRead/Write"]
        AADR["aadr[A-1:0]"] --> PA
        AWENA["awena"] --> PA
        ARENA["arena"] --> PA
        ACLK["aclk"] -.-> PA
        PA --> ARDAT["ardat[D-1:0]"]
    end
    subgraph Storage
        PA <-->|"read/write"| MEM["mem[0:N-1]\n(D bits wide)"]
        MEM <-->|"read/write"| PB
    end
    subgraph "Port B (bclk)"
        BWDAT["bwdat[D-1:0]"] --> PB["Port B\nRead/Write"]
        BADR["badr[A-1:0]"] --> PB
        BWENA["bwena"] --> PB
        BRENA["brena"] --> PB
        BCLK["bclk"] -.-> PB
        PB --> BRDAT["brdat[D-1:0]"]
    end
```

```
     Port A                                                 Port B
  .-------------------.     .---------------------.     .-------------------.
  | aclk     ardat[D] |<----|                     |---->| brdat[D]    bclk  |
  | aadr[A]           |     |   mem[0:N-1]        |     |          badr[A]  |
  | awena             |---->|   (D bits wide)     |<----| bwena             |
  | awdat[D]          |     |                     |     |          bwdat[D] |
  | arena             |     '---------------------'     |          brena    |
  '-------------------'                                 '-------------------'
```

## Parameters

| Parameter | Type  | Default      | Description                                  |
|-----------|-------|--------------|----------------------------------------------|
| `D`       | `int` | 32           | Data bus width in bits                       |
| `N`       | `int` | 1024         | Number of words in the RAM                   |
| `A`       | `int` | `$clog2(N)`  | Address bus width in bits (derived from N)   |

## Port Map

### Port A (aclk domain)

| Port    | Dir | Width | Description                                              |
|---------|-----|-------|----------------------------------------------------------|
| `aclk`  | in  | 1     | Port A clock                                             |
| `aadr`  | in  | A     | Port A address                                           |
| `awena` | in  | 1     | Port A write enable                                      |
| `awdat` | in  | D     | Port A write data                                        |
| `arena` | in  | 1     | Port A read enable (gates output register update)        |
| `ardat` | out | D     | Port A read data (registered, WRITE_FIRST)               |

### Port B (bclk domain)

| Port    | Dir | Width | Description                                              |
|---------|-----|-------|----------------------------------------------------------|
| `bclk`  | in  | 1     | Port B clock                                             |
| `badr`  | in  | A     | Port B address                                           |
| `bwena` | in  | 1     | Port B write enable                                      |
| `bwdat` | in  | D     | Port B write data                                        |
| `brena` | in  | 1     | Port B read enable (gates output register update)        |
| `brdat` | out | D     | Port B read data (registered, WRITE_FIRST)               |

## WRITE\_FIRST Logic

```mermaid
flowchart TD
    subgraph "Port A — WRITE_FIRST Logic (posedge aclk)"
        A1{"awena?"}
        A1 -->|Yes| A2["mem[aadr] ← awdat"]
        A2 --> A3{"arena?"}
        A3 -->|Yes| A4["ardat ← awdat\n(forwarded)"]
        A3 -->|No| A5["ardat holds"]
        A1 -->|No| A6{"arena?"}
        A6 -->|Yes| A7["ardat ← mem[aadr]\n(normal read)"]
        A6 -->|No| A8["ardat holds"]
    end
```

Port B follows identical logic with its own signals.

### Priority Table (per port)

| `awena` | `arena` | `mem[aadr]` | `ardat`                       | Description                |
|---------|---------|-------------|-------------------------------|----------------------------|
| 0       | 0       | unchanged   | holds previous value          | Idle                       |
| 0       | 1       | unchanged   | `mem[aadr]` (normal read)     | Read only                  |
| 1       | 0       | `awdat`     | holds previous value          | Write only                 |
| 1       | 1       | `awdat`     | `awdat` (forwarded)           | Write + Read (WRITE_FIRST) |

## Timing

```mermaid
sequenceDiagram
    participant A as Port A
    participant MEM as mem[]
    participant B as Port B

    Note over A,B: Write from Port A, Read from Port B (different addresses)
    A->>MEM: awena=1, aadr=0x10, awdat=0xAAAA
    B->>MEM: brena=1, badr=0x20
    Note over MEM: posedge aclk: mem[0x10] ← 0xAAAA
    Note over MEM: posedge bclk: brdat ← mem[0x20]
    MEM-->>A: ardat = 0xAAAA (WRITE_FIRST)
    MEM-->>B: brdat = mem[0x20]

    Note over A,B: Both ports write different addresses
    A->>MEM: awena=1, aadr=0x10, awdat=0xBBBB
    B->>MEM: bwena=1, badr=0x20, bwdat=0xCCCC
    Note over MEM: Both writes succeed independently

    Note over A,B: Both ports Read only
    A->>MEM: arena=1, aadr=0x10
    B->>MEM: brena=1, badr=0x20
    MEM-->>A: ardat = 0xBBBB
    MEM-->>B: brdat = 0xCCCC
```

### Read/Write Latency

| Operation         | Latency                |
|-------------------|------------------------|
| Write             | 1 clock cycle (per-port clock) |
| Read              | 1 clock cycle (per-port clock) |
| WRITE_FIRST read  | 0 extra cycles (forwarded same edge as write) |

## Simultaneous Access Rules

| Port A        | Port B        | Result                                                                |
|---------------|---------------|-----------------------------------------------------------------------|
| Read addr X   | Read addr Y   | Both get their data                                                   |
| Read addr X   | Read addr X   | Both get the same data                                                |
| Write addr X  | Read addr Y   | Both succeed independently                                           |
| Write addr X  | Read addr X   | Port B may see old or new data (read port in different clock domain)  |
| Write addr X  | Write addr Y  | Both writes succeed independently                                    |
| Write addr X  | Write addr X  | **UNDEFINED** — one write may be lost (hardware collision)            |

> **Warning:** Simultaneous writes to the same address from both ports is a hardware collision. The resulting value in memory is undefined. The integrator must prevent this in system logic.

## Waveform (Cycle-Accurate, Single Clock)

Example with `aclk = bclk`, N=1024, D=32:

| Cycle | `awena` | `arena` | `aadr` | `awdat`  | `ardat` (after edge) | `bwena` | `brena` | `badr` | `bwdat`  | `brdat` (after edge) |
|-------|---------|---------|--------|----------|----------------------|---------|---------|--------|----------|----------------------|
| 0     | 1       | 1       | 0x00   | 0xDEAD   | 0xDEAD               | 0       | 0       | —      | —        | (held)               |
| 1     | 0       | 0       | —      | —        | (held)               | 0       | 1       | 0x00   | —        | 0xDEAD               |
| 2     | 0       | 1       | 0x01   | —        | 0x0000               | 1       | 1       | 0x01   | 0xBEEF   | 0xBEEF               |
| 3     | 0       | 1       | 0x01   | —        | 0xBEEF               | 0       | 0       | —      | —        | (held)               |

## Design Notes

1. **BRAM inference** — The coding style follows Xilinx UG901 and Intel Quartus recommended patterns for True Dual-Port Block RAM inference. Both ports use `posedge`-triggered registered reads.
2. **WRITE_FIRST mode** — When a port writes and reads simultaneously, the write data is forwarded to the read output. This matches the `WRITE_FIRST` attribute on Xilinx BRAM primitives.
3. **Dual-clock** — Ports A and B have independent clocks. No CDC logic is included. If `aclk ≠ bclk`, the user must handle clock-domain crossing for any cross-port data dependencies.
4. **No reset** — Memory contents are not cleared on reset (standard BRAM behavior). Read output registers also have no reset, matching BRAM primitive behavior.
5. **Read enable** — When `arena`/`brena` is deasserted, the respective read output holds its previous value. This maps to the `REGCE` pin on Xilinx BRAM.
6. **Simulation initialization** — Memory is zero-initialized in simulation only (guarded by `synthesis translate_off` / `synthesis translate_on`).

## vs. simple_dual_port_memory

| Feature                  | simple_dual_port_memory     | TrueDualPortMemory          |
|--------------------------|--------------------------|-----------------------------|
| Port A capabilities      | Write only               | Read + Write                |
| Port B capabilities      | Read only                | Read + Write                |
| Read-during-write (same port) | N/A                 | WRITE_FIRST (forwarded)     |
| BRAM resource usage      | 1 port used per BRAM     | 2 ports used per BRAM       |
| Typical use case         | FIFO, DMA buffers        | Shared memory, register files |

## Revision History

| Date       | Author         | Description                                                                                   |
|------------|----------------|-----------------------------------------------------------------------------------------------|
| 2025-07-24 | Kyle Gilsdorf  | Initial design (was simple dual-port mislabeled as true dual-port)                            |
| 2026-02-25 | GitHub Copilot | Complete rewrite as true dual-port with 2 symmetric R/W ports, WRITE_FIRST, fixed 8 bugs     |
