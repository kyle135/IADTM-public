# vector_rotation

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

Rotates a vector by an angle by CORDIC rotation in circular coordinates: a wrapper on
[`cordic`](../../fixed_point/cordic/README.md) with `MODE = "ROTATION"`,
`COORD = "CIRCULAR"`. Any angle is accepted. The bench passes (11 checks, Verilator 5.052, 2026-12-07).

- `o_x` $= K(x\cos\theta - y\sin\theta)$, `o_y` $= K(y\cos\theta + x\sin\theta)$,
  $K = 1.646760258$ (not removed: pre-scale by $1/K$ and keep $K\,\lvert v\rvert < 2^{D-1}$)
- `i_angle` $= \theta$ as a 32-bit signed BAM (one turn $= 2^{32}$)

The result arrives `ITERATIONS + 1` clocks after `i_start`, with a one-clock `o_valid`.
For a bit rotation of a word, use `fixed_point/shift_rotate`.

## Interface

| Name | Direction | Width | Description |
|---|---|---:|---|
| `i_clk` | Input | 1 | System clock |
| `i_rst_n` | Input | 1 | Active-low synchronous reset |
| `i_start` | Input | 1 | Start pulse, accepted while idle (also in the `o_valid` cycle) |
| `o_busy` | Output | 1 | Iterating |
| `o_valid` | Output | 1 | One-clock result pulse |
| `i_x`, `i_y` | Input | `D` | Signed vector |
| `i_angle` | Input | 32 | Rotation angle, BAM |
| `o_x`, `o_y` | Output | `D` | Rotated vector, scaled by $K$ |

Parameters: `D` (default 18) and `ITERATIONS` (default 16, 1 to 32).

## Verification

`hvl/vector_rotation_tb.sv` rotates (4000, 3000) by eleven angles, including ±90° and
180°, and checks both coordinates within 12 LSB. `make verilator_all`.

## Files

- `hdl/vector_rotation.sv`
- `hvl/vector_rotation_tb.sv`
- `inc/vector_rotation_filelist.mk` (the Makefile also pulls in `cordic`, `add` and `shift_rotate`)
