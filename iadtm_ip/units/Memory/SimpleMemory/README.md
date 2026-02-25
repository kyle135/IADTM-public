# SimpleMemory

Parameterizable single-port memory (register-file style) with **combinational (asynchronous) read** and **synchronous write**.

- Read: `addr` → `rdat` with zero clock latency (combinational path)
- Write: `mem[addr]` ← `wdat` on `posedge clk` when `wena` is asserted
- Reset: Active-low async reset optionally loads a hex file (`MEMINIT_FILE`) or clears to zero (simulation only)

This coding style infers **Distributed RAM (LUT-RAM)** on Xilinx FPGAs and register-based memory on Intel FPGAs. It does **not** infer Block RAM because the read path is not registered.

## Architecture

```mermaid
flowchart LR
    subgraph Inputs
        WDAT["wdat[D-1:0]"]
        ADDR["addr[A-1:0]"]
        WENA["wena"]
        CLK["clk"]
        RSTN["rstn"]
    end
    subgraph SimpleMemory
        ADDR --> MEM["mem[0:N-1]\n(D bits wide)"]
        WDAT --> WR["Write Logic\n(posedge clk)"]
        WENA --> WR
        CLK -.-> WR
        RSTN -.-> WR
        WR -->|"mem[addr] ← wdat"| MEM
        MEM -->|"combinational"| RD["rdat = mem[addr]"]
    end
    subgraph Output
        RD --> RDAT["rdat[D-1:0]"]
    end
```

```
     wdat[D-1:0] ──┐          ┌──────────────┐
                   ├─────────>│              │
     addr[A-1:0] ──┼─────────>│  mem[0:N-1]  ├──────> rdat[D-1:0]
                   │    ┌────>│  (D bits)    │  (combinational)
     wena ─────────┘    │     └──────────────┘
                        │           ^
     clk ───────────────┘           │
     rstn ──────────────────────────┘ (async clear / init)
```

## Parameters

| Parameter      | Type     | Default      | Description                                              |
|----------------|----------|--------------|----------------------------------------------------------|
| `D`            | `int`    | 32           | Data bus width in bits                                   |
| `N`            | `int`    | 1024         | Number of memory locations                               |
| `A`            | `int`    | `$clog2(N)`  | Address bus width in bits (auto-derived)                  |
| `MEMINIT_FILE` | `string` | `""`         | Optional hex file for `$readmemh` during reset (sim only) |

## Port Map

### Global Signals

| Port   | Dir | Width | Description                          |
|--------|-----|-------|--------------------------------------|
| `clk`  | in  | 1     | Core clock                           |
| `rstn` | in  | 1     | Active-low asynchronous reset        |

### RAM Interface

| Port   | Dir | Width | Description                                            |
|--------|-----|-------|--------------------------------------------------------|
| `addr` | in  | A     | Address (shared for read and write)                    |
| `wena` | in  | 1     | Write enable                                           |
| `wdat` | in  | D     | Write data bus                                         |
| `rena` | in  | 1     | Read enable (**reserved** — not used; read always active) |
| `rdat` | out | D     | Read data bus (combinational — zero-latency)           |

## Timing

```mermaid
sequenceDiagram
    participant U as User
    participant SM as SimpleMemory
    participant M as mem[]

    Note over U,M: Write Operation
    U->>SM: wena=1, addr=A, wdat=X
    SM->>M: posedge clk: mem[A] ← X
    Note over SM: rdat immediately reflects mem[addr]

    Note over U,M: Read (same cycle, no latency)
    U->>SM: addr=A (wena=0)
    SM-->>U: rdat = X (combinational, 0-cycle latency)

    Note over U,M: Write-then-Read (same address, same cycle)
    U->>SM: wena=1, addr=B, wdat=Y
    Note over SM: rdat = mem[B] (OLD value until posedge clk)
    SM->>M: posedge clk: mem[B] ← Y
    Note over SM: After posedge: rdat = Y (READ_AFTER_WRITE)
```

### Waveform (Cycle-Accurate)

| Cycle | `wena` | `addr` | `wdat`   | `rdat` (before edge) | `rdat` (after edge) | Action                      |
|-------|--------|--------|----------|-----------------------|----------------------|-----------------------------|
| 0     | 0      | 0x00   | —        | 0x00000000            | 0x00000000           | Read addr 0 (empty)         |
| 1     | 1      | 0x00   | 0xDEAD   | 0x00000000            | 0xDEAD               | Write 0xDEAD to addr 0      |
| 2     | 0      | 0x00   | —        | 0xDEAD                | 0xDEAD               | Read addr 0 → 0xDEAD        |
| 3     | 1      | 0x01   | 0xBEEF   | 0x00000000            | 0xBEEF               | Write 0xBEEF to addr 1      |
| 4     | 0      | 0x01   | —        | 0xBEEF                | 0xBEEF               | Read addr 1 → 0xBEEF        |

> **Read-during-write on the same address:** Before `posedge clk`, `rdat` shows the OLD value. After `posedge clk` commits the write, `rdat` combinationally updates to the NEW value. This is effectively WRITE_FIRST behavior within the same cycle.

### Read Latency

**Zero cycles.** The read path is purely combinational (`always_comb rdat = mem[addr]`). Changing `addr` immediately updates `rdat` after combinational propagation delay.

### Write Latency

**One cycle.** Data written on `posedge clk` is visible to the read path immediately after the clock edge.

## Design Notes

1. **LUT-RAM inference** — The combinational read prevents Block RAM inference. This is intentional for small, fast memories or register files. For larger memories, use `SimpleDualPortMemory` which has a registered read port.
2. **`rena` is unused** — Present for interface consistency with other memory modules. The read is always active. Integrators should tie `rena` to `1'b1` or leave unconnected.
3. **`MEMINIT_FILE`** — Only effective in simulation (guarded by `synthesis translate_off`). On FPGA, initial memory contents depend on the synthesis tool's BRAM/LUT-RAM initialization support.
4. **Reset is simulation-only** — The async reset initializes memory for simulation. In synthesis, the reset path is excluded by the translate guards, so the synthesized memory powers up with undefined contents (or tool-specific defaults).
5. **Single clock domain** — Both read and write share `clk`. No CDC concerns.

## Revision History

| Date       | Author         | Description                                                                          |
|------------|----------------|--------------------------------------------------------------------------------------|
| 2025-07-24 | Kyle Gilsdorf  | Initial design                                                                       |
| 2026-02-25 | GitHub Copilot | Fixed synthesis pragma syntax, changed blocking to non-blocking in reset, updated docs |
