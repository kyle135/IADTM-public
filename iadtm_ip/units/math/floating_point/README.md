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

The floating-point format follows **IEEE 754-2019** (confirmed). Three precisions
are defined in `floating_point_hdl_pkg.sv`:

| Struct | Total bits | sign | exponent | mantissa | Exponent bias |
|--------|-----------|------|----------|----------|---------------|
| `fp32_s`  |  32 |  1 |  8 bits | 23 bits | 127     |
| `fp64_s`  |  64 |  1 | 11 bits | 52 bits | 1 023   |
| `fp128_s` | 128 |  1 | 15 bits |112 bits | 16 383  |

Field order in the packed struct (MSB→LSB): `{sign, exponent, mantissa}`.
For normal numbers the leading `1` of the mantissa is implied (not stored).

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
