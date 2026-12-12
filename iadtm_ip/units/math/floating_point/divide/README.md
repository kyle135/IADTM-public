# divide — IEEE 754 SP Floating-Point Divider

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

## Overview

The **divide** module implements IEEE 754 single-precision floating-point
division using a 28-step restoring division of the significands.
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
| `invalid`     | Output    | 1     | Signalling NaN input, Inf/Inf, or 0/0 |
| `div_by_zero` | Output    | 1     | Finite nonzero / 0                 |
| `inexact`     | Output    | 1     | Rounded result differs from exact  |

## Algorithm

```
1. sign_res = sign_a XOR sign_b
2. sig = {1, man} (or {0, man} with exponent 1 for a denormal); shift each left
   until bit 23 is 1, lowering its exponent by the shift
3. {sig_a, 27 zeros} / sig_b  (28-step restoring recurrence, 25-bit partial
   remainder): quotient in (2^26, 2^28), remainder non-zero = sticky
4. A quotient of 2^27 or more drops its LSB into sticky; otherwise E is one lower.
   E = (E_a - shift_a) - (E_b - shift_b) + 127, any value
5. Round:    fp_round in mode rm
```

Step 3 needs only 28 quotient bits: with both significands normalised to
[2^23, 2^24) the partial remainder stays below 2 * sig_b < 2^25, so a 28-step
restoring recurrence on a 25-bit remainder gives the same quotient and remainder as a
52-bit divide of {sig_a, 27 zeros} by sig_b. Until 2026-12-01 the unit used a 52-bit
`fixed_point_divide`: `make altera_synth` (Cyclone IV GX `EP4CGX75CF23I7`) gives
2,106 logic elements now against 7,825 then, all combinational. `coprocessor_1`
still holds every FP op for `FPU_LATENCY` cycles, so the timing constraints are
unchanged.

`fp_round`, the rounding stage, is the same function in the add/subtract, multiply
and divide units (keep the three in step): it rounds a 27-bit significand (24 bits,
guard, round) and a sticky bit in mode `rm`, gives a correctly rounded denormal when
the exponent is below 1, and on overflow gives inf, or the largest finite value when
the mode rounds toward zero for that sign. `overflow`: the result rounded with
unbounded exponent is 2^128 or more. `underflow`: tiny before rounding (below 2^-126)
and inexact. `inexact`: the delivered result differs from the exact one (overflow
included; special results are exact).

NaNs follow legacy MIPS, as the FPU's FIR says (Has2008 = 0): fraction bit 22 set marks a
signalling NaN, clear a quiet one. A signalling NaN operand or an invalid operation gives
the default NaN `0x7FBFFFFF` and `invalid`; a quiet NaN operand passes through unchanged
and raises nothing (`a`'s if both are quiet).

`hvl/floating_point_divide_tb.sv` runs 8 directed cases and 2,000 reference vectors
from `../tools/gen_fp_vectors.py` (all rounding modes, denormals, overflow,
division by zero, quiet and signalling NaNs), result and flags (inexact included)
exact (`BUG-066`). On 2026-12-12 the RTL also matched the host's IEEE single-precision
divide (x86 SSE) on 100 million operand pairs in all four rounding modes, results and
all five flags (NaN operands set aside).

## Build

```bash
make verilator_all   # or questa_all, xilinx_all
```

## License

[CERN-OHL-P-2.0](../../../../../LICENSE) — Kyle D. Gilsdorf
