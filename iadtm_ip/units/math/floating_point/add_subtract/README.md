# add_subtract — IEEE 754 SP Floating-Point Adder/Subtractor

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

## Overview

The **add_subtract** module implements IEEE 754 single-precision floating-point
addition and subtraction. When `subtract=0` the module computes `result = a + b`;
when `subtract=1` it computes `result = a - b`.

## Parameters

| Parameter | Type | Default | Description                    |
|-----------|------|---------|--------------------------------|
| `D`       | int  | 32      | Operand width in bits (SP = 32)|

## Ports

| Port        | Direction | Width   | Description                        |
|-------------|-----------|---------|-------------------------------------|
| `subtract`  | Input     | 1       | 0 = add, 1 = subtract              |
| `a`         | Input     | `D`     | Operand A (IEEE 754 SP)            |
| `b`         | Input     | `D`     | Operand B (IEEE 754 SP)            |
| `result`    | Output    | `D`     | IEEE 754 SP result                 |
| `overflow`  | Output    | 1       | Result exceeds max finite value    |
| `underflow` | Output    | 1       | Result magnitude too small         |
| `invalid`   | Output    | 1       | NaN input or Inf-Inf               |

## Algorithm

```
1. Extract:  sign[31], exp[30:23], mantissa[22:0]
2. Classify: NaN (E=0xFF, M!=0), Inf (E=0xFF, M=0), Zero (E=0, M=0)
3. Order:   the larger magnitude {exponent, fraction} is the minuend, so a
             subtraction never borrows; the result takes its sign
4. Align:    shift the smaller mantissa right by |E_a - E_b| (2 extra low bits)
5. Add/Sub:  26-bit mantissa addition; a carry out becomes the new leading 1
6. Normalise: count leading zeros; shift left; adjust exponent; exact zero gives +0
7. Round:    truncate (no sticky bit yet), so results are within 1 ulp of
             round-to-nearest-even (`BUG-066`)
8. Pack:     {sign, exp[7:0], mantissa[22:0]}
```

Denormal results and exponent underflow are not handled; the bench keeps operands
in the normal range.

## Verification

`make verilator_all` runs `hvl/floating_point_add_subtract_tb.sv`: 15 directed cases
(signs, zeros, infinities, NaN, the carry into the exponent, equal-exponent
subtraction in either order, exact cancellation) and 4,000 random sums and
differences checked against the simulator's double arithmetic rounded to single,
within 1 ulp. It exits non-zero on any failure.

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

Creative Commons Attribution 4.0 International — Kyle D. Gilsdorf
