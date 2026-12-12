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

| Operation    | Module                         | File |
|--------------|--------------------------------|------|
| Add/Subtract | `floating_point_add_subtract`  | `add_subtract/hdl/floating_point_add_subtract.sv` |
| Compare      | `floating_point_compare`       | `compare/hdl/floating_point_compare.sv` |
| Multiply     | `floating_point_multiply`      | `multiply/hdl/floating_point_multiply.sv` |
| Divide       | `floating_point_divide`        | `divide/hdl/floating_point_divide.sv` |

`hdl/floating_point.sv` (module `floating_point`) instantiates all four and selects the
result with a 3-bit `op`; the compare flags are always valid. `hdl/floating_point_hdl_pkg.sv`
holds the SP/DP/QP format structs; each arithmetic unit carries its own copy of the
`fp_round` rounding function.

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
| 0xFF     | != 0     | NaN: signalling if fraction bit 22 is set, quiet if clear (legacy MIPS) |
| Other    | Any      | Normal number                        |

NaNs follow legacy MIPS, as `mips32_1`'s FIR says (Has2008 = 0): fraction bit 22 set marks a
signalling NaN, clear a quiet one. A signalling NaN operand or an invalid operation gives
the default NaN `0x7FBFFFFF` and `invalid`; a quiet NaN operand passes through unchanged
and raises nothing (`a`'s if both are quiet). `compare` only reports
`unordered`; `coprocessor_1` decides which compares raise Invalid.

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

## Verification

There is no UVM environment. Each sub-unit has a directed bench in its `hvl/`
(`floating_point_*_tb.sv`) with hand-written cases for zeros, infinities, NaNs and
ordinary values; the add/subtract, multiply and divide benches also run a generated
vector file (`*_vectors.svh`: 3,000, 2,000 and 2,000 vectors) produced by
`tools/gen_fp_vectors.py` from the exact rational model in `tools/fp_model.py`,
covering every rounding mode, denormals, overflow, ties and the exception flags
(`BUG-066`). `hvl/floating_point_tb.sv` is the top-level bench for `floating_point`.

```bash
make verilator_all                 # floating_point top-level bench
make -C add_subtract verilator_all # likewise compare, multiply, divide
```

The `questa_all` and `xilinx_all` targets run the same benches on Questa and xsim.

---

## Directory Structure

```text
floating_point/
├── hdl/
│   ├── floating_point.sv                  op-selected top over the four units
│   └── floating_point_hdl_pkg.sv          SP/DP/QP format structs
├── hvl/
│   ├── floating_point_tb.sv               top-level bench
│   ├── floating_point_hvl_pkg.sv
│   └── interface/
├── add_subtract/  hdl/floating_point_add_subtract.sv, hvl/ (bench + vectors), inc/, Makefile, README.md
├── compare/       hdl/floating_point_compare.sv, hvl/, inc/, Makefile, README.md
├── multiply/      hdl/floating_point_multiply.sv, hvl/ (bench + vectors), inc/, Makefile, README.md
├── divide/        hdl/floating_point_divide.sv, hvl/ (bench + vectors), inc/, Makefile, README.md
├── tools/         fp_model.py, gen_fp_vectors.py
├── doc/           IEEE 754-2008 and 754-2019 standards
├── inc/           floating_point_filelist.mk, floating_point_arithmetic_filelist.mk
├── Makefile
└── README.md
```

---

## Legacy Synthesis / STA Snapshot

The following numbers were captured, before the `BUG-066` rounding and denormal work, from an ORFS-generated netlist and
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

[CERN-OHL-P-2.0](../../../../LICENSE) — Kyle D. Gilsdorf
