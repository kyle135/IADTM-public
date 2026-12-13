# add_subtract — IEEE 754 SP Floating-Point Adder/Subtractor

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

## Overview

The **add_subtract** module implements IEEE 754 floating-point (binary32 at `D = 32`, binary64 at `D = 64`)
addition and subtraction. When `subtract=0` the module computes `result = a + b`;
when `subtract=1` it computes `result = a - b`.

## Parameters

| Parameter | Type | Default | Description                    |
|-----------|------|---------|--------------------------------|
| `D`       | int  | 32      | 32 (binary32) or 64 (binary64) |

## Ports

| Port        | Direction | Width   | Description                        |
|-------------|-----------|---------|-------------------------------------|
| `subtract`  | Input     | 1       | 0 = add, 1 = subtract              |
| `rm`        | Input     | 2       | Rounding mode (FCSR.RM): 0 nearest-even, 1 toward zero, 2 toward +inf, 3 toward -inf |
| `a`         | Input     | `D`     | Operand A (IEEE 754, D bits)       |
| `b`         | Input     | `D`     | Operand B (IEEE 754, D bits)       |
| `result`    | Output    | `D`     | IEEE 754 result                    |
| `overflow`  | Output    | 1       | Result exceeds max finite value    |
| `underflow` | Output    | 1       | Result magnitude too small         |
| `invalid`   | Output    | 1       | Signalling NaN input or Inf-Inf    |
| `inexact`   | Output    | 1       | Rounded result differs from exact  |

## Algorithm

```
1. Extract:  sign[31], exp[30:23], mantissa[22:0]; a denormal has exponent 1 and
             no implicit 1
2. Classify: NaN (E=0xFF, M!=0), Inf (E=0xFF, M=0), Zero (E=0, M=0)
3. Order:    the larger magnitude {exponent, fraction} is the minuend, so a
             subtraction never borrows; the result takes its sign
4. Align:    extend both significands by guard, round and sticky (27 bits) and
             shift the smaller right by |E_a - E_b|; shifted-out bits go to sticky
5. Add/Sub:  28 bits with the carry
6. Normalise: a carry shifts right 1 (keeping the sticky); otherwise shift left to
             bring the leading 1 to bit 26. An exact zero is +0 (-0 for two -0
             operands, or for opposite signs when rm rounds toward -inf)
7. Round:    fp_round in mode rm (below)
```

`fp_round`, the rounding stage, is the same function in the add/subtract, multiply
and divide units, and `coprocessor_1`'s `fp_convert_d` a binary32 copy (keep the four in step): it rounds a 27-bit significand (24 bits,
guard, round) and a sticky bit in mode `rm`, gives a correctly rounded denormal when
the exponent is below 1, and on overflow gives inf, or the largest finite value when
the mode rounds toward zero for that sign. `overflow`: the result rounded with
unbounded exponent is 2^128 or more. `underflow`: tiny before rounding (below 2^-126)
and inexact. `inexact`: the delivered result differs from the exact one (overflow
included; special results are exact).

The figures above are for `D = 32`; at `D = 64` the significand is 53 bits, the leading 1 goes to bit 55 and the bias is 1023.

NaNs follow legacy MIPS, as the FPU's FIR says (Has2008 = 0): the fraction's top bit (22, or 51 at `D = 64`) set marks a
signalling NaN, clear a quiet one. A signalling NaN operand or an invalid operation gives
the default NaN `0x7FBFFFFF` (`0x7FF7FFFFFFFFFFFF` at `D = 64`) and `invalid`; a quiet NaN operand passes through unchanged
and raises nothing (`a`'s if both are quiet; `b` as given, its sign not flipped by a subtract).

## Verification

`make verilator_all` runs `hvl/floating_point_add_subtract_tb.sv`: 15 directed cases
(signs, zeros, infinities, NaN, the carry into the exponent, equal-exponent
subtraction in either order, exact cancellation); 4,000 random sums and differences
checked against the simulator's double arithmetic rounded to single (53 >= 2*24+2
bits, so that is the correctly rounded result), exactly; and 3,000 reference vectors
(`hvl/floating_point_add_subtract_vectors.svh`, written by `../tools/gen_fp_vectors.py`
from an exact rational reference) in all four rounding modes, with ties, denormal
operands and results, overflow, zeros and specials, result and flags (inexact
included) exact. It exits non-zero on any failure.

2026-11-30 (`BUG-066`): the unit truncated, mishandled denormal operands (exponent 0
instead of 1), wrapped on overflow and on denormal results, and ignored the rounding
mode. `../tools/fp_model.py`, a bit-level Python model of the new datapath, matches
the exact reference in 200,000 cases per operation in all rounding modes and numpy's
float32 in 1,000,000 per operation, and every planted rounding bug it was tried with
fails it.

2026-11-19 (`BUG-050`): the carry case packed the carry bit as the top fraction bit
and skipped bit 23, so 1.0 + 1.0 gave 3.0 (`ADD.S` in `mips32_1`); the operand order
compared exponents only, so 1.0 - 1.5 wrapped; and 3.0 - 3.0 gave 2.0. The old unit
fails 8 of the bench's 16 checks (160 of the 4,000 random cases); the fixed one passes
all of them.

## Build

```bash
# From the add_subtract directory:
make questa_all
```

## License

[CERN-OHL-P-2.0](../../../../../LICENSE) — Kyle D. Gilsdorf
