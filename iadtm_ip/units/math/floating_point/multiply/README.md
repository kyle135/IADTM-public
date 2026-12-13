# multiply — IEEE 754 SP Floating-Point Multiplier

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

## Overview

The **multiply** module implements IEEE 754 floating-point (binary32 at `D = 32`, binary64 at `D = 64`)
multiplication. It computes `result = a * b`.

## Parameters

| Parameter | Type | Default | Description                    |
|-----------|------|---------|--------------------------------|
| `D`       | int  | 32      | 32 (binary32) or 64 (binary64) |

## Ports

| Port        | Direction | Width | Description                        |
|-------------|-----------|-------|------------------------------------|
| `rm`        | Input     | 2     | Rounding mode (FCSR.RM): 0 nearest-even, 1 toward zero, 2 toward +inf, 3 toward -inf |
| `a`         | Input     | `D`   | Operand A (IEEE 754, D bits)       |
| `b`         | Input     | `D`   | Operand B (IEEE 754, D bits)       |
| `result`    | Output    | `D`   | IEEE 754 product                   |
| `overflow`  | Output    | 1     | Result exceeds max finite value    |
| `underflow` | Output    | 1     | Result magnitude too small         |
| `invalid`   | Output    | 1     | Signalling NaN input or Inf*0      |
| `inexact`   | Output    | 1     | Rounded result differs from exact  |

## Algorithm

```
1. sign_res = sign_a XOR sign_b
2. sig = {1, man} (or {0, man} with exponent 1 for a denormal), 24 bits each
3. product = sig_a * sig_b  (48-bit, fixed_point_multiply)
4. Normalise: shift left until bit 47 is 1 (more than one place only for a
   denormal operand); E = E_a + E_b - 127 + 1 - shift, any value
5. Round:    fp_round on product[47:21] with sticky = |product[20:0], in mode rm
```

`fp_round`, the rounding stage, is the same function in the add/subtract, multiply
and divide units, and `coprocessor_1`'s `fp_convert_d` a binary32 copy (keep the four in step): it rounds a 27-bit significand (24 bits,
guard, round) and a sticky bit in mode `rm`, gives a correctly rounded denormal when
the exponent is below 1, and on overflow gives inf, or the largest finite value when
the mode rounds toward zero for that sign. `overflow`: the result rounded with
unbounded exponent is 2^128 or more. `underflow`: tiny before rounding (below 2^-126)
and inexact. `inexact`: the delivered result differs from the exact one (overflow
included; special results are exact).

The figures above are for `D = 32`; at `D = 64` the product is 106 bits (leading 1 to bit 105) and `E = E_a + E_b - 1023 + 1 - shift`.

NaNs follow legacy MIPS, as the FPU's FIR says (Has2008 = 0): the fraction's top bit (22, or 51 at `D = 64`) set marks a
signalling NaN, clear a quiet one. A signalling NaN operand or an invalid operation gives
the default NaN `0x7FBFFFFF` (`0x7FF7FFFFFFFFFFFF` at `D = 64`) and `invalid`; a quiet NaN operand passes through unchanged
and raises nothing (`a`'s if both are quiet).

`hvl/floating_point_multiply_tb.sv` runs 8 directed cases and 2,000 reference
vectors from `../tools/gen_fp_vectors.py` (all rounding modes, exact ties, denormals,
overflow), result and flags (inexact included) exact (`BUG-066`).

## Build

```bash
make questa_all
```

## License

[CERN-OHL-P-2.0](../../../../../LICENSE) — Kyle D. Gilsdorf
