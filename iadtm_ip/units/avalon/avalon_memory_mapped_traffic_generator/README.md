# Avalon Memory-Mapped Traffic Generator

**Unit path:** `iadtm_ip/units/avalon/avalon_memory_mapped_traffic_generator`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

A configurable traffic generator for the Avalon Memory-Mapped (Avalon-MM) protocol,
intended for stress-testing Avalon-MM slaves and memory controllers (particularly DDR
controllers with a burst limit of 128). It issues read bursts, write bursts, or both in
turn, and reports how many reads and writes the slave accepted.

**Maturity:** **Behavioral, characterized.** The transaction generator and the
performance counters are implemented and covered by a self-checking testbench. The burst
control has known departures from the Avalon-MM protocol (see
[Known Issues](#known-issues--todo)); use `cfg_burst_count` from 2 to 127.

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/avalon_memory_mapped_traffic_generator.sv` | `avalon_memory_mapped_traffic_generator` | Behavioral transaction generator |
| `hdl/performance_counter.sv` | `performance_counter` | **Complete** event counter with a per-epoch rate |
| `inc/rtl_common.vh` | (include) | Transaction-type encoding |

---

## Module: `avalon_memory_mapped_traffic_generator`

| Parameter | Default | Description |
|-----------|---------|-------------|
| `dataWidth` | 512 | Data bus width in bits |
| `addressWidth` | 32 | Address bus width in bits |
| `maxBurstCount` | 128 | Maximum burst length (matches DDR controller limit); `avalon_mm_burstcount` is `$clog2(maxBurstCount)` bits wide |
| `epochLimit` | 10000 | Statistics epoch in `clock_10ns` cycles (10000 = 100 us at 100 MHz) |

| Port group | Description |
|-----------|-------------|
| `clock_10ns` | Statistics clock (100 MHz reference for the epoch) |
| `cfg_enable`, `cfg_transaction[2:0]`, `cfg_burst_count[7:0]` | Runtime configuration |
| `avalon_clk`, `avalon_rst` | Avalon clock and active-high asynchronous reset |
| `avalon_mm_*` | Avalon-MM master: address, data, control, burst, and response signals |
| `avalon_sts_reads_count`, `avalon_sts_reads_average`, `avalon_sts_writes_count`, `avalon_sts_writes_average` | Performance statistics (`avalon_clk` domain) |

---

## `cfg_transaction` Encoding

`cfg_transaction` is sampled while the generator is idle and again after every burst,
with `cfg_enable = 1`. The encoding is defined in `inc/rtl_common.vh`.

| Value | Name | Behavior |
|-------|------|----------|
| `3'd0` | `TRANSACTION_DO_NOTHING` | No traffic |
| `3'd1` | `TRANSACTION_READ_CONTINUOUSLY` | Read bursts back to back |
| `3'd2` | `TRANSACTION_WRITE_CONTINUOUSLY` | Write bursts back to back |
| `3'd3` | `TRANSACTION_WRITE_READ_CONTINUOUSLY` | Alternate a write burst and a read burst, starting with a write |
| `3'd4` | `TRANSACTION_MEMORY_TEST` | Same traffic as `3'd3` (write, read, write, read ...). There is no read-back compare yet, so this mode does not check memory contents |
| `3'd5` - `3'd7` | reserved | Treated like `3'd0`: no traffic. Do not rely on them; they may gain a meaning later |

- A burst that is already running always completes. A different `cfg_transaction` value
  then ends the current mode, and the generator picks the new value up from idle.
- `cfg_enable = 0` returns the generator to idle after the current burst; all Avalon
  outputs are then zero (`read = write = 0`, `address = burstcount = byteenable = writedata = 0`).
- Changing `cfg_burst_count` takes effect at the next burst.

---

## Burst Behavior

`cfg_burst_count` is the number of beats in a burst and is driven on
`avalon_mm_burstcount`. **Use 2 to 127.**

| Item | Write burst | Read burst |
|------|-------------|------------|
| Command | `avalon_mm_write` high, beats accepted when `waitrequest` is low | `avalon_mm_read` high until the first `readdatavalid` |
| Beats / commands | `cfg_burst_count` beats | 2 commands per burst with a one-clock-latency slave, whatever `cfg_burst_count` is |
| `avalon_mm_address` | `base_address + beat index` (byte step of 1 per beat) | 0 (`base_address + count * bytes per word`; the count restarts every burst) |
| `avalon_mm_writedata` | Low 7 bits = beat index, repeated across the word | 0 |
| `avalon_mm_byteenable` | All ones | All ones |
| `avalon_mm_burstcount` | `cfg_burst_count` | `cfg_burst_count` |

One idle clock separates consecutive bursts. The write signals are held while
`waitrequest` is high.

`base_address` is 0 (to be made programmable later).

---

## Performance Counters

Each of reads and writes has a `performance_counter`. An **event** is a clock in which
the command or beat was accepted: `avalon_mm_read && !avalon_mm_waitrequest` for reads,
`avalon_mm_write && !avalon_mm_waitrequest` for writes.

| Output | Meaning |
|--------|---------|
| `avalon_sts_*_count` | Events since `avalon_rst` was released. Free-running 32-bit counter that wraps modulo 2**32; poll it and take differences |
| `avalon_sts_*_average` | Events during the last completed epoch, i.e. the rate in events per epoch. 0 until the first epoch completes, and 0 after an epoch with no traffic |

The epoch is `epochLimit` cycles of `clock_10ns` (default 10000 cycles of the 100 MHz
reference, 100 us). Events are counted on `avalon_clk`; the epoch boundary crosses from the
`clock_10ns` domain as a toggle through a two-flop synchronizer, so each boundary lands
within about two `avalon_clk` cycles of the ideal time, and every event is counted in
exactly one epoch. The epoch must be longer than two `avalon_clk` periods.
`avalon_rst` clears the counters and restarts the epoch timer.

Bandwidth follows from the counters: bytes per second = `average * (dataWidth / 8) / epoch time`
(for example, 100 us epoch, 512-bit data, 2000 events per epoch = 1.28 GB/s).

### Module: `performance_counter`

| Parameter | Default | Description |
|-----------|---------|-------------|
| `EPOCH_LIMIT` | 10000 | `timer_clk` cycles per epoch (at least 2) |

| Port | Direction | Description |
|------|-----------|-------------|
| `signal_clk`, `signal_rst` | input | Measurement clock and active-high reset (asynchronous assert; the release is synchronized to `timer_clk`) |
| `signal_event` | input | Event strobe, one count per clock it is high |
| `signal_count[31:0]` | output | Events since reset |
| `signal_average[31:0]` | output | Events in the last completed epoch |
| `timer_clk` | input | Epoch clock |

The earlier `performance_counter` in the retired `system_controller_unit` held the
count of the epoch in progress in `signal_count` and a smoothed average in
`signal_average`; this module keeps a running total instead, so that software can read it
at any time, and reports the last epoch's rate in `signal_average`.

---

## Verification

`hvl/avalon_memory_mapped_traffic_generator_tb.sv`: self-checking, 149 generator
checks and 140 counter checks plus cycle-by-cycle scoreboards; run with
`make iverilog_all`.

**`performance_counter`** (`pc_env`, five clock/epoch configurations in parallel:
100 MHz signal and timer with the default 10000-cycle epoch, 500 MHz signal clock,
40 MHz signal clock slower than the timer, `EPOCH_LIMIT = 7`, and the minimum
`EPOCH_LIMIT = 2`):

| Test | Description |
|------|-------------|
| P1 | Count and average are 0 in reset and until the first epoch completes |
| P2 | `signal_count` equals the events seen, every clock; wraps modulo 2**32 |
| P3 | `signal_average` equals the events between epoch boundaries, every clock |
| P4 | First boundary after reset and every following one at `EPOCH_LIMIT` timer clocks within one signal clock |
| P5 | One event per clock and one per four clocks give the expected average; a quiet epoch gives 0 |
| P6 | Reset mid-run clears both outputs at once and restarts the epoch timer |

**Traffic generator** (`epochLimit = 500`, 250 MHz Avalon clock):

| Test | Description |
|------|-------------|
| T1 | Reset: outputs idle and known, statistics 0 |
| T2 | Each `cfg_transaction` value 0-7: 0 idle, 1 reads only, 2 writes only, 3 and 4 alternate write/read, 5-7 no traffic |
| T2b | `cfg_transaction` changed while enabled: the running burst completes, then the new mode (read, write, idle) takes over |
| T3 | Write burst shape for `cfg_burst_count` 2, 4, 8, 16: `burstcount`, `byteenable`, address and data of every beat |
| T4 | Write burst shape with 50% and 80% `waitrequest`, signals held while `waitrequest` is high |
| T5 | Read command shape: address, `burstcount`, `byteenable`, never together with a write |
| T6 | Counts equal accepted commands every clock; averages equal events per epoch every clock; write-only epoch gives a 0 read average; idle freezes the counts and clears the averages |
| T7 | Disable returns the generator to idle |
| T8 | Reset mid-traffic clears the statistics and traffic resumes |

Behavior outside the supported range is printed as `[INFO]` and not checked (see below).
The bench was run against 13 single-line RTL mutants of `performance_counter` and 17 of the
generator (encodings, burst fields, event qualifiers, counter wiring and clocks); every
behavior-changing mutant is caught. The previous bench did not compile under Icarus.

---

## Known Issues / TODO

Tracked as `BUG-010` and `VER-006` in the issue index. Observed with the bench's slave
(one `readdatavalid` clock after each accepted read command):

- `cfg_burst_count = 1` makes a write burst of 128 beats (the 7-bit beat counter must wrap
  before it equals `cfg_burst_count - 1`); `0` makes a single beat with `burstcount = 0`.
  Values above 127 do not fit `avalon_mm_burstcount`.
- `avalon_mm_read` stays high while read data returns (a new command every clock) and the
  read burst ends at the first `readdatavalid`: 199 commands per 300 clocks for both
  `cfg_burst_count = 4` and `8`. A slave with a longer read latency sees more commands.
- With 50% `waitrequest` on a read, the read address changed while `waitrequest` was high
  39 times in 400 clocks.
- Write beats step the address by one byte, reads use the word size.
- `TRANSACTION_MEMORY_TEST` has no read-back compare.
- `base_address` is fixed at 0.

---

## Revision History

| Date | Commit | Author | Description |
|------|--------|--------|-------------|
| 2026-10-13 | `37f72ad5` | Kyle D. Gilsdorf | Assign `avalon_mm_byteenable` and `avalon_mm_debugaccess` in every state of the control `always_comb`. `STATE_READ_BURST`, `STATE_WRITE_REQUEST` and `STATE_WRITE_BURST` left one or both unassigned, which infers latches that Quartus rejects. Each gets the value its latch held (the state is only reached from a state that drives it), so behaviour is unchanged. The unit completes `xilinx_synth` and `altera_synth`. |
| 2026-10-09 | `64784105` | Kyle D. Gilsdorf | Implement `performance_counter` (FEAT-007): running event count and last-epoch rate with a toggle-synchronized epoch boundary, and add the `epochLimit` parameter. Define and document the `cfg_transaction` encoding (FEAT-008): values 0-4 supported, 5-7 reserved. Replace the testbench, which did not compile, with a self-checking bench (counter environments, every encoding, write burst shape and back-pressure, statistics scoreboards). Record the burst-control findings as `BUG-010`. |
