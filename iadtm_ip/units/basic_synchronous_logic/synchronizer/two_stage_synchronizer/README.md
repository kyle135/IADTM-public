# Two-Stage Synchronizer

**Unit path:** `iadtm_ip/units/basic_synchronous_logic/synchronizer/two_stage_synchronizer`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

## Overview

Parameterizable two-stage destination-domain synchronizer with an active-low asynchronous
reset. Vendor attributes identify and preserve the CDC stages for Intel and Xilinx tools:
both stages carry `ASYNC_REG` (since 2026-10-27; before, only stage 1 did, and Vivado's
`phys_opt_design` could replicate a stage-2 flop, which `report_cdc` then flags as unknown
CDC circuitry), and for Quartus stage 1 is a forced synchronizer
(`SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS`) and both stages are preserved.

## Interface

| Port | Direction | Description |
|------|-----------|-------------|
| `i_sdat[N-1:0]` | input | Asynchronous source data |
| `i_dclk` | input | Destination clock |
| `i_drst_n` | input | Destination reset, active low |
| `o_ddat[N-1:0]` | output | Synchronized output with two-cycle latency |

## Verification

`hvl/two_stage_synchronizer_tb.sv` is a directed, self-checking regression covering reset,
all-zero/all-one values, walking bits, alternating patterns, rapid changes, two-cycle
latency, and stable output. `inc/two_stage_synchronizer_filelist.mk` provides the reusable
source list.

## CDC Limitation

For `N > 1`, independent bit synchronization does not guarantee a coherent bus value when
multiple bits change together. Use Gray encoding for counters or a handshake/FIFO for
coherent multi-bit transfers.

Drive `i_sdat` from a register in the source domain. Combinational logic in front of
stage 1, such as a Gray encoder fed by a binary counter, can glitch while its inputs
change, and stage 1 can capture the glitch; Vivado reports this as CDC-10
(`fifo_asynchronous` had it until 2026-10-27).

## Known Issues / TODO

No unit-specific open item is recorded. See the repository issue index for shared work.
