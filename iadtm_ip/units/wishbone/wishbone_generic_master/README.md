# wishbone_generic_master

**Unit path:** `iadtm_ip/units/wishbone/wishbone_generic_master/`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

A parameterised **Wishbone B4 pipelined** master bridged from an
**AXI4-Lite slave** request interface. Surrounding logic issues
transactions over AXI-Lite (AW/W/B and AR/R channels); this module queues
them in a request FIFO and translates them into Wishbone B4 pipelined
cycles on its south-side master port. Up to `MAX_OUTSTANDING` requests are
kept in flight and their responses are returned in order on B and R.

`ack_i` returns `OKAY`. `rty_i` re-issues the request, without limit by
default or at most `MAX_RETRIES` times; `err_i`, or an exhausted retry
budget, returns `SLVERR`. With the default parameters the unit behaves as the
original single-outstanding, unlimited-retry master.

The Wishbone `LOCK_O`, `TGA_O` and `TGC_O` outputs are optional and tied to 0 by
default: a requester-side `req_lock_i` holds the bus across requests (for an atomic
read-modify-write through [`wishbone_bus_arbiter`](../wishbone_bus_arbiter/README.md)),
`TGA_O` can carry each request's AXI `AxPROT`, and `TGC_O` a per-cycle tag.

---

## Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `D` | 32 | Data bus width (8, 16, 32, or 64). |
| `A` | 32 | Address bus width. |
| `B` | `D/8` | Byte-select / `wstrb` / `sel_o` width. |
| `REQ_DEPTH` | 1 | Request FIFO entries. Also the depth of each of the B and R response queues. |
| `MAX_OUTSTANDING` | 1 | Wishbone requests kept in flight. Clamped to `REQ_DEPTH`; `1` is single-outstanding. |
| `MAX_RETRIES` | 0 | Re-issues allowed after `rty_i` before the request completes with `SLVERR`. `0` retries without limit. |
| `USE_LOCK` | 0 | 1: `req_lock_i` holds `cyc_o` and drives `lock_o`. 0: `lock_o` = 0 and `req_lock_i` is ignored. |
| `USE_TGA` | 0 | 1: `tga_o` carries the `AxPROT` of the request on the bus. 0: `tga_o` = 0. |
| `USE_TGC` | 0 | 1: `tgc_o` carries `req_tgc_i`, held for the whole cycle. 0: `tgc_o` = 0 and `req_tgc_i` is ignored. |

---

## Interfaces

### AXI4-Lite slave (north / request side)

| Channel | Signal | Direction | Notes |
|---------|--------|-----------|-------|
| AW | `s_axi_awvalid`, `s_axi_awready`, `s_axi_awaddr[A-1:0]`, `s_axi_awprot[2:0]` | in/out/in/in | Write address |
| W  | `s_axi_wvalid`, `s_axi_wready`, `s_axi_wdata[D-1:0]`, `s_axi_wstrb[B-1:0]` | in/out/in/in | Write data |
| B  | `s_axi_bvalid`, `s_axi_bready`, `s_axi_bresp[1:0]` | out/in/out | Write response |
| AR | `s_axi_arvalid`, `s_axi_arready`, `s_axi_araddr[A-1:0]`, `s_axi_arprot[2:0]` | in/out/in/in | Read address |
| R  | `s_axi_rvalid`, `s_axi_rready`, `s_axi_rdata[D-1:0]`, `s_axi_rresp[1:0]` | out/in/out/out | Read data + response |

### Requester sideband

