# pulse_event_synchronizer

**Unit path:** `iadtm_ip/units/basic_synchronous_logic/synchronizer/pulse_event_synchronizer`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

## Overview

Moves single-cycle events (interrupt edges, doorbells, completions, counter ticks) from
one clock domain to an asynchronous one. A plain two-flop synchroniser can lose a pulse,
or merge two, without any sign of it. This unit makes every loss visible (roadmap `REL-01`,
`CPU-04`):

- Each source cycle with `i_src_event` high is one event. Each destination cycle with
  `o_dst_event` high is one delivered event.
- `o_src_busy` is high when an event offered in that cycle would be refused, and
  `o_src_drop` marks each refused event. The source can stall, retry or count the loss.
  Every accepted event is delivered exactly once.

`MODE` picks the method to suit the event rate:

| `MODE` | Method | Events in flight | Source cycles per event (approx.) | Use for |
|--------|--------|------------------|-----------------------------------|---------|
| 0 | 2-phase toggle with echo | 1 | 3 source + 3 destination | Sparse events (interrupt edges, doorbells); smallest |
| 1 | 4-phase request/acknowledge | 1 | 6 source + 6 destination | Sparse events where a level-based handshake is wanted; most tolerant of a one-sided reset |
| 2 | Gray-coded event counter with credit return | up to 2**`CW` - 1 | 1, while the destination keeps up | Bursts and back-to-back events (ticks, completions) |

**Maturity:** **Simulation Verified** (Verilator 5.052, 2026-12-05). Synthesizes with
Vivado 2024.2: toggle mode uses 7 LUTs and 7 registers, counter mode (`CW` = 4) 16 LUTs and
31 registers.

| Field | Value |
|-------|-------|
| Roadmap IDs | REL-01, CPU-04 |
| Priority / inclusion | P0, required |
| Issue / owner | TBD / TBD |
| Implementation source | New RTL; reuses `two_stage_synchronizer` and `gray_code` |

## Interface

| Port / parameter | Direction | Domain | Description |
|------------------|-----------|--------|-------------|
| `MODE` | parameter | — | 0 toggle, 1 handshake, 2 counter (default 0) |
| `CW` | parameter | — | Counter width for `MODE` 2, at least 2 (default 4) |
| `i_src_clk` | input | — | Source clock |
| `i_src_rst_n` | input | source | Source reset, active low, synchronous |
| `i_src_event` | input | source | One event per cycle high |
| `o_src_busy` | output | source | An event in this cycle would be refused |
| `o_src_drop` | output | source | `i_src_event & o_src_busy`: an event was refused this cycle |
| `i_dst_clk` | input | — | Destination clock |
| `i_dst_rst_n` | input | destination | Destination reset, active low, synchronous |
| `o_dst_event` | output | destination | One delivered event per cycle high (registered) |

## Behavior

- **Toggle (0).** An accepted event flips a source register. The destination detects the
  change, delivers one event, and echoes the level back. `o_src_busy` is high while the
  echo differs from the source level, so only one event is in flight.
- **Handshake (1).** An accepted event raises a request, which is held until the
  destination's acknowledge arrives. The destination delivers on the request's rising
  edge. `o_src_busy` stays high until the acknowledge has fallen again.
- **Counter (2).** The source counts accepted events and sends the count across in Gray
  code, from a register. The destination delivers one event per cycle while its delivered
  count is behind, and returns that count in Gray code as credit. `o_src_busy` is high when
  2**`CW` - 1 events are outstanding, so the counts never overtake each other. If the
  destination is at least as fast as the source and 2**`CW` - 1 covers the round trip
  (about 3 source + 3 destination cycles), back-to-back events never see busy.
- **Latency.** A delivered event appears about 3 destination cycles after the source
  accepts it, in every mode.

## CDC and reset contract

- Every crossing goes through `two_stage_synchronizer`: single bits in modes 0 and 1,
  registered Gray counts in mode 2, where one bit changes per step. In timing
  constraints, limit the skew between the bits of a Gray count crossing, e.g. with
  `set_max_delay -datapath_only` of one source period, as for an async FIFO pointer.
- **Reset both sides together.** In modes 0 and 2 each side holds state the other side
  mirrors: a toggle level or a count. Resetting only one side can deliver one spurious
  event (toggle) or a burst of them (counter). Assert both resets for an overlapping
  interval, as one reset request through two `reset_synchronizer`s does. Mode 1 never
  locks up or delivers a burst after a one-sided reset. But a destination reset while a
  request is held can deliver that event a second time.
- `two_stage_synchronizer` still uses the legacy asynchronous reset (CODING_STANDARDS.md
  section 15). The unit's own flops use the synchronous reset. A lint waiver on the two
  reset ports records that mix.

## Verification

Run `make verilator_all`. `hvl/pulse_event_synchronizer_tb.sv` runs nine harnesses in
parallel: each mode at three clock ratios (source period 4 ns against destination 12 ns,
10 ns against 8.6 ns, and 12 ns against 4 ns). Each harness drives 3,000 cycles of random
events at 30 % density, then a 200-cycle back-to-back burst, then 20 isolated events,
and checks:

- offered = accepted + dropped, and `o_src_drop` equals `o_src_busy` whenever an event is
  offered;
- delivered = accepted after draining, and no delivery ever runs ahead of acceptance;
- busy falls once traffic stops, and the source is idle after each isolated event;
- counter mode with the faster destination drops nothing (1,085 and 1,077 events
  delivered); every other harness exercises the busy path.

All 9 harnesses (54 checks) pass: `ALL TESTS PASSED (9 harnesses)`.

**Mutation checks (2026-12-05).** Each of these makes the bench fail with delivered ≠
accepted: toggle with busy held low; handshake with busy ignoring the falling
acknowledge; counter with busy held low.

**Synthesis.** `make xilinx_synth` (Vivado 2024.2, xc7a35tcpg236-1, out of context, toggle
mode by default): 7 LUTs, 7 registers. Counter mode, synthesised through a wrapper:
16 LUTs, 31 registers. Neither run reported errors or critical warnings.

## Revision History

| Date | Change |
|------|--------|
| 2026-12-05 | New unit: three modes, bench with nine harnesses, Vivado synthesis |
