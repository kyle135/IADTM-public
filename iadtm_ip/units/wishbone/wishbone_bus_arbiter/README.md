# wishbone_bus_arbiter

**Unit path:** `iadtm_ip/units/wishbone/wishbone_bus_arbiter`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

N-master Wishbone B4 shared-bus arbiter: N masters share one slave port. A master asks
for the bus by raising `CYC_O` and keeps it for as long as `CYC_O` stays high, so a
BLOCK or RMW cycle, or a pipelined run of requests, is never split between masters.
When the owner drops `CYC_O`, the next master is granted round-robin or by fixed
priority. It works with pipelined masters (they hold `STB_O` while `STALL_I` is high)
and with standard masters (they wait for an `ACK_I` that only the owner receives).

The [`wishbone_arbiter`](../wishbone_arbiter/README.md) unit, despite its name, is an
address decoder; this unit is the multi-master arbiter.

**Maturity:** **Simulation Verified** (self-checking regression under Verilator 5.052)

---

## HDL Files

| File | Module | Notes |
|------|--------|-------|
| `hdl/wishbone_bus_arbiter.sv` | `wishbone_bus_arbiter` | Registered grant, AND-OR request mux, response routing |

---

## Module: `wishbone_bus_arbiter`

### Parameters

| Parameter | Default | Description |
|-----------|---------|-------------|
| `N` | 4 | Number of masters, at least 1 |
| `A` | 32 | Address width |
| `D` | 32 | Data width |
| `B` | `D/8` | Byte-select width |
| `TGA_W` | 3 | Address tag width |
| `TGC_W` | 3 | Cycle tag width |
| `ROUND_ROBIN` | 1 | 1: round-robin from the master after the last one granted. 0: fixed priority, master 0 first |

### Ports

Master *i*'s signals sit at `[i*W +: W]` of each packed master bus.

| Port | Direction | Description |
|------|-----------|-------------|
| `clk_i`, `rst_i` | input | Clock; synchronous reset, active-high |
| `m_cyc_i[N-1:0]` | input | Cycle: asks for the bus and holds it |
| `m_stb_i`, `m_we_i`, `m_lock_i` `[N-1:0]` | input | Strobe, write enable, lock |
| `m_addr_i[N*A-1:0]`, `m_dat_i[N*D-1:0]`, `m_sel_i[N*B-1:0]` | input | Address, write data, byte select |
| `m_tga_i[N*TGA_W-1:0]`, `m_tgc_i[N*TGC_W-1:0]` | input | Address and cycle tags |
| `m_dat_o[D-1:0]` | output | Read data, shared by all masters |
| `m_ack_o`, `m_err_o`, `m_rty_o` `[N-1:0]` | output | Slave response, to the owner only |
| `m_stall_o[N-1:0]` | output | Slave `STALL` for the owner; 1 for every other master |
| `gnt_o[N-1:0]` | output | One-hot grant; 0 while the bus is idle |
| `s_cyc_o`, `s_stb_o`, `s_we_o`, `s_lock_o` | output | Owner's request to the slave |
| `s_addr_o`, `s_dat_o`, `s_sel_o`, `s_tga_o`, `s_tgc_o` | output | Owner's request to the slave |
| `s_dat_i`, `s_ack_i`, `s_err_i`, `s_rty_i`, `s_stall_i` | input | Slave response |

### Behavior

- **Ownership.** The owner keeps the grant while its `CYC_O` is high, including clocks
  with `STB_O` low (master wait states, or a lock held between requests).
- **Arbitration.** At the clock edge where the owner's `CYC_O` is low, or the bus is
  idle, the arbiter grants a master whose `CYC_O` is high: with `ROUND_ROBIN = 1` the
  first one after the last master granted (from master 0 after reset), so under
  contention no master waits for more than N - 1 others; with `ROUND_ROBIN = 0` the
  lowest-numbered one.
- **Timing.** The grant is registered. A request on an idle bus is granted one clock
  after `CYC_O` rises, and the slave sees `CYC_I` low for at least one clock between two
  owners, so it always sees a cycle end. The request signals reach the slave through an
  AND-OR mux of the registered grant, so no master's inputs reach another master's
  outputs; `ACK`, `ERR`, `RTY`, `STALL` and read data pass straight through.
- **Masters without the bus** see `STALL` high and no `ACK`, `ERR` or `RTY`.
- **LOCK.** `s_lock_o` is the owner's `LOCK_O` while its cycle is open. The grant already
  lasts as long as `CYC_O`, which covers what B4 asks of `LOCK`, so the arbiter does not
  use `LOCK` itself; it is forwarded for slaves and further interconnect.
- **Starvation.** A master that holds `CYC_O` indefinitely holds the bus indefinitely
  (B4 RECOMMENDATION 3.05). There is no timeout.
- **Not included:** address decoding to several slaves (put a decoder after the slave
  port), the data tag `TGD`, and a cycle-length watchdog.

### Example

