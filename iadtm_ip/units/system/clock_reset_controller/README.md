# clock_reset_controller

**Unit path:** `iadtm_ip/units/system/clock_reset_controller`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

The system clock and reset controller for the IADTM_1000 roadmap (`REL-01`). It runs on
an always-on reference clock and provides:

- **Clock-source selection.** A glitch-free choice among `NCLK` system clock sources
  (oscillator, PLLs). If the selected source stops reporting lock, the controller resets
  the system and falls back to `DEFAULT_SRC`, even if the failed clock has stopped.
- **Domain resets.** `NDOM` reset domains. Each asserts asynchronously and releases on
  its own clock through a [`reset_synchronizer`](../../basic_synchronous_logic/synchronizer/reset_synchronizer/README.md).
  The domains are released one at a time, in index order.
- **Controlled reset sequencing.** A software or debug reset first asks each target
  domain to drain outstanding traffic (quiesce request and acknowledgement, with a
  timeout), then holds it in reset, waits for a stable system clock and releases it.
- **Reset-cause capture.** Sticky cause bits for power-on, the reset pin, the watchdog,
  software, debug and loss of lock, plus fault bits for quiesce and release timeouts.
- **APB registers** on the reference clock.

| Field | Value |
|-------|-------|
| Roadmap IDs | REL-01 |
| Priority / inclusion | P0, required |
| Issue / owner | TBD / TBD |
| Implementation state | Implemented (new RTL) |
| Maturity | **Simulation Verified** (directed regression, Verilator 5.052); synthesizes out of context with Vivado 2024.2 (xc7a35t: 186 LUTs, 118 registers). Not run on hardware |
| Dependencies and reuse | `reset_synchronizer`, `two_stage_synchronizer` |

---

## HDL Files

| File | Module | Notes |
|------|--------|-------|
| `hdl/clock_reset_controller.sv` | `clock_reset_controller` | Top: sequencer, causes, registers |
| `hdl/glitch_free_clock_mux.sv` | `glitch_free_clock_mux` | N-input break-before-make clock mux with forced-off inputs |

---

## Module: `clock_reset_controller`

### Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `NCLK` | 2 | Clock sources, 2..8 |
| `NDOM` | 3 | Reset domains, 1..8 |
| `DEFAULT_SRC` | 0 | Source selected at power-on and after a loss of lock |
| `RST_STAGES` | 3 | Reset-release synchroniser depth, at least 2 |
| `TW` | 16 | Timer width in reference cycles |
| `POR_HOLD` | 16 | Reference cycles held after power-on before the release starts |
| `RST_HOLD` | 8 | Minimum reference cycles a reset is held |
| `EXT_FILTER` | 4 | The reset pin must be low this many reference cycles to count |
| `QTO_DEFAULT` | 1024 | Quiesce timeout after power-on (register `QTO`) |
| `REL_TIMEOUT` | 256 | Reference cycles to wait for one domain to leave reset |
| `LOCK_RST` | 1 | Reset the system and fail over when the selected source loses lock |

### Ports

| Port | Direction | Domain | Description |
|------|-----------|--------|-------------|
| `i_clk_ref` | input | — | Always-on reference clock. Must run during power-on reset |
| `i_por_n` | input | async | Power-on reset, active low. The only reset of the controller itself |
| `i_src_clk[NCLK-1:0]` | input | — | Clock sources, mutually asynchronous |
| `i_src_ok[NCLK-1:0]` | input | async | Source usable (PLL locked, oscillator stable) |
| `o_clk_sys` | output | — | Selected system clock |
| `i_dom_clk[NDOM-1:0]` | input | — | Each domain's clock; may be `o_clk_sys` or anything else |
| `o_dom_rst_n[NDOM-1:0]` | output | domain *d* | Domain reset, active low; use it as the domain's synchronous `i_rst_n` |
| `o_quiesce_req[NDOM-1:0]` | output | ref | Drain request (level) |
| `i_quiesce_ack[NDOM-1:0]` | input | async | Domain has drained. Tie high for a domain with nothing to drain |
| `i_ext_rst_n` | input | async | Reset pin, active low, filtered |
| `i_wdt_rst_req` | input | async | Watchdog reset request, acts on its rising edge |
| `i_dbg_rst_req` | input | async | Debug reset request, acts on its rising edge |
| `i_psel`, `i_penable`, `i_pwrite`, `i_paddr[7:0]`, `i_pwdata[31:0]` | input | ref | APB slave |
| `o_pready`, `o_prdata[31:0]`, `o_pslverr` | output | ref | APB response, no wait states |
| `o_rst_cause[5:0]` | output | ref | Same as `RST_CAUSE` |
| `o_ready` | output | ref | Sequencer running: no reset in progress |

### Reset requests

