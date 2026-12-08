# sipeed_dtx2: Two-Digit Display with a Sipeed PMOD-DTx2 (Basys 2, ZedBoard)

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

Test designs that drive a Sipeed **PMOD-DTx2**, a two-digit 7-segment display
module: `dtx2_demo` for the Digilent **Basys 2** (Spartan-3E) and `dtx2_zedboard`
for the Avnet/Digilent **ZedBoard** (Zynq-7000), which shares its digit multiplexer,
`dtx2_mux`, with other designs ([`sipeed_btn4`](../sipeed_btn4/README.md)). The
Basys 2 design is described first. It shows the
switches in hex, a decimal counter, a segment-by-segment wiring check, or
"88". The Basys 2's own display shows a copy, so you can compare the two.

## Pictures

| Front | Back (pin labels) |
| --- | --- |
| ![Sipeed PMOD-DTx2, front](doc/media/sipeed_pmod_dtx2_front.jpg) | ![Sipeed PMOD-DTx2, back, with the pin labels](doc/media/sipeed_pmod_dtx2_back.jpg) |

Photos: Sipeed wiki, MIT License. See [`doc/media/SOURCES.md`](doc/media/SOURCES.md).

## Files

| File | Purpose |
|---|---|
| `doc/media/` | Photos of the module, front and back (Sipeed wiki, MIT License; see `SOURCES.md`) |
| `hdl/dtx2_demo.v` | Basys 2 top: mode button, digit multiplexing, glyphs, board display |
| `hdl/dtx2_mux.sv` | Reusable digit multiplexer (SEL switching, blanking, hold-one-digit) |
| `hdl/dtx2_zedboard.sv` | ZedBoard top: raw pin mode, hex, count, segment walk, "88" |
| `syn/dtx2_zedboard.xdc` | ZedBoard pin constraints, module on JA (pin order found on the board) |
| `syn/dtx2_demo_basys2.ucf` | Basys 2 pin constraints: clock, BTN0, switches, the module on JA and JB, LEDs, 7-segment |
| `inc/sipeed_dtx2_filelist.mk`, `Makefile` | Repository build entry point (`make xilinx_ise_synth`) |
| `README.md` | This file |

## Hardware

- Digilent Basys 2 board
- Sipeed **PMOD-DTx2** (12-pin, two digits)
- **Six female-to-female jumper wires** for the second row

## The module

From the module's silkscreen and Sipeed's `pmod_digitalTube-2bit` example:

- **Common anode:** a segment lights when its pin is driven **low**, the same
  as the Basys 2's own display.
- **Shared segment lines:** both digits use the same seven lines, A to G.
  There is no decimal-point line on the header.
- **SEL** picks the digit: **high lights the left (tens) digit**, low lights
  the right one. To show two different digits, the FPGA switches SEL back and
  forth and changes the segments to match. This is called multiplexing.
