# multiply — Fixed-Point Multiplier IP

## Overview

The **multiply** module is a parameterized D-bit combinational multiplier
supporting both **unsigned** and **signed** (two's-complement) multiplication.
The R-bit result (default `2*D`) captures the full-width product without
truncation.

## Block Diagram

```mermaid
graph LR
    A["a [D-1:0]"] --> MUL["multiply<br/>D-bit Multiplier"]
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
        TEST["multiply_test"] --> ENV["multiply_environment"]
        ENV --> AGT["multiply_agent"]
        ENV --> SBD["multiply_score_board"]
        AGT --> SQR["multiply_sequencer"]
        AGT --> DRV["multiply_driver"]
        AGT --> MTR["multiply_monitor"]
        SQR --> SEQ_D["MultiplyDirectedSequence"]
        SQR --> SEQ_R["MultiplyRandomSequence"]
        DRV -- "in_ap" --> SBD
        MTR -- "out_ap" --> SBD
    end
    DRV -- "drive_inputs()" --> IF["multiply_interface"]
    MTR -- "sample" --> IF
    IF --> DUT["multiply DUT"]
```

### UVM Component Files

| File | Class | Description |
|------|-------|-------------|
| `hvl/Interface/src/multiply_interface.sv` | `multiply_interface` | Bundles `a`, `b`, `signed_unsigned`, `c`; `drive_inputs()` task |
| `hvl/Config/src/multiply_config.svh` | `multiply_config` | D=32, R=64, num_tests=1000, `uvm_event capture` |
| `hvl/SequenceItems/src/multiply_sequence_item.svh` | `multiply_sequence_item` | `rand a, b, signed_unsigned`; result `c` |
| `hvl/Sequence/src/multiply_sequence.svh` | `MultiplyDirectedSequence` | 22 boundary vectors (zero, one, max, signed overflow) |
| | `MultiplyRandomSequence` | Configurable count random stimulus |
| `hvl/Sequencer/src/multiply_sequencer.svh` | `multiply_sequencer` | typedef of `uvm_sequencer` |
| `hvl/Driver/src/multiply_driver.svh` | `multiply_driver` | Drives interface, triggers capture event |
| `hvl/Monitor/src/multiply_monitor.svh` | `multiply_monitor` | Waits capture, samples DUT outputs |
| `hvl/Agent/src/multiply_agent.svh` | `multiply_agent` | Encapsulates sequencer/driver/monitor |
| `hvl/ScoreBoard/src/multiply_score_board.svh` | `multiply_score_board` | signed/unsigned expected computation, coverage |
| `hvl/Environment/src/multiply_environment.svh` | `multiply_environment` | Wires agent ↔ scoreboard |
| `hvl/Test/src/multiply_test.svh` | `multiply_test` | Runs directed then random sequences |
| `hvl/multiply_hdl_pkg.sv` | `multiply_hdl_pkg` | Package with dependency-ordered includes |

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
multiply/
├── hdl/
│   └── multiply.sv                              ← RTL source
├── hvl/
│   ├── multiply_tb.sv                           ← UVM testbench top
│   ├── multiply_hdl_pkg.sv                       ← UVM package
│   ├── Interface/src/multiply_interface.sv       ← Interface
│   ├── Config/src/multiply_config.svh            ← Config object
│   ├── SequenceItems/src/multiply_sequence_item.svh ← Sequence item
│   ├── Sequence/src/multiply_sequence.svh        ← Directed + random sequences
│   ├── Sequencer/src/multiply_sequencer.svh      ← Sequencer typedef
│   ├── Driver/src/multiply_driver.svh            ← UVM driver
│   ├── Monitor/src/multiply_monitor.svh          ← UVM monitor
│   ├── Agent/src/multiply_agent.svh              ← UVM agent
│   ├── ScoreBoard/src/multiply_score_board.svh    ← Scoreboard + coverage
│   ├── Environment/src/multiply_environment.svh  ← UVM environment
│   ├── Test/src/multiply_test.svh                ← UVM test
│   └── CModel/                                  ← Legacy DPI-C reference
├── inc/
│   └── multiply_filelist.mk                     ← Build file list
├── Makefile
└── README.md                                     ← This file
```

## Bugs Found & Fixed

| # | File            | Issue                             | Fix Applied                |
|---|-----------------|-----------------------------------|----------------------------|
| 1 | multiply_tb.sv  | Missing file header documentation | Added comprehensive header |
| 2 | multiply_score_board.svh | Covergroup referenced `in_queue[0]` after `pop_front()` | Fixed to use intermediate coverage variables |

## Build

```bash
# From the multiply directory:
make simulate TOP=multiply
```

## License

Creative Commons Attribution 4.0 International — Kyle D. Gilsdorf
