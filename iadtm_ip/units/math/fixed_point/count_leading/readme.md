# count_leading — Leading Zeros / Ones counter IP

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

## Overview

The **count_leading** unit provides two parameterized D-bit combinational
modules that count leading zeros or leading ones using a hierarchical
encode-and-assemble tree. Useful for normalisation in floating-point units,
priority encoders, and DSP pipelines.

## Block Diagram

```mermaid
graph LR
    A["a [D-1:0]"] --> CLZ["count_leading_zeros"]
    CLZ --> CZ["c [S-1:0]<br/>zero count"]

    A2["a [D-1:0]"] --> CLO["count_leading_ones"]
    CLO --> CO["c [S-1:0]<br/>ones count"]
```

## Modules

| Module              | Description                        |
|---------------------|------------------------------------|
| `count_leading_zeros` | Counts leading 0-bits from MSB     |
| `count_leading_ones`  | Counts leading 1-bits from MSB     |

## Parameters

| Parameter | Type | Default      | Description                              |
|-----------|------|--------------|------------------------------------------|
| `D`       | int  | 32           | Input operand width (bits, must be even, ≥ 2) |
| `S`       | int  | `$clog2(D)`  | Output width (auto-derived, do not override)  |

## Ports

| Port | Direction | Width | Description                              |
|------|-----------|-------|------------------------------------------|
| `a`  | Input     | `D`   | Input vector                             |
| `c`  | Output    | `S`   | Count of leading zeros (CLZ) or ones (CLO) |

## Functional Description

Both modules use a four-stage hierarchical tree (optimised for D = 32):

1. **Bit-pair encode** (D/2 pairs): Encode each pair of bits into a 2-bit
   count (0, 1, or 2 leading zeros/ones).
2. **Assemble ×2** (D/4 results): Merge adjacent 2-bit counts into 3-bit
   counts.
3. **Assemble ×4** (D/8 results): Merge adjacent 3-bit counts into 4-bit
   counts.
4. **Assemble ×8** (D/16 results): Merge adjacent 4-bit counts into 5-bit
   final result.

The final output is: if the upper half is all-zeros/ones (count = 16), add
the lower half count; otherwise use the upper half count.

> **Note:** The four-level hierarchy is hardcoded for D = 32. Widths other
> than 32 require additional hierarchy levels or a different approach.

## Verification Environment

### UVM Testbench Architecture

The UVM testbench verifies **both** count_leading_zeros and count_leading_ones
simultaneously with shared stimulus, similar to a multi-DUT approach.

```mermaid
graph TB
    subgraph UVM Environment
        TEST["count_leading_test"] --> ENV["count_leading_environment"]
        ENV --> AGT["count_leading_agent"]
        ENV --> SBD["count_leading_score_board"]
        AGT --> SQR["count_leading_sequencer"]
        AGT --> DRV["count_leading_driver"]
        AGT --> MTR["count_leading_monitor"]
        SQR --> SEQ_D["CountLeadingDirectedSequence"]
        SQR --> SEQ_R["CountLeadingRandomSequence"]
        DRV -- "in_ap" --> SBD
        MTR -- "out_ap" --> SBD
    end
    DRV -- "drive_inputs()" --> IF["count_leading_interface"]
    MTR -- "sample c_clz, c_clo" --> IF
    IF --> CLZ["count_leading_zeros DUT"]
    IF --> CLO["count_leading_ones DUT"]
```

### Dual-DUT Topology

The unified testbench top instantiates both modules sharing the same input:

```systemverilog
count_leading_interface intf ();
count_leading_zeros #(.D(D)) u_clz (.a(intf.a), .c(intf.c_clz));
count_leading_ones  #(.D(D)) u_clo (.a(intf.a), .c(intf.c_clo));
```

### UVM Component Files

