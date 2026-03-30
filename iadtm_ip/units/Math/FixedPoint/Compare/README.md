# compare — Fixed-Point Comparator IP

## Overview

The **compare** module is a parameterized, purely combinational D-bit comparator that supports both **unsigned** and **signed** (two's-complement) comparison modes. It produces three mutually-exclusive output flags: `gt` (greater-than), `eq` (equal), and `lt` (less-than).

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

The module performs a simple data-flow comparison using SystemVerilog's `$signed()` cast:

- **Unsigned mode** (`signed_unsigned = 0`): Operands are compared as unsigned integers.
- **Signed mode** (`signed_unsigned = 1`): Operands are cast to signed and compared using two's-complement arithmetic.

Exactly one of `gt`, `eq`, or `lt` is asserted at any time (mutual exclusivity).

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

## Directory Structure

```
compare/
├── hdl/
│   └── compare.sv                     # RTL source
├── hvl/
│   ├── Agent/src/compare_agent.svh
│   ├── Config/src/compare_config.svh
│   ├── CModel/
│   │   ├── compare.c                  # DPI-C model (stub)
│   │   ├── compare.h                  # C reference model
│   │   └── compare_u32.h             # Inline C reference model
│   ├── Driver/src/compare_driver.svh
│   ├── Environment/src/compare_environment.svh
│   ├── Interface/src/compare_interface.sv
│   ├── Monitor/src/compare_monitor.svh
│   ├── ScoreBoard/src/compare_score_board.svh
│   ├── Sequence/src/compare_sequence.svh
│   ├── SequenceItems/src/compare_sequence_item.svh
│   ├── Sequencer/src/compare_sequencer.svh
│   ├── Test/src/compare_test.svh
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
make simulate TOP=compare
```

## Bugs Found & Fixed

| # | File        | Issue                               | Fix Applied                          |
|---|-------------|-------------------------------------|--------------------------------------|
| 1 | compare.sv  | Unused `S = $clog2(D)` parameter    | Removed unused parameter             |
| 2 | compare.sv  | Missing header documentation        | Added comprehensive module header     |
| 3 | compare_tb.sv | Imported wrong DPI functions (`SignedDivide_32`/`UnsignedDivide_32`) | Replaced with UVM testbench |
| 4 | compare_tb.sv | Never tested signed comparison mode | UVM sequences cover both modes       |

## License

Creative Commons Attribution 4.0 International — Kyle D. Gilsdorf
