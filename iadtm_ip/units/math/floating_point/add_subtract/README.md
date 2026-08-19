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
3. Align:    shift smaller mantissa right by |E_a - E_b|
4. Add/Sub:  26-bit mantissa addition with guard/round/sticky bits
5. Normalise: count leading zeros; shift left; adjust exponent
6. Round:    round-to-nearest-even
7. Pack:     {sign, exp[7:0], mantissa[22:0]}
```

## Build

```bash
# From the add_subtract directory:
make questa_all
```

## License

Creative Commons Attribution 4.0 International — Kyle D. Gilsdorf
