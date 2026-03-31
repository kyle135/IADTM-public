# simple_dual_port_memory

Simple Dual-Port RAM with independent read and write clock domains. One port is write-only (`wclk` domain) and the other is read-only (`rclk` domain). The memory array is inferred as Block RAM (BRAM) on Xilinx / Intel FPGAs.

This is **not** a True Dual-Port RAM — there is no read-during-write hazard to manage because each port serves a single function.

## Architecture

```mermaid
flowchart LR
    subgraph "Write Port (wclk)"
        WD["wdat[D-1:0]"] --> WP["Write\nLogic"]
        WA["wadr[A-1:0]"] --> WP
        WE["wena"] --> WP
        WCLK["wclk"] -.-> WP
    end
    subgraph Storage
        WP -->|"mem[wadr] ← wdat"| MEM["mem[0:N-1]\n(D bits wide)"]
    end
    subgraph "Read Port (rclk)"
        MEM -->|"rdat ← mem[radr]"| RP["Read\nRegister"]
        RA["radr[A-1:0]"] --> RP
        RE["rena"] --> RP
        RCLK["rclk"] -.-> RP
        RP --> RD["rdat[D-1:0]"]
    end
```

```
     wdat[D-1:0]                                     rdat[D-1:0]
          |                                               ^
          v                                               |
    .-----------.       .---------------------.     .-----------.
    | WRITE     |------>|  mem[0:N-1] (D-bit) |---->| READ      |
    | PORT      |       '---------------------'     | PORT      |
    '-----------'                                   '-----------'
       ^    ^                                          ^    ^
       |    |                                          |    |
     wclk  wena                                      rclk  rena
```

## Parameters

| Parameter | Type  | Default      | Description                                  |
|-----------|-------|--------------|----------------------------------------------|
| `D`       | `int` | 32           | Data bus width in bits                       |
| `N`       | `int` | 1024         | Number of words in the RAM                   |
| `A`       | `int` | `$clog2(N)`  | Address bus width in bits (derived from N)   |

## Port Map

### Write Interface (wclk domain)

| Port   | Dir | Width | Description        |
|--------|-----|-------|--------------------|
| `wclk` | in  | 1     | Write clock        |
| `wadr` | in  | A     | Write address      |
| `wena` | in  | 1     | Write enable       |
| `wdat` | in  | D     | Write data bus     |

### Read Interface (rclk domain)

| Port   | Dir | Width | Description                       |
|--------|-----|-------|-----------------------------------|
| `rclk` | in  | 1     | Read clock                        |
| `radr` | in  | A     | Read address                      |
| `rena` | in  | 1     | Read enable (gates output update) |
| `rdat` | out | D     | Read data bus (registered)        |

## Timing

```mermaid
sequenceDiagram
    participant W as Writer
    participant MEM as mem[]
    participant R as Reader

    Note over W,R: Write Operation (wclk domain)
    W->>MEM: wena=1, wadr=A, wdat=X
    Note over MEM: posedge wclk: mem[A] ← X

    Note over W,R: Read Operation (rclk domain)
    R->>MEM: rena=1, radr=A
    Note over MEM: posedge rclk: read_cw ← mem[A]
    MEM-->>R: rdat = X (1 rclk cycle latency)

    Note over W,R: Read with rena=0 (output holds)
    R->>MEM: rena=0, radr=B
    Note over MEM: posedge rclk: rdat unchanged
    MEM-->>R: rdat = X (previous value held)
```

### Write Timing

| wclk Edge | `wena` | `wadr` | `wdat` | Action                  |
|-----------|--------|--------|--------|-------------------------|
| posedge   | 1      | addr   | data   | `mem[addr]` ← data     |
| posedge   | 0      | —      | —      | No write                |

**Write latency:** 1 clock cycle (wclk).

### Read Timing

| rclk Edge | `rena` | `radr` | `rdat` (after edge) | Action                           |
|-----------|--------|--------|---------------------|----------------------------------|
| posedge   | 1      | addr   | `mem[addr]`         | Output register updates           |
| posedge   | 0      | —      | (held)              | Output register retains old value |

**Read latency:** 1 clock cycle (rclk).

## Waveform (Cycle-Accurate)

| wclk Cycle | `wena` | `wadr` | `wdat` | rclk Cycle | `rena` | `radr` | `rdat` |
|------------|--------|--------|--------|------------|--------|--------|--------|
| 0          | 1      | 0x00   | 0xDEAD | —          | 0      | —      | 0x0000 |
| 1          | 1      | 0x01   | 0xBEEF | 0          | 1      | 0x00   | 0x0000 |
| 2          | 0      | —      | —      | 1          | 1      | 0x00   | 0xDEAD |
| 3          | 0      | —      | —      | 2          | 1      | 0x01   | 0xBEEF |
| 4          | 0      | —      | —      | 3          | 0      | 0x01   | 0xBEEF |

> **Note:** Write data is visible to the read port after the write clock edge commits it to `mem[]` AND the read clock edge samples it. When `wclk` and `rclk` are asynchronous, proper CDC handling is the user's responsibility.

## Design Notes

1. **BRAM inference** — The coding style (`posedge` write, `posedge` read with registered output) follows Xilinx UG901 and Intel recommended patterns for Block RAM inference.
2. **Dual-clock** — Read and write ports have independent clocks. No CDC logic is included. If `wclk ≠ rclk`, the user must ensure the write completes before the read samples the same address.
3. **No reset** — Memory contents are not cleared on reset (standard BRAM behavior). The `rdat` output register also has no reset, matching BRAM primitive behavior.
4. **Read enable** — When `rena` is deasserted, the `rdat` output holds its previous value. This avoids unnecessary toggling and is required for some BRAM primitive configurations.
5. **Initialization** — Memory is zero-initialized in simulation only (inside `synthesis translate_off` / `synthesis translate_on` guards). On FPGA, BRAM initial contents depend on the synthesis tool configuration.

## Revision History

| Date       | Author         | Description                                                                                     |
|------------|----------------|-------------------------------------------------------------------------------------------------|
| 2025-07-24 | Kyle Gilsdorf  | Initial design                                                                                 |
| 2026-02-25 | GitHub Copilot | Fixed 8 bugs: wrong $clog2 arg, port mismatch, negedge read, unused rena, blocking assign, dead reset port, pragma typo, misleading WRITE_FIRST description |