| Request | Domains | Quiesce first | Cause bit |
|---------|---------|---------------|-----------|
| `i_por_n` low | all | no | `POR` (clears every other cause) |
| `i_ext_rst_n` low for `EXT_FILTER` cycles | all, held while the pin is low | no | `EXT` |
| `i_wdt_rst_req` rising edge | all | no | `WDT` |
| Loss of lock on the selected source | all | no | `LOCK` |
| `SW_RST` bit 0 | all | yes | `SW` |
| `i_dbg_rst_req` rising edge | all | yes | `DBG` |
| `SW_RST` domain mask | the domains in the mask | yes | none |

The pin, the watchdog and loss of lock act at once from any state, because the system may
be hung or have no clock. A software or debug request arriving during another sequence is
kept and acted on once the controller is running again. A request without a quiesce
cancels any request still waiting.

### Sequencer

```
S_POR ──(POR_HOLD)──> S_WAIT_CLK ──(source usable, mux idle, pin released)──> S_RELEASE
                           ^                                                        │
                           │                                          domains 0..NDOM-1
                        S_HOLD <──(acknowledged or timeout)── S_QUIESCE <── S_RUN <─┘
                           ^                                                  │
                           └──────── pin / watchdog / loss of lock ───────────┘ (any state)
```

- **S_HOLD** keeps the targets in reset for at least `RST_HOLD` reference cycles, and
  until the controller has seen every target's `o_dom_rst_n` low.
- **S_RELEASE** releases one target at a time and waits for its `o_dom_rst_n` to come back
  high before going to the next, so domain *d* leaves reset only after domains *0..d-1*
  have left it. If a domain has not left reset after `REL_TIMEOUT` cycles (its clock has
  stopped), it stays in reset, its `FAULT` release bit is set and the sequence goes on.
  A later domain reset of that domain retries the release.
- **Quiesce.** `o_quiesce_req[d]` stays high until every target acknowledges or `QTO`
  reference cycles pass; a domain that did not acknowledge gets its `FAULT` quiesce bit.
  The request drops when the reset is applied, so the handshake is four-phase: drop
  `i_quiesce_ack` when the request drops (the domain's own reset does this).

### Clock selection and fail-over

A `CLK_SEL` write is accepted only while the controller is running, no switch is in
progress, the index is below `NCLK` and the source reports `i_src_ok`. Otherwise the write
completes with `PSLVERR` and nothing changes. During a switch `o_clk_sys` stays low for
about three cycles of the old source and three of the new one. No domain is reset.

If the selected source's `i_src_ok` drops while the system runs (or while the controller
is releasing or quiescing domains), the controller resets every domain, forces the
failed source's enable off and selects `DEFAULT_SRC`. The force-off clears the enable
without a clock edge, so this works when the failed clock has stopped. It can shorten one
phase of `o_clk_sys`, but only while every domain is held in reset. The force-off is
removed once the source is off and either deselected or usable again. If `DEFAULT_SRC`
itself fails, the system stays in reset until it reports usable again.

### Register map

Byte addresses, 32-bit registers. An unmapped address, a write to a read-only register,
or a refused write completes with `PSLVERR`.

| Offset | Name | Access | Fields |
|--------|------|--------|--------|
| 0x00 | `ID` | RO | [31:16] `0x4352`, [15:8] `NDOM`, [7:0] `NCLK` |
| 0x04 | `CLK_SEL` | RW | [7:0] requested source index |
| 0x08 | `CLK_STATUS` | RO | [7:0] active source (`0xFF` if none), [8] switch in progress, [23:16] `i_src_ok`, [31:24] sources forced off |
| 0x0C | `RST_CAUSE` | W1C | [0] POR, [1] EXT, [2] WDT, [3] SW, [4] DBG, [5] LOCK. Power-on value `0x01`. Sticky: causes add up until software clears them |
| 0x10 | `SW_RST` | WO | [31:16] key `0x5AFE`, [15:8] domain mask, [0] system reset. A wrong key gives `PSLVERR` and no reset. Reads 0 |
| 0x14 | `RST_STATUS` | RO | [7:0] domains in reset, [15:8] quiesce requests, [18:16] sequencer state, [24] running |
| 0x18 | `QTO` | RW | [TW-1:0] quiesce timeout, reference cycles |
| 0x1C | `FAULT` | W1C | [7:0] domain did not leave reset in time, [15:8] domain did not acknowledge quiesce in time |

---

## Clock, reset and CDC contract

- **Reference domain.** The sequencer, registers and APB slave run on `i_clk_ref`, reset by
  `i_por_n` through a reset synchroniser. `i_clk_ref` must run while `i_por_n` is low, so
  the synchronous registers are reset before the release (CODING_STANDARDS.md section 6).
