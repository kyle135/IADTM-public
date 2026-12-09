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
performance counters are implemented and covered by a self-checking testbench, which
checks the Avalon-MM master rules every clock against a bursting memory slave with
`waitrequest` back-pressure, read latency and gaps between read beats.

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
| `maxBurstCount` | 128 | Maximum burst length, a power of two (matches DDR controller limit); `avalon_mm_burstcount` is `$clog2(maxBurstCount) + 1` bits wide, so it carries 1 to `maxBurstCount` |
| `epochLimit` | 10000 | Statistics epoch in `clock_10ns` cycles (10000 = 100 us at 100 MHz) |
| `memoryTestBytes` | 1048576 | `TRANSACTION_MEMORY_TEST` window from address 0, in bytes: a multiple of `dataWidth/8`, at least one word |

| Port group | Description |
|-----------|-------------|
| `clock_10ns` | Statistics clock (100 MHz reference for the epoch) |
| `cfg_enable`, `cfg_transaction[2:0]`, `cfg_burst_count[7:0]` | Runtime configuration |
| `avalon_clk`, `avalon_rst` | Avalon clock and active-high asynchronous reset |
| `avalon_mm_*` | Avalon-MM master: address, data, control, burst, and response signals |
| `avalon_sts_reads_count`, `avalon_sts_reads_average`, `avalon_sts_writes_count`, `avalon_sts_writes_average` | Performance statistics (`avalon_clk` domain) |
| `avalon_sts_test_beats`, `avalon_sts_test_errors`, `avalon_sts_test_passes` | Memory-test results: read beats compared, beats that differed, whole-window passes completed; cleared when a memory test starts from idle |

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
| `3'd4` | `TRANSACTION_MEMORY_TEST` | Writes the `memoryTestBytes` window from address 0 in bursts (the last one cut at the window's end), reads it all back comparing every beat, then repeats with the data inverted. Word `w` holds 32-bit lanes `w ^ (lane x 0x01010101)`, inverted on odd passes, so stuck bits of either polarity and aliased address bits show up in `avalon_sts_test_errors` |
| `3'd5` - `3'd7` | reserved | Treated like `3'd0`: no traffic. Do not rely on them; they may gain a meaning later |

- A burst that is already running always completes. A different `cfg_transaction` value
  then ends the current mode, and the generator picks the new value up from idle.
- `cfg_enable = 0` returns the generator to idle after the current burst; all Avalon
  outputs are then zero (`read = write = 0`, `address = burstcount = byteenable = writedata = 0`).
- Changing `cfg_burst_count` takes effect at the next burst.

---

## Burst Behavior

`cfg_burst_count` is the number of beats in a burst. It is sampled when a burst starts
and driven on `avalon_mm_burstcount` for the whole burst. 0 is taken as 1 and values above
`maxBurstCount` as `maxBurstCount`, so `burstcount` is always 1 to `maxBurstCount`
(1 to 128 by default).

| Item | Write burst | Read burst |
|------|-------------|------------|
| Command | `avalon_mm_write` high until `cfg_burst_count` beats are accepted (a beat is accepted when `waitrequest` is low) | `avalon_mm_read` high until the one command is accepted, then low while the `cfg_burst_count` beats return on `readdatavalid` |
| Next burst | After one idle clock | After the last beat has returned and one idle clock; one read burst is outstanding at a time |
| `avalon_mm_address` | `base_address`, held for every beat | `base_address` |
| `avalon_mm_burstcount` | Burst length, held for every beat | Burst length |
| `avalon_mm_writedata` | Beat index (`$clog2(maxBurstCount) + 1` bits) repeated across the word | 0 |
| `avalon_mm_byteenable` | All ones | All ones |

While `waitrequest` is high every output holds its value. Address and burstcount are
held for every beat of a write burst, so the generator suits slaves that sample them on the
first beat only and slaves that expect them constant (`constantBurstBehavior`). The address
is the byte address of the burst's first word; the slave steps through the words that
follow, so a write burst and the read burst after it cover the same words. `readdata` is
not used.

Without back-pressure a write burst takes `cfg_burst_count + 1` clocks and a read burst
`cfg_burst_count + L + 1` clocks, where `L` is the slave's read latency (clocks from the
accepted command to the first beat).

`base_address` is 0 (to be made programmable later).

---

## Performance Counters

Each of reads and writes has a `performance_counter`. An **event** is one data word: a
read beat returned (`avalon_mm_readdatavalid`) or a write beat accepted
(`avalon_mm_write && !avalon_mm_waitrequest`).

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

`hvl/avalon_memory_mapped_traffic_generator_tb.sv`: self-checking, 296 generator
checks and 140 counter checks plus cycle-by-cycle scoreboards and a protocol monitor; run
with `make verilator_all` (passes under Verilator 5.048).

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

**Traffic generator** (`epochLimit = 500`, 250 MHz Avalon clock). The slave is a memory
that takes burst writes, queues burst read commands and returns their beats in order after
a set read latency, with random `waitrequest` and random gaps between read beats. A
protocol monitor checks every clock: read and write never together; a command held off by
`waitrequest` does not change; `burstcount` 1 to 128 and a word-aligned address whenever
read or write is high; within a write burst, address and `burstcount` constant, data =
beat index, and no read; one read command per burst, and no command until all its beats
have returned; `debugaccess` low.

