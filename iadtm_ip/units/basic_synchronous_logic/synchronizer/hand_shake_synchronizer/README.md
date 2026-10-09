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

## Reset Behavior

- `src_rst_n` clears the request/data registers and sets the source-side acknowledge
  synchronizer stages to 1. The internal `src_rdy` therefore stays low for at least two
  `src_clk` cycles after reset release, and until the destination's echo has been seen
  low, so a stale acknowledge cannot clear a new request.
- `dst_rst_n` clears the destination pipeline (`dst_ack`, `dst_dat`). A request still
  held by the source is delivered again after release.
- A source reset drops a request the destination has not yet sampled.
- Wait for `src_rdy` before asserting `src_req`.

## Verification

`hvl/hand_shake_synchronizer_tb.sv` is a directed, self-checking dual-clock regression.
It covers multiple transfers, data integrity, acknowledgement return, and reset recovery:
destination reset with re-delivery, source reset while the acknowledge is returning,
both domains reset together, and a source reset that drops an undelivered request. Each
recovery case checks for X-free outputs and that the next packet arrives once and
intact. CDC constraints are in `inc/hand_shake_synchronizer.sdc`.
