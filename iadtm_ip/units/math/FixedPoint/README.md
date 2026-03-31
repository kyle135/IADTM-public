# fixed_point — Fixed-Point Arithmetic IP Library

## Overview

The **fixed_point** library is a collection of parameterized, purely
combinational fixed-point arithmetic modules. Each operation is implemented
as a standalone sub-module (add, compare, count_leading, divide, multiply,
shift_rotate) and exposed through a thin **integration wrapper** at the
fixed_point level (`fixed_point*.sv`). The wrappers provide a consistent
namespace and parameter interface for SoC integration.

## Block Diagram

```mermaid
graph TB
    subgraph fixed_point Integration Wrappers
        FPAS["fixed_point_add_subtract"]
        FPC["fixed_point_compare"]
        FPCLO["fixed_point_count_leading_ones"]
        FPCLZ["fixed_point_count_leading_zeros"]
        FPD["fixed_point_divide"]
        FPM["fixed_point_multiply"]
        FPSR["fixed_point_shift_rotate"]
    end

    subgraph Sub-Module IPs
        ADD["add&#10;(7 architectures)"]
        CMP["compare"]
        CLO["count_leading_ones"]
        CLZ["count_leading_zeros"]
        DIV["divide"]
        MUL["multiply"]
        SR["shift_rotate"]
    end

    FPAS --> ADD
    FPC --> CMP
    FPCLO --> CLO
    FPCLZ --> CLZ
    FPD --> DIV
    FPM --> MUL
    FPSR --> SR
```

## Wrapper Modules

| Wrapper | Inner Module | Added Logic | Parameters |
|---------|-------------|-------------|------------|
| `fixed_point_add_subtract` | `add` | b-inversion + ci XOR for subtract mode | `D`, `TOP` |
| `fixed_point_compare` | `compare` | Pass-through | `D` |
| `fixed_point_count_leading_ones` | `count_leading_ones` | Pass-through | `D`, `C` |
| `fixed_point_count_leading_zeros` | `count_leading_zeros` | Pass-through | `D`, `C` |
| `fixed_point_divide` | `divide` | Pass-through | `D`, `R`, `TOP` |
| `fixed_point_multiply` | `multiply` | Pass-through | `D`, `R`, `TOP` |
| `fixed_point_shift_rotate` | `shift_rotate` | Pass-through | `D`, `S`, `TOP` |

## fixed_point_add_subtract

The only wrapper with added logic. Implements combined add/subtract using
two's complement:

```
b_add_sub = subtract ? ~b : b
ci_to_Add = subtract ^ ci
```

| Mode | Computation |
|------|------------|
| add (`subtract=0`, `ci=0`) | `a + b` |
| add with carry (`subtract=0`, `ci=1`) | `a + b + 1` |
| Subtract (`subtract=1`, `ci=0`) | `a + ~b + 1 = a − b` |
| Subtract with borrow (`subtract=1`, `ci=1`) | `a + ~b + 0 = a − b − 1` |

### Ports

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `subtract` | In | 1 | 0 = add, 1 = subtract |
| `a` | In | `D` | Operand A |
| `b` | In | `D` | Operand B |
| `ci` | In | 1 | Carry (add) / borrow (subtract) input |
| `signed_unsigned` | In | 1 | 0 = unsigned, 1 = signed |
| `c` | Out | `D` | Result |
| `co` | Out | 1 | Carry / overflow output |

## fixed_point_compare

### Ports

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `a` | In | `D` | First operand |
| `b` | In | `D` | Second operand |
| `signed_unsigned` | In | 1 | 0 = unsigned, 1 = signed comparison |
| `gt` | Out | 1 | Greater-than flag |
| `eq` | Out | 1 | Equal flag |
| `lt` | Out | 1 | Less-than flag |

## fixed_point_count_leading_zeros / fixed_point_count_leading_ones

### Ports

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `a` | In | `D` | Input vector |
| `c` | Out | `C` | Count of leading zeros (CLZ) or ones (CLO) |

## fixed_point_divide

