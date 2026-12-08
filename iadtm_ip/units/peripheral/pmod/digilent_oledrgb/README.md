# digilent_oledrgb: Basys 2 Test Patterns on a Pmod OLEDrgb

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

A test design for the Digilent **Basys 2** (Spartan-3E) FPGA board that drives
a Digilent **Pmod OLEDrgb**: a 96 × 64 pixel, 16-bit colour OLED display with
a Solomon Systech **SSD1331** controller. It powers the module up in the order
Digilent's driver uses, then streams full frames of test patterns over SPI at
about 49 frames per second.

Every pixel is computed from its position as it is sent, so the design needs
no frame buffer. That matters on the Basys 2's XC3S100E: one 96 × 64 × 16-bit
frame is 12 KB, and the whole chip has 8 KB of block RAM.

## Files

| File | Purpose |
|---|---|
| `hdl/oledrgb_demo.v` | Top module: power sequencer, command ROM, SPI byte writer, pattern generator, frame-rate counter, 7-segment |
| `syn/oledrgb_demo_basys2.ucf` | Basys 2 pin constraints: clock, BTN0, switches, the OLED on JA and JB, LEDs, 7-segment |
| `inc/digilent_oledrgb_filelist.mk`, `Makefile` | Repository build entry point (`make xilinx_ise_synth`) |
| `README.md` | This file |

## Hardware

- Digilent Basys 2 board
- Digilent **Pmod OLEDrgb**
- **Eight female-to-female jumper wires** for the bottom row, or Digilent's
  2×6-pin to dual 6-pin Pmod splitter cable

## Wiring

The Pmod OLEDrgb has a **12-pin (2 × 6) connector**, but every Basys 2 Pmod
header is a single row of 6 pins. The module's two rows therefore go to two
headers:

- **Top row** (module pins 1–6) → **JA**. These pins line up one for one, so
  this row can plug straight into JA, with pin 1 on JA1.
- **Bottom row** (module pins 7–12) → **JB**, through jumper wires:
  pin 7 to JB1, pin 8 to JB2, pin 9 to JB3, pin 10 to JB4, pin 11 to JB5 (GND),
  pin 12 to JB6 (3.3 V).

If the module is plugged into JA with its bottom row hanging free, the display
stays dark. PMODEN and VCCEN, which switch its supplies on, sit on the bottom
row.

```
            Pmod OLEDrgb J1                                   Basys 2
   ┌──────────────────────────────┐
   │  1 CS     ◄──────────────────┼──────────── JA1  (B2)  oled_cs_n
   │  2 MOSI   ◄──────────────────┼──────────── JA2  (A3)  oled_mosi
   │  3 NC                        ┼──────────── JA3  (J3)  unused
   │  4 SCK    ◄──────────────────┼──────────── JA4  (B5)  oled_sck
   │  5 GND    ───────────────────┼──────────── JA5  GND
   │  6 VCC    ◄──────────────────┼──────────── JA6  3.3 V
   │                              │
   │  7 D/C    ◄──────────────────┼──────────── JB1  (C6)  oled_dc
   │  8 RES    ◄──────────────────┼──────────── JB2  (B6)  oled_res_n
   │  9 VCCEN  ◄──────────────────┼──────────── JB3  (C5)  oled_vccen
   │ 10 PMODEN ◄──────────────────┼──────────── JB4  (B7)  oled_pmoden
   │ 11 GND    ───────────────────┼──────────── JB5  GND
   │ 12 VCC    ◄──────────────────┼──────────── JB6  3.3 V
   └──────────────────────────────┘
```

### Connection table

| Module pin | Signal | Basys 2 | FPGA pin | Verilog signal |
|---|---|---|---|---|
| 1 | CS (chip select, active low) | JA1 | **B2** | `oled_cs_n` |
| 2 | MOSI (serial data in) | JA2 | **A3** | `oled_mosi` |
| 3 | NC | JA3 | J3 | — |
| 4 | SCK (serial clock) | JA4 | **B5** | `oled_sck` |
| 5 | GND | JA5 | — | — |
| 6 | VCC | JA6 (3.3 V) | — | — |
| 7 | D/C (0 = command, 1 = pixel data) | JB1 | **C6** | `oled_dc` |
| 8 | RES (reset, active low) | JB2 | **B6** | `oled_res_n` |
| 9 | VCCEN (panel supply enable) | JB3 | **C5** | `oled_vccen` |
| 10 | PMODEN (logic supply enable) | JB4 | **B7** | `oled_pmoden` |
| 11 | GND | JB5 | — | — |
| 12 | VCC | JB6 (3.3 V) | — | — |

