# Hand-Shake Synchronizer

**Unit path:** `iadtm_ip/units/basic_synchronous_logic/synchronizer/hand_shake_synchronizer`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

## Overview

Parameterizable clock-domain crossing block that captures a source-domain request and
data bus, transfers them through destination-domain synchronizer stages, and returns an
acknowledgement through a source-domain synchronizer.

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/hand_shake_synchronizer.sv` | `hand_shake_synchronizer` | Implemented |

The `N` parameter selects the data width. `src_rst_n` and `dst_rst_n` are independent,
active-low asynchronous resets for their respective domains.

## Verification

`hvl/hand_shake_synchronizer_tb.sv` is a directed, self-checking dual-clock regression.
It covers multiple transfers, data integrity, acknowledgement return, and destination
reset during an in-flight transfer. CDC constraints are in
`inc/hand_shake_synchronizer.sdc`.

## Known Issues / TODO

- Reset the source-domain acknowledgement synchronizer stages explicitly and extend
  the regression to prove deterministic recovery when either domain resets.
