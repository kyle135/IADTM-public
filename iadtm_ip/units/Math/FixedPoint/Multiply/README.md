# Multiply — Fixed-Point Multiplier IP

## Overview

The **Multiply** module is a parameterized D-bit combinational multiplier
supporting both **unsigned** and **signed** (two's-complement) multiplication.
The R-bit result (default `2*D`) captures the full-width product without
truncation.

## Block Diagram

```mermaid
graph LR
    A["a [D-1:0]"] --> MUL["Multiply<br/>D-bit Multiplier"]
    B["b [D-1:0]"] --> MUL
    SU["signed_unsigned"] --> MUL
    MUL --> C["c [R-1:0]<br/>product"]
```

## Parameters

| Parameter | Type    | Default | Description                           |
|-----------|---------|---------|---------------------------------------|
| `D`       | integer | 32      | Operand width (bits)                  |
| `R`       | integer | `2*D`   | Result width (bits, full product)     |
| `TOP`     | string  | `"RTL"` | Modeling technique selector           |

## Ports

| Port              | Direction | Width | Description                              |
|-------------------|-----------|-------|------------------------------------------|
| `a`               | Input     | `D`   | Multiplicand                             |
| `b`               | Input     | `D`   | Multiplier                               |
| `signed_unsigned` | Input     | 1     | `0` = unsigned, `1` = signed multiply    |
| `c`               | Output    | `R`   | Full-width product                       |

## Functional Description

```systemverilog
always_comb
    if (signed_unsigned)
        c = $signed(a) * $signed(b);   // signed multiplication
    else
        c = a * b;                      // unsigned multiplication
```

- **Unsigned mode**: Standard unsigned multiply, zero-extended to R bits.
- **Signed mode**: Operands cast to signed via `$signed()`, producing a
  sign-extended R-bit product.
- The `R = 2*D` default ensures the full product is captured without
  overflow.

## Verification Environment

### UVM Testbench Architecture

The verification environment is a full UVM testbench with directed and
constrained-random sequences, automated scoreboarding, and functional
coverage collection.

```mermaid
graph TB
    subgraph UVM Environment
        TEST["MultiplyTest"] --> ENV["MultiplyEnvironment"]
        ENV --> AGT["MultiplyAgent"]
        ENV --> SBD["MultiplyScoreBoard"]
        AGT --> SQR["MultiplySequencer"]
        AGT --> DRV["MultiplyDriver"]
        AGT --> MTR["MultiplyMonitor"]
        SQR --> SEQ_D["MultiplyDirectedSequence"]
        SQR --> SEQ_R["MultiplyRandomSequence"]
        DRV -- "in_ap" --> SBD
        MTR -- "out_ap" --> SBD
    end
    DRV -- "drive_inputs()" --> IF["MultiplyInterface"]
    MTR -- "sample" --> IF
    IF --> DUT["Multiply DUT"]
```

### UVM Component Files

| File | Class | Description |
|------|-------|-------------|
| `hvl/Interface/src/MultiplyInterface.sv` | `MultiplyInterface` | Bundles `a`, `b`, `signed_unsigned`, `c`; `drive_inputs()` task |
| `hvl/Config/src/MultiplyConfig.svh` | `MultiplyConfig` | D=32, R=64, num_tests=1000, `uvm_event capture` |
| `hvl/SequenceItems/src/MultiplySequenceItem.svh` | `MultiplySequenceItem` | `rand a, b, signed_unsigned`; result `c` |
| `hvl/Sequence/src/MultiplySequence.svh` | `MultiplyDirectedSequence` | 22 boundary vectors (zero, one, max, signed overflow) |
| | `MultiplyRandomSequence` | Configurable count random stimulus |
| `hvl/Sequencer/src/MultiplySequencer.svh` | `MultiplySequencer` | typedef of `uvm_sequencer` |
| `hvl/Driver/src/MultiplyDriver.svh` | `MultiplyDriver` | Drives interface, triggers capture event |
| `hvl/Monitor/src/MultiplyMonitor.svh` | `MultiplyMonitor` | Waits capture, samples DUT outputs |
| `hvl/Agent/src/MultiplyAgent.svh` | `MultiplyAgent` | Encapsulates sequencer/driver/monitor |
| `hvl/ScoreBoard/src/MultiplyScoreBoard.svh` | `MultiplyScoreBoard` | signed/unsigned expected computation, coverage |
| `hvl/Environment/src/MultiplyEnvironment.svh` | `MultiplyEnvironment` | Wires agent ↔ scoreboard |
| `hvl/Test/src/MultiplyTest.svh` | `MultiplyTest` | Runs directed then random sequences |
| `hvl/MultiplyHDL_pkg.sv` | `MultiplyHDL_pkg` | Package with dependency-ordered includes |

### Scoreboard Checks

| Mode | Expected Computation |
|------|---------------------|
| Unsigned (`su=0`) | `c_exp = {32'b0, a} * {32'b0, b}` |
| Signed (`su=1`) | `c_exp = $signed(a) * $signed(b)` |

### Functional Coverage

- `cp_signed_unsigned`: unsigned vs signed mode bins
- `cp_a_boundary` / `cp_b_boundary`: zero, one, max, mid, max_pos boundary bins
- Cross coverage: mode × operand boundaries

### Legacy DPI-C Testbench

The original DPI-C testbench remains in `hvl/CModel/` for reference.

| Function               | Parameters          | Returns                    |
|------------------------|---------------------|----------------------------|
| `SignedMultiply_32`    | `int32_t a, b`      | `int64_t` product          |
| `UnsignedMultiply_32`  | `uint32_t a, b`     | `uint64_t` product         |

## Directory Structure

```
Multiply/
├── hdl/
│   └── Multiply.sv                              ← RTL source
├── hvl/
│   ├── Multiply_tb.sv                           ← UVM testbench top
│   ├── MultiplyHDL_pkg.sv                       ← UVM package
│   ├── Interface/src/MultiplyInterface.sv       ← Interface
│   ├── Config/src/MultiplyConfig.svh            ← Config object
│   ├── SequenceItems/src/MultiplySequenceItem.svh ← Sequence item
│   ├── Sequence/src/MultiplySequence.svh        ← Directed + random sequences
│   ├── Sequencer/src/MultiplySequencer.svh      ← Sequencer typedef
│   ├── Driver/src/MultiplyDriver.svh            ← UVM driver
│   ├── Monitor/src/MultiplyMonitor.svh          ← UVM monitor
│   ├── Agent/src/MultiplyAgent.svh              ← UVM agent
│   ├── ScoreBoard/src/MultiplyScoreBoard.svh    ← Scoreboard + coverage
│   ├── Environment/src/MultiplyEnvironment.svh  ← UVM environment
│   ├── Test/src/MultiplyTest.svh                ← UVM test
│   └── CModel/                                  ← Legacy DPI-C reference
├── inc/
│   └── Multiply_filelist.mk                     ← Build file list
├── Makefile
└── README.md                                     ← This file
```

## Bugs Found & Fixed

| # | File            | Issue                             | Fix Applied                |
|---|-----------------|-----------------------------------|----------------------------|
| 1 | Multiply_tb.sv  | Missing file header documentation | Added comprehensive header |
| 2 | MultiplyScoreBoard.svh | Covergroup referenced `in_queue[0]` after `pop_front()` | Fixed to use intermediate coverage variables |

## Build

```bash
# From the Multiply directory:
make simulate TOP=Multiply
```

## License

Creative Commons Attribution 4.0 International — Kyle D. Gilsdorf
