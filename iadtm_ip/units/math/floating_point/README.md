# floating_point

**Unit path:** `iadtm_ip/units/math/floating_point`

## Overview

Custom parameterised floating-point arithmetic library. Implements add/subtract, compare,
divide, and multiply operations. A shared HDL package defines the floating-point data type.
UVM testbenches import `floating_point_hvl_pkg` and use a DPI-C reference model
(SoftFloat library).

---

## HDL Files

| File | Module | Status | Notes |
|------|--------|--------|-------|
| `hdl/floating_point_hdl_pkg.sv` | (package) | **Present** | Defines `typedef struct packed` floating-point type |
| `hdl/floating_point_add_subtract.sv` | `floating_point_add_subtract` | **Present** (completeness unknown) | |
| `hdl/floating_point_compare.sv` | `floating_point_compare` | **Present** (completeness unknown) | |
| `hdl/floating_point_divide.sv` | `floating_point_divide` | **Present** (completeness unknown) | |
| `hdl/floating_point_multiply.sv` | `floating_point_multiply` | **Present** (completeness unknown) | |

---

## Shared Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `M` | 12 | Mantissa width in bits |
| `E` | — | Exponent width (inferred from struct) |

The floating-point format is a custom packed struct (not IEEE 754 unless verified otherwise).

---

## HVL Files

| File | Status | Notes |
|------|--------|-------|
| `hvl/floating_point_hvl_pkg.sv` | **Present** | Imports DPI-C `void init()` from SoftFloat; defines reference functions |
| `hvl/floating_point_add_subtract_tb.sv` | **Present** (body unknown) | Imports `floating_point_hvl_pkg` |
| `hvl/floating_point_compare_tb.sv` | **Present** (body unknown) | |
| `hvl/floating_point_divide_tb.sv` | **Present** (body unknown) | |
| `hvl/floating_point_multiply_tb.sv` | **Present** (body unknown) | |

---

## Known Issues / TODO

- [ ] Audit all four arithmetic modules for completeness — verify special-case handling (overflow, underflow, NaN, ±Inf, ±0).
- [ ] Confirm floating-point format: is this IEEE 754 single (1+8+23) or a custom width?
- [ ] Verify DPI-C linkage to SoftFloat compiles and the `init()` function is called correctly.
- [ ] Document the custom float struct fields (sign, exponent, mantissa widths).
