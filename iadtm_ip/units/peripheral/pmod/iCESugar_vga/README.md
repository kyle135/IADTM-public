# iCESugar_vga: ZedBoard VGA Test with the iCESugar PMOD-VGA

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

A test design for the Avnet/Digilent **ZedBoard** (Zynq-7000) that drives a
MuseLab/iCESugar **PMOD-VGA v1.1** (also sold under other names, such as FireChip's
"PMOD-VGA Expansion Board"): 640 x 480 at 60 Hz test patterns, 4 bits a colour (4096
colours). The same picture goes to the ZedBoard's own VGA port, so the module can be
compared with a known-good output on the same monitor.

**Status: simulated, not yet built with Vivado or run on the board.** The bench passes and
Yosys synthesises the design (see [Verification](#verification)). The pin order comes
from the module's schematic; see [Pin order](#pin-order) for how to check it.

## The module

The module is passive apart from two **74HCT245** buffers (U1: red and blue, U2: green,
HS and VS). Each colour goes through an R-2R ladder (270 Ω / 536 Ω) to the DE-15
connector. It takes **two** 2x6 Pmods:

| Module header | Signals | ZedBoard header |
|---|---|---|
| J2 | R0-R3, B0-B3 | JA |
| J3 | G0-G3, HS, VS | JB |

The buffers run from the Pmod's 3.3 V. A 74HCT245 is specified for 4.5-5.5 V, so at 3.3 V
it is outside its datasheet; the QMTECH EP4CGX150 carrier (`iadtm_fpga/altera/...`) uses
the module the same way.

## Files

| File | Purpose |
|---|---|
| `hdl/vga_pmod_zedboard.sv` | Top: MMCM (25 MHz), raster timing, PMOD and on-board VGA outputs, LEDs |
| `hdl/vga_pmod_pattern.sv` | Test patterns, 4:4:4, registered one clock after the raster position |
| `../../../display/vga/hdl/vga_syn_counters.sv` | 640 x 480 raster timing (from the file list; not copied) |
| `syn/vga_pmod_zedboard.xdc` | ZedBoard pins: GCLK, BTNC, switches, LEDs, the module on JA/JB, the VGA port |
| `hvl/vga_pmod_zedboard_tb.sv` | Self-checking bench (`make verilator_all`) |
| `inc/iCESugar_vga_filelist.mk`, `Makefile` | Repository build entry point |
| `README.md` | This file |

## Hardware

- Avnet/Digilent ZedBoard, JTAG over micro-USB J17
- PMOD-VGA v1.1 with **J2 in JA** and **J3 in JB**. If the module's two headers do not
  line up with JA and JB, use two Pmod extension cables; the wiring stays pin for pin.
- A VGA monitor; optionally a second cable on the ZedBoard's VGA port

## Building and running

```
make xilinx_bit       # Vivado: synthesis, place and route, timing gate, bitstream
make xilinx_program   # load the bitstream over JTAG
```

| Control | Function |
|---|---|
| SW1-SW0 | Pattern: `00` colour bars over a grey ramp, `01` checkerboard with a red border, `10` red/green/blue/grey ramps, `11` solid colour |
| SW4-SW2 | Solid colour {B, G, R}, each fully on or off |
| SW5 | Reverse the bit order on the PMOD only (bit 0 becomes the MSB) |
| BTNC | Reset |
| LD0 | MMCM locked |
| LD1 | Heartbeat (toggles every 32 frames, about 0.54 s) |
| LD2 | PMOD bit order reversed (SW5) |
| LD5-LD4 | Pattern |

## How the design works

```
 GCLK 100 MHz ──► MMCM ──► 25 MHz pixel clock
                              │
          vga_syn_counters (800 x 525, syncs active low)
               │ h, v, active               │ HS, VS
          vga_pmod_pattern (registered)  1 register (align)
               │ R, G, B [3:0]              │
               ├──► SW5 bit reversal ──► IOB registers ──► JA / JB ──► PMOD-VGA
               └──────────────────────► IOB registers ──► ZedBoard VGA port
```

The 25 MHz pixel clock is 0.7 % under the 25.175 MHz nominal; monitors lock to it (the
ZedBoard board shell uses the same clock). Colour and syncs leave from IOB registers on
the same clock edge, so they stay aligned at both connectors.

## Pin order

The module numbers each 2x6 header with pin 12 across from pin 1 (GND on 5 and 8, 3.3 V
on 6 and 7), so its pins 12-9 sit on the host's pins 7-10. From the schematic:

| ZedBoard pin | Module pin | Signal | ZedBoard pin | Module pin | Signal |
|---|---|---|---|---|---|
| JA1 | J2.1 | R0 | JA7 | J2.12 | B0 |
| JA2 | J2.2 | R1 | JA8 | J2.11 | B1 |
| JA3 | J2.3 | R2 | JA9 | J2.10 | B2 |
| JA4 | J2.4 | R3 | JA10 | J2.9 | B3 |
| JB1 | J3.1 | G0 | JB7 | J3.12 | HS |
| JB2 | J3.2 | G1 | JB8 | J3.11 | VS |
| JB3 | J3.3 | G2 | JB9 | J3.10 | not connected |
| JB4 | J3.4 | G3 | JB10 | J3.9 | not connected |

The design takes bit 3 as each colour's MSB. The schematic does not make plain which
end of the ladder is the MSB, so check it on the board:

1. Set SW1-SW0 to `10`. Each of the four bands (red, green, blue, grey) should brighten
   step by step from left to right in 16 steps.
2. If a band brightens unevenly, flip SW5. If that fixes it, the ladder's MSB is bit 0:
   swap the bit order in the XDC and record it here.
3. A band in the wrong colour means swapped headers or a swapped pair of signals.

## Verification

`hvl/vga_pmod_zedboard_tb.sv` (`make verilator_all`, passes in Verilator 5.48, and in 5.052 on 2026-12-22: 26 checks, 30 frames) measures the 640x480 timing from HS and VS alone (800 x 525, HS 96 clocks, VS 2 lines, active window 144 clocks and 35 lines after the sync edges), checks all four patterns and the eight solid colours pixel for pixel, that the Pmod pins equal the VGA pins and that SW5 reverses only the Pmod bits, the LEDs and BTNC. It uses the divide-by-four clock that stands in for the MMCM outside Vivado, so the MMCM is not simulated.

Yosys 0.72 `synth_xilinx` (2026-12-22, with `XILINX_VIVADO` defined, so with the MMCM) maps the design with no latches and no `check` problems: 88 flip-flops, 116 LUTs, 8 CARRY4, 1 MMCM. That is synthesis only: no placement, routing or timing. The XDC's 46 pin sites match Digilent's `Zedboard-Master.xdc`.

Outside Vivado the divide-by-four stands in for the MMCM, and `make librelane` lays that version out on sky130 (LibreLane 3.0.5, OpenROAD 26Q2-1164, 2026-12-25). The older OpenROAD of 2026-02-17 crashed in clock tree synthesis there. The pixel clock gets its own tree (87 registers) and is timed at 50 MHz, twice its real rate, since the runner gives every divided clock half its source's rate. Worst setup slack: +5.61 ns typical, +3.77 ns slow, both on outputs. Worst hold slack: +0.004 ns, at the slow corner, on an input; +0.11 ns between registers. Routing, antenna, DRC and LVS are clean. The board does not use this layout.

Open: the Vivado build (`make xilinx_bit`: timing, IOB packing, bitstream) and the board, including which end of the module's ladder is the MSB.
