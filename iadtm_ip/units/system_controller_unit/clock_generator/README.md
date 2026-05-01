# Clock Generator

**Unit path:** `iadtm_ip/units/system_controller_unit/clock_generator`

## Overview

A simulation-only configurable clock generator module. Produces a periodic clock output
with parameterisable frequency, phase offset, and duty cycle. Contains syntax bugs
(incorrect operator usage) that prevent compilation.

---

## HDL Files

| File | Module | Status | Notes |
|------|--------|--------|-------|
| `hdl/clock_generator.sv` | `clock_generator` | **Buggy** | Uses `&` (bitwise AND) instead of `*` (multiply) in duty cycle calculation; references undefined variable `quarter` instead of `quarter_cycle` |

---

## Module: `clock_generator`

| Parameter | Default | Description |
|-----------|---------|-------------|
| `FREQUENCY` | 1_000_000 | Clock frequency in kHz |
| `PHASE_OFFSET` | 0 | Phase offset in degrees |
| `DUTY_CYCLE` | 50 | Duty cycle percentage |

| Port | Direction | Description |
|------|-----------|-------------|
| `enable` | input | Enables clock generation |
| `clock` | output reg | Generated clock |

### Internal Timing

- `clock_period` = `1.0 / (FREQUENCY × 1e3) × 1e9` ns
- `positive_duty_cycle` = `(DUTY_CYCLE / 100.0) × clock_period` *(bug: uses `&` not `*`)*
- `negative_duty_cycle` = `(100.0 - DUTY_CYCLE) / 100.0 × clock_period`
- Phase offset applied by `quarter_cycle × PHASE_OFFSET / 90` *(bug: uses `quarter` not `quarter_cycle`)*

---

## Verification

No testbench (simulation-only module; self-stimulating design).

---

## Known Issues / TODO

- [ ] **Line `positive_duty_cycle = DUTY_CYCLE/100.0 & clock_period`**: Change `&` → `*`.
- [ ] **Line `clock_phase = quarter * PHASE_OFFSET/90`**: Change `quarter` → `quarter_cycle`.
- [ ] This module uses `initial`/`#` delays — it is **not synthesisable** and should only be used in simulation testbenches.
- [ ] Parameters should appear inside the module's `#(...)` parameter block, not as standalone declarations after the module statement.
