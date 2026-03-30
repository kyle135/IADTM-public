# Fixed-Point Adder IP

> **Unit:** `Math / fixed_point / add`
> **License:** Creative Commons Attribution 4.0 International
> **Author:** Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)

## Overview

Parameterised D-bit binary adder with selectable micro-architecture.
The top-level wrapper **`add.sv`** uses a `TOP` string parameter to choose
which implementation is elaborated at compile time.

## Module Hierarchy

```
add  (TOP parameter selects one of the following)
├── ripple_carry_add           ← chain of full_add cells, O(D) delay
│   └── full_add              ← two half_add instances
│       └── half_add          ← AND / OR / NOT gate-level XOR + AND
├── carry_look_ahead_add        ← flat CLA, AND/OR/NOT decomposition
├── block_carry_look_ahead_add   ← two-level CLA (intra-block + inter-block)
├── carry_skip_add             ← blocked ripple + bypass mux, O(√D)
│   └── full_add
├── carry_save_add             ← ripple chain of reduced_full_add cells
│   └── reduced_full_add       ← AND/OR/NOT-only 1-bit full adder
└── carry_select_add           ← dual-adder blocks + carry-select mux
    └── full_add

Standalone (not selectable via add wrapper):
├── carry_look_ahead_generator  ← XOR-based flat CLA (alternative to carry_look_ahead_add)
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

> ¹ `signed_unsigned` is only used by `ripple_carry_add`. All other
> topologies always output raw (unsigned) carry-out on `co`.

## Parameters

| Parameter | Type    | Default              | Description                          |
|-----------|---------|----------------------|--------------------------------------|
| `D`       | integer | 32                   | Datapath width in bits               |
| `TOP`     | string  | `"ripple_carry_add"`   | Selects adder micro-architecture     |
| `B`       | integer | 4  ²                  | Block size (Skip / Select / BlockCLA)|

> ² `B` is exposed on `carry_skip_add`, `carry_select_add`, and
> `block_carry_look_ahead_add`, but **not** on the `add` wrapper (it uses the
> sub-module default of 4).

## Implementation Summary

| File                       | Style       | Delay   | Area       | Status |
|----------------------------|-------------|---------|------------|--------|
| `half_add.sv`               | Gate-level  | O(1)    | 5 gates    | ✅ OK  |
| `full_add.sv`               | Structural  | O(1)    | 9 gates    | ✅ OK  |
| `reduced_full_add.sv`        | Gate-level  | O(1)    | 8 gates    | ✅ Fixed |
| `ripple_carry_add.sv`        | Structural  | O(D)    | 9D gates   | ✅ Fixed |
| `carry_look_ahead_add.sv`     | Dataflow    | O(D) ³  | ~8D gates  | ✅ Fixed |
| `carry_look_ahead_generator.sv`| Dataflow   | O(D) ³  | ~5D gates  | ✅ Impl |
| `block_carry_look_ahead_add.sv`| Structural  | O(B+D/B)| ~6D gates  | ✅ New  |
| `carry_skip_add.sv`          | Structural  | O(√D)   | ~10D gates | ✅ Impl |
| `carry_save_add.sv`          | Structural  | O(D)    | 8D gates   | ✅ Impl |
| `carry_select_add.sv`        | Structural  | O(D/B+B)| ~18D gates | ✅ Impl |
| `add.sv`                   | Wrapper     | —       | —          | ✅ Fixed |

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

## UVM Verification Environment

The testbench instantiates **all 7 adder architectures in parallel**, sharing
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
```

### DUTs Under Test

| Index | Architecture              | Module                    |
|-------|---------------------------|---------------------------|
| 0     | Ripple Carry              | `ripple_carry_add`          |
| 1     | Carry Look-Ahead (AND/OR) | `carry_look_ahead_add`       |
| 2     | Block Carry Look-Ahead    | `block_carry_look_ahead_add`  |
| 3     | Carry Skip                | `carry_skip_add`            |
| 4     | Carry Save                | `carry_save_add`            |
| 5     | Carry Select              | `carry_select_add`          |
| 6     | Carry Look-Ahead (XOR)    | `carry_look_ahead_generator` |

### Sequences

| Sequence              | Type     | Count | Description                                                        |
|-----------------------|----------|-------|--------------------------------------------------------------------|
| `AddDirectedSequence` | Directed | 20    | Hand-crafted boundary/corner vectors: zeros, all-ones, MSB, alternating bits, signed overflow |
| `AddRandomSequence`   | Random   | 1000  | Fully constrained-random `a`, `b`, `ci` (configurable via `cfg.num_tests`) |