> **Sharing headers:** the DA3 function generator uses JB. Only one of them can
> be wired at a time unless you move one to a free header and edit its `.ucf`.

## Notes on safety

- Everything is 3.3 V logic, powered from the Basys 2's Pmod supply.
- The module makes its own OLED panel supply (about 13 V) from 3.3 V. That
  supply only reaches the panel connector, never the Pmod pins.
- Wire the bottom row with the Basys 2 unplugged. A loose jumper on a live
  board can short 3.3 V to ground.
- An all-white screen at full brightness draws the most current. The Basys 2
  is powered over USB, so if it browns out (the display flickers or the FPGA
  resets), raise a couple of SW6–SW3 to dim it, or plug the board into a
  powered hub.

## Building and running

1. **From the repository:** `make xilinx_ise_synth` in this directory
   synthesizes the design for the XC3S100E-4CP132.
2. **Full flow in ISE:** create a project for your Basys 2's FPGA (XC3S100E
   or XC3S250E, CP132 package), then add `hdl/oledrgb_demo.v` and
   `syn/oledrgb_demo_basys2.ucf`. In *Generate Programming File → Properties →
   Startup Options*, set **FPGA Start-Up Clock** to **JTAG Clock**.
3. **Program** the `.bit` file with Digilent Adept, or with
   `djtgcfg prog -d Basys2 -i 0 -f oledrgb_demo.bit`.

The design powers the display up as soon as the FPGA is configured. If the
module was wired after programming, press and release **BTN0** to run the
power-up sequence again.

## Controls

### Pattern: SW1–SW0

| SW1 SW0 | Pattern | What to look for |
|---|---|---|
| 0 0 | Colour bars over a grey ramp | Eight bars, left to right: white, yellow, cyan, green, magenta, red, blue, black. Below them, a ramp from black to white. |
| 0 1 | Gradient | Red increases left to right, green increases top to bottom, and blue pulses up and down about once a second. |
| 1 0 | Scrolling checkerboard | 8 × 8 white and dark blue squares moving diagonally |
| 1 1 | Bouncing square | A 12 × 12 square that changes colour each time it hits an edge |

### Other switches and buttons

| Control | Effect |
|---|---|
| SW2 | Freeze the animation |
| SW6–SW3 | Brightness. All down is full brightness (master current 16/16), and each step up takes away 1/16, so all up is 1/16. The change shows on the next frame. |
| SW7 | Slow SCK: 1.25 MHz instead of 5 MHz, for long jumper wires (about 13 frames/s) |
| BTN0 | Hold to power the display down. Release to power it up and initialise it again. |

### Indicators

| Indicator | Meaning |
|---|---|
| 7-segment | While streaming: pattern number on the left and frames per second on the right, e.g. `0 49`. `OFF` while powered down. `----` during the power-up and power-down sequences. |
| LD0 | PMODEN (module logic supply on) |
| LD1 | RES released |
| LD2 | VCCEN (panel supply on) |
| LD3 | Streaming frames |
| LD7–LD4 | Frame counter, so LD4 blinks about 3 times a second |

The display sends nothing back to the FPGA, so the LEDs and the frame rate show
what the FPGA is sending. They look the same whether or not the module is
connected.

## How the design works

```
         ┌──────────────────────────── oledrgb_demo ───────────────────────────┐
 BTN0 ──►│ power sequencer ──────────────────────────────────────────────────── │──► PMODEN, VCCEN, RES
         │       │ command bytes (ROM, 54 entries)                             │
         │       ▼                                                             │
         │ SPI byte writer (mode 0, MSB first, 5 MHz SCK) ──────────────────────│──► CS, SCK, MOSI, D/C
         │       ▲ pixel bytes, high byte first                                │
         │ pattern generator (x, y, animation) ◄── SW1..0, SW2                 │
         └─────────────────────────────────────────────────────────────────────┘
```

### Power-up and power-down

The order and delays follow `OLEDrgb_DevInit` and `OLEDrgb_DevTerm` in
Digilent's PmodOLEDrgb driver (vivado-library,
`ip/Pmods/pmodOLEDrgb_v1_0/drivers`):

