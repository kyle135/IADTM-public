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
| `hdl/counter.sv` | `counter` | Enabled binary up-counter, asynchronous active-low reset | Implemented |
| `hdl/binary_behavioral_counter.sv` | `binary_behavioral_counter` | Up/down pointer; increment wins on simultaneous requests | Implemented |
| `hdl/binary_counter.sv` | `binary_counter` | Enabled up-counter with parallel load | Implemented |
| `hdl/binary_structural_counter.sv` | `structural_counter` | Structural enabled up-counter | Implemented |
| `hdl/gray_code_counter.sv` | `gray_code_counter` | Binary state with Gray-code output | Implemented |

## Verification

`hvl/counter_tb.sv` is a directed, self-checking regression for `counter` and
`binary_behavioral_counter`, including reset, hold, increment/decrement priority, and
wraparound. `make verilator_all` passes: `counter` is checked in reset, held, after 8
increments, on an asynchronous reset between clock edges, and after a full wrap
(2^C + 2 increments land on 2). A down-counting `counter` fails three checks. `inc/counter_filelist.mk` lists all counter implementations.

The remaining variants are implemented but do not yet have dedicated behavioral
coverage beyond compile/elaboration checks.

## Known Issues / TODO

No unit-specific open item is recorded. See the repository issue index for shared work.

## Revision History

| Date | Commit | Author | Notes |
|------|--------|--------|-------|
| 2026-11-24 | `e29fbc12` | Kyle D. Gilsdorf | Bench fixed: it expected `counter` to count down, as before `fa85d5a6` made it count up, and its `binary_behavioral_counter` sequence ended the run before the full-wrap test, which checked nothing. Both sequences now finish before the summary, the wrap and asynchronous reset are checked, and a failure exits non-zero. `counter.sv` header says "counts up". `NO_HVL.md` removed. |
