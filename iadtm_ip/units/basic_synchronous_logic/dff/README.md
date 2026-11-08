# DFF (D Flip-Flop)

**Unit path:** `iadtm_ip/units/basic_synchronous_logic/dff`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

Behavioral, structural, and wrapper D flip-flops. The behavioral and wrapper modules
support selectable reset enable, synchronous/asynchronous reset, reset polarity, and
reset value.

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/behavioral_dff.sv` | `behavioral_dff` | Implemented |
| `hdl/dff.sv` | `dff` | Implemented wrapper; not usable under Quartus |
| `hdl/structural_dff.sv` | `structural_dff` | Implemented |

## Tool Support

**The `dff` wrapper cannot be used in a Quartus project.** Quartus treats the module name
`dff` as its `DFF` primitive, so it ignores this module and can neither synthesize nor
instantiate it. In Quartus designs, instantiate `behavioral_dff` or `structural_dff`
directly. `behavioral_dff` has the wrapper's parameter and port names, but its defaults
are no reset (`ENABLE_RESET = 0`) and active-high (`ACTIVE_LOW_RESET = 0`); set both to
1 to match the wrapper's default active-low synchronous reset. `make altera_synth` synthesizes those
two; `make xilinx_synth` and the simulation flows use the wrapper. The wrapper keeps its
name because the unit, its bench (`dff_tb`) and the shared flow's targets are named after
it, and nothing in the repository instantiates it.

## Verification

`hvl/dff_tb.sv` is a directed, self-checking regression covering reset disabled, active-
high and active-low reset, synchronous and asynchronous reset, and normal capture.
`inc/dff_filelist.mk` provides the reusable source list.

## Known Issues / TODO

None open. See the repository issue index for status and shared work.

## Revision History

| Date | Change |
|------|--------|
| 2026-11-08 | `BUG-015` closed: the wrapper is documented as unusable under Quartus (Tool Support), with `behavioral_dff` and `structural_dff` as the Quartus alternatives. |
