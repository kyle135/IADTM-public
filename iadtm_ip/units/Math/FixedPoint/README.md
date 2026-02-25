# FixedPoint — Fixed-Point Arithmetic IP Library

## Overview

The **FixedPoint** library is a collection of parameterized, purely
combinational fixed-point arithmetic modules. Each operation is implemented
as a standalone sub-module (Add, Compare, CountLeading, Divide, Multiply,
ShiftRotate) and exposed through a thin **integration wrapper** at the
FixedPoint level (`FixedPoint*.sv`). The wrappers provide a consistent
namespace and parameter interface for SoC integration.

## Block Diagram

```mermaid
graph TB
    subgraph FixedPoint Integration Wrappers
        FPAS["FixedPointAddSubtract"]
        FPC["FixedPointCompare"]
        FPCLO["FixedPointCountLeadingOnes"]
        FPCLZ["FixedPointCountLeadingZeros"]
        FPD["FixedPointDivide"]
        FPM["FixedPointMultiply"]
        FPSR["FixedPointShiftRotate"]
    end

    subgraph Sub-Module IPs
        ADD["Add&#10;(7 architectures)"]
        CMP["Compare"]
        CLO["CountLeadingOnes"]
        CLZ["CountLeadingZeros"]
        DIV["Divide"]
        MUL["Multiply"]
        SR["ShiftRotate"]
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
| `FixedPointAddSubtract` | `Add` | b-inversion + ci XOR for subtract mode | `D`, `TOP` |
| `FixedPointCompare` | `Compare` | Pass-through | `D` |
| `FixedPointCountLeadingOnes` | `CountLeadingOnes` | Pass-through | `D`, `C` |
| `FixedPointCountLeadingZeros` | `CountLeadingZeros` | Pass-through | `D`, `C` |
| `FixedPointDivide` | `Divide` | Pass-through | `D`, `R`, `TOP` |
| `FixedPointMultiply` | `Multiply` | Pass-through | `D`, `R`, `TOP` |
| `FixedPointShiftRotate` | `ShiftRotate` | Pass-through | `D`, `S`, `TOP` |

## FixedPointAddSubtract

The only wrapper with added logic. Implements combined add/subtract using
two's complement:

```
b_add_sub = subtract ? ~b : b
ci_to_Add = subtract ^ ci
```

| Mode | Computation |
|------|------------|
| Add (`subtract=0`, `ci=0`) | `a + b` |
| Add with carry (`subtract=0`, `ci=1`) | `a + b + 1` |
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

## FixedPointCompare

### Ports

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `a` | In | `D` | First operand |
| `b` | In | `D` | Second operand |
| `signed_unsigned` | In | 1 | 0 = unsigned, 1 = signed comparison |
| `gt` | Out | 1 | Greater-than flag |
| `eq` | Out | 1 | Equal flag |
| `lt` | Out | 1 | Less-than flag |

## FixedPointCountLeadingZeros / FixedPointCountLeadingOnes

### Ports

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `a` | In | `D` | Input vector |
| `c` | Out | `C` | Count of leading zeros (CLZ) or ones (CLO) |

## FixedPointDivide

### Ports

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `a` | In | `D` | Dividend |
| `b` | In | `D` | Divisor |
| `signed_unsigned` | In | 1 | 0 = unsigned, 1 = signed division |
| `c` | Out | `R` | Quotient |

## FixedPointMultiply

### Ports

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `a` | In | `D` | Multiplicand |
| `b` | In | `D` | Multiplier |
| `signed_unsigned` | In | 1 | 0 = unsigned, 1 = signed multiplication |
| `c` | Out | `R` | Full-width product |

## FixedPointShiftRotate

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
| **Add** | 7 adder architectures (RippleCarry, CarryLookAhead, BlockCLA, CarrySkip, CarrySave, CarrySelect, CLAGenerator) | Yes | Yes |
| **Compare** | Signed/unsigned comparator producing gt/eq/lt | Yes | Yes |
| **CountLeading** | Hierarchical leading-zero and leading-one counters | Yes (dual-DUT) | Yes |
| **Divide** | Signed/unsigned integer divider | Yes | Yes |
| **Multiply** | Signed/unsigned integer multiplier | Yes | Yes |
| **ShiftRotate** | Barrel shifter with logical/arithmetic/circular modes | Yes | Yes |

## Verification Environment

### Wrapper-Level UVM Testbenches

Each integration wrapper has its own UVM testbench at the FixedPoint level:

| Testbench | Approach | TB Top File |
|-----------|----------|-------------|
| **FixedPointAddSubtract** | Full custom UVM (unique subtract/ci logic) | `hvl/FixedPointAddSubtract_tb.sv` |
| **FixedPointCountLeading** | Full custom UVM (dual-DUT CLZ + CLO) | `hvl/FixedPointCountLeading_tb.sv` |
| **FixedPointCompare** | Reuses `CompareHDL_pkg` | `hvl/FixedPointCompare_tb.sv` |
| **FixedPointDivide** | Reuses `DivideHDL_pkg` | `hvl/FixedPointDivide_tb.sv` |
| **FixedPointMultiply** | Reuses `MultiplyHDL_pkg` | `hvl/FixedPointMultiply_tb.sv` |
| **FixedPointShiftRotate** | Reuses `ShiftRotateHDL_pkg` | `hvl/FixedPointShiftRotate_tb.sv` |

### FixedPointAddSubtract UVM Architecture

```mermaid
graph TB
    subgraph UVM Environment
        TEST["FixedPointAddSubtractTest"] --> ENV["FixedPointAddSubtractEnvironment"]
        ENV --> AGT["FixedPointAddSubtractAgent"]
        ENV --> SBD["FixedPointAddSubtractScoreBoard"]
        AGT --> SQR["Sequencer"]
        AGT --> DRV["Driver"]
        AGT --> MTR["Monitor"]
        SQR --> SEQ_D["DirectedSequence&#10;(20 vectors)"]
        SQR --> SEQ_R["RandomSequence"]
        DRV -- "in_ap" --> SBD
        MTR -- "out_ap" --> SBD
    end
    DRV --> IF["FixedPointAddSubtractInterface"]
    MTR --> IF
    IF --> DUT["FixedPointAddSubtract&#10;→ Add"]
