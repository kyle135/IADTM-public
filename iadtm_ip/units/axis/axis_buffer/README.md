# axis_buffer

**Unit path:** `iadtm_ip/units/axis/axis_buffer`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

A one-entry AXI-Stream pipeline register. `axis_out_valid` and `axis_out_data` are
registered; the register takes a new beat whenever it is empty or its current beat is
being accepted downstream in the same clock, so the stage passes one beat per clock and
adds one clock of latency. A beat on the output holds, unchanged, until
`axis_out_ready` takes it, and `axis_out_valid` never waits for `axis_out_ready`.

`axis_in_ready` is combinational from `axis_out_ready` (`~axis_out_valid |
axis_out_ready`): the stage registers the forward path only. It is not a skid buffer and
does not cut the ready path.

Used by `fifo/fifo_to_axis` and by the DDS `wave_mux` and `symbol_interface`.

Until 2026-12-07 this was a two-register state machine with two faults (`BUG-074`):
a beat moved to the output only in a clock where `axis_out_ready` was already high, so
a sink that waits for `TVALID` before raising `TREADY` deadlocked; and `axis_out_valid`
was cleared on the next clock whether or not the beat had been accepted, so a beat was
lost when the sink stalled. It also added two clocks of latency instead of one.

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/axis_buffer.sv` | `axis_buffer` | **Complete** (rewritten 2026-12-07) |

---

## Module: `axis_buffer`

| Parameter | Default | Description |
|-----------|---------|-------------|
| `D` | 32 | Data bus width in bits |

| Port | Direction | Description |
|------|-----------|-------------|
| `axis_clk` | input | AXI-Stream clock |
| `axis_rst_n` | input | Asynchronous reset, active low (clears `axis_out_valid` and `axis_out_data`) |
| `axis_in_ready` | output | Ready to accept a beat: `~axis_out_valid \| axis_out_ready` |
| `axis_in_valid` | input | Upstream data valid |
| `axis_in_data[D-1:0]` | input | Upstream data |
| `axis_out_ready` | input | Downstream ready |
| `axis_out_valid` | output | Downstream data valid (registered) |
| `axis_out_data[D-1:0]` | output | Downstream data (registered) |

---

## Verification

`hvl/axis_buffer_tb.sv` is a directed, self-checking bench (`make verilator_all`):

| Test | Checks |
|------|--------|
| T1 | Single beat |
| T2 | Back-pressure, then release |
| T3 | 8 beats in a row |
| T4 | Alternating 2-cycle stalls |
| T5 | Sink stalls with a beat on the output: valid and data hold, `axis_in_ready` low |
| T6 | Sink raises ready only after it sees valid: the beat arrives |
| T7 | 600 beats with random source gaps and sink back-pressure: in order, once each, held while stalled |
| T8 | Reset with a beat held: valid clears, the next beat is exact |

T5 to T8 were added with the rewrite. By inspection the old design would hang at T5 and T6
(its output never becomes valid while the sink holds ready low) and lose beats in T7.
The bench passes 35 of 35 in Verilator 5.052 and Questa 2021.1 (2026-12-07). T7's source,
sink and checker work at the clock edge, as the DUT does: driving it through `send()` and the
clocking block, the source and the DUT disagreed about which beats were taken once the sink
changed `axis_out_ready` every clock, and the test hung. A timeout prints `[FAIL]`, so a hang
fails the make target.

---

## Known Issues / TODO

None.