- **Labels:** the back of the board names every pin. **On the ZedBoard the
  pins did not follow these labels** (see [ZedBoard](#zedboard)); map the pins on
  your board before trusting them. Read from the signal
  end, the two rows are:

```
   G   D   A   SEL  GND  3V3
   F   E   B   C    GND  3V3
```

Segment positions, as printed on the back of the board:

```
     A
   F   B
     G
   E   C
     D
```

## Wiring

This design uses the same arrangement as the other 12-pin modules:

- **Row "G D A SEL GND 3V3"** → **JA**. Plug it straight in, with G on JA1,
  GND on JA5, and 3V3 on JA6.
- **Row "F E B C GND 3V3"** → **JB**, through jumper wires.

```
          Sipeed PMOD-DTx2                    Basys 2
   ┌────────────────────────────┐
   │  G      ◄──────────────────┼──────────── JA1  (B2)  dt_seg[6]
   │  D      ◄──────────────────┼──────────── JA2  (A3)  dt_seg[3]
   │  A      ◄──────────────────┼──────────── JA3  (J3)  dt_seg[0]
   │  SEL    ◄──────────────────┼──────────── JA4  (B5)  dt_sel
   │  GND    ───────────────────┼──────────── JA5  GND
   │  3V3    ◄──────────────────┼──────────── JA6  3.3 V
   │                            │
   │  F      ◄──────────────────┼──────────── JB1  (C6)  dt_seg[5]
   │  E      ◄──────────────────┼──────────── JB2  (B6)  dt_seg[4]
   │  B      ◄──────────────────┼──────────── JB3  (C5)  dt_seg[1]
   │  C      ◄──────────────────┼──────────── JB4  (B7)  dt_seg[2]
   │  GND    ───────────────────┼──────────── JB5  GND
   │  3V3    ◄──────────────────┼──────────── JB6  3.3 V
   └────────────────────────────┘

   Labels as printed on the back. Row G D A SEL plugs straight into JA;
   row F E B C to JB with jumper wires. Segments light when driven low.
```

### Connection table

| Module label | Basys 2 | FPGA pin | Verilog signal |
|---|---|---|---|
| G | JA1 | **B2** | `dt_seg[6]` |
| D | JA2 | **A3** | `dt_seg[3]` |
| A | JA3 | **J3** | `dt_seg[0]` |
| SEL | JA4 | **B5** | `dt_sel` |
| GND | JA5 | — | — |
| 3V3 | JA6 | — | — |
| F | JB1 | **C6** | `dt_seg[5]` |
| E | JB2 | **B6** | `dt_seg[4]` |
| B | JB3 | **C5** | `dt_seg[1]` |
| C | JB4 | **B7** | `dt_seg[2]` |
| GND | JB5 | — | — |
| 3V3 | JB6 | — | — |

Wire with the Basys 2 unplugged. The [Pmod DA4](../digilent_da4_wavegen/README.md)
on JC can stay plugged in.

## Building and running

1. **From the repository:** `make xilinx_ise_synth` in this directory
   synthesizes the design for the XC3S100E-4CP132.
2. **Full flow in ISE:** add `hdl/dtx2_demo.v` and `syn/dtx2_demo_basys2.ucf`
   to an XC3S100E (or XC3S250E) CP132 project, and set *FPGA Start-Up Clock*
   to *JTAG Clock*.
3. **Program:** `djtgcfg prog -d Basys2 -i 0 -f dtx2_demo.bit`.

## Controls

Press **BTN0** to step through the modes. The Basys 2's display shows the mode
on its left two digits, and a copy of what the module should show on its right
two digits.

| Board display | Mode | Module shows |
|---|---|---|
| `HE` | Hex (starts here) | SW7–SW4 as the left hex digit, SW3–SW0 as the right |
| `dC` | Decimal count | 00 to 99, four steps a second |
| `SG` | Segment walk | Segments A, B, C, D, E, F, G one at a time on both digits, four steps a second |
| `AL` | All on | `88` |

LD7–LD0 mirror the switches.

| Button | While held |
|---|---|
| BTN1 | Left digit only: SEL held at the left level, no switching |
| BTN2 | Right digit only |

Use BTN1 and BTN2 to check the SEL line on its own.

Use **SG** to check the wiring. Each step should light the segment named in
the diagram above. A segment that lights out of turn, or never lights, has its
wire in the wrong place.

## How the design works

- **Multiplexing:** every 2 ms the design switches SEL to the other digit and
  puts that digit's segment pattern on A–G. Each digit is lit half the time,
  250 times a second, which looks steady.
- **Blanking:** for the first 10 µs after each switch, all segments are held
  off. This stops a faint copy of one digit from appearing on the other.
- **Glyphs:** the same hex-to-segment table drives the module and the Basys 2
  display, because both are common anode and both have A on bit 0.
- **Mode button:** BTN0 is sampled every 10 ms, which debounces it.

## ZedBoard

`dtx2_zedboard` runs at 100 MHz on the ZedBoard with the module plugged straight
into **JA** (both rows; the ZedBoard's Pmod headers are 2 x 6).

```
make xilinx_bit       # Vivado: synthesis, place and route, timing gate, bitstream
make xilinx_program   # load .xilinx_impl/dtx2_zedboard/dtx2_zedboard.bit over JTAG (J17)
```

### Pin order (found on the board)

The silkscreen order gave a scrambled display. In the design's raw mode each
switch drives one pin, and the pins were mapped one at a time (2026-12-04):

| ZedBoard | JA1 | JA2 | JA3 | JA4 | JA7 | JA8 | JA9 | JA10 |
|---|---|---|---|---|---|---|---|---|
| Module signal | C | B | E | F | G | A | D | SEL |

**SEL high lights the left digit** (`dtx2_mux` `SEL_LEFT = 1`), as in Sipeed's
Tang example ("SEL high = tens digit"). This was first recorded the other way
round; the key and SD tests, which put a letter on one digit, showed it. Both digits light from JA
(brightness not compared).

### Controls

BTNU steps the mode; LD7-LD5 show the mode number. BTNC resets to mode 0.

| Mode | Module shows |
|---|---|
| 0 raw | No multiplexing: SW7 sets the SEL pin's level (up = left digit), SW6-SW0 drive G-A (up = on) |
| 1 hex | SW7-SW4 on the left digit, SW3-SW0 on the right |
| 2 count | 00 to 99, four steps a second |
| 3 walk | Segments A to G one at a time on both digits |
| 4 all on | `88` |

BTNL / BTNR held: left / right digit only (modes 1-4). LD4-LD0 mirror SW4-SW0.

### Result

**Hardware Verified (🔌), 2026-12-04** on the ZedBoard (XC7Z020-1CLG484C, Vivado
2024.2, timing met at 100 MHz): with the pin order above, raw mode lights each
segment and digit as expected and the multiplexed modes display correctly on both
digits.

## Troubleshooting

| Symptom | Likely cause |
|---|---|
| Digits swapped (e.g. `C3` instead of `3C`) | SEL polarity is the other way on your module. Set `SEL_LEFT` to `1'b0` in `dtx2_demo.v`. |
| Only the right digit lights, and it shows both digits' segments merged | SEL is stuck low at the module. Check the SEL pin's contact in JA4. |
| Only the right digit lights, with its own digit; BTN1 leaves the left digit dark or faint | SEL switches, but the left digit doesn't get enough current through the Basys 2's series protection resistor on JA4 |
| A segment lights out of turn in `SG` | Two segment wires swapped. Compare with the connection table. |
| Every segment lit, or none | The module plugged in backwards: 3V3 must be on JA6 and JB6 |

## Notes

- The pin numbers in `syn/dtx2_demo_basys2.ucf` match the repository's Basys 2
  constraints,
  [`basys2.ucf`](../../../../../iadtm_fpga/xilinx/basys2_xc3s100e/basys2.ucf),
  and every pin is set to LVCMOS33.
- Sources: the PMOD_DTx2 photos in the Sipeed wiki
  ([sipeed/sipeed_wiki](https://github.com/sipeed/sipeed_wiki),
  `docs/hardware/zh/tang/tang-PMOD/assets/PMOD_DTx2_*.jpg`) and the
  `pmod_digitalTube-2bit` example in
  [sipeed/TangPrimer-25K-example](https://github.com/sipeed/TangPrimer-25K-example).
  The example's `driver_DigitalTube.v` gives the active-low A–G encoding and
  "SEL high = tens digit". Its pin file agrees with the silkscreen's row
  pairing.
- On 2026-11-14 the full ISE flow placed and routed the design in 127 of 960
  slices, with a worst path of 9.0 ns against the 20 ns clock constraint.
- A scratch Verilator simulation checked:
  - SEL toggling, and the 10 µs blanking at every switch;
  - the hex glyphs on the correct digits;
  - the segment walk;
  - the all-on mode.

  The bench is not checked in.
- **Hardware, 2026-11-15 (⚠️ Partial):** on the Basys 2, only the right digit
  lights, and the left stays dark even while BTN1 holds SEL high. The module has
  one transistor (Sipeed's photo), so it most likely switches the right digit
  through it and powers the left digit straight from the SEL pin. Every Basys 2
  Pmod pin has a series protection resistor, which limits that current.
  *Later finding (2026-12-04):* on the ZedBoard the module's pins did not follow
  the silkscreen; with the right pins, both digits light there. The Basys 2 result is more likely the same pin-order mistake than a
  current limit. `syn/dtx2_demo_basys2.ucf` is unchanged until the module is
  re-mapped on the Basys 2 (raw-mode style), since which row plugs straight in
  there depends on how it was wired.

## Simulation

`hvl/dtx2_demo_tb.sv` (`make verilator_all`, passes in Verilator 5.48) checks the multiplexing (100,000 clocks per digit, 500 blank), SEL_LEFT, the four modes, the BTN1/BTN2 holds and the board display, and `dtx2_mux` on its own.
