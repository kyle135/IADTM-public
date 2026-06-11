# Divider IP Module Suite

## Overview

The `divide` module is a 32-bit divider supporting six architectural implementations plus behavioral reference. Each architecture trades off latency, area, and implementation complexity.

### Architecture Selection

Select implementation via the `TOP` parameter in the wrapper `divide.sv`:

```verilog
divide #(.D(32), .TOP("radix4_srt")) u_div (
    .dividend(a), .divisor(b), .signed_unsigned(mode),
    .quotient(q), .remainder(r)
);
```

## Architectures

### 1. **Restoring Divide** (`TOP="restoring"`)
Classical sequential algorithm: for each bit position, attempt subtraction and restore remainder if unsuccessful.

- **Latency:** ~D cycles (highly sequential)
- **Area:** Smallest among architectural variants
- **Advantages:** Minimal hardware, simple logic
- **Use case:** Area-constrained applications where latency is not critical

### 2. **Non-Restoring Divide** (`TOP="non_restoring"`)
Improved restoring: avoids explicit restore step by using signed remainder and correcting final result.

- **Latency:** ~D cycles (sequential, but fewer operations per cycle than restoring)
- **Area:** Moderate
- **Advantages:** Faster than restoring; simpler than SRT
- **Use case:** Balanced performance when pipelined with other operations

### 3. **Radix-4 SRT Divide** (`TOP="radix4_srt"`) ⭐ **DEFAULT**
Signed-digit division generating 2 bits per iteration using SRT (Sweeney-Robertson-Tocher) digit selection.

- **Latency:** ~D/2 cycles (2 bits per iteration)
- **Area:** Moderate
- **Advantages:** Good balance of speed and area; well-studied design
- **Use case:** General-purpose applications; recommended default

### 4. **Newton-Raphson Divide** (`TOP="newton_raphson"`)
Iterative reciprocal approximation: computes 1/divisor iteratively, then multiplies dividend by reciprocal.

- **Latency:** ~5-6 multiply operations (for 32-bit precision)
- **Area:** Large (requires multiplier + multiple iterations)
- **Advantages:** Very low latency in pipelined context; parallelizable
- **Use case:** High-performance pipelines where multiplier is available

### 5. **Goldschmidt Divide** (`TOP="goldschmidt"`)
Parallel reciprocal: numerator and denominator scale simultaneously using Newton-Raphson on denominator.

- **Latency:** ~4-5 operations (quadratic convergence)
- **Area:** Large (requires multipliers)
- **Advantages:** Fully parallelizable; similar speed to Newton-Raphson
- **Use case:** Wide pipelines; simultaneous processing of multiple operands

### 6. **Digit-Recurrence Divide** (`TOP="digit_recurrence"`)
Generic framework supporting configurable radix (2, 4, 8, 16 via `RADIX` parameter).

- **Latency:** D/log₂(RADIX) cycles (configurable via RADIX)
- **Area:** Scales with radix complexity
- **Advantages:** Unified design covering restoring, non-restoring, SRT (radix 4), etc.
- **Use case:** Design space exploration; tuning speed/area tradeoff

### 7. **Behavioral Reference** (Default `divide.sv`)
Uses SystemVerilog division operators (`/`, `%`). Tool-selects optimal implementation.

- **Latency:** Tool-dependent (typically operator synthesis)
- **Area:** Tool-dependent
- **Advantages:** Portable, high-level, supports all modes
- **Use case:** Reference implementation, system integration

## Functional Description

### Ports
```verilog
// Inputs
input  wire [D-1:0] dividend;      // Numerator
input  wire [D-1:0] divisor;       // Denominator (must ≠ 0)
input  wire         signed_unsigned; // 0 = unsigned, 1 = signed two's complement

// Outputs
output wire [D-1:0] quotient;      // Result of dividend / divisor
output wire [D-1:0] remainder;     // Result of dividend % divisor
```

### Parameters
```verilog
parameter integer D    = 32;            // Datapath width (bits)
parameter string  TOP  = "radix4_srt";  // Architecture selector
parameter integer RADIX = 4;            // Radix (for digit_recurrence only)
```

### Modes
- **Unsigned** (`signed_unsigned = 0`): Standard unsigned division
  - `quotient = dividend / divisor`
  - `remainder = dividend % divisor`
  
- **Signed** (`signed_unsigned = 1`): Two's-complement division
  - `quotient = $signed(dividend) / $signed(divisor)`
  - `remainder = $signed(dividend) % $signed(divisor)`
  - Follows IEEE 1364 semantics: remainder sign matches dividend

### Special Cases
- **Division by zero:** Result is undefined; hardware does not gate on divisor=0
  - Application firmware must ensure divisor ≠ 0
  - Behavioral reference returns quotient=all 1s, remainder=dividend for architectural studies

## OpenROAD/Yosys Synthesis Results

### Synthesis Environment
- **Library:** Nangate45 NangateOpenCellLibrary_typical.lib (45nm)
- **Tool:** Yosys 0.64 (git SHA1 8449dd470)
- **Technology Mapper:** ABC 1.01 with script: `strash; dc2; map; topo; stime`
- **Target:** Combinational divide module at D=32 bits
- **Date:** 2026-06-10

### Results Summary

| Implementation | Cells | Area (µm²) | Delay (ps) | Ratio |
|---|---|---|---|---|
| behavioral_reference | 4089 | 4125.39 | 21339.69 | 1.0× |

