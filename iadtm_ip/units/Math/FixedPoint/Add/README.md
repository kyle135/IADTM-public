# Fixed-Point Adder IP

> **Unit:** `Math / FixedPoint / Add`
> **License:** Creative Commons Attribution 4.0 International
> **Author:** Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)

## Overview

Parameterised D-bit binary adder with selectable micro-architecture.
The top-level wrapper **`Add.sv`** uses a `TOP` string parameter to choose
which implementation is elaborated at compile time.

## Module Hierarchy

```
Add  (TOP parameter selects one of the following)
├── RippleCarryAdd           ← chain of FullAdd cells, O(D) delay
│   └── FullAdd              ← two HalfAdd instances
│       └── HalfAdd          ← AND / OR / NOT gate-level XOR + AND
├── CarryLookAheadAdd        ← flat CLA, AND/OR/NOT decomposition
├── BlockCarryLookAheadAdd   ← two-level CLA (intra-block + inter-block)
├── CarrySkipAdd             ← blocked ripple + bypass mux, O(√D)
│   └── FullAdd
├── CarrySaveAdd             ← ripple chain of ReducedFullAdd cells
│   └── ReducedFullAdd       ← AND/OR/NOT-only 1-bit full adder
└── CarrySelectAdd           ← dual-adder blocks + carry-select mux
    └── FullAdd

Standalone (not selectable via Add wrapper):
├── CarryLookAheadGenerator  ← XOR-based flat CLA (alternative to CarryLookAheadAdd)
├── ReducedFullAdd           ← AND/OR/NOT 1-bit full adder (used by CarrySaveAdd)
├── FullAdd                  ← XOR-based 1-bit full adder (used by RCA, Skip, Select)
└── HalfAdd                  ← 1-bit half adder
```

## Port Interface (Add wrapper)

| Port             | Dir | Width | Description                     |
|------------------|-----|-------|---------------------------------|
| `a`              | I   | D     | Operand A                       |
| `b`              | I   | D     | Operand B                       |
| `ci`             | I   | 1     | Carry-in                        |
| `signed_unsigned`| I   | 1     | 0 = unsigned, 1 = signed ¹      |
| `c`              | O   | D     | Sum result                      |
| `co`             | O   | 1     | Carry-out / overflow ¹          |

> ¹ `signed_unsigned` is only used by `RippleCarryAdd`. All other
> topologies always output raw (unsigned) carry-out on `co`.

## Parameters

| Parameter | Type    | Default              | Description                          |
|-----------|---------|----------------------|--------------------------------------|
| `D`       | integer | 32                   | Datapath width in bits               |
| `TOP`     | string  | `"RippleCarryAdd"`   | Selects adder micro-architecture     |
| `B`       | integer | 4  ²                  | Block size (Skip / Select / BlockCLA)|

> ² `B` is exposed on `CarrySkipAdd`, `CarrySelectAdd`, and
> `BlockCarryLookAheadAdd`, but **not** on the `Add` wrapper (it uses the
> sub-module default of 4).

## Implementation Summary

| File                       | Style       | Delay   | Area       | Status |
|----------------------------|-------------|---------|------------|--------|
| `HalfAdd.sv`               | Gate-level  | O(1)    | 5 gates    | ✅ OK  |
| `FullAdd.sv`               | Structural  | O(1)    | 9 gates    | ✅ OK  |
| `ReducedFullAdd.sv`        | Gate-level  | O(1)    | 8 gates    | ✅ Fixed |
| `RippleCarryAdd.sv`        | Structural  | O(D)    | 9D gates   | ✅ Fixed |
| `CarryLookAheadAdd.sv`     | Dataflow    | O(D) ³  | ~8D gates  | ✅ Fixed |
| `CarryLookAheadGenerator.sv`| Dataflow   | O(D) ³  | ~5D gates  | ✅ Impl |
| `BlockCarryLookAheadAdd.sv`| Structural  | O(B+D/B)| ~6D gates  | ✅ New  |
| `CarrySkipAdd.sv`          | Structural  | O(√D)   | ~10D gates | ✅ Impl |
| `CarrySaveAdd.sv`          | Structural  | O(D)    | 8D gates   | ✅ Impl |
| `CarrySelectAdd.sv`        | Structural  | O(D/B+B)| ~18D gates | ✅ Impl |
| `Add.sv`                   | Wrapper     | —       | —          | ✅ Fixed |

