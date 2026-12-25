# Fixed-Point Adder IP

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

> **Unit:** `Math / fixed_point / add`
> **License:** [CERN-OHL-P-2.0](../../../../../LICENSE)
> **Author:** Kyle D. Gilsdorf

## Overview

Parameterised D-bit binary adder with selectable micro-architecture.
The top-level wrapper **`add.sv`** uses a `TOP` string parameter to choose
which implementation is elaborated at compile time.

The **default architecture is `block_carry_look_ahead_add`** — the fastest
design in Nangate45 synthesis at D=32 (593 ps, 1.8× faster than ripple
carry). See the [Synthesis Results](#historical-yosys-synthesis-results)
section for the full comparison.

## Module Hierarchy

```
add  (TOP parameter selects one of the following)
│
├── block_carry_look_ahead_add ★ DEFAULT ← two-level CLA (intra-block + inter-block)
│
├── ripple_carry_add           ← chain of full_add cells, O(D) delay
│   └── full_add              ← two half_add instances
│       └── half_add          ← AND / OR / NOT gate-level XOR + AND
├── carry_look_ahead_add        ← flat CLA, AND/OR/NOT decomposition
├── carry_skip_add             ← blocked ripple + bypass mux, O(√D)
│   └── full_add
├── carry_save_add             ← ripple chain of reduced_full_add cells
│   └── reduced_full_add       ← AND/OR/NOT-only 1-bit full adder
├── carry_select_add           ← dual-adder blocks + carry-select mux
│   └── full_add
├── kogge_stone_add            ← Kogge-Stone parallel prefix, O(log₂ D)
└── brent_kung_add             ← Brent-Kung parallel prefix, O(2 log₂ D)

Standalone (not selectable via add wrapper):
├── carry_look_ahead_generator  ← tree of four-way look-ahead groups, O(log₄ D)
├── reduced_full_add           ← AND/OR/NOT 1-bit full adder (used by carry_save_add)
├── full_add                  ← XOR-based 1-bit full adder (used by RCA, Skip, Select)
└── half_add                  ← 1-bit half adder
```

## Port Interface (add wrapper)

| Port             | Dir | Width | Description                     |
|------------------|-----|-------|---------------------------------|
| `a`              | I   | D     | Operand A                       |
| `b`              | I   | D     | Operand B                       |
| `ci`             | I   | 1     | Carry-in                        |
| `signed_unsigned`| I   | 1     | 0 = unsigned, 1 = signed ¹      |
| `c`              | O   | D     | Sum result                      |
| `co`             | O   | 1     | Carry-out / overflow ¹          |

> ¹ `signed_unsigned` is only used by `ripple_carry_add`, whose `co` is the signed
> overflow in signed mode. All other topologies always output the raw (unsigned)
> carry-out on `co`.

## Parameters

| Parameter | Type    | Default              | Description                          |
|-----------|---------|----------------------|--------------------------------------|
| `D`       | integer | 32                   | Datapath width in bits               |
| `TOP`     | string  | `"block_carry_look_ahead_add"` ★ | Selects adder micro-architecture |
| `B`       | integer | 4  ²                  | Block size (Skip / Select / BlockCLA)|

> ² `B` is exposed on `carry_skip_add`, `carry_select_add`, and
> `block_carry_look_ahead_add`, but **not** on the `add` wrapper (it uses the
> sub-module default of 4).

## Implementation Summary

| File                             | Family          | Style      | Delay      | Status   |
|----------------------------------|-----------------|------------|------------|----------|
| `half_add.sv`                    | Primitive       | Gate-level | O(1)       | ✅ OK    |
| `full_add.sv`                    | Primitive       | Structural | O(1)       | ✅ OK    |
| `reduced_full_add.sv`            | Primitive       | Gate-level | O(1)       | ✅ Fixed |
| `ripple_carry_add.sv`            | Serial carry    | Structural | O(D)       | ✅ Fixed |
| `carry_look_ahead_add.sv`        | Flat CLA        | Dataflow   | O(D) ³     | ✅ Fixed |
| `carry_look_ahead_generator.sv`  | CLA tree        | Dataflow   | O(log₄ D)  | ✅ Impl  |
| `block_carry_look_ahead_add.sv`  | Two-level CLA   | Structural | O(B+D/B)   | ✅ New   |
| `carry_skip_add.sv`              | Blocked ripple  | Structural | O(√D)      | ✅ Impl  |
| `carry_save_add.sv`              | Serial carry    | Structural | O(D)       | ✅ Impl  |
| `carry_select_add.sv`            | Dual-chain+mux  | Structural | O(D/B+B)   | ✅ Impl  |
| `kogge_stone_add.sv`             | Parallel prefix | Dataflow   | O(log₂ D)  | ✅ New   |
| `brent_kung_add.sv`              | Parallel prefix | Dataflow   | O(2 log₂ D)| ✅ New   |
| `add.sv`                        | Wrapper         | Structural | —          | ✅ Fixed |

> ³ The RTL expresses CLA as `carry[i+1] = g[i] | (p[i] & carry[i])` —
> a cascaded chain. Synthesis tools may expand this into true O(log D)
> look-ahead depending on optimisation settings.

## Bugs Fixed (2026-02-25)

| # | Module              | Severity | Description                                      |
|---|---------------------|----------|--------------------------------------------------|
| 1 | `reduced_full_add`    | Critical | `co` output was never assigned — always X.        |
| 2 | `ripple_carry_add`    | Critical | Signed overflow used `32'h80000000` — broke for D≠32. Now uses `a[D-1]`/`c[D-1]` comparison. |
| 3 | `carry_look_ahead_add` | Cosmetic | Variable `cx_xor_gn_and_p` renamed to `cx_or_gn_and_p` (it performs OR, not XOR). |
| 4 | `carry_save_add`      | Critical | Was empty stub — outputs X. Now implemented.      |
| 5 | `carry_skip_add`      | Critical | Was empty stub — outputs X. Now implemented.      |
| 6 | `carry_select_add`    | Critical | Was empty stub — outputs X. Now implemented.      |
| 7 | `carry_look_ahead_generator` | Critical | Was empty stub — outputs X. Now implemented. |
| 8 | `block_carry_look_ahead_add`  | Critical | Module referenced in `add.sv` but file did not exist. Created. |

## Added (2026-06-10)

| Module              | Description                                                 |
|---------------------|-------------------------------------------------------------|
| `kogge_stone_add`   | Kogge-Stone parallel-prefix adder. 6 unrolled `generate` stages (dist=1,2,4,8,16,32). O(log₂ D) depth, O(D log₂ D) area. |
| `brent_kung_add`    | Brent-Kung parallel-prefix adder. Up-sweep + down-sweep in `generate` blocks. O(2 log₂ D) depth, O(D) area. |

## Changed (2026-12-25): `carry_look_ahead_generator` is a look-ahead tree

It had been the chain of note 3 and missed 10 ns at sky130's slow corner. Each group of
four bits, and then of four groups, now works out its carries at once from the members'
generates and propagates, for any `D`. LibreLane 3.0.5 with `DELAY 1` synthesis, D = 32,
2 ns taken by each of the input and output delays, after routing:

| Version | Slack, typical (`tt_025C_1v80`) | Slack, slow (`ss_100C_1v60`) | Cells |
|---------|--------------------------------:|-----------------------------:|------:|
| Carry chain | +1.19 ns | -2.79 ns | 402 |
| Look-ahead tree | +3.14 ns | +0.56 ns | 510 |

Yosys proves it equal to `a + b + ci`, for every input, at 15 widths from 1 to 64 bits.
`make sim` and `make verilator_all` pass (Verilator 5.052).

## Historical Yosys Synthesis Results

All modules synthesised with **Yosys 0.64** targeting the **Nangate45 45 nm**
open-source standard-cell library (`NangateOpenCellLibrary_typical.lib`).
Technology mapping performed by ABC (`strash → dc2 → map → topo → stime`).
D = 32 bits.  No clock constraint applied — delay is the combinational
arrival time at the worst output pin reported by ABC `stime`.

These legacy Nangate45 measurements predate the shared LibreLane flow and are
retained for historical comparison only. The `carry_look_ahead_generator` figures
are of its old bit-to-bit carry chain, replaced on 2026-12-25 (below).

### Primitives

| Module               | Cells | Area (µm²) | Delay (ps) | Notes                  |
|----------------------|------:|-----------:|-----------:|------------------------|
| `half_add`           |     3 |       2.66 |      38.80 | XOR + AND              |
| `full_add`           |    13 |       9.04 |      74.40 | 2× half_add structural |
| `reduced_full_add`   |    11 |       9.04 |      74.40 | AND/OR/NOT only        |

### 32-bit Adder Architectures

| Module                        | Family           | Cells | Area (µm²) | Delay (ps) | Area rank | Speed rank |
|-------------------------------|------------------|------:|-----------:|-----------:|:---------:|:----------:|
| `ripple_carry_add`            | Serial carry     |   262 |     184.60 |    1050.14 | 1 (best)  | 7 (worst)  |
| `carry_look_ahead_generator`  | Flat CLA (XOR)   |   165 |     182.48 |    1050.29 | 1 ≈       | 7 ≈        |
| `carry_skip_add`              | Blocked ripple   |   261 |     182.48 |    1050.29 | 1 ≈       | 7 ≈        |
| `carry_save_add`              | Reduced ripple   |   197 |     182.48 |    1050.29 | 1 ≈       | 7 ≈        |
| `brent_kung_add`              | Parallel prefix  |   184 |     195.24 |    1024.82 | 2         | 6          |
| `carry_select_add`            | Dual-chain + mux |   403 |     206.15 |     973.56 | 3         | 5          |
| `kogge_stone_add`             | Parallel prefix  |   267 |     241.79 |     919.48 | 4         | 4          |
| `carry_look_ahead_add`        | Flat CLA (AOI)   |   300 |     254.03 |    1009.59 | 5         | 5 ≈        |
| `block_carry_look_ahead_add`  | Two-level CLA    |   256 |     244.19 |     593.17 | 4 ≈       | 1 (best)   |

**Key observations:**

- `block_carry_look_ahead_add` achieves the **lowest delay (593 ps)** —
  roughly **1.8× faster** than the ripple baseline — through its two-level
  carry structure (intra-block + inter-block CLA), even though it uses more
  cells than the flat ripple adders.
- `ripple_carry_add`, `carry_look_ahead_generator`, `carry_skip_add`, and
  `carry_save_add` all converge to the **same critical path (~1050 ps)**
  because ABC flattens and re-optimises all of them into equivalent AND-OR
  trees at this word width.
- `carry_look_ahead_add` (AND/OR/NOT decomposition) is **slower and larger**
  than `carry_look_ahead_generator` (XOR-based); the extra gate levels from
  the NAND-OR XOR substitution are visible after technology mapping.
- `kogge_stone_add` trades **31% more area** over the ripple baseline for a
  **12% speed improvement** (919 ps vs 1050 ps) — a modest gain at D=32
  because ABC's optimiser partially closes the gap for smaller adders.
- `brent_kung_add` is the **smallest parallel-prefix adder** (184 cells,
  195 µm²) but maps close to ripple speed (1025 ps) at this word width;
  its depth advantage becomes more pronounced at D≥64.
- `carry_select_add` uses the **most cells (403)** — the dual ripple-chain
  per block doubles instantiation cost — but delivers a moderate 973 ps.

### Synthesis Environment

| Item    | Value |
|---------|-------|
| Tool    | Yosys 0.64 (git sha1 8449dd470) |
| ABC     | UC Berkeley ABC 1.01 |
| Library | Nangate45 `NangateOpenCellLibrary_typical.lib` (45 nm) |
| D       | 32 bits |
| Flow    | Legacy standalone Yosys benchmark (removed) |
| Date    | 2026-06-10 |

## UVM Verification Environment

The testbench instantiates **all 9 adder architectures in parallel**, sharing
a single stimulus interface. Every vector exercises every architecture
simultaneously, and the scoreboard checks each independently.

### Architecture Diagram

```mermaid
graph TB
    subgraph UVM Test
        TEST["add_test"] --> ENV["add_environment"]
        ENV --> AGT["add_agent"]
        ENV --> SCB["AddScoreboard"]
        AGT --> SQR["add_sequencer"]
        AGT --> DRV["add_driver"]
        AGT --> MTR["add_monitor"]
        SQR --> DRV
        DRV -- "AnalysisIn" --> SCB
        MTR -- "AnalysisOut" --> SCB
    end
    DRV --> INTF["add_interface"]
    MTR --> INTF
    INTF --> DUT0["ripple_carry_add"]
    INTF --> DUT1["carry_look_ahead_add"]
    INTF --> DUT2["block_carry_look_ahead_add"]
    INTF --> DUT3["carry_skip_add"]
    INTF --> DUT4["carry_save_add"]
    INTF --> DUT5["carry_select_add"]
    INTF --> DUT6["carry_look_ahead_generator"]
    INTF --> DUT7["kogge_stone_add"]
    INTF --> DUT8["brent_kung_add"]
```

### DUTs Under Test

| Index | Architecture              | Module                       |
|-------|---------------------------|------------------------------|
| 0     | Ripple Carry              | `ripple_carry_add`           |
| 1     | Carry Look-Ahead (AND/OR) | `carry_look_ahead_add`       |
| 2     | Block Carry Look-Ahead    | `block_carry_look_ahead_add` |
| 3     | Carry Skip                | `carry_skip_add`             |
| 4     | Carry Save                | `carry_save_add`             |
| 5     | Carry Select              | `carry_select_add`           |
| 6     | Carry Look-Ahead (tree)   | `carry_look_ahead_generator` |
| 7     | Kogge-Stone               | `kogge_stone_add`            |
| 8     | Brent-Kung                | `brent_kung_add`             |

### Sequences

| Sequence              | Type     | Count | Description                                                        |
|-----------------------|----------|-------|--------------------------------------------------------------------|
| `AddDirectedSequence` | Directed | 20    | Hand-crafted boundary/corner vectors: zeros, all-ones, MSB, alternating bits, signed overflow |
| `AddRandomSequence`   | Random   | 1000  | Fully constrained-random `a`, `b`, `ci` (configurable via `cfg.num_tests`) |

### Scoreboard Checks

1. **Correctness** — Computes expected 33-bit unsigned sum (`{1'b0, a} + {1'b0, b} + ci`),
   compares `c[31:0]` and `co` against each architecture's outputs independently.
2. **Per-architecture tracking** — Maintains separate pass/fail counters for all 9 adders.
   A final report in `report_phase` prints a pass/fail summary per architecture.
3. **Functional coverage** — Cross-coverage of operand boundary bins (`0`, `max`, `MSB`, `max_pos`)
   × carry-in for statistical completeness.

### UVM Component Files

| File                                   | Class               | Description                                    |
|----------------------------------------|---------------------|------------------------------------------------|
| `hvl/interface/src/add_interface.sv`    | `add_interface`      | Shared interface: stimulus + 9 DUT output pairs |
| `hvl/config/src/add_config.svh`         | `add_config`         | DUT name, width, test count, capture event     |
| `hvl/sequence_items/src/add_sequence_item.svh` | `add_sequence_item` | `a`, `b`, `ci` stimulus + the nine architectures' `c` and `co` results |
| `hvl/sequence/src/add_sequence.svh`     | `AddDirectedSequence`, `AddRandomSequence` | Directed + random stimulus |
| `hvl/sequencer/src/add_sequencer.svh`   | `add_sequencer`      | Standard sequencer typedef                     |
| `hvl/driver/src/add_driver.svh`         | `add_driver`         | Drives stimulus, triggers capture event        |
| `hvl/monitor/src/add_monitor.svh`       | `add_monitor`        | Captures all 9 DUT outputs after propagation   |
| `hvl/agent/src/add_agent.svh`           | `add_agent`          | Encapsulates sequencer / driver / monitor      |
| `hvl/score_board/src/add_score_board.svh` | `AddScoreboard`     | Per-architecture checking + coverage           |
| `hvl/environment/src/add_environment.svh` | `add_environment`  | Wires agent ↔ scoreboard                       |
| `hvl/test/src/add_test.svh`             | `add_test`           | Runs directed then random sequences            |
| `hvl/add_hdl_pkg.sv`                    | `add_hdl_pkg`        | Package with dependency-ordered includes       |
| `hvl/add_tb.sv`                        | `add_tb`            | Top-level: 9 DUT instances + UVM entry point   |

## File Listing

```
add/
├── hdl/
│   ├── add.sv                             ← Top-level wrapper (TOP parameter)
│   ├── block_carry_look_ahead_add.sv      ← Two-level blocked CLA
│   ├── brent_kung_add.sv                  ← Brent-Kung parallel prefix ✦ New
│   ├── carry_look_ahead_add.sv            ← Flat CLA (AND/OR/NOT gates)
│   ├── carry_look_ahead_generator.sv      ← CLA tree of four-way groups
│   ├── carry_save_add.sv                  ← Ripple using reduced_full_add
│   ├── carry_select_add.sv                ← Dual-adder blocks + mux
│   ├── carry_skip_add.sv                  ← Blocked ripple + skip bypass
│   ├── full_add.sv                        ← 1-bit full adder (2× half_add)
│   ├── half_add.sv                        ← 1-bit half adder (gates)
│   ├── kogge_stone_add.sv                 ← Kogge-Stone parallel prefix ✦ New
│   ├── reduced_full_add.sv                ← 1-bit full adder (AND/OR/NOT only)
│   └── ripple_carry_add.sv                ← Ripple carry (full_add chain)
├── hvl/
│   ├── interface/src/add_interface.sv      ← Shared stimulus + output interface
│   ├── config/src/add_config.svh           ← UVM configuration object
│   ├── sequence_items/src/add_sequence_item.svh ← Sequence item
│   ├── sequence/src/add_sequence.svh       ← Directed + random sequences
│   ├── sequencer/src/add_sequencer.svh     ← Sequencer typedef
│   ├── driver/src/add_driver.svh           ← UVM driver
│   ├── monitor/src/add_monitor.svh         ← UVM monitor (all 7 DUT outputs)
│   ├── agent/src/add_agent.svh             ← UVM agent
│   ├── score_board/src/add_score_board.svh   ← Per-architecture scoreboard
│   ├── environment/src/add_environment.svh ← UVM environment
│   ├── test/src/add_test.svh               ← UVM test
│   ├── c_model/                            ← DPI-C reference model
│   ├── add_hdl_pkg.sv                      ← UVM package (compile 2nd)
│   └── add_tb.sv                          ← UVM testbench top (compile 3rd)
├── doc/
├── inc/
│   └── add_filelist.mk                   ← Build file list
├── Makefile
└── README.md                              ← This file
```

## Adder Architecture Diagrams

### Ripple Carry Adder

```
  a[0] b[0]    a[1] b[1]    a[2] b[2]         a[D-1] b[D-1]
   │    │       │    │       │    │               │      │
   ▼    ▼       ▼    ▼       ▼    ▼               ▼      ▼
 ┌────────┐   ┌────────┐   ┌────────┐         ┌────────┐
 │full_add │──▶│full_add │──▶│full_add │──▶ ··· ──▶│full_add │──▶ co
 └───┬────┘   └───┬────┘   └───┬────┘         └───┬────┘
ci──▶│            │            │                   │
     ▼            ▼            ▼                   ▼
   c[0]         c[1]         c[2]               c[D-1]
```

### Carry Skip Adder (B=4)

```
 ┌─────── Block 0 ────────┐  ┌─────── Block 1 ────────┐
 │ FA─FA─FA─FA  (ripple)  │  │ FA─FA─FA─FA  (ripple)  │  ···
 │    p[3:0]              │  │    p[7:4]              │
 │      │                 │  │      │                 │
 │   ┌──▼──┐              │  │   ┌──▼──┐              │
 │   │ &p  │─── skip? ────┼──│   │ &p  │─── skip? ────┼──▶ ···
 │   └─────┘              │  │   └─────┘              │
 └────────────────────────┘  └────────────────────────┘
ci ─────────────────────────────────────────────────────▶
```

### Carry Select Adder (B=4)

```
 ┌─────────── Block ──────────────┐
 │  ┌─ Adder (ci=0) ──▶ sum_0 ─┐ │
 │  │                           │ │
 │  │  ┌─ Adder (ci=1) ──▶ sum_1 ┤ │
 │  │  │                       │ │
 │  │  │    ┌─────┐            │ │
 │  └──│───▶│ MUX │◀── cin ────┘ │
 │     └───▶│     │──▶ c, cout   │
 │          └─────┘              │
 └───────────────────────────────┘
```

### Block Carry Look-Ahead Adder (B=4)

```
 Level 2 (inter-block CLA):
   cin ──▶ C[0] = G[0]|(P[0]&cin) ──▶ C[1] = G[1]|(P[1]&C[0]) ──▶ ··· ──▶ co

 Level 1 (intra-block CLA, each block):
   block_carry[k] ──▶ carry[j+1] = g[j] | (p[j] & carry[j]) ──▶ c[j] = p[j] ^ carry[j]
```
