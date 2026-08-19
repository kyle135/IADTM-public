# Counter

**Unit path:** `iadtm_ip/units/basic_synchronous_logic/counter`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

Collection of parameterizable binary, structural, behavioral, down-counting, and
Gray-code counters.

## HDL Files

| File | Module | Function | Status |
|------|--------|----------|--------|
| `hdl/counter.sv` | `counter` | Enabled binary counter | Implemented |
| `hdl/binary_behavioral_counter.sv` | `binary_behavioral_counter` | Up/down pointer; increment wins on simultaneous requests | Implemented |
| `hdl/binary_counter.sv` | `binary_counter` | Enabled up-counter with parallel load | Implemented |
| `hdl/binary_structural_counter.sv` | `structural_counter` | Structural enabled up-counter | Implemented |
| `hdl/gray_code_counter.sv` | `gray_code_counter` | Binary state with Gray-code output | Implemented |

## Verification

`hvl/counter_tb.sv` is a directed, self-checking regression for `counter` and
`binary_behavioral_counter`, including reset, hold, increment/decrement priority, and
wraparound. `inc/counter_filelist.mk` lists all counter implementations.

The remaining variants are implemented but do not yet have dedicated behavioral
coverage beyond compile/elaboration checks.

## Known Issues / TODO

No unit-specific open item is recorded. See the repository issue index for shared work.