| Signal | Width | Direction | Notes |
|--------|-------|-----------|-------|
| `req_lock_i` | 1 | in | `USE_LOCK`: hold the bus while high (see [Tags and lock](#tags-and-lock)) |
| `req_tgc_i` | 3 | in | `USE_TGC`: cycle tag of the next cycle |

Tie both to 0 when the matching parameter is 0.

AW and W are accepted independently, each into a one-entry holding register,
and become one write request once both have arrived. Writes take priority over
reads when both are ready in the same cycle. Each channel accepts a new beat in
the same cycle its holding register drains, so back-to-back requests are not
slowed by the intake.

### Wishbone B4 pipelined master (south / fabric side)

| Signal | Width | Direction | Notes |
|--------|-------|-----------|-------|
| `clk_i`, `rst_i` | 1 | in | Synchronous reset, active-high |
| `addr_o` | `A` | out | Address |
| `dat_o` | `D` | out | Write data |
| `dat_i` | `D` | in  | Read data |
| `we_o`  | 1 | out | Write-enable (1=write, 0=read) |
| `sel_o` | `B` | out | Byte select. Reads drive all-ones. |
| `stb_o` | 1 | out | Strobe — held until `!stall_i` |
| `cyc_o` | 1 | out | Cycle in progress; drops for one clock after `err_i` / `rty_i`; held by a lock |
| `lock_o` | 1 | out | `USE_LOCK`: registered `req_lock_i`, low with `cyc_o`; else 0 |
| `tga_o` | 3 | out | Address tag: `USE_TGA`: request's `AxPROT`; else 0 |
| `tgc_o` | 3 | out | Cycle tag: `USE_TGC`: `req_tgc_i` for the cycle; else 0 |
| `ack_i` | 1 | in | Request completed normally |
| `err_i` | 1 | in | Request completed with error; terminates the cycle |
| `rty_i` | 1 | in | Slave requests retry; terminates the cycle |
| `stall_i` | 1 | in | Slave back-pressure on STB |

---

## Architecture

```
 AW/W holding regs ──┐
                     ├──► request FIFO ──► issue (STB) ──► Wishbone slave
 AR holding reg    ──┘    REQ_DEPTH          up to MAX_OUTSTANDING in flight
                              ▲                          │ ack / err / rty
                              │ oldest entry answered    ▼
                              └────────────── response handling ──► B FIFO ──► AXI B
                                                                 └─► R FIFO ──► AXI R
```

- **Request FIFO.** An entry is written when an AXI request is accepted and
  freed when its Wishbone response arrives. Three pointers walk it: write, the
  oldest unanswered entry (head), and the next entry to issue.
- **Issue.** `stb_o` is presented for the next unissued entry whenever fewer than
  `MAX_OUTSTANDING` requests are in flight; it depends only on registered state, so
  it never reacts combinationally to `ack_i`, `err_i`, `rty_i` or `stall_i`. A request
  is in flight from the clock it is accepted (`stb_o & !stall_i`) until it is answered.
- **Responses** arrive in order for the head entry. A response in the clock a
  request is accepted answers that request (a combinational slave). Write results go
  to the B queue and read results to the R queue.
- **Response credits.** A request enters the FIFO only if its channel has a free
  response slot (`REQ_DEPTH` per channel counting queued requests plus responses the
  AXI master has not yet taken), so a stalled `bready` / `rready` can never drop a
  response; it just stops new requests of that type.
- **Ordering.** Wishbone requests are issued in the order they were accepted. B
  responses come back in write order and R responses in read order. AXI-Lite has
  independent B and R channels, so no ordering between a read and a write response
  is implied.

---

## Behaviour

- **Single-outstanding by default.** With `MAX_OUTSTANDING = 1` exactly one Wishbone
  request is in flight at a time, as in v2.0. A larger `MAX_OUTSTANDING` with a
  matching `REQ_DEPTH` issues the next STB while earlier requests are still waiting
  for `ack_i`.
- **`err_i` and `rty_i` terminate the cycle.** `cyc_o` drops for one clock, the
  requests behind the failed one are abandoned and re-issued afterwards, and the
  slave must not answer those younger requests (Wishbone B4 cycle termination).
- **`rty_i` retries the request.** It is re-issued after the idle clock, at most
  `MAX_RETRIES` times when that is non-zero. The next `rty_i` after that completes
  the request with `SLVERR`, so a request is attempted at most `MAX_RETRIES + 1` times;
  a write that gave up was never acknowledged. The retry count restarts for every
  request. With `MAX_RETRIES = 0` the master retries indefinitely (wire a watchdog at the
  requester for production use).
- **Error propagation.** `err_i` -> `SLVERR` on the matching AXI-Lite
  response channel. Read data is captured from `dat_i` for `ack_i` and `err_i`.
- **Reads drive `sel_o = {B{1'b1}}`.** Writes pass `wstrb` straight
  through to `sel_o`.
- **Tags.** `lock_o`, `tga_o` and `tgc_o` are 0 unless their parameter is set; see
  below.

---

## Tags and lock

Each is off by default, and off means the output is 0 and its input is ignored.

- **`USE_LOCK`.** `req_lock_i` is registered. One clock after it rises, `cyc_o` and
  `lock_o` go high even with nothing queued, and `cyc_o` stays high between requests
  until one clock after `req_lock_i` falls (and every request in flight is answered).
  An arbiter that keeps the grant for the length of `CYC_O`, such as
  [`wishbone_bus_arbiter`](../wishbone_bus_arbiter/README.md), then lets no other master
  in, so a requester can make a read-modify-write atomic: raise `req_lock_i` no later
  than the AXI handshake of the read, and lower it after the write's B response. The
  read's `STB_O` comes at least one clock after `lock_o`. `err_i` and `rty_i` still end
  the cycle (`cyc_o` and `lock_o` drop for one clock), and an arbiter may hand the bus
  to another master in that clock, so a locked sequence is only atomic if none of its
  requests is answered with `err_i` or `rty_i`. Keeping `req_lock_i` high keeps the bus.
- **`USE_TGA`.** `tga_o` is the `AxPROT` that came with the request on `addr_o`
  (`s_axi_awprot` for writes, `s_axi_arprot` for reads: bit 0 privileged, bit 1
  non-secure, bit 2 instruction). It travels through the request FIFO, so a re-issued
  request keeps it.
- **`USE_TGC`.** `req_tgc_i` is sampled every clock while `cyc_o` is low. The value from
  the clock before `cyc_o` rises is on `tgc_o` for the whole cycle. Requests that share a
  cycle share its tag, so change `req_tgc_i` only between cycles (after the responses of
  the requests before it); a cycle reopened after `err_i` / `rty_i` takes a new sample.

---

## Verification

| File | What it does |
|------|--------------|
| `hvl/wishbone_generic_master_tb.sv` | Self-checking bench (1199 checks). `wgm_env` pairs one DUT configuration with a pipelined Wishbone B4 slave model (stall cycles, response latency, combinational ack, per-word `err_i` / `rty_i` faults, word memory, B4 protocol checks), AXI-Lite drivers, a lock and tag monitor and the shared `WishBone_if` protocol checker; the top level runs eleven configurations in turn. |

Run with `make verilator_all` (Verilator 5.052: 1199 PASS, 0 FAIL). The drivers read the DUT
through a clocking block (`cb`, `#1step` input skew), so every check sees the value from just
before the clock edge. The burst drivers also write each AXI signal at most once per time step:
a beat that ends on the clock where the next beat starts leaves VALID or READY high. Verilator
5.052 keeps the first of two `<=` writes to one signal from a loop in the same time step, not the
last ([verilator#8346](https://github.com/verilator/verilator/issues/8346)). Under the old
"drop VALID, then raise it" drivers, every write and read after the first in T13 timed out.

The slave model checks, on every clock, that `STB_O` is held while stalled, that `CYC_O`
drops the clock after `err_i` / `rty_i`, and that request signals are never X.

In every configuration a [`WishBone_if`](../README.md#shared-interface-wishbone_if)
instance also checks the Wishbone port against the shared B4 protocol assertions; it must
see requests and responses and no violation. Two RTL mutants pass every other check in
the bench and fail only these: `sel_o` inverted while `stall_i` is high and restored
before the request is taken (R_HOLD), and `cyc_o` that no longer waits for the requests
in flight, so it falls before their `ack_i` (R_CYC_END and R_RSP). The slave model
records a request's fields only when it takes it, and answers whether or not `CYC_O` is
high.

The lock and tag monitor checks, in every configuration, that a disabled tag stays 0 while
`req_lock_i`, `req_tgc_i` and `AxPROT` change at random (the drivers give every request a
random `AxPROT`), that `lock_o` is only high inside a cycle, that `cyc_o` is only high with
nothing to do while `lock_o` is, that `tga_o` on every accepted request is that request's
`AxPROT`, and that `tgc_o` is the `req_tgc_i` of the clock before `cyc_o` rose and does not
change inside a cycle.

The burst driver can present a write's address and data together (the default) or drive the
AW and W channels as independent processes: each starts after its own delay, waits a random
number of clocks after every handshake, or lags each beat a fixed number of clocks behind the
other channel's handshake of the same write. A monitor records, for every write, whether AW
or W handshook first or both in the same clock.

| Configuration (`REQ_DEPTH` / `MAX_OUTSTANDING` / `MAX_RETRIES`) | Suite |
|------|-------|
| 1 / 1 / 0 (defaults) | 0: original tests plus byte strobes, combinational ack, 20 retries then ack, concurrent write and read, queued burst, AW and W apart |
| 8 / 4 / 0, 3 / 3 / 0, 4 / 1 / 0, 2 / 8 / 0 (limit clamped) | 1: pipelined traffic |
| 4 / 2 / 3, 2 / 1 / 1, 3 / 3 / 2 | 2: bounded retries |
| 4 / 2 / 0 and 1 / 1 / 0 with `USE_LOCK`, `USE_TGA`, `USE_TGC`; 3 / 3 / 3 with `USE_LOCK` only | 3: lock and tags |

Suite 0 (the original single-outstanding tests T1-T8, then T9-T14):

| # | Scenario | Expected |
|---|----------|----------|
| T1 | AXI write, zero-latency `ack_i` | BRESP=OKAY; slave latches addr/wdata/wstrb |
| T2 | AXI read, slave returns `DEAD_BEEF` | RRESP=OKAY; RDATA=DEAD_BEEF |
| T3 | Write with 3-cycle `stall_i` | Master holds STB; BRESP=OKAY |
| T4 | Read with 4-cycle response latency | RDATA latched after the delay; RRESP=OKAY |
| T5 | Write where slave returns `err_i` | BRESP=SLVERR; write not executed |
| T6 | Write where slave returns `rty_i` once, then `ack_i` | Two attempts, one execution; BRESP=OKAY |
| T7 | Back-to-back write then read | Both complete in order; correct data |
| T8 | Read at high address | `last_addr` reflects `0xFFFFFFFC` |
| T9 | Write with partial `wstrb` | `sel_o` carries the strobes; only those bytes change |
| T10 | Combinational ack in the accept clock | Write and read complete |
| T11 | 20 `rty_i` then `ack_i`, `MAX_RETRIES = 0` | OKAY after 21 attempts |
| T12 | Write and read issued together | Both OKAY; one request in flight |
| T13 | 8 writes and 8 reads queued | Responses, data, memory and order scored |
| T14 | 6 writes and 2 reads with AW and W apart: every W 2 clocks after its AW; every AW 2 clocks after its W; AW held off 25 clocks; random interleaving | Burst scored as T13; every write AW first, every write W first, first write W first |

Suite 1 (pipelined): P1 basic write and read; P2 / P3 write and read bursts of 16 at latency
4 (in-flight depth reaches the limit, burst faster than serial); P4 mixed reads and writes with
stall and latency; P5 `err_i` in the middle of a burst; P6 `rty_i` in the middle of a burst
(younger requests re-issued, each access executed exactly once); P7 B/R back-pressure for 60
clocks (the slave never sees more than `REQ_DEPTH` writes or reads before the release); P8 three
random rounds; P9 12 writes and 12 reads with AW and W apart under stall and latency (every W 3
clocks after its AW, every AW 3 clocks after its W, then W or AW falling behind by random gaps;
every write arrives in the intended order in the first two); P10 three random rounds with
independent AW / W timing. Every burst is scored for responses against the fault map, read data, execution
count, final memory and per-channel execution order.

Suite 2 (`MAX_RETRIES` boundaries): R1 `MAX_RETRIES` rty then ack is OKAY after `MAX_RETRIES + 1`
attempts; R2 one more rty gives `SLVERR`, the write is not executed and memory is unchanged; R3 a read
that always retries gives up; R4 the budget is fresh after a give-up; R5 two back-to-back requests each
get the full budget; R6 a give-up ahead of younger pipelined reads; R7 three random rounds with
retry counts around the limit; R8 two random rounds with independent AW / W timing.

Suite 3 (lock and tags): L1 `req_lock_i` while idle raises `lock_o` and `cyc_o` exactly one clock
later with no `stb_o`, holds them, and drops them one clock after release; L2 a locked
read-modify-write keeps `cyc_o` and `lock_o` up from before the read to after the write (one
cycle); L3 and L4 two `rty_i` or two `err_i` inside a lock drop `cyc_o` and `lock_o` for exactly one
clock each; L5 two locked pipelined bursts with random faults, stall and latency, where `cyc_o`
and `lock_o` drop only after a termination; G1 every `AxPROT` value on writes and reads reaches
`tga_o`; G2 random `AxPROT` in a burst with AW and W apart and faults (re-issued requests keep
their tag); C1 `tgc_o` carries `req_tgc_i`; C2 a tag changed inside a locked cycle waits for the
next cycle; C3 `req_tgc_i` changing every clock during a burst. In the configuration without
`USE_TGA` / `USE_TGC`, G1 and G2 expect `tga_o` = 0 and C1-C3 are skipped.

Ten lock and tag mutants are caught: `cyc_o` not held by the lock, `lock_o` not dropped with
`cyc_o` after a termination, `lock_o` combinational from `req_lock_i`, `req_lock_i` or `req_tgc_i`
acting with the parameter off, `tga_o` not gated by `USE_TGA`, reads tagged with `AWPROT`, `tga_o`
taken from the oldest unanswered request instead of the one on the bus, `tgc_o` following
`req_tgc_i` inside a cycle, and `tgc_o` sampled one clock late.

Eighteen RTL mutants (pipelining limit, retry budget off by one / never reset / ignored / applied to
the unlimited mode, abandoned requests not re-issued, `err_i` not terminating the cycle, response
credits removed, lost read data, ignored combinational ack, ignored strobes, give-up answered OKAY,
swapped B/R, no idle clock, head not advancing, unclamped limit, read priority) are all caught.
Four write-pairing mutants were run against the bench before and after the AW / W ordering
tests: pushing a write as soon as W appears on the bus (pairing the held address with stale data)
and as soon as AW appears (stale address) pass the earlier bench and fail the current one (P9
first, then the simulation deadlocks; 121 checks in T14, P9, P10 and R8); taking the address or the
data from the live bus instead of the holding register fail both.

---

## Known Issues / TODO

- A locked sequence is not atomic if one of its requests is answered with `err_i` or
  `rty_i`: the cycle ends for one clock and an arbiter may hand the bus over. The
  requester is not told when that happens (`BUG-069`).

---

## Author

Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)

---

## Revision History

| Version | Date       | Commit    | Author | Notes                                                                                                                                                       |
|---------|------------|-----------|--------|-------------------------------------------------------------------------------------------------------------------------------------------------------------|
| v1.0    | 2018-XX-XX | (pre-vc)  | KDG    | Initial 44-line port-list-only stub. README described Wishbone B3 with no testbench.                                                                        |
| v2.0    | 2026-05-14 | `25bc523` | KDG    | Full B4 pipelined master implementation with AXI4-Lite slave request interface; 4-state FSM; auto-retry on `rty_i`; `err_i` -> SLVERR. TB rewritten with WB slave model + 8 directed tests. README rewritten. |
| v3.0    | 2026-10-09 | `add455a3` | KDG    | Request FIFO and multi-outstanding pipelined mode (`REQ_DEPTH`, `MAX_OUTSTANDING`); bounded retry policy (`MAX_RETRIES`); `cyc_o` now drops for a clock after `err_i` / `rty_i`. Bench rewritten around a pipelined slave model (546 checks over eight configurations). FEAT-021, FEAT-022. |
| v3.1    | 2026-10-24 | (pending) | KDG    | Bench: AW and W can arrive apart (independent channel processes with start delays, random gaps or a fixed per-write lag) and an arrival-order monitor; new T14, P9, P10 and R8 (831 checks). Two write-pairing mutants that the earlier bench missed are caught. VER-013. |
| v3.2    | 2026-10-26 | (pending) | KDG    | Bench moved from Icarus to Verilator 5.052 (`make verilator_all`): DUT outputs read through a clocking block, and the burst drivers write each AXI signal at most once per time step (verilator#8346). 831 PASS, 0 FAIL, the same as under Icarus. |
| v3.3    | 2026-10-30 | (pending) | KDG    | Optional Wishbone tags, all off by default: `USE_LOCK` (`req_lock_i`, registered, holds `cyc_o` and drives `lock_o`), `USE_TGA` (`tga_o` = the request's `AxPROT`, carried through the request FIFO) and `USE_TGC` (`tgc_o` = `req_tgc_i` sampled before `cyc_o` rises, held for the cycle). New ports `req_lock_i`, `req_tgc_i`. Bench: suite 3 and three configurations, a lock and tag monitor in every configuration, random `AxPROT` on every request (1177 checks). FEAT-032. |
| v3.4    | 2026-10-31 | (pending) | KDG    | Bench: a `WishBone_if` instance checks the Wishbone port against the shared B4 protocol assertions in every configuration (1199 checks). Two RTL mutants that only it catches: `sel_o` changed while stalled, `cyc_o` falling before the last `ack_i`. VER-015. |
