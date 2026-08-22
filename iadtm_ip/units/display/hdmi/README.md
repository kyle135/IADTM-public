# HDMI

**Unit path:** `iadtm_ip/units/display/hdmi`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

Behavioral HDMI/DVI-style video transmitter prototype. The RTL contains video
timing counters, control-token generation, and a simplified TMDS data encoder.
It is not a standards-compliant transmitter because running-disparity
correction and the physical 10:1 serializer are not implemented.

**Maturity:** **Behavioral**

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/hdmi.sv` | `hdmi` | Behavioral TMDS/video prototype |

---

## Current Interface

An HDMI 1.x transmitter producing TMDS-encoded differential signal pairs. Expected interface:

| Port | Direction | Description |
|------|-----------|-------------|
| `clk_pixel` | input | Pixel clock |
| `clk_5x` | input | 5× serial clock (for TMDS serialisation) |
| `rst_n` | input | Active-low reset |
| `red_i`, `green_i`, `blue_i` | input | RGB pixel data (8 bits per channel) |
| `tmds_clk_p/n` | output | Differential-style TMDS clock pair |
| `tmds_data_p/n[2:0]` | output | Three differential-style data pairs |

### HDMI Encoding Stages

1. Video data period: 8b/10b TMDS encoding of R/G/B channels
2. Data island period: auxiliary data (audio, infoframes)
3. Control period: HSYNC/VSYNC encoded as control tokens

---

## Verification

No unit-local testbench is present. The RTL also depends on
`display/vga/hdl/vga_syn_counters.sv`.

---

## Known Issues / TODO

- Add persistent running-disparity/DC-balance correction to the TMDS encoder.
- Replace the pseudo-serial bit output with vendor or technology-specific 10:1 serialization.
- Write a directed testbench for timing, control tokens, and encoded data.
- Decide on target HDMI version (1.4 for 4K@30Hz or 2.0 for 4K@60Hz).
