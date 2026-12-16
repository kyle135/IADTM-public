# SNES on the QMTECH EP4CGX150 core board

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md). This image builds and meets timing but has
> never been loaded on the board; it is not required: the SNES is Hardware Verified on the
> ZedBoard, the consoles' sign-off board.

The [SNES core](../../../../../iadtm_ip/units/consoles/snes/README.md) on the board described in the
[platform README](../README.md), with a line-doubled VGA picture, 1-bit audio, two controller ports, and
cartridges of up to 4 MB (LoROM or HiROM) loaded over the UART into the core board's SDRAM.

| Field | Value |
| --- | --- |
| Status | **Build-proven and simulated; never run on a board** |
| FPGA | Cyclone IV GX `EP4CGX150DF27I7` |
| Toolchain | Quartus Prime 18.0 Standard Edition |
| Top level | [`hdl/snes_board_top.sv`](hdl/snes_board_top.sv) |
| Master clock | 50 MHz x 189 / 440 = 21.477 MHz |
| SDRAM clock | Twice that, 42.955 MHz, from the same PLL in phase |

## Build and run

```sh
make check                     # The SDRAM engine, the UART loader, then the board: the demo from reset, and a
                               # HiROM image loaded over the UART and run from the SDRAM model
make sdram_check               # Only the SDRAM engine
make loader_check              # Only the UART loader
make build                     # Quartus: map, fit, assemble, timing
make build SNES_ROM=<path>     # The same with a LoROM image of up to 32 KB built in
make program                   # Over JTAG
python3 sw/snes_load.py game.sfc --port /dev/ttyUSB0   # Load a cartridge (needs pyserial)
```

Without `SNES_ROM`, the built-in cartridge is the original demo from [`sw/snes_demo_rom.py`](sw/snes_demo_rom.py): eight
color bars, a gray square moving across them, and a 1 kHz tone. The pads steer the square: on pad 1, Right speeds it
up, Left reverses it, and Up and Down move it; on pad 2, Right speeds it up more. LED 0 blinks about once a second; LED 1 lights while a
ROM is loading, or if a line ran out of time, which should never happen with the demo.

## Cartridges

