# CountLeading — Leading Zeros / Ones Counter IP

## Overview

The **CountLeading** unit provides two parameterized D-bit combinational
modules that count leading zeros or leading ones using a hierarchical
encode-and-assemble tree. Useful for normalisation in floating-point units,
priority encoders, and DSP pipelines.

## Block Diagram

```mermaid
graph LR
    A["a [D-1:0]"] --> CLZ["CountLeadingZeros"]
    CLZ --> CZ["c [S-1:0]<br/>zero count"]

    A2["a [D-1:0]"] --> CLO["CountLeadingOnes"]
    CLO --> CO["c [S-1:0]<br/>ones count"]
```

## Modules

| Module              | Description                        |
|---------------------|------------------------------------|
| `CountLeadingZeros` | Counts leading 0-bits from MSB     |
| `CountLeadingOnes`  | Counts leading 1-bits from MSB     |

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

The UVM testbench verifies **both** CountLeadingZeros and CountLeadingOnes
simultaneously with shared stimulus, similar to a multi-DUT approach.

```mermaid
graph TB
    subgraph UVM Environment
        TEST["CountLeadingTest"] --> ENV["CountLeadingEnvironment"]
        ENV --> AGT["CountLeadingAgent"]
        ENV --> SBD["CountLeadingScoreBoard"]
        AGT --> SQR["CountLeadingSequencer"]
        AGT --> DRV["CountLeadingDriver"]
        AGT --> MTR["CountLeadingMonitor"]
        SQR --> SEQ_D["CountLeadingDirectedSequence"]
        SQR --> SEQ_R["CountLeadingRandomSequence"]
        DRV -- "in_ap" --> SBD
        MTR -- "out_ap" --> SBD
    end
    DRV -- "drive_inputs()" --> IF["CountLeadingInterface"]
    MTR -- "sample c_clz, c_clo" --> IF
    IF --> CLZ["CountLeadingZeros DUT"]
    IF --> CLO["CountLeadingOnes DUT"]
```

### Dual-DUT Topology

The unified testbench top instantiates both modules sharing the same input:

```systemverilog
CountLeadingInterface intf ();
CountLeadingZeros #(.D(D)) u_clz (.a(intf.a), .c(intf.c_clz));
CountLeadingOnes  #(.D(D)) u_clo (.a(intf.a), .c(intf.c_clo));
```

### UVM Component Files

| File | Class | Description |
|------|-------|-------------|
| `hvl/Interface/src/CountLeadingInterface.sv` | `CountLeadingInterface` | Shared `a` input, `c_clz`/`c_clo` outputs |
| `hvl/Config/src/CountLeadingConfig.svh` | `CountLeadingConfig` | D=32, S=5, num_tests=1000, `uvm_event capture` |
| `hvl/SequenceItems/src/CountLeadingSequenceItem.svh` | `CountLeadingSequenceItem` | `rand a`; results `c_clz`, `c_clo` |
| `hvl/Sequence/src/CountLeadingSequence.svh` | `CountLeadingDirectedSequence` | 15 boundary vectors (all-zeros, all-ones, single-bit, alternating) |
| | `CountLeadingRandomSequence` | Configurable count random stimulus |
| `hvl/Sequencer/src/CountLeadingSequencer.svh` | `CountLeadingSequencer` | typedef of `uvm_sequencer` |
| `hvl/Driver/src/CountLeadingDriver.svh` | `CountLeadingDriver` | Drives `a` via interface |
| `hvl/Monitor/src/CountLeadingMonitor.svh` | `CountLeadingMonitor` | Samples `c_clz` and `c_clo` |
| `hvl/Agent/src/CountLeadingAgent.svh` | `CountLeadingAgent` | Encapsulates sequencer/driver/monitor |
| `hvl/ScoreBoard/src/CountLeadingScoreBoard.svh` | `CountLeadingScoreBoard` | MSB-to-LSB loop reference model, per-module pass/fail |
| `hvl/Environment/src/CountLeadingEnvironment.svh` | `CountLeadingEnvironment` | Wires agent ↔ scoreboard |
| `hvl/Test/src/CountLeadingTest.svh` | `CountLeadingTest` | Runs directed then random sequences |
| `hvl/CountLeadingHDL_pkg.sv` | `CountLeadingHDL_pkg` | Package with dependency-ordered includes |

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
CountLeading/
├── hdl/
│   ├── CountLeadingZeros.sv                          ← Leading zero counter
│   └── CountLeadingOnes.sv                           ← Leading ones counter
├── hvl/
│   ├── CountLeadingZeros_tb.sv                       ← Unified UVM testbench top
│   ├── CountLeadingOnes_tb.sv                        ← Legacy DPI-C testbench
│   ├── CountLeadingHDL_pkg.sv                        ← UVM package
│   ├── Interface/src/CountLeadingInterface.sv        ← Shared interface
│   ├── Config/src/CountLeadingConfig.svh             ← Config object
│   ├── SequenceItems/src/CountLeadingSequenceItem.svh ← Sequence item
│   ├── Sequence/src/CountLeadingSequence.svh         ← Directed + random sequences
│   ├── Sequencer/src/CountLeadingSequencer.svh       ← Sequencer typedef
│   ├── Driver/src/CountLeadingDriver.svh             ← UVM driver
│   ├── Monitor/src/CountLeadingMonitor.svh           ← UVM monitor
│   ├── Agent/src/CountLeadingAgent.svh               ← UVM agent
│   ├── ScoreBoard/src/CountLeadingScoreBoard.svh     ← Scoreboard + coverage
│   ├── Environment/src/CountLeadingEnvironment.svh   ← UVM environment
│   ├── Test/src/CountLeadingTest.svh                 ← UVM test
│   └── CModel/                                       ← Legacy DPI-C reference
├── inc/
│   └── CountLeading_filelist.mk                      ← Build file list
├── doc/
├── Makefile
└── README.md                                          ← This file
```

## Bugs Found & Fixed

| # | File                     | Issue                                            | Fix Applied                        |
|---|--------------------------|--------------------------------------------------|------------------------------------|
| 1 | CountLeadingZeros_tb.sv  | Header said "Testbench for Divide module" (copy-paste) | Replaced with correct header  |
| 2 | CountLeadingOnes_tb.sv   | Duplicate wrong header from Divide module         | Replaced with correct single header |

## Build

```bash
# From the CountLeading directory:
make simulate TOP=CountLeadingZeros
make simulate TOP=CountLeadingOnes
```

## License

Creative Commons Attribution 4.0 International — Kyle D. Gilsdorf
