# divide — IEEE 754 SP Floating-Point Divider

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

## Overview

The **divide** module implements IEEE 754 single-precision floating-point
division using 24-bit restoring integer division on the significands.
It computes `result = a / b` and raises `div_by_zero` when dividing a
finite nonzero value by zero.

## Parameters

| Parameter | Type | Default | Description                    |
|-----------|------|---------|--------------------------------|
| `D`       | int  | 32      | Operand width in bits (SP = 32)|

## Ports

| Port          | Direction | Width | Description                        |
|---------------|-----------|-------|------------------------------------|
| `rm`          | Input     | 2     | Rounding mode (FCSR.RM): 0 nearest-even, 1 toward zero, 2 toward +inf, 3 toward -inf |
| `a`           | Input     | `D`   | Dividend (IEEE 754 SP)             |
| `b`           | Input     | `D`   | Divisor  (IEEE 754 SP)             |
| `result`      | Output    | `D`   | IEEE 754 SP quotient               |
| `overflow`    | Output    | 1     | Result exceeds max finite value    |
| `underflow`   | Output    | 1     | Result magnitude too small         |
| `invalid`     | Output    | 1     | NaN input, Inf/Inf, or 0/0         |
| `div_by_zero` | Output    | 1     | Finite nonzero / 0                 |
| `inexact`     | Output    | 1     | Rounded result differs from exact  |

## Algorithm

```
1. sign_res = sign_a XOR sign_b
2. sig = {1, man} (or {0, man} with exponent 1 for a denormal); shift each left
   until bit 23 is 1, lowering its exponent by the shift
3. {sig_a, 27 zeros} / sig_b  (52-bit fixed_point_divide): quotient in
   (2^26, 2^28), remainder non-zero = sticky
4. A quotient of 2^27 or more drops its LSB into sticky; otherwise E is one lower.
   E = (E_a - shift_a) - (E_b - shift_b) + 127, any value
5. Round:    fp_round in mode rm
```

`fp_round`, the rounding stage, is the same function in the add/subtract, multiply
and divide units (keep the three in step): it rounds a 27-bit significand (24 bits,
guard, round) and a sticky bit in mode `rm`, gives a correctly rounded denormal when
the exponent is below 1, and on overflow gives inf, or the largest finite value when
the mode rounds toward zero for that sign. `overflow`: the result rounded with
unbounded exponent is 2^128 or more. `underflow`: tiny before rounding (below 2^-126)
and inexact. `inexact`: the delivered result differs from the exact one (overflow
included; special results are exact). An invalid operation gives `0xFFC00000`.

`hvl/floating_point_divide_tb.sv` runs 8 directed cases and 2,000 reference vectors
from `../tools/gen_fp_vectors.py` (all rounding modes, denormals, overflow,
division by zero), result and flags (inexact included) exact (`BUG-066`).

## Build

```bash
make questa_all
```

## License

Creative Commons Attribution 4.0 International — Kyle D. Gilsdorf
