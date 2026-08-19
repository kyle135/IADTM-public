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
| `array` | `array_multiplier.sv` | Array-multiplier placeholder (exact arithmetic behavior) |
| `shift_add` | `shift_add_multiplier.sv` | Shift-add placeholder (exact arithmetic behavior) |
| `booth` | `booth_multiplier.sv` | Booth-style placeholder (exact arithmetic behavior) |
| `wallace` | `wallace_multiplier.sv` | Wallace-tree placeholder (exact arithmetic behavior) |
| `dadda` | `dadda_multiplier.sv` | Dadda-tree placeholder (exact arithmetic behavior) |
| `karatsuba` | `karatsuba_multiplier.sv` | Karatsuba placeholder (exact arithmetic behavior) |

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

The architecture set compiles with iverilog:

```bash
cd iadtm_ip/units/math/fixed_point/multiply
iverilog -g2012 -Wall -s multiply hdl/*.sv -o /tmp/multiply_all.vvp
```

Integration wrapper compiles as well:

```bash
cd iadtm_ip/units/math/fixed_point
iverilog -g2012 -Wall -s fixed_point_multiply \
  hdl/fixed_point_multiply.sv multiply/hdl/*.sv \
  -o /tmp/fixed_point_multiply.vvp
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

Architecture modules are currently implemented as functionally exact behavioral placeholders under each named topology. This keeps interfaces stable and enables immediate integration while synthesis/runtime tuning is completed.
