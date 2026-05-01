# Seven-Segment Display

**Unit path:** `iadtm_ip/units/display/seven_segment`

## Overview

Seven-segment LED display controller with two modules: a traffic-signal LED display
(`led_display`) and a 4-digit 7-segment display driver (`seg_display`). Both originated
as Arizona State University lab exercises and have been carried forward in this library.

---

## HDL Files

| File | Module | Status | Notes |
|------|--------|--------|-------|
| `hdl/led_display.v` | `led_display` | **Present** | Verilog (not SystemVerilog); traffic-signal LED controller |
| `hdl/seven_segment_display.sv` | `seg_display` | **Present** | 4-digit 7-segment multiplexed driver |

---

## Module: `led_display` (`hdl/led_display.v`)

Traffic-signal LED display controller. Controls walk-request pending (blinking ~4 Hz)
and walk-in-progress indicators.

| Port | Direction | Description |
|------|-----------|-------------|
| `push_2_walk_edge` | input | Pedestrian walk request edge |
| `op_walk_pending` | output | Blinks 4×/second when pedestrian waiting |
| `walk_in_progress` | output | Asserted while walk is being serviced |

---

## Module: `seg_display` (`hdl/seven_segment_display.sv`)

Drives four 7-segment LED digits on an FPGA board. Supports the full ASCII alphabet
so the display can show any letter/digit combination.

| Port | Direction | Description |
|------|-----------|-------------|
| `clk` | input | System clock |
| `reset` | input | Reset |
| `display_data[15:0]` | input | 4 hex digits to display |
| `an[3:0]` | output | Anode select (one-hot active-low) |
| `seg[6:0]` | output | 7-segment cathode drive |
| `dp` | output | Decimal point |

---

## Verification

No testbench found for either module.

---

## Known Issues / TODO

- [ ] `led_display.v` is Verilog; consider upgrading to SystemVerilog for consistency.
- [ ] Write testbench for `seg_display`: verify correct 7-segment encoding for 0–9 and A–F; verify multiplexing frequency.
- [ ] Verify `led_display` blink rate (4 Hz requires clock divider — check parameter or hardcoded timing).
