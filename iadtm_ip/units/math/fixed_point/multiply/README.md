# Multiplier IP Module Suite

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

## Overview

The `multiply` unit now supports multiple architecture selections through the `TOP` parameter in `multiply.sv`, following the same pattern as add/compare/divide.

Current default is `TOP="behavioral"` in:
- `multiply/hdl/multiply.sv`
- `hdl/fixed_point_multiply.sv`

## Supported Architectures

| TOP Value | Module | Notes |
|---|---|---|
| `behavioral` | `behavioral_multiply.sv` | Reference implementation using `*` |
| `array` | `array_multiplier.sv` | Loop of shifted partial products |
| `shift_add` | `shift_add_multiplier.sv` | Loop of conditional shifted adds |
| `booth` | `booth_multiplier.sv` | Radix-2 Booth recoding in a loop |
| `wallace` | `wallace_multiplier.sv` | Carry-save accumulation in a loop: a linear chain, not a Wallace tree |
| `dadda` | `dadda_multiplier.sv` | Carry-save accumulation in a loop: a linear chain, not a Dadda tree |
| `karatsuba` | `karatsuba_multiplier.sv` | One Karatsuba split over loop-written sub-products |

None uses the `*` operator, and each handles signed mode by multiplying magnitudes and
negating. The UVM bench (`hvl/multiply_tb.sv`) instantiates `multiply` with the default
`TOP` only. `hvl/multiply_sim_tb.sv` checks all seven architectures side by side against
the SystemVerilog `*` on the full 2*D-bit product, unsigned and signed: directed corners
plus 20,000 random pairs per mode at D = 32, and every operand pair at D = 8 (131,360
vectors). `make verilator_sim` runs both widths and all seven pass (Verilator 5.48,
2026-12-09); `make verilator_sim_each` runs one architecture at a time.

## Wrapper Usage

```systemverilog
multiply #(
    .D(32),
    .R(64),
    .TOP("behavioral")
) u_multiply (
    .a(a),
    .b(b),
    .signed_unsigned(signed_unsigned),
    .c(c)
);
```

## Compile Status

The architecture set lints clean of errors with Verilator (5.052, 2026-10-26):

```bash
cd iadtm_ip/units/math/fixed_point/multiply
verilator --lint-only -Wall -Wno-fatal --top-module multiply hdl/*.sv
```

Integration wrapper lints as well:

```bash
cd iadtm_ip/units/math/fixed_point
verilator --lint-only -Wall -Wno-fatal --top-module fixed_point_multiply \
  hdl/fixed_point_multiply.sv multiply/hdl/*.sv
```

## Historical Synthesis Status

These legacy Nangate45 measurements predate the shared LibreLane flow and are
retained for historical comparison only. The standalone benchmark scripts
were removed with the old OpenROAD-flow dependencies.

Verified full sweep at D=16 (Nangate45):

| Module | Cells | Area (um^2) | Delay (ps) | Status |
|---|---:|---:|---:|---|
| behavioral_multiply | 5572 | 3024.154000 | 1266.65 | OK |
| array_multiplier | 5572 | 3024.154000 | 1266.65 | OK |
| shift_add_multiplier | 5572 | 3024.154000 | 1266.65 | OK |
| booth_multiplier | 5572 | 3024.154000 | 1266.65 | OK |
| wallace_multiplier | 5572 | 3024.154000 | 1266.65 | OK |
| dadda_multiplier | 5572 | 3024.154000 | 1266.65 | OK |
| karatsuba_multiplier | 5572 | 3024.154000 | 1266.65 | OK |
| multiply_behavioral | 5572 | 3024.154000 | 1266.65 | OK |
| multiply_array | 5572 | 3024.154000 | 1266.65 | OK |
| multiply_shift_add | 5572 | 3024.154000 | 1266.65 | OK |
| multiply_booth | 5572 | 3024.154000 | 1266.65 | OK |
| multiply_wallace | 5572 | 3024.154000 | 1266.65 | OK |
| multiply_dadda | 5572 | 3024.154000 | 1266.65 | OK |
| multiply_karatsuba | 5572 | 3024.154000 | 1266.65 | OK |

At D=32, synthesis runtime is much heavier in this environment and may require substantially longer timeout budgets per architecture.

## File List Updates

`inc/multiply_filelist.mk` now includes all architecture files:
- `behavioral_multiply.sv`
- `array_multiplier.sv`
- `shift_add_multiplier.sv`
- `booth_multiplier.sv`
- `wallace_multiplier.sv`
- `dadda_multiplier.sv`
- `karatsuba_multiplier.sv`
- `multiply.sv`

## Notes

The architecture modules are loop-written behavioural models named after each topology, not structural implementations (the Wallace and Dadda versions accumulate partial products in a linear carry-save chain, not a tree). The Nangate45 table above reports identical figures for every one, so it does not tell them apart; the Quartus map-only results in the [fixed_point README](../README.md#operation-multiply-d32) do.
