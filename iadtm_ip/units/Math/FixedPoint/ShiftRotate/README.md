# ShiftRotate — Barrel Shifter / Rotator IP

## Overview

The **ShiftRotate** module is a parameterized, purely combinational D-bit
barrel shifter and rotator. It supports three operation types — **logical**,
**arithmetic**, and **circular** (rotate) — in both left and right directions.

## Block Diagram

```mermaid
graph LR
    A["a [D-1:0]"] --> SR["ShiftRotate<br/>D-bit Barrel Shifter"]
    DIR["shift_direction"] --> SR
    AMT["shift_amount [S-1:0]"] --> SR
    TYP["shift_type [1:0]"] --> SR
    SR --> C["c [D-1:0]"]
```

## Parameters

| Parameter | Type   | Default | Description                           |
|-----------|--------|---------|---------------------------------------|
| `D`       | int    | 32      | Input operand width (bits)            |
| `S`       | int    | `$clog2(D)` | Shift amount width (auto-derived) |
| `TOP`     | string | `"RTL"` | Modeling technique selector           |

## Ports

| Port              | Direction | Width | Description                              |
|-------------------|-----------|-------|------------------------------------------|
| `a`               | Input     | `D`   | Input operand                            |
| `shift_direction` | Input     | 1     | `0` = left, `1` = right                 |
| `shift_amount`    | Input     | `S`   | Number of bit positions to shift/rotate  |
| `shift_type`      | Input     | 2     | Operation select (see table below)       |
| `c`               | Output    | `D`   | Result output                            |

## Operation Types

| `shift_type` | Name        | Left (`dir=0`)          | Right (`dir=1`)                       |
|--------------|-------------|-------------------------|---------------------------------------|
| `2'b00`      | Logical     | Zero-fill from right    | Zero-fill from left                   |
| `2'b01`      | Arithmetic  | Zero-fill from right    | Sign-extend from MSB                  |
| `2'b10`      | Circular    | Wrap bits around right  | Wrap bits around left                 |
| `2'b11`      | (reserved)  | Outputs zero            | Outputs zero                          |

## Functional Description

Six internal wires compute all possible shift/rotate results in parallel:

| Signal | Formula                                                              |
|--------|----------------------------------------------------------------------|
| `lsl`  | `a << shift_amount`                                                  |
| `lsr`  | `a >> shift_amount`                                                  |
| `asl`  | `a << shift_amount` (same as logical left)                           |
| `asr`  | `(sign_mask << (D - shift_amount)) \| (a >> shift_amount)`          |
| `rol`  | `(a << shift_amount) \| (a >> (D - shift_amount))`                  |
| `ror`  | `(a >> shift_amount) \| (a << (D - shift_amount))`                  |

A final `always_comb` mux selects the active result based on `shift_type`
and `shift_direction`.

## Verification Environment

### UVM Testbench Architecture

The verification environment is a full UVM testbench covering all 6
operation mode combinations (3 shift types × 2 directions) with directed
and constrained-random sequences.

```mermaid
graph TB
    subgraph UVM Environment
        TEST["ShiftRotateTest"] --> ENV["ShiftRotateEnvironment"]
        ENV --> AGT["ShiftRotateAgent"]
        ENV --> SBD["ShiftRotateScoreBoard"]
        AGT --> SQR["ShiftRotateSequencer"]
        AGT --> DRV["ShiftRotateDriver"]
        AGT --> MTR["ShiftRotateMonitor"]
        SQR --> SEQ_D["ShiftRotateDirectedSequence"]
        SQR --> SEQ_R["ShiftRotateRandomSequence"]
        DRV -- "in_ap" --> SBD
        MTR -- "out_ap" --> SBD
    end
    DRV -- "drive_inputs()" --> IF["ShiftRotateInterface"]
    MTR -- "sample" --> IF
    IF --> DUT["ShiftRotate DUT"]
```

### UVM Component Files

