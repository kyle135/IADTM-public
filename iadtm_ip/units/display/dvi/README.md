# DVI

**Unit path:** `iadtm_ip/units/display/dvi`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md). `FEAT-033` (a clk_5x source and a
> board integration) closed on 2026-12-05 with the ZedBoard build; see the
> repository changelog, rev 2.69.

## Overview

Hardware-capable single-link DVI-D transmitter: video timing generator (reuses
`display/vga/hdl/vga_syn_counters.sv`), a real TMDS encoder with persistent
running-disparity (DC-balance) tracking, and a real 10:1 parallel-to-serial
path per channel plus the fixed clock-channel training pattern.

This exists alongside `display/hdmi`, which reuses this unit's `tmds_encoder` for its three
channels (its filelist pulls in that one file) so the DC-balance gap its README once listed
is closed there too. `hdmi` remains a behavioral DVI-mode prototype (pseudo-serial output,
no data islands); this unit supplies the real 10:1 serializer.

**Maturity:** **Hardware Verified (2026-12-05)** with `TECHNOLOGY="SERIES7"`:
`dvi_tx` drives 640x480 test patterns to an HDMI monitor through a Sipeed PMOD
DVI in the ZedBoard's JD (`peripheral/pmod/sipeed_dvi`, top `dvi_zedboard`).
TMDS encoding, the GENERIC and SERIES7 serializer paths and the whole `dvi_tx`
are simulation-verified (see Verification below); the GENERIC top level also
synthesizes with 0 XST errors on a Virtex-5 target. The VIRTEX5/OSERDES2
serializer path is unverified - see its own section below before trusting it
on hardware.**

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/tmds_encoder.sv` | `tmds_encoder` | Verified (simulation + XST synthesis) |
| `hdl/dvi_serializer.sv` | `dvi_serializer` | `GENERIC` path verified; `SERIES7` (ODDR) path verified and Hardware Verified; `VIRTEX5` path unverified (see below) |
| `hdl/dvi_tx.sv` | `dvi_tx` | Top-level transmitter; verified end to end (`hvl/dvi_tx_tb.sv`); Hardware Verified with `TECHNOLOGY="SERIES7"` on the ZedBoard; synthesizes clean (0 XST errors) with `"GENERIC"` |

---

## Current Interface

`dvi_tx` — single-link DVI-D transmitter:

| Port | Direction | Description |
|------|-----------|--------------|
| `clk_pixel` | input | Pixel clock (e.g. 25.175 MHz for 640x480) |
| `clk_5x` | input | 5x pixel clock for TMDS serialization (external PLL/DCM/MMCM - not generated here) |
| `rst_n` | input | Active-low reset |
| `red_i`, `green_i`, `blue_i` | input | RGB pixel data (8 bits per channel), for the pixel that `pixel_x_o`/`pixel_y_o` showed `PIXEL_LATENCY` clocks earlier |
| `pixel_x_o`, `pixel_y_o` | output | Raster position the timing generator is at (11 bits each, `0..H_TOTAL-1` / `0..V_TOTAL-1`) |
| `pixel_de_o` | output | `pixel_x_o`/`pixel_y_o` is inside the active area |
| `tmds_clk_p/n` | output | TMDS clock pair (fixed training pattern) |
| `tmds_data_p/n[2:0]` | output | Three TMDS data pairs: `[0]`=Blue, `[1]`=Green, `[2]`=Red |

Parameters: `H_ACTIVE/H_FP/H_SYNC/H_BP/V_ACTIVE/V_FP/V_SYNC/V_BP` (video
timing, passed to `vga_syn_counters`; default 640x480@60), `PIXEL_LATENCY`
(default 1: clocks from the position outputs to the colour inputs; sync and DE
are delayed by the same amount inside, so a pattern with that many register
stages lines up), `TECHNOLOGY` (`"GENERIC"` default, `"SERIES7"` or
`"VIRTEX5"`).

### Technology options

| `TECHNOLOGY` | Serializer | Outputs | Status |
|---|---|---|---|
| `"GENERIC"` | Phase-indexed pair, clock-level mux | P and `~P` (pseudo-differential) | Simulation-verified; portable |
| `"SERIES7"` | Same pair logic into Xilinx 7-series `ODDR` cells (`SAME_EDGE`) | P and N each from its own `ODDR` (pseudo-differential, e.g. two LVCMOS33 pins) | Simulation-verified, **Hardware Verified** (ZedBoard + Sipeed PMOD DVI) |
| `"VIRTEX5"` | `OSERDES2` MASTER/SLAVE cascade | `OBUFDS` | Unverified (see below) |

`SERIES7` uses the `ODDR` primitive only when `XILINX_VIVADO` is defined (the
repository's Vivado synthesis flow defines it); otherwise it simulates with a
behavioural `ODDR` model.

### DVI Channel/Control-Bit Assignment

Per DVI 1.0 table 3-2, only TMDS channel 0 (Blue) carries HSYNC/VSYNC as its
control-period control bits; channels 1 (Green) and 2 (Red) carry fixed
`0,0`. `dvi_tx` assigns this correctly, and `display/hdmi` now uses the same assignment
(it previously fed `h_sync`/`v_sync` into all three channels, swapped).

### Encoding Stages

1. **Control period** (`de=0`): one of four fixed 10-bit tokens per channel,
   selected by that channel's `c1,c0`. Running disparity resets to 0 at the
   start of each control period (per DVI 1.0).
2. **Video data period** (`de=1`): 8b→10b minimum-transition XOR/XNOR encode
   (`tmds_encoder`'s "step 1"), then a DC-balancing polarity choice driven by
   the running-disparity accumulator (`tmds_encoder`'s "step 2").
3. **Serialization**: each 10-bit TMDS word is sent 2 bits per `clk_5x`
   period (DDR), LSB first, via `dvi_serializer`.

---

## Verification

Three direct (non-UVM) self-checking testbenches - not a full UVM environment
like `cpu/mips32_1`'s; that level of infrastructure wasn't built out here
given the unit's size, matching the lighter-weight convention some other
small units in this repo use instead of `NO_HVL.md`-style omission.

- `hvl/tmds_encoder_tb.sv`: 20,000 pseudo-random 8-bit symbols, each
  round-tripped through an independent reference decoder built into the
  testbench (the mathematical inverse of the encoder's data-period path) and
  checked bit-exact; the running-disparity accumulator is checked to
  actually vary (catches a dead DC-balance path) and stay within the DVI 1.0
  theoretical bound of ±8 for an 8-bit channel; the four fixed control
  tokens are checked exactly for all `{c1,c0}` combinations.
  **Result: 20,000/20,000 pass, max |disparity| observed = 8, all control
  tokens exact.**
- `hvl/dvi_serializer_tb.sv`: 50 pseudo-random 10-bit words through the
  `GENERIC` path, each captured bit-by-bit (5 `clk_5x` periods x 2 bits,
  DDR) and checked against the source word in order (bit 0 first).
  **Result: 50/50 words bit-exact.**
- `hvl/dvi_tx_tb.sv`: the whole transmitter, end to end. Four `dvi_tx`
  instances run side by side on a small raster (25 x 11 total, 16 x 6
  active): `GENERIC` and `SERIES7`, with `PIXEL_LATENCY` 0, 1 and 3, each fed a
  colour computed from its own `pixel_x_o`/`pixel_y_o` through that many
  registers. A receiver model per instance samples the four lanes mid-bit,
  aligns words on the clock lane, TMDS-decodes them and checks every active
  pixel against its x, y; active line and frame sizes; HSYNC width, line
  length and VSYNC height; red/green control tokens; `pixel_de_o`; and that
  every N wire is the inverse of its P wire. Deliberately setting every
  latency off by one makes all 1,536 pixels fail, so the check has teeth.
  **Result: 4 frames x 96 pixels per instance, 0 errors.**

Run all three with `make xilinx_all` (xsim) from this directory (2026-12-05:
all pass). `make verilator_all` runs them where Verilator is installed.

Both a standalone `tmds_encoder`/`dvi_serializer` build and the full
`dvi_tx` top level (with `TECHNOLOGY="GENERIC"`, the default) were also run
through `sv2v` + Xilinx XST 14.7 for the `xc5vlx50t-1-ff1136` part with
**0 synthesis errors**.

### A bug caught by this testing (worth keeping in mind for future units)

An early draft of `dvi_serializer`'s `GENERIC` path shifted a single 10-bit
register by 2 bits per `clk_5x` cycle and sampled bit 0 on the rising edge,
bit 1 on the falling edge - but the falling-edge sample landed *after* that
same cycle's rising-edge shift had already moved the register, so it silently
read the wrong bit pair. Caught by `dvi_serializer_tb.sv`'s bit-exact check,
not by review. Fixed by capturing both bits of a pair together at a single
clock edge (indexed by a phase counter, not shifted) and muxing between them
combinationally by clock level - see the module's own comments for the full
explanation. A separate, unrelated bug in the *testbench* itself (not the
design) also came up while developing `tmds_encoder_tb.sv`: driving
`rst_n`'s release in the same delta-cycle as the last reset-held clock edge
raced the DUT's sensitivity list and left its internal disparity counter at
`X` for the whole run, silently passing the roundtrip check (data is still
recoverable regardless of *why* an encoding choice was made) while never
actually exercising the DC-balance logic. A `#1` settling delay before that
assignment fixed it - see the testbench's own comments.

