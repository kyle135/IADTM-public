# HDMI

**Unit path:** `iadtm_ip/units/display/hdmi`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

Behavioral HDMI/DVI-style video transmitter prototype. The RTL contains video
timing counters, three TMDS channel encoders (transition minimisation plus a persistent
running-disparity DC-balance count, DVI 1.0 section 3.2.2), and control-token generation
on blanking. It is not a full HDMI transmitter: there are no data islands or guard bands
and the physical 10:1 serializer is a stub.

**Maturity:** **Behavioral**

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/hdmi.sv` | `hdmi` | Behavioral video transmitter (DVI mode) |
| `../dvi/hdl/tmds_encoder.sv` | `tmds_encoder` | Shared single-channel TMDS encoder owned by `display/dvi` (pulled in by this unit's filelist) |

### TMDS encoder

`tmds_encoder` implements the DVI 1.0 algorithm for one channel. `de` high encodes `data`
(XOR/XNOR transition minimisation, then conditional inversion against the running disparity
`r_cnt`); `de` low sends the control token selected by `{c1, c0}` and clears `r_cnt`. `tmds`
is registered (one clock of latency); bit 0 is transmitted first. `PIPELINE = 1` adds a register
between the two steps, for one more clock of latency and the same symbols; `hdmi` uses it.

In `hdmi`, the three channels follow the DVI assignment: blue carries `{VSYNC, HSYNC}` on
`{c1, c0}`, green carries CTL0/CTL1 and red CTL2/CTL3 (both 0 in DVI mode). The TMDS outputs
lag the pixel inputs by two pixel clocks.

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

Run with `make verilator_all` from this directory. `hvl/hdmi_tb.sv` is a self-checking
plain-SystemVerilog bench (52 checks); it also compiles
`display/vga/hdl/vga_syn_counters.sv` through the VGA filelist and `display/dvi/hdl/tmds_encoder.sv`.
`hvl/hdmi_hvl_pkg.sv` remains an unused UVM skeleton.

| Part | Checks |
|------|--------|
| A. Published tokens | The four control tokens, 0x00 (0x100, 0x3FF, 0x100), 0xFF (0x200, 0x0FF), 0x55 and 0xAA, and the cleared running disparity after a control period |
| B. Properties | For every data token: decode round trip, no alias of a control token, at most 4 transitions in the data byte, `r_cnt` equals the transmitted-stream disparity |
| C. DC balance | 200-clock runs of 0x00 and 0xFF, alternating 0x80/0x7F, a ramp, all 65536 byte pairs and 60000 random bytes with random blanking gaps: stream disparity stays within +/-10 (8 observed), and every token matches an integer reference model of the DVI algorithm |
| D. `hdmi` | A 32 x 13 clock frame (16 x 6 active) run for 4 frames: every clock all three channels equal the reference model, blue carries the HSYNC/VSYNC control tokens, green and red carry CTL 0, pixel data round-trips, per-channel disparity bounded, active/HSYNC/VSYNC totals match the programmed timing, serial outputs follow bit 0 and the clock pair follows `clk_pixel` |

Mutation checks (nine encoder and four `hdmi` mutants) are all caught by the bench, as are four
mutants of the pipeline register (`de`, `c0` or the data word bypassing it, and a wrong reset value).
QuestaSim passes the bench too. Known problem: built with Verilator 5.052 without `--trace` (the
Makefile passes `--trace`), the bench can report one false token mismatch, with the RTL from
before the pipeline register as well; the cause is not known.

## Timing

`make librelane` (sky130A, 10 ns, after routing): worst setup slack +0.79 ns at the slow corner
(100 C, 1.60 V) and +1.81 ns at the typical corner, hold met at every corner, DRC, LVS and antenna
checks clean, 1,392 standard cells. Without the encoders' pipeline register the slow corner missed
by 0.89 ns.

---

## Known Issues / TODO

- Add HDMI data islands (audio, infoframes), video guard bands and the video-data preamble;
  the present output is DVI-style.
- Replace the pseudo-serial bit output with vendor or technology-specific 10:1 serialization.
- Decide on target HDMI version (1.4 for 4K@30Hz or 2.0 for 4K@60Hz).
