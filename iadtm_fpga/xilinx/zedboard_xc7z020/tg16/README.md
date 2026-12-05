# TurboGrafx-16 on the ZedBoard

The [TurboGrafx-16 core](../../../../iadtm_ip/units/consoles/tg16/README.md) on the ZedBoard's programmable logic (no
processing system). The HuCard ROM is built into block RAM, the line-doubled picture goes to the board's 12-bit VGA
port, and the buttons and switches act as the pad.

| Field | Value |
| --- | --- |
| Status | **Built** (2026-12-04) with `Bonk's Adventure`, timing met; board test pending. In simulation the same ROM reaches level 1-1, walks, scrolls, jumps and headbutts |
| FPGA | Zynq-7000 `XC7Z020-1CLG484C` (Vivado part `xc7z020clg484-1`) |
| Toolchain | Vivado 2024.2, non-project flow (`iadtm_ip/tools/run_xilinx_impl.tcl`) |
| Top level | [`hdl/tg16_zedboard_top.sv`](hdl/tg16_zedboard_top.sv) |
| Constraints | [`syn/tg16_zedboard.xdc`](syn/tg16_zedboard.xdc) |
| Master clock | 100 MHz x 47.25 / 5 / 44 = 21.4773 MHz (MMCM, VCO 945 MHz), as the SNES build |
| Resources (384 KB HuCard) | 2,734 LUTs (5%), 1,501 registers, 117.5 / 140 block RAM tiles (84%), no DSPs |
| Timing | Setup slack 6.1 ns, hold 0.034 ns at 21.477 MHz |

## Build and run

```sh
make bit                                   # The 8 KB test card, then synthesis, place and route, bitstream
make bit TG16_ROM=<game.pce>               # The same with a HuCard image of up to 384 KB built in
make program                               # Load it over the J17 ("PROG") USB-JTAG port
```

`make rom` runs [`sw/tg16_rom_image.py`](sw/tg16_rom_image.py), which writes `build/tg16_rom.hex` and
`build/tg16_rom.svh` (the image's file name and size for the top). It drops a 512-byte copier header, keeps a 384 KB
image at 384 KB (the core maps it as the real 3 Mbit HuCard) and pads any other size to a power of two. ROMs are not
stored here, and `build/` is not committed. To keep several builds side by side, give each its own build directory:
`make bit TG16_ROM=bonk.pce BUILD_DIR=$PWD/build/bonk`, then `make program BUILD_DIR=$PWD/build/bonk`.

The block RAM sets the limit. A HuCard takes one 36 Kb tile per 4 KB, and the rest of the console (VRAM, work RAM,
line buffers, palette) 21.5 tiles, so 384 KB (96 tiles, 117.5 in all) is the largest image that fits: 512 KB would
need 149.5 of the 140 tiles. `sw/tg16_rom_image.py` accepts images of up to 1 MB, which `tg16_rom_tb` can run.

The core's benches run from [`iadtm_ip/units/consoles/tg16`](../../../../iadtm_ip/units/consoles/tg16/README.md)
(`make verilator_all`). Its `tg16_fpga_top` bench runs the test card on the whole console, and `tg16_rom_tb` runs a
HuCard image and saves frames.

## Board connections

| Board | Use |
| --- | --- |
| VGA | Picture: the core's 8 bits per color, top 4 bits used; 512 x 480 picture clocks, 31.5 kHz, 59.9 Hz |
| BTNU / BTND / BTNL / BTNR | Pad Up / Down / Left / Right |
| SW0 / SW1 (up = held) | Pad I / II |
| SW6 / SW7 (up = held) | Pad Select / Run |
| SW2-SW5 | Not used |
| BTNC | Reset |
| LD0 | Blinks every 30 frames (about once a second) |
| LD1 | The pad's SEL line: lit or glowing while the game reads the pad |
| LD7 | MMCM locked |

The pad is the real one's multiplexer: SEL picks the directions or the four buttons, CLR reads all four as pressed.
The slide switches stay where they are put, so "press Run" means switch SW7 up, then back down.

Not connected: audio (the PSG's `o_audio`), and a HuCard loader (a PmodSD, as the SNES build has, is the next step).

## Board test

With `Bonk's Adventure`, built with `make bit TG16_ROM=<path to the .pce> BUILD_DIR=$PWD/build/bonk`:

1. All switches (SW0-SW7) down. Monitor on VGA, PROG USB to the host, power on.
2. `make program BUILD_DIR=$PWD/build/bonk`.
3. LD7 on, LD0 blinking about once a second, LD1 lit or glowing. The title screen: the logo scrolls in, then the
   credits.
4. SW7 up, then down (Run): the intro, a short black screen, then level 1-1. Bonk stands by the "1-1" sign under three
   hearts.
5. Hold BTNR: Bonk walks right and the screen scrolls; BTNL walks back.
6. SW0 up, then down (I): Bonk jumps. SW1 up, then down (II): he headbutts.
7. SW7 up, then down during play: the game pauses; again: it carries on.
8. BTNC: back to the title screen.

If the picture is missing or wrong, try the test card (`make bit`, then `make program`, both with no `BUILD_DIR`):
1. All switches down.
2. LD7 on, LD0 blinking, LD1 lit. A red border around a window of narrow vertical stripes in two close shades of
   blue.
3. Hold each direction button in turn: one of the two shades changes (darker, or with less red) while it is held.
