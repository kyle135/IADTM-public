# HDMI

**Unit path:** `iadtm_ip/units/display/hdmi`

## Overview

HDMI output controller. The HDL file `hdl/hdmi.sv` exists but is empty — this unit is
a placeholder with no implementation.

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/hdmi.sv` | — | **Empty** |

---

## Intended Design

An HDMI 1.x transmitter producing TMDS-encoded differential signal pairs. Expected interface:

| Port | Direction | Description |
|------|-----------|-------------|
| `clk_pixel` | input | Pixel clock |
| `clk_5x` | input | 5× serial clock (for TMDS serialisation) |
| `rstn` | input | Active-low reset |
| `rgb[23:0]` | input | RGB pixel data (8 bits per channel) |
| `hsync`, `vsync` | input | Horizontal and vertical sync |
| `de` | input | Display enable |
| `tmds_p[3:0]`, `tmds_n[3:0]` | output | TMDS differential pairs (3 data + 1 clock) |

### HDMI Encoding Stages

1. Video data period: 8b/10b TMDS encoding of R/G/B channels
2. Data island period: auxiliary data (audio, infoframes)
3. Control period: HSYNC/VSYNC encoded as control tokens

---

## Verification

No testbench found.

---

## Known Issues / TODO

- [ ] **`hdmi.sv`**: Implement the TMDS encoder (8b/10b), video timing generator, and serialiser.
- [ ] Write testbench after HDL is implemented: verify TMDS encoding against known patterns.
- [ ] Decide on target HDMI version (1.4 for 4K@30Hz or 2.0 for 4K@60Hz).