| File | Class | Description |
|------|-------|-------------|
| `hvl/Interface/src/ShiftRotateInterface.sv` | `ShiftRotateInterface` | Bundles all DUT signals; `drive_inputs()` task |
| `hvl/Config/src/ShiftRotateConfig.svh` | `ShiftRotateConfig` | D=32, S=5, num_tests=1000, `uvm_event capture` |
| `hvl/SequenceItems/src/ShiftRotateSequenceItem.svh` | `ShiftRotateSequenceItem` | `rand a, direction, amount, type`; constraint excludes `2'b11` |
| `hvl/Sequence/src/ShiftRotateSequence.svh` | `ShiftRotateDirectedSequence` | 29 vectors covering all 6 type×direction combos + boundary amounts |
| | `ShiftRotateRandomSequence` | Configurable count random stimulus |
| `hvl/Sequencer/src/ShiftRotateSequencer.svh` | `ShiftRotateSequencer` | typedef of `uvm_sequencer` |
| `hvl/Driver/src/ShiftRotateDriver.svh` | `ShiftRotateDriver` | Drives 4-signal interface, triggers capture |
| `hvl/Monitor/src/ShiftRotateMonitor.svh` | `ShiftRotateMonitor` | Waits capture, samples all signals |
| `hvl/Agent/src/ShiftRotateAgent.svh` | `ShiftRotateAgent` | Encapsulates sequencer/driver/monitor |
| `hvl/ScoreBoard/src/ShiftRotateScoreBoard.svh` | `ShiftRotateScoreBoard` | Reference model for all 6 modes, cross coverage |
| `hvl/Environment/src/ShiftRotateEnvironment.svh` | `ShiftRotateEnvironment` | Wires agent ↔ scoreboard |
| `hvl/Test/src/ShiftRotateTest.svh` | `ShiftRotateTest` | Runs directed then random sequences |
| `hvl/ShiftRotateHDL_pkg.sv` | `ShiftRotateHDL_pkg` | Package with dependency-ordered includes |

### Scoreboard Reference Model

| Type×Direction | Expected Computation |
|---------------|---------------------|
| Logical Left | `a << shift_amount` |
| Logical Right | `a >> shift_amount` |
| Arithmetic Left | `a << shift_amount` |
| Arithmetic Right | `$signed(a) >>> shift_amount` |
| Circular Left | `(a << amt) \| (a >> (32-amt))` |
| Circular Right | `(a >> amt) \| (a << (32-amt))` |

### Functional Coverage

- `cp_type`: Bins for logical, arithmetic, circular
- `cp_dir`: Bins for left, right
- `cp_amt`: Bins for 0, 1-7, 8-15, 16-23, 24-30, 31
- `cross cp_type, cp_dir, cp_amt`: Full cross coverage

### Legacy DPI-C Testbench

The original DPI-C testbench remains in `hvl/CModel/` for reference.

| Function              | Parameters                    | Returns          |
|-----------------------|-------------------------------|------------------|
| `LogicalShift_32`     | `a`, `direction`, `amount`    | Shifted result   |
| `ArithmeticShift_32`  | `a`, `direction`, `amount`    | Shifted result   |
| `CircularShift_32`    | `a`, `direction`, `amount`    | Rotated result   |

## Directory Structure

```
ShiftRotate/
├── hdl/
│   └── ShiftRotate.sv                              ← RTL source
├── hvl/
│   ├── ShiftRotate_tb.sv                           ← UVM testbench top
│   ├── ShiftRotateHDL_pkg.sv                       ← UVM package
│   ├── Interface/src/ShiftRotateInterface.sv       ← Interface
│   ├── Config/src/ShiftRotateConfig.svh            ← Config object
│   ├── SequenceItems/src/ShiftRotateSequenceItem.svh ← Sequence item
│   ├── Sequence/src/ShiftRotateSequence.svh        ← Directed + random sequences
│   ├── Sequencer/src/ShiftRotateSequencer.svh      ← Sequencer typedef
│   ├── Driver/src/ShiftRotateDriver.svh            ← UVM driver
│   ├── Monitor/src/ShiftRotateMonitor.svh          ← UVM monitor
│   ├── Agent/src/ShiftRotateAgent.svh              ← UVM agent
│   ├── ScoreBoard/src/ShiftRotateScoreBoard.svh    ← Scoreboard + coverage
│   ├── Environment/src/ShiftRotateEnvironment.svh  ← UVM environment
│   ├── Test/src/ShiftRotateTest.svh                ← UVM test
│   └── CModel/                                     ← Legacy DPI-C reference
├── inc/
│   └── ShiftRotate_filelist.mk                     ← Build file list
├── doc/
├── Makefile
└── README.md                                        ← This file
```

## Bugs Found & Fixed

| # | File               | Issue                                                       | Fix Applied                     |
|---|--------------------|-------------------------------------------------------------|---------------------------------|
| 1 | ShiftRotate.sv     | Missing file header / module documentation                  | Added comprehensive header      |
| 2 | ShiftRotate_tb.sv  | Parameter `.N(N)` used but module defines `D` — **compile error** | Changed to `.D(N)`         |
| 3 | ShiftRotate_tb.sv  | `shift_amount` range limited to 0–4 (should be 0–31)       | Changed to `$urandom_range(N-1, 0)` |

## Build

```bash
# From the ShiftRotate directory:
make simulate TOP=ShiftRotate
```

## License

Creative Commons Attribution 4.0 International — Kyle D. Gilsdorf
