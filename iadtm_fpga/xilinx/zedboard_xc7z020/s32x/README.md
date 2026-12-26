# Sega 32X on the ZedBoard

![32X on the ZedBoard: block diagram](doc/s32x_zedboard_blocks.png)

<sub>Drawn by [`../doc/block_diagrams.py`](../doc/block_diagrams.py).</sub>

The [32X with its Mega Drive](../../../../iadtm_ip/units/consoles/s32x/README.md) on the ZedBoard (its
[Gate 7](../../../../iadtm_ip/units/consoles/s32x/doc/S32X_GATES.md#gate-7-the-zedboard-image)). The image is the
[Mega Drive's](../md/README.md) with the 32X around the Mega Drive: the same cartridge path, picture, sound, pads and
SD card. This page says what is different; the rest is there. It also runs plain Mega Drive cartridges.

| Field | Value |
| --- | --- |
| Status | **Hardware Verified** (2026-12-20): the [board test](#board-test) passes with the demo (picture, music, pad, volume, both resets), and `After Burner Complete` plays from the DDR, with its title screen and music. Two status bits are wrong on the board; see [Known faults](#known-faults). `make sim_check` runs `s32x_zed_core` in Verilator with modelled DDR ports (random handshakes and latency, the SDRAM's contents random at first) and the demo: every VGA dot is the console's less each colour's lowest bit; both SH-2s run from the SDRAM; the music plays; the cartridge is copied from a modelled SD card byte for byte; BTNC in the middle of an SDRAM burst and the reset button both start it again; without a descriptor the console stays in reset |
| FPGA | Zynq-7000 `XC7Z020-1CLG484C` (Vivado part `xc7z020clg484-1`) |
| Toolchain | Vivado 2024.2, non-project flow (`iadtm_ip/tools/run_xilinx_impl.tcl`); xsdb for `make program` |
| Top level | [`hdl/s32x_zedboard_top.sv`](hdl/s32x_zedboard_top.sv) (MMCM, PS7, MCLK) around [`hdl/s32x_zed_core.sv`](hdl/s32x_zed_core.sv), with the Mega Drive's [`md_ddr_cart`](../md/hdl/md_ddr_cart.sv) and [`md_vga_doubler`](../md/hdl/md_vga_doubler.sv) and the PS1's two-port PS wrapper, [`ps1_zedboard_ps7`](../ps1/hdl/ps1_zedboard_ps7.sv) |
| Constraints | [`syn/s32x_zedboard.xdc`](syn/s32x_zedboard.xdc) |
| Clocks | As the Mega Drive: one MMCM, 53.693182 MHz for the whole console and 26.846591 MHz for the codec. The SH-2s run on the master clock, 3 of every 7 clocks (23.011 MHz) |
| Resources | 47,004 LUTs (88%), 13,220 slices (99%), 22,730 registers (21%), 133 of 140 block RAM tiles (95%), 16 DSPs (2026-12-25, CHANGELOG 7.90, with the SD save write-back; 46,684 LUTs before it on 2026-12-22; 45,837 LUTs with the SCI on 2026-12-20, CHANGELOG 6.10) |
| Timing | Setup slack 0.003 ns, hold 0.035 ns at 53.69 MHz (2026-12-25, CHANGELOG 7.90, `XILINX_IMPL_EXPLORE=1`; 0.125 ns on 2026-12-22), with the Mega Drive's multicycle paths and the SH-2s' 2-cycle ones (no two of their clocks in a row). Worst path: the master SH-2's fetch address to the SH-2 bus's ready flag, then to the cartridge's battery RAM. The slices are nearly all in use, so another build may miss by a little; `XILINX_IMPL_EXPLORE=1 make bit` tries harder, and the placer seed moves timing too |

## Build and run

```sh
make bit                    # Synthesis, place and route, bitstream (only if timing is met)
make program                # ps7_init, the demo cartridge into the DDR, the bitstream: xsdb over J17 ("PROG")
make program ROM=<game.32x> # The same with a cartridge image of up to 4 MB
make read                   # The running console: frame rate, SH-2 program counters, error bits, the SD loader's failed step, the save, DREQ FIFO counts
make sim [SIM_FRAMES=20]    # Verilator: s32x_zed_core with modelled DDR ports; build/sim/frame.ppm is the last frame
make -j5 sim_check          # sim, then from an SD card image, with a save on the card, with BTNC, with the reset button, with no descriptor
make sd_image [ROM=...]     # build/sd/s32x_sd.img, the card for the PmodSD in JA (with a blank save file if the game has one)
```

`ROM` is a raw image (`.32x`, `.bin` or `.md`). Without it the cartridge is the 32X unit's
[demo](../../../../iadtm_ip/units/consoles/s32x/sw/s32x_demo.s), which needs the `sh-elf` toolchain. ROMs are not stored
here, and `build/` is not committed. The bitstream does not depend on the cartridge. The SD card image is tagged `32X`,
so the Mega Drive's image leaves it alone, and the other way round.

## Memory

| DDR address | Contents | Port |
| --- | --- | --- |
| `0x1000_0000` | The cartridge ROM, padded to a power of two, 4 MB at most | `S_AXI_HP0`, through a 64 KB cache |
| `0x1040_0000` | The descriptor, as the Mega Drive's ([`md_cart_image.py`](../md/sw/md_cart_image.py)) | `S_AXI_HP0` |
| `0x1070_0000` | Not in the DDR: the card image's save file, which goes into `md_cart`'s RAM ([below](#saves)) | - |
| `0x1080_0000` | The 32X's SDRAM, 256 KB, in the SH-2's byte order | `S_AXI_HP1` |

The SDRAM has a port of its own, so the SH-2s do not wait for the cartridge's line fills. BTNC and the reset button do
not reach that port: a burst in progress runs to its end. An error on it lights LD4 until the next `make program`. The
frame buffers, the palette and our boot ROMs are in block RAM.

## Saves

A game with battery RAM or a serial EEPROM in its header (`Knuckles' Chaotix` 1 KB, `NBA Jam Tournament Edition`
2 KB) keeps its save on the SD card. `make sd_image` adds a blank save file ([`md_save_file.py`](../md/sw/md_save_file.py),
every byte `$FF`) as the image's third file, at `0x1070_0000`. The loader's bytes for it go into `md_cart`'s RAM
instead of the DDR ([`zedboard_sd_save.sv`](../hdl/zedboard_sd_save.sv)), and its card blocks are remembered. About
0.6 s after the game last writes the RAM, those blocks, and only those, are written back to the card with CMD24
([`zedboard_sd_saver.sv`](../hdl/zedboard_sd_saver.sv)). BTNC writes a pending save first, then reads the card again.
LD0 blinks fast while the card is written, and a refused write lights LD4. `make read` gives the save's blocks, the
saves written and the last one's error. A cartridge loaded over JTAG (`make program`) has no save region, so nothing is
written to a card; its save lasts until the board is programmed again or switched off.

Write a new card image only for a new game: writing the image again erases the save on the card.

## Picture

The 32X has 5 bits a colour and the port 4, so the lowest bit is dropped: a ramp of 32 steps shows 16. The Mega Drive's
own colours are exact, which dithering would spoil.

## Board connections

As the [Mega Drive's](../md/README.md#board-connections), but for:

| Board | Use |
| --- | --- |
| SW5 up + BTNR | The Mega Drive's reset button: the program starts again and the 32X keeps its state. BTNR is not Right while SW5 is up |
| SW6, BTNC with BTNU | The scanlines and the 6-button pads, as the Mega Drive's (2026-12-21: simulated only, no bitstream built with them yet) |
| BTNC | Power off and on: the SD card and the descriptor are read again |
| LD4 | SD card error, or an error on either DDR port |

`make read` shows over JTAG what the LEDs cannot ([`sw/s32x_read.tcl`](sw/s32x_read.tcl)); the console keeps running.
Its last two lines, half a second apart, count the DREQ FIFO's words since reset: pushed by the 68000, refused (FIFO
full or no transfer on), read by an SH-2, and read while empty, then the OR of all words pushed and read and the last
of each. In a game that uses the FIFO, the two ORs and the two last words should match.

## Board test

With the demo cartridge:

1. All switches (SW0-SW7) down. Monitor on VGA, headphones in HPH OUT, PROG USB to the host, power on.
2. `make program`.
3. LD7, LD1 and LD2 on, LD0 blinking about once a second, LD3, LD4 and LD5 off.
4. A red and green checked texture with blue balls turns and zooms over the whole screen. White text is in front of it
   (`IADTM 32X`, the pictures shown and how many a second, about 18 to 25) and the balls' rings in front of the text.
   A bass plays on both sides, a melody on the left and its echo on the right.
5. BTNU / BTND / BTNL / BTNR move the texture; SW0 up (A) turns it faster, then the other way; SW1 up (B) changes the
   colours; SW2 up (C) holds the zoom; SW7 up (Start) sets everything as at first.
6. SW5 up: BTNU and BTND change the volume. BTNR restarts the demo from its first picture, without a click.
7. `make read`: both PCs change and start with `06` most of the time, 59.9 frames a second, and no line is marked.
8. BTNC: the demo starts again.

On 2026-12-20 the demo passed steps 3 to 8, but LD4 was on and `make read` marked two lines: the 68000 halted,
fixed the same day (`BUG-092`, `mot_68000` rev 1.41, now 0 on the board), and the SD card error below.
`make program ROM=<image>` then ran `After Burner Complete` (2 MB, from the DDR): the title screen, the music and the
game, with the pad.

On 2026-12-22 `Knuckles' Chaotix` (3 MB) showed the Mega Drive's planes but none of the 32X's pictures: no HUD,
rings or characters. Every word the SH-2s read from the DREQ FIFO was 0, so the command lists the 68000 sends each
frame arrived empty. Vivado 2024.2 had removed the FIFO's 8 x 16 array from the netlist; it does so only in this whole
design, and the simulation was right. With the array in flip-flops (`s32x_dreq`), the HUD, rings and characters show,
and `make read` gives matching ORs and last words.

## Known faults

| Seen | Why | Issue |
| --- | --- | --- |
| `make read` gives an SD card error, and LD4 is on | The card in JA was one of the PS1's, not tagged `32X`, but the loader stopped with an error before reading the tag. The PS1 image had just used it; not yet looked into. Since 2026-12-24 `make read` prints the step that failed (`SD card: error N`) and whether the card held another console's image, for the next card. On 2026-12-24 the 7.05 bitstream (with `BUG-101`'s sampling at SCLK's fall in `zedboard_sd_loader`) read the card in JA with no error: `SD card: error 0, no 32X image 1, another console's image 1`, so the card is read and skipped as it should be | Fixed by `BUG-101` (2026-12-23), seen on the board 2026-12-24 |

Then a game from the SD card: `make sd_image ROM=<game.32x>` and the steps of the
[Mega Drive's SD card](../md/README.md#the-sd-card).