```

### FixedPointAddSubtract UVM Component Files

| File | Class | Description |
|------|-------|-------------|
| `hvl/Interface/src/FixedPointAddSubtractInterface.sv` | Interface | Bundles subtract, a, b, ci, signed_unsigned, c, co |
| `hvl/Config/src/FixedPointAddSubtractConfig.svh` | Config | D=32, num_tests=1000, capture event |
| `hvl/SequenceItems/src/FixedPointAddSubtractSequenceItem.svh` | SequenceItem | rand subtract/a/b/ci/su + result c/co |
| `hvl/Sequence/src/FixedPointAddSubtractSequence.svh` | Directed + Random | 20 directed vectors covering add/subtract/carry/borrow |
| `hvl/Driver/src/FixedPointAddSubtractDriver.svh` | Driver | Drives interface, triggers capture |
| `hvl/Monitor/src/FixedPointAddSubtractMonitor.svh` | Monitor | Waits capture, samples c/co |
| `hvl/Agent/src/FixedPointAddSubtractAgent.svh` | Agent | Standard agent |
| `hvl/ScoreBoard/src/FixedPointAddSubtractScoreBoard.svh` | ScoreBoard | 33-bit reference model, cross coverage |
| `hvl/Environment/src/FixedPointAddSubtractEnvironment.svh` | Environment | Wires agent to scoreboard |
| `hvl/Test/src/FixedPointAddSubtractTest.svh` | Test | Runs directed then random |
| `hvl/FixedPointAddSubtractHDL_pkg.sv` | Package | Dependency-ordered includes |

### FixedPointCountLeading UVM Architecture

```mermaid
graph TB
    subgraph UVM Environment
        TEST2["FixedPointCountLeadingTest"] --> ENV2["FixedPointCountLeadingEnvironment"]
        ENV2 --> AGT2["Agent"]
        ENV2 --> SBD2["ScoreBoard"]
        AGT2 --> DRV2["Driver"]
        AGT2 --> MTR2["Monitor"]
        DRV2 -- "in_ap" --> SBD2
        MTR2 -- "out_ap" --> SBD2
    end
    DRV2 --> IF2["FixedPointCountLeadingInterface"]
    MTR2 --> IF2
    IF2 --> CLZ2["FixedPointCountLeadingZeros"]
    IF2 --> CLO2["FixedPointCountLeadingOnes"]