- **Asynchronous inputs** (`i_src_ok`, `i_quiesce_ack`, `i_ext_rst_n`, `i_wdt_rst_req`,
  `i_dbg_rst_req`, the mux enables and the domain resets read back) each pass through
  one `two_stage_synchronizer` bit. They are independent single-bit signals, so no bus
  coherency is needed. Watchdog and debug requests must stay high for at least two
  reference cycles.
- **Domain resets.** `o_dom_rst_n[d] = reset_synchronizer(i_dom_clk[d], i_por_n & ~hold[d])`.
  `hold` is a reference-domain register, so the asynchronous request does not glitch.
  A domain sees at least `RST_STAGES - 1` of its own clock edges with reset low. The
  async-reset flops in `reset_synchronizer` and `glitch_free_clock_mux` are the documented
  exception in CODING_STANDARDS.md section 11. Everything else uses a synchronous reset.
- **Clock mux.** Each source's enable request passes through a 2-flop synchroniser on that
  source, and the enable changes on that source's falling edge. An enable rises only
  after every other enable has been seen low. The select is a reference-domain register
  that changes only when the mux is idle.
- **Release timeout.** `REL_TIMEOUT` must cover `RST_STAGES` periods of the slowest
  domain clock plus about four reference cycles.

## Implementation notes

- The mux output is a behavioural AND-OR. On an FPGA, map it to the vendor's glitch-free
  clock buffer (Xilinx `BUFGCTRL`/`BUFGMUX_CTRL`, Intel `ALTCLKCTRL`) or constrain it as a
  generated clock. On an ASIC, replace it with technology clock-gating and mux cells (see
  the `system/clock_gating_wrapper` and `clock_source_pll` placeholders). The out-of-context
  Vivado run placed BUFGs on the clock nets automatically. No board timing constraints
  exist yet.
- Clock-loss detection relies on the source's own `i_src_ok`. A frequency monitor that
  checks a source against the reference clock belongs to `system/fault_manager` (`REL-02`).
- The controller does not gate clocks or sequence power (`REL-04`).

## Verification

Run `make verilator_all` in this directory. `hvl/clock_reset_controller_tb.sv` is a directed,
self-checking bench: 74 checks, `ALL 74 CHECKS PASSED` under Verilator 5.052 (2026-12-05).

Its setup uses a 20 ns reference clock, a 10 ns oscillator and a 4 ns PLL that can lose
lock and stop. Domains 0 and 2 run on `o_clk_sys`; domain 1 runs on an independent 7 ns
clock that can stop. Coverage:

| Area | Checks |
|------|--------|
| Power-on | Resets low from time 0 and held while `i_por_n` is low; release order 0, 1, 2; cause `POR`; `o_clk_sys` from source 0 |
| Registers | `ID`, `QTO` default, W1C of `RST_CAUSE` and `FAULT`, `PSLVERR` for unmapped and read-only addresses |
| Clock selection | Refused for an unlocked or out-of-range source; switch 0→1→0 with periods measured; no domain reset during a switch |
| Glitch monitor | Every `o_clk_sys` phase is at least 2 ns while domain 0 is out of reset, for the whole run |
| Software resets | Wrong key refused; domain reset with quiesce (request only to the target; reset only after the acknowledgement; other domains untouched); quiesce timeout and its fault bit; full system reset with release order |
| Other causes | Watchdog (no quiesce), reset pin (2-cycle glitch filtered, held reset while low), debug (with quiesce) |
| Fail-over | Loss of lock with source 1 running, and with source 1 stopped high: reset, cause `LOCK`, back on source 0, force-off released |
| Release timeout | Domain 1's clock stopped: kept in reset, fault bit set, the other domains released; recovers with a domain reset once its clock returns |

**Mutation check (2026-12-05).** With the mux interlock removed (an enable may rise while
another is still on), the glitch monitor reports three 1 ns phases and the bench fails.

**Synthesis.** `make xilinx_synth` (Vivado 2024.2, default part xc7a35tcpg236-1, out of
context): completes with no errors or critical warnings; 186 LUTs, 118 registers, 6 BUFGs.
The only warning is that `o_pready` is a constant 1.

**Not yet done:** formal CDC/RDC sign-off (`hvl/cdc_rdc/`), board timing constraints,
and hardware.

**LibreLane (2026-12-22).** `make librelane` (LibreLane 3.0.17, sky130_fd_sc_hd, 10 ns on all three
clocks, taken as asynchronous): the flow completes and meets hold. Worst setup slack is +1.30 ns at
tt and **-0.63 ns at ss** (100C, 1.60 V), from `i_paddr` to `o_prdata`.

## Revision History

| Date | Change |
|------|--------|
| 2026-12-05 | New unit: RTL, directed bench (74 checks), Vivado out-of-context synthesis |
| 2026-12-22 | First LibreLane run recorded; it misses setup at the slow corner |
