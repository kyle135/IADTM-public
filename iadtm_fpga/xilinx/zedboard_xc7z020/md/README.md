# Mega Drive / Genesis on the ZedBoard

![MD on the ZedBoard: block diagram](doc/md_zedboard_blocks.png)

<sub>Drawn by [`../doc/block_diagrams.py`](../doc/block_diagrams.py).</sub>

The [Mega Drive core](../../../../iadtm_ip/units/consoles/md/README.md) on the ZedBoard (its Gate 10). The ZedBoard is
the project's sign-off board for functionality: the Mega Drive counts as working on hardware when this image runs on
it. The cartridge ROM (up to 4 MB) is in the Zynq PS's DDR, read through a 64 KB cache in block RAM; the processing
system is used for nothing but its DDR. The line-doubled picture goes to the 12-bit VGA port, the stereo sound through
the ADAU1761 codec, and the buttons, switches and USB controllers act as the pads.

| Field | Value |
| --- | --- |
| Status | **Hardware Verified** (2026-12-16): Streets of Rage 3 loads from the SD card and plays with its picture, YM2612 and PSG music and a USB controller; the demo cartridge's bars, tone, pad (USB controller, buttons and switches) and SW5 volume work. The image was rebuilt on 2026-12-20 with `mot_68000` rev 1.40 (TAS as one bus cycle) and work RAM that ignores TAS's write, timing met, and again on 2026-12-24 with rev 1.46: that build runs Streets of Rage 3, loaded over JTAG, with picture, music and a USB controller. `make sim_check` runs `md_zed_core` in Verilator with a modelled DDR (random handshakes and read latency) holding the demo cartridge: the picture through the line doubler, the bars scrolling one pixel a frame and turning round when BTNR is held, the PSG tone at md's output, the cartridge copied from a modelled SD card into the DDR byte for byte, and md held in reset without a cartridge descriptor |
| FPGA | Zynq-7000 `XC7Z020-1CLG484C` (Vivado part `xc7z020clg484-1`) |
| Toolchain | Vivado 2024.2, non-project flow (`iadtm_ip/tools/run_xilinx_impl.tcl`); xsdb for `make program` |
| Top level | [`hdl/md_zedboard_top.sv`](hdl/md_zedboard_top.sv) (MMCM, PS7, MCLK) around [`hdl/md_zed_core.sv`](hdl/md_zed_core.sv), with [`hdl/md_ddr_cart.sv`](hdl/md_ddr_cart.sv), [`hdl/md_vga_doubler.sv`](hdl/md_vga_doubler.sv) and the shared [`../hdl/zedboard_ps7_hp0.sv`](../hdl/zedboard_ps7_hp0.sv) |
| Constraints | [`syn/md_zedboard.xdc`](syn/md_zedboard.xdc) |
| Clocks | One MMCM, VCO 100 MHz x 23.625 / 2 = 1,181.25 MHz: / 22 = 53.693182 MHz, the master clock (NTSC 53.693175 MHz, +0.13 ppm); / 44 = 26.846591 MHz, the codec's clock and MCLK |
| Resources | 22,774 LUTs (43%), 13,501 registers (13%), 67.5 of 140 block RAM tiles (48%) (2026-12-24, `mot_68000` rev 1.46: WNS +0.795 ns, WHS +0.037 ns; Streets of Rage 3 run on the board from JTAG) |
| Timing | Setup slack 0.410 ns, hold 0.029 ns at 53.69 MHz (2026-12-20, `mot_68000` rev 1.40; rev 1.39 had 0.353 ns, and the build run on the board on 2026-12-16 had 1.020 ns), with the 68000's documented 3-cycle multicycle (its registers to its registers; enables never fewer than 3 clocks apart) and a 2-cycle one for the Z80 (MCLK/15). Worst path: the VDP's bus request to the Z80 bus's state. Without the multicycles, in an earlier build: -8.129 ns (the 68000's opcode register to its read-ahead address) and then -0.179 ns (the Z80) |

## Build and run

