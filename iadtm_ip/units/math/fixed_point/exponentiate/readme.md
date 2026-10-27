# Fixed-Point Exponentiate

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

## Overview

`exponentiate` raises a fixed-width integer base to an unsigned integer power. The purely combinational implementation uses exponentiation by squaring, requiring `E` fixed stages instead of a linear number of stages. Each stage structurally instantiates the existing `multiply` unit for its accumulator product and power square; the exponentiation RTL contains no native multiplication operator.

## Interface

| Name | Direction | Width | Description |
|---|---|---:|---|
| `base` | Input | `D` | Unsigned or two's-complement base |
| `exponent` | Input | `E` | Unsigned, non-negative exponent |
| `signed_unsigned` | Input | 1 | `0` for unsigned base, `1` for signed base |
| `result` | Output | `R` | Power, truncated modulo $2^R$ |

`R` must be at least `D`, and `E` must be at least one. The unit defines every value raised to exponent zero, including zero, as one. Negative exponents and saturation are not supported. Addition is not part of exponentiation by squaring, so the fixed-point `add` unit is not instantiated.

## Parameters

| Parameter | Default | Description |
|---|---:|---|
| `D` | 32 | Base width |
| `E` | 8 | Exponent width |
| `R` | `2*D` | Result and intermediate width |
| `MULTIPLY_TOP` | `"behavioral"` | Architecture selected by each existing `multiply` instance |

## Usage

```systemverilog
exponentiate #(
    .D(16),
    .E(8),
    .R(32),
    .MULTIPLY_TOP("behavioral")
) u_exponentiate (
    .base(base),
    .exponent(exponent),
    .signed_unsigned(signed_unsigned),
    .result(result)
);
```

## Verification

The directed test covers ordinary powers, exponent zero, zero base, signed odd and even powers, and result truncation.

```bash
cd iadtm_ip/units/math/fixed_point/exponentiate
make verilator_all
```

It prints `SIMULATION PASS` (Verilator 5.052, 2026-10-26).
