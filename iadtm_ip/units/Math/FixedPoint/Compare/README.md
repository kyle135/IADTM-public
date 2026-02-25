# Compare — Fixed-Point Comparator IP

## Overview

The **Compare** module is a parameterized, purely combinational D-bit comparator that supports both **unsigned** and **signed** (two's-complement) comparison modes. It produces three mutually-exclusive output flags: `gt` (greater-than), `eq` (equal), and `lt` (less-than).

## Block Diagram

```mermaid
graph LR
    A["a [D-1:0]"] --> CMP["Compare<br/>D-bit Comparator"]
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
        TEST["CompareTest"] --> ENV["CompareEnvironment"]
        ENV --> AGT["CompareAgent"]
        ENV --> SCB["CompareScoreBoard"]
        AGT --> SQR["CompareSequencer"]
        AGT --> DRV["CompareDriver"]
        AGT --> MTR["CompareMonitor"]
        SQR --> DRV
        DRV -- "in_ap" --> SCB
        MTR -- "out_ap" --> SCB
    end
    DRV --> INTF["CompareInterface"]
    MTR --> INTF
    INTF --> DUT["Compare DUT"]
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
Compare/
├── hdl/
│   └── Compare.sv                     # RTL source
├── hvl/
│   ├── Agent/src/CompareAgent.svh
│   ├── Config/src/CompareConfig.svh
│   ├── CModel/
│   │   ├── Compare.c                  # DPI-C model (stub)
│   │   ├── Compare.h                  # C reference model
│   │   └── compare_u32.h             # Inline C reference model
│   ├── Driver/src/CompareDriver.svh
│   ├── Environment/src/CompareEnvironment.svh
│   ├── Interface/src/CompareInterface.sv
│   ├── Monitor/src/CompareMonitor.svh
│   ├── ScoreBoard/src/CompareScoreBoard.svh
│   ├── Sequence/src/CompareSequence.svh
│   ├── SequenceItems/src/CompareSequenceItem.svh
│   ├── Sequencer/src/CompareSequencer.svh
│   ├── Test/src/CompareTest.svh
│   ├── CompareHDL_pkg.sv              # UVM package (compile 2nd)
│   └── Compare_tb.sv                  # UVM testbench top (compile 3rd)
├── inc/
│   └── Compare_filelist.mk           # Build file list
├── Makefile
└── README.md                          # This file
```

## Build

```bash
# From the Compare directory:
make simulate TOP=Compare
```

## Bugs Found & Fixed

| # | File        | Issue                               | Fix Applied                          |
|---|-------------|-------------------------------------|--------------------------------------|
| 1 | Compare.sv  | Unused `S = $clog2(D)` parameter    | Removed unused parameter             |
| 2 | Compare.sv  | Missing header documentation        | Added comprehensive module header     |
| 3 | Compare_tb.sv | Imported wrong DPI functions (`SignedDivide_32`/`UnsignedDivide_32`) | Replaced with UVM testbench |
| 4 | Compare_tb.sv | Never tested signed comparison mode | UVM sequences cover both modes       |

## License

Creative Commons Attribution 4.0 International — Kyle D. Gilsdorf
