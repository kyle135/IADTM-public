# floating_point — IEEE 754 Floating-Point Arithmetic IP (binary32 and binary64)

**Unit path:** `iadtm_ip/units/math/floating_point`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

---

## Overview

The **floating_point** IP implements the four core IEEE 754 arithmetic operations as
fully combinational RTL, in single precision (binary32, `D = 32`, the default) or double
precision (binary64, `D = 64`); every unit takes the width as its parameter `D`, and
`coprocessor_1` builds both in R3000A mode for the R3010's `.D` operations. Add, subtract, multiply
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
`fp_round` rounding function (`coprocessor_1`'s `fp_convert_d` holds a fourth, binary32
only, for CVT.S.D: keep the four in step).

---

## IEEE 754 Formats

```text
 binary32 (D = 32)
 31 30      23 22                    0
  S  EEEEEEEE  MMMMMMMMMMMMMMMMMMMMMMM

 binary64 (D = 64)
 63 62         52 51                                                  0
  S  EEEEEEEEEEE  MMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMM
```

| Field    | binary32 | binary64 | Notes                                   |
|----------|----------|----------|-----------------------------------------|
| Sign     | [31]     | [63]     | 0 = positive, 1 = negative              |
| Exponent | [30:23]  | [62:52]  | Biased; bias = 127 / 1023               |
| Fraction | [22:0]   | [51:0]   | Implied leading 1 for normals           |
| Precision P | 24    | 53       | Significand bits, the hidden 1 included |

Inside each unit the widths come from `D`: `EW` exponent bits (8 or 11), `MW = D - 1 - EW`
fraction bits, `P = MW + 1`, `BIAS`, and an internal exponent `XW = EW + 5` bits wide, so
one body serves both formats.

### Special Values

| Exponent  | Fraction | Value                                |
|-----------|----------|--------------------------------------|
| all zeros | 0        | Positive/Negative Zero               |
| all zeros | != 0     | Denormalised (subnormal)             |
| all ones  | 0        | Positive/Negative Infinity           |
| all ones  | != 0     | NaN: signalling if the fraction's top bit (22 or 51) is set, quiet if clear (legacy MIPS) |
| Other     | Any      | Normal number                        |

NaNs follow legacy MIPS, as `mips32_1`'s FIR says (Has2008 = 0): the fraction's top bit set
marks a signalling NaN, clear a quiet one. A signalling NaN operand or an invalid operation
gives the default NaN (`0x7FBFFFFF`, or `0x7FF7FFFFFFFFFFFF` at `D = 64`) and `invalid`; a
quiet NaN operand passes through unchanged
and raises nothing (`a`'s if both are quiet). `compare` only reports
`unordered`; `coprocessor_1` decides which compares raise Invalid.

---

## Architecture

### add_subtract

```text
   subtract ─┐
   a[D-1:0] ─┼─► [Extract S/E/M] ─► [Classify: NaN/Inf/Zero]
   b[D-1:0] ─┘         │
                        ▼
              [Align mantissas (shift smaller)]
                        │
                        ▼
              [Add/Subtract P+3-bit significands]
                        │
                        ▼
              [Normalise (count leading zeros)]
                        │
                        ▼
              [Round: fp_round in mode rm]
                        │
                        ▼
              [Pack {sign, exp[EW-1:0], man[MW-1:0]}]
                        │
                        ▼
             result / overflow / underflow / invalid
```

### compare

```text
   a[D-1:0] ─┬─► NaN detect ─► unordered
   b[D-1:0] ─┘
             │
             ├─► ±0 detect  ─► eq (both magnitudes zero)
             │
             ├─► sign diff   ─► gt (a positive) / lt (a negative)
             │
             └─► mag compare ─► gt / eq / lt (same sign, use magnitude order)
                  (uses fixed_point_compare D-1 bits, unsigned)
```

### multiply

```text
   a[D-1:0], b[D-1:0]
        │
        ├─ sign_res = sign_a ^ sign_b
        ├─ sig = {1, man}, or {0, man} with exponent 1 (denormal)
        ├─ product[2P-1:0] = sig_a * sig_b  (48 or 106 bits)
        ├─ Normalise: leading 1 to bit 2P-1; E = E_a + E_b - (BIAS-1) - shift
        ├─ Round: fp_round in mode rm (sticky = product[P-4:0])
        └─ Pack → result / overflow / underflow / invalid
```

### divide

```text
   a[D-1:0], b[D-1:0]
        │
        ├─ sign_res = sign_a ^ sign_b
        ├─ sig = {1, man}, or {0, man} with exponent 1; normalise both to bit P-1
        ├─ P+4-step restoring division (28 or 57 steps), P+1-bit remainder
        ├─ Normalise: quotient in (2^(P+2), 2^(P+4)); remainder → sticky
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
These benches run at `D = 32`.

`make host_check` covers both widths: `tools/host_check/` builds all four units at
`D = 32` and `D = 64` with Verilator and checks every result and flag against the host's
IEEE 754 float and double arithmetic in all four rounding modes. Two rules are computed in
the C++ rather than taken from the host. Underflow is detected before rounding (the
result rounded toward zero below the smallest normal) and raised only when inexact; x86
detects it after rounding. NaNs follow the legacy MIPS rules above; x86 uses the opposite
quiet bit. The operand generator favours zeros, infinities, NaNs, denormals, the ends of
the exponent range, close exponents, and short significands. Short significands produce
the exact halfway cases that round-to-nearest-even has to break; random fractions almost
never hit one. `HOST_CHECK_N` sets the number of operand pairs (default 1,000,000; 30M
were run when binary64 went in).

```bash
make verilator_all                 # floating_point top-level bench
make -C add_subtract verilator_all # likewise compare, multiply, divide
make host_check                    # all units, D = 32 and 64, against the host FPU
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
├── tools/         fp_model.py, gen_fp_vectors.py, host_check/ (make host_check)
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
