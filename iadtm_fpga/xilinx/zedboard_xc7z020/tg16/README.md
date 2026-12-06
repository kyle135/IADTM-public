# TurboGrafx-16 on the ZedBoard

The [TurboGrafx-16 core](../../../../iadtm_ip/units/consoles/tg16/README.md) on the ZedBoard's programmable logic (no
processing system). The HuCard ROM is built into block RAM, the line-doubled picture goes to the board's 12-bit VGA
port, the sound goes through the board's ADAU1761 codec to the headphone and line-out jacks, and the buttons and
switches act as the pad.

| Field | Value |
| --- | --- |
| Status | The 2026-12-06 build (six-button pad, sprite 0 collision, HSR/VPR placement) meets timing; not yet run on the board. **Hardware Verified** (2026-12-04): `Bonk's Adventure` built in; picture and every pad input. Sound Hardware Verified 2026-12-05: title music in both ears, music and effects in play |
| FPGA | Zynq-7000 `XC7Z020-1CLG484C` (Vivado part `xc7z020clg484-1`) |
| Toolchain | Vivado 2024.2, non-project flow (`iadtm_ip/tools/run_xilinx_impl.tcl`) |
| Top level | [`hdl/tg16_zedboard_top.sv`](hdl/tg16_zedboard_top.sv) |
| Constraints | [`syn/tg16_zedboard.xdc`](syn/tg16_zedboard.xdc) |
| Master clock | 100 MHz x 47.25 / 5 / 44 = 21.4773 MHz (MMCM, VCO 945 MHz), as the SNES build |
| Resources (384 KB HuCard) | 5,197 LUTs (10%, with the 2026-12-06 sprite 0 collision and six-button pad; 4,258 before), 117.5 / 140 block RAM tiles (84%), no DSPs. With the sound connected the PSG is kept; without it (the first build) Vivado removed it: 2,734 LUTs |
| Timing | Setup slack 6.24 ns, hold 0.034 ns at 21.477 MHz (2026-12-06 build) |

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
| HPH OUT, LINE OUT | Sound: the PSG's stereo mix, 16 bits at 41.95 kHz, through the ADAU1761 ([`adau1761_out`](../../../../iadtm_ip/units/peripheral/adau1761/README.md)), both outputs at 0 dB |
| BTNU / BTND / BTNL / BTNR | Pad Up / Down / Left / Right |
| SW0 / SW1 (up = held) | Pad I / II |
| SW6 / SW7 (up = held) | Pad Select / Run |
| SW2-SW5 (up = held) | Pad III / IV / V / VI, with the six-button pad |
| BTNC | Reset. Held with BTNU (BTNU still held as BTNC is released): the pad is a six-button one until the next reset |
| LD0 | Blinks every 30 frames (about once a second) |
| LD1 | The pad's SEL line: lit or glowing while the game reads the pad |
| LD2 | The audio codec is set up (every I2C write acknowledged), a fraction of a second after reset |
| LD3 | The codec never answered (three attempts); should stay off |
| LD4 | The pad is a six-button one |
| LD7 | MMCM locked |

The pad is the real one's multiplexer: SEL picks the directions or the four buttons, CLR reads all four as pressed.
The six-button pad has a second bank (III-VI, and 0000 for the directions, the games' sign of the pad), and each
scan of the pad switches banks; BTNU at reset stands in for its 2/6 switch. A two-button game (`Bonk's Adventure`)
takes the second bank's 0000 for all four directions held, as it would with a real six-button pad set to 6, so
leave the mode off for those.
The slide switches stay where they are put, so "press Run" means switch SW7 up, then back down.

The codec gets the master clock as MCLK (512 x fs, no codec PLL), BCLK and LRCLK from the FPGA, and is set up over
I2C at address 0x3B (both address pins driven high). Each sample is the mean of 512 PSG outputs. Its pins are from the
ZedBoard master XDC (bank 13).

Not connected: a HuCard loader (a PmodSD, as the SNES build has, is the next step).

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

Result on 2026-12-04: every step as above (before the sound was connected).

### Sound

1. All switches down. Headphones in HPH OUT, held away from your ears for the first try (the output is at 0 dB), or
   powered speakers in LINE OUT, turned down.
2. `make program BUILD_DIR=$PWD/build/bonk`.
3. LD2 on a fraction of a second after programming, LD3 off.
4. The title music plays, in both ears.
5. SW7 up, then down (Run): the music goes on through the intro and level 1-1; SW0 up, then down (I): a jump sound.
6. Move to the other jack (LINE OUT or HPH OUT): the same sound.
7. BTNC: LD2 goes off, then back on as the codec is set up again, and the title music starts over.

Result on 2026-12-05 (the 2026-12-04 build, `Bonk's Adventure`): the title music played in both ears (step 4); the
music went on through the intro and level 1-1, and SW0 gave the jump sound (step 5). Steps 3 (LEDs), 6 (the other
jack) and 7 (BTNC) were not checked.

### Six-button pad

1. All switches down. `make program BUILD_DIR=$PWD/build/bonk`: LD4 off, the game plays as above.
2. Hold BTNU, press and release BTNC, release BTNU: LD4 on (six-button mode).
3. BTNC alone: LD4 off again, and the title screen runs as in step 3 of the board test.

Checking III-VI themselves needs a game that reads them. The HuCard that does, `Street Fighter II' Champion
Edition`, is 2.5 MB with its own mapper, beyond this build; the CD games that do come with `FEAT-049`.

If the picture is missing or wrong, try the test card (`make bit`, then `make program`, both with no `BUILD_DIR`):
1. All switches down.
2. LD7 on, LD0 blinking, LD1 lit. A red border around a window of narrow vertical stripes in two close shades of
   blue.
3. Hold each direction button in turn: one of the two shades changes (darker, or with less red) while it is held.