| File | Class | Description |
|------|-------|-------------|
| `hvl/Interface/src/count_leading_interface.sv` | `count_leading_interface` | Shared `a` input, `c_clz`/`c_clo` outputs |
| `hvl/Config/src/count_leading_config.svh` | `count_leading_config` | D=32, S=5, num_tests=1000, `uvm_event capture` |
| `hvl/SequenceItems/src/count_leading_sequence_item.svh` | `count_leading_sequence_item` | `rand a`; results `c_clz`, `c_clo` |
| `hvl/Sequence/src/count_leading_sequence.svh` | `CountLeadingDirectedSequence` | 15 boundary vectors (all-zeros, all-ones, single-bit, alternating) |
| | `CountLeadingRandomSequence` | Configurable count random stimulus |
| `hvl/Sequencer/src/count_leading_sequencer.svh` | `count_leading_sequencer` | typedef of `uvm_sequencer` |
| `hvl/Driver/src/count_leading_driver.svh` | `count_leading_driver` | Drives `a` via interface |
| `hvl/Monitor/src/count_leading_monitor.svh` | `count_leading_monitor` | Samples `c_clz` and `c_clo` |
| `hvl/Agent/src/count_leading_agent.svh` | `count_leading_agent` | Encapsulates sequencer/driver/monitor |
| `hvl/ScoreBoard/src/count_leading_score_board.svh` | `count_leading_score_board` | MSB-to-LSB loop reference model, per-module pass/fail |
| `hvl/Environment/src/count_leading_environment.svh` | `count_leading_environment` | Wires agent ↔ scoreboard |
| `hvl/Test/src/count_leading_test.svh` | `count_leading_test` | Runs directed then random sequences |
| `hvl/count_leading_hdl_pkg.sv` | `count_leading_hdl_pkg` | Package with dependency-ordered includes |

### Scoreboard Checks

| Module | Expected Computation |
|--------|---------------------|
| CLZ | Iterate from MSB, count consecutive 0-bits (S-bit truncation) |
| CLO | Iterate from MSB, count consecutive 1-bits (S-bit truncation) |

### Key Directed Vectors

| Input | Expected CLZ | Expected CLO |
|-------|-------------|-------------|
| `32'h00000000` | 0 (overflow) | 0 (overflow) |
| `32'hFFFFFFFF` | 0 | 0 (overflow) |
| `32'h80000000` | 0 | 1 |
| `32'h00000001` | 31 | 0 |
| `32'hAAAAAAAA` | 0 | 1 |
| `32'h55555555` | 1 | 0 |

### Legacy DPI-C Testbenches

The original per-module DPI-C testbenches remain in `hvl/CModel/` for reference.

| Function               | Returns                       |
|------------------------|-------------------------------|
| `CountLeadingZeros_32` | Count of leading zeros (uint32) |
| `CountLeadingOnes_32`  | Count of leading ones (uint32)  |

## Directory Structure

```
count_leading/
├── hdl/
│   ├── count_leading_zeros.sv                          ← Leading zero counter
│   └── count_leading_ones.sv                           ← Leading ones counter
├── hvl/
│   ├── count_leading_zeros_tb.sv                       ← Unified UVM testbench top
│   ├── count_leading_ones_tb.sv                        ← Legacy DPI-C testbench
│   ├── count_leading_hdl_pkg.sv                        ← UVM package
│   ├── Interface/src/count_leading_interface.sv        ← Shared interface
│   ├── Config/src/count_leading_config.svh             ← Config object
│   ├── SequenceItems/src/count_leading_sequence_item.svh ← Sequence item
│   ├── Sequence/src/count_leading_sequence.svh         ← Directed + random sequences
│   ├── Sequencer/src/count_leading_sequencer.svh       ← Sequencer typedef
│   ├── Driver/src/count_leading_driver.svh             ← UVM driver
│   ├── Monitor/src/count_leading_monitor.svh           ← UVM monitor
│   ├── Agent/src/count_leading_agent.svh               ← UVM agent
│   ├── ScoreBoard/src/count_leading_score_board.svh     ← Scoreboard + coverage
│   ├── Environment/src/count_leading_environment.svh   ← UVM environment
│   ├── Test/src/count_leading_test.svh                 ← UVM test
│   └── CModel/                                       ← Legacy DPI-C reference
├── inc/
│   └── count_leading_filelist.mk                      ← Build file list
├── doc/
├── Makefile
└── README.md                                          ← This file
```

## Bugs Found & Fixed

| # | File                     | Issue                                            | Fix Applied                        |
|---|--------------------------|--------------------------------------------------|------------------------------------|
| 1 | count_leading_zeros_tb.sv  | Header said "Testbench for divide module" (copy-paste) | Replaced with correct header  |
| 2 | count_leading_ones_tb.sv   | Duplicate wrong header from divide module         | Replaced with correct single header |

## Build

```bash
# From the count_leading directory:
make simulate TOP=count_leading_zeros
make simulate TOP=count_leading_ones
```

## License

Creative Commons Attribution 4.0 International — Kyle D. Gilsdorf
