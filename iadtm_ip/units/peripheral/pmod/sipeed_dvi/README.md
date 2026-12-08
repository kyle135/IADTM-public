# sipeed_dvi: Basys 2 640×480 Test Patterns over HDMI with a Sipeed PMOD DVI

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

A test design for the Digilent **Basys 2** (Spartan-3E) FPGA board that drives
an HDMI/DVI monitor through a Sipeed **PMOD DVI**. It sends 640 × 480 test
patterns at about 60 frames per second: colour bars, a gradient, a scrolling
checkerboard, or a bouncing square.

**This one is an experiment.** Each of the four signal pairs runs at
250 Mbit/s, through the Basys 2's protection resistors and jumper wires. The
simulation decodes a full frame correctly, as a monitor would, but whether a
real monitor locks on depends on the wiring. See [Will it work?](#will-it-work)

**On the ZedBoard it works.** A second top, `dvi_zedboard`, drives the same
patterns from the module plugged straight into the ZedBoard's JD. It was
**Hardware Verified** on 2026-12-05: the monitor locked on, and all four patterns
were correct. See [ZedBoard](#zedboard-hardware-verified).

## Pictures

| Front | Back (pin labels) |
| --- | --- |
| ![Sipeed PMOD DVI, front](doc/media/sipeed_pmod_dvi_front.jpg) | ![Sipeed PMOD DVI, back, with the pin labels](doc/media/sipeed_pmod_dvi_back.jpg) |

Photos: Sipeed wiki, MIT License. See [`doc/media/SOURCES.md`](doc/media/SOURCES.md).

## Files

| File | Purpose |
|---|---|
| `doc/media/` | Photos of the module, front and back (Sipeed wiki, MIT License; see `SOURCES.md`) |
| `hdl/dvi_demo.v` | Top module: clock manager, 640×480 timing, test patterns, three TMDS encoders, 10:1 serializers, DDR output cells |
| `syn/dvi_demo_basys2.ucf` | Basys 2 pin constraints: clock, switches, the module on JA and JB (fast slew), LEDs, 7-segment |
| `hdl/dvi_zedboard.sv` | ZedBoard top: MMCM (25 MHz pixel clock, 125 MHz bit clock), the same patterns, and the repository's DVI transmitter (`display/dvi`'s `dvi_tx`, `TECHNOLOGY="SERIES7"`) for timing, TMDS and ODDR outputs |
| `syn/dvi_zedboard.xdc` | ZedBoard pin constraints: GCLK, switches, LEDs, and each TMDS wire on JD (fast slew, 16 mA) |
| `inc/sipeed_dvi_filelist.mk`, `Makefile` | Repository build entry point: `make xilinx_ise_synth` for the Basys 2, and `make xilinx_bit` / `make xilinx_program` (Vivado) for the ZedBoard. The file list also pulls in `display/dvi`'s `dvi_tx`, `dvi_serializer` and `tmds_encoder`, and `display/vga`'s `vga_syn_counters`. |
| `README.md` | This file |

The TMDS encoder is the simulation-verified one from
[`display/dvi`](../../../display/dvi/README.md), not a copy.

## Hardware

- Digilent Basys 2 board
- Sipeed **PMOD DVI** (12-pin, HDMI connector)
- An HDMI cable and a monitor or TV that accepts 640 × 480 at 60 Hz (almost all
  do, as it's the basic VGA mode)
- **Eight female-to-female jumper wires of the same length**, as short as you
  have

## The module

The PMOD DVI is a passive board. It carries the FPGA's signals straight to the
HDMI connector, so the FPGA does all the work.

- **Signals:** DVI/HDMI video uses four **TMDS** pairs:
  - a clock pair (CK);
  - three data pairs: D2 red, D1 green, D0 blue.

  Each pair has a P and an N wire carrying opposite signals.
- **Drive:** Sipeed's own example drives the module with Gowin's `LVCMOS33D`,
  ordinary 3.3 V outputs with the N pin always the inverse of the P pin. This
  design does the same with the Basys 2's LVCMOS33 pins.
- **Labels:** the back of the board names each pin. **Each pair is split
  across the two rows:**

```
   D2N  D1N  D0N  CKN  GND  3V3
   D2P  D1P  D0P  CKP   ·    ·
```

- **Pads:** SCL, SDA, CEC and HPD are separate pads on the module (for EDID
  and hot-plug). They are not on the header, and this design doesn't use them.

## Wiring

The two rows go to two Basys 2 headers: the **N row to JA** and the **P row to
JB**. Because each pair is split across the rows, wire **both rows with jumper
wires of the same length**, rather than plugging one row straight in. That
keeps each P and N wire the same length.

```
             Sipeed PMOD DVI                        Basys 2
   ┌──────────────────────────────────┐
   │  D2N          ◄──────────────────┼──────────── JA1  (B2)  tmds_d_n[2]   (red)
   │  D1N          ◄──────────────────┼──────────── JA2  (A3)  tmds_d_n[1]   (green)
   │  D0N          ◄──────────────────┼──────────── JA3  (J3)  tmds_d_n[0]   (blue)
   │  CKN          ◄──────────────────┼──────────── JA4  (B5)  tmds_clk_n
   │  GND          ───────────────────┼──────────── JA5  GND
   │  3V3          ◄──────────────────┼──────────── JA6  3.3 V
   │                                  │
   │  D2P          ◄──────────────────┼──────────── JB1  (C6)  tmds_d_p[2]   (red)
   │  D1P          ◄──────────────────┼──────────── JB2  (B6)  tmds_d_p[1]   (green)
   │  D0P          ◄──────────────────┼──────────── JB3  (C5)  tmds_d_p[0]   (blue)
   │  CKP          ◄──────────────────┼──────────── JB4  (B7)  tmds_clk_p
   │  (unlabelled) not connected      │
   │  (unlabelled) not connected      │
   └──────────────────────────────────┘

   Labels as printed on the back. Both rows by equal-length jumper wires;
   twist each P wire with its N wire.
```

### Connection table

| Module label | Basys 2 | FPGA pin | Verilog signal |
|---|---|---|---|
| D2N | JA1 | **B2** | `tmds_d_n[2]` (red) |
| D1N | JA2 | **A3** | `tmds_d_n[1]` (green) |
| D0N | JA3 | **J3** | `tmds_d_n[0]` (blue) |
| CKN | JA4 | **B5** | `tmds_clk_n` |
| GND | JA5 | — | — |
| 3V3 | JA6 | — | — |
| D2P | JB1 | **C6** | `tmds_d_p[2]` (red) |
| D1P | JB2 | **B6** | `tmds_d_p[1]` (green) |
| D0P | JB3 | **C5** | `tmds_d_p[0]` (blue) |
| CKP | JB4 | **B7** | `tmds_clk_p` |

Leave the P row's two unlabelled pins unconnected.

Tips for 250 Mbit/s over jumper wires:
- **Twist each P wire with its N wire** (D2P with D2N, and so on). It helps a
  lot.
- **Keep the wires short**, and keep the pairs apart from each other.
- Wire with the Basys 2 unplugged.

## Will it work?

Things that work in its favour:
- Sipeed designed this module to be driven exactly this way, with 3.3 V
  pseudo-differential outputs.
- Each TMDS input in the monitor is terminated with 50 Ω to 3.3 V. The Basys 2's
  short-circuit protection resistors (Basys 2 reference manual, Figure 18) sit
  in series with that, which keeps the signal swing and the current down.
- 640 × 480 is the slowest standard mode.

Things that work against it:
- The jumper wires are unshielded and untwisted unless you twist them.
- Neither the protection resistors' value nor the module's circuit is
  documented, so the signal swing at the monitor is unknown.
- The P and N wires take different paths on the Basys 2.

Not every monitor accepts a 25.0 MHz pixel clock in place of the standard
25.175 MHz (59.5 Hz instead of 59.94 Hz), but nearly all do. HDMI sinks also
expect +5 V from the source on the HDMI connector. Whether the module provides
it from 3V3 isn't documented, and a few monitors won't wake up without it.

## Building and running

1. **From the repository:** `make xilinx_ise_synth` in this directory
   synthesizes the design for the XC3S100E-4CP132. It runs `sv2v` on the
   shared encoder.
2. **Full flow in ISE:** add `hdl/dvi_demo.v`, an `sv2v` conversion of
   `../../../display/dvi/hdl/tmds_encoder.sv` (with `function automatic`
   changed to `function`, as `tools.mk` does), and `syn/dvi_demo_basys2.ucf`.
   Set *FPGA Start-Up Clock* to *JTAG Clock*.
3. **Program:** `djtgcfg prog -d Basys2 -i 0 -f dvi_demo.bit`.
4. Connect the HDMI cable, then pick the monitor's HDMI input.

## Controls

| Control | Effect |
|---|---|
| SW1–SW0 | Pattern. `00` colour bars over a grey ramp, `01` gradient, `10` scrolling checkerboard, `11` bouncing square |
| SW2 | Freeze the animation |
| LD0 | Clock manager locked. It should be on. |
| LD7–LD4 | Frame counter (LD4 blinks about 4 times a second) |
| 7-segment | `dUI` and the pattern number |

Pattern `00` shows eight vertical bars across the screen, left to right: white,
yellow, cyan, green, magenta, red, blue, black. The bottom quarter is a ramp
from black to white.

## How the design works

- **Clocks:** the Basys 2's 50 MHz oscillator is on pin B8 (GCLK8). On the
  XC3S100E that pin can't reach a clock manager (DCM) directly, so it goes
  through a global buffer first. The DCM then makes:
  - a 25 MHz pixel clock;
  - a 125 MHz bit clock, and its inverse.
- **Video timing:** 800 × 525 pixel clocks per frame, 640 × 480 visible, with
  both sync pulses active low. These are the standard 640 × 480 timings, at
  59.5 Hz.
- **TMDS encoding:** three copies of `display/dvi`'s `tmds_encoder` turn each
  8-bit colour into a 10-bit TMDS word, keeping the line DC-balanced. During
  blanking, the blue channel carries HSYNC and VSYNC as control tokens, and
  red and green carry control token 00 (DVI 1.0, table 3-2).
- **Serializing:** in the 125 MHz domain, each 10-bit word is loaded into a
  shift register every fifth cycle and sent two bits per cycle, least
  significant bit first. The clock lane sends `1111100000` in every word. The
  two clocks come from the same DCM and are locked 1 : 5, so each pixel's word
  is taken exactly once.
- **DDR output cells:** each pin has an ODDR2 cell, which sends one bit while
  the 125 MHz clock is high and the next while it is low, for 250 Mbit/s. On
  the Spartan-3E, the ODDR2 "C0" alignment option only works with differential
  I/O standards. These cells therefore use `NONE`, and the second bit is
  re-registered on the inverted clock so it is still valid when the cell
  samples it. Each N pin's cell gets the inverted bits.

## Troubleshooting

| Symptom | Likely cause |
|---|---|
| LD0 off | The DCM hasn't locked. Reprogram the board. |
| Monitor says "no signal" | The CK pair isn't reaching the monitor, or the wires are too long. Shorten and twist them. Check that CKP is on JB4 and CKN on JA4. Try another monitor or cable. |
| Picture with sparkles or flicker | Marginal signal. Shorten and twist the wires, and keep the pairs apart. |
| Colours wrong (for example red and blue swapped) | Data pairs swapped. Check D2/D1/D0 against the table. |
| One colour missing or noisy | That colour's P or N wire |
| Monitor wakes up only sometimes | It may want +5 V on the HDMI connector, which this setup may not provide |

## ZedBoard (Hardware Verified)

`hdl/dvi_zedboard.sv` with `syn/dvi_zedboard.xdc`, for the Avnet/Digilent
ZedBoard (XC7Z020). The module plugs straight into **JD**, with no jumpers.
Nothing else is used: JA (where the PmodSD usually sits) is not driven.

- **Clocks:** an MMCM turns the 100 MHz GCLK into 25 MHz (pixel) and 125 MHz
  (bit).
- **Transmitter:** the repository's `dvi_tx` (`display/dvi`) with
  `TECHNOLOGY="SERIES7"`. It runs the 640 × 480 timing and hands the pixel
  position to the pattern logic here, which returns the colour one clock later
  (`PIXEL_LATENCY` 1). It TMDS-encodes it and sends each lane two bits per
  125 MHz cycle through ODDR cells (`SAME_EDGE`), LSB first, so 250 Mbit/s per
  pair. Each pair is driven pseudo-differentially: two LVCMOS33 outputs, P and
  N each from its own ODDR.
- **Build:** `make xilinx_bit`, then `make xilinx_program`. With Vivado 2024.2
  the `dvi_tx` version uses 386 LUTs and 8 ODDR cells, and meets timing with
  3.28 ns of setup slack and 0.167 ns of hold slack.
- **Pins:** the module's silkscreen order, JD1–JD4 carrying D2N, D1N, D0N, CKN
  and JD7–JD10 carrying D2P, D1P, D0P, CKP. The first version of this top found
  it by letting SW7–SW5 pick one of eight layouts; layout 0 (the silkscreen) was
  the right one, so the XDC now names each wire and the switches are gone.
- **Controls:** SW1–SW0 choose the pattern and SW2 freezes the animation, as on
  the Basys 2.
- **LEDs:** LD0 MMCM locked; LD1 heartbeat (toggles every 32 frames); LD4 video
  timing running.

**Result (2026-12-05):** all switches down, cable to an HDMI monitor. The
monitor locked on at 640 × 480. The colour bars came out white, yellow, cyan,
green, magenta, red, blue, black, with the grey ramp below. The gradient, the
scrolling checkerboard and the bouncing square were all correct, and SW2 froze
the animation.

**Result on `dvi_tx` (2026-12-05):** after the top was rebuilt on
`display/dvi`'s `dvi_tx`, the same check passed: the monitor locked on, and the
colour bars and all four patterns were correct.

## Notes

- The pin numbers in `syn/dvi_demo_basys2.ucf` match the repository's Basys 2
  constraints,
  [`basys2.ucf`](../../../../../iadtm_fpga/xilinx/basys2_xc3s100e/basys2.ucf).
  The TMDS pins are LVCMOS33 with fast slew.
- Sources:
  - the PMOD_DVI photos and wiki entry in
    [sipeed/sipeed_wiki](https://github.com/sipeed/sipeed_wiki);
  - `hdmi/svo/src/hdmi.cst` and `svo_hdmi.v` in
    [sipeed/TangPrimer-25K-example](https://github.com/sipeed/TangPrimer-25K-example),
    which show the `LVCMOS33D` drive;
  - the Basys 2 reference manual in `iadtm_fpga/xilinx/basys2_xc3s100e/doc/`,
    for the Pmod protection resistors;
  - Xilinx's XC3S100E-CP132 package file (`partgen`), for B8 = GCLK8.
- On 2026-11-15 the full ISE flow placed and routed the design in 352 of 960
  slices with 8 ODDR2 cells and one DCM. All constraints were met:
  - pixel clock: 27.1 ns against 40 ns;
  - 125 MHz serializer: 5.2 ns against 8 ns;
  - inverted-clock stage: 4.6 ns against 8 ns.
- A scratch Verilator simulation (with simple models of DCM_SP, BUFG and
  ODDR2) acts as the monitor:
  - It samples the four lanes at 250 Mbit/s, aligns words on the clock lane,
    and decodes the TMDS control tokens and pixel data.
  - It checked one full frame: 480 lines of 640 pixels, every pixel matching
    pattern `00`, and 1,013 lines exactly 800 pixel clocks long.
  - Control tokens and syncs were correct, and every N pin was the inverse of
    its P pin.

  The bench is not checked in.
- The Basys 2 design has not been tested on hardware. The ZedBoard top has
  (see [ZedBoard](#zedboard-hardware-verified)).

## Simulation

`hvl/dvi_demo_tb.sv` (`make verilator_all`, passes in Verilator 5.48) runs `dvi_demo` with behavioural Spartan-3E primitives (`hvl/dvi_demo_prims.sv`: DCM_SP, BUFG, ODDR2) and a DVI receiver model that decodes the TMDS pairs: complementary pairs, the clock channel, DC balance within each data period, 800 x 525 timing with 640 x 480 active, and all four patterns pixel for pixel.
