# divide — Fixed-Point Integer Divider

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

## Overview

`divide` is a combinational `D`-bit integer divider, signed or unsigned, producing a
quotient and a remainder. A `TOP` string parameter selects the implementation at
elaboration. Every implementation is purely combinational: none takes a clock, so
"iterations" below are unrolled loops, not clock cycles.

All six named architectures implement their algorithm (the last four since 2026-12-08,
`FEAT-055`); only the behavioral default uses the `/` and `%` operators:

| `TOP` | Module | What the RTL does |
|---|---|---|
| `"behavioral"` (default) | `divide.sv` | `/` and `%` on the operand magnitudes |
| `"restoring"` | `restoring_divide.sv` | Restoring division, `D` unrolled compare-subtract steps |
| `"non_restoring"` | `non_restoring_divide.sv` | Non-restoring division, `D` unrolled add-or-subtract steps |
| `"radix4_srt"` | `radix4_srt_divide.sv` | Radix-4 SRT, digits {-2..2}, `ceil(D/2)+1` steps; digit from the top 8 remainder bits and 4 divisor bits (normalized divisor); needs `D` ≥ 4 |
| `"newton_raphson"` | `newton_raphson_divide.sv` | Reciprocal from 48/17 - 32/17·d refined by r(2 - d·r) to more than `D`+2 bits (W = `D`+4), quotient = x·r, exact correction (never more than +1) |
| `"goldschmidt"` | `goldschmidt_divide.sv` | N and D both multiplied by F0 = 48/17 - 32/17·d, then by 2 - D each step until D = 1; same widths and correction |
| `"digit_recurrence"` | `digit_recurrence_divide.sv` | Radix-`RADIX` long division (power of two), `ceil(D/log2(RADIX))` steps, digit = largest k with k·divisor ≤ remainder |

The behavioral default's `/` and `%` are compiled for every tool except Xilinx XST,
which cannot synthesize a variable divide ("Can not simplify operator DIV"). Under
`XILINX_ISE` (defined by the ISE board flows) the behavioral default gives zero, so an
ISE build must select one of the six named architectures. Until 2026-12-07
the guard was `SYNTHESIS`, which every synthesis flow defines, so those five choices
synthesized to zero in Yosys/LibreLane, Quartus and Vivado as well (`BUG-073`).

## Interface

| Port | Dir | Width | Description |
|---|---|---:|---|
| `i_dividend` | In | `D` | Dividend |
| `i_divisor` | In | `D` | Divisor |
| `i_signed_unsigned` | In | 1 | 0 = unsigned, 1 = signed two's complement |
| `o_quotient` | Out | `D` | Quotient |
| `o_remainder` | Out | `D` | Remainder |

| Parameter | Default | Description |
|---|---:|---|
| `D` | 32 | Operand width |
| `TOP` | `"behavioral"` | Implementation (table above) |
| `RADIX` | 4 | Radix of `digit_recurrence_divide` (a power of two) |

The integration wrapper `fixed_point_divide` (one level up) has the same parameters
with `TOP` defaulting to `"restoring"`, and ports `dividend`, `divisor`,
`signed_unsigned`, `quotient`, `remainder`.

## Arithmetic

- **Unsigned:** `quotient = dividend / divisor`, `remainder = dividend % divisor`.
- **Signed:** the magnitudes are divided and the signs restored: the quotient is
  negative when the operand signs differ, and the remainder takes the dividend's sign
  (truncating division, as C and the MIPS `DIV` do).
- **Divide by zero:** `quotient` is all ones and `remainder` is the dividend, in
  both modes and every implementation.
- The signed overflow case (most negative value / −1) returns the most negative value.

## Verification

`make verilator_all` builds `hvl/divide_tb.sv` (module `divide_sim_tb`, not UVM). It
instantiates `divide` with each of the six named architectures and checks them
against a reference task over 15 unsigned and 20 signed directed vectors and 500
random vectors in each mode; all six pass 1,035 of 1,035 in Verilator 5.052 and Questa
2021.1 (2026-12-07). The bench waits `#1` after each new vector: with `#0` Verilator
checked before the dividers had settled and every output read 0 (1,034 failures per
architecture, unnoticed because the make target did not recognise the bench's failure
message; it now also prints `SIMULATION FAIL`). The UVM component directories under `hvl/` are not built by any target.

`make verilator_sim` builds `hvl/divide_sim_tb.sv` (also module `divide_sim_tb`, without
UVM) and runs the six architectures against the SystemVerilog `/` and `%` over 18
unsigned and 20 signed directed vectors (divide by zero, max / 2^31, a long quotient
among them) and 2,000 random vectors in each mode, a quarter of them with small
divisors and a quarter with powers of two: all six pass 4,038 of 4,038 in Verilator
5.032 (the `fixed_point_ci_gate` CI job runs it on every push). `ONLY` = 0..5 checks one
architecture with the others' inputs held at zero, and `make verilator_sim_each` builds
each of the six that way. Before the four algorithms went into RTL, each was checked
against a bit-exact Python model of its widths: exhaustive for D = 4..8 (and D = 4..10
for the algorithms themselves) and random at D = 16, 32 and 64.

The behavioral default is not in either bench's DUT list.

## Synthesis

Quartus map-only results for `fixed_point_divide` at D = 32 are in the
[fixed_point README](../README.md#quartus-combined-utilization--timing-snapshot);
they predate the `XILINX_ISE` guard. The Nangate45 sweep of 2026-06-10 that this
README used to quote reported identical figures for all six architectures, and the
2026-07-02 rerun in `synth_results/synth_summary.txt` timed out for every module, so
neither is a usable comparison.

## Files

```
divide/
├── hdl/
│   ├── divide.sv                     TOP selector and behavioral fallback
│   ├── restoring_divide.sv
│   ├── non_restoring_divide.sv
│   ├── radix4_srt_divide.sv
│   ├── newton_raphson_divide.sv
│   ├── goldschmidt_divide.sv
│   └── digit_recurrence_divide.sv
├── hvl/
│   ├── divide_tb.sv                  directed + random bench (built)
│   ├── divide_sim_tb.sv              six-way bench, more vectors (make verilator_sim, CI)
│   ├── c_model/                      DPI-C reference (SignedDivide_32, UnsignedDivide_32)
│   └── agent/ config/ driver/ ...    UVM components (not built)
├── inc/
│   ├── divide_filelist.mk
│   └── divide_hdl_filelist.mk
├── synth_results/synth_summary.txt   2026-07-02 Yosys run (all timed out)
├── Makefile
└── README.md
```

## License

[CERN-OHL-P-2.0](../../../../../LICENSE) — Kyle D. Gilsdorf
