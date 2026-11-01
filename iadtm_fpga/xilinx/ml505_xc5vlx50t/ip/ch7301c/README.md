# CH7301C

**Unit path:** `iadtm_fpga/xilinx/ml505_xc5vlx50t/ip/ch7301c` - board-local,
not `iadtm_ip`, since this drives a chip specific to ML505's board rather
than reusable IP (see `../../README.md`'s Gate 7 section).

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

## Overview

Driver for boards with a Chrontel CH7301C DVI transmitter chip fed from the
FPGA via its 12-bit DDR RGB666 parallel interface, plus I2C register
programming to bring the chip out of cold-start power-down. Built for
`ml505_xc5vlx50t`'s on-board DVI connector, which - confirmed via the
Xilinx ML505 User Guide (UG347) and cross-checked against the actual pin
list in `hdl/constraints`'s `Monitor.DVI.Output.ucf` (12 data pins, not 4
differential TMDS pairs) - goes through this exact chip, not raw TMDS from
the FPGA. `display/dvi` (this repo's other new DVI unit, a real TMDS
encoder + serializer) is for boards wired directly to a bare DVI/HDMI
connector; it does not apply here.

**Maturity:** Simulation-verified (see Verification) and confirmed to
synthesize with 0 XST errors on a Virtex-5 target, for both the `GENERIC`
and `VIRTEX5` `TECHNOLOGY` paths. Not yet tested on physical hardware.

---

## Where the reference data came from

Two facts this driver depends on - the CH7301C register sequence and the
12-bit DDR bit-packing format - were not available from any datasheet
reachable in this environment (Chrontel's own CH7301C datasheet is behind
anti-bot-protected aggregator sites that refused automated fetches). Instead
both were recovered from **Xilinx's own EDK reference IP for this exact
chip family**, shipped in the local ISE 14.7 install:
`$XILINX_EDK/hw/XilinxProcessorIPLib/pcores/xps_tft_v2_01_a/hdl/verilog/`
(`iic_init.v` and `tft_interface.v`) - a real, Xilinx-authored driver for
this chip on the ML505/ML506/ML507 board family, not a third-party guess.
This unit is an original reimplementation of the same register sequence,
I2C protocol, and DDR bit-packing (facts about what the chip requires, not
Xilinx's copyrighted expression of them) built on this repo's own
`i2c_master` (`iadtm_ip/units/peripheral/i2c`, already used elsewhere on
this board for the EEPROM bus) rather than a bespoke bit-banged state
machine, and in this repo's own coding conventions rather than transcribed
from that source. See the header comments in `ch7301c_init.sv` and
`ch7301c_video_if.sv` for the exact register values and bit assignments,
each traceable back to that source.

The physical board pins (12 data bits, HSync/VSync/DataEnable/Reset, and a
*separate* video I2C bus distinct from the existing EEPROM I2C bus) came
from the community `hdl/constraints` ML505 UCF collection's
`Monitor.DVI.Output.ucf` and `Bus.IIC.Monitor.ucf`, with per-pin bank/
`IOSTANDARD` cross-checked against `partgen`'s real pinout report for
`xc5vlx50t-ff1136` (not guessed) - see `ml505_xc5vlx50t/ml505.ucf` for
where these ended up.

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/ch7301c_init.sv` | `ch7301c_init` | Verified (simulation + XST synthesis) |
| `hdl/ch7301c_video_if.sv` | `ch7301c_video_if` | Verified (simulation + XST synthesis), both `TECHNOLOGY` paths |
| `hdl/ch7301c_dvi_tx.sv` | `ch7301c_dvi_tx` | Top-level; synthesizes clean (0 XST errors), both `TECHNOLOGY` paths |

---

## Current Interface

`ch7301c_dvi_tx` — top-level driver:

| Port | Direction | Description |
|------|-----------|--------------|
| `clk_pixel` | input | Pixel clock (e.g. 25.175 MHz for 640x480) - drives the chip's DDR bus directly, not multiplied |
| `rst_n` | input | Active-low reset |
| `red_i`, `green_i`, `blue_i` | input | RGB pixel data, **6 bits per channel** (RGB666, not RGB888 - the chip's 12-bit DDR mode only carries 18 color bits total) |
| `i_start_init` | input | 1-cycle pulse: run the CH7301C power-up/mode I2C sequence (required once after reset - the chip has no usable output on cold start) |
| `o_init_done`, `o_init_bus_err` | output | Init sequence status |
| `dvi_clk_p/n`, `dvi_data[11:0]`, `dvi_hsync`, `dvi_vsync`, `dvi_de` | output | CH7301C parallel video interface |
| `dvi_scl_oen`/`i_scl_in`, `dvi_sda_oen`/`i_sda_in` | in/out | Open-drain I2C bus to the chip (tri-state at the board top level, same idiom as `apb_i2c`) |

Parameters: `H_ACTIVE/H_FP/H_SYNC/H_BP/V_ACTIVE/V_FP/V_SYNC/V_BP` (video
timing, passed to `vga_syn_counters`; default 640x480@60), `TECHNOLOGY`
(`"GENERIC"` default, or `"VIRTEX5"` - real `ODDR` primitives, matching the
Xilinx reference core's own primitive choice for Virtex-5 exactly).

---

## Verification

Two direct (non-UVM) self-checking testbenches.

- `hvl/ch7301c_init_tb.sv`: captures the raw I2C waveform the DUT drives
  and decodes it in a single sequential pass after the run completes,
  checking all 5 register writes (address, register, data, STOP framing)
  exactly. **Result: all 5 writes verified bit-exact.**
  An `i2c_slave` at `0x76` ACKs every byte, and the decode checks each ACK
  bit: `i2c_master` stops a transaction on a NACK, so with no slave on the
  bus each register write would end after its address byte.
  An earlier version of this testbench used a *reactive* slave-BFM state
  machine that had a real edge-race bug of its own (resumed bit-sampling
  one SCL pulse too early after each byte, silently capturing the ACK bit
  as bit 0 of the next byte) - caught by independently decoding a raw
  waveform trace and comparing, not by re-reading the BFM closely enough.
  Replaced with the capture-then-decode structure now in place, which is
  far less prone to that class of bug. See the testbench's own header for
  the full account.
- `hvl/ch7301c_video_if_tb.sv`: 200 pseudo-random RGB666 trials through the
  `GENERIC` path, checking the DDR bus value during both the `clk_pixel`
  high and low halves against the documented bit-packing formula,
  reconstructed independently in the testbench. **Result: 200/200 bit-exact.**

Both a standalone build and the full `ch7301c_dvi_tx` top level were run
through `sv2v` + Xilinx XST 14.7 for the `xc5vlx50t-1-ff1136` part with
**0 synthesis errors**, for both `TECHNOLOGY` values.

---

## Known Issues / TODO

- Not tested on physical hardware - the register sequence and DDR format
  are cross-checked against real Xilinx reference source (see above), and
  the driving logic is simulation-verified, but neither substitutes for an
  actual monitor lighting up.
- No `PLL`/`DCM`/`MMCM` is provided for `clk_pixel` generation - inherently
  technology-specific and left to the board integration.
- No video source is provided - `red_i`/`green_i`/`blue_i` must come from
  something else (e.g. a test-pattern generator for bring-up, or a
  framebuffer later).
