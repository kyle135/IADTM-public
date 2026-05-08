# simple_dual_port_memory

Single-clock simple dual-port RAM. One write-only port and one read-only port share the same clock (`i_clk`). Supports registered or combinational read output via the `SYNC_READ` parameter. The memory array is inferred as Block RAM (BRAM) on Xilinx / Intel FPGAs.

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

| Parameter   | Type  | Default | Description |
|-------------|-------|---------|-------------|
| `D`         | `int` | 32      | Data bus width in bits |
| `N`         | `int` | 1024    | Number of words in the RAM |
| `SYNC_READ` | `bit` | `1`     | `1` = registered read (1-cycle latency); `0` = combinational read |

## Port Map

### Global Signals

| Port    | Dir | Width | Description |
|---------|-----|-------|-------------|
| `i_clk` | in  | 1     | Clock       |

### Write Interface

| Port     | Dir | Width             | Description    |
|----------|-----|-------------------|----------------|
| `i_wadr` | in  | `[$clog2(N)-1:0]` | Write address  |
| `i_wena` | in  | 1                 | Write enable   |
| `i_wdat` | in  | `[D-1:0]`         | Write data bus |

### Read Interface

| Port     | Dir | Width             | Description                                                        |
|----------|-----|-------------------|--------------------------------------------------------------------|
| `i_radr` | in  | `[$clog2(N)-1:0]` | Read address                                                       |
| `i_rena` | in  | 1                 | Read enable (gates output register update when `SYNC_READ=1`)      |
| `o_rdat` | out | `[D-1:0]`         | Read data (`SYNC_READ=1`: registered 1-cycle; `SYNC_READ=0`: comb) |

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

> **Note:** Both write and read ports share `i_clk`. Write data is visible on `o_rdat` one `i_clk` cycle after the write edge commits it to `mem[]`. When `i_wena=1` and `i_rena=1` target the same address on the same clock edge, the read captures the **old** value (read-before-write behavior).

## Design Notes

1. **BRAM inference** — The coding style (`posedge` write, `posedge` read with registered output) follows Xilinx UG901 and Intel recommended patterns for Block RAM inference.
2. **Single clock** — Both write and read ports share `i_clk`. There are no CDC concerns within this module.
3. **No reset** — Memory contents are not cleared on reset (standard BRAM behavior). The `rdat` output register also has no reset, matching BRAM primitive behavior.
4. **Read enable** — When `rena` is deasserted, the `rdat` output holds its previous value. This avoids unnecessary toggling and is required for some BRAM primitive configurations.
5. **Initialization** — Memory is zero-initialized in simulation only (inside `synthesis translate_off` / `synthesis translate_on` guards). On FPGA, BRAM initial contents depend on the synthesis tool configuration.

## Verification

| File | Status | Description |
|------|--------|-------------|
| `hvl/simple_dual_port_memory_tb.sv` | **Complete** | Directed self-checking testbench; two DUT instances (`SYNC_READ=1` and `SYNC_READ=0`) |

### Test Cases

| Test | DUT | Description |
|------|-----|-------------|
| **T1** | `SYNC_READ=1` | Write 8 entries; read each back; verify value |
| **T2** | `SYNC_READ=1` | Overwrite 3 entries; verify new values |
| **T3** | `SYNC_READ=1` | Assert `i_rena=0`; verify `o_rdat` holds previous value |
| **T4** | `SYNC_READ=1` | Single write at `0x100`, single read back |
| **T5** | `SYNC_READ=0` | Write then read combinationally — `o_rdat` valid without a clock edge |
| **T6** | `SYNC_READ=0` | Switch `i_radr` between two written addresses; verify output changes immediately |

## Revision History

| Date       | Author         | Description                                                                                     |
|------------|----------------|-------------------------------------------------------------------------------------------------|
| 2025-07-24 | Kyle Gilsdorf  | Initial design                                                                                 |
| 2026-02-25 | GitHub Copilot | Fixed 8 bugs: wrong $clog2 arg, port mismatch, negedge read, unused rena, blocking assign, dead reset port, pragma typo, misleading WRITE_FIRST description |
| 2026-05-08 | GitHub Copilot | README corrected to match actual HDL: single-clock design (`i_clk`); fixed all port names (`i_wadr`, `i_wena`, `i_wdat`, `i_radr`, `i_rena`, `o_rdat`); added `SYNC_READ` parameter; removed incorrect dual-clock/CDC description; corrected timing note |
| 2026-05-08 | GitHub Copilot | Testbench extended: added `u_dut_comb` (`SYNC_READ=0`) instance; added T5 (combinational read after write) and T6 (immediate address-switch response) |
