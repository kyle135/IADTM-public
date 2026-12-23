# iCESugar_hdmi: ZedBoard 640×480 Test Patterns over HDMI with the iCESugar PMOD-HDMI

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

A test design for the Avnet/Digilent **ZedBoard** (Zynq-7000) that drives an HDMI/DVI
monitor through a MuseLab/iCESugar **PMOD-HDMI**: 640 × 480 test patterns at 59.5 Hz, the
same four as [`sipeed_dvi`](../sipeed_dvi/README.md), so the two modules can be compared.

**Status: simulated; not yet built with Vivado or run on the board.** The pin order comes
from the **v1.1** schematic. The module to be tested is a **v1.0**, for which MuseLab
publishes no schematic, so see [Pin order](#pin-order) before the first power-up.

## The module

From the v1.1 schematic
([`pmod-hdmi-v1.1.pdf`](https://github.com/wuxx/icesugar/blob/master/schematic/pmod-hdmi-v1.1.pdf)):

- **No HDMI chip.** The FPGA does the TMDS coding and serializing: four pairs (clock, and
  D2 red, D1 green, D0 blue) at 250 Mbit/s each.
- **AC-coupled:** each of the eight wires goes through a 0.1 µF capacitor.
- **+5 V for the HDMI connector** from an ME2188A50 boost converter on the Pmod's 3.3 V.
- **Not connected:** SCL, SDA, CEC and hot-plug detect. The FPGA can't read the monitor's
  EDID or tell whether one is plugged in.

## Pin order

The module numbers its 2x6 header with pin 12 across from pin 1 (GND on 5 and 8, 3.3 V on
6 and 7), so its pins 12-9 sit on the host's pins 7-10. Plugged straight into JD:

| ZedBoard | FPGA pin | Module | Signal | ZedBoard | FPGA pin | Module | Signal |
|---|---|---|---|---|---|---|---|
| JD1 | V7 | J1.1 | D2− (red) | JD7 | W6 | J1.12 | D2+ |
| JD2 | W7 | J1.2 | D1− (green) | JD8 | W5 | J1.11 | D1+ |
| JD3 | V5 | J1.3 | D0− (blue) | JD9 | U6 | J1.10 | D0+ |
| JD4 | V4 | J1.4 | CK− | JD10 | U5 | J1.9 | CK+ |

This is the same order as the Sipeed PMOD DVI's.

**Before plugging in the v1.0:** with the board unpowered, compare the names printed on it
with the table, and check with a multimeter that GND and 3V3 line up with JD5/JD11 and
JD6/JD12.

**P and N may be exchanged.** On [`iCESugar_usbhost`](../iCESugar_usbhost/README.md#pin-order)
every pair came out exchanged against its schematic, as if the rows were mirrored. **SW7**
inverts all four lanes, which is the same as exchanging the rows, so no rebuild is needed.
The bench shows what a mirrored module does with SW7 down: a monitor can still lock, but
the picture is a **negative** (the bars run black, blue, red, magenta, green, cyan, yellow,
white) and HSYNC is inverted, which some monitors may reject.

## Files

| File | Purpose |
|---|---|
| `hdl/hdmi_pmod_zedboard.sv` | Top: MMCM (25 and 125 MHz), raster, TMDS lanes, the SW7 exchange, LEDs |
| `hdl/hdmi_pmod_pattern.sv` | Test patterns, 8 bits a colour, one clock after the raster position |
| `syn/hdmi_pmod_zedboard.xdc` | ZedBoard pins: GCLK, switches, LEDs, the module on JD |
| `hvl/hdmi_pmod_zedboard_tb.sv` | Self-checking bench |
| `inc/iCESugar_hdmi_filelist.mk`, `Makefile` | Repository build entry point |

The file list also takes `tmds_encoder` and `dvi_serializer` from
[`display/dvi`](../../../display/dvi/README.md) and `vga_syn_counters` from `display/vga`.

## Building and running

```
make verilator_all    # simulation
make xilinx_bit       # Vivado: synthesis, place and route, timing gate, bitstream
make xilinx_program   # load the bitstream over JTAG
```

| Control | Function |
|---|---|
| SW1-SW0 | Pattern: `00` colour bars over a grey ramp, `01` gradient, `10` scrolling checkerboard, `11` bouncing square |
| SW2 | Freeze the animation |
| SW7 | Exchange P and N on all four pairs |

| LED | Meaning |
|---|---|
| LD0 | MMCM locked |
| LD1 | Toggles every 32 frames (about 0.54 s) |
| LD4 | Video timing running |
| LD7 | SW7 |

First run, all switches down: the bars should read white, yellow, cyan, green, magenta,
red, blue, black, left to right.

| Symptom | Try |
|---|---|
| No picture, or a negative | SW7 up. If that fixes it, exchange P and N in the XDC and record it here. |
| No picture either way | LD0 and LD4 on? Then the CK pair, another cable or another monitor. |
| Colours exchanged | Data pairs in another order than v1.1's: compare with the module's labels |
| Sparkles | Marginal signal: a shorter cable |

## Verification

- `make verilator_all`: a DVI receiver model aligns on the control tokens as a monitor
  does and rebuilds whole frames. 30 checks pass: timing, all four patterns pixel for
  pixel, the freeze, the clock channel, complementary pairs, and a mirrored module with
  SW7 down (negative picture) and up (correct). Run with Verilator 5.020 and
  `VERILATOR_USE_UVM=0`, because 5.020 can't parse the repository's UVM package.
- Four broken designs all fail it: SW7 not reaching the clock lane, the syncs exchanged,
  blue sent on red's lane, and SW2 ignored.
- Yosys 0.33 (through `sv2v`) synthesizes the Vivado path for 7-series with 8 ODDR cells
  and one MMCM. That is not a timing result.
- Not modelled: the coupling capacitors, signal levels, or a real monitor.
