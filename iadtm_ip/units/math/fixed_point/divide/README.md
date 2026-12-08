# divide — Fixed-Point Integer Divider

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

## Overview

`divide` is a combinational `D`-bit integer divider, signed or unsigned, producing a
quotient and a remainder. A `TOP` string parameter selects the implementation at
elaboration. Every implementation is purely combinational: none takes a clock, so
"iterations" below are unrolled loops, not clock cycles.

Only two of the six named architectures implement their algorithm. Four are
placeholders that use the `/` and `%` operators (`FEAT-055`):

| `TOP` | Module | What the RTL does |
|---|---|---|
| `"behavioral"` (default) | `divide.sv` | `/` and `%` on the operand magnitudes |
| `"restoring"` | `restoring_divide.sv` | Restoring division, `D` unrolled compare-subtract steps |
| `"non_restoring"` | `non_restoring_divide.sv` | Non-restoring division, `D` unrolled add-or-subtract steps |
| `"radix4_srt"` | `radix4_srt_divide.sv` | Placeholder: `/` and `%` |
| `"newton_raphson"` | `newton_raphson_divide.sv` | Placeholder: `/` and `%` |
| `"goldschmidt"` | `goldschmidt_divide.sv` | Placeholder: `/` and `%` |
| `"digit_recurrence"` | `digit_recurrence_divide.sv` | Placeholder: `/` and `%`; `RADIX` has no effect |

The `/` and `%` operators are compiled for every tool except Xilinx XST, which cannot
synthesize a variable divide ("Can not simplify operator DIV"). Under `XILINX_ISE`
(defined by the ISE board flows) the behavioral fallback and the four placeholders give
zero, so an ISE build must select `"restoring"` or `"non_restoring"`. Until 2026-12-07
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
| `RADIX` | 4 | Passed to `digit_recurrence_divide`; unused by its datapath |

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
message; it now also prints `SIMULATION FAIL`). `hvl/divide_sim_tb.sv` is an older copy of the same bench
(the same module name) that is not compiled, and the UVM component directories under
`hvl/` are not built by any target.

The behavioral default is not in the bench's DUT list.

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
│   ├── radix4_srt_divide.sv          placeholder
│   ├── newton_raphson_divide.sv      placeholder
│   ├── goldschmidt_divide.sv         placeholder
│   └── digit_recurrence_divide.sv    placeholder
├── hvl/
│   ├── divide_tb.sv                  directed + random bench (built)
│   ├── divide_sim_tb.sv              older copy (not built)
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

Creative Commons Attribution 4.0 International — Kyle D. Gilsdorf