### Ports

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `a` | In | `D` | Dividend |
| `b` | In | `D` | Divisor |
| `signed_unsigned` | In | 1 | 0 = unsigned, 1 = signed division |
| `c` | Out | `R` | Quotient |

## fixed_point_multiply

### Ports

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `a` | In | `D` | Multiplicand |
| `b` | In | `D` | Multiplier |
| `signed_unsigned` | In | 1 | 0 = unsigned, 1 = signed multiplication |
| `c` | Out | `R` | Full-width product |

## fixed_point_shift_rotate

### Ports

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `a` | In | `D` | Input operand |
| `shift_direction` | In | 1 | 0 = left, 1 = right |
| `shift_amount` | In | `S` | Shift positions |
| `shift_type` | In | 2 | 00=Logical, 01=Arithmetic, 10=Circular |
| `c` | Out | `D` | Result |

## Sub-Module IP Summary

| Sub-Module | Description | UVM TB | README |
|------------|-------------|--------|--------|
| **add** | 7 adder architectures (RippleCarry, CarryLookAhead, BlockCLA, CarrySkip, CarrySave, CarrySelect, CLAGenerator) | Yes | Yes |
| **compare** | Signed/unsigned comparator producing gt/eq/lt | Yes | Yes |
| **count_leading** | Hierarchical leading-zero and leading-one counters | Yes (dual-DUT) | Yes |
| **divide** | Signed/unsigned integer divider | Yes | Yes |
| **multiply** | Signed/unsigned integer multiplier | Yes | Yes |
| **shift_rotate** | Barrel shifter with logical/arithmetic/circular modes | Yes | Yes |

## Verification Environment

### Wrapper-Level UVM Testbenches

Each integration wrapper has its own UVM testbench at the fixed_point level:

| Testbench | Approach | TB Top File |
|-----------|----------|-------------|
| **fixed_point_add_subtract** | Full custom UVM (unique subtract/ci logic) | `hvl/fixed_point_add_subtract_tb.sv` |
| **FixedPointCountLeading** | Full custom UVM (dual-DUT CLZ + CLO) | `hvl/fixed_point_count_leading_tb.sv` |
| **fixed_point_compare** | Reuses `compare_hdl_pkg` | `hvl/fixed_point_compare_tb.sv` |
| **fixed_point_divide** | Reuses `divide_hdl_pkg` | `hvl/fixed_point_divide_tb.sv` |
| **fixed_point_multiply** | Reuses `multiply_hdl_pkg` | `hvl/fixed_point_multiply_tb.sv` |
| **fixed_point_shift_rotate** | Reuses `shift_rotate_hdl_pkg` | `hvl/fixed_point_shift_rotate_tb.sv` |

### fixed_point_add_subtract UVM Architecture

```mermaid
graph TB
    subgraph UVM Environment
        TEST["fixed_point_add_subtract_test"] --> ENV["fixed_point_add_subtract_environment"]
        ENV --> AGT["fixed_point_add_subtract_agent"]
        ENV --> SBD["fixed_point_add_subtract_score_board"]
        AGT --> SQR["Sequencer"]
        AGT --> DRV["Driver"]
        AGT --> MTR["Monitor"]
        SQR --> SEQ_D["DirectedSequence&#10;(20 vectors)"]
        SQR --> SEQ_R["RandomSequence"]
        DRV -- "in_ap" --> SBD
        MTR -- "out_ap" --> SBD
    end
    DRV --> IF["fixed_point_add_subtract_interface"]
    MTR --> IF
    IF --> DUT["fixed_point_add_subtract&#10;→ add"]
```

### fixed_point_add_subtract UVM Component Files

