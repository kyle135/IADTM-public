# vectoring

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

Despite the name, this is not CORDIC vectoring (magnitude and angle of a vector). The
RTL is a four-input unsigned adder: `sum = a + b + c + d`, `WIDTH + 2` bits wide.
Nothing in the repository instantiates it. A real vectoring mode is tracked with the
CORDIC unit's missing modes (`FEAT-056`).

## Interface

| Name | Direction | Width | Description |
|---|---|---:|---|
| `a`, `b`, `c`, `d` | Input | `WIDTH` | Unsigned addends |
| `sum` | Output | `WIDTH + 2` | `a + b + c + d` |

`WIDTH` defaults to 8.

## Verification

`hvl/vectoring_tb.sv` checks one case (1 + 2 + 3 + 4 = 10) and prints `PASS vectoring`
(`make verilator_all`).

## Files

- `hdl/vectoring.sv`
- `hvl/vectoring_tb.sv`
- `inc/vectoring_filelist.mk`
