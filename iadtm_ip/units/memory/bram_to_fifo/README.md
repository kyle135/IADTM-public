# bram_to_fifo

**Unit path:** `iadtm_ip/units/memory/bram_to_fifo`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

Reads a run-time number of entries (`length`) from a synchronous BRAM (1-cycle
read latency), starting at a run-time `start_addr`, and writes them sequentially
into a FIFO. The transfer is initiated by holding `arm` high and runs autonomously
until all words have been written. The BRAM and FIFO are *external* to this module — `bram_to_fifo`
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
9. [Synthesis Flow](#9-synthesis-flow)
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
previous data — until all `length` words have been written. When the FIFO
backpressures (`fifo_full`), `bram_ena` deasserts so the BRAM holds its
last `bram_rdata` value; when `fifo_full` clears, the held word is
written and streaming resumes with zero loss. Total transfer takes
**length + 2** cycles (1 PREFETCH + length STREAM/LAST_WRITE + 1 DONE).

`start_addr` and `length` are sampled on the clock edge that leaves `IDLE`
(the first edge with `arm` high and `length != 0`), so they may change once
the transfer is under way. A `length` of 0 never starts a transfer. Addresses
wrap at the top of the `A`-bit address space.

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
  |    |        bram_rst_n       |    |   |          rst_n          |    |   |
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
| `LW`      | `int` | 16      | Width of `length` in bits; the longest transfer is `2**LW - 1` words |

---

## 4. Port Map

All ports follow the IADTM coding-standard direction prefix convention.
See [`iadtm_ip/doc/CODING_STANDARDS.md`](../../../doc/CODING_STANDARDS.md).

### 4.1 Clocks and Resets

| Port   | Dir | Width | Description                              |
|--------|-----|-------|------------------------------------------|
| `clk`  | in  | 1     | Core clock — shared with BRAM and FIFO   |
| `rst_n` | in  | 1     | Active-low asynchronous reset            |

### 4.2 Control

| Port  | Dir | Width | Description |
|-------|-----|-------|-------------|
| `arm` | in  | 1     | Start / continue transfer (level-sensitive). Must be held high for the duration of the transfer; deasserting aborts the operation and returns the FSM to `IDLE`. |
| `start_addr` | in | A | First BRAM word to read. Sampled when the transfer starts. |
| `length` | in | LW | Number of words to transfer. Sampled when the transfer starts; `0` never starts a transfer. |
| `busy` | out | 1 | High from `PREFETCH` through `LAST_WRITE`. |
| `done` | out | 1 | One-cycle pulse when the last word is written. |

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
    IDLE --> PREFETCH : arm & length != 0
    PREFETCH --> STREAM : arm held & length > 1
    PREFETCH --> LAST_WRITE : arm held & length == 1
    PREFETCH --> IDLE : ~arm
    STREAM --> STREAM : ~fifo_full & reads left
    STREAM --> STREAM : fifo_full (stall)
    STREAM --> LAST_WRITE : ~fifo_full & last read issued
    STREAM --> IDLE : ~arm
    LAST_WRITE --> DONE : ~fifo_full (final word written)
    LAST_WRITE --> LAST_WRITE : fifo_full (stall)
    LAST_WRITE --> IDLE : ~arm
    DONE --> IDLE
    DONE --> [*]
```

| State        | Purpose                                                                                                                                 |
|--------------|-----------------------------------------------------------------------------------------------------------------------------------------|
| `IDLE`       | All outputs deasserted. Waits for `arm` to go high with a non-zero `length`; `start_addr` and `length` are loaded each clock here.        |
| `PREFETCH`   | Issues the first BRAM read (`bram_ena=1`, `bram_addr=start_addr`). No FIFO write — `bram_rdata` is stale. Fills the read pipeline. A one-word transfer goes straight to `LAST_WRITE`. |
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
    Note over FSM: STREAM (last read)
    BRAM-->>FSM: rdata = data[L-2]
    FSM->>FIFO: wena=1, wdat=data[L-2]
    FSM->>BRAM: ena=1, addr=start+L-1
    Note over FSM: LAST_WRITE
    BRAM-->>FSM: rdata = data[L-1]
    FSM->>FIFO: wena=1, wdat=data[L-1]
    Note over FSM: DONE → IDLE
```

**Throughput:** After the 1-cycle PREFETCH latency, data is transferred
at 1 word/cycle (line rate). Total transfer takes **length + 2** clock cycles
(1 PREFETCH + length STREAM/LAST_WRITE + 1 DONE); `busy` is high for
**length + 1** of them. The diagrams above use `start_addr = 0`, `length = L`.

Cycle-accurate trace, `length = 4`, no backpressure:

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

`rst_n` is an active-low asynchronous reset. On `rst_n = 0` the FSM
returns to `IDLE`, all outputs are deasserted (`bram_ena = 0`,
`bram_wena = 0`, `fifo_wena = 0`), and the address counter is cleared.
Once `rst_n` deasserts and `arm` goes high with a non-zero `length`, the next
transfer starts from BRAM address `start_addr`.

---

## 7. Verification

### 7.1 Files

| File | Status | Description |
|------|--------|-------------|
| `hvl/bram_to_fifo_tb.sv` | **Complete** | Self-checking testbench with model BRAM + model FIFO (1415 checks); covers golden path, backpressure, abort, status outputs and the run-time start address and length |

### 7.2 Test Cases

| Test  | Scenario                                                                                          |
|-------|---------------------------------------------------------------------------------------------------|
| 1     | Golden path: `length = 16`, no backpressure — order and data checked word-for-word                  |
| 2     | `fifo_full` asserts mid-transfer — held word is written when backpressure clears, no data lost      |
| 3     | `arm` deasserted mid-stream — FSM aborts to `IDLE`; a re-armed transfer is complete                |
| 4     | `bram_wdata` and `bram_wena` stay zero                                                             |
| 5     | Back-to-back transfers with different data                                                          |
| 6     | `fifo_full` pulsed after every word (worst-case stalling)                                           |
| 7     | `busy` high throughout, `done` pulses exactly once                                                  |
| 8     | Non-zero `start_addr`                                                                               |
| 9     | Length sweep 1–256 words with varied start: data, one BRAM read per word, `busy` for `length + 1` cycles |
| 10    | `length = 0` never starts (no `busy`, `done`, reads or writes); raising `length` with `arm` held starts it |
| 11    | `start_addr` / `length` changed after the transfer began are ignored                                |
| 12    | Address wrap at the top of the address space, including a 256-word transfer from address 100       |
| 13    | Random `fifo_full` backpressure with odd start (21) and length (19)                                 |
| 14    | Abort mid-transfer, then re-arm with a different start and length                                   |
| 15    | Back-to-back transfers with different start and length                                              |

The bench had never compiled under Icarus before this revision (`break` statements and a
three-argument `$timeformat`); both are fixed. Eight RTL mutants (last-word handling, zero
length, length off by one, ignored start address, early termination, stall advancing the address,
last-read count, address wrap) are all caught.

### 7.3 How to Run

```bash
cd iadtm_ip/units/memory/bram_to_fifo
make iverilog_all      # icarus + vvp
make xilinx_all        # xvlog + xelab + xsim
make questa_all        # vlib + vlog + vsim
```

---

## 9. Synthesis Flow

`bram_to_fifo` is an FSM bridge, not a memory unit — both the BRAM and
the FIFO are external. Synthesis therefore produces register-and-glue
logic with no inferred or instantiated memory macros.

Run the current LibreLane flow from the unit directory:

```bash
cd iadtm_ip/units/memory/bram_to_fifo
make librelane_synth   # Synthesize and emit the final gate-level netlist
make librelane         # Run synthesis, placement, routing, and GDS stream-out
```

LibreLane writes run data beneath `runs/bram_to_fifo_native/`. Final
deliverables are saved under that run's `final/` directory.

---

## 10. Known Issues / TODO

No known functional issues. Optional enhancements parked for later:

- **Byte-enable passthrough.** `bram_wena` is held at zero today
      (the bridge is read-only). If a future use case wants to write
      into the BRAM from the FIFO side, this is the port to wire up.

---

## 11. Revision History

| Date       | Author         | Summary | Resolved Issues |
|------------|----------------|---------|-----------------|
| 2026-02-25 | GitHub Copilot | Initial cleanup pass on a draft FSM bridge: 6 bugs cleared. | • Wrong data source on the FIFO write port<br>• Incorrect pipeline latency<br>• Backpressure data loss on `fifo_full`<br>• Latch inferred in the state register<br>• Undriven `bram_wdata` port<br>• Width mismatch on the address counter |
| 2026-05-18 | Kyle Gilsdorf  | README restructured to README_STANDARD §1–§11 form and synthesis behavior documented. | • Non-conforming doc layout<br>• Missing synthesis documentation |
| 2026-08-05 | GitHub Copilot | Synthesis documentation updated to describe the current LibreLane flow and outputs. | • Obsolete synthesis-flow instructions |
| 2026-10-09 | Kyle Gilsdorf  | Added run-time `start_addr` and `length` inputs (the `N` parameter is replaced by `LW`); a one-word transfer no longer reads past the end. Bench repaired for Icarus and extended to 15 tests. | • FEAT-018: configurable transfer start address<br>• FEAT-019: run-time transfer length |
