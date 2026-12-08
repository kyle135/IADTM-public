# CORDIC

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

CORDIC—**COordinate Rotation DIgital Computer**—computes many mathematical functions using only shifts, additions/subtractions, and a small lookup table. This makes it particularly attractive for fixed-point FPGA designs because it does not require general-purpose multipliers.

## Implemented RTL

| File | Module | Status |
|---|---|---|
| `hdl/cordic.sv` | `cordic` | Generalized iterative CORDIC: rotation or vectoring, circular, linear or hyperbolic (`cordic_tb`: 658 checks pass, 2026-12-07) |
| `hdl/cordic_function.sv` | `cordic_function` | sin/cos, magnitude/atan2, exp/sinh/cosh, ln, sqrt and divide on Q-format numbers, with range reduction and gain removal (`cordic_function_tb`: 916 checks pass, 2026-12-07) |
| `hdl/cordic_rotation.sv` | `cordic_rotation` | Iterative circular rotation, built from `add` and `shift_rotate` |
| `hdl/cordic_rotate.sv` | `cordic_rotate` | Compatibility wrapper for `cordic_rotation` |
| `hdl/cordic_stage.sv` | `cordic_stage` | Single circular CORDIC iteration primitive |

`math/vector/vectoring` (magnitude and phase) and `math/vector/vector_rotation` are thin
wrappers on `cordic`.

## `cordic`: rotation and vectoring in all three coordinate systems

One shared shift/add datapath, one iteration per clock, with the same handshake as
`cordic_rotation` (result `ITERATIONS + 1` clocks after `i_start`; a new start is taken
in the `o_valid` cycle). `MODE` and `COORD` are parameters.

| Parameter | Default | Description |
|---|---:|---|
| `D` | 18 | Signed x/y width |
| `ITERATIONS` | 16 | Iterations, 1 to 32; keep the largest shift below `D` |
| `MODE` | `"ROTATION"` | `"ROTATION"` (drive z to 0) or `"VECTORING"` (drive y to 0) |
| `COORD` | `"CIRCULAR"` | `"CIRCULAR"`, `"LINEAR"` or `"HYPERBOLIC"` |

Ports: `i_clk`, `i_rst_n`, `i_start`, `o_busy`, `o_valid`, `i_x`/`i_y` and `o_x`/`o_y`
(`D` bits, signed), `i_z`/`o_z` (32 bits, signed).

| `COORD` | `ROTATION` result | `VECTORING` result | Range |
|---|---|---|---|
| `CIRCULAR` | $x = K(x_0\cos z_0 - y_0\sin z_0)$, $y = K(y_0\cos z_0 + x_0\sin z_0)$ | $x = K\sqrt{x_0^2+y_0^2}$, $z = z_0 + \mathrm{atan2}(y_0, x_0)$ | Any angle, any quadrant |
| `LINEAR` | $y = y_0 + x_0 z_0$ ($x$ unchanged) | $z = z_0 + y_0/x_0$ | $\lvert z_0\rvert < 2$; vectoring $x_0 > 0$, $\lvert y_0/x_0\rvert < 2$ |
| `HYPERBOLIC` | $x = K_h(x_0\cosh z_0 + y_0\sinh z_0)$, $y = K_h(y_0\cosh z_0 + x_0\sinh z_0)$ | $x = K_h\sqrt{x_0^2-y_0^2}$, $z = z_0 + \mathrm{atanh}(y_0/x_0)$ | $\lvert z_0\rvert \le 1.118$; vectoring $x_0 > 0$, $\lvert y_0/x_0\rvert \le 0.806$ |

$K = 1.646760258$ and $K_h = 0.828159361$ are not compensated. z is a BAM angle (below)
for `CIRCULAR` and signed Q3.29 (`1.0 = 0x20000000`) for `LINEAR` and `HYPERBOLIC`.
Circular rotation requests outside $\pm 90°$ and vectoring inputs with $x_0 < 0$ are
first turned by 180° (negate x and y, flip the sign bit of z). Hyperbolic iterations use
shifts 1, 2, 3, 4, 4, 5, ..., 13, 13, 14, ...; circular and linear use 0, 1, 2, ...

Typical uses:

| Function | Setup |
|---|---|
| cos, sin | circular rotation, $x_0 = 1/K$, $y_0 = 0$ |
| magnitude, phase | circular vectoring, $z_0 = 0$ |
| multiply | linear rotation, $y_0 = 0$ |
| divide | linear vectoring, $z_0 = 0$ |
| cosh, sinh, $e^z = x + y$ | hyperbolic rotation, $x_0 = 1/K_h$, $y_0 = 0$ |
| $\ln w = 2z$ | hyperbolic vectoring, $x_0 = w + 1$, $y_0 = w - 1$ |
| $\sqrt{w} = x/K_h$ | hyperbolic vectoring, $x_0 = w + 1/4$, $y_0 = w - 1/4$ |

