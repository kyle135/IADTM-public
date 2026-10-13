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
| `hdl/dff.sv` | `dff` | Implemented wrapper |
| `hdl/structural_dff.sv` | `structural_dff` | Implemented |

## Verification

`hvl/dff_tb.sv` is a directed, self-checking regression covering reset disabled, active-
high and active-low reset, synchronous and asynchronous reset, and normal capture.
`inc/dff_filelist.mk` provides the reusable source list.

## Known Issues / TODO

- **`dff` clashes with a Quartus primitive.** Quartus ignores a module named `dff` because the
  name clashes with its `DFF` primitive, so the wrapper cannot be synthesized or instantiated
  in a Quartus project. `make altera_synth` therefore synthesizes `behavioral_dff` and
  `structural_dff`; `make xilinx_synth` synthesizes the wrapper.

See the repository issue index for status and shared work.
