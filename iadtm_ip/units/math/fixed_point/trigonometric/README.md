# Fixed-Point Trigonometric Functions

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

## Overview

`trigonometric` computes sine, cosine, tangent, cosecant, secant, and cotangent from a signed fixed-point radian angle. It structurally composes the existing fixed-point `add`, `multiply`, and `divide` units; the trigonometric datapath contains no native runtime addition, multiplication, or division operators.

`trigonometric_sequential` gives the same results, bit for bit, from a clock: one angle at a
time over `D + F + 35` clocks (81 at the defaults). `trigonometric` is one combinational
path through four multiplies and a divide, about 300 ns at sky130's slow corner; the
sequential unit has one pipelined multiply-add (`fused_multiply_add`, `PIPELINE = 1`) and
four bit-serial dividers, and is what `make librelane` lays out.

Companion helper/function blocks are also provided in `hdl/trigonometric_blocks.sv`:

- `angle_reduction`
- `undefined_detector`
- `sine`
- `cosine`
- `tangent`
- `cosecant`
- `secant`
- `cotangent`

## Numeric Format

Inputs and outputs are signed two's-complement Q`D-F`.`F` values. The defaults are `D=32` and `F=14`, so `1.0` is represented as 16384. Input angles must be in $[-\pi,\pi]$. The implementation reflects outer quadrants into $[-\pi/2,\pi/2]$ before polynomial evaluation.

Constraints: `D > F`, `1 <= F <= 30`, and the selected adder must support width `D`.

## Approximation

Sine uses a seventh-order and cosine a sixth-order Taylor polynomial in Horner form:

$$
\sin(x) \approx x\left(1+x^2\left(-\frac{1}{6}+x^2\left(\frac{1}{120}-\frac{x^2}{5040}\right)\right)\right)
$$

$$
\cos(x) \approx 1+x^2\left(-\frac{1}{2}+x^2\left(\frac{1}{24}-\frac{x^2}{720}\right)\right)
$$

Tangent and the reciprocal functions are fixed-point ratios:

$$
\mathrm{tan}(x)=\frac{\sin(x)}{\cos(x)},\quad
\csc(x)=\frac{1}{\sin(x)},\quad
\sec(x)=\frac{1}{\cos(x)},\quad
\cot(x)=\frac{\cos(x)}{\sin(x)}
$$

Each ratio has an `undefined` output. It is asserted when the denominator magnitude is within 32 Q14 LSBs of zero; the corresponding result is then zero.

## Interface

| Name | Direction | Width | Description |
|---|---|---:|---|
| `angle` | Input | `D` | Signed Q-format radians in $[-\pi,\pi]$ |
| `sine` | Output | `D` | Signed Q-format sine |
| `cosine` | Output | `D` | Signed Q-format cosine |
| `tangent` | Output | `D` | Signed Q-format tangent, or zero at a pole |
| `tangent_undefined` | Output | 1 | Tangent pole indicator |
| `cosecant` | Output | `D` | Signed Q-format cosecant, or zero at a pole |
| `cosecant_undefined` | Output | 1 | Cosecant pole indicator |
| `secant` | Output | `D` | Signed Q-format secant, or zero at a pole |
| `secant_undefined` | Output | 1 | Secant pole indicator |
| `cotangent` | Output | `D` | Signed Q-format cotangent, or zero at a pole |
| `cotangent_undefined` | Output | 1 | Cotangent pole indicator |

`trigonometric_sequential` has the same results as registered outputs (`o_sine`,
`o_cosine`, `o_tangent`, `o_tangent_undefined`, ...), only the parameters `D` and `F`, and:

| Name | Direction | Width | Description |
|---|---|---:|---|
| `i_clk` | Input | 1 | Clock |
| `i_rst_n` | Input | 1 | Active-low synchronous reset; stops a calculation |
| `i_start` | Input | 1 | Takes `i_angle` while `o_busy` is low, ignored otherwise |
| `i_angle` | Input | `D` | Signed Q-format radians in $[-\pi,\pi]$ |
| `o_busy` | Output | 1 | Calculation in progress |
| `o_valid` | Output | 1 | High for one clock when the results change; they hold until the next |

Architecture parameters `ADD_TOP`, `MULTIPLY_TOP`, and `DIVIDE_TOP` pass directly to the existing arithmetic wrappers. `DIVIDE_TOP` defaults to `"behavioral"`, which uses the `/` and `%` operators: Yosys, Quartus and Vivado infer a divider, but under XST (`XILINX_ISE`) it gives zero, so an ISE build must select `"restoring"` or `"non_restoring"`. (Until 2026-12-07 the guard was `SYNTHESIS`, so every synthesized build, including LibreLane, got zero tangent, cosecant, secant and cotangent; `BUG-073`.)

## Verification

The regression now has two layers:

- Directed checks at $0$, $\pi/6$, $\pm\pi/4$, $\pi/2$, and $\pi$ for all six functions.
- Dense sweep checks against real-valued `$sin/$cos/$tan` references.

The dense sweep includes:

- A broad sweep over $[-\pi,\pi]$ in Q14 steps of $1/32$ rad.
- Additional dense samples around $\pm\pi/2$ to stress tangent pole behavior.

The testbench prints a `SWEEP SUMMARY` line with max absolute error for sine, cosine, and tangent.

Tangent checks use reliability gating near poles:

- `tangent_undefined` is still checked using the design denominator threshold.
- Absolute tangent error is only enforced when the reference cosine magnitude is large enough to avoid unstable near-pole ratio amplification.

`trigonometric_sequential_tb` compares `trigonometric_sequential` with `trigonometric` at
`D = 32`, `F = 14` and `D = 24`, `F = 12`: 2,035 angles each, across $[-\pi,\pi]$, near
the poles, and random over the whole input range. It also checks the latency, a start while
busy, the outputs while idle, and a reset in mid-calculation.

```bash
cd iadtm_ip/units/math/fixed_point/trigonometric
make verilator_all
```
