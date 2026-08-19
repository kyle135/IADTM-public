# Toggle DFF (T Flip-Flop)

**Unit path:** `iadtm_ip/units/basic_synchronous_logic/toggle_dff`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

Behavioral, structural, and wrapper toggle flip-flops. The output toggles on each enabled
clock edge, holds otherwise, and clears through an active-high asynchronous reset.

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/behavioral_toggle_dff.sv` | `behavioural_toggle_flip_flop` | Implemented |
| `hdl/structural_toggle_dff.sv` | `structural_toggle_flip_flop` | Implemented |
| `hdl/toggle_flip_flop.sv` | `toggle_flip_flop` | Implemented wrapper |

## Verification

`hvl/toggle_dff_tb.sv` is a directed, self-checking wrapper regression covering reset,
hold, repeated toggles, mixed hold/toggle sequences, and mid-run reset.
`inc/toggle_dff_filelist.mk` provides the reusable source list.

## Known Issues / TODO

No unit-specific open item is recorded. See the repository issue index for shared work.
