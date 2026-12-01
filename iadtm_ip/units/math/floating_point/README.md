# floating_point — IEEE 754 SP Floating-Point Arithmetic IP

**Unit path:** `iadtm_ip/units/math/floating_point`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

---

## Overview

The **floating_point** IP implements the four core IEEE 754 single-precision
(binary32) arithmetic operations as fully combinational RTL. Add, subtract, multiply
and divide are correctly rounded in the four IEEE rounding modes, selected by `rm`
(FCSR.RM in `mips32_1`), with denormal operands and results, and report overflow,
underflow, invalid, divide by zero and inexact (`BUG-066`); the reference model and
vector generator are in `tools/`:

| Operation    | Wrapper Module                   | Sub-Module        |
|--------------|----------------------------------|-------------------|
| Add/Subtract | `floating_point_add_subtract`    | `add_subtract`    |
| Compare      | `floating_point_compare`         | `compare`         |
| Multiply     | `floating_point_multiply`        | `multiply`        |
| Divide       | `floating_point_divide`          | `divide`          |

Each operation is implemented as a pair:

- A **sub-module** (`*/hdl/*.sv`) containing the full IEEE 754 RTL
- A **structural wrapper** (`hdl/floating_point_*.sv`) that instantiates the sub-module

---

## IEEE 754 Single-Precision Format

```text
 31 30      23 22                    0
  S  EEEEEEEE  MMMMMMMMMMMMMMMMMMMMMMM
  |  |        |
  |  |        +-- 23-bit mantissa fraction (implied leading 1 for normals)
  |  +----------- 8-bit biased exponent (bias = 127)
  +-------------- Sign bit (0 = positive, 1 = negative)
```

| Field    | Bits   | Width | Notes                                      |
|----------|--------|-------|--------------------------------------------|
| Sign     | [31]   | 1     | 0 = positive, 1 = negative                 |
| Exponent | [30:23]| 8     | Biased; bias = 127                         |
| Mantissa | [22:0] | 23    | Fraction; implied leading 1 for normals    |

### Special Values

| Exponent | Mantissa | Value                                |
|----------|----------|--------------------------------------|
| 0x00     | 0        | Positive/Negative Zero               |
| 0x00     | != 0     | Denormalised (subnormal)             |
| 0xFF     | 0        | Positive/Negative Infinity           |
| 0xFF     | != 0     | NaN (quiet NaN = 0xFFC00000)         |
| Other    | Any      | Normal number                        |

---

## Architecture

### add_subtract

```text
   subtract ─┐
   a[31:0]  ─┼─► [Extract S/E/M] ─► [Classify: NaN/Inf/Zero]
   b[31:0]  ─┘         │
                        ▼
              [Align mantissas (shift smaller)]
                        │
                        ▼
              [Add/Subtract 25-bit mantissas]
                        │
                        ▼
              [Normalise (count leading zeros)]
                        │
                        ▼
              [Round: fp_round in mode rm]
                        │
                        ▼
              [Pack {sign, exp[7:0], man[22:0]}]
                        │
                        ▼
             result / overflow / underflow / invalid
```

### compare

```text
   a[31:0] ─┬─► NaN detect ─► unordered
   b[31:0] ─┘
             │
             ├─► ±0 detect  ─► eq (both magnitudes zero)
             │
             ├─► sign diff   ─► gt (a positive) / lt (a negative)
             │
             └─► mag compare ─► gt / eq / lt (same sign, use magnitude order)
                  (uses fixed_point_compare D=31, unsigned)
```

### multiply

```text
   a[31:0], b[31:0]
        │
        ├─ sign_res = sign_a ^ sign_b
        ├─ sig = {1, man}, or {0, man} with exponent 1 (denormal)
        ├─ product[47:0] = sig_a * sig_b  (48-bit)
        ├─ Normalise: leading 1 to bit 47; E = E_a + E_b - 126 - shift
        ├─ Round: fp_round in mode rm (sticky = product[20:0])
        └─ Pack → result / overflow / underflow / invalid
```

### divide

```text
   a[31:0], b[31:0]
        │
        ├─ sign_res = sign_a ^ sign_b
        ├─ sig = {1, man}, or {0, man} with exponent 1; normalise both to bit 23
        ├─ {sig_a, 27'b0} / sig_b  (28-step restoring division, 25-bit remainder)
        ├─ Normalise: quotient in (2^26, 2^28); remainder → sticky
        ├─ Round: fp_round in mode rm
        └─ Pack → result / overflow / underflow / invalid / div_by_zero / inexact
```

---

## UVM Test Strategy

Each sub-module has a full UVM environment:

