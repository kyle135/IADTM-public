# sat_res

**Unit path:** `iadtm_ip/units/dsp/sat_res`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

Signed resize with optional saturation for fixed-point and intermediate values: a
W_INT-bit value becomes W_OUT bits, clamped to the W_OUT range when it does not fit (or
wrapped to its low bits), with an overflow flag. The logic is a pair of functions in
`inc/sat_res.svh` that any module can include and use inline; the `sat_res` module wraps
them as a combinational block.

The overflow test checks the sign-extension pattern (guard bits) instead of comparing
the value against signed limits, which a synthesis tool once got wrong: Synplify treated
the cast limits as unsigned, so negative values railed to +full-scale. The functions
contain no data-dependent signed comparisons.

**Maturity:** **Simulation Verified** (self-checking regression under Verilator 5.052 and
5.048, and Icarus Verilog 11.0; Vivado and Quartus synthesis)

---

## Files

| File | Contents |
|------|----------|
| `hdl/sat_res.sv` | `sat_res` module |
| `inc/sat_res.svh` | `sat_resize` and `sat_resize_overflow` functions, included by `sat_res.sv` (not compiled on its own) |
| `hvl/sat_res_tb.sv` | Self-checking testbench |

---

## Module: `sat_res`

| Parameter | Default | Description |
|-----------|---------|-------------|
| `W_INT` | 18 | Input width (signed), at least 1 |
| `W_OUT` | 16 | Output width (signed), at least 1 |
| `SATURATE` | 1 | 1: clamp on overflow; 0: keep the low W_OUT bits (two's-complement wrap) |

| Port | Direction | Description |
|------|-----------|-------------|
| `i_x[W_INT-1:0]` | input | Value to resize (signed) |
| `o_y[W_OUT-1:0]` | output | Resized value (signed) |
| `o_overflow` | output | `i_x` does not fit in W_OUT signed bits, in either mode |

| Case | `o_y` | `o_overflow` |
|------|-------|--------------|
| W_OUT > W_INT | `i_x` sign-extended | 0 |
| W_OUT = W_INT | `i_x` | 0 |
| W_OUT < W_INT, value fits | `i_x` (low W_OUT bits) | 0 |
| W_OUT < W_INT, value > +MAX | SATURATE = 1: +MAX (`0` then all `1`s); SATURATE = 0: low W_OUT bits | 1 |
| W_OUT < W_INT, value < -MIN | SATURATE = 1: -MIN (`1` then all `0`s); SATURATE = 0: low W_OUT bits | 1 |

A value fits when bits `W_INT-1` down to `W_OUT-1` are all 0s or all 1s. The block is
combinational; register its inputs or outputs as the timing needs. Resizing changes the
integer width only: it does not move the binary point or round off low bits.

## Using the functions inline

```systemverilog
module my_filter #( parameter int W_INT = 20, parameter int W_OUT = 12,
                    parameter bit SATURATE = 1'b1 ) ( ... );
    `include "sat_res.svh"                      // add the unit's inc/ to the include path
    assign y   = sat_resize(acc);               // logic signed [W_OUT-1:0]
    assign ovf = sat_resize_overflow(acc);
endmodule
```

The functions read the including module's `W_INT`, `W_OUT` and `SATURATE` parameters. The
file has no include guard, so that each module including it gets its own copy.

In a 4-state simulator, an X or Z input makes `sat_resize` report
`$error("sat_resize received X/Z input ...")` (between `synthesis translate_off/on`), to
flag reset or valid problems upstream. A block whose input is still X when the
simulation starts reports it then.

---

## Verification

`hvl/sat_res_tb.sv`, run with `make verilator_all`: 75,719 checks over 145
configurations, each comparing `o_y` and `o_overflow` with a reference model that works
on the value as a 64-bit signed integer with ordinary signed compares (a different
method from the guard bits).

| Group | Configurations | Inputs |
|-------|----------------|--------|
| Exhaustive | every W_INT 1-8 × W_OUT 1-8 × SATURATE 0/1 (128) | every value |
| Wide | 16, up to 64 bits: 18→16, 32→16, 16→32, 24→24, 64→32, 64→63, 64→1, 33→32, 40→8, 13→12, 64→64, 1→64, in both modes where it matters | 0, ±1, both input extremes, every power of two and its neighbours, the W_OUT limits ±2, 4000 random values (half near the limits) |
| Inline use | a second module that includes `sat_res.svh` (20→12, saturating) | 4000 random values, compared with a `sat_res` instance |

The bench also passes under Icarus Verilog 11.0. It was run against 17 single-change
mutants of the functions (guard-field width, clamp direction and values, the SATURATE
gate, fit test, guard-bit position, sign extension, the overflow flag); every one is
caught.

### Synthesis

| Tool | Configuration | Result |
|------|---------------|--------|
| Yosys 0.30 (`synth`) | 18→16 saturating | 20 cells |
| Yosys 0.30 (`synth`) | 18→16 wrapping | 3 cells (the overflow flag) |
| Yosys 0.30 (`synth`) | 16→32 | 0 cells (wiring) |
| Vivado 2024.2 (`make xilinx_synth`) | defaults (18→16 saturating) | 8 LUTs, no registers or latches (`xc7a35tcpg236-1`) |
| Quartus 18.0 (`make altera_synth`) | defaults (18→16 saturating) | 16 LEs (`EP4CGX75CF23I7`); one warning, for the intended truncation `y = x` in `sat_res.svh` |

---

## Revision History

| Date | Commit | Author | Description |
|------|--------|--------|-------------|
| 2026-10-25 | `dbf7988c` | Kyle D. Gilsdorf | Implement the unit (FEAT-036). The resize function from `3a3492f8` moves from `hdl/` to `inc/sat_res.svh` as `sat_resize`, the name its own error message used. The same file gains `sat_resize_overflow`. Both functions assign their result instead of returning early, since Yosys 0.30 rejects `return`, and the intended width change is waived for Verilator lint. The new `sat_res` module wraps them. The unit gains a filelist, a Makefile with `verilator_all` and the synthesis targets, and a self-checking bench; `NO_HVL.md` is removed. |
