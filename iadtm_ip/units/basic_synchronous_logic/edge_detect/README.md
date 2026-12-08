# Edge Detect

**Unit path:** `iadtm_ip/units/basic_synchronous_logic/edge_detect`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

Behavioral and structural rising- and falling-edge detectors. Each registers the input
and combines it with the current input (`pulse = signal & ~q` or `~signal & q`), so the
pulse is high from the input change to the next rising edge: one whole cycle for an
input that changes just after a rising edge, as one from a register on the same clock
does. The behavioral modules use an active-high **asynchronous** reset and the structural
ones an active-high synchronous reset (through `behavioral_dff`). Reset clears the stored
sample, so a positive detector whose input is held high pulses during reset and for the
cycle after it.

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/behavioral_positive_edge_detect_dff.sv` | `behavioural_positive_edge_detect` | Implemented |
| `hdl/behavioral_negative_edge_detect_dff.sv` | `behavioural_negative_edge_detect` | Implemented |
| `hdl/structural_positive_edge_detect_dff.sv` | `structural_positive_edge_detect` | Implemented |
| `hdl/structural_negative_edge_detect_dff.sv` | `structural_negative_edge_detect` | Implemented |

## Verification

`hvl/edge_detect_tb.sv` is a directed, self-checking regression for both behavioral
implementations: 20 checks of reset, stable input, rising and falling transitions, pulse
width, both inputs changing together, and an asynchronous reset with the inputs high.
`make verilator_all` passes; a negative detector built as a positive one fails four
checks. The structural modules are not simulated. `inc/edge_detect_filelist.mk` lists all four implementations.

## Known Issues / TODO

No unit-specific open item is recorded. See the repository issue index for shared work.

## Revision History

| Date | Commit | Author | Notes |
|------|--------|--------|-------|
| 2026-11-24 | `e29fbc12` | Kyle D. Gilsdorf | Bench fixed: it changed the inputs on the falling edge and sampled after the next rising edge, after the pulse had ended, and expected reset to suppress the pulse, which these detectors do not do. It now drives the inputs just after a rising edge and checks the RTL's behavior; a failure exits non-zero. README describes the pulse timing and the asynchronous reset of the behavioral modules. `NO_HVL.md` removed. |
