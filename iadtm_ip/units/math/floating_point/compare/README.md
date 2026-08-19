# compare — IEEE 754 SP Floating-Point Comparator

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

## Overview

The **compare** module implements IEEE 754 single-precision floating-point
ordered comparison. It compares two 32-bit IEEE 754 SP values and asserts
exactly one of three mutually-exclusive output flags (`gt`, `eq`, `lt`), or
asserts `unordered` when at least one input is NaN.

## Parameters

| Parameter | Type | Default | Description                    |
|-----------|------|---------|--------------------------------|
| `D`       | int  | 32      | Operand width in bits (SP = 32)|

## Ports

| Port        | Direction | Width | Description                        |
|-------------|-----------|-------|------------------------------------|
| `a`         | Input     | `D`   | Operand A (IEEE 754 SP)            |
| `b`         | Input     | `D`   | Operand B (IEEE 754 SP)            |
| `gt`        | Output    | 1     | Asserted when `a > b`              |
| `eq`        | Output    | 1     | Asserted when `a == b`             |
| `lt`        | Output    | 1     | Asserted when `a < b`              |
| `unordered` | Output    | 1     | At least one operand is NaN        |

## Algorithm

1. NaN check: if either exponent=0xFF and mantissa!=0, assert `unordered`
2. ±0 equality: both bit-31:0 = 0 → `eq`
3. Different signs: negative < positive
4. Same sign: compare bits 30:0 as unsigned integer (IEEE 754 magnitude order)

## Build

```bash
make questa_all
```

## License

Creative Commons Attribution 4.0 International — Kyle D. Gilsdorf