| Test | Description |
|------|-------------|
| T1 | Reset: outputs idle and known, statistics 0 |
| T2 | Each `cfg_transaction` value 0-7: 0 idle, 1 reads only, 2 writes only, 3 and 4 alternate write/read, 5-7 no traffic |
| T2b | `cfg_transaction` changed while enabled: the running burst completes, then the new mode (read, write, idle) takes over |
| T3 | Write bursts for `cfg_burst_count` 1, 2, 3, 4, 8, 16, 127, 128, and 0, 129, 255 (taken as 1, 128, 128): `burstcount`, address and `byteenable` of every beat, beats per burst, one burst every `cfg_burst_count + 1` clocks |
| T4 | Write bursts with 50%, 60% and 80% `waitrequest` |
| T5 | Read bursts for `cfg_burst_count` 1, 2, 4, 8, 16, 127, 128, and 0, 200 (taken as 1, 128), read latency 1 to 7: one command per burst, `burstcount` beats returned, one burst every `cfg_burst_count + L + 1` clocks |
| T6 | Read bursts with 20% to 80% `waitrequest` and up to 50% gaps between beats |
| T9 | Write/read traffic of 4 and 16 beats, with and without back-pressure: every read beat returns the data that the write burst before it stored |
| T11 | Memory test over a 256-word window (the slave memory) with bursts of 1, 3, 16 and 128 beats and back-pressure: every word holds its pattern before the first read, the second pass writes the inverted patterns, 256 beats are compared per pass with no errors; a stuck data bit gives exactly 256 errors over two passes, an aliased address bit gives errors, one corrupted beat gives exactly one; a new run clears the counters |
| T10 | `cfg_burst_count` changed every clock during write/read traffic: each burst keeps the length it started with |
| Statistics | Counts equal accepted write beats and returned read beats every clock; averages equal events per epoch every clock; a write-only or read-only epoch gives a 0 average on the other counter; idle freezes the counts and clears the averages |
| T7 | Disable returns the generator to idle; disabled and re-enabled during a read burst, the burst completes first |
| T8 | Reset mid-traffic clears the statistics and traffic resumes, also during a read burst |

The bench was run against 13 single-line RTL mutants of `performance_counter` and 25 of the
generator (burst length limits and latch, last-beat detection, read and write handshakes,
address, data, `byteenable`, `debugaccess`, mode sequencing, event qualifiers); every
behavior-changing mutant is caught. The one survivor changes `byteenable` while `read` is
low, which no slave samples.

---

## Known Issues / TODO

- Outside the memory test, `base_address` is fixed at 0, so every burst covers the same words.
- One read burst is outstanding at a time; issuing the next command before the data
  returns (pipelined reads) would hide the read latency.

---

## Revision History

| Date | Commit | Author | Description |
|------|--------|--------|-------------|
| 2026-10-24 | `ab28d965` | Kyle D. Gilsdorf | Fix the burst control (BUG-010). `avalon_mm_burstcount` is `$clog2(maxBurstCount) + 1` bits wide (8 by default), so a 128-beat burst fits. `cfg_burst_count` is limited to 1..`maxBurstCount` (0 is taken as 1) and latched when a burst starts. A write burst used to run 128 beats for `cfg_burst_count = 1` and drove `burstcount = 0` for 0; now it ends after `burstcount` accepted beats. A read burst issues one command, holds it while `waitrequest` is high, and waits for `burstcount` `readdatavalid` beats; it used to keep `read` high (a new command every clock), end at the first beat, and change its address under `waitrequest`. Reads and writes both present the burst's first-word byte address on every beat; writes used to step it by one byte per beat. The read counter now counts returned beats rather than accepted commands, so both counters count data words. The `cfg_transaction` cast is gone, so the unit builds under Icarus Verilog 11.0 and the plain Yosys frontend. The bench's slave now models burst reads, `waitrequest`, read latency and beat gaps, and a protocol monitor checks every clock; added read back-pressure, a read-data check, burst-length limits and mid-burst `cfg_burst_count` changes (VER-006). 296 + 140 checks pass; the previous RTL fails 123 of them. `xilinx_synth` and `altera_synth` complete with no latches. |
| 2026-10-13 | `1e8c47b2` | Kyle D. Gilsdorf | Assign `avalon_mm_byteenable` and `avalon_mm_debugaccess` in every state of the control `always_comb`. `STATE_READ_BURST`, `STATE_WRITE_REQUEST` and `STATE_WRITE_BURST` left one or both unassigned, which infers latches that Quartus rejects. Each gets the value its latch held (the state is only reached from a state that drives it), so behaviour is unchanged. The unit completes `xilinx_synth` and `altera_synth`. |
| 2026-10-09 | `64784105` | Kyle D. Gilsdorf | Implement `performance_counter` (FEAT-007): running event count and last-epoch rate with a toggle-synchronized epoch boundary, and add the `epochLimit` parameter. Define and document the `cfg_transaction` encoding (FEAT-008): values 0-4 supported, 5-7 reserved. Replace the testbench, which did not compile, with a self-checking bench (counter environments, every encoding, write burst shape and back-pressure, statistics scoreboards). Record the burst-control findings as `BUG-010`. |
