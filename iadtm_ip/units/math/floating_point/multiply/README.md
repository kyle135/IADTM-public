# multiply — IEEE 754 SP Floating-Point Multiplier

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

## Overview

The **multiply** module implements IEEE 754 single-precision floating-point
multiplication. It computes `result = a * b`.

## Parameters

| Parameter | Type | Default | Description                    |
|-----------|------|---------|--------------------------------|
| `D`       | int  | 32      | Operand width in bits (SP = 32)|

## Ports

| Port        | Direction | Width | Description                        |
|-------------|-----------|-------|------------------------------------|
| `a`         | Input     | `D`   | Operand A (IEEE 754 SP)            |
| `b`         | Input     | `D`   | Operand B (IEEE 754 SP)            |
| `result`    | Output    | `D`   | IEEE 754 SP product                |
| `overflow`  | Output    | 1     | Result exceeds max finite value    |
| `underflow` | Output    | 1     | Result magnitude too small         |
| `invalid`   | Output    | 1     | NaN input or Inf*0                 |

## Algorithm

```
1. sign_res = sign_a XOR sign_b
2. E_res = E_a + E_b - 127  (9-bit to detect overflow)
3. sig_a = {1, man_a},  sig_b = {1, man_b}  (24-bit significands)
4. product = sig_a * sig_b  (48-bit)
5. Normalise: bit47 set → shift right; E_res++
6. Round:    up when the guard bit and the LSB are both set; no round or sticky
             bit, so not round-to-nearest-even (`BUG-066`)
7. Pack {sign_res, E_res[7:0], man[22:0]}
```

## Build

```bash
make questa_all
```

## License

Creative Commons Attribution 4.0 International — Kyle D. Gilsdorf