```sh
make bit                       # Synthesis, place and route, bitstream (only if timing is met)
make program                   # ps7_init, the demo cartridge into the DDR, the bitstream: xsdb over J17 ("PROG")
make program MD_ROM=<game.bin> # The same with a cartridge image of up to 4 MB
make sim [SIM_FRAMES=6]        # Verilator: md_zed_core with a modelled DDR; build/sim/frame.ppm is the last frame
make sim_check                 # sim, then from an SD card image, with BTNR held, with no descriptor
make sd_image [MD_ROM=...]     # build/sd/md_sd.img, the card for the PmodSD in JA
```

`make program` runs the shared [`../tcl/ps7_program.tcl`](../tcl/ps7_program.tcl) with xsdb and the ZedBoard
`ps7_init.tcl` that Vivado ships: it sets up the PS and its DDR, writes the cartridge into the DDR with the Cortex-A9
stopped, then loads the bitstream and releases the PL. The PS setup is lost at power-off, so run `make program` again
after each power cycle. The boot-mode jumpers should select JTAG, or the ZedBoard's own SD slot should hold no
bootable card. The bitstream does not depend on the cartridge: change games with `make program MD_ROM=...` alone.

`MD_ROM` is a raw image (`.bin`, `.md` or `.gen`, byte 0 of the cartridge first; an interleaved `.smd` with a copier
header is refused). ROMs are not stored here, and `build/` is not committed. Without `MD_ROM` the cartridge is
[`sw/md_zed_demo.s`](sw/md_zed_demo.s), assembled with `mot_68000`'s vasm.

## The SD card

The cartridge normally comes from an SD card in a Digilent PmodSD in JA. After each power-up and each BTNC the shared
[`zedboard_sd_loader`](../hdl/zedboard_sd_loader.sv) reads the card while the console is held in reset and writes its
files into the PS DDR through [`zedboard_ddr_writer`](../hdl/zedboard_ddr_writer.sv). LD0 blinks fast while it reads.
Then the console boots from the DDR as below. A card without an image tagged `MD` (an ordinary card, another
console's card, or no card) is left alone, and whatever `make program` wrote is used instead.

```sh
make sd_image MD_ROM=<game.bin>                                  # build/sd/md_sd.img
sudo dd if=build/sd/md_sd.img of=/dev/sdX bs=1M conv=fsync       # check sdX first; erases the card
```

The image ([`../sw/zedboard_sd_image.py`](../sw/zedboard_sd_image.py)) is block 0, holding the marker `IADTMIMG`, the
tag and a table of files with their DDR addresses, then the files. The loader uses the card commands of the
Hardware Verified SNES loader, then one multi-block read (CMD18) at 8.95 MHz: a 4 MB cartridge takes about 5 seconds.
`make program` is still needed after each power-up, because only `ps7_init` (xsdb) sets up the PS DDR.

## The cartridge in the PS DDR

[`sw/md_cart_image.py`](sw/md_cart_image.py) makes two files, which `make program` writes into the DDR:

| DDR address | File | Contents |
| --- | --- | --- |
| `0x1000_0000` | `build/cart/rom.bin` | The ROM, padded to a power of two (2 KB to 4 MB) the way a cartridge's address lines repeat it |
| `0x1040_0000` | `build/cart/desc.bin` | 16 bytes: `IADTM-MD`, then the ROM's size in 16-bit words less 1 (32 bits, big-endian), then zeros |

After each reset (power-up, BTNC) `md_zed_core` waits for the PS to release the PL (`FCLK_RESET0_N`), reads the
descriptor through the cache, and with the marker gives its size to `md_cart` as the ROM mask and starts the console.
Without the marker the console stays in reset and LD5 lights.

[`md_ddr_cart`](hdl/md_ddr_cart.sv) is `snes_ddr_cart`'s read side (Hardware Verified on the SNES image) with 16-bit
big-endian words and an 8 MB window: a 64 KB direct-mapped cache of 32-byte lines; a hit answers a clock after the
address, a miss fetches the line with one 4-beat burst from S_AXI_HP0 while `md_cart` holds md's bus cycle (its ROM
ready). A read the HP port does not answer within 2^20 clocks (20 ms), or answers with an error, lights LD4; the usual
cause is a bitstream loaded without `ps7_init`.

The cartridge's battery RAM (up to 64 KB, from its header, as `md_cart` builds it) is block RAM and is lost at
power-off.

## Picture