| Step | Action | Then wait |
|---|---|---|
| 1 | PMODEN high (3.3 V logic supply on) | 20 ms |
| 2 | RES low | 1 ms |
| 3 | RES high | 2 ms |
| 4 | Send 39 command bytes: unlock (`FD 12`), display off (`AE`), remap `A0 72`, start line, offset, normal display, 64-line multiplex, external VCC (`AD 8E`), power save off, phase length, clock divide, pre-charge speeds and voltage, VCOMH, master current (`87 06`, replaced every frame, see below), contrast A/B/C, scrolling off | — |
| 5 | Clear the whole window: `25 00 00 5F 3F` | 5 ms |
| 6 | VCCEN high (panel supply on) | 25 ms |
| 7 | Display on: `AF` | 100 ms |

Power-down, when BTN0 is held at the end of a frame: display off (`AE`),
VCCEN low, wait 400 ms, then PMODEN low.

### Streaming frames

Each frame sets the drawing window to columns 0–95 and rows 0–63
(`15 00 5F 75 00 3F`, D/C low). It then sets the master current from the
switches (`87`, then 15 minus SW6–SW3). After that it sends 6,144 pixels as 12,288 data
bytes (D/C high), left to right and top to bottom. CS stays low for the whole
frame and goes high for 1 µs between frames.

Each pixel is 16 bits in the RGB565 format that Digilent's driver uses with
remap setting `0x72`, high byte first:

```
   bit 15      11 10         5 4        0
       R R R R R  G G G G G G  B B B B B
```

### SPI timing

The SSD1331 samples MOSI on the rising edge of SCK (SPI mode 0, the default
in Digilent's driver) and reads D/C with the eighth bit of each byte. The
writer puts each bit on MOSI while SCK is low, giving 100 ns of setup and
100 ns of hold at 5 MHz. A frame is 12,296 bytes at 83 clocks each, which is
20.2 ms, or about 49 frames per second.

## Troubleshooting

| Symptom | Likely cause |
|---|---|
| Display dim | SW6–SW3 up. Put them all down for full brightness. |
| Display dark, 7-segment shows `0 49` | Bottom row not wired. PMODEN and VCCEN never reach the module. Check JB1–JB6. |
| Display dark, then works after BTN0 | Module was connected after the FPGA was programmed |
| Random coloured noise or shifted image | SCK or MOSI picking up ringing on long wires. Turn on SW7 (slow SCK) and keep the wires short. |
| Red and blue swapped in the colour bars | Colour order differs from Digilent's driver. Change ROM entry 4 from `8'h72` to `8'h76`. |
| Image mirrored or upside down | Change the remap byte (ROM entry 4). Bits 1 and 4 flip columns and rows. |

## Notes

- The pin numbers in `syn/oledrgb_demo_basys2.ucf` match the repository's
  Basys 2 constraints,
  [`basys2.ucf`](../../../../../iadtm_fpga/xilinx/basys2_xc3s100e/basys2.ucf),
  and every pin is set to LVCMOS33.
- The pinout, the init bytes and delays, the SPI mode, and the RGB565 format
  come from Digilent's PmodOLEDrgb driver and IP in
  [vivado-library](https://github.com/Digilent/vivado-library)
  (`PmodOLEDrgb.c` and `PmodOLEDrgb_v1_0.v`).
- On 2026-11-14 the full ISE flow (XST through BitGen, with the UCF) placed and
  routed the design in 377 of 960 slices with no block RAM, with a worst path
  of 11.2 ns against the 20 ns clock constraint. With the brightness control
  added on 2026-11-15 it is 382 slices, with the same worst path.
- A scratch Verilator simulation with an SPI-slave model checked the power
  order and delays, all 44 init and clear bytes, the window and brightness
  commands (including dimming from SW6–SW3), byte framing on CS, the colour-bar
  and grey-ramp pixel values, and the power-down order. The bench is not checked in.
- **Hardware Verified (🔌), 2026-11-15** on the Basys 2 (XC3S100E-4CP132):
  - The module powers up and the test patterns display with the right colours
    and orientation.
  - The first run was dim with Digilent's master current setting (7/16). That
    led to the SW6–SW3 brightness control, which defaults to 16/16, and it
    looked right after that.

## Simulation

`hvl/oledrgb_demo_tb.sv` (`make verilator_all`, passes in Verilator 5.48) runs the demo at `CLK_HZ` 1 MHz against an SSD1331 SPI model: the power-up order and delays (PMODEN, RES#, VCCEN, display on), the 44 init bytes, SPI rules (SCLK idle low, MOSI stable at the rising edge, D/C stable through a byte, CS# high between frames), all four patterns frame by frame, the master current byte, the SW7 SCLK speed, the BTN0 power-down and the power-up after it, and the LEDs.