> ³ The RTL expresses CLA as `carry[i+1] = g[i] | (p[i] & carry[i])` —
> a cascaded chain. Synthesis tools may expand this into true O(log D)
> look-ahead depending on optimisation settings.

## Bugs Fixed (2026-02-25)

| # | Module              | Severity | Description                                      |
|---|---------------------|----------|--------------------------------------------------|
| 1 | `ReducedFullAdd`    | Critical | `co` output was never assigned — always X.        |
| 2 | `RippleCarryAdd`    | Critical | Signed overflow used `32'h80000000` — broke for D≠32. Now uses `a[D-1]`/`c[D-1]` comparison. |
| 3 | `CarryLookAheadAdd` | Cosmetic | Variable `cx_xor_gn_and_p` renamed to `cx_or_gn_and_p` (it performs OR, not XOR). |
| 4 | `CarrySaveAdd`      | Critical | Was empty stub — outputs X. Now implemented.      |
| 5 | `CarrySkipAdd`      | Critical | Was empty stub — outputs X. Now implemented.      |
| 6 | `CarrySelectAdd`    | Critical | Was empty stub — outputs X. Now implemented.      |
| 7 | `CarryLookAheadGenerator` | Critical | Was empty stub — outputs X. Now implemented. |
| 8 | `BlockCarryLookAheadAdd`  | Critical | Module referenced in `Add.sv` but file did not exist. Created. |

## UVM Verification Environment

The testbench instantiates **all 7 adder architectures in parallel**, sharing
a single stimulus interface. Every vector exercises every architecture
simultaneously, and the scoreboard checks each independently.

### Architecture Diagram

```mermaid
graph TB
    subgraph UVM Test
        TEST["AddTest"] --> ENV["AddEnvironment"]
        ENV --> AGT["AddAgent"]
        ENV --> SCB["AddScoreboard"]
        AGT --> SQR["AddSequencer"]
        AGT --> DRV["AddDriver"]
        AGT --> MTR["AddMonitor"]
        SQR --> DRV
        DRV -- "AnalysisIn" --> SCB
        MTR -- "AnalysisOut" --> SCB
    end
    DRV --> INTF["AddInterface"]
    MTR --> INTF
    INTF --> DUT0["RippleCarryAdd"]
    INTF --> DUT1["CarryLookAheadAdd"]
    INTF --> DUT2["BlockCarryLookAheadAdd"]
    INTF --> DUT3["CarrySkipAdd"]
    INTF --> DUT4["CarrySaveAdd"]
    INTF --> DUT5["CarrySelectAdd"]
    INTF --> DUT6["CarryLookAheadGenerator"]
```

### DUTs Under Test

