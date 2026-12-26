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
synthesizes with 0 XST errors on a Virtex-5 target. The VIRTEX5 serializer
path (a Virtex-5 `OSERDES` pair) is verified in simulation at RTL and as
ISE's post-route gate-level netlist, and the whole `dvi_tx` with it over the
UNISIM models (`make virtex5_check`, VER-016), but has not run on hardware -
see its own section below.**

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/tmds_encoder.sv` | `tmds_encoder` | Verified (simulation + XST synthesis) |
| `hdl/dvi_serializer.sv` | `dvi_serializer` | `GENERIC` path verified; `SERIES7` (ODDR) path verified and Hardware Verified; `VIRTEX5` (`OSERDES` pair) path verified at RTL and post-route gate level, not on hardware (see below) |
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
stages lines up), `ENCODER_PIPELINE` (default 0; 1 = two-clock TMDS encoders for a
faster `clk_pixel`, all outputs one pixel clock later; the LibreLane layout uses it),
`TECHNOLOGY` (`"GENERIC"` default, `"SERIES7"` or
`"VIRTEX5"`).

### Technology options

| `TECHNOLOGY` | Serializer | Outputs | Status |
|---|---|---|---|
| `"GENERIC"` | Phase-indexed pair, clock-level mux; each bit is registered while the other is selected | P and N, each from its own registers and mux (pseudo-differential) | Simulation-verified; portable |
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
   `tmds_encoder`'s `PIPELINE` parameter (`dvi_tx`'s `ENCODER_PIPELINE`, default 0) registers the word
   between the two steps, for a faster clock and one more clock of latency.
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
- `hvl/dvi_tx_tb.sv`: the whole transmitter, end to end. Five `dvi_tx`
  instances run side by side on a small raster (25 x 11 total, 16 x 6
  active): `GENERIC` and `SERIES7`, with `PIXEL_LATENCY` 0, 1 and 3, and one with `ENCODER_PIPELINE`, each fed a
  colour computed from its own `pixel_x_o`/`pixel_y_o` through that many
  registers. A receiver model per instance samples the four lanes mid-bit,
  aligns words on the clock lane, TMDS-decodes them and checks every active
  pixel against its x, y; active line and frame sizes; HSYNC width, line
  length and VSYNC height; red/green control tokens; `pixel_de_o`; and that
  every N wire is the inverse of its P wire. Deliberately setting every
  latency off by one makes all 1,920 pixels fail, so the check has teeth.
  Sampling starts at the first falling edge of `clk_5x` (the `GENERIC` output
  registers have no reset), and a frame starts at a VSYNC seen to go from high
  to low (the encoders' reset word reads as VSYNC asserted).
  **Result: 4 frames x 96 pixels per instance, 0 errors.**

Run all three with `make xilinx_all` (xsim) from this directory (2026-12-05:
all pass). `make verilator_all` and `make questa_all` run them in Verilator and
Questa (2026-12-25: all pass in both).

- `hvl/dvi_serializer_v5_tb.sv` (`make virtex5_check`, Questa and ISE 14.7, not
  in `TOPS`): the `VIRTEX5` path beside a `GENERIC` one, on the same 125 MHz
  `clk_5x`, 25 MHz `clk_pixel` and 400 words (all zeros, all ones, alternating,
  walking one and walking zero, then random). Each output's bits are recovered
  from the times of its transitions, so pad and route delays do not matter, and
  each stream must hold the sent words, bit 0 first, at exactly one offset;
  a pulse of nonzero width under half a bit fails the run. It runs twice:
  `virtex5_rtl_check` over Xilinx's UNISIM `OSERDES` model, and
  `virtex5_gate_check` over the netlist that netgen writes after XST, NGDBuild,
  MAP, PAR and TRCE for `xc5vlx50t-1-ff1136` (`hvl/dvi_serializer_v5_top.sv`,
  constraints in `hvl/dvi_serializer_v5_top.ucf`), with SIMPRIM cells and the
  SDF timing. **Result (2026-12-25): 384 words bit-exact in both runs, no
  glitches, no timing-check violations; TRCE 0 timing errors. The `VIRTEX5`
  stream is 2 bits behind `GENERIC` at RTL and 4 at gate level.** Three wrong
  cascades (slave D3/D4 swapped, master D1/D2 swapped, SHIFTIN1/2 crossed) each
  fail the RTL run.
- `hvl/dvi_tx_tb.sv` with `+define+DVI_TX_VIRTEX5` (`make virtex5_tx_check`,
  part of `virtex5_check`): a fifth transmitter, `TECHNOLOGY="VIRTEX5"` with
  `PIXEL_LATENCY` 1, beside the five above and checked by the same receiver
  model, over Xilinx's UNISIM `OSERDES` and `OBUFDS` models. **Result
  (2026-12-25): 4 frames, 384 pixels, 0 errors**, all five instances passing.
  Swapping the red and blue `OBUFDS` inputs (1,321 errors) or the master's
  D1/D2 (384 errors) fails it. The TOPS runs build the bench without the
  define, so Verilator and `questa_all` need no Xilinx models.
- `make virtex5_tx_par` (part of `virtex5_check`, ISE 14.7): the whole `dvi_tx`
  with `VIRTEX5` at its default 640x480 timing (`hvl/dvi_tx_v5_top.sv`, which
  makes the colour from the pixel position) through XST, NGDBuild, MAP, PAR and
  TRCE for `xc5vlx50t-1-ff1136`, with the TMDS pairs at `LVDS_25` and the clocks
  at 25.175 and 125.875 MHz (`hvl/dvi_tx_v5_top.ucf`; pins left to PAR). It stops
  unless TRCE reports 0 timing errors, MAP counts 8 `OSERDES`, and
  `hvl/dvi_tx_v5_pads.awk` finds each pair at `LVDS_25` with P on an `IOBM` and N
  on the `IOBS` of the same pin pair. **Result (2026-12-25): all constraints met
  (`clk_pixel` logic 9.5 ns of 39.7; `clk_5x` drives only the `OSERDES`), 8
  `OSERDES`, 11 IOBs, 101 registers and 335 LUTs; the four pairs on banks 13
  and 17, each on one pin pair.** The top's colour is `dvi_tx_tb`'s
  `colour(x, y)`, for the next check.
- `hvl/dvi_tx_v5_gate_tb.sv` (`make virtex5_tx_gate_check`, part of
  `virtex5_check`, about 5 minutes): that post-route netlist from netgen, with
  SIMPRIM cells and SDF timing, checked for one whole 640x480 frame by
  `dvi_tx_tb`'s receiver model (every pixel, syncs, tokens, N against P). The
  receiver samples 2 ns after each edge of its clock, so the bench measures
  each lane's delay after `clk_5x`'s edges and gives it `clk_5x` delayed by the
  lanes' mean; lanes more than 1 ns apart fail the run. **Result (2026-12-25):
  1 frame, 307,200 pixels, 0 errors, no timing-check violations; the lanes
  leave 2.12 to 2.14 ns after a `clk_5x` edge.**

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
not by review. Fixed by indexing the held word with a phase counter instead of
shifting it, and muxing the pair combinationally by clock level - see the
module's own comments. Until 2026-12-26 both bits of a pair changed on the rising
edge, where the mux had just selected the even one; now each changes while the
other is on the wire, and `dvi_serializer_tb.sv` checks that. A separate, unrelated bug in the *testbench* itself (not the
design) also came up while developing `tmds_encoder_tb.sv`: driving
`rst_n`'s release in the same delta-cycle as the last reset-held clock edge
raced the DUT's sensitivity list and left its internal disparity counter at
`X` for the whole run, silently passing the roundtrip check (data is still
recoverable regardless of *why* an encoding choice was made) while never
actually exercising the DC-balance logic. A `#1` settling delay before that
assignment fixed it - see the testbench's own comments.

