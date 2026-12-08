# iCESugar_led8: Basys 2 LED Patterns on an iCESugar PMOD-LED

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

A test design for the Digilent **Basys 2** (Spartan-3E) FPGA board that drives
the eight LEDs on a Muse Lab **iCESugar PMOD-LED** (v1.1) in four patterns. The
Basys 2's own LD0–LD7 show the same pattern, so you can check the wiring:
module LED *k* and board LD*k* should always match.

The same RTL also drives the Sipeed PMOD_LEDx8. See
[`../sipeed_led8`](../sipeed_led8/README.md), which has only a different pin
file.

## Files

| File | Purpose |
|---|---|
| `hdl/led8_demo.v` | Top module: mode button, pattern generator, LED outputs, 7-segment. Shared with `sipeed_led8`. |
| `syn/led8_demo_icesugar_basys2.ucf` | Basys 2 pin constraints: clock, BTN0, switches, the module on JA and JB, LEDs, 7-segment |
| `inc/iCESugar_led8_filelist.mk`, `Makefile` | Repository build entry point (`make xilinx_ise_synth`) |
| `README.md` | This file |

## Hardware

- Digilent Basys 2 board
- iCESugar **PMOD-LED** v1.1 (12-pin, eight LEDs)
- **Six female-to-female jumper wires** for the second row

## The module