```systemverilog
// Two wishbone_generic_master instances sharing one slave
wishbone_bus_arbiter #( .N(2), .A(32), .D(32), .ROUND_ROBIN(1) ) u_wb_arb (
    .clk_i     ( clk ),                       .rst_i     ( rst ),
    .m_cyc_i   ( {m1_cyc,   m0_cyc}   ),      .m_stb_i   ( {m1_stb,   m0_stb}   ),
    .m_we_i    ( {m1_we,    m0_we}    ),      .m_lock_i  ( {m1_lock,  m0_lock}  ),
    .m_addr_i  ( {m1_addr,  m0_addr}  ),      .m_dat_i   ( {m1_wdat,  m0_wdat}  ),
    .m_sel_i   ( {m1_sel,   m0_sel}   ),      .m_tga_i   ( {m1_tga,   m0_tga}   ),
    .m_tgc_i   ( {m1_tgc,   m0_tgc}   ),      .m_dat_o   ( m_rdat ),
    .m_ack_o   ( {m1_ack,   m0_ack}   ),      .m_err_o   ( {m1_err,   m0_err}   ),
    .m_rty_o   ( {m1_rty,   m0_rty}   ),      .m_stall_o ( {m1_stall, m0_stall} ),
    .gnt_o     ( gnt ),
    .s_cyc_o   ( s_cyc ),  .s_stb_o  ( s_stb  ), .s_we_o  ( s_we  ), .s_lock_o ( s_lock ),
    .s_addr_o  ( s_addr ), .s_dat_o  ( s_wdat ), .s_sel_o ( s_sel ),
    .s_tga_o   ( s_tga ),  .s_tgc_o  ( s_tgc  ),
    .s_dat_i   ( s_rdat ), .s_ack_i  ( s_ack  ), .s_err_i ( s_err ), .s_rty_i  ( s_rty  ),
    .s_stall_i ( s_stall )
);
```

---

## Verification

`hvl/wishbone_bus_arbiter_tb.sv`, run with `make verilator_all` (Verilator 5.052):
165 PASS, 0 FAIL over six environments.

- **Slave model** (`wba_slave`): pipelined, in-order responses, random `STALL`, 0-3 clock
  latency with a combinational `ACK` in the accept clock, an `ERR` window and an `RTY`
  window, and a word memory. `ERR`, `RTY` or `CYC_I` low drop the requests behind them.
- **Random masters** (`wba_master`): each run is a number of bus cycles with idle gaps,
  1-5 pipelined requests per cycle in the master's own address window, random wait
  states inside the cycle, `LOCK_O` held for a whole cycle at random, and a fault request
  (err or rty window) only as the last request of a cycle. Every response is checked
  against the request it answers and read data against the master's own memory model;
  a response with nothing outstanding or with `CYC_O` low is an error.
- **Checker** (`wba_checker`), every clock: the grant equals a reference model written
  as a scan from the master after the last grant (not the RTL's bit masks); the slave
  request is exactly the owner's (all zero while idle); `ACK`, `ERR`, `RTY` go to the
  owner only and `STALL` is high for every other master; `CYC_I` is low for a clock
  before each change of owner. It also records the longest wait, in arbitrations lost,
  of every master.
- **Read-modify-write** (`wba_rmw_env`): three `wishbone_generic_master` instances
  (`USE_LOCK`, `USE_TGA`, `USE_TGC`) each increment one shared counter 10 times through
  the arbiter (AXI read, a few clocks, AXI write of the value + 1). Under `req_lock_i`
  the counter ends at 30; without the lock it ends lower (10 in this run), so the held
  cycle is what makes the sequence atomic. `TGA` (from AxPROT) and `TGC` of every
  accepted request name the master that owns the bus, and `LOCK` is on every request
  exactly when locked.
- **Protocol checkers** (`wba_b4_mon`): in every environment the shared
  [`WishBone_if`](../README.md#shared-interface-wishbone_if) B4 protocol assertions
  watch the slave port and every master port. Each port must see requests and no
  violation; a master waiting for the grant sees `STALL` and must hold its request.

| Environment | Configuration | Scenarios |
|-------------|---------------|-----------|
| E0 | N = 4, round-robin | S1 each master alone (one grant per cycle, no contention); S2 all masters asking again one clock after release (no master waits more than N - 1 grants); S3 four random rounds (gaps, wait states, `LOCK`, err / rty, stall, latency 0-3); S4 a locked master with long wait states against saturating masters |
| E1 | N = 4, fixed priority | As E0; in S2 master 0 never waits and master 3 does |
| E2 | N = 3, round-robin | As E0 |
| E3 | N = 1 | As E0 (no contention) |
| E4 | Read-modify-write, locked | Counter ends at 30 of 30 |
| E5 | Read-modify-write, unlocked | Counter ends below 30 |

Eleven RTL mutants were run against the bench and all are caught: grant not held for the
owner's cycle (deadlock, timeout), round-robin pointer including the last owner, round-robin
ignored, pointer cleared while idle, lowest requester always winning, no `STALL` to the masters
without the bus (timeout), `ACK` and `ERR` sent to every master, `TGA` and write data muxed from
the wrong master, and a hand-over in the release clock with no idle clock between owners.

---

## Known Issues / TODO

None open. See the [issue index](../../../../ISSUES.md) for Wishbone-wide work.

---

## Revision History

| Version | Date | Commit | Author | Notes |
|---------|------|--------|--------|-------|
| v1.0 | 2026-10-30 | (pending) | KDG | New unit: N-master Wishbone B4 shared-bus arbiter, round-robin or fixed priority, grant held for the owner's `CYC_O`. Bench with random masters, a grant reference model and a locked read-modify-write test through `wishbone_generic_master` (153 checks). FEAT-031. |
| v1.1 | 2026-10-31 | (pending) | KDG | Bench: `wba_b4_mon` puts the shared `WishBone_if` B4 protocol checker on the slave port and on every master port of all six environments (165 checks). VER-015. |