---

## VIRTEX5 Serializer Path

`dvi_serializer`'s `TECHNOLOGY="VIRTEX5"` branch is the Virtex-5 10:1 DDR
serializer of UG190's "OSERDES Width Expansion": two `OSERDES` cells,
`DATA_WIDTH=10`, `DATA_RATE_OQ="DDR"`, `SERDES_MODE` `MASTER` and `SLAVE`.
The master takes `tmds_word[5:0]` on D1-D6, the slave `tmds_word[9:6]` on
D3-D6 (its D1 and D2 are unused), and the slave's SHIFTOUT1/2 feed the
master's SHIFTIN1/2. D1 leaves first, so `tmds_word[0]` is the first bit on
the wire, as on the other paths. `CLK` is `clk_5x` (both edges) and `CLKDIV`
is `clk_pixel`: they must come from one PLL or DCM, phase-aligned. SR follows
`rst_n` and is released on a `clk_pixel` edge, as UG190 asks. `dvi_tx`'s
matching branch drives the pads through `OBUFDS`.

Until 2026-12-25 (VER-016) this branch instantiated `OSERDES2`, which is the
Spartan-6 primitive. XST accepted it only as a black box, and NGDBuild then
fails with `NgdBuild:604` ("could not be resolved"), so it had never built for
a Virtex-5. The earlier "0 XST errors" was not evidence that it mapped.

It is now verified in simulation, at RTL and at post-route gate level with
SDF timing (Verification above). Not yet done:

- No hardware run. The ML505's DVI connector is driven by a Chrontel CH7301C,
  not raw TMDS, so no board in the repository uses this path today.
- `dvi_tx` with `TECHNOLOGY="VIRTEX5"` is simulated whole over the UNISIM
  models (`virtex5_tx_check`), built through MAP and PAR with its `LVDS_25`
  pairs (`virtex5_tx_par`), and its post-route netlist simulated for one frame
  (`virtex5_tx_gate_check`). The PAR build leaves pins to the tools, so a board
  design still needs its own pins, banks and clocking (the bench's two clocks
  are ideal and aligned; a board's come from one PLL or DCM).
- MAP warns (`PhysDesignRules:1350/1351`) that the slave carries `INIT_OQ`
  and `SRVAL_OQ` with OQ unused. XST writes those defaults on every
  `OSERDES`; the warning comes with any width-expansion slave and changes
  nothing (four of them in `virtex5_tx_par`, one per lane).

---

## Known Issues / TODO

- Run the `VIRTEX5` path on hardware (see its section above).
- `clk_5x` comes from the board design, since the clock primitive is
  technology-specific. `peripheral/pmod/sipeed_dvi/hdl/dvi_zedboard.sv` is a
  working example: a 7-series `MMCME2_BASE` makes 25 MHz and 125 MHz from a
  100 MHz input.
- No HDCP, no data-island (audio/InfoFrame) support - this is DVI-D video
  only, not HDMI's superset.
- Integrated in `peripheral/pmod/sipeed_dvi`'s ZedBoard top (Hardware Verified).
  The ml505's DVI connector is fed by a Chrontel CH7301C, not raw TMDS, so it
  uses the board-local `ch7301c` driver rather than this unit.
