# NES on the ZedBoard

![NES on the ZedBoard: block diagram](doc/nes_zedboard_blocks.png)

<sub>Drawn by [`../doc/block_diagrams.py`](../doc/block_diagrams.py).</sub>

The [NES core](../../../../iadtm_ip/units/consoles/nes/README.md) on the ZedBoard's programmable logic (no processing
system). The cartridge's PRG ROM is a block RAM in the top, its CHR ROM sits in the core's synchronous pattern planes,
the picture goes through two frame buffers to the board's 12-bit VGA port, the APU goes through the board's ADAU1761
codec to the headphone and line-out jacks, and the buttons and switches act as player 1's pad.

| Field | Value |
| --- | --- |
| Status | **Hardware Verified** (2026-12-09): `Castlevania III - Dracula's Curse` (MMC5) with a USB controller: picture, sound and every button, as reported by the user. The first build on the board showed every button after A one place late (`nes_joypad` gave A twice), since fixed. Two controllers, and the buttons and switches as the pad, not tried. **Games from the SD card Hardware Verified (2026-12-16):** `Super Mario Bros. 3` (MMC3) from the SD card with a USB controller: picture, sound, every button and the SW5 volume, as reported by the user. `make sim_check` loads four games (mappers 4, 1, 3 and 0, CHR ROM and CHR RAM) from a modelled card and each draws the same frame as when built in. Since 2026-12-15 the core's raster is locked to the 2C02 (`NES_FRAME_BUFFER`): sprite 0 hit is reported on the 2C02's dot and overflow comes from `nes_2c02_sprite_eval`, so all 16 sprite hit and overflow test ROMs pass; `make sim_check` passes and draws the same frame as before, pixel for pixel. The 2026-12-16 build has both. **Hardware Verified (2026-12-20):** the 2026-12-20 build (the MMC2, the backdrop colour, attributes with a fine X scroll, the 2C02's own v, and the MMC1 8 KB CHR mode fix), each game loaded over JTAG with `make jtag_bit`: `Punch-Out!!` (MMC2), `Mega Man 2`, `Metroid` and `The Legend of Zelda` (MMC1), `Contra` (UxROM) and `Super Mario Bros. 3` (MMC3), as reported by the user; no captures. Not run from the SD card on this build. **The scanlines on SW6, and Select only on the USB controllers (2026-12-21), are simulated only:** no bitstream has been built with them, so the resources and timing below are from before |
| FPGA | Zynq-7000 `XC7Z020-1CLG484C` (Vivado part `xc7z020clg484-1`) |
| Toolchain | Vivado 2024.2, non-project flow (`iadtm_ip/tools/run_xilinx_impl.tcl`) |
| Top level | [`hdl/nes_zedboard_top.sv`](hdl/nes_zedboard_top.sv) |
| Constraints | [`syn/nes_zedboard.xdc`](syn/nes_zedboard.xdc) |
| Clocks | 50 MHz from the MMCM (VCO 1000 MHz); the core's 25 MHz system clock (divide by 2) and its CPU clock (one cycle per three PPU dots) |
| Resources (256 KB PRG, 128 KB CHR) | 15,914 LUTs (30%), 120.5 / 140 block RAM tiles (86%), 1 DSP (2026-12-19 build; the 2026-12-16 one had 15,778 LUTs and 130.5 tiles; the SD loader's file table has been in LUT RAM since 2026-12-18) |
| Timing | Met (2026-12-20): worst setup slack 0.256 ns (CPU clock to system clock, half a system clock apart; 0.629 ns on 2026-12-19), hold 0.059 ns; system clock 40 ns, CPU clock modelled at 13 system clocks, rising on the system clock's falling edge. Two exceptions in the XDC: the card's settings (`r_mapper` and the rest) are not timed, since the console is held in reset until they latch; and the mappers' registers have two system clocks to the CHR and nametable RAMs' address pins, since they only steer the PPU's fetches (a mapper write is never the cycle of a CHR or nametable write). Synthesis reports one critical warning for the second: it reads the XDC before those RAMs exist; implementation applies it |

## Build and run

```sh
make bit NES_ROM=<game.nes>                # Convert the cartridge, then synthesis, place and route, bitstream
make program                               # Load it over the J17 ("PROG") USB-JTAG port
make sim NES_ROM=<game.nes> SIM_FRAMES=620 # Verilator: the whole top; build/sim/frame.ppm is the last frame
make sd_image SD_ROM=<game.nes>            # build/sd/nes_sd.img, the game for the PmodSD in JA
make sim SIM_ARGS=+sw=40                    # The same with switches set (hex): 40 is SW6, the scanlines
make sim_check                             # Five games, each built in and then from a modelled SD card: same frame
make jtag_bit GAME=<game.nes>              # Another game in the finished design: build/jtag/<game>.bit
make program BIT=build/jtag/<game>.bit     # Load that one
```

`make bit` keeps the finished design (`<top>_final.dcp`). `make jtag_bit` puts another game in it
without a new place and route, so it needs no SD card and the timing stays the same: the game's PRG
and CHR go into the block RAMs and its mapper, mirroring, CHR RAM and sizes become the settings'
power-up values, which is what a card load writes. [`scripts/patch_game.py`](scripts/patch_game.py)
finds which 32 KB and which data bit each block RAM holds by matching it with the cartridge the
design was built with, and stops unless all 96 match exactly one place, so build with a game that
fills them (256 KB of PRG and 128 KB of CHR, such as `Castlevania III`). A card tagged `NES` still
replaces the built-in game. Each bitstream takes about a minute.

`make cart` runs the core's [`nes_ines_to_cart.py`](../../../../iadtm_ip/units/consoles/nes/sw/nes_tools/nes_ines_to_cart.py)
into `build/cart/` and copies the core's sources to `build/nes_src/` with the cartridge's include files laid over the
tracked ones (the tracked files stay as they are). The CHR ROM is split into the two pattern planes
(`nes_chr_lo.hex`, `nes_chr_hi.hex`) by
[`scripts/chr_init_to_hex.py`](scripts/chr_init_to_hex.py). `build/nes_src/nes_zedboard_rom.svh`
gives the top the PRG image's path and size. The ROM path may contain spaces; ROMs are not stored here, and `build/` is
not committed.

The core is built with `NES_EXTERNAL_PRG` (the PRG ROM outside the core, here a block RAM read two system clocks after
the address, well inside the 14 system clocks before the CPU samples it), `NES_SYNC_CHR` and `NES_FRAME_BUFFER`. The
frame buffer and its palette are [`hdl/nes_frame_buffer.sv`](hdl/nes_frame_buffer.sv) and
[`hdl/nes_palette.sv`](hdl/nes_palette.sv) (generic RTL).

Cartridges: mappers 0, 1, 2, 3, 4, 5 (MMC5), 7 and 9 (MMC2). The block RAM sets the size limit: a PRG ROM of up to 256 KB and a
CHR ROM of up to 128 KB (256 KB + 128 KB fills 120.5 of the 140 tiles with the frame buffers and the console's RAMs).

## Games from the SD card

The core is built with `NES_RUNTIME_CART`
([`nes_runtime_cart.svh`](../../../../iadtm_ip/units/consoles/nes/hdl/nes_runtime_cart.svh)): every mapper is in the
bitstream and the game's iNES header picks one at run time. The PRG block RAM is always 256 KB and the CHR planes 128 KB,
each masked to the game's size so a smaller game's banks mirror. CHR RAM is used when the game has no CHR ROM. The
cartridge built in at `make bit` (`NES_ROM`) is what runs without a card.

After each power-up and each BTNC the shared [`zedboard_sd_loader`](../hdl/zedboard_sd_loader.sv) reads an SD card in a
Digilent PmodSD in JA while the console waits. With an image tagged `NES` it writes three files:

| Address | File ([`sw/nes_sd_files.py`](sw/nes_sd_files.py)) | Goes to |
| --- | --- | --- |
| `0x00000` | `prg.bin` | The PRG block RAM |
| `0x40000` | `chr.bin` (none for a CHR RAM game) | The core's CHR pattern planes |
| `0x60000` | `header.bin` (the 16-byte iNES header) | The settings: mapper, mirroring, CHR RAM, the PRG and CHR sizes |

LD0 blinks fast while the card is read: a 256 KB + 128 KB game takes about a second at 6.25 MHz. LD5 lights when the
game came from the card. A card without an image tagged `NES`, or no card, leaves the built-in game.

```sh
make sd_image SD_ROM=<game.nes>                                  # build/sd/nes_sd.img
sudo dd if=build/sd/nes_sd.img of=/dev/sdX bs=1M conv=fsync      # check sdX first; erases the card
```

[`sw/nes_sd_files.py`](sw/nes_sd_files.py) refuses games the board cannot run:
- other mappers;
- PRG over 256 KB or CHR over 128 KB, or sizes that are not powers of two;
- four-screen nametables;
- NES 2.0 headers that use what iNES 1.0 cannot say (a mapper above 255, a submapper, a size
  MSB). Other NES 2.0 headers, as most current dumps have, are read and written to the card as iNES 1.0.

A trainer is dropped. Unlike the build-time converter, which keeps one 16 KB bank of a 32 KB mapper 0 game, a mapper 0
game from the card has its whole 32 KB.

The core's benches run from [`iadtm_ip/units/consoles/nes`](../../../../iadtm_ip/units/consoles/nes/README.md);
`make nes_mapper5_check` there is the MMC5 bench, `make nes_mapper9_check` the MMC2's.

## Board connections

| Board | Use |
| --- | --- |
| VGA | Picture: 640 x 480 at 59.5 Hz, the 256 x 240 frame doubled and centred, 4 bits a colour |
| HPH OUT, LINE OUT | Sound: the APU's mix minus its average (DC blocker, about 1 Hz), 16 bits at 48.83 kHz, the same on both channels, through the ADAU1761 ([`adau1761_out`](../../../../iadtm_ip/units/peripheral/adau1761/README.md)) |
| BTNU / BTND / BTNL / BTNR | Pad Up / Down / Left / Right |
| SW0 / SW1 (up = pressed) | Pad A / B |
| SW7 (up = pressed) | Pad Start. Select is on the USB controllers only (it was SW6 until 2026-12-21) |
| SW5 + BTNU / BTND | Volume ([`zedboard_volume`](../hdl/zedboard_volume.sv), as on every ZedBoard console): with SW5 up, BTNU / BTND step it 3 dB up and down (16 levels, mute to 0 dB, -12 dB after configuration) instead of the D-pad's Up and Down, and the LEDs show the level as a bar |
| SW6 + BTNU / BTND | Scanlines ([`zedboard_scanlines`](../hdl/zedboard_scanlines.sv), as on every ZedBoard console): with SW6 up, every second VGA line is darkened for an interlaced look, and the dark lines swap every frame (`ALTERNATE`, since 2026-12-21: nearer to real interlace, with a 30 Hz flicker); the timing stays 640 x 480 progressive. BTNU / BTND step the amount up and down (16 levels, none to black, level 8 (47% brightness) after configuration) instead of the D-pad's Up and Down, and the LEDs show it as a bar. SW6 down turns it off and keeps the level. With SW5 up too, the buttons and LEDs are the volume's |
| USB controllers (iCESugar PMOD-USBHOST in JC) | SNES-style USB controllers through [`../hdl/zedboard_usb_pad.sv`](../hdl/zedboard_usb_pad.sv), beside the buttons and switches: A or X = A, B or Y = B, Select, Start, the D-pad. LD6 lights when one is ready. A single controller is player 1 in either socket; with two, the top socket is player 1 and the bottom one player 2 |
| SW2-SW4 | Not used (until 2026-12-08 SW2 and SW3 were the volume) |
| PmodSD in JA | The game's SD card (above) |
| BTNC | Reset; the SD card is read again |
| LD0 | Blinks every 30 NES frames (about once a second); fast while the SD card is read |
| LD2 | The audio codec is set up (every I2C write acknowledged) |
| LD3 | The codec never answered (three attempts); should stay off |
| LD4 | SD card error (a card that answered, then failed) |
| LD5 | The game came from the SD card |
| LD7 | MMCM locked |

The codec's MCLK is the 25 MHz clock (512 x fs, no codec PLL), so fs = 48.83 kHz. Its headphone and line outputs are
fixed at 0 dB; the level is set in the FPGA (SW5 and BTNU / BTND, above). Not modelled: the MMC5's own sound
channels (Castlevania III US does not use them).

## Board test

With `Castlevania III - Dracula's Curse`, built with `make bit NES_ROM=<path to the .nes>`:

1. All switches (SW0-SW7) down (the volume at its quietest). Monitor on VGA, headphones in HPH OUT, PROG USB to the
   host, power on.
2. `make program`.
3. LD7 on, LD0 blinking about once a second, LD2 on, LD3 off.
4. The intro: a film strip with sprocket holes down both sides scrolls up; after about ten seconds Dracula's castle
   appears in a frame. Music plays in both ears; with SW5 up, BTNU raises it and BTND lowers it (3 dB a press, the LEDs a bar).
5. SW7 up, then down (Start): the title / game-start screens.
6. In play: the D-pad buttons move Trevor; SW0 up, then down (A): he jumps; SW1 (B): he attacks.
7. Plug a USB controller into the PMOD-USBHOST in JC: LD6 comes on, and the controller plays Trevor.
8. SW6 up: every second line goes darker (which lines changes every frame, so they flicker slightly), the LEDs show four lit; BTNU darkens them to black, BTND lightens them
   until the picture is as before. The picture must not shift or lose sync as SW6 moves. SW6 down: normal picture.
9. BTNC: back to the intro.

From the SD card: `make sd_image SD_ROM=<game.nes>`, write the image to a card, put it in the PmodSD in JA, and press
BTNC (or `make program`). LD0 blinks fast for a moment, LD5 comes on, and the game starts. Try one game of each
mapper you have; a card with the same `Castlevania III` over a bitstream built with another game should play as in
steps 4-9.

### The MMC2 and `Punch-Out!!` (`FEAT-094`)

With the MMC2 test ROM built in (`make $PWD/build/mmc2_latch.nes`, then `make bit NES_ROM=$PWD/build/mmc2_latch.nes`,
the 2026-12-19 build):

1. No card, `make program`: a still picture of densely patterned tiles over the whole 256 x 240 window, with light blue
   showing through everywhere and two short slants of sprites. It should not flicker or change from frame to frame.
2. `make sd_image SD_ROM=<Punch-Out!!.nes>`, write the card, put it in JA and press BTNC: LD5 comes on and the game
   starts. Look at the large opponent and the crowd during a fight: those use the CHR latches. A wrong latch
   shows as blocks of the wrong tiles.
3. `Super Mario Bros. 3` again (MMC3), and any game with a sky: the backdrop is now its own colour, not black.
