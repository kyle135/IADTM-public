# true_dual_port_memory

Dual-clock memory with an independent write port (`i_wclk` domain) and a read-only port (`i_rclk` domain). Supports registered or combinational read output via the `SYNC_READ` parameter.

This coding style infers Xilinx BRAM (RAMB36E1/RAMB18E1) and Intel M20K/M10K block RAM primitives using both port clocks.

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

| Parameter   | Type  | Default | Description |
|-------------|-------|---------|-------------|
| `D`         | `int` | 32      | Data bus width in bits |
| `N`         | `int` | 1024    | Number of words in the RAM |
| `SYNC_READ` | `bit` | `1`     | `1` = registered read (1-cycle latency); `0` = combinational read |

## Port Map

### Write Interface (`i_wclk` domain)

| Port     | Dir | Width             | Description    |
|----------|-----|-------------------|----------------|
| `i_wclk` | in  | 1                 | Write clock    |
| `i_wadr` | in  | `[$clog2(N)-1:0]` | Write address  |
| `i_wena` | in  | 1                 | Write enable   |
| `i_wdat` | in  | `[D-1:0]`         | Write data bus |

### Read Interface (`i_rclk` domain)

| Port     | Dir | Width             | Description                                                        |
|----------|-----|-------------------|--------------------------------------------------------------------|
| `i_rclk` | in  | 1                 | Read clock                                                         |
| `i_radr` | in  | `[$clog2(N)-1:0]` | Read address                                                       |
| `i_rena` | in  | 1                 | Read enable (gates output register update when `SYNC_READ=1`)      |
| `o_rdat` | out | `[D-1:0]`         | Read data (`SYNC_READ=1`: registered 1-cycle; `SYNC_READ=0`: comb) |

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

1. **BRAM inference** — The coding style follows Xilinx UG901 and Intel Quartus recommended patterns for dual-clock Block RAM inference. The write port uses a `posedge i_wclk` always block; the read port uses `posedge i_rclk` when `SYNC_READ=1` or a combinational `always_comb` when `SYNC_READ=0`.
2. **Dual-clock** — `i_wclk` and `i_rclk` are independent. No CDC logic is included. If `i_wclk ≠ i_rclk`, the user must ensure a write completes before the read clock samples the same address.
3. **No reset** — Memory contents are not cleared on reset (standard BRAM behavior). The `o_rdat` output register has no reset when `SYNC_READ=1`, matching BRAM primitive behavior.
4. **Read enable** — When `i_rena` is deasserted (and `SYNC_READ=1`), `o_rdat` holds its previous value. This maps to the `REGCE` pin on Xilinx BRAM.
5. **Simulation initialization** — Memory is zero-initialized in simulation only (guarded by `synthesis translate_off` / `synthesis translate_on`).

## Verification

| File | Status | Description |
|------|--------|-------------|
| `hvl/true_dual_port_memory_tb.sv` | **Complete** | Directed self-checking testbench; two DUT instances (`SYNC_READ=1` and `SYNC_READ=0`) |

### Test Cases

| Test | DUT | Description |
|------|-----|-------------|
| **T1** | `SYNC_READ=1` | Write 8 entries on `i_wclk`; read back on `i_rclk`; verify each value |
| **T2** | `SYNC_READ=1` | Overwrite 3 entries; verify new values replace old |
| **T3** | `SYNC_READ=1` | Assert `i_rena=0`; verify `o_rdat` holds previous value |
| **T4** | `SYNC_READ=1` | Single write at `0x200`, single read back |
| **T5** | `SYNC_READ=0` | Write then read combinationally — `o_rdat` valid without a read-clock edge |
| **T6** | `SYNC_READ=0` | Switch `i_radr` between two written addresses; verify output changes immediately |

## vs. simple_dual_port_memory

| Feature                  | `simple_dual_port_memory`      | `true_dual_port_memory`            |
|--------------------------|--------------------------------|------------------------------------|
| Clock domains            | Single clock (`i_clk`)         | Independent `i_wclk` / `i_rclk`   |
| Write port               | `i_wadr`, `i_wena`, `i_wdat`   | `i_wadr`, `i_wena`, `i_wdat`       |
| Read port                | `i_radr`, `i_rena`, `o_rdat`   | `i_radr`, `i_rena`, `o_rdat`       |
| `SYNC_READ` parameter    | ✓                              | ✓                                  |
| BRAM resource usage      | Simple dual-port mode          | True dual-port mode                |
| Typical use case         | Single-clock FIFOs, buffers    | Async FIFOs, multi-clock buffers   |

## Revision History

| Date       | Author         | Description                                                                                   |
|------------|----------------|-----------------------------------------------------------------------------------------------|
| 2025-07-24 | Kyle Gilsdorf  | Initial design (was simple dual-port mislabeled as true dual-port)                            |
| 2026-02-25 | GitHub Copilot | Complete rewrite as true dual-port with 2 symmetric R/W ports, WRITE_FIRST, fixed 8 bugs     |
| 2026-05-08 | GitHub Copilot | README corrected to match actual HDL: write-only write port + read-only read port; fixed all port names (`i_wclk`, `i_wadr`, `i_wena`, `i_wdat`, `i_rclk`, `i_radr`, `i_rena`, `o_rdat`); added `SYNC_READ` parameter; removed inapplicable WRITE_FIRST/symmetric-port descriptions; updated comparison table |
| 2026-05-08 | GitHub Copilot | Testbench extended: added `u_dut_comb` (`SYNC_READ=0`) instance; added T5 (combinational read after write) and T6 (immediate address-switch response); fixed stale Design Notes |
