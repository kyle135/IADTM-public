# fused_multiply_add

**Unit path:** `iadtm_ip/units/math/fixed_point/fused_multiply_add`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

This unit computes a fixed-point fused multiply-add in signed or unsigned mode,
combinationally or, with `PIPELINE = 1`, in three clocks. Operand width is parameterized, while the addend and result retain the full product
width so no intermediate product truncation occurs.

---

## Table of Contents

1. [Overview](#1-overview)
2. [HDL Files](#2-hdl-files)
3. [Parameters](#3-parameters)
4. [Port Map](#4-port-map)
5. [Arithmetic Behavior](#5-arithmetic-behavior)
6. [Verification](#6-verification)
7. [Synthesis Results (Yosys)](#7-synthesis-results-yosys)
8. [Known Issues / TODO](#8-known-issues--todo)
9. [Revision History](#9-revision-history)

---

## 1. Overview

The unit evaluates `multiplicand * multiplier + addend`. By default this is one
combinational operation. It structurally composes the existing fixed-point `multiply` and `add` units. The
`D`-bit multiplicands produce a `2*D`-bit product, which feeds a `2*D`-bit adder without
intermediate narrowing. Signed mode treats all operands as two's-complement values;
unsigned mode treats all operands as nonnegative binary values.

With `PIPELINE = 1` the unit accepts new operands every clock and gives the result three
clocks later. The addend is one more row of the multiplier's carry-save tree, so only one
carry-propagating adder is needed:

| Clock | Work |
|-------|------|
| 1 | Partial products and the first half of the tree |
| 2 | The rest of the tree, down to two rows |
| 3 | The adder and the overflow |

There is no reset and no valid signal: the user counts the three clocks.

---

## 2. HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/fused_multiply_add.sv` | `fused_multiply_add` | **Complete** |

---

## 3. Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `D` | `32` | Width of each multiplicand in bits. |
| `PIPELINE` | `0` | `1` = three clocks, one operation per clock; `0` = combinational. The LibreLane layout uses `1`. |

Constraint: `D >= 1`; the addend and result widths are `2*D`.

---

## 4. Port Map

| Port | Dir | Width | Description |
|------|-----|-------|-------------|
| `i_clk` | in | 1 | Clock, used with `PIPELINE = 1` only; tie it to 0 otherwise. |
| `i_multiplicand` | in | `D` | First multiplication operand. |
| `i_multiplier` | in | `D` | Second multiplication operand. |
| `i_addend` | in | `2*D` | Addend represented at the product binary-point scale. |
| `i_signed_unsigned` | in | 1 | `0` for unsigned or `1` for signed arithmetic. |
| `o_result` | out | `2*D` | Low `2*D` bits of the fused result. |
| `o_overflow` | out | 1 | Unsigned carry-out or signed two's-complement overflow. |

---

## 5. Arithmetic Behavior

For operands with $F$ fractional bits, the product, addend, and result have $2F$
fractional bits. The operation is:

$$
R = (A \times B) + C
$$

In the combinational version the existing `multiply` unit supplies its full-width behavioral product. The existing
`add` unit uses its `ripple_carry_add` architecture because that topology reports either
unsigned carry or signed overflow according to `i_signed_unsigned`. The datapath does not
round, saturate, or truncate the product before addition.

---

## 6. Verification

The self-checking testbench covers the combinational version at `D = 8`: signed and
unsigned boundary cases, cancellation, overflow, and 2,000 randomized vectors against
independently widened reference results. It also gives the pipelined version a new
operation every clock, 20,000 at each of `D` = 1, 2, 5, 8, 32 and 40, half of them with
boundary values.

```bash
cd iadtm_ip/units/math/fixed_point/fused_multiply_add
make verilator_all
```

---

## 7. Synthesis Results (Yosys)

The unit is synthesizable combinational RTL. Technology-specific area and timing results
have not yet been recorded; run `make librelane_synth` to generate mapped results.

---

## 8. Known Issues / TODO

No known functional issues. Saturation, rounding, and automatic binary-point alignment
are intentionally outside this unit's contract.

---

## 9. Revision History

| Date | Revision | Description |
|------|----------|-------------|
| 2026-12-26 | 1.1 | Added `PIPELINE` and `i_clk`: three clocks, for 10 ns at sky130's slow corner. |
| 2026-08-01 | 1.0 | Initial signed/unsigned combinational implementation. |
