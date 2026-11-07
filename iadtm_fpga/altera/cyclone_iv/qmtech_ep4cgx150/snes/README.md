# SNES on the QMTECH EP4CGX150 core board

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md) (`FEAT-035`).

The [SNES core](../../../../../iadtm_ip/units/consoles/snes/README.md) on the board described in the
[platform README](../README.md), with a line-doubled VGA picture and 1-bit audio.

| Field | Value |
| --- | --- |
| Status | **Build-proven and simulated; never run on a board** |
| FPGA | Cyclone IV GX `EP4CGX150DF27I7` |
| Toolchain | Quartus Prime 18.0 Standard Edition |
| Top level | [`hdl/snes_board_top.sv`](hdl/snes_board_top.sv) |
| Master clock | 50 MHz x 189 / 440 = 21.477 MHz |

## Build and run

```sh
make check                     # The demo from reset, with modelled pads, seen through the board outputs (25 checks)
make build                     # Quartus: map, fit, assemble, timing
make build SNES_ROM=<path>     # The same with a LoROM image of up to 256 KB built in
make program                   # Over JTAG
```

Without `SNES_ROM`, the cartridge is the original demo from [`sw/snes_demo_rom.py`](sw/snes_demo_rom.py): eight
color bars, a gray square moving across them, and a 1 kHz tone. The pads steer the square: on pad 1, Right speeds it
up, Left reverses it, and Up and Down move it; on pad 2, Right speeds it up more. LED 0 blinks about once a second; LED 1 lights if a
line ran out of time, which should never happen with the demo.

## Outputs

**Video** uses the iCESugar Pmod-VGA on J5, as in the platform's own image, at 12 bits. Each SNES line gives two VGA
lines of 682 clocks: **31.49 kHz, 60.10 Hz, 512 x 448 inside a 524-line frame**, which is 640 x 480 timing with narrower
active video. There is no frame buffer and no second clock domain. A monitor may need to adjust its picture position.

**Audio** is a second-order delta-sigma bit stream per channel on two pins with no socket on the carrier, so it
**needs wiring and a filter you add**:

| Signal | Header | FPGA ball |
| --- | --- | --- |
| `O_AUDIO_L` | J5 / CONN B pin 51 | `AD5` |
| `O_AUDIO_R` | J5 / CONN B pin 52 | `AD6` |

For each channel: pin, then a 2.2 kOhm series resistor, then 10 nF to ground (about 7 kHz), then 1 uF in series to the
amplifier input. That swings up to 3.3 V, so it is a line-level source at most; these values are a starting point and
have not been tried. Do not drive headphones directly.

**Controllers** use SNES pad signals on five more header pins with no socket on the carrier, so they also **need
wiring**. These pins are 3.3 V and not 5 V tolerant: **power a pad from 3.3 V, never the 5 V its connector expects**.
That a stock pad works at 3.3 V is common for its CMOS parts but has not been tried here, and the pad's connector
pinout is not given here: check it against the pad itself.

| Signal | Header | FPGA ball | Direction |
| --- | --- | --- | --- |
| `O_JOY_LATCH` | J5 / CONN B pin 53 | `AF4` | Out, both pads, high to load |
| `O_JOY_CLK1` | J5 / CONN B pin 54 | `AF5` | Out, pad 1, idles high |
| `O_JOY_CLK2` | J5 / CONN B pin 55 | `AD3` | Out, pad 2, idles high |
| `I_JOY_D1_N` | J5 / CONN B pin 56 | `AE3` | In, pad 1, low is pressed |
| `I_JOY_D2_N` | J5 / CONN B pin 57 | `AC4` | In, pad 2, low is pressed |

The data pins have the FPGA's weak pull-up, so an unplugged port reads as nothing pressed. The second data line of
each port, which multitaps use, has no pin.

## Results

| Check | Result |
| --- | --- |
| `make check`, the demo through the board outputs | 25 checks pass: sync timing, the eight bars on a line, audio, the pin clock's width and count, a `$4016` read by hand, and the sprite's speed on screen for each button on modelled pads that shift on the rising edge and answer 200 ns late |
| `make output_check` in `consoles/snes`, the VGA and audio blocks | 14 checks pass: timing, every pixel of doubled lines, DC levels, a 1 kHz tone |
| Injected faults in `snes_joy_pins` | All 8 caught: polarity, port swap, clock width and polarity, dead clock and latch |
| Quartus 18.0 | 18,893 LEs (13%), 5,083 registers, 4,320,096 memory bits (65%), 13 9-bit multipliers |
| Timing, slow 100C | 33.34 MHz against the 21.48 MHz needed: 16.6 ns of setup slack |

One Critical Warning remains: the PLL's input comes from a remote clock pin (`B14`), so it is not fully compensated.
The platform's own image has the same one, and nothing here depends on the phase between that pin and the PLL's output.

## Limits

- **Never run on a board.** All of the above is simulation and Quartus; the monitor's lock, the sound and the demo
  on real silicon are unproven, and the platform's own physical bring-up is still open.
- **Cartridges up to 256 KB, LoROM, fixed at build time.** Larger ones need SDRAM, which this image does not use: the
  logic, not the block RAM, would then set the limit on what games can run. No save RAM and no coprocessors.
- **Controllers are simulated only:** the pad model follows the usual description of the pad's shift register, and no real pad has been connected. Multitaps and other devices on D1 are not supported.
- **Interlace shows at half its vertical detail.** Without a frame buffer the doubler repeats each field's lines, so the two fields are never woven: the core draws them correctly (see its README), but a monitor here sees a 224-line picture from each field in turn.
- The picture has the core's other limits: see its README.
