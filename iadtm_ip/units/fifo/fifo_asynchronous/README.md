# fifo_asynchronous

**Unit path:** `iadtm_ip/units/fifo/fifo_asynchronous`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

A parameterisable dual-clock asynchronous FIFO using Gray-coded pointer
synchronisation for safe clock-domain crossing (CDC). Implements the
classic Cummings-style architecture with independent write and read
clock domains: a binary counter in each domain feeds a `gray_code_encode`
block, the gray pointer crosses via a `two_stage_synchronizer`, and a
`gray_code_decode` block on the destination side feeds the comparator
that drives `o_full` or `o_empty`. The storage itself is a
`true_dual_port_memory` (write port on `i_wclk`, read port on `i_rclk`)
with the memory preserved as a single `$mem_v2` cell during synthesis
(see §9.2) — `ORFS_PRESERVE_MEMORIES := 1` is set in the unit's Makefile
so the FIFO doesn't flop-explode the entire array.

---

## Table of Contents

1. [Overview](#1-overview)
2. [HDL Files](#2-hdl-files)
3. [Parameters](#3-parameters)
4. [Port Map](#4-port-map)
   - 4.1 [Clocks and Resets](#41-clocks-and-resets)
   - 4.2 [Write Interface](#42-write-interface)
   - 4.3 [Read Interface](#43-read-interface)
6. [Protocol Behavior](#6-protocol-behavior)
   - 6.1 [Write Protocol](#61-write-protocol)
   - 6.2 [Read Protocol](#62-read-protocol)
   - 6.3 [Pointer Synchronisation (Gray Code + CDC)](#63-pointer-synchronisation-gray-code--cdc)
   - 6.4 [Full / Empty Flag Logic](#64-full--empty-flag-logic)
   - 6.5 [Reset](#65-reset)
7. [Verification](#7-verification)
   - 7.1 [Files](#71-files)
   - 7.2 [UVM Test Phases](#72-uvm-test-phases)
   - 7.3 [How to Run](#73-how-to-run)
9. [Synthesis Results (Yosys)](#9-synthesis-results-yosys)
   - 9.1 [Flow](#91-flow)
   - 9.2 [Legacy Mapped Synthesis (sky130hd)](#92-legacy-mapped-synthesis-sky130hd)
10. [Known Issues / TODO](#10-known-issues--todo)
11. [Revision History](#11-revision-history)

§5 (Register Map) and §8 (PeakRDL) are intentionally omitted — this
unit has no memory-mapped registers and no `rdl/*.rdl` source.

---

## 1. Overview

The integrator drives binary write-side activity (`i_wclk`, `i_wena`,
`i_wdat`) and read-side activity (`i_rclk`, `i_rena`); the FIFO returns
`o_rdat` (registered, one `i_rclk` cycle after `i_rena=1`) plus the
backpressure flags `o_full` (in the write domain) and `o_empty` (in the
read domain). Internally the unit owns:

- one `binary_counter`-style counter per clock domain (`dwptr` /
  `drptr`),
- one `gray_code_encode` per direction (turns the binary pointer into
  a gray-coded pointer that's safe to synchronise),
- one register per direction (`r_gwptr` / `r_grptr`) that holds the Gray
  pointer in its own clock domain; this register, not the encoder, feeds
  the synchroniser,
- two `two_stage_synchronizer` blocks (write→read of `gwptr`,
  read→write of `grptr`),
- two `gray_code_decode` blocks that turn each synchronised gray
  pointer back into binary on the destination side,
- one `true_dual_port_memory` (Port A = write side on `i_wclk`, Port B
  = read side on `i_rclk`).

```mermaid
graph LR
    subgraph "Write Clock Domain (i_wclk)"
        WE[i_wena / i_wdat] --> CNT_W["counter<br/>(dwptr)"]
        CNT_W --> GCE_W["gray_code_encode<br/>(gwptr)"]
        CNT_W -->|"dwptr[A-1:0]"| MEM["true_dual_port_memory<br/>Port A (write)"]
        WE -->|i_wdat| MEM
        GCD_WR["gray_code_decode<br/>(wclk_drptr)"] --> FULL{"o_full = <br/>addr match &<br/>wrap differ"}
        CNT_W --> FULL
    end

    subgraph "Read Clock Domain (i_rclk)"
        RE[i_rena] --> CNT_R["counter<br/>(drptr)"]
        CNT_R --> GCE_R["gray_code_encode<br/>(grptr)"]
        CNT_R -->|"drptr[A-1:0]"| MEM2["true_dual_port_memory<br/>Port B (read)"]
        MEM2 -->|i_rdat| ROUT[o_rdat]
        GCD_RW["gray_code_decode<br/>(rclk_dwptr)"] --> EMPTY{"o_empty = <br/>pointers<br/>equal"}
        CNT_R --> EMPTY
    end

    subgraph "CDC: Write → Read"
        GCE_W --> REG_W["register<br/>(r_gwptr)"] -->|r_gwptr| SYNC_WR["two_stage_synchronizer<br/>(rclk_gwptr)"] --> GCD_RW
    end

    subgraph "CDC: Read → Write"
        GCE_R --> REG_R["register<br/>(r_grptr)"] -->|r_grptr| SYNC_RW["two_stage_synchronizer<br/>(wclk_grptr)"] --> GCD_WR
    end

    style MEM fill:#f9f,stroke:#333
    style MEM2 fill:#f9f,stroke:#333
    style FULL fill:#fbb,stroke:#333
    style EMPTY fill:#bbf,stroke:#333
```

The same `true_dual_port_memory` instance backs both `MEM` (write side)
and `MEM2` (read side) — drawn twice in the diagram only to clarify
the per-port view.

---

## 2. HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/fifo_asynchronous.sv` | `fifo_asynchronous` | **Complete** — composes the counter / gray-code / synchroniser / TDPRAM library blocks into the canonical Cummings-style async FIFO |

The unit depends on these library blocks (pulled in via
`inc/fifo_asynchronous_filelist.mk`):
[`counter`](../../basic_synchronous_logic/counter/README.md),
[`gray_code_encode`](../../basic_combinational_logic/code/gray_code/README.md) /
`gray_code_decode`,
[`two_stage_synchronizer`](../../basic_synchronous_logic/synchronizer/two_stage_synchronizer/README.md), and
[`true_dual_port_memory`](../../memory/true_dual_port_memory/README.md).

---

## 3. Parameters

| Parameter | Type  | Default | Description |
|-----------|-------|---------|-------------|
| `D`       | `int` | 32      | Data bus width in bits |
| `N`       | `int` | 1024    | FIFO depth (must be a power of 2) |

Derived constants:

| Constant | Formula     | Description                                       |
|----------|-------------|---------------------------------------------------|
| `A`      | `$clog2(N)` | Address width = pointer-LSB width                 |
| `P`      | `A + 1`     | Pointer width (extra MSB for wrap-around detect)  |

The `SYNC_READ` parameter present in earlier revisions has been removed
— see §11 (2026-05-18 TDPRAM upgrade). The underlying
`true_dual_port_memory` always provides a registered read port.

---

## 4. Port Map

All ports follow the IADTM coding-standard direction prefix convention.
See [`iadtm_ip/doc/CODING_STANDARDS.md`](../../../doc/CODING_STANDARDS.md).

### 4.1 Clocks and Resets

| Port      | Dir | Width | Description                                |
|-----------|-----|-------|--------------------------------------------|
| `i_wclk`  | in  | 1     | Write clock                                |
| `i_wrst_n`| in  | 1     | Write reset (active-low, asynchronous)     |
| `i_rclk`  | in  | 1     | Read clock                                 |
| `i_rrst_n`| in  | 1     | Read reset (active-low, asynchronous)      |

### 4.2 Write Interface

| Port     | Dir | Width   | Description                                |
|----------|-----|---------|--------------------------------------------|
| `i_wena` | in  | 1       | Write enable (gated internally by `~o_full`) |
| `i_wdat` | in  | `[D-1:0]` | Write data                                |
| `o_full` | out | 1       | FIFO full (write-clock domain)             |

### 4.3 Read Interface

| Port     | Dir | Width   | Description                                |
|----------|-----|---------|--------------------------------------------|
| `i_rena` | in  | 1       | Read enable (gated internally by `~o_empty`) |
| `o_rdat` | out | `[D-1:0]` | Read data — registered, valid one `i_rclk` cycle after `i_rena=1` |
| `o_empty`| out | 1       | FIFO empty (read-clock domain)             |

---

## 6. Protocol Behavior

### 6.1 Write Protocol

When `i_wena=1` and `o_full=0` on an `i_wclk` rising edge, `i_wdat` is
written into the FIFO at the current write address and `dwptr`
advances. When `o_full=1` the write is dropped silently — the
integrator is responsible for not driving `i_wena` while `o_full=1`
(see Design Note in §10).

### 6.2 Read Protocol

When `i_rena=1` and `o_empty=0` on an `i_rclk` rising edge, the read
pointer advances and `o_rdat` is updated **one cycle later** (Port B of
`true_dual_port_memory` is registered). The same cycle's `o_rdat`
reflects the *previous* address — the read monitor in the testbench
accounts for this pipeline delay.

### 6.3 Pointer Synchronisation (Gray Code + CDC)

Each side maintains a `P`-bit binary counter (`dwptr` / `drptr`). The
counter feeds a `gray_code_encode` block, and its output is registered
in the same clock domain (`r_gwptr` / `r_grptr`); that register is what
crosses the clock boundary. Gray code guarantees only one bit changes
per counter increment, so the synchroniser captures either the old or
the new pointer. The register matters: the encoder is combinational, and
while the binary counter steps over several bits (`0111` → `1000`) its
XOR outputs can glitch, so a synchroniser fed straight from the encoder
could capture a value that is neither pointer. Vivado reports that
structure as CDC-10 (combinational logic before a synchroniser); before
2026-10-27 the FIFO had it. The register delays each pointer by one
source clock, so the other domain sees a write or read, and full or
empty clears, one clock later than without it.

The bundled `two_stage_synchronizer` instances include an active-low
asynchronous reset so the synchroniser flip-flops initialise to a
known-zero state on reset rather than X. The write-to-read
synchroniser (`u_sync_gwptr_to_rclk`) is reset by `i_rrst_n`; the
read-to-write synchroniser (`u_sync_grptr_to_wclk`) is reset by
`i_wrst_n`.

```mermaid
sequenceDiagram
    participant WC as Write counter
    participant GE as gray_code_encode
    participant SYNC as two_stage_synchronizer
    participant GD as gray_code_decode
    participant FLAG as Full/Empty Logic

    WC->>GE: Binary pointer (dwptr)
    GE->>SYNC: Gray pointer, registered in the source domain (r_gwptr)
    Note over SYNC: 2 flip-flop stages<br/>on destination clock
    SYNC->>GD: Synchronised gray ptr
    GD->>FLAG: Decoded binary ptr
    FLAG->>FLAG: compare with local ptr
```

### 6.4 Full / Empty Flag Logic

```
o_full  = (dwptr[A-1:0] == wclk_drptr[A-1:0]) & (dwptr[A] ^ wclk_drptr[A])
           └── address bits match ──────────┘   └── wrap bits differ ──────┘

o_empty = (rclk_dwptr[P-1:0] == drptr[P-1:0])
           └── all pointer bits match ───────┘
```

- **Full** (write domain): address portions are equal but the MSB wrap
  bits differ — the write pointer has wrapped one more time than the
  read pointer, so the FIFO is full.
- **Empty** (read domain): all pointer bits are equal — the write and
  read pointers point to the same location, so the FIFO has no data.

### 6.5 Reset

`i_wrst_n` and `i_rrst_n` are independent active-low asynchronous
resets. Each clears its own pointer counter and the synchroniser
flops that cross *into* its clock domain. The memory contents are not
reset by either signal (matching vendor BRAM behaviour). After reset,
synchronised pointers are indeterminate for up to 2 destination clock
cycles — the FIFO must not be accessed until both resets have been
deasserted and at least 2 cycles of each clock have elapsed.

---

## 7. Verification

### 7.1 Files

| File | Description |
|------|-------------|
| `hvl/fifo_asynchronous_tb.sv` | Self-checking bench, the `verilator_all` top (module `fifo_asynchronous_tb`) |
| `hvl/fifo_asynchronous_uvm_tb.sv` | UVM testbench top (module `fifo_asynchronous_uvm_tb`): instantiates the DUT and interface and starts the UVM test |
| `hvl/fifo_asynchronous_hvl_pkg.sv` | UVM package: agents, sequencer, driver, monitor, scoreboard, test |
| `hvl/interface/src/fifo_asynchronous_interface.sv` | SystemVerilog interface bundling the DUT pins |

**Self-checking bench.** Six environments run side by side, each with its own depth,
width and pair of unrelated clocks: N = 16 with equal clocks 3 ns apart; N = 4 with a
writer 5.7 times faster than the reader; N = 8 with the reverse; N = 32 with 10.00 ns
and 10.13 ns clocks, so the edges drift through each other; the default N = 1024,
D = 32; and N = 2. A writer and a reader drive on falling edges and sample 1 ns later,
so no process reads a signal on the edge that changes it. Every write carries a unique
value and every read is checked, in order, against a scoreboard queue. On every clock
the flags are checked in the direction the design must guarantee, against the true
occupancy: `o_full` low only below N entries, `o_empty` low only with an entry to read,
`o_almost_full` low only below `WL`, `o_almost_empty` low only above `RL`; once both
domains are quiet, every flag must equal its exact value. Phases: reset; fill with no
reads, the writer still asking after `o_full` rises (exactly N writes accepted); drain;
random traffic at four rate mixes; a reset of both domains while the FIFO holds data;
final drain. 192 checks, about 26,000 reads checked. It was run against 6 single-change
RTL mutants (the full compare, the full and almost-full thresholds, almost-empty, and
the write and read gating), and catches each one.

The UVM TB uses a dual-agent architecture: a `WriteAgent` drives /
monitors `i_wclk`-domain transactions and a `ReadAgent` does the same
on the `i_rclk` side. A scoreboard keeps a SystemVerilog queue as the
golden reference model: every write pushes `i_wdat` onto the queue;
every read pops from the front and compares to `o_rdat`.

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
        WR_DRV -->|"wclk domain"| DUT[fifo_asynchronous]
        RD_DRV -->|"rclk domain"| DUT
        DUT -->|"wclk domain"| WR_MTR
        DUT -->|"rclk domain"| RD_MTR
    end

    style TEST fill:#efe,stroke:#333
    style SCB fill:#fbb,stroke:#333
    style DUT fill:#ffd,stroke:#333
```

### 7.2 UVM Test Phases

| Phase       | Description |
|-------------|-------------|
| **Phase 1** | Directed writes (boundary patterns, walking ones) followed by serial reads |
| **Phase 2** | Concurrent random writes and reads (stress test with clock-domain asymmetry) |
| **Drain**   | Final wait to ensure all pipeline stages are flushed |

Coverage tracked by the scoreboard includes data boundary values, FIFO
occupancy levels, and full / empty conditions.

### 7.3 How to Run

```bash
cd iadtm_ip/units/fifo/fifo_asynchronous
make verilator_all                          # self-checking bench (fifo_asynchronous_tb)
make verilator_all TOPS=fifo_asynchronous_uvm  # UVM environment (216 checks; ~6 min, most of it the C++ build)
make xilinx_all        # xvlog + xelab + xsim
make questa_all        # vlib + vlog + vsim
```

---

## 9. Synthesis Results (Yosys)

`fifo_asynchronous` wraps a `true_dual_port_memory` plus the gray-coded
pointers, two-flop synchronisers, and full/empty comparators. The
unit's Makefile sets `ORFS_PRESERVE_MEMORIES := 1` so the storage stays
as a single `$mem_v2` cell in §9.2 — without it `synth`'s `memory_map`
pass would expand every bit into a discrete flop (~33,000 flops at
default parameters), which is not what an FPGA / ASIC back-end actually
implements.

### 9.1 Flow

`fifo_asynchronous` has no `syn/synth.ys` (the generic Yosys flow is
not wired up — §10 TODO). Run the ORFS flow directly:

```bash
cd iadtm_ip/units/fifo/fifo_asynchronous
source /NAS/tools/openroad/env.sh && make librelane_synth
                      # log → fifo_asynchronous_orfs_synth.log
                      # json → fifo_asynchronous_orfs.json
```

Whole-tree ORFS sweep: `make -C iadtm_ip orfs-survey` → `orfs_survey.csv`.

This section records the legacy mapped sky130hd synthesis baseline for this
unit.

Tool versions used: ORFS-bundled yosys 0.64 + sky130hd `tt_025C_1v80`
corner. Default parameters: `D=32`, `N=1024`.

### 9.2 Legacy Mapped Synthesis (sky130hd)

Numbers come from the final `=== fifo_asynchronous ===` stat block of the generated
`fifo_asynchronous_orfs_synth.log`; RAM-block parameters come from the generated
`fifo_asynchronous_orfs.json`.

| Metric                                                  | Value |
|---------------------------------------------------------|-------|
| Platform                                                | `sky130hd` |
| Liberty corner                                          | `tt_025C_1v80` |
| Total cells                                             | 215 |
| Chip area (µm²)                                         | 2,750.00 |
| Sequential area (µm² / %)                               | ~1,650 (60%) |
| `sky130_fd_sc_hd__dfrtp_1` (posedge, async reset-low)   | 66 |
| **Total FFs**                                           | **66** |
| Inferred RAM blocks (`$mem_v2`)                         | 1 |
| RAM bits stored                                         | 32,768 (4 KiB) |

The single `$mem_v2` cell is the wrapped `true_dual_port_memory`
storage (W=32, S=1024). The 66 control flops are split across the two
clock domains: the write-pointer counter and its gray-encoded shadow
(~11 bits each in `i_wclk`), the read-pointer counter and shadow (~11
bits each in `i_rclk`), plus the two-stage synchroniser flops
(2 × 11-bit per direction × 2 directions ≈ 44 of the 66). XOR / mux
fabric in the gray encode/decode and full/empty comparators
contributes the rest of the 215-cell footprint. These numbers predate the
registered Gray pointers (2026-10-27), which add 22 flops (2 × 11 bits).

### 9.3 Vendor Place and Route

Run with `make xilinx_impl` (Vivado) and `make altera_impl` (Quartus): the
shared `iadtm_ip/inc/tools.mk` targets synthesize, place and route the unit
with the constraints in `syn/fifo_asynchronous.xdc` and
`syn/fifo_asynchronous.sdc`, and write the timing, clock-domain-crossing and
utilization reports with a one-file summary to `.xilinx_impl/` and
`.altera_impl/`. Default parameters (`D = 32`, `N = 1024`); I/O are placed by
the tools and not timed, so the results cover the register-to-register paths.

The constraints define the two clocks as unrelated, bound each pointer
crossing to one period of the faster clock (with no hold relationship), and
limit the skew across each Gray pointer bus to the same period, so the
destination cannot see bits from two pointer values that differ in more than
one bit.

| | Vivado 2024.2 | Quartus Prime 18.0 Standard |
|-|---------------|-----------------------------|
| Device | Artix-7 `xc7a35tcpg236-1` | Cyclone IV GX `EP4CGX75CF23I7` |
| Constraint: write / read clock | 225 MHz / 200 MHz | 150 MHz / 125 MHz |
| Result | All constraints met | All constraints met, every corner |
| Write clock (`i_wclk`) | WNS +0.248 ns (about 238 MHz) | Fmax 182.7 MHz (slow, 100 °C) |
| Read clock (`i_rclk`) | WNS +0.559 ns (about 225 MHz) | Fmax 203.8 MHz (slow, 100 °C) |
| Pointer crossings, write → read / read → write | slack +3.128 / +3.212 ns | slack +5.084 / +5.014 ns (slow, 100 °C) |
| Pointer bus skew (limit) | 0.925 / 0.926 ns (4.444 ns) | 0.931 / 1.001 ns (6.667 ns) |
| Clock-domain crossings | `report_cdc`: only CDC-6, *multi-bit synchronized with ASYNC_REG*, once per pointer bus (expected for a Gray bus) | `report_metastability`: 22 synchronizer chains, all 2 registers, design MTBF above 1 billion years |
| Resources | 88 LUTs, 121 registers, 1 RAMB36 | 126 LEs, 88 registers, 32,768 memory bits (M9K) |

The write clock's worst path runs from the synchronized read pointer
(`u_sync_grptr_to_wclk` stage 2) through the Gray decode and the full-flag
compare to the block RAM's write enable: about 3.9 ns on the Artix-7, two
thirds of it routing. At 250 MHz the write clock fails by 0.35 ns.

Before the 2026-10-27 changes Vivado reported CDC-10 (*combinational logic
detected before a synchronizer*, Critical) on every pointer bit, because the
Gray encoder fed the synchronizers directly; with the pointers registered and
ASYNC_REG on only the first synchronizer stage, `phys_opt_design` replicated a
second-stage flop and reported CDC-1 (*unknown CDC circuitry*, Critical).
Both are gone.

---

## 10. Known Issues / TODO

- The write clock's critical path is the full flag into the block RAM write
  enable (§9.3); a registered, decoded copy of the synchronized read pointer
  would shorten it at the cost of one more clock of full-flag latency.

Writes and reads are already gated internally with `~o_full` and `~o_empty`,
respectively. Both pointer synchronizers use their destination-domain reset,
so synchronized pointers return deterministically to zero.

---

## 11. Revision History

| Date       | Author         | Summary | Resolved Issues |
|------------|----------------|---------|-----------------|
| 2025-07-24 | Kyle Gilsdorf  | Initial design — Cummings-style async FIFO composed of `counter` + `gray_code_*` + `two_stage_synchronizer` + `simple_dual_port_memory`. UVM TB scaffolding (write / read agents, scoreboard, environment). | — |
| 2026-05-18 | Kyle Gilsdorf  | Cascading port-prefix sweep across the standard-library leaves: `gray_code_decode` / `gray_code_encode` (`gptr` → `i_gptr`, `dptr` → `i_dptr`/`o_dptr`), `two_stage_synchronizer` (`sdat`/`dclk`/`drst_n`/`ddat` → `i_*`/`o_*`), `counter` (`clk`/`rst_n`/`inc`/`cnt` → `i_clk`/`i_rst_n`/`i_inc`/`o_cnt`). Updated the corresponding TBs. Also fixed a pre-existing `counter` bug: `i_inc=1` actually *decremented* (`cnt <= C'(cnt - 1)`); the module now genuinely increments and dropped the `C'()` size cast that yosys's Verilog frontend rejected. Deleted two stale duplicate copies of `gray_code_{decode,encode}.sv` from `fifo_asynchronous/hdl/`. | • Port-name mismatch between fifo_asynchronous instantiations and the leaf modules (block had been failing yosys elaboration with `port o_dptr does not exist` / `port o_ddat does not exist` / `port o_cnt does not exist` errors)<br>• Counter polarity bug (`inc` actually decremented)<br>• Stale duplicate gray-code files |
| 2026-05-18 | Kyle Gilsdorf  | **Storage upgrade to `true_dual_port_memory`.** Now wires the FIFO's write side onto Port A (`i_aena = i_wena & ~o_full`, `i_awena = 1`, `i_awstrb = all-ones`) and the read side onto Port B (`i_bena = i_rena & ~o_empty`, `i_bwena = 0`). The TDPRAM's READ_FIRST semantics aren't visible at the FIFO boundary because the pointer logic guarantees the read and write addresses are different in steady state. Dropped the previously-forwarded `SYNC_READ` parameter (true dual-port is always registered). Updated the smoke TB to match. | • Stale `SYNC_READ` parameter forwarded to a memory that no longer exposes it |
| 2026-05-18 | Kyle Gilsdorf  | Fixed a pre-existing filelist bug: `inc/fifo_asynchronous_filelist.mk` included `simple_dual_port_memory_filelist.mk` even though the HDL has always instantiated `true_dual_port_memory`. The mismatch meant the wrong module ever made it into yosys's design list, so any `make librelane_synth` invocation that reached the elaborate step would have failed with `Module \true_dual_port_memory ... is not part of the design`. Now correctly includes `true_dual_port_memory_filelist.mk`. | • Wrong memory unit pulled into the synth flow |
| 2026-05-18 | Kyle Gilsdorf  | Set `ORFS_PRESERVE_MEMORIES := 1` in the unit's Makefile so the wrapped TDPRAM stays as a single `$mem_v2` cell in §9.2 instead of expanding to ~33,000 discrete flops. Confirmed `make librelane_synth` now reports **215 cells, 66 FFs, 1 `$mem_v2` (32,768 bits)**. | • §9.2 reported a flop-exploded synth result instead of the actual BRAM footprint |
| 2026-05-18 | Kyle Gilsdorf  | README restructured to README_STANDARD §1–§11 form with this Revision History. Added §6.3 (Pointer Synchronisation), §6.4 (Full/Empty), §9.2 placeholder, and explicit §10 follow-ups (generic synth flow, internal full/empty gates, synchroniser reset gap). Trimmed the duplicated Design Note about counter direction (the counter now increments after the 2026-05-18 fix above). | • README didn't conform to README_STANDARD §1–§11<br>• Missing Revision History<br>• Stale `SYNC_READ` line in §3<br>• Outdated "counter decrements" note |
| 2026-10-09 | Kyle Gilsdorf  | **Pass the address width to the storage memory.** `fifo_asynchronous` instantiated `true_dual_port_memory` without `.A(A)`, so the memory kept its default 10-bit address while the pointers were `$clog2(N)` bits wide. For `N > 1024` the upper pointer bits were dropped and words more than 1024 entries apart aliased. Found while adding a deep-FIFO test to `axis_to_axim_dma`; `N <= 1024` is unaffected. | • FIFO depths above 1024 corrupted data once more than 1024 words were buffered |
| 2026-10-27 | Kyle Gilsdorf  | **Vendor place and route (HW-014); registered Gray pointers.** Vivado's `report_cdc` flagged CDC-10 (combinational logic before a synchronizer, Critical) on every pointer bit: the Gray encoder, which can glitch while the binary pointer steps over several bits, fed the synchronizers directly. Each Gray pointer is now registered in its own domain (`r_gwptr`, `r_grptr`) before it crosses, so full and empty clear one source clock later. Both synchronizer stages carry ASYNC_REG (here and in the shared `two_stage_synchronizer`), so placement does not replicate stage 2. New XDC and SDC constraints, and `make xilinx_impl` / `make altera_impl`: both tools meet timing (§9.3). A new self-checking bench (`hvl/fifo_asynchronous_tb.sv`, six configurations, 192 checks) replaces `hvl/fifo_asynchronous_tb_basic.sv`, which defined the same module as the UVM top; that top is renamed `fifo_asynchronous_uvm_tb`, the name the Makefile already used, so `make verilator_all` runs again. | HW-014 |
| 2026-12-13 | Kyle Gilsdorf  | **The UVM environment builds and passes again (`BUG-085`).** `fifo_asynchronous_uvm_tb` connected the core's ports by their names before the `i_`/`o_` prefixes and did not build; it now uses the current names and leaves `o_almost_full`/`o_almost_empty` open. Running it then showed two bench races, both from changing an enable `#1` after a clock edge: the read monitor tested `rena` at that same `#1` and missed reads the DUT took, and a driver whose `#1` fell on an edge's own time step had that edge taken as a transfer too, so one item became two reads and the read sequence waited forever on an empty FIFO. The monitor now decides at the edge, as the DUT does, and both drivers raise their enable `#1` after an edge and hold it until the edge where the DUT accepts the transfer. `make verilator_all TOPS=fifo_asynchronous_uvm`: 216 PASS, 0 FAIL (16 directed, 200 concurrent random), no UVM errors; `make verilator_all`: 192 PASS. | `BUG-085` |