| Index | Architecture              | Module                    |
|-------|---------------------------|---------------------------|
| 0     | Ripple Carry              | `RippleCarryAdd`          |
| 1     | Carry Look-Ahead (AND/OR) | `CarryLookAheadAdd`       |
| 2     | Block Carry Look-Ahead    | `BlockCarryLookAheadAdd`  |
| 3     | Carry Skip                | `CarrySkipAdd`            |
| 4     | Carry Save                | `CarrySaveAdd`            |
| 5     | Carry Select              | `CarrySelectAdd`          |
| 6     | Carry Look-Ahead (XOR)    | `CarryLookAheadGenerator` |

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
| `hvl/Interface/src/AddInterface.sv`    | `AddInterface`      | Shared interface: stimulus + 7 DUT output pairs |
| `hvl/Config/src/AddConfig.svh`         | `AddConfig`         | DUT name, width, test count, capture event     |
| `hvl/SequenceItems/src/AddSequenceItem.svh` | `AddSequenceItem` | `a`, `b`, `ci` stimulus + `c[7]`, `co[7]` results |
| `hvl/Sequence/src/AddSequence.svh`     | `AddDirectedSequence`, `AddRandomSequence` | Directed + random stimulus |
| `hvl/Sequencer/src/AddSequencer.svh`   | `AddSequencer`      | Standard sequencer typedef                     |
| `hvl/Driver/src/AddDriver.svh`         | `AddDriver`         | Drives stimulus, triggers capture event        |
| `hvl/Monitor/src/AddMonitor.svh`       | `AddMonitor`        | Captures all 7 DUT outputs after propagation   |
| `hvl/Agent/src/AddAgent.svh`           | `AddAgent`          | Encapsulates sequencer / driver / monitor      |
| `hvl/ScoreBoard/src/AddScoreBoard.svh` | `AddScoreboard`     | Per-architecture checking + coverage           |
| `hvl/Environment/src/AddEnvironment.svh` | `AddEnvironment`  | Wires agent ↔ scoreboard                       |
| `hvl/Test/src/AddTest.svh`             | `AddTest`           | Runs directed then random sequences            |
| `hvl/AddHDL_pkg.sv`                    | `AddHDL_pkg`        | Package with dependency-ordered includes       |
| `hvl/Add_tb.sv`                        | `Add_tb`            | Top-level: 7 DUT instances + UVM entry point   |

## File Listing

```
Add/
├── hdl/
│   ├── Add.sv                             ← Top-level wrapper (TOP parameter)
│   ├── BlockCarryLookAheadAdd.sv          ← Two-level blocked CLA
│   ├── CarryLookAheadAdd.sv               ← Flat CLA (AND/OR/NOT gates)
│   ├── CarryLookAheadGenerator.sv         ← Flat CLA (XOR-based)
│   ├── CarrySaveAdd.sv                    ← Ripple using ReducedFullAdd
│   ├── CarrySelectAdd.sv                  ← Dual-adder blocks + mux
│   ├── CarrySkipAdd.sv                    ← Blocked ripple + skip bypass
│   ├── FullAdd.sv                         ← 1-bit full adder (2× HalfAdd)
│   ├── HalfAdd.sv                         ← 1-bit half adder (gates)
│   ├── ReducedFullAdd.sv                  ← 1-bit full adder (AND/OR/NOT only)
│   └── RippleCarryAdd.sv                  ← Ripple carry (FullAdd chain)
├── hvl/
│   ├── Interface/src/AddInterface.sv      ← Shared stimulus + output interface
│   ├── Config/src/AddConfig.svh           ← UVM configuration object
│   ├── SequenceItems/src/AddSequenceItem.svh ← Sequence item
│   ├── Sequence/src/AddSequence.svh       ← Directed + random sequences
│   ├── Sequencer/src/AddSequencer.svh     ← Sequencer typedef
│   ├── Driver/src/AddDriver.svh           ← UVM driver
│   ├── Monitor/src/AddMonitor.svh         ← UVM monitor (all 7 DUT outputs)
│   ├── Agent/src/AddAgent.svh             ← UVM agent
│   ├── ScoreBoard/src/AddScoreBoard.svh   ← Per-architecture scoreboard
│   ├── Environment/src/AddEnvironment.svh ← UVM environment
│   ├── Test/src/AddTest.svh               ← UVM test
│   ├── CModel/                            ← DPI-C reference model
│   ├── AddHDL_pkg.sv                      ← UVM package (compile 2nd)
│   └── Add_tb.sv                          ← UVM testbench top (compile 3rd)
├── doc/
├── inc/
│   └── Add_filelist.mk                   ← Build file list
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
 │FullAdd │──▶│FullAdd │──▶│FullAdd │──▶ ··· ──▶│FullAdd │──▶ co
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