---

## VIRTEX5 Serializer Path - Read Before Trusting On Hardware

`dvi_serializer`'s `TECHNOLOGY="VIRTEX5"` branch instantiates two `OSERDES2`
primitives (`MASTER`/`SLAVE` cascade, `DATA_WIDTH=5`, `DATA_RATE_OQ="DDR"` -
the standard Xilinx pattern for Virtex-4/5 TMDS output, 5 bits x DDR = 10:1)
and `dvi_tx`'s matching branch instantiates real `OBUFDS` primitives for the
differential outputs.

This was written directly from `OSERDES2`'s functional simulation model
(`$XILINX/verilog/src/unisims/OSERDES2.v`) - no Xilinx application note or
reference TMDS design was available locally to cross-check the exact
`SHIFTIN`/`SHIFTOUT` cascade wiring against, which is the part of an
`OSERDES2` MASTER/SLAVE cascade most likely to hide a subtle bit-ordering bug
(wrong bit sent in the wrong slot - looks like a working serial stream, isn't
the right one). It **has** been confirmed to synthesize/map structurally
against the real Virtex-5 primitive library with 0 XST errors (correct port
names, legal parameter values, valid cascade connectivity) for the
`xc5vlx50t-1-ff1136` part - but that only proves it elaborates, not that the
bit ordering is correct. It has not been checked against a gate-level
`SIMPRIM` simulation or real hardware.

Before trusting this path on a board: simulate it against Xilinx's `SIMPRIM`
gate-level model for `OSERDES2` (or real hardware bring-up) and diff its
output stream against the `GENERIC` path's already-verified stream for the
same input word - they must match bit-for-bit.

---

## Known Issues / TODO

- Verify the `VIRTEX5`/`OSERDES2` path per the section above before hardware
  use.
- `clk_5x` comes from the board design, since the clock primitive is
  technology-specific. `peripheral/pmod/sipeed_dvi/hdl/dvi_zedboard.sv` is a
  working example: a 7-series `MMCME2_BASE` makes 25 MHz and 125 MHz from a
  100 MHz input.
- No HDCP, no data-island (audio/InfoFrame) support - this is DVI-D video
  only, not HDMI's superset.
- Integrated in `peripheral/pmod/sipeed_dvi`'s ZedBoard top (Hardware Verified).
  The ml505's DVI connector is fed by a Chrontel CH7301C, not raw TMDS, so it
  uses the board-local `ch7301c` driver rather than this unit.
