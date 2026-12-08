# vectoring

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

Magnitude and phase of a vector by CORDIC vectoring in circular coordinates: a wrapper
on [`cordic`](../../fixed_point/cordic/README.md) with `MODE = "VECTORING"`,
`COORD = "CIRCULAR"`. Covers all four quadrants. The bench passes (18 checks, Verilator 5.052, 2026-12-07).

- `o_magnitude` $= K\sqrt{x^2 + y^2}$, $K = 1.646760258$ (not removed; keep
  $K\,\lvert v\rvert < 2^{D-1}$)
- `o_angle` $= \mathrm{atan2}(y, x)$ as a 32-bit signed BAM (one turn $= 2^{32}$,
  `0x40000000` = +90°)

The result arrives `ITERATIONS + 1` clocks after `i_start`, with a one-clock `o_valid`.

## Interface

| Name | Direction | Width | Description |
|---|---|---:|---|
| `i_clk` | Input | 1 | System clock |
| `i_rst_n` | Input | 1 | Active-low synchronous reset |
| `i_start` | Input | 1 | Start pulse, accepted while idle (also in the `o_valid` cycle) |
| `o_busy` | Output | 1 | Iterating |
| `o_valid` | Output | 1 | One-clock result pulse |
| `i_x`, `i_y` | Input | `D` | Signed vector |
| `o_magnitude` | Output | `D` | $K\sqrt{x^2+y^2}$ |
| `o_angle` | Output | 32 | $\mathrm{atan2}(y, x)$, BAM |

Parameters: `D` (default 18) and `ITERATIONS` (default 16, 1 to 32).

## Verification

`hvl/vectoring_tb.sv` checks nine vectors around the circle, including the $-x$ axis
(180°): magnitude within 16 LSB, angle within $2^{20}$ BAM counts. `make verilator_all`.

## Files

- `hdl/vectoring.sv`
- `hvl/vectoring_tb.sv`
- `inc/vectoring_filelist.mk` (the Makefile also pulls in `cordic`, `add` and `shift_rotate`)
