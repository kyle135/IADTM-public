# reset_synchronizer

**Unit path:** `iadtm_ip/units/basic_synchronous_logic/synchronizer/reset_synchronizer`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

## Overview

Per-domain reset synchroniser (roadmap `REL-01`): asynchronous assertion, synchronous
release. `o_rst_n` falls as soon as `i_async_rst_n` falls, with or without a running clock,
and rises `STAGES` rising edges of `i_clk` after `i_async_rst_n` rises. Use `o_rst_n` as
the domain's synchronous `i_rst_n`. This module is the reset-generating exception in
CODING_STANDARDS.md section 11, and it is the only place in a domain where a reset
appears in a sensitivity list.

**Maturity:** **Simulation Verified** (directed bench, Verilator 5.052, 2026-12-05)

## Interface

| Port / parameter | Direction | Description |
|------------------|-----------|-------------|
| `STAGES` | parameter | Release stages, at least 2 (default 3) |
| `i_clk` | input | Destination-domain clock |
| `i_async_rst_n` | input | Reset request, active low, asynchronous |
| `o_rst_n` | output | Domain reset, active low, released on `i_clk` |

## Reset-domain crossing contract

- Drive `i_async_rst_n` from a register or a reset pad, never from logic that can glitch.
  A glitch low resets the domain.
- While `o_rst_n` is low the domain sees at least `STAGES - 1` of its own rising edges with
  reset asserted, so its synchronous-reset flops are cleared even after a short request.
- The chain carries `ASYNC_REG` for Vivado and the synchroniser and preserve attributes for
  Quartus. In timing constraints, treat `i_async_rst_n` as asynchronous: put a false path
  on it, or analyse it as a recovery/removal path.
- Domains released by separate synchronisers leave reset in an order set by their clocks.
  When the order matters, sequence the requests, as `system/clock_reset_controller` does.

## Verification

`hvl/reset_synchronizer_tb.sv` (`make verilator_all`), 9 checks: held low while asserted;
release after exactly `STAGES` edges; asynchronous assertion mid-cycle, and with the clock
stopped; a 2 ns pulse between edges still resets the chain and releases after `STAGES`
edges; stays released.

## Users

- [`system/clock_reset_controller`](../../../system/clock_reset_controller/README.md): the
  controller's own reset and every domain reset.

## Revision History

| Date | Change |
|------|--------|
| 2026-12-05 | New unit, with a directed bench |
| 2026-12-05 | Lint waiver moved to the chain's declaration, where Verilator reports it when `o_rst_n` drives synchronous logic |
