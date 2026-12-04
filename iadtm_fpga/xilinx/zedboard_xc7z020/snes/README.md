# SNES on the ZedBoard

The [SNES core](../../../../iadtm_ip/units/consoles/snes/README.md) on the ZedBoard's programmable logic (no
processing system), using `snes_board` from the [QMTECH EP4CGX150 build](../../../altera/cyclone_iv/qmtech_ep4cgx150/snes/README.md)
unchanged. The line-doubled picture goes to the board's 12-bit VGA port, the built-in 32 KB cartridge sits in block RAM,
and the board's buttons and switches act as pad 1.

| Field | Value |
| --- | --- |
| Status | **Hardware Verified** (2026-12-04): picture, LEDs and pad 1 checked on a monitor |
| FPGA | Zynq-7000 `XC7Z020-1CLG484C` (Vivado part `xc7z020clg484-1`) |
| Toolchain | Vivado 2024.2, non-project flow (`iadtm_ip/tools/run_xilinx_impl.tcl`) |
| Top level | [`hdl/snes_zedboard_top.sv`](hdl/snes_zedboard_top.sv) |
| Constraints | [`syn/snes_zedboard.xdc`](syn/snes_zedboard.xdc) |
| Master clock | 100 MHz x 47.25 / 5 / 44 = 21.4773 MHz (MMCM, VCO 945 MHz) |
| Resources | 10,297 LUTs (19%), 4,854 flip-flops, 87.5 / 140 block RAM tiles, 3 DSPs |
| Timing | Setup slack 18.3 ns, hold 0.026 ns at 21.477 MHz (Fmax about 35 MHz) |

## Build and run

```sh
make bit                       # The demo ROM, then synthesis, place and route, bitstream (only if timing is met)
make bit SNES_ROM=<path>       # The same with a LoROM image of up to 32 KB built in
make program                   # Load it over the J17 ("PROG") USB-JTAG port
```

The core's own benches run from [`iadtm_ip/units/consoles/snes`](../../../../iadtm_ip/units/consoles/snes/README.md)
and the board benches from the QMTECH build (`make check` in each); this image adds only the top level.

Without `SNES_ROM`, the cartridge is the original demo from the QMTECH build's `sw/snes_demo_rom.py`: eight color
bars and a gray square moving across them (its 1 kHz tone is not heard: audio is not connected yet).

## Board connections

| Board | Use |
| --- | --- |
| VGA | Picture: the core's 5 bits per color, top 4 bits used; 512 wide, 31.49 kHz, 60.10 Hz |
| BTNU / BTND / BTNL / BTNR | Pad 1 Up / Down / Left / Right |
| SW0-SW7 (up = held) | Pad 1 A, B, X, Y, L, R, Select, Start |
| BTNC | Reset |
| LD0 | Blinks every 30 frames (about once a second) |
| LD1 | A line ran out of time (sticky); should stay off |
| LD7 | MMCM locked |

Pad 1 is a model of a standard pad's shift register: the latch loads the buttons, each rising pin clock shifts the
next one out, and the four ID bits read high. Pad 2 reads as nothing pressed.

Not connected: the UART loader (the ZedBoard's USB-UART is on the PS side, so the loader input is held idle), the
SDRAM (none on the PL side; Vivado removes the SDRAM controller and its 43 MHz clock), and audio.

## Board test

1. All switches (SW0-SW7) down. Monitor on VGA, PROG USB to the host, power on.
2. `make program`.
3. LD7 on, LD0 blinking, LD1 off; eight color bars with a gray square creeping right.
4. BTNR speeds the square up, BTNL slows and reverses it, BTNU and BTND move it; BTNC starts it over.

Result on 2026-12-04: all as above.

## Next

- Audio through the ZedBoard's ADAU1761 codec, as a board module fed by the core's 16-bit samples.
- Larger cartridges (no PL-side SDRAM: block RAM, the PS DDR, or an SD card).
- A real pad on a Pmod port.