[`md_vga_doubler`](hdl/md_vga_doubler.sv) stores each of md's lines (3,420 master clocks, 256 or 320 pixels) and
shows it twice during the next: VGA at 31.4 kHz and 59.92 Hz, 524 lines (448 or 480 of them picture), 1,280 clocks of
picture a line in both H32 and H40 (a pixel every 5 or 4 clocks). md's 4-bit colours go straight to the port.

## Board connections

| Board | Use |
| --- | --- |
| VGA | Picture (above) |
| PmodSD in JA | The cartridge's SD card (above) |
| HPH OUT, LINE OUT | Sound: md's stereo mix after the volume, through the ADAU1761 ([`adau1761_out`](../../../../iadtm_ip/units/peripheral/adau1761/README.md)) at fs = MCLK / 512 = 52.43 kHz |
| BTNU / BTND / BTNL / BTNR | Pad 1 Up / Down / Left / Right |
| SW0 / SW1 / SW2 (up = pressed) | Pad 1 A / B / C |
| SW3 / SW4 (up = pressed) | Pad 1 X / Y (6-button) |
| SW7 (up = pressed) | Pad 1 Start |
| BTNC with BTNU | Hold BTNU while BTNC is pressed and released: both pads are 6-button pads until the next reset. BTNC alone: 3-button (this was SW6 until 2026-12-21) |
| SW5 + BTNU / BTND | Volume ([`zedboard_volume`](../hdl/zedboard_volume.sv), as on every ZedBoard console): with SW5 up, BTNU / BTND step it 3 dB up and down instead of the D-pad's Up and Down, and the LEDs show the level as a bar |
| SW6 + BTNU / BTND | Scanlines ([`zedboard_scanlines`](../hdl/zedboard_scanlines.sv), as on every ZedBoard console): with SW6 up, every second VGA line is darkened for an interlaced look; the timing does not change. BTNU / BTND step the amount up and down (16 levels, none to black, level 8 (47% brightness) after configuration) instead of the D-pad's Up and Down, and the LEDs show it as a bar. With SW5 up too, the buttons and LEDs are the volume's. Added 2026-12-21: simulated only, no bitstream built with it yet |
| USB controllers (iCESugar PMOD-USBHOST in JC) | SNES-style USB controllers through [`../hdl/zedboard_usb_pad.sv`](../hdl/zedboard_usb_pad.sv): the first is pad 1 (with the buttons), the second pad 2. Y = A, B = B, A = C, L = X, X = Y, R = Z, Select = Mode, Start = Start. LD6 lights when one is ready |
| BTNC | Reset (the descriptor is read again) |
| LD0 | Blinks every 30 frames (about once a second); fast while the SD card is read |
| LD1 | md is running |
| LD2 | The audio codec is set up |
| LD3 | The codec never answered (three attempts); should stay off |
| LD4 | SD card error (a card that answered, then failed) or DDR error |
| LD5 | No cartridge descriptor in the DDR |
| LD7 | MMCM locked |

## Board test

With the demo cartridge:

1. All switches (SW0-SW7) down. Monitor on VGA, headphones in HPH OUT, PROG USB to the host, power on.
2. `make program`.
3. LD7, LD1 and LD2 on, LD0 blinking about once a second, LD3, LD4 and LD5 off.
4. Five of eight colour bars (white, yellow, cyan, green, magenta, then red, blue, grey) fill the screen and move left
   one pixel a frame, with a dark line every 8 lines; a 440 Hz tone plays. With SW5 up, BTNU raises it and BTND lowers it.
5. BTNR: the bars move right; BTNL: left again. BTNU / BTND (SW5 down): they move up / down while held (the dark lines show it).
6. SW1 up (B): the tone rises to 554 Hz; SW2 up (C): 659 Hz; SW7 up (Start): silence.
7. A USB controller in JC: LD6 on; its D-pad and buttons do the same.
8. BTNC: the bars start again from their first position.

Then a game from the SD card: `make sd_image MD_ROM=<game.bin>`, write the image to a card, put it in the PmodSD in
JA, then `make program` (or BTNC if the PS is already set up). LD0 blinks fast while the card is read, then the game
starts. Without the card, `make program MD_ROM=<game.bin>` loads the game over JTAG instead.
