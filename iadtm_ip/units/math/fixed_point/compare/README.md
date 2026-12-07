# compare — Fixed-Point Comparator IP

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

## Overview

The **compare** module is a parameterized, purely combinational D-bit comparator with selectable micro-architecture. It supports both **unsigned** and **signed** (two's-complement) comparison modes, producing three mutually-exclusive output flags: `gt` (greater-than), `eq` (equal), and `lt` (less-than).

The top-level `compare.sv` wrapper uses a `TOP` string parameter to choose which implementation is elaborated:
- **`behavioral`** — SystemVerilog relational operators (`>`, `==`, `<`); tool-dependent synthesis
- **`subtraction`** — Structural: computes `a − b` using `block_carry_look_ahead_add`, inspects carry/overflow  
- **`parallel_prefix`** ⭐ **DEFAULT** — O(log₂ D) Kogge-Stone-style prefix tree; fastest per synthesis (288 ps @ D=32)

## Block Diagram

```mermaid
graph LR
    A["a [D-1:0]"] --> CMP["compare<br/>D-bit Comparator"]
    B["b [D-1:0]"] --> CMP
    SU["signed_unsigned"] --> CMP
    CMP --> GT["gt"]
    CMP --> EQ["eq"]
    CMP --> LT["lt"]
```

## Parameters

| Parameter | Type | Default | Description              |
|-----------|------|---------|--------------------------|
| `D`       | int  | 32      | Input operand width (bits) |
| `TOP`     | string | `"parallel_prefix"` | Architecture: `"behavioral"`, `"subtraction"` or `"parallel_prefix"` |

## Ports

| Port             | Direction | Width   | Description                                      |
|------------------|-----------|---------|--------------------------------------------------|
| `a`              | Input     | `D`     | First input operand                              |
| `b`              | Input     | `D`     | Second input operand                             |
| `signed_unsigned`| Input     | 1       | Mode select: `0` = unsigned, `1` = signed       |
| `gt`             | Output    | 1       | Asserted when `a > b`                            |
| `eq`             | Output    | 1       | Asserted when `a == b`                           |
| `lt`             | Output    | 1       | Asserted when `a < b`                            |

## Functional Description

All three architectures implement the same logic:
- **Unsigned mode** (`signed_unsigned = 0`): Operands are compared as unsigned integers.
- **Signed mode** (`signed_unsigned = 1`): Operands are cast to signed (two's-complement) and compared.
- Exactly one of `gt`, `eq`, or `lt` is asserted at any time (mutual exclusivity).

### Architecture Details

**behavioral_compare**: Uses SystemVerilog relational operators. Synthesis tool decides whether to implement via subtraction, prefix tree, or other technique. Area and timing depend on Yosys + ABC optimization passes.

**subtraction_compare**: Computes `diff = a − b` using the block_carry_look_ahead_add module (same fast adder used for arithmetic). Result flags depend on carry-out (unsigned) and overflow (signed). Useful for ALU designs where the subtract unit is already present.

**parallel_prefix_compare**: Implements a Kogge-Stone-style parallel-prefix tree over bit-level generate/equal primitives, scanning MSB-to-LSB. Achieves O(log₂ D) combinational depth. Signed mode works by flipping both MSBs before comparison (maps two's-complement ordering to unsigned).

## UVM Verification Environment

The testbench follows the standard IADTM UVM architecture:

```mermaid
graph TB
    subgraph UVM Test
        TEST["compare_test"] --> ENV["compare_environment"]
        ENV --> AGT["compare_agent"]
        ENV --> SCB["compare_score_board"]
        AGT --> SQR["compare_sequencer"]
        AGT --> DRV["compare_driver"]
        AGT --> MTR["compare_monitor"]
        SQR --> DRV
        DRV -- "in_ap" --> SCB
        MTR -- "out_ap" --> SCB
    end
    DRV --> INTF["compare_interface"]
    MTR --> INTF
    INTF --> DUT["compare DUT"]
```

### Sequences

| Sequence                    | Type     | Description                                                       |
|-----------------------------|----------|-------------------------------------------------------------------|
| `CompareDirectedSequence`   | Directed | 22 hand-crafted vectors covering boundary values, equal operands, signed/unsigned corners |
| `CompareRandomSequence`     | Random   | Configurable count (default 1000) of constrained-random stimuli   |

### Scoreboard Checks

1. **Correctness** — Expected `gt`/`eq`/`lt` computed using SV arithmetic with `$signed()` casts, compared to DUT outputs.
2. **Mutual exclusivity** — Verifies exactly one of the three flags is asserted per stimulus.
3. **Functional coverage** — Cross-coverage of `signed_unsigned` mode × comparison result, plus boundary bins for operand values.

## Historical Yosys Synthesis Results

All modules synthesised with **Yosys 0.64** targeting the **Nangate45 45 nm**
open-source standard-cell library (`NangateOpenCellLibrary_typical.lib`).
Technology mapping performed by ABC (`strash → dc2 → map → topo → stime`).
D = 32 bits. No clock constraint applied — delay is the combinational
arrival time at the worst output pin.

These legacy Nangate45 measurements predate the shared LibreLane flow and are
retained for historical comparison only.

| Architecture           | Cells | Area (µm²) | Delay (ps) | Key Feature |
|------------------------|------:|-----------:|-----------:|-------------|
| `behavioral_compare`   |   152 |     133.00 |     322.42 | Tool synthesis (operator-based) |
| `parallel_prefix_compare` |   148 |     136.19 |    **288.27** | **O(log₂ D) parallel prefix** |
| `subtraction_compare`  |   299 |     269.72 |     651.12 | Adder-based (wider, slower) |

**Key observations:**

- **`parallel_prefix_compare` wins on latency** — 10.5% faster than behavioral (288 vs 322 ps) and **2.3× faster** than subtraction (288 vs 651 ps).
- **`parallel_prefix_compare` ties behavioral on area** — nearly identical cell count (148 vs 152) despite explicit prefix-tree structure, thanks to ABC's optimisation.
- **`subtraction_compare` trades speed for potential ALU integration** — if your datapath already has a fast subtract unit, reusing it for comparison could save design effort, but single-purpose comparators are faster.
- **`behavioral_compare` is a middle ground** — tool-dependent synthesis leaves implementation opaque, but area/timing are reasonable for a general-purpose comparator.

### Synthesis Environment

| Item    | Value |
|---------|-------|
| Tool    | Yosys 0.64 (git sha1 8449dd470) |
| ABC     | UC Berkeley ABC 1.01 |
| Library | Nangate45 `NangateOpenCellLibrary_typical.lib` (45 nm) |
| D       | 32 bits |
| Flow    | Legacy standalone Yosys benchmark (removed) |
| Date    | 2026-06-10 |

## Directory Structure

```
compare/
├── hdl/
│   ├── behavioral_compare.sv          # Synthesis operator-based
│   ├── parallel_prefix_compare.sv     # Kogge-Stone prefix tree (fastest) ⭐ RECOMMENDED
│   ├── subtraction_compare.sv         # Adder-based (ALU-friendly)
│   └── compare.sv                     # Wrapper (TOP parameter selector)
├── hvl/
│   ├── agent/src/compare_agent.svh
│   ├── config/src/compare_config.svh
│   ├── c_model/
│   │   ├── compare.c                  # DPI-C model (stub)
│   │   ├── compare.h                  # C reference model
│   │   └── compare_u32.h             # Inline C reference model
│   ├── driver/src/compare_driver.svh
│   ├── environment/src/compare_environment.svh
│   ├── interface/src/compare_interface.sv
│   ├── monitor/src/compare_monitor.svh
│   ├── score_board/src/compare_score_board.svh
│   ├── sequence/src/compare_sequence.svh
│   ├── sequence_items/src/compare_sequence_item.svh
│   ├── sequencer/src/compare_sequencer.svh
│   ├── test/src/compare_test.svh
│   ├── compare_hdl_pkg.sv              # UVM package (compile 2nd)
│   └── compare_tb.sv                  # UVM testbench top (compile 3rd)
├── inc/
│   └── compare_filelist.mk           # Build file list
├── Makefile
└── README.md                          # This file
```

## Build

```bash
# From the compare directory:
make verilator_all
```

## Bugs Found & Fixed

| # | File        | Issue                               | Fix Applied                          | Status |
|---|-------------|-------------------------------------|--------------------------------------|--------|
| 1 | compare.sv  | Unused `S = $clog2(D)` parameter    | Removed unused parameter             | ✅ |
| 2 | compare.sv  | Missing header documentation        | Added comprehensive module header     | ✅ |
| 3 | compare_tb.sv | Imported wrong DPI functions (`SignedDivide_32`/`UnsignedDivide_32`) | Replaced with UVM testbench | ✅ |
| 4 | compare_tb.sv | Never tested signed comparison mode | UVM sequences cover both modes       | ✅ |
| 5 | parallel_prefix_compare.sv | Operand priority inverted in prefix combine operator | Corrected operand order from `G[i] \| (E[i] & G[i+d])` to `G[i+d] \| (E[i+d] & G[i])` across all stages | ✅ (2026-06-10) |

## Implementation Status

**Completed (2026-06-10):**
- ✅ `behavioral_compare.sv` — Reference implementation using SV operators
- ✅ `subtraction_compare.sv` — Structural design reusing block_carry_look_ahead_add
- ✅ `parallel_prefix_compare.sv` — Kogge-Stone prefix tree with bug fix applied
- ✅ `compare.sv` wrapper — TOP parameter selector (default: "parallel_prefix")
- ✅ `fixed_point_compare.sv` — Integration wrapper with TOP propagation
- ✅ `compare_sim_tb.sv` — Comprehensive testbench: 27 directed + 2000 random vectors, all 3 architectures passing
- Legacy Nangate45 synthesis results retained for historical comparison

## License

Creative Commons Attribution 4.0 International — Kyle D. Gilsdorf
