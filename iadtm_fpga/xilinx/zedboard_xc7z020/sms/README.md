# Sega Master System on the ZedBoard

![SMS on the ZedBoard: block diagram](doc/sms_zedboard_blocks.png)

<sub>Drawn by [`../doc/block_diagrams.py`](../doc/block_diagrams.py).</sub>

The [SMS core](../../../../iadtm_ip/units/consoles/sms/README.md) on the ZedBoard's programmable logic (no processing
system). The ZedBoard is the project's sign-off board for functionality: the SMS counts as working on hardware when
this image runs on it. The cartridge ROM is a block RAM in the top, the picture goes straight from the core's 640 x
480 raster to the board's 12-bit VGA port, the PSG goes through the board's ADAU1761 codec to the headphone and
line-out jacks, and the buttons, switches and USB controllers act as the pads.

| Field | Value |
| --- | --- |
| Status | **Simulation Verified** (2026-12-14): `make sim` runs the whole top in Verilator with the default ROM (the ball on a black screen, the PSG tone reaching the codec's sample, 640 x 480 timing); `make sim_check` also loads a different ROM from a modelled SD card and finds it in the block RAM byte for byte, the console running it. **Hardware Verified** (2026-12-16): `Alex Kidd in Miracle World` loaded from the SD card (LD5), its title, attract mode and play with a correct picture (background and sprites), its music, the USB controller and the SW5 volume, as reported by the user. Setup slack 12.436 ns. The first board build showed the game torn into stripes and without sprites: three renderer bugs, fixed in the core (see its README) |
| FPGA | Zynq-7000 `XC7Z020-1CLG484C` (Vivado part `xc7z020clg484-1`) |
| Toolchain | Vivado 2024.2, non-project flow (`iadtm_ip/tools/run_xilinx_impl.tcl`) |
| Top level | [`hdl/sms_zedboard_top.sv`](hdl/sms_zedboard_top.sv) |
| Constraints | [`syn/sms_zedboard.xdc`](syn/sms_zedboard.xdc) |
| Clocks | 25 MHz from the MMCM (VCO 1000 MHz, / 40): the whole console (VGA counters, renderer) and its CPU clock (/ 7, 3.571 MHz), as on the ML505 image; the codec's MCLK |
| Resources | Not yet measured. A 512 KB cartridge takes 128 of the 140 block RAM tiles, the console's VRAM, CRAM and work RAM about 7 more |

## Build and run

```sh
make bit [SMS_ROM=<game.sms>]                 # Convert the cartridge, then synthesis, place and route, bitstream
make program                                  # Load it over the J17 ("PROG") USB-JTAG port
make sim [SMS_ROM=<game.sms>] SIM_FRAMES=6    # Verilator: the whole top; build/sim/frame.ppm is the last frame
make sim_check                                # sim, then a different ROM from a modelled SD card
make sd_image SD_ROM=<game.sms>               # build/sd/sms_sd.img, the card for the PmodSD in JA
```

`make cart` converts the cartridge with the core's
[`sms_rom_to_hex.py`](../../../../iadtm_ip/units/consoles/sms/sw/sms_tools/sms_rom_to_hex.py) into `build/cart/`
(padded to a power of 2, 64 KB to 512 KB; a smaller image is mirrored), and `build/cart/sms_zedboard_rom.svh` gives
the top the image's path and size. Without `SMS_ROM` the cartridge is the core's
[`ball_bounce.c`](../../../../iadtm_ip/units/consoles/sms/sw/ball_bounce.c) built by SDCC with `VBLANK_SYNC=1` and
`PSG_TONE=1`: a 16 x 8 ball that moves one pixel a frame, and a steady tone on PSG channel 0. The ROM path may
contain spaces; ROMs are not stored here, and `build/` is not committed.

The core is built with `SMS_EXTERNAL_ROM` (the ROM outside the core, here a block RAM read two clocks after the
address, well inside the seven clocks of a CPU T-state) and `SMS_EXTERNAL_PAD`.

`make sim` fails if the picture is one colour, the syncs do not have the 640 x 480 periods, LD7 is off, or (with the
default ROM) the codec's sample stays silent.

## The SD card

Games come from an SD card in a Digilent PmodSD in JA, so the bitstream does not have to be rebuilt for each one. The
cartridge block RAM is always 512 KB. It starts with the built-in ROM (`SMS_ROM` at `make bit`, by default the ball).
After each power-up and each BTNC the shared [`zedboard_sd_loader`](../hdl/zedboard_sd_loader.sv) reads the card
while the console waits. With an image tagged `SMS`, its file replaces the ROM, and the address is masked to the file's
size rounded up to a power of two, so a smaller ROM is mirrored. LD0 blinks fast while the card is read (about a
second for 512 KB at 4.17 MHz), and LD5 lights when the ROM came from the card. A card without such an image, or no
card, leaves the built-in ROM.

```sh
make sd_image SD_ROM=<game.sms>                                  # build/sd/sms_sd.img
sudo dd if=build/sd/sms_sd.img of=/dev/sdX bs=1M conv=fsync      # check sdX first; erases the card
```

## Board connections

| Board | Use |
| --- | --- |
| VGA | Picture: 640 x 480 at 59.5 Hz from the core's raster, 4 bits a colour (the SMS's 2 bits a colour, repeated) |
| HPH OUT, LINE OUT | Sound: the PSG's mix minus its average (DC blocker, about 1 Hz), 16 bits at 48.83 kHz, the same on both channels, through the ADAU1761 ([`adau1761_out`](../../../../iadtm_ip/units/peripheral/adau1761/README.md)) |
| BTNU / BTND / BTNL / BTNR | Pad 1 Up / Down / Left / Right |
| SW0 / SW1 (up = pressed) | Pad 1 button 1 / button 2 |
| SW7 (up = pressed) | Pause (NMI) |
| SW5 + BTNU / BTND | Volume ([`zedboard_volume`](../hdl/zedboard_volume.sv), as on every ZedBoard console): with SW5 up, BTNU / BTND step it 3 dB up and down instead of the D-pad's Up and Down, and the LEDs show the level as a bar |
| SW6 + BTNU / BTND | Scanlines ([`zedboard_scanlines`](../hdl/zedboard_scanlines.sv), as on every ZedBoard console): with SW6 up, every second VGA line is darkened for an interlaced look, and the dark lines swap every frame (`ALTERNATE`, since 2026-12-21: nearer to real interlace, with a 30 Hz flicker); the timing does not change. BTNU / BTND step the amount up and down (16 levels, none to black, level 8 (47% brightness) after configuration) instead of the D-pad's Up and Down, and the LEDs show it as a bar. With SW5 up too, the buttons and LEDs are the volume's. Added 2026-12-21: simulated only, no bitstream built with it yet |
| USB controllers (iCESugar PMOD-USBHOST in JC) | SNES-style USB controllers through [`../hdl/zedboard_usb_pad.sv`](../hdl/zedboard_usb_pad.sv): B or Y = button 1, A or X = button 2, Start = Pause, the D-pad. LD6 lights when one is ready. A single controller is player 1 in either socket; with two, the bottom one is player 2 (ports `$DC` and `$DD`, through the core's `sms_joypad`) |
| SW2-SW4 | Not used |
| PmodSD in JA | The game's SD card (above) |
| BTNC | Reset; the SD card is read again |
| LD0 | Blinks every 30 frames (about once a second); fast while the SD card is read |
| LD4 | SD card error (a card that answered, then failed) |
| LD5 | The ROM came from the SD card |
| LD1 | Pause held |
| LD2 | The audio codec is set up (every I2C write acknowledged) |
| LD3 | The codec never answered (three attempts); should stay off |
| LD7 | MMCM locked |

The codec's MCLK is the 25 MHz clock (512 x fs, no codec PLL), so fs = 48.83 kHz. The core's PSG divides by 32N like the
SN76489, so a tone is 3.571 MHz / (32N): 0.2% below an NTSC console's.

## Board test

With the default cartridge (`make bit`, then `make program`):

1. All switches (SW0-SW7) down (the volume at its quietest). Monitor on VGA, headphones in HPH OUT, PROG USB to the
   host, power on.
2. `make program`.
3. LD7 on, LD0 blinking about once a second, LD2 on, LD3 off.
4. A blue ball moves across a black screen and bounces off the edges; a steady tone plays in both ears. With SW5 up,
   BTNU raises it and BTND lowers it (3 dB a press, the LEDs a bar).
5. SW7 up: LD1 on (Pause).
6. BTNC: the ball starts again from its first position.

Then a game (`make bit SMS_ROM=<path>`) for the pads: the D-pad buttons and SW0 / SW1, and a USB controller in the
PMOD-USBHOST in JC (LD6 on).