Accuracy at `D = 18`, `ITERATIONS = 16`, inputs scaled by $2^{14}$ (from a bit-exact
model of the RTL on the bench's points): x and y within about 6 LSB for rotations and
11 LSB for vectoring magnitudes, z within $2^{19}$ counts (0.045° in BAM, 0.001 in
Q3.29) for inputs of at least $2^{13}$. Each shift truncates, so small inputs lose
precision in z.

`hvl/cordic_tb.sv` instantiates all six combinations and checks 658 results
against real-number math (T1-T6), plus latency, `o_busy`, start-while-busy and
back-to-back starts (T7). `make verilator_all` runs it, `cordic_function_tb` and
`cordic_rotation_tb`.

## `cordic_function`: elementary functions on fixed-point numbers

`cordic` with range reduction in front and gain removal and rescaling behind, so any
representable input works and results come out in the input's own format. Numbers are
`W`-bit two's complement with `F` fraction bits (default Q16.16); angles are BAM.

| `FUNCTION` | Inputs | Outputs | `o_error` |
|---|---|---|---|
| `"SIN_COS"` | `i_angle` | `o_a` = cos, `o_b` = sin | never |
| `"POLAR"` | `i_a` = x, `i_b` = y | `o_a` = $\sqrt{x^2+y^2}$, `o_angle` = atan2(y, x) | magnitude saturated |
| `"EXP"` | `i_a` = x | `o_a` = $e^x$, `o_b` = sinh x, `o_c` = cosh x | any output saturated |
| `"LN"` | `i_a` = w | `o_a` = ln w | w ≤ 0 (`o_a` = most negative) |
| `"SQRT"` | `i_a` = w | `o_a` = $\sqrt{w}$ | w < 0 (`o_a` = 0) |
| `"DIVIDE"` | `i_a` = y, `i_b` = x | `o_a` = y / x | x = 0 (`o_a` = full scale with y's sign) or saturated |

| Parameter | Default | Description |
|---|---:|---|
| `FUNCTION` | `"SIN_COS"` | See above |
| `W` | 32 | Number width, 8 to 32 |
| `F` | 16 | Fraction bits, 1 to 22 and at most `W - 2` |
| `ITERATIONS` | 24 | Core iterations, 1 to 24 |

How each input is brought into the core's range:

| Function | Reduction | Core | Back out |
|---|---|---|---|
| `POLAR` | shift x and y together so the larger has its top bit at core bit 21 | circular vectoring | magnitude × 1/K, shift back |
| `EXP` | x = n ln2 + r, n = round(x/ln2), \|r\| ≤ ln2/2 | hyperbolic rotation from 1/Kh | $e^x = 2^n(\cosh r + \sinh r)$; cosh, sinh = $(2^n e^r \pm 2^{-n}e^{-r})/2$ |
| `LN` | w = m·2^e, m in [0.5, 1) | hyperbolic vectoring on (m+1, m−1) | ln w = 2z + e·ln2 |
| `SQRT` | w = m·4^k, m in [0.25, 1) | hyperbolic vectoring on (m+¼, m−¼) | × 1/Kh, shift by k |
| `DIVIDE` | \|y\| to [0.25, 0.5), \|x\| to [0.5, 1) | linear vectoring | shift by the exponent difference, apply the sign |

The core runs with 26-bit x/y scaled by $2^{22}$. Results arrive `ITERATIONS + 1`
clocks after the start edge (`o_busy` falls with `o_valid`; a new start may come in that
cycle). At the defaults a bit-exact model of the RTL is within 1 LSB plus $2^{-17}$ of
the value for every function, and atan2 within 1,540 BAM counts (0.00013°) for
vectors of length 1.0 or more. tanh (sinh/cosh) needs a divide after `EXP` and is not
included; a plain multiply is better done with `*`.

`hvl/cordic_function_tb.sv` instantiates all six functions and makes 916 checks against
real-number math, including saturation, the error cases and the handshake.

## `cordic_rotation`

The rotation core reuses the existing fixed-point `add` and `shift_rotate` units. It
performs one circular CORDIC iteration per clock and accepts a new request while idle.
The core supports the full phase circle through input quadrant reduction.

### Parameters

| Parameter | Default | Description |
|---|---:|---|
| `D` | 18 | Signed x/y coordinate width |
| `ITERATIONS` | 16 | Number of circular CORDIC iterations |

Current constraints are `1 <= ITERATIONS <= 16` and `D > ITERATIONS`. The default
coordinate format is suitable for signed Q2.16 values, including CORDIC gain headroom.

### Interface

| Port | Direction | Width | Description |
|---|---|---:|---|
| `i_clk` | Input | 1 | System clock |
| `i_rst_n` | Input | 1 | Active-low synchronous reset |
| `i_start` | Input | 1 | One-cycle request pulse, accepted while idle |
| `o_busy` | Output | 1 | Core is processing a request |
| `o_valid` | Output | 1 | One-cycle result-valid pulse |
| `i_x`, `i_y` | Input | `D` | Signed input vector |
| `i_angle` | Input | 32 | Signed binary angle |
| `o_x`, `o_y` | Output | `D` | Signed rotated vector, scaled by CORDIC gain |

### Binary-Angle Encoding

The phase uses a 32-bit binary-angle measurement where one full turn is $2^{32}$:

| Angle | Encoding |
|---|---:|
| $0$ | `0x00000000` |
| $+\pi/4$ | `0x20000000` |
| $+\pi/2$ | `0x40000000` |
| $-\pi/2$ | `0xC0000000` |
| $-\pi$ / $+\pi$ | `0x80000000` |

For unit-amplitude sine/cosine, initialize `i_x` to $1/K$. With the default Q2.16
coordinate format, use `i_x = 39797`, `i_y = 0`; `o_x` is cosine and `o_y` is sine.

### Verification

`hvl/cordic_rotation_tb.sv` checks $0$, $\pm\pi/4$, $\pm\pi/2$, and $\pi$, including
gain compensation and both outer-quadrant corrections.

```bash
cd iadtm_ip/units/math/fixed_point/cordic
make verilator_all
```

## Fundamental CORDIC Operations

| Mode | Input | Result | Common Uses |
|---|---|---|---|
| **Rotation** | Vector `(x, y)` and angle `z` | Vector rotated by `z` | Sine/cosine, complex mixing, and phase correction |
| **Vectoring** | Vector `(x, y)` | Magnitude on the x-axis and angle in `z` | Magnitude, phase, `atan2`, and Cartesian-to-polar conversion |

## Rotation Mode

Rotation mode starts with a vector and drives the residual angle toward zero:

\[
(x,y,z)\rightarrow(x',y',0)
\]

For sine and cosine generation, initialize the CORDIC inputs as:

\[
x_0=\frac{1}{K},\qquad y_0=0,\qquad z_0=\theta
\]

The final result is approximately:

\[
x_N=\cos(\theta),\qquad y_N=\sin(\theta)
\]

Common rotation-mode operations include:

- Sine and cosine generation
- Complex-vector rotation
- Numerically controlled oscillators
- I/Q mixing and frequency translation
- Carrier and phase correction
- Two-dimensional graphics rotation

## Vectoring Mode

Vectoring mode drives the y-coordinate toward zero:

\[
(x,y,0)\rightarrow(Kr,0,\theta)
\]

where:

\[
r=\sqrt{x^2+y^2}
\]

and:

\[
\theta=\operatorname{atan2}(y,x)
\]

Common vectoring-mode operations include:

- Vector magnitude
- Phase or angle measurement
- Cartesian-to-polar conversion
- `atan2(y, x)`
- Complex-signal amplitude and phase
- QR decomposition and Givens rotations

## CORDIC Coordinate Systems

CORDIC supports three closely related calculation systems:

| System | Typical Operations |
|---|---|
| **Circular** | Sine, cosine, tangent, vector rotation, magnitude, `atan`, and `atan2` |
| **Hyperbolic** | `sinh`, `cosh`, `tanh`, exponential, and natural logarithm |
| **Linear** | Multiplication, division, and linear interpolation |

## Circular CORDIC

Circular CORDIC is the most common form used in FPGA designs.

Each iteration performs:

\[
x_{i+1}=x_i-d_i(y_i2^{-i})
\]

\[
y_{i+1}=y_i+d_i(x_i2^{-i})
\]

\[
z_{i+1}=z_i-d_i\arctan(2^{-i})
\]

The rotation direction, \(d_i\), is selected using:

- The sign of the residual angle in rotation mode
- The sign of \(y_i\) in vectoring mode

Circular CORDIC commonly implements:

- Sine
- Cosine
- Tangent
- Arctangent
- `atan2`
- Vector magnitude
- Vector rotation
- Cartesian-to-polar conversion
- Polar-to-Cartesian conversion

## Hyperbolic CORDIC

Hyperbolic CORDIC uses similar shift-add iterations to calculate:

- Hyperbolic sine
- Hyperbolic cosine
- Hyperbolic tangent
- Exponential functions
- Natural logarithms
- Inverse hyperbolic functions

Some iteration indices must be repeated to guarantee convergence. Therefore, hyperbolic CORDIC requires slightly different control logic than circular CORDIC.

## Linear CORDIC

Linear CORDIC can perform:

- Multiplication
- Division
- Multiply-accumulate-style coordinate operations
- Linear interpolation

Linear CORDIC is mathematically elegant, although an FPGA DSP multiplier is usually faster and smaller when dedicated multiplier blocks are available.

## CORDIC Gain

Circular CORDIC introduces an amplitude gain:

\[
K_N=\prod_{i=0}^{N-1}\sqrt{1+2^{-2i}}
\]

As the number of iterations increases:

\[
K\approx1.646760258
\]

The corresponding inverse gain is:

\[
\frac{1}{K}\approx0.607252935
\]

The gain can be handled by:

- Pre-scaling the input by \(1/K\)
- Post-scaling the result by \(1/K\)
- Absorbing the scale factor into another system coefficient
- Leaving the output scaled when absolute magnitude is unimportant

## Angle Range and Range Reduction

A basic circular CORDIC implementation has a limited convergence range. Input angles outside that range must be reduced before entering the iterative core.

A common approach maps the input angle into:

\[
[-\pi,\pi]
\]

The angle can then be mapped into a smaller CORDIC convergence interval while recording the original quadrant.

Quadrant information is used afterward to:

- Swap sine and cosine outputs
- Negate the x-coordinate
- Negate the y-coordinate
- Correct the final `atan2` result

## Precision and Iteration Count

CORDIC generally produces approximately one additional binary bit of precision per iteration.

For example:

| Desired Precision | Typical Iteration Count |
|---|---:|
| 8 bits | 8–10 iterations |
| 12 bits | 12–14 iterations |
| 16 bits | 16–18 iterations |
| 24 bits | 24–26 iterations |
| 32 bits | 32–34 iterations |

Additional iterations eventually stop improving the result when the internal fixed-point width becomes the limiting factor.

## FPGA Architectures

### Fully Pipelined Architecture

A fully pipelined CORDIC implements one iteration per pipeline stage.

Advantages:

- Accepts one input per clock
- Produces one result per clock after pipeline fill
- Supports high clock frequencies
- Has deterministic latency

Disadvantages:

- Uses more registers and logic
- Has a latency approximately equal to the iteration count

### Iterative Architecture

An iterative CORDIC reuses a single arithmetic stage for every iteration.

Advantages:

- Uses less logic
- Requires only one shift-add datapath
- Allows configurable iteration counts

Disadvantages:

- Requires multiple clocks per operation
- Has lower throughput
- Requires control logic to sequence the iterations

### Partially Unrolled Architecture

A partially unrolled CORDIC implements several iterations in hardware and reuses them over multiple clocks.

This architecture provides a compromise between:

- Logic utilization
- Maximum clock frequency
- Latency
- Throughput

## Fixed-Point Implementation Considerations

### Guard Bits

Extra internal bits should be used to prevent intermediate truncation from degrading the result.

Typical guard-bit usage includes:

- One or two integer guard bits for CORDIC gain
- Additional fractional bits for iteration accuracy
- Explicit output rounding before resizing

### Rounding

The internal result should generally be rounded before reducing it to the output width.

Common rounding modes include:

- Truncation
- Round half up
- Round to nearest
- Convergent or round-to-even

### Saturation

CORDIC outputs should use explicit saturation when narrowing the result width.

Saturation prevents an out-of-range result from wrapping around and changing sign.

### Signed Arithmetic

All CORDIC coordinates, angles, shifts, and intermediate values should use explicitly signed arithmetic.

Special care is required for:

- Arithmetic right shifts
- Sign extension
- Width casting
- Comparisons against positive and negative limits
- Intermediate expression sizing

## Recommended Initial CORDIC Designs

A reusable hardware library should begin with two fundamental cores:

### Rotation Core

The rotation core performs:

\[
(x,y,\theta)\rightarrow(x',y')
\]

It can support:

- Sine and cosine generation
- Complex rotation
- Carrier correction
- I/Q mixing
- Polar-to-Cartesian conversion

### Vectoring Core

The vectoring core performs:

\[
(x,y)\rightarrow(r,\operatorname{atan2}(y,x))
\]

It can support:

- Magnitude calculation
- Phase detection
- Cartesian-to-polar conversion
- Complex amplitude and phase measurement
- Vector normalization

These two cores provide the foundation for most circular CORDIC operations used in DSP and communications systems.