```

### Pass-Through Wrapper Testbenches

The four pass-through wrappers (Compare, Divide, Multiply, ShiftRotate)
instantiate the FixedPoint* wrapper as the DUT but reuse the sub-module's
existing UVM infrastructure (interface, sequences, scoreboard, test).
This verifies that the wrapper correctly passes parameters and connects
all ports to the inner module.

## Directory Structure

```
FixedPoint/
├── hdl/
│   ├── FixedPointAddSubtract.sv              ← Add/subtract wrapper (with logic)
│   ├── FixedPointCompare.sv                  ← Compare wrapper
│   ├── FixedPointCountLeadingOnes.sv         ← CLO wrapper
│   ├── FixedPointCountLeadingZeros.sv        ← CLZ wrapper
│   ├── FixedPointDivide.sv                   ← Divide wrapper
│   ├── FixedPointMultiply.sv                 ← Multiply wrapper
│   └── FixedPointShiftRotate.sv              ← ShiftRotate wrapper
├── hvl/
│   ├── FixedPointAddSubtract_tb.sv           ← UVM TB top (full custom)
│   ├── FixedPointAddSubtractHDL_pkg.sv       ← UVM package
│   ├── FixedPointCountLeading_tb.sv          ← UVM TB top (dual-DUT)
│   ├── FixedPointCountLeadingHDL_pkg.sv      ← UVM package
│   ├── FixedPointCompare_tb.sv               ← UVM TB top (reuses CompareHDL_pkg)
│   ├── FixedPointDivide_tb.sv                ← UVM TB top (reuses DivideHDL_pkg)
│   ├── FixedPointMultiply_tb.sv              ← UVM TB top (reuses MultiplyHDL_pkg)
│   ├── FixedPointShiftRotate_tb.sv           ← UVM TB top (reuses ShiftRotateHDL_pkg)
│   ├── FixedPoint_HVL_pkg.sv                 ← DPI-C function imports
│   ├── Interface/src/                        ← Custom interfaces
│   │   ├── FixedPointAddSubtractInterface.sv
│   │   └── FixedPointCountLeadingInterface.sv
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
│       └── FixedPoint.c                      ← DPI-C reference implementations
├── inc/
│   └── FixedPoint_filelist.mk                ← Build file list
├── Add/                                      ← Adder sub-module IP
├── Compare/                                  ← Comparator sub-module IP
├── CountLeading/                             ← Leading counter sub-module IP
├── Divide/                                   ← Divider sub-module IP
├── Multiply/                                 ← Multiplier sub-module IP
├── ShiftRotate/                              ← Barrel shifter sub-module IP
├── doc/
├── Makefile
└── README.md                                 ← This file
```

## Bugs Found & Fixed

| # | File | Issue | Fix Applied |
|---|------|-------|-------------|
| 1 | `FixedPointAddSubtract.sv` | `.D(32)` hardcoded — wrapper's `D` parameter ignored | Changed to `.D(D)` |
| 2 | `FixedPointAddSubtract.sv` | `.TOP("RippleCarryAdd")` hardcoded — wrapper's `TOP` parameter ignored | Changed to `.TOP(TOP)` |
| 3 | `FixedPointAddSubtract.sv` | `.ci(subtract)` — wrapper's `ci` port unused; external carry ignored | Changed to `.ci(subtract ^ ci)` for proper carry/borrow chaining |
| 4 | `FixedPointAddSubtract.sv` | Typo: "Paramter" in comment | Corrected to "Parameter" |
| 5 | `FixedPointAddSubtract.sv` | Missing file header documentation | Added comprehensive header |
| 6 | `FixedPointCompare.sv` | Typo: "defintions" in comment | Corrected to "definitions" |
| 7 | `FixedPointCompare.sv` | Missing file header documentation | Added comprehensive header |
| 8 | `FixedPointCountLeadingOnes.sv` | Output comment said "Count of Leading Zeros" (copy-paste) | Corrected to "Count of Leading Ones" |
| 9 | `FixedPointCountLeadingOnes.sv` | Missing file header documentation | Added comprehensive header |
| 10 | `FixedPointCountLeadingZeros.sv` | Instance output comment said "Count Leading Ones" | Corrected to "Count Leading Zeros" |
| 11 | `FixedPointCountLeadingZeros.sv` | Missing file header documentation | Added comprehensive header |
| 12 | `FixedPointDivide.sv` | `.TOP("RTL")` hardcoded — wrapper's `TOP` parameter ignored | Changed to `.TOP(TOP)` |
| 13 | `FixedPointDivide.sv` | Missing file header documentation | Added comprehensive header |
| 14 | `FixedPointMultiply.sv` | No `TOP` parameter exposed (inconsistent with Divide/ShiftRotate) | Added `TOP` parameter with passthrough |
| 15 | `FixedPointMultiply.sv` | `.TOP("RTL")` hardcoded on inner instantiation | Changed to `.TOP(TOP)` |
| 16 | `FixedPointMultiply.sv` | Missing file header documentation | Added comprehensive header |
| 17 | `FixedPointShiftRotate.sv` | `.TOP("RTL")` hardcoded — wrapper's `TOP` parameter ignored | Changed to `.TOP(TOP)` |
| 18 | `FixedPointShiftRotate.sv` | Missing file header documentation | Added comprehensive header |

## Build

```bash
# From the FixedPoint directory:
make simulate TOP=FixedPointAddSubtract
make simulate TOP=FixedPointCompare
make simulate TOP=FixedPointCountLeading
make simulate TOP=FixedPointDivide
make simulate TOP=FixedPointMultiply
make simulate TOP=FixedPointShiftRotate
```

## License

Creative Commons Attribution 4.0 International — Kyle D. Gilsdorf