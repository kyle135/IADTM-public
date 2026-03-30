# divide — Fixed-Point Divider IP

## Overview

The **divide** module is a parameterized D-bit combinational divider
supporting both **unsigned** and **signed** (two's-complement) division.
It uses SystemVerilog's built-in `/` operator for synthesis-friendly
behavioural modelling.

## Block Diagram

```mermaid
graph LR
    A["a [D-1:0]"] --> DIV["divide<br/>D-bit Divider"]
    B["b [D-1:0]"] --> DIV
    SU["signed_unsigned"] --> DIV
    DIV --> C["c [R-1:0]<br/>quotient"]
```

## Parameters

| Parameter | Type    | Default | Description                           |
|-----------|---------|---------|---------------------------------------|
| `D`       | integer | 32      | Operand width (bits)                  |
| `R`       | integer | `2*D`   | Result width (bits)                   |
| `TOP`     | string  | `"RTL"` | Modeling technique selector           |

## Ports

| Port              | Direction | Width | Description                              |
|-------------------|-----------|-------|------------------------------------------|
| `a`               | Input     | `D`   | Dividend                                 |
| `b`               | Input     | `D`   | Divisor                                  |
| `signed_unsigned` | Input     | 1     | `0` = unsigned, `1` = signed division    |
| `c`               | Output    | `R`   | Quotient (sign-/zero-extended to R bits) |

## Functional Description

```systemverilog
always_comb
    if (signed_unsigned)
        c = $signed(a) / $signed(b);   // signed division
    else
        c = a / b;                      // unsigned division
```

- **Unsigned mode**: Both operands interpreted as unsigned integers.
- **Signed mode**: Both operands cast to signed via `$signed()` before
  division.
- The result is placed in `R`-bit output (`R = 2*D` by default).

> **Caveat:** divide-by-zero (`b == 0`) produces `X` in simulation and
> is undefined in synthesis. The testbench guards against this.

## Verification Environment

### UVM Testbench Architecture

The verification environment is a full UVM testbench with directed and
constrained-random sequences, automated scoreboarding, and functional
coverage collection.

```mermaid
graph TB
    subgraph UVM Environment
        TEST["divide_test"] --> ENV["divide_environment"]
        ENV --> AGT["divide_agent"]
        ENV --> SBD["divide_score_board"]
        AGT --> SQR["divide_sequencer"]
        AGT --> DRV["divide_driver"]
        AGT --> MTR["divide_monitor"]
        SQR --> SEQ_D["DivideDirectedSequence"]
        SQR --> SEQ_R["DivideRandomSequence"]
        DRV -- "in_ap" --> SBD
        MTR -- "out_ap" --> SBD
    end
    DRV -- "drive_inputs()" --> IF["divide_interface"]
    MTR -- "sample" --> IF
    IF --> DUT["divide DUT"]
```

### UVM Component Files

| File | Class | Description |
|------|-------|-------------|
| `hvl/Interface/src/divide_interface.sv` | `divide_interface` | Bundles `a`, `b`, `signed_unsigned`, `c`; `drive_inputs()` task |
| `hvl/Config/src/divide_config.svh` | `divide_config` | D=32, R=64, num_tests=1000, `uvm_event capture` |
| `hvl/SequenceItems/src/divide_sequence_item.svh` | `divide_sequence_item` | `rand a, b, signed_unsigned`; constraint `b != 0` |
| `hvl/Sequence/src/divide_sequence.svh` | `DivideDirectedSequence` | 23 boundary vectors (all divisors non-zero) |
| | `DivideRandomSequence` | Configurable count random stimulus |
| `hvl/Sequencer/src/divide_sequencer.svh` | `divide_sequencer` | typedef of `uvm_sequencer` |
| `hvl/Driver/src/divide_driver.svh` | `divide_driver` | Drives interface, triggers capture event |
| `hvl/Monitor/src/divide_monitor.svh` | `divide_monitor` | Waits capture, samples DUT outputs |
| `hvl/Agent/src/divide_agent.svh` | `divide_agent` | Encapsulates sequencer/driver/monitor |
| `hvl/ScoreBoard/src/divide_score_board.svh` | `divide_score_board` | divide-by-zero guard, signed/unsigned expected, coverage |
| `hvl/Environment/src/divide_environment.svh` | `divide_environment` | Wires agent ↔ scoreboard |
| `hvl/Test/src/divide_test.svh` | `divide_test` | Runs directed then random sequences |
| `hvl/divide_hdl_pkg.sv` | `divide_hdl_pkg` | Package with dependency-ordered includes |

### Scoreboard Checks

| Mode | Expected Computation |
|------|---------------------|
| Unsigned (`su=0`) | `c_exp = a / b` |
| Signed (`su=1`) | `c_exp = $signed(a) / $signed(b)` |
| divide-by-zero | Warning + skip (no comparison) |

### Key Constraint

The sequence item includes `constraint c_nonzero_b { b != 0; }` to prevent
divide-by-zero scenarios from reaching the DUT, which would produce `X`.

### Legacy DPI-C Testbench

The original DPI-C testbench remains in `hvl/CModel/` for reference.

| Function            | Parameters          | Returns                    |
|---------------------|---------------------|----------------------------|
| `SignedDivide_32`   | `int32_t a, b`      | `int64_t` quotient         |
| `UnsignedDivide_32` | `uint32_t a, b`     | `uint64_t` quotient        |

## Directory Structure

```
divide/
├── hdl/
│   └── divide.sv                                ← RTL source
├── hvl/
│   ├── divide_tb.sv                             ← UVM testbench top
│   ├── divide_hdl_pkg.sv                         ← UVM package
│   ├── Interface/src/divide_interface.sv         ← Interface
│   ├── Config/src/divide_config.svh              ← Config object
│   ├── SequenceItems/src/divide_sequence_item.svh ← Sequence item (b≠0 constraint)
│   ├── Sequence/src/divide_sequence.svh          ← Directed + random sequences
│   ├── Sequencer/src/divide_sequencer.svh        ← Sequencer typedef
│   ├── Driver/src/divide_driver.svh              ← UVM driver
│   ├── Monitor/src/divide_monitor.svh            ← UVM monitor
│   ├── Agent/src/divide_agent.svh                ← UVM agent
│   ├── ScoreBoard/src/divide_score_board.svh      ← Scoreboard + coverage
│   ├── Environment/src/divide_environment.svh    ← UVM environment
│   ├── Test/src/divide_test.svh                  ← UVM test
│   └── CModel/                                  ← Legacy DPI-C reference
├── inc/
│   └── divide_filelist.mk                       ← Build file list
├── Makefile
└── README.md                                     ← This file
```

## Bugs Found & Fixed

| # | File          | Issue                                        | Fix Applied                      |
|---|---------------|----------------------------------------------|----------------------------------|
| 1 | divide_tb.sv  | Missing file header documentation            | Added comprehensive header       |
| 2 | divide_tb.sv  | No divide-by-zero guard — causes X in DUT    | Added `while (b == 0)` re-random |

## Build

```bash
# From the divide directory:
make simulate TOP=divide
```

## License

Creative Commons Attribution 4.0 International — Kyle D. Gilsdorf
