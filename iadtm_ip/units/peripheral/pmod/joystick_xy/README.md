# joystick_xy: Basys 2 Joystick Reader with a KY-023 and a Pmod AD1

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

A test design for the Digilent **Basys 2** (Spartan-3E) FPGA board that reads a
**KY-023 dual-axis joystick**. The stick position appears in hex on the
7-segment display, LEDs show which way the stick is pushed, and the decimal
points light when you press the stick down.

## Why an ADC is needed

The KY-023 is two **potentiometers** and a **push switch**:

- **VRx** and **VRy** are *analog* voltages that swing from 0 V to the supply
  voltage as you move the stick, and sit near the middle at rest.
- **SW** is a plain switch that connects to GND when you press the stick.

The Basys 2's FPGA only has *digital* inputs and the board has no
analog-to-digital converter (ADC), so it can't read VRx/VRy directly. This
design uses Digilent's **Pmod AD1**: two 12-bit AD7476A ADCs on one small
board that plugs into a Pmod header. The switch is digital and goes straight to
an FPGA pin.

> No Pmod AD1? Any 2-channel SPI ADC that runs at 3.3 V will work, for example
> an MCP3202. The ADC reader block in `hdl/joystick_xy.v` would need changing to
> match its protocol.

## Files

| File | Purpose |
|---|---|
| `hdl/joystick_xy.v` | Top module: Pmod AD1 reader, button sync, direction LEDs, 7-segment driver |
| `syn/joystick_xy_basys2.ucf` | Basys 2 pin constraints: clock, Pmod AD1 on JC, joystick switch on JD, LEDs, 7-segment |
| `inc/joystick_xy_filelist.mk`, `Makefile` | Repository build entry point (`make xilinx_ise_synth`) |
| `README.md` | This file |

## Hardware

- Digilent Basys 2 board
- KY-023 joystick module (5 pins: **GND, +5V, VRx, VRy, SW**)
- Digilent **Pmod AD1**
- 5 female-to-female jumper wires

## Wiring

The Pmod AD1 plugs straight into header **JC**. The joystick then needs five
wires.

```
   KY-023 joystick              Pmod AD1                     Basys 2
  ┌───────────────┐          ┌─────────────────┐          ┌──────────────────┐
  │               │          │ J2 (analog in)  │          │                  │
  │ VRx  ─────────┼─────────►│ A1              │   J1     │ JC  (AD1 plugs   │
  │ VRy  ─────────┼─────────►│ A2              ├══════════┤      in here)    │
  │               │          └─────────────────┘          │                  │
  │ SW   ─────────┼──────────────────────────────────────►│ JD1 (C12) joy_sw │
  │ +5V  ◄────────┼───────────────────────────────────────┤ JD6  3.3 V  (!)  │
  │ GND  ─────────┼───────────────────────────────────────┤ JD5  GND         │
  └───────────────┘                                       └──────────────────┘

   ► = direction of signal      ══ = Pmod connector (plugs straight in)
   (!) the joystick's "+5V" pin is fed 3.3 V on purpose - see Safety notes
```

### Connection table

| KY-023 pin | Goes to | Notes |
|---|---|---|
| **GND** | Basys 2 **JD pin 5** (GND) | Shared ground |
| **+5V** | Basys 2 **JD pin 6** (**3.3 V**) | ⚠️ Power it from 3.3 V, *not* 5 V |
| **VRx** | Pmod AD1 **A1** | X axis → ADC channel 1 → FPGA `ad_d0` |
| **VRy** | Pmod AD1 **A2** | Y axis → ADC channel 2 → FPGA `ad_d1` |
| **SW** | Basys 2 **JD1** (FPGA pin C12) | Push switch, uses the FPGA's internal pull-up |

The Pmod AD1's analog inputs are on its small **J2** header. Check the
silkscreen for which pins are **A1**, **A2** and GND.

### Pmod AD1 on header JC

```
   Basys 2 JC         Pmod AD1 J1
   ┌──────┬─────┐     ┌──────────┐
   │ JC1  │ A9  │ ──► │ CS       │
   │ JC2  │ B9  │ ◄── │ D0  (A1) │
   │ JC3  │ A10 │ ◄── │ D1  (A2) │
   │ JC4  │ C9  │ ──► │ SCLK     │
   │ GND  │     │ ─── │ GND      │
   │ VCC  │3.3V │ ─── │ VCC      │
   └──────┴─────┘     └──────────┘
```

### Pmod JD header map

```
   ┌──────┬──────┬──────┬──────┬──────┬──────┐
   │ JD1  │ JD2  │ JD3  │ JD4  │ GND  │ VCC  │
   │ C12  │ A13  │ C13  │ D12  │      │ 3.3V │
   │joy_sw│      │      │      │ GND  │joy + │
   └──────┴──────┴──────┴──────┴──────┴──────┘
     pin1   pin2   pin3   pin4   pin5   pin6
```

Pmods **JA** and **JB** stay free for [uart_echo](../uart_echo/README.md),
[ch376_writer](../ch376_writer/README.md) or [da3_wavegen](../da3_wavegen/README.md).
[sd_reader](../sd_reader/README.md) also uses JD, so it can't be wired at the same time.

## ⚠️ Safety notes

- **Power the joystick from 3.3 V, even though its pin says +5V.** The KY-023
  is just two potentiometers, so it works at any voltage. Its outputs swing from
  0 V up to whatever you feed it. At 5 V the outputs could reach 5 V, which would
  damage the Pmod AD1 (its inputs max out at its 3.3 V supply) and the FPGA's SW
  input.
