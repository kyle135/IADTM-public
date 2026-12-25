# AHB Direct-Mapped Cache

**Unit path:** `iadtm_ip/units/ahb/ahb_direct_mapped_cache`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

This unit packages a small AHB-Lite wrapper around the protocol-agnostic direct-mapped write-back cache controller. The wrapper translates between the upstream AHB-Lite transaction interface and the controller's simpler request/acknowledge handshake, while also acting as a lightweight memory bridge for downstream word accesses.

The design is intentionally focused on correctness of the basic control flow rather than a full-featured cache subsystem. It is a useful stepping stone for validating cache behavior in a system-style environment before additional protocol hardening is added.

## What is implemented

- AHB-Lite slave-side request capture for incoming byte, halfword and word transfers; a store changes only the bytes that `HSIZE` and `HADDR[1:0]` select.
- A transfer whose address phase ends in the cycle the one before it completes is accepted, as another master's does behind `ahb_arbiter`.
- A line fill or write-back makes exactly four downstream transfers.
- AHB-Lite master-side memory bridge that issues downstream word-at-a-time transfers.
- Integration with the direct-mapped write-back cache controller.
- Parameters `NUM_LINES` (lines of four words, a power of two, default 4) and `WRITE_THROUGH` (default 0), passed to the controller, and an `i_invalidate` input: a one-clock pulse makes every line invalid. With `WRITE_THROUGH` = 1 every write also goes to memory as one word, after a fill on a miss, and nothing is ever written back.
- A directed smoke testbench that exercises hit, miss, same-line, distinct-line, and dirty-line behavior.
- A simple regression for follow-on transaction acceptance after an earlier transfer completes.
- A protocol-focused busy-cycle regression that exercises follow-on traffic during a sustained transfer window.
- A back-to-back transaction regression that verifies the wrapper accepts consecutive AHB writes without stalling indefinitely.
- A reset/restart regression that checks the wrapper recovers cleanly after a prior traffic burst and accepts a fresh transaction after reset release.
- Lightweight assertion-style protocol checks that monitor the visible AHB transfer behavior during the regression sequence.
- A delayed-downstream-memory regression that exercises the miss-fill path while the memory response is held off for a few cycles.
- A deeper dirty-line eviction regression that verifies writeback to downstream memory before a conflicting line is filled.
- A repeated miss/writeback regression that revisits the eviction/fill path across consecutive conflicting accesses.

## Files

- `hdl/ahb_direct_mapped_cache.sv` — top-level AHB wrapper and bridge logic.
- `hvl/ahb_direct_mapped_cache_tb.sv` — directed verification bench (write-back, `NUM_LINES` 4).
- `hvl/ahb_direct_mapped_cache_wt_tb.sv` — random bench for `WRITE_THROUGH`, `NUM_LINES` and `i_invalidate`.
- `inc/` — local support artifacts if present.
- `NO_HVL.md` — notes about the HVL/testbench status when applicable.

## Architectural intent

The wrapper has two main responsibilities:

1. Slave-side bridging
   - Latches an incoming AHB transaction request.
   - Presents the request to the cache controller as a simple CPU-style request.
   - Returns the resulting read data over the AHB slave interface.

2. Master-side bridging
   - Accepts memory requests from the cache controller.
   - Issues downstream AHB-Lite memory transactions one word at a time.
   - Returns the memory response back to the cache controller.

The cache controller remains the core policy engine for:

- line lookup and tag comparison,
- write-through vs. write-back handling,
- dirty-line writeback,
- miss fill and response generation.

## Current verification coverage

The smoke testbench in `hvl/ahb_direct_mapped_cache_tb.sv` currently covers:

- basic write-then-read hit behavior,
- same-line access behavior,
- distinct-entry access behavior,
- miss fill behavior,
- dirty-line replacement behavior,
- a follow-on transaction acceptance regression,
- byte and halfword stores on a hit and on a miss,
- a read pipelined behind another read,
- the number of downstream transfers a line fill makes.

These cases are enough to validate the main state transitions in the wrapper and controller without introducing a heavier UVM-style environment.

## Verification

Run the smoke testbench with Verilator:

```bash
cd iadtm_ip/units/ahb/ahb_direct_mapped_cache
make verilator_all
```

Expected result: the testbench prints `SIMULATION PASS` (Verilator 5.052, 2026-12-21); any failed
check prints `SIMULATION FAIL` with the reason.

`make verilator_all` also runs `verilator_wt_check`: `hvl/ahb_direct_mapped_cache_wt_tb.sv` with
`WRITE_THROUGH` = 1 at `NUM_LINES` 2 and 16 (`WT_LINES`), three seeds each (`WT_SEEDS`). A pipelined
master makes 20,000 random word, halfword and byte transfers over three times the cache's size; a
host writes memory behind the cache and then pulses `i_invalidate`; memory has random wait states.
Every read must return the last value written, memory must hold each write when the master sees
it end, and there must be one memory write per master write (Verilator 5.052, 2026-12-25: all six
pass; each fails with the invalidate ignored, with the write-through write left out, or with a
store's bytes not merged).

## Current limitations

This unit is still intentionally lightweight. The main remaining gaps are:

- no full AHB timing-contract model (one pipelined pair of reads is checked),
- no exhaustive protocol-level stress testing,
- no formal modeling of corner cases around repeated miss/write-back sequences,
- no broader integration testing with surrounding AHB infrastructure.

The new delayed-memory regression narrows the gap for one important timing path by explicitly exercising a slower downstream response during a miss-fill.

## Suggested next steps

The next practical hardening steps are:

- add more complex miss/write-back regression sequences,
- model more realistic AHB transfer timing around ready/valid behavior,
- extend the smoke bench to cover repeated back-to-back transactions in a more pipeline-like pattern.