From power-up the board runs its built-in 32 KB ROM from block RAM. To run anything bigger, send the image
over the CP2102 UART module (the platform's, on J4) with [`sw/snes_load.py`](sw/snes_load.py) at 921,600 baud:

- The script drops a 512-byte copier header, picks LoROM or HiROM from whichever internal header's checksum
  agrees (or `--lorom` / `--hirom`), pads sizes that are not a power of two the way the cartridge's address
  lines repeat them, and sends `"SNES"`, the mode, the size, the SRAM size from the header, then the ROM.
- [`snes_uart_loader`](hdl/snes_uart_loader.sv) holds the SNES in reset while the ROM arrives (LED 1 lights),
  writes it to the SDRAM, answers `K` and the 8-bit sum of the ROM, which the script checks, and then runs the
  new cartridge. A header it cannot take gets `E` and changes nothing. If the bytes stop halfway, the SNES
  stays in reset until a whole ROM arrives. At 921,600 baud, 4 MB takes about 46 seconds.
- The ROM is read through [`snes_cart_sdram`](hdl/snes_cart_sdram.sv), and SRAM (up to 128 KB) is block RAM.
  SRAM is not kept over a power cycle or a new load.

The core has no wait states: after the address changes, its DMA takes the byte on the 4th master clock edge.
`snes_cart_sdram` runs at twice the master clock and starts a read on the first edge after the address
changes. Refresh only fits around reads, and the engine is single-word with auto precharge. The worst case is
6 fast edges (3 master clocks), half a master clock inside the limit. In the core's own bench, a cartridge
that took 3 clocks every time ran the third-party CPU and APU tests in the same number of clocks, and one that
took 4 corrupted a DMA copy, so the limit is real.

| Signal | Header | FPGA ball |
| --- | --- | --- |
| `I_UART_RXD` | J4 / CONN A pin 21 (module TXD) | `C16` |
| `O_UART_TXD` | J4 / CONN A pin 23 (module RXD) | `A17` |
| `O_UART_GND` | J4 / CONN A pin 25 (module GND), driven low | `B15` |

The SDRAM is the core board's own, on the same balls as the platform image; that image still marks its BA0/BA1
balls to be checked against the schematic.

## Outputs

**Video** uses the iCESugar Pmod-VGA on J4 (carrier CN7/CN8), as in the platform's own image, at 12 bits. Each SNES line gives two VGA
lines of 682 clocks: **31.49 kHz, 60.10 Hz, 512 x 448 inside a 524-line frame**, which is 640 x 480 timing with narrower
active video. There is no frame buffer and no second clock domain. A monitor may need to adjust its picture position.

**Audio** is a second-order delta-sigma bit stream per channel on two pins with no socket on the carrier, so it
**needs wiring and a filter you add**. With the carrier fitted, these and the controller pins are reached at
CN2's solder joints on the carrier's top side; the carrier leaves J4 pins 53–60 unconnected:

| Signal | Header | FPGA ball |
| --- | --- | --- |
| `O_AUDIO_L` | J4 / CONN A pin 53 | `A3` |
| `O_AUDIO_R` | J4 / CONN A pin 54 | `A2` |

For each channel: pin, then a 2.2 kOhm series resistor, then 10 nF to ground (about 7 kHz), then 1 uF in series to the
amplifier input. That swings up to 3.3 V, so it is a line-level source at most; these values are a starting point and
have not been tried. Do not drive headphones directly.

**Controllers** use SNES pad signals on five more header pins with no socket on the carrier, so they also **need
wiring**. These pins are 3.3 V and not 5 V tolerant: **power a pad from 3.3 V, never the 5 V its connector expects**.
That a stock pad works at 3.3 V is common for its CMOS parts but has not been tried here, and the pad's connector
pinout is not given here: check it against the pad itself.

| Signal | Header | FPGA ball | Direction |
| --- | --- | --- | --- |
| `O_JOY_LATCH` | J4 / CONN A pin 55 | `B2` | Out, both pads, high to load |
| `O_JOY_CLK1` | J4 / CONN A pin 56 | `B1` | Out, pad 1, idles high |
| `O_JOY_CLK2` | J4 / CONN A pin 57 | `D1` | Out, pad 2, idles high |
| `I_JOY_D1_N` | J4 / CONN A pin 58 | `C1` | In, pad 1, low is pressed |
| `I_JOY_D2_N` | J4 / CONN A pin 59 | `E2` | In, pad 2, low is pressed |

The data pins have the FPGA's weak pull-up, so an unplugged port reads as nothing pressed. The second data line of
each port, which multitaps use, has no pin.

## Results

| Check | Result |
| --- | --- |
| `make check`, the demo through the board outputs | 25 checks pass: sync timing, the eight bars on a line, audio, the pin clock's width and count, a `$4016` read by hand, and the sprite's speed on screen for each button on modelled pads that shift on the rising edge and answer 200 ns late |
| `make check`, a cartridge over the UART | A 128 KB HiROM image of the demo, sent at 4 clocks a bit, runs from the SDRAM model: the SNES held while it arrives, `K` and the sum, the picture, a sprite move and the sound again, far reads of the last ROM byte through `$C1`, the middle through `$41` and `$81:$8123`, and SRAM written and read back, with no SDRAM protocol or timing violation (40 checks with the demo's). By hand, the same at the real 23 clocks a bit (13.8 minutes), and a 32 KB LoROM and a 1 MB LoROM at 4 |
| `make sdram_check` | 176,807 checks: every word right 3 master clocks after its address changed, under bus-like traffic (CPU cycles of 6, 8 and 12 clocks, DMA taking the bus a clock or two into a cycle), a written word read back with no address change, refresh keeping up with back-to-back FastROM reads and with an idle bus, and no violation in the model. Of 12 injected faults it catches 10: allowing refresh on any edge stays inside the limit with no margin, and preferring writes to reads cannot happen on the board, where reads are off while loading |
| `make loader_check` | 41 checks at 23 clocks a bit (27 at 4): noise, two bad headers answered `E`, a 32 KB LoROM and a 64 KB HiROM with SRAM, every word written once, a ROM that stops halfway timing out with the SNES held, and senders a clock a bit slow and fast. It found the receiver sampling late in each bit, which failed at 4 clocks a bit |
| `make output_check` in `consoles/snes`, the VGA and audio blocks | 14 checks pass: timing, every pixel of doubled lines, DC levels, a 1 kHz tone |
| Injected faults in `snes_joy_pins` | All 8 caught: polarity, port swap, clock width and polarity, dead clock and latch |
| Quartus 18.0 | 19,573 LEs (13%), 5,509 registers, 3,533,664 memory bits (53%), 13 9-bit multipliers |
| Timing, slow 100C | Master clock 30.34 MHz against 21.48 MHz (13.3 ns of setup slack); the 42.955 MHz SDRAM clock 1.88 ns, on the A-bus to SDRAM command path; the SDRAM pins 6.25 ns setup, 12.8 ns hold against the .sdc's datasheet figures; hold met at both corners |

One Critical Warning remains: the PLL's input comes from a remote clock pin (`B14`), so it is not fully compensated.
The platform's own image has the same one, and nothing here depends on the phase between that pin and the PLL's output.

## Limits

- **Never run on a board.** All of the above is simulation and Quartus; the monitor's lock, the sound and the demo
  on real silicon are unproven, and the platform's own physical bring-up is still open.
- **Cartridges up to 4 MB, LoROM or HiROM, loaded over the UART after every power-up.** No ExHiROM (over 4 MB), no
  coprocessors (SA-1, Super FX, DSP-1 and the like), and SRAM is lost at power-off. The SDRAM engine is proven against
  a timing-checked model only; the read path's real margins (data valid after the SDRAM's clock, board delays) are
  constrained in the .sdc from the datasheet, not measured.
- **The A-bus to SDRAM command path is the tightest in the image:** the CPU's address logic, `snes_cart_map` and the
  ACTIVE's row bits must settle within one 42.955 MHz period. It meets that with 1.88 ns to spare; logic added to the
  core's address path would eat that first.
- **Controllers are simulated only:** the pad model follows the usual description of the pad's shift register, and no real pad has been connected. Multitaps and other devices on D1 are not supported.
- **Interlace shows at half its vertical detail.** Without a frame buffer the doubler repeats each field's lines, so the two fields are never woven: the core draws them correctly (see its README), but a monitor here sees a 224-line picture from each field in turn.
- The picture has the core's other limits: see its README.
