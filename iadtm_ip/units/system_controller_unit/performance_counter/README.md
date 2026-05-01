# Performance Counter

**Unit path:** `iadtm_ip/units/system_controller_unit/performance_counter`

## Overview

A 32-bit event counter with a configurable epoch limit. Counts occurrences of a signal
event within a fixed time epoch (default 1 second at 100 MHz). Resets the count at
each epoch boundary and provides a running measurement.

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/performance_counter.sv` | `performance_counter` | **Present** (completeness uncertain) |

---

## Module: `performance_counter`

| Parameter | Default | Description |
|-----------|---------|-------------|
| `EPOCH_LIMIT` | 100_000_000 | Clock cycles per measurement epoch (1 s at 100 MHz) |

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `signal_clk` | input | 1 | System clock |
| `signal_rst` | input | 1 | Active-high reset |
| `signal_event` | input | 1 | Event to count (one count per asserted cycle) |
| `signal_count[31:0]` | output reg | 32 | Accumulated event count for current epoch |

---

## Verification

No testbench found.

---

## Known Issues / TODO

- [ ] Audit module body: verify epoch counter resets `signal_count` at `EPOCH_LIMIT` and the output is captured/latched correctly.
- [ ] Write testbench: verify count accumulation over one epoch, epoch rollover, zero-event epoch, continuous event (saturating or wrapping behaviour).
- [ ] Clarify whether `signal_count` is a running counter or a captured-at-epoch-end measurement.