| File | Class | Description |
|------|-------|-------------|
| `hvl/Interface/src/fixed_point_add_subtract_interface.sv` | Interface | Bundles subtract, a, b, ci, signed_unsigned, c, co |
| `hvl/Config/src/fixed_point_add_subtract_config.svh` | Config | D=32, num_tests=1000, capture event |
| `hvl/SequenceItems/src/fixed_point_add_subtract_sequence_item.svh` | SequenceItem | rand subtract/a/b/ci/su + result c/co |
| `hvl/Sequence/src/fixed_point_add_subtract_sequence.svh` | Directed + Random | 20 directed vectors covering add/subtract/carry/borrow |
| `hvl/Driver/src/fixed_point_add_subtract_driver.svh` | Driver | Drives interface, triggers capture |
| `hvl/Monitor/src/fixed_point_add_subtract_monitor.svh` | Monitor | Waits capture, samples c/co |
| `hvl/Agent/src/fixed_point_add_subtract_agent.svh` | Agent | Standard agent |
| `hvl/ScoreBoard/src/fixed_point_add_subtract_score_board.svh` | ScoreBoard | 33-bit reference model, cross coverage |
| `hvl/Environment/src/fixed_point_add_subtract_environment.svh` | Environment | Wires agent to scoreboard |
| `hvl/Test/src/fixed_point_add_subtract_test.svh` | Test | Runs directed then random |
| `hvl/fixed_point_add_subtract_hdl_pkg.sv` | Package | Dependency-ordered includes |

### FixedPointCountLeading UVM Architecture

```mermaid
graph TB
    subgraph UVM Environment
        TEST2["fixed_point_count_leading_test"] --> ENV2["fixed_point_count_leading_environment"]
        ENV2 --> AGT2["Agent"]
        ENV2 --> SBD2["ScoreBoard"]
        AGT2 --> DRV2["Driver"]
        AGT2 --> MTR2["Monitor"]
        DRV2 -- "in_ap" --> SBD2
        MTR2 -- "out_ap" --> SBD2
    end
    DRV2 --> IF2["fixed_point_count_leading_interface"]
    MTR2 --> IF2
    IF2 --> CLZ2["fixed_point_count_leading_zeros"]
    IF2 --> CLO2["fixed_point_count_leading_ones"]
```

### Pass-Through Wrapper Testbenches

The four pass-through wrappers (compare, divide, multiply, shift_rotate)
instantiate the fixed_point* wrapper as the DUT but reuse the sub-module's
existing UVM infrastructure (interface, sequences, scoreboard, test).
This verifies that the wrapper correctly passes parameters and connects
all ports to the inner module.

## Directory Structure

```
fixed_point/
├── hdl/
│   ├── fixed_point_add_subtract.sv              ← add/subtract wrapper (with logic)
│   ├── fixed_point_compare.sv                  ← compare wrapper
│   ├── fixed_point_count_leading_ones.sv         ← CLO wrapper
│   ├── fixed_point_count_leading_zeros.sv        ← CLZ wrapper
│   ├── fixed_point_divide.sv                   ← divide wrapper
│   ├── fixed_point_multiply.sv                 ← multiply wrapper
│   └── fixed_point_shift_rotate.sv              ← shift_rotate wrapper
├── hvl/
│   ├── fixed_point_add_subtract_tb.sv           ← UVM TB top (full custom)
│   ├── fixed_point_add_subtract_hdl_pkg.sv       ← UVM package
│   ├── fixed_point_count_leading_tb.sv          ← UVM TB top (dual-DUT)
│   ├── fixed_point_count_leading_hdl_pkg.sv      ← UVM package
│   ├── fixed_point_compare_tb.sv               ← UVM TB top (reuses compare_hdl_pkg)
│   ├── fixed_point_divide_tb.sv                ← UVM TB top (reuses divide_hdl_pkg)
│   ├── fixed_point_multiply_tb.sv              ← UVM TB top (reuses multiply_hdl_pkg)
│   ├── fixed_point_shift_rotate_tb.sv           ← UVM TB top (reuses shift_rotate_hdl_pkg)
│   ├── fixed_point_hvl_pkg.sv                 ← DPI-C function imports
│   ├── Interface/src/                        ← Custom interfaces
│   │   ├── fixed_point_add_subtract_interface.sv
│   │   └── fixed_point_count_leading_interface.sv
│   ├── Config/src/                           ← Config objects
│   ├── SequenceItems/src/                    ← Sequence items
│   ├── Sequence/src/                         ← Directed + random sequences
│   ├── Sequencer/src/                        ← Sequencer typedefs
│   ├── Driver/src/                           ← UVM drivers
│   ├── Monitor/src/                          ← UVM monitors
│   ├── Agent/src/                            ← UVM agents
│   ├── ScoreBoard/src/                       ← Scoreboards + coverage
│   ├── Environment/src/                      ← UVM environments
│   ├── Test/src/                             ← UVM tests
│   └── CModel/
│       └── fixed_point.c                      ← DPI-C reference implementations
├── inc/
│   └── fixed_point_filelist.mk                ← Build file list
├── add/                                      ← Adder sub-module IP
├── compare/                                  ← Comparator sub-module IP
├── count_leading/                             ← Leading counter sub-module IP
├── divide/                                   ← Divider sub-module IP
├── multiply/                                 ← Multiplier sub-module IP
├── shift_rotate/                              ← Barrel shifter sub-module IP
├── doc/
├── Makefile
└── README.md                                 ← This file
```

