# bram_to_fifo

**Unit path:** `iadtm_ip/units/memory/bram_to_fifo`

Reads all **N** entries from a synchronous BRAM (1-cycle read latency)
and writes them sequentially into a FIFO. The transfer is initiated by
holding `arm` high and runs autonomously until all N words have been
written. The BRAM and FIFO are *external* to this module — `bram_to_fifo`
is the FSM glue that drives `bram_ena` / `bram_addr` on one side and
`fifo_wena` / `fifo_wdat` on the other, with `fifo_full` backpressure
absorbed by stalling the BRAM read pipeline without dropping data.

---

## Table of Contents

1. [Overview](#1-overview)
2. [HDL Files](#2-hdl-files)
3. [Parameters](#3-parameters)
4. [Port Map](#4-port-map)
   - 4.1 [Clocks and Resets](#41-clocks-and-resets)
   - 4.2 [Control](#42-control)
   - 4.3 [BRAM Interface](#43-bram-interface)
   - 4.4 [FIFO Write Interface](#44-fifo-write-interface)
6. [Protocol Behavior](#6-protocol-behavior)
   - 6.1 [State Machine](#61-state-machine)
   - 6.2 [Normal Transfer (no backpressure)](#62-normal-transfer-no-backpressure)
   - 6.3 [Backpressure (fifo_full stall)](#63-backpressure-fifo_full-stall)
   - 6.4 [Reset](#64-reset)
7. [Verification](#7-verification)
   - 7.1 [Files](#71-files)
   - 7.2 [Test Cases](#72-test-cases)
   - 7.3 [How to Run](#73-how-to-run)
9. [Synthesis Results (Yosys)](#9-synthesis-results-yosys)
   - 9.1 [Flow](#91-flow)
   - 9.2 [Generic Mapping](#92-generic-mapping)
   - 9.3 [ORFS-Mapped Synthesis (sky130hd)](#93-orfs-mapped-synthesis-sky130hd)
10. [Known Issues / TODO](#10-known-issues--todo)
11. [Revision History](#11-revision-history)

§5 (Register Map) and §8 (PeakRDL) are intentionally omitted — this unit
has no memory-mapped registers and no `rdl/*.rdl` source.

---

## 1. Overview

`bram_to_fifo` bridges a Xilinx-style synchronous BRAM (`bram_ena` /
`bram_addr` → 1-cycle later → `bram_rdata`) into a credit-based FIFO
write port (`fifo_wena` / `fifo_wdat` gated by `fifo_full`). The FSM
issues a PREFETCH read to fill the 1-cycle BRAM read pipeline, then
streams at line rate — issuing the next address while consuming the
previous data — until all `N` words have been written. When the FIFO
backpressures (`fifo_full`), `bram_ena` deasserts so the BRAM holds its
last `bram_rdata` value; when `fifo_full` clears, the held word is
written and streaming resumes with zero loss. Total transfer takes
**N + 2** cycles (1 PREFETCH + N STREAM/LAST_WRITE + 1 DONE).

```
                XILINX BRAM                      bram_to_fifo                  FIFO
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

---

## 2. HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/bram_to_fifo.sv` | `bram_to_fifo` | **Complete** — 5-state FSM (IDLE → PREFETCH → STREAM → LAST_WRITE → DONE) with backpressure-safe stall |

---

## 3. Parameters

| Parameter | Type  | Default | Description                        |
|-----------|-------|---------|------------------------------------|
| `D`       | `int` | 32      | Data bus width in bits             |
| `A`       | `int` | 32      | Address bus width in bits          |
| `B`       | `int` | 4       | Byte-enable bus width in bits      |
| `N`       | `int` | 4096    | Number of BRAM entries to transfer |

---

## 4. Port Map

All ports follow the IADTM coding-standard direction prefix convention.
See [`iadtm_ip/doc/CODING_STANDARDS.md`](../../../doc/CODING_STANDARDS.md).

### 4.1 Clocks and Resets

| Port   | Dir | Width | Description                              |
|--------|-----|-------|------------------------------------------|
| `clk`  | in  | 1     | Core clock — shared with BRAM and FIFO   |
| `rstn` | in  | 1     | Active-low asynchronous reset            |

### 4.2 Control

| Port  | Dir | Width | Description |
|-------|-----|-------|-------------|
| `arm` | in  | 1     | Start / continue transfer (level-sensitive). Must be held high for the duration of the transfer; deasserting aborts the operation and returns the FSM to `IDLE`. |

### 4.3 BRAM Interface

| Port         | Dir | Width | Description                                                  |
|--------------|-----|-------|--------------------------------------------------------------|
| `bram_addr`  | out | A     | BRAM address                                                 |
| `bram_rdata` | in  | D     | BRAM read data (valid 1 cycle after `bram_ena` is asserted)  |
| `bram_wdata` | out | D     | BRAM write data (permanently tied to zero — unused)          |
| `bram_ena`   | out | 1     | BRAM chip-enable                                             |
| `bram_wena`  | out | B     | BRAM byte write-enable (permanently zero — read-only)        |

### 4.4 FIFO Write Interface

| Port        | Dir | Width | Description                    |
|-------------|-----|-------|--------------------------------|
| `fifo_wena` | out | 1     | FIFO write enable              |
| `fifo_wdat` | out | D     | FIFO write data                |
| `fifo_full` | in  | 1     | FIFO full flag (backpressure)  |

---

## 6. Protocol Behavior

### 6.1 State Machine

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

| State        | Purpose                                                                                                                                 |
|--------------|-----------------------------------------------------------------------------------------------------------------------------------------|
| `IDLE`       | All outputs deasserted. Waits for `arm` to go high.                                                                                     |
| `PREFETCH`   | Issues the first BRAM read (`bram_ena=1`, `bram_addr=0`). No FIFO write — `bram_rdata` is stale. Fills the read pipeline.               |
| `STREAM`     | Steady-state. `bram_rdata` now holds valid data from the previous cycle's read — write it to FIFO and issue the next read simultaneously.|
| `LAST_WRITE` | The final BRAM read result is on `bram_rdata`. Write it to the FIFO. No new BRAM reads are issued.                                      |
| `DONE`       | Transfer complete. Returns unconditionally to `IDLE`.                                                                                   |

### 6.2 Normal Transfer (no backpressure)

```mermaid
sequenceDiagram
    participant ARM as arm
    participant FSM as bram_to_fifo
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

**Throughput:** After the 1-cycle PREFETCH latency, data is transferred
at 1 word/cycle (line rate). Total transfer takes **N + 2** clock cycles
(1 PREFETCH + N STREAM/LAST_WRITE + 1 DONE).

Cycle-accurate trace, N=4, no backpressure:

| Cycle | `state_r`  | `bram_ena` | `bram_addr` | `bram_rdata` | `fifo_wena` | `fifo_wdat` | `addr_r` (next) |
|-------|------------|------------|-------------|--------------|-------------|-------------|------------------|
| 0     | IDLE       | 0          | 0           | —            | 0           | 0           | 0                |
| 1     | PREFETCH   | 1          | 0           | —            | 0           | 0           | 1                |
| 2     | STREAM     | 1          | 1           | data\[0\]    | 1           | data\[0\]   | 2                |
| 3     | STREAM     | 1          | 2           | data\[1\]    | 1           | data\[1\]   | 3                |
| 4     | STREAM     | 1          | 3           | data\[2\]    | 1           | data\[2\]   | 4                |
| 5     | LAST_WRITE | 0          | 4           | data\[3\]    | 1           | data\[3\]   | 4                |
| 6     | DONE       | 0          | 0           | —            | 0           | 0           | 0                |

### 6.3 Backpressure (`fifo_full` stall)

```mermaid
sequenceDiagram
    participant FSM as bram_to_fifo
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

During a stall, `bram_ena` is deasserted so the BRAM holds `bram_rdata`
with the previously-read word. When the FIFO drains and `fifo_full`
deasserts, the held data is written and normal streaming resumes with
zero data loss.

**Design assumptions:**

1. **Synchronous BRAM with 1-cycle read latency** — `bram_rdata` is valid
   on the clock edge *after* `bram_ena` and `bram_addr` are asserted
   (standard Xilinx BRAM behaviour).
2. **BRAM holds output** — when `bram_ena` is deasserted, the BRAM
   retains the previous `bram_rdata` value (Xilinx primitive default,
   `READ_FIRST` or `NO_CHANGE` mode).
3. **`arm` is level-sensitive** — must be held high for the entire
   transfer.
4. **Single clock domain** — BRAM and FIFO write port share `clk`.

### 6.4 Reset

`rstn` is an active-low asynchronous reset. On `rstn = 0` the FSM
returns to `IDLE`, all outputs are deasserted (`bram_ena = 0`,
`bram_wena = 0`, `fifo_wena = 0`), and the address counter is cleared.
Once `rstn` deasserts and `arm` goes high, the next transfer starts
from BRAM address `0`.

---

## 7. Verification

### 7.1 Files

| File | Status | Description |
|------|--------|-------------|
| `hvl/bram_to_fifo_tb.sv` | **Complete** | Directed testbench with model BRAM + model FIFO; covers golden-path and backpressure |

### 7.2 Test Cases

| Test  | Scenario                                                                                          |
|-------|---------------------------------------------------------------------------------------------------|
| T1    | Golden path: `N = 4` BRAM, no backpressure — verify the cycle-accurate trace from §6.2 word-for-word |
| T2    | `arm` deasserted mid-stream — FSM aborts to `IDLE` cleanly                                         |
| T3    | `fifo_full` asserts in STREAM — held word is written when backpressure clears, no data lost        |
| T4    | `fifo_full` asserts in LAST_WRITE — final word still delivered after stall                         |
| T5    | Back-to-back transfers: `arm` re-asserted right after `DONE` — second transfer starts cleanly      |

### 7.3 How to Run

```bash
cd iadtm_ip/units/memory/bram_to_fifo
make iverilog_all      # icarus + vvp
make xilinx_all        # xvlog + xelab + xsim
make questa_all        # vlib + vlog + vsim
```

---

## 9. Synthesis Results (Yosys)

`bram_to_fifo` is an FSM bridge, not a memory unit — both the BRAM and
the FIFO are external. So the synth result is pure register-and-glue
logic with **zero** inferred memories. Both flows ran with
`ORFS_PRESERVE_MEMORIES := 1` for consistency with the other
`units/memory` Makefiles; that flag is a no-op here since there is no
internal storage to preserve.

### 9.1 Flow

`hdl/bram_to_fifo.sv` is converted to plain Verilog with
[`sv2v`](https://github.com/zachjs/sv2v), then driven through Yosys with
the script in [`syn/synth.ys`](syn/synth.ys). Reproduce locally:

```bash
make yosys-synth      # generic: sv2v + yosys, log → syn/synth.log
make yosys-clean      # remove generated artifacts
source /NAS/tools/openroad/env.sh && make orfs_synth
                      # ORFS: yosys + abc -liberty (sky130hd),
                      # log → bram_to_fifo_orfs_synth.log
```

Whole-tree ORFS sweep: `make -C iadtm_ip orfs-survey` → `orfs_survey.csv`.

Tool versions used for the numbers below: `sv2v v0.0.13`, `yosys 0.9`
(generic); ORFS-bundled yosys 0.64 + sky130hd `tt_025C_1v80` corner.
Default parameters: `D=32`, `A=32`, `B=4`, `N=4096`.

### 9.2 Generic Mapping

Technology-independent cell counts from the modified `synth` pass:

| Metric                          | Value |
|---------------------------------|-------|
| Total cells                     | 273   |
| Flip-flops (`$_DFFE_PN0P_`)     | 35    |
| Multiplexers (`$_MUX_`)         | 68    |
| Combinational gates (`$_AND_`, `$_OR_`, `$_XOR_`, `$_NOT_`) | 170 |
| Latches                         | **0** |
| Inferred memories (`$mem_v2`)   | **0** |
| `check` problems reported       | **0** |

The 35 flops live in the small read-pipeline FSM: `r_state` (3 bits),
`r_bram_addr` (`A` bits = 32, but yosys reduces unused upper bits given
the `N=4096` static bound), `r_pipeline_valid`, and the 32-bit `r_data`
staging register. Yosys's generic pass keeps the address-decode and
state-transition selects as discrete `$_MUX_` cells; the combinational
glue is mostly `$_AND_` / `$_OR_` / `$_XOR_` / `$_NOT_`.

### 9.3 ORFS-Mapped Synthesis (sky130hd)

Same RTL driven through ORFS-bundled Yosys with sky130hd liberty mapping
(post-`abc -liberty`). Numbers come from the final
`=== bram_to_fifo ===` stat block of
[`bram_to_fifo_orfs_synth.log`](bram_to_fifo_orfs_synth.log).

| Metric                                                  | Value |
|---------------------------------------------------------|-------|
| Platform                                                | `sky130hd` |
| Liberty corner                                          | `tt_025C_1v80` |
| Total cells                                             | 212 |
| Chip area (µm²)                                         | 1,879.30 |
| Sequential area (µm² / %)                               | 875.84 (46.60%) |
| `sky130_fd_sc_hd__dfrtp_1` (posedge, async reset-low)   | 35 |
| **Total FFs**                                           | **35** |

Both flows agree on the **35**-FF count exactly — the FSM, address
counter, pipeline-valid bit, and the data staging register. ORFS
collapses the `$_MUX_` cells in §9.2 into denser combinational chains
(`mux2_1` + `o21ai` + `nand`), which is why the total cell count drops
from 273 → 212 while the FF count stays put. Refresh both tables with
`make yosys-synth orfs_synth` after any HDL change.

---

## 10. Known Issues / TODO

No known functional issues. Optional enhancements parked for later:

- [ ] **Configurable start address.** Today the FSM always reads from
      BRAM address `0` to `N-1`. A `START_ADDR` parameter (or an input
      port for runtime control) would let the integrator stream
      arbitrary windows of a larger BRAM.
- [ ] **Streaming length register.** Replace the compile-time `N`
      parameter with a runtime input so a single instance can serve
      transfers of varying length.
- [ ] **Byte-enable passthrough.** `bram_wena` is held at zero today
      (the bridge is read-only). If a future use case wants to write
      into the BRAM from the FIFO side, this is the port to wire up.

---

## 11. Revision History

| Date       | Author         | Summary | Resolved Issues |
|------------|----------------|---------|-----------------|
| 2026-02-25 | GitHub Copilot | Initial cleanup pass on a draft FSM bridge: 6 bugs cleared. | • Wrong data source on the FIFO write port<br>• Incorrect pipeline latency<br>• Backpressure data loss on `fifo_full`<br>• Latch inferred in the state register<br>• Undriven `bram_wdata` port<br>• Width mismatch on the address counter |
| 2026-05-18 | Kyle Gilsdorf  | README restructured to README_STANDARD §1–§11 form; added §9.1/§9.2/§9.3 with the ORFS-mapped 35-FF / 212-cell results and confirmed both flows agree (no internal `$mem_v2`). | • Non-conforming doc layout<br>• Missing ORFS / Yosys synthesis results |