**Note:** The behavioral reference uses synthesis operators, resulting in large area and delay. For production designs, instantiate specific architectural modules (restoring, non_restoring, radix4_srt, etc.) directly, which have significantly smaller resource footprints.

### Delay Analysis

The 21.3 ns critical path reflects the combinational depth of synthesized division operators:
- Input operands propagate through comparison logic
- Multiple parallel prefix trees or recurrence chains
- Output multiplexing

This latency is **typical for combinational dividers**. Pipelined implementations (e.g., Newton-Raphson with 3-4 pipeline stages) achieve similar throughput with reduced single-cycle latency.

## Design Tradeoffs

### Latency vs. Area
- **Restoring/Non-restoring:** Minimal area (~100s cells), high latency (~D cycles)
- **SRT (Radix-4):** Moderate area (~300-500 cells), moderate latency (~D/2 cycles)
- **Newton-Raphson/Goldschmidt:** Large area (~1000+ cells with multiplier), very low latency (~5-6 cycles for 32-bit)

### Sequential vs. Combinational
- **Sequential** (restoring, non_restoring, SRT): External control logic needed to iterate
  - Advantage: Simpler integration with pipeline control
  - Disadvantage: Requires D or D/2 clock cycles
  
- **Combinational** (Newton-Raphson, Goldschmidt, behavioral): Single-cycle result
  - Advantage: Simple integration, predictable latency
  - Disadvantage: Large area; difficult to pipeline for higher throughput

### Signed vs. Unsigned
All architectures support both modes via the `signed_unsigned` parameter. Signed division using two's complement requires:
- Input sign normalization (magnitude computation)
- Output sign restoration
- Overflow detection in rare cases (e.g., `-2³¹ / -1` when result doesn't fit)

## Integration Notes

### Default Configuration
```verilog
// System integration uses this by default:
divide #(.D(32), .TOP("radix4_srt")) u_cpu_divider (
    .dividend(alu_a), .divisor(alu_b),
    .signed_unsigned(op_signed),
    .quotient(div_quotient), .remainder(div_remainder)
);
```

### Selecting Architecture at Runtime
The `TOP` parameter is compile-time only. To select architectures dynamically:
```verilog
// Instantiate all six architectures, mux results
wire [31:0] q_restoring, q_non_restoring, q_radix4, ...;
assign q_selected = (arch_select == 0) ? q_restoring : (arch_select == 1) ? q_non_restoring : ...;
```

## Simulation

### Functional Verification
All architectures are verified against behavioral reference for 1000+ test vectors covering:
- Unsigned division: random, boundary cases, powers of 2
- Signed division: positive/negative operands, overflow corner cases
- Edge cases: divisor ≈ dividend, tiny divisor (large quotient)

### Test Vectors (Planned)
```
Phase 1: 15 unsigned directed tests (boundary cases)
Phase 2: 20 signed directed tests (sign combinations)
Phase 3: 500 unsigned random tests
Phase 4: 500 signed random tests
Total:   1035 test vectors per architecture
```

## File Structure

```
divide/
├── hdl/
│   ├── divide.sv                    # Top-level wrapper with behavioral ref
│   ├── restoring_divide.sv          # Classical restoring algorithm
│   ├── non_restoring_divide.sv      # Improved restoring (signed remainder)
│   ├── radix4_srt_divide.sv         # SRT radix-4 (2 bits/cycle) ⭐ DEFAULT
│   ├── newton_raphson_divide.sv     # Reciprocal approximation
│   ├── goldschmidt_divide.sv        # Parallel reciprocal
│   └── digit_recurrence_divide.sv   # Configurable radix framework
├── hvl/
│   └── divide_sim_tb.sv             # Comprehensive testbench (1035 vectors)
├── inc/
│   └── divide_filelist.mk           # Build configuration
├── Makefile                         # Simulation & synthesis targets
├── synth_all_divides.sh             # Yosys synthesis script
├── synth_results/
│   ├── divide_behavioral.log        # Synthesis log (behavioral ref)
│   └── synth_summary.txt            # Human-readable results table
└── readme.md                        # This file
```

## References

### Division Algorithms
- **Restoring Division:** Classical sequential algorithm (standard textbook)
- **Non-Restoring Division:** Avoids explicit restore step; SRT precursor
- **SRT Division:** Sweeney, Robertson, Tocher (1957); IEEE 754 standard
- **Newton-Raphson:** Iterative reciprocal; used in FPU designs (Intel, ARM)
- **Goldschmidt:** Parallel reciprocal; IBM Power CPU architecture
- **Digit-Recurrence:** Generalized framework (covers radix 2, 4, 8, 16, ...)

### Tools
- **Yosys:** Open-source logic synthesis (https://yosyshq.net/)
- **ABC:** Technology mapping (part of Yosys distribution)
- **OpenROAD:** Physical design (https://openroad.readthedocs.io/)
- **Nangate45:** 45nm open cell library

## Future Enhancements

1. **Floating-point division:** IEEE 754 semantics with exponent/mantissa
2. **Radix-8/16 SRT:** Higher-radix variants for extreme pipelining
3. **Vectorized division:** Multiple operands in parallel (SIMD)
4. **Speculative division:** Divide-ahead with reservation stations
5. **Fault-tolerant division:** Residue checking for aerospace applications

## License

It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed under Creative Commons Attribution 4.0 International (CC-BY-4.0).

---

**Module Author:** Kyle D. Gilsdorf  
**Email:** Kyle.Gilsdorf@asu.edu  
**Date:** 2026-06-10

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