- At 3.3 V, each axis uses the ADC's full **0–3.3 V** range, which is exactly
  what you want.
- The joystick draws well under 1 mA, so the Pmod's 3.3 V pin can easily
  power it.

## Building and running

1. **Project:** in Xilinx ISE, create a project for your Basys 2's FPGA
   (XC3S100E or XC3S250E, CP132 package), then add `hdl/joystick_xy.v` and
   `syn/joystick_xy_basys2.ucf`.
2. **Startup clock:** in *Generate Programming File → Properties → Startup
   Options*, set **FPGA Start-Up Clock** to **JTAG Clock**.
3. **Build** and program the `.bit` file with Digilent **Adept**.
4. Move the stick and watch the display.

## Reading the outputs

### 7-segment display

```
   ┌────┬────┬────┬────┐
   │ X  │ X  │ Y  │ Y  │      e.g.  7F 81  = stick at rest (centre ≈ 80 80)
   └────┴────┴────┴────┘            00 80  = X pushed fully one way
    AN3  AN2  AN1  AN0              FF 80  = X pushed fully the other way
```

- The **left two digits** show X and the **right two** show Y, as hex from
  `00` to `FF`. These are the top 8 bits of each 12-bit reading.
- At rest, both should read about **`80`** (half of 3.3 V). Cheap joysticks
  often rest a little off-centre, e.g. `7A` or `86`.
- **All four decimal points** light while the stick is pressed down.

### LEDs

| LED | Lights when |
|---|---|
| LD7 | X low (reading below 25%) |
| LD6 | X high (reading above 75%) |
| LD5 | Y low |
| LD4 | Y high |
| LD3–LD1 | (unused) |
| LD0 | Joystick button pressed |

Which physical direction counts as "low" or "high" depends on which way round
you hold the module. Turn it until it makes sense, or swap the comparisons in
the code.

## How the design works

```
          ┌──────────────────────────── joystick_xy ─────────────────────────┐
          │                                                                  │
 ad_d0 ──►│                                ┌──────► direction compare ──────►├── LD7..LD4
 ad_d1 ──►│  Pmod AD1 reader  ─► x[11:0] ──┤                                 │
 ad_cs ◄──│  (1 MHz SCLK,     ─► y[11:0] ──┴──────► 7-seg mux + hex decode ─►├── seg, an
ad_sclk◄──│   ~50 kS/s)                                                      │
          │                                                                  │
 joy_sw ─►│  2-FF sync ─► pressed ───────────────────────────────────────────├── LD0, dp
          └──────────────────────────────────────────────────────────────────┘
```

- **Pmod AD1 reader:** pulls CS low to start a conversion on both channels at
  once, then clocks out 16 bits on SCLK. Each frame is 4 leading zeros followed
  by the 12-bit result, MSB first. The FPGA reads D0 (X) and D1 (Y) in parallel,
  sampling each bit just before the SCLK falling edge that replaces it. A full
  frame plus quiet time takes 20 µs, so it takes about 50,000 readings per
  second.
- **Button:** a two-flip-flop synchronizer cleans up the switch input. With the
  stick released, the FPGA's pull-up holds the pin high. Pressing pulls it to
  GND.
- **Direction LEDs:** compare X and Y against 25% and 75% of full scale. The
  gap in the middle is a dead zone, so the LEDs don't flicker at rest.
- **7-segment driver:** the Basys 2's four digits share one set of segment
  lines, so the design lights one digit at a time, switching every ~1.3 ms.
  That's fast enough that all four look steady.

### Using the readings in your own design

`x` and `y` are 12-bit values (0–4095, centre ≈ 2048) that update about every
20 µs. `pressed` is high while the button is down. For a game or menu, you
would typically:

- treat a band around the resting value as "centre" (a dead zone), and
- read the top few bits for speed or direction (e.g. `x[11:9]` gives 8 steps).

## Troubleshooting

| Symptom | Likely cause |
|---|---|
| Display stuck at `00 00` | Pmod AD1 not seated, or in the wrong header. Joystick not powered. |
| Display stuck at `FF FF` or random | Pmod AD1 plugged in upside down, or wrong pins in the UCF |
| One axis stuck at `00` or `FF` | VRx/VRy wire loose, or on the wrong J2 pin |
| X and Y swapped | VRx and VRy swapped at the Pmod AD1. Swap the wires. |
| Decimal points always lit | SW wire shorted to GND, or the PULLUP line is missing from the UCF |
| Decimal points never light | SW wire not on JD1 |
| Display flickers or digits are blank | Wrong anode or segment pins. Check against Digilent's master UCF. |

## Notes

- The pin numbers in `syn/joystick_xy_basys2.ucf` match the repository's Basys 2
  constraints, [`basys2.ucf`](../../../../../iadtm_fpga/xilinx/basys2_xc3s100e/basys2.ucf).
- `make xilinx_ise_synth` synthesizes the design with ISE 14.7 XST for the
  board's XC3S100E-4CP132. On 2026-11-13 the full ISE flow (XST through
  BitGen, with the UCF) placed and routed it in 71 of 960 slices, with
  a worst path of 6.6 ns against the 20 ns clock constraint.
- The AD7476A timing follows its datasheet (SCLK up to 20 MHz; this design uses
  a conservative 1 MHz).
- The design has not been simulated or tested on hardware.
