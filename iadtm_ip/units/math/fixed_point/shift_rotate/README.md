# shift_rotate — Barrel Shifter / Rotator IP

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

## Overview

The **shift_rotate** module is a parameterized, purely combinational D-bit
barrel shifter and rotator. It supports three operation types — **logical**,
**arithmetic**, and **circular** (rotate) — in both left and right directions.

## Block Diagram

```mermaid
graph LR
    A["a [D-1:0]"] --> SR["shift_rotate<br/>D-bit Barrel Shifter"]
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
        TEST["shift_rotate_test"] --> ENV["shift_rotate_environment"]
        ENV --> AGT["shift_rotate_agent"]
        ENV --> SBD["shift_rotate_score_board"]
        AGT --> SQR["shift_rotate_sequencer"]
        AGT --> DRV["shift_rotate_driver"]
        AGT --> MTR["shift_rotate_monitor"]
        SQR --> SEQ_D["ShiftRotateDirectedSequence"]
        SQR --> SEQ_R["ShiftRotateRandomSequence"]
        DRV -- "in_ap" --> SBD
        MTR -- "out_ap" --> SBD
    end
    DRV -- "drive_inputs()" --> IF["shift_rotate_interface"]
    MTR -- "sample" --> IF
    IF --> DUT["shift_rotate DUT"]
```

### UVM Component Files

| File | Class | Description |
|------|-------|-------------|
| `hvl/interface/src/shift_rotate_interface.sv` | `shift_rotate_interface` | Bundles all DUT signals; `drive_inputs()` task |
| `hvl/config/src/shift_rotate_config.svh` | `shift_rotate_config` | D=32, S=5, num_tests=1000, `uvm_event capture` |
| `hvl/sequence_items/src/shift_rotate_sequence_item.svh` | `shift_rotate_sequence_item` | `rand a, direction, amount, type`; constraint excludes `2'b11` |
| `hvl/sequence/src/shift_rotate_sequence.svh` | `ShiftRotateDirectedSequence` | 29 vectors covering all 6 type×direction combos + boundary amounts |
| | `ShiftRotateRandomSequence` | Configurable count random stimulus |
| `hvl/sequencer/src/shift_rotate_sequencer.svh` | `shift_rotate_sequencer` | typedef of `uvm_sequencer` |
| `hvl/driver/src/shift_rotate_driver.svh` | `shift_rotate_driver` | Drives 4-signal interface, triggers capture |
| `hvl/monitor/src/shift_rotate_monitor.svh` | `shift_rotate_monitor` | Waits capture, samples all signals |
| `hvl/agent/src/shift_rotate_agent.svh` | `shift_rotate_agent` | Encapsulates sequencer/driver/monitor |
| `hvl/score_board/src/shift_rotate_score_board.svh` | `shift_rotate_score_board` | Reference model for all 6 modes, cross coverage |
| `hvl/environment/src/shift_rotate_environment.svh` | `shift_rotate_environment` | Wires agent ↔ scoreboard |
| `hvl/test/src/shift_rotate_test.svh` | `shift_rotate_test` | Runs directed then random sequences |
| `hvl/shift_rotate_hdl_pkg.sv` | `shift_rotate_hdl_pkg` | Package with dependency-ordered includes |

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

The original DPI-C testbench remains in `hvl/c_model/` for reference.

| Function              | Parameters                    | Returns          |
|-----------------------|-------------------------------|------------------|
| `LogicalShift_32`     | `a`, `direction`, `amount`    | Shifted result   |
| `ArithmeticShift_32`  | `a`, `direction`, `amount`    | Shifted result   |
| `CircularShift_32`    | `a`, `direction`, `amount`    | Rotated result   |

## Directory Structure

```
shift_rotate/
├── hdl/
│   └── shift_rotate.sv                              ← RTL source
├── hvl/
│   ├── shift_rotate_tb.sv                           ← UVM testbench top
│   ├── shift_rotate_hdl_pkg.sv                       ← UVM package
│   ├── interface/src/shift_rotate_interface.sv       ← Interface
│   ├── config/src/shift_rotate_config.svh            ← Config object
│   ├── sequence_items/src/shift_rotate_sequence_item.svh ← Sequence item
│   ├── sequence/src/shift_rotate_sequence.svh        ← Directed + random sequences
│   ├── sequencer/src/shift_rotate_sequencer.svh      ← Sequencer typedef
│   ├── driver/src/shift_rotate_driver.svh            ← UVM driver
│   ├── monitor/src/shift_rotate_monitor.svh          ← UVM monitor
│   ├── agent/src/shift_rotate_agent.svh              ← UVM agent
│   ├── score_board/src/shift_rotate_score_board.svh    ← Scoreboard + coverage
│   ├── environment/src/shift_rotate_environment.svh  ← UVM environment
│   ├── test/src/shift_rotate_test.svh                ← UVM test
│   └── c_model/                                     ← Legacy DPI-C reference
├── inc/
│   └── shift_rotate_filelist.mk                     ← Build file list
├── doc/
├── Makefile
└── README.md                                        ← This file
```

## Bugs Found & Fixed

| # | File               | Issue                                                       | Fix Applied                     |
|---|--------------------|-------------------------------------------------------------|---------------------------------|
| 1 | shift_rotate.sv     | Missing file header / module documentation                  | Added comprehensive header      |
| 2 | shift_rotate_tb.sv  | Parameter `.N(N)` used but module defines `D` — **compile error** | Changed to `.D(N)`         |
| 3 | shift_rotate_tb.sv  | `shift_amount` range limited to 0–4 (should be 0–31)       | Changed to `$urandom_range(N-1, 0)` |
| 4 | shift_rotate_tb.sv  | Interface instantiated with `D`/`S` overrides that the UVM classes' virtual interface handle does not have; Verilator rejects the handle (`VER-019`) | Instantiate the interface at its default `D`/`S` |

## Build

```bash
# From the shift_rotate directory:
make verilator_all
```

Under Verilator 5.052 the UVM bench runs 1029 vectors, all passing, with `UVM_ERROR : 0`.

## License

Creative Commons Attribution 4.0 International — Kyle D. Gilsdorf