### Scoreboard Checks

1. **Correctness** — Computes expected 33-bit unsigned sum (`{1'b0, a} + {1'b0, b} + ci`),
   compares `c[31:0]` and `co` against each architecture's outputs independently.
2. **Per-architecture tracking** — Maintains separate pass/fail counters for all 7 adders.
   A final report in `report_phase` prints a pass/fail summary per architecture.
3. **Functional coverage** — Cross-coverage of operand boundary bins (`0`, `max`, `MSB`, `max_pos`)
   × carry-in for statistical completeness.

### UVM Component Files

| File                                   | Class               | Description                                    |
|----------------------------------------|---------------------|------------------------------------------------|
| `hvl/Interface/src/add_interface.sv`    | `add_interface`      | Shared interface: stimulus + 7 DUT output pairs |
| `hvl/Config/src/add_config.svh`         | `add_config`         | DUT name, width, test count, capture event     |
| `hvl/SequenceItems/src/add_sequence_item.svh` | `add_sequence_item` | `a`, `b`, `ci` stimulus + `c[7]`, `co[7]` results |
| `hvl/Sequence/src/add_sequence.svh`     | `AddDirectedSequence`, `AddRandomSequence` | Directed + random stimulus |
| `hvl/Sequencer/src/add_sequencer.svh`   | `add_sequencer`      | Standard sequencer typedef                     |
| `hvl/Driver/src/add_driver.svh`         | `add_driver`         | Drives stimulus, triggers capture event        |
| `hvl/Monitor/src/add_monitor.svh`       | `add_monitor`        | Captures all 7 DUT outputs after propagation   |
| `hvl/Agent/src/add_agent.svh`           | `add_agent`          | Encapsulates sequencer / driver / monitor      |
| `hvl/ScoreBoard/src/add_score_board.svh` | `AddScoreboard`     | Per-architecture checking + coverage           |
| `hvl/Environment/src/add_environment.svh` | `add_environment`  | Wires agent ↔ scoreboard                       |
| `hvl/Test/src/add_test.svh`             | `add_test`           | Runs directed then random sequences            |
| `hvl/add_hdl_pkg.sv`                    | `add_hdl_pkg`        | Package with dependency-ordered includes       |
| `hvl/add_tb.sv`                        | `add_tb`            | Top-level: 7 DUT instances + UVM entry point   |

## File Listing

```
add/
├── hdl/
│   ├── add.sv                             ← Top-level wrapper (TOP parameter)
│   ├── block_carry_look_ahead_add.sv          ← Two-level blocked CLA
│   ├── carry_look_ahead_add.sv               ← Flat CLA (AND/OR/NOT gates)
│   ├── carry_look_ahead_generator.sv         ← Flat CLA (XOR-based)
│   ├── carry_save_add.sv                    ← Ripple using reduced_full_add
│   ├── carry_select_add.sv                  ← Dual-adder blocks + mux
│   ├── carry_skip_add.sv                    ← Blocked ripple + skip bypass
│   ├── full_add.sv                         ← 1-bit full adder (2× half_add)
│   ├── half_add.sv                         ← 1-bit half adder (gates)
│   ├── reduced_full_add.sv                  ← 1-bit full adder (AND/OR/NOT only)
│   └── ripple_carry_add.sv                  ← Ripple carry (full_add chain)
├── hvl/
│   ├── Interface/src/add_interface.sv      ← Shared stimulus + output interface
│   ├── Config/src/add_config.svh           ← UVM configuration object
│   ├── SequenceItems/src/add_sequence_item.svh ← Sequence item
│   ├── Sequence/src/add_sequence.svh       ← Directed + random sequences
│   ├── Sequencer/src/add_sequencer.svh     ← Sequencer typedef
│   ├── Driver/src/add_driver.svh           ← UVM driver
│   ├── Monitor/src/add_monitor.svh         ← UVM monitor (all 7 DUT outputs)
│   ├── Agent/src/add_agent.svh             ← UVM agent
│   ├── ScoreBoard/src/add_score_board.svh   ← Per-architecture scoreboard
│   ├── Environment/src/add_environment.svh ← UVM environment
│   ├── Test/src/add_test.svh               ← UVM test
│   ├── CModel/                            ← DPI-C reference model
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