## Bugs Found & Fixed

| # | File | Issue | Fix Applied |
|---|------|-------|-------------|
| 1 | `fixed_point_add_subtract.sv` | `.D(32)` hardcoded — wrapper's `D` parameter ignored | Changed to `.D(D)` |
| 2 | `fixed_point_add_subtract.sv` | `.TOP("ripple_carry_add")` hardcoded — wrapper's `TOP` parameter ignored | Changed to `.TOP(TOP)` |
| 3 | `fixed_point_add_subtract.sv` | `.ci(subtract)` — wrapper's `ci` port unused; external carry ignored | Changed to `.ci(subtract ^ ci)` for proper carry/borrow chaining |
| 4 | `fixed_point_add_subtract.sv` | Typo: "Paramter" in comment | Corrected to "Parameter" |
| 5 | `fixed_point_add_subtract.sv` | Missing file header documentation | Added comprehensive header |
| 6 | `fixed_point_compare.sv` | Typo: "defintions" in comment | Corrected to "definitions" |
| 7 | `fixed_point_compare.sv` | Missing file header documentation | Added comprehensive header |
| 8 | `fixed_point_count_leading_ones.sv` | Output comment said "Count of Leading Zeros" (copy-paste) | Corrected to "Count of Leading Ones" |
| 9 | `fixed_point_count_leading_ones.sv` | Missing file header documentation | Added comprehensive header |
| 10 | `fixed_point_count_leading_zeros.sv` | Instance output comment said "Count Leading Ones" | Corrected to "Count Leading Zeros" |
| 11 | `fixed_point_count_leading_zeros.sv` | Missing file header documentation | Added comprehensive header |
| 12 | `fixed_point_divide.sv` | `.TOP("RTL")` hardcoded — wrapper's `TOP` parameter ignored | Changed to `.TOP(TOP)` |
| 13 | `fixed_point_divide.sv` | Missing file header documentation | Added comprehensive header |
| 14 | `fixed_point_multiply.sv` | No `TOP` parameter exposed (inconsistent with divide/shift_rotate) | Added `TOP` parameter with passthrough |
| 15 | `fixed_point_multiply.sv` | `.TOP("RTL")` hardcoded on inner instantiation | Changed to `.TOP(TOP)` |
| 16 | `fixed_point_multiply.sv` | Missing file header documentation | Added comprehensive header |
| 17 | `fixed_point_shift_rotate.sv` | `.TOP("RTL")` hardcoded — wrapper's `TOP` parameter ignored | Changed to `.TOP(TOP)` |
| 18 | `fixed_point_shift_rotate.sv` | Missing file header documentation | Added comprehensive header |

## Build

```bash
# From the fixed_point directory:
make simulate TOP=fixed_point_add_subtract
make simulate TOP=fixed_point_compare
make simulate TOP=FixedPointCountLeading
make simulate TOP=fixed_point_divide
make simulate TOP=fixed_point_multiply
make simulate TOP=fixed_point_shift_rotate
```

## License

Creative Commons Attribution 4.0 International — Kyle D. Gilsdorf