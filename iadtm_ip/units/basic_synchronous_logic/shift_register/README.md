# Shift Register

**Unit path:** `iadtm_ip/units/basic_synchronous_logic/shift_register`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

Parameterizable left shift register with synchronous active-high reset, parallel load,
serial input, parallel output, and an MSB serial output. Parallel load has priority over
shifting.

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/shift_register.sv` | `left_shift_register` | Implemented |

The `RW` parameter selects the register width (default: 32 bits).

## Verification

`hvl/left_shift_register_tb.sv` is a directed, self-checking regression covering reset,
parallel load, shifting zeros and ones, hold, load priority, serial output, and mid-run
reset. `inc/left_shift_register_filelist.mk` provides the reusable source list.

## Known Issues / TODO

No unit-specific open item is recorded. See the repository issue index for shared work.
