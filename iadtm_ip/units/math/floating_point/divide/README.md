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
| `a`           | Input     | `D`   | Dividend (IEEE 754 SP)             |
| `b`           | Input     | `D`   | Divisor  (IEEE 754 SP)             |
| `result`      | Output    | `D`   | IEEE 754 SP quotient               |
| `overflow`    | Output    | 1     | Result exceeds max finite value    |
| `underflow`   | Output    | 1     | Result magnitude too small         |
| `invalid`     | Output    | 1     | NaN input, Inf/Inf, or 0/0         |
| `div_by_zero` | Output    | 1     | Finite nonzero / 0                 |

## Algorithm

```
1. sign_res = sign_a XOR sign_b
2. E_res = E_a - E_b + 127  (9-bit to detect over/underflow)
3. sig_a = {1, man_a},  sig_b = {1, man_b}  (24-bit significands)
4. Restoring division: 25 iterations produce 25-bit quotient
5. Normalise: quotient[24]=1 → mantissa = quotient[23:1]
6. Round:    up when the guard bit and the LSB are both set; no sticky bit from
             the remainder, so not round-to-nearest-even (`BUG-066`)
7. Pack {sign_res, E_res[7:0], man[22:0]}
```

## Build

```bash
make questa_all
```

## License

Creative Commons Attribution 4.0 International — Kyle D. Gilsdorf
