# square_root

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

Combinational integer square root: `root = floor(sqrt(value))` for an unsigned
`WIDTH`-bit input.

## Interface

| Name | Direction | Width | Description |
|---|---|---:|---|
| `value` | Input | `WIDTH` | Unsigned input |
| `root` | Output | `RW` = ceil(`WIDTH`/2) | floor(sqrt(`value`)) |

| Parameter | Default | Description |
|---|---:|---|
| `WIDTH` | 8 | Input width in bits (at least 1) |
| `RW` | `(WIDTH + 1) / 2` | Root width; derived, do not override |

## Implementation

Digit-by-digit (restoring) square root: `RW` steps, each bringing down two input
bits and deciding one root bit by a compare and subtract against `(root << 2) | 1`.
Each step is one `RW + 2`-bit compare-subtract, so the depth grows with `WIDTH`.

Until 2026-12-07 the root was `clog2(WIDTH) + 1` bits wide and the search tried only
16 candidates, which is right only for `WIDTH` up to 8.

## Verification

`hvl/square_root_tb.sv` checks every input of an 8-bit and a 16-bit instance against
a search for the largest `r` with `r * r <= value`, and prints `PASS square_root`.

```bash
cd iadtm_ip/units/math/fixed_point/square_root
make verilator_all
```

The rewritten core passes its bench (Verilator 5.052, 2026-12-07); the algorithm
was also checked in Python for every input up to 16 bits and random 31- to 33-bit inputs.

## Files

- `hdl/square_root.sv`
- `hvl/square_root_tb.sv`
- `inc/square_root_filelist.mk`