From the iCESugar PMOD-LED v1.1 schematic (`schematic/pmod-led-v1.1.pdf` in
[wuxx/icesugar](https://github.com/wuxx/icesugar)):

- Each LED runs from 3.3 V through a **10 kΩ** resistor to its header pin.
  Driving the pin **low** lights the LED.
- The 10 kΩ resistors keep the current to about 0.1 mA, so the LEDs are
  **dim**. Look at them out of bright light.
- The header numbers run 1–6 along one row and 7–12 back along the other:

```
   row 1:   pin 1   pin 2   pin 3   pin 4   pin 5   pin 6
            LED0    LED1    LED2    LED3    GND     3V3
   row 2:   pin 12  pin 11  pin 10  pin 9   pin 8   pin 7
            LED4    LED5    LED6    LED7    GND     3V3
```

## Wiring

This design uses the same arrangement as the other 12-pin modules
([OLEDrgb](../digilent_oledrgb/README.md), [KYPD](../digilent_kypd/README.md)):

- **Row 1** (LED0–LED3) → **JA**. Plug it straight in, with pin 1 on JA1 and
  3V3 on JA6.
- **Row 2** (LED4–LED7) → **JB**, through jumper wires.

```
         iCESugar PMOD-LED J1                   Basys 2
   ┌──────────────────────────────┐
   │  1 LED0   ◄──────────────────┼──────────── JA1  (B2)  pmod_led[0]
   │  2 LED1   ◄──────────────────┼──────────── JA2  (A3)  pmod_led[1]
   │  3 LED2   ◄──────────────────┼──────────── JA3  (J3)  pmod_led[2]
   │  4 LED3   ◄──────────────────┼──────────── JA4  (B5)  pmod_led[3]
   │  5 GND    ───────────────────┼──────────── JA5  GND
   │  6 3V3    ◄──────────────────┼──────────── JA6  3.3 V
   │                              │
   │ 12 LED4   ◄──────────────────┼──────────── JB1  (C6)  pmod_led[4]
   │ 11 LED5   ◄──────────────────┼──────────── JB2  (B6)  pmod_led[5]
   │ 10 LED6   ◄──────────────────┼──────────── JB3  (C5)  pmod_led[6]
   │  9 LED7   ◄──────────────────┼──────────── JB4  (B7)  pmod_led[7]
   │  8 GND    ───────────────────┼──────────── JB5  GND
   │  7 3V3    ◄──────────────────┼──────────── JB6  3.3 V
   └──────────────────────────────┘

   Row 1 plugs straight into JA; row 2 to JB with jumper wires.
   An LED lights when its pin is low.
```

### Connection table

| Module pin | Signal | Basys 2 | FPGA pin | Verilog signal |
|---|---|---|---|---|
| 1 | LED0 | JA1 | **B2** | `pmod_led[0]` |
| 2 | LED1 | JA2 | **A3** | `pmod_led[1]` |
| 3 | LED2 | JA3 | **J3** | `pmod_led[2]` |
| 4 | LED3 | JA4 | **B5** | `pmod_led[3]` |
| 5 | GND | JA5 | — | — |
| 6 | 3V3 | JA6 | — | — |
| 12 | LED4 | JB1 | **C6** | `pmod_led[4]` |
| 11 | LED5 | JB2 | **B6** | `pmod_led[5]` |
| 10 | LED6 | JB3 | **C5** | `pmod_led[6]` |
| 9 | LED7 | JB4 | **B7** | `pmod_led[7]` |
| 8 | GND | JB5 | — | — |
| 7 | 3V3 | JB6 | — | — |

Wire the second row with the Basys 2 unplugged. The [Pmod DA4](../digilent_da4_wavegen/README.md)
on JC can stay plugged in.

## Building and running

1. **From the repository:** `make xilinx_ise_synth` in this directory
   synthesizes the design for the XC3S100E-4CP132.
2. **Full flow in ISE:** create a project for your Basys 2's FPGA (XC3S100E
   or XC3S250E, CP132 package), then add `hdl/led8_demo.v` and
   `syn/led8_demo_icesugar_basys2.ucf`. In *Generate Programming File →
   Properties → Startup Options*, set **FPGA Start-Up Clock** to **JTAG Clock**.
3. **Program** the `.bit` file with Digilent Adept, or with
   `djtgcfg prog -d Basys2 -i 0 -f led8_icesugar.bit`.

## Controls

Press **BTN0** to step through the modes. The 7-segment display shows the mode
name:

| Display | Mode | What the LEDs do |
|---|---|---|
| `ChAS` | Chaser (starts here) | One LED sweeps LED0 → LED7 and back, 8 steps a second. An LED that lights out of order is wired to the wrong pin. |
| `Cnt` | Counter | 8-bit binary count, LED0 the lowest bit |
| `HAnd` | Switches | LED *k* follows switch SW*k* |
| `ALL` | All on | Every LED on |

The board's LD0–LD7 always show the same pattern as the module.

## How the design works

- A counter steps the animation 8 times a second, using the chaser position
  and an 8-bit count.
- BTN0 is sampled every 10 ms, which debounces it, and each press moves to
  the next mode.
- The 8-bit pattern goes to the board LEDs as-is, and to the module inverted
  (parameter `ACTIVE_LOW = 1`), because the module's LEDs light on a low pin.

## Troubleshooting

| Symptom | Likely cause |
|---|---|
| Board LEDs run, module dark | Row 1 not in JA, or 3V3 not reaching the module (JA6/JB6) |
| Only LED0–LED3 work | Row 2's jumper wires to JB |
| Module LEDs lit when the board's are off, and the reverse | A module with active-high LEDs. Set `ACTIVE_LOW` to 0. |
| LEDs very faint | Normal for this module (10 kΩ resistors) |

## Notes

- The pin numbers in `syn/led8_demo_icesugar_basys2.ucf` match the
  repository's Basys 2 constraints,
  [`basys2.ucf`](../../../../../iadtm_fpga/xilinx/basys2_xc3s100e/basys2.ucf),
  and every pin is set to LVCMOS33.
- On 2026-11-14 the full ISE flow placed and routed the design in 79 of 960
  slices, with a worst path of 7.4 ns against the 20 ns clock constraint.
- A scratch Verilator simulation checked one full chaser cycle, the
  inverted module outputs, the mode sequence, the switch mode, and the
  all-on mode. The bench is not checked in.
- **Hardware Verified (🔌), 2026-11-16** on the Basys 2 (XC3S100E-4CP132), wired as
  above: the LED patterns work.

## Simulation

`hvl/led8_demo_tb.sv` (`make verilator_all`, passes in Verilator 5.48; `sipeed_led8` runs the same bench) checks the four modes, a bouncing BTN0 press, board LEDs equal to the module LEDs in both polarities, and the mode names on the display.