```text
UVM Test
  └─ Environment
       ├─ Agent
       │    ├─ Sequencer
       │    ├─ Driver   ──────────── drives interface signals
       │    └─ Monitor  ──────────── samples DUT outputs
       └─ Scoreboard
            ├─ in_imp   ←── stimulus from driver
            └─ out_imp  ←── results  from monitor
```

### Directed Sequences

Each sub-module has a directed sequence covering:

- Boundary values (0.0, 1.0, -1.0, ±Inf, NaN)
- Sign combinations
- Exponent boundary cases

### Random Sequences

1000 random IEEE 754 SP bit-patterns per simulation run.

### Reference Model

Scoreboard uses `$bitstoshortreal` / `$shortrealtobits` to compute expected
results in SystemVerilog without DPI-C dependency.

---

## Directory Structure

```text
floating_point/
├── hdl/
│   ├── floating_point_hdl_pkg.sv          IEEE 754 struct type definitions
│   ├── floating_point_add_subtract.sv     Structural wrapper → add_subtract
│   ├── floating_point_compare.sv          Structural wrapper → compare
│   ├── floating_point_multiply.sv         Structural wrapper → multiply
│   └── floating_point_divide.sv           Structural wrapper → divide
├── add_subtract/
│   ├── hdl/add_subtract.sv                IEEE 754 SP add/subtract RTL
│   ├── hvl/                               UVM environment
│   ├── inc/add_subtract_filelist.mk
│   ├── makefile
│   └── README.md
├── compare/
│   ├── hdl/compare.sv                     IEEE 754 SP compare RTL
│   ├── hvl/                               UVM environment
│   ├── inc/compare_filelist.mk
│   ├── makefile
│   └── README.md
├── multiply/
│   ├── hdl/multiply.sv                    IEEE 754 SP multiply RTL
│   ├── hvl/                               UVM environment
│   ├── inc/multiply_filelist.mk
│   ├── makefile
│   └── README.md
├── divide/
│   ├── hdl/divide.sv                      IEEE 754 SP divide RTL (restoring)
│   ├── hvl/                               UVM environment
│   ├── inc/divide_filelist.mk
│   ├── makefile
│   └── README.md
├── hvl/
│   ├── floating_point_add_subtract_tb.sv
│   ├── floating_point_compare_tb.sv
│   ├── floating_point_multiply_tb.sv
│   ├── floating_point_divide_tb.sv
│   └── floating_point_hvl_pkg.sv
├── inc/
│   └── floating_point_filelist.mk
├── makefile
└── README.md                              This file
```

---

## Build Commands

### Run all sub-unit tests with QuestaSim

```bash
# Add/Subtract
cd add_subtract && make questa_all

# Compare
cd compare && make questa_all

# Multiply
cd multiply && make questa_all

# Divide
cd divide && make questa_all
```

### Run all sub-unit tests from the top level

```bash
make questa_all
```

---

## Legacy Synthesis / STA Snapshot

The following numbers were captured from the current ORFS-generated netlist and
the corresponding `make sta_openroad` timing run against the `sky130hd`
typical-corner liberty.

### Synthesis Summary

| Metric | Value |
|--------|-------|
| Top module | `floating_point` |
| Wires | `9629` |
| Wire bits | `13480` |
| Public wires | `9629` |
| Public wire bits | `13480` |
| Ports | `12` |
| Port bits | `107` |
| Total mapped cells | `9278` |
| Chip area | `50179.376` |
| Sequential area | `0.000` |

### STA Summary

| Metric | Value |
|--------|-------|
| Constraint style | auto-generated virtual clock |
| Clock period | `10 ns` |
| Worst max slack | `-58.27 ns` |
| Worst min slack | `0.03 ns` |
| Total negative slack | `-552.10 ns` |
| Worst max path | `b[0]` -> `result[12]` |

### Timing Interpretation

- The top-level `floating_point` wrapper is fully combinational, so the STA
  flow uses a virtual clock rather than a real design clock port.
- The current mapped design is not close to meeting a `10 ns` combinational
  timing budget in `sky130hd`; the reported worst negative slack implies a
  longest path on the order of roughly `68.27 ns`.
- Min timing is currently clean in this run (`0.03 ns` slack).

---

## HDL Types Package

`hdl/floating_point_hdl_pkg.sv` defines packed structs for SP, DP, and QP:

```systemverilog
typedef struct packed {
    logic        sign;       // [31]
    logic [7:0]  exponent;   // [30:23]  bias = 127
    logic [22:0] mantissa;   // [22: 0]
} fp32_s;
```

---

## License

Creative Commons Attribution 4.0 International — Kyle D. Gilsdorf
