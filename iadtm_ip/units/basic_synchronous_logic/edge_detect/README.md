# Edge Detect

**Unit path:** `iadtm_ip/units/basic_synchronous_logic/edge_detect`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

Behavioral and structural rising- and falling-edge detectors. Each implementation emits
a one-cycle pulse after the sampled input changes state and uses an active-high
synchronous reset.

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/behavioral_positive_edge_detect_dff.sv` | `behavioural_positive_edge_detect` | Implemented |
| `hdl/behavioral_negative_edge_detect_dff.sv` | `behavioural_negative_edge_detect` | Implemented |
| `hdl/structural_positive_edge_detect_dff.sv` | `structural_positive_edge_detect` | Implemented |
| `hdl/structural_negative_edge_detect_dff.sv` | `structural_negative_edge_detect` | Implemented |

## Verification

`hvl/edge_detect_tb.sv` is a directed, self-checking regression for both behavioral
implementations. It covers reset, stable input, rising and falling transitions, pulse
width, and mid-run reset. `inc/edge_detect_filelist.mk` lists all four implementations.

## Known Issues / TODO

No unit-specific open item is recorded. See the repository issue index for shared work.
