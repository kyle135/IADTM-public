# Neo Geo AES on the ZedBoard

![NG on the ZedBoard: block diagram](doc/ng_zedboard_blocks.png)

<sub>Drawn by [`../doc/block_diagrams.py`](../doc/block_diagrams.py).</sub>

The [Neo Geo core](../../../../iadtm_ip/units/consoles/ng/README.md) on the ZedBoard (its Gate 10). The ZedBoard is the
project's sign-off board for functionality: the Neo Geo counts as working on hardware when this image runs on it. The
cartridge's five ROMs and the system ROM are in the Zynq PS's DDR, read through caches in block RAM on a clock four
times the console's; the processing system is used for nothing but its DDR. The line-doubled picture goes to the
12-bit VGA port, the sound through the ADAU1761 codec, and the buttons, switches and USB controllers act as the
controllers.

| Field | Value |
| --- | --- |
| Status | **Hardware Verified** (2026-12-16): `Samurai Shodown IV` (P 5 MB, C 32 MB, V 10 MB) with the US AES system ROM (`neo-epo.bin`) loads from the SD card (about a minute for 56 MB) and plays with its picture, sound, a USB controller and the SW5 volume. The image was rebuilt on 2026-12-21 (19:42) with `mot_68000` rev 1.42, `ng_lspc`'s timer reload and auto-animation fixes, ymfm's ADPCM level and alignment, the cartridge hardware of `Metal Slug 3`, `Garou` and `Metal Slug X`, and the SW6 scanlines (then alternating), timing met. **On the board on 2026-12-23**, with that image, `Garou` (SMA chip), `Metal Slug X` (its protection chip) and `Metal Slug 3` (SMA chip) each load from the SD card and run with picture, sound and a USB controller, as reported by the user; `Garou`'s seven files were read back from the DDR over xsdb and match the card image. **On 2026-12-24** an image with `mot_68000` rev 1.46 (built from `68123697`, before the SD clock went back to 12.08 MHz in CHANGELOG 7.41) ran `Metal Slug 3` from JTAG with picture, music and a USB controller, as reported by the user; the SD card was not used. In simulation all three run ([Gate 9](../../../../iadtm_ip/units/consoles/ng/doc/NG_GATES.md#gate-9-compatibility)). Simulation: `make sim_check` runs `ng_zed_core` in Verilator with a modelled DDR (WRAP and INCR bursts, several in flight, random handshakes and latency): the demo's colour bars through the line doubler, moving one pixel a frame and turning round when BTNR is held, the Z80's tone, the ROMs copied from a modelled SD card (and read again after BTNC), and ng held in reset without a descriptor. `make stress_check` (96 sprites changing tile on the same lines over a random 4 MB C ROM) has no late sprite row up to about 56 fast clocks (580 ns) from a burst's address to its first beat. `make banks_check` runs a self-written program on the three SMA chips' P ROM banks and a 512 KB S ROM, on `Metal Slug X`'s chip, then on an image laid out as before 2026-12-19. |
| FPGA | Zynq-7000 `XC7Z020-1CLG484C` (Vivado part `xc7z020clg484-1`) |
| Toolchain | Vivado 2024.2, non-project flow (`iadtm_ip/tools/run_xilinx_impl.tcl`); xsdb for `make program`; vasm and SDCC (sdasz80) for the demo |
| Top level | [`hdl/ng_zedboard_top.sv`](hdl/ng_zedboard_top.sv) (MMCM, PS7, MCLK) around [`hdl/ng_zed_core.sv`](hdl/ng_zed_core.sv), with [`hdl/ng_zed_mem.sv`](hdl/ng_zed_mem.sv), [`hdl/ng_zed_cache.sv`](hdl/ng_zed_cache.sv), [`hdl/ng_vga_doubler.sv`](hdl/ng_vga_doubler.sv) and the shared [`../hdl/zedboard_ps7_hp0.sv`](../hdl/zedboard_ps7_hp0.sv) |
| Constraints | [`syn/ng_zedboard.xdc`](syn/ng_zedboard.xdc) |
| Clocks | One MMCM, VCO 100 MHz x 10.875 = 1,087.5 MHz: / 45 = 24.1667 MHz, the master clock and the codec's MCLK (AES 24.167829 MHz, 48 ppm slow); / 11.25 = 96.667 MHz, exactly four times it, for the caches, the AXI port and the VGA output |
| Resources | 21,929 LUTs (41%), 12,348 registers (12%), 100 of 140 block RAM tiles (71%), 12 DSPs (2026-12-24, `mot_68000` rev 1.46); 21,365 LUTs on 2026-12-21. The 2026-12-16 build had 21,963 LUTs and 116 tiles: 16 of them held `zedboard_sd_loader`'s file table, which is in LUT RAM since 2026-12-18 (CHANGELOG 5.22) |
| Timing | Setup slack 0.641 ns, hold 0.027 ns (2026-12-24, `mot_68000` rev 1.46). Before that 1.332 and 0.037 ns (2026-12-21, rev 1.42; 0.529 and 0.021 ns the day before, and 0.293 and 0.020 ns in the build run on the board on 2026-12-16). Worst path on 2026-12-21: the SD loader's file counter to its byte offset, in the 96.67 MHz clock. The master clock's crossing into it has 2.516 ns, and the master clock's own worst path 2.570 ns |

## Build and run

```sh
make bit                       # Synthesis, place and route, bitstream (only if timing is met)
make program                   # ps7_init, the demo into the DDR, the bitstream: xsdb over J17 ("PROG")
make program NG_CART="--bios <bios> --p <p1> [<p2>] --s <s1> --m <m1> --c <c1> <c2> [...] --v <v1> [...]"
make program NG_CART="--bios <bios> --neo <game>.neo"    # or a NeoSD .neo file (bare or zipped)
make sim [SIM_FRAMES=7]        # Verilator: ng_zed_core with a modelled DDR; build/sim/frame.ppm is the last frame
make sim_check                 # sim, from an SD card image, BTNC reloading it, BTNR held, a slower DDR, no descriptor
make sd_image [NG_CART="..."]  # build/sd/ng_sd.img, the card for the PmodSD in JA
make stress_check [STRESS_LAT="+lat_min=n +lat_max=n"]   # Late sprite rows with a C ROM that misses the cache
make -j4 banks_check           # The banks and chips of Metal Slug 3, Garou and Metal Slug X, with a self-written program
```

`make program` runs the shared [`../tcl/ps7_program.tcl`](../tcl/ps7_program.tcl) with xsdb and the ZedBoard
`ps7_init.tcl` that Vivado ships: it sets up the PS and its DDR, writes the seven files below into the DDR with the
Cortex-A9 stopped, then loads the bitstream and releases the PL. The PS setup is lost at power-off: run `make program`
again after each power cycle. The boot-mode jumpers should select JTAG, or the ZedBoard's own SD slot should hold no
bootable card. The bitstream does not depend on the cartridge.

`NG_CART` names a cartridge's ROM files as dumped (MAME's names: `p1`, `p2`, `s1`, `m1`, `c1`/`c2` pairs, `v1`,
`v2`...) and an AES system ROM, for [`sw/ng_cart_image.py`](sw/ng_cart_image.py). The P ROMs and the system ROM are
taken as byte-swapped dumps, as MAME's are. A game needs a real BIOS; ROMs and BIOS files are not stored here, and
`build/` is not committed. The core is an AES: there is no SFIX or SM1, the cartridge's S and M ROMs serve always, and
memory cards and the MVS registers are not built.

Without `NG_CART` the cartridge is the demo, which needs no BIOS:
[`sw/ng_zed_demo.s`](sw/ng_zed_demo.s) runs as the system ROM (vasm), [`sw/ng_zed_demo_z80.s`](sw/ng_zed_demo_z80.s) is
the M ROM (sdasz80), and `ng_cart_image.py demo-gfx` makes its tiles: ten colour bars of twenty chained sprites over a
dark-blue backdrop, moving one pixel a frame, and an SSG tone.

## Metal Slug 3, Garou and Metal Slug X

`ng_cart_image.py` finds the cartridge type in the P ROM and prints it: an SMA chip's own ROM, at `$0C0000-$0FFFFF`,
is in the image as dumped, and its CRC-32 names the chip. `Metal Slug X` is known by its game number and its table of
questions. `--board` with a type below overrides that.
An S ROM over 128 KB turns the S ROM banks on.

| MAME set | Type | P ROM banks |
| --- | --- | --- |
| `mslug3` | `sma-green` | `$2FFFE4` |
| `mslug3a` | `sma-white` | `$2FFFE4` |
| `mslug3h` | `standard` | `$2FFFF0` |
| `garou` | `sma-garou` | `$2FFFC0` |
| `mslugx` | `mslugx` | `$2FFFF0`; its question chip is at `$2FFFE0-$2FFFEF` |

`Metal Slug X` is not encrypted: use its dumps or a `.neo` file. The other two must be **decrypted**: MAME's dumps are
encrypted (the C ROMs, and the P ROMs of the SMA sets) and have no S ROM file, as its data is inside the C ROMs. Nothing
here decrypts them. A `.neo` file of `Metal Slug 3` holds them decrypted, with the P ROM as the 68000 sees it (the fixed
first MiB, then the banks).

For `Garou`, MAME can write the decrypted ROMs from the user's own set, with
[`ng_mame_roms.lua`](../../../../iadtm_ip/units/consoles/ng/sw/ng_mame_roms.lua). `garou.zip` is the set, and MAME's
driver also wants an arcade system ROM, which ngdevkit's `nullbios` provides:

```sh
mkdir dec
MAME_OUT=dec mame garou -bios euro -rp "<directory of garou.zip>;<ngdevkit>/nullbios/rom" \
    -inipath dec -cfg_directory dec -nvram_directory dec \
    -video none -sound none -skip_gameinfo -autoboot_delay 0 \
    -autoboot_script ../../../../iadtm_ip/units/consoles/ng/sw/ng_mame_roms.lua
make sd_image NG_CART="--bios <bios> --p-be --p dec/p.p1 --s dec/s.s1 --m <m1> --c dec/c1.c1 dec/c2.c2 --v <v1> <v2> <v3> <v4>"
```

`--p-be` says that this P ROM is big-endian, not byte-swapped as dumps are. The M and V ROMs are used as dumped.

## The SD card

The cartridge normally comes from an SD card in a Digilent PmodSD in JA. After each power-up and each BTNC the shared
[`zedboard_sd_loader`](../hdl/zedboard_sd_loader.sv) reads the card while the console is held in reset and writes its
files into the PS DDR through [`zedboard_ddr_writer`](../hdl/zedboard_ddr_writer.sv). LD0 blinks fast while it reads.
Then the console boots from the DDR as below. A card without an image tagged `NG` (an ordinary card, another
console's card, or no card) is left alone, and whatever `make program` wrote is used instead.

```sh
make sd_image NG_CART="..."                                  # build/sd/ng_sd.img
sudo dd if=build/sd/ng_sd.img of=/dev/sdX bs=1M conv=fsync       # check sdX first; erases the card
```

The image ([`../sw/zedboard_sd_image.py`](../sw/zedboard_sd_image.py)) is block 0, holding the marker `IADTMIMG`, the
tag and a table of files with their DDR addresses, then the files. The loader uses the card commands of the
Hardware Verified SNES loader, then one multi-block read (CMD18) at 12.08 MHz, about 1.4 MB a second: a 40 MB cartridge takes about half a minute.
`make program` is still needed after each power-up, because only `ps7_init` (xsdb) sets up the PS DDR.

BTNC holds the DDR side until no read burst is outstanding, then resets it with the loader, so a new card is read and
the caches start empty.

## The ROMs in the PS DDR

[`sw/ng_cart_image.py`](sw/ng_cart_image.py) writes the files, each padded to a power of two the way a cartridge's
address lines repeat it, and `make program` writes them here:

| DDR address | File | Contents | Cache |
| --- | --- | --- | --- |
| `0x1000_0000` | `c.bin` | C ROM, up to 64 MB: each sprite tile row as the 8 bytes `ng_sprite` takes, so a tile is 128 bytes | 64 KB of whole tiles; a miss fetches the tile with a 16-beat WRAP burst that starts at the row asked for |
| `0x1400_0000` | `p.bin` | P ROM, up to 16 MB, big-endian words, P1 then P2 | 16 KB, 32-byte lines |
| `0x1500_0000` | `v.bin` | V ROM, up to 16 MB (ADPCM-A and ADPCM-B both read it) | 4 KB each for ADPCM-A and -B |
| `0x1602_0000` | `m.bin` | M ROM, up to 512 KB | 4 KB |
| `0x1610_0000` | `bios.bin` | System ROM, 128 KB, big-endian words | Copied whole into block RAM at reset |
| `0x1620_0000` | `desc.bin` | `IADTM-NG`, the masks (P words, C tiles, V bytes, M bytes, S tiles, each less 1), then the flags: D1-D0 the cartridge type, D4 S ROM banked, D8 S ROM at `0x1630_0000` | Read at reset |
| `0x1630_0000` | `s.bin` | S ROM, up to 512 KB: each fix tile row as the 4 bytes `ng_fix` takes | 8 KB |

Images made before 2026-12-19 have flags of 0 and a 128 KB S ROM at `0x1600_0000`; they still work. The bitstream of
2026-12-16 does not show the text of a newer image, as it looks for the S ROM at the old address.

After each power-up `ng_zed_mem` waits for the PS to release the PL (`FCLK_RESET0_N`) and clears the caches' tags,
reads the descriptor, copies the system ROM into block RAM (ng reads it with no wait state), and then lets ng run.
Without the descriptor's marker ng stays in reset and LD5 lights.

**The clock crossing.** ng's ROM ports are requests and acknowledges on the master clock. The caches and the AXI port
run at exactly four times it, from the same MMCM, so each crossing is between related clocks and Vivado times it.
The fast side knows which of its edges follows a master clock edge from a register the master clock toggles. It samples
requests at that edge, and changes an acknowledge only there, so ng sees each one for exactly one clock. A hit answers
two master clocks after the request. The M ROM port answers one later: its address comes straight out of the Z80's
logic, so `ng_zed_mem` registers it on the master clock before the crossing. The Z80 loses no time on a hit.

**The sprite budget.** `ng_sprite` wants each 8-byte row within 12 master clocks (48 fast clocks), or the rest of that
sprite line is dropped. The C cache holds whole tiles, so only a tile's first row can miss, and the miss's burst
brings that row first. The arbiter puts C ahead of S, ADPCM-A, ADPCM-B, M and P (and the boot copy), and keeps up
to four bursts in flight, so a C miss waits at most for the beats of bursts already on their way. The HP port's real
read latency on the board is not known here. In `make stress_check` no row is late up to about 56 fast clocks
(580 ns) from a burst's address to its first beat, and rows start to be dropped from about 60. If the board shows
dropped sprite lines, the fallback is to have `ng_sprite` request rows earlier.

## Picture

[`ng_vga_doubler`](hdl/ng_vga_doubler.sv) stores each of ng's lines (1,536 master clocks, 320 pixels) and shows it
twice during the next, on the fast clock: VGA at 31.47 kHz, 528 lines (448 of them picture), 59.6 Hz, each pixel 7
fast clocks (2,240 of a line's 3,072), with a 3.8 us sync. The top 4 bits of ng's 8-bit colours go to the port.

## Board connections

| Board | Use |
| --- | --- |
| VGA | Picture (above) |
| PmodSD in JA | The cartridge's SD card (above) |
| HPH OUT, LINE OUT | Sound: ng's stereo mix (FM, SSG, ADPCM-A, ADPCM-B) after the volume, through the ADAU1761 ([`adau1761_out`](../../../../iadtm_ip/units/peripheral/adau1761/README.md)) at fs = MCLK / 512 = 47.2 kHz |
| BTNU / BTND / BTNL / BTNR | Player 1 up / down / left / right |
| SW0 / SW1 / SW2 / SW3 (up = pressed) | Player 1 A / B / C / D |
| SW7 (up = pressed) | Player 1 Start. Select is on the USB controllers only (it was SW6 until 2026-12-21) |
| SW5 + BTNU / BTND | Volume ([`zedboard_volume`](../hdl/zedboard_volume.sv), as on every ZedBoard console): with SW5 up, BTNU / BTND step it 3 dB up and down instead of the stick's up and down, and the LEDs show the level as a bar |
| SW6 + BTNU / BTND | Scanlines ([`zedboard_scanlines`](../hdl/zedboard_scanlines.sv), as on every ZedBoard console): with SW6 up, every second VGA line is darkened for an interlaced look; the timing does not change. BTNU / BTND step the amount up and down (16 levels, none to black, level 8 (47% brightness) after configuration) instead of the stick's up and down, and the LEDs show it as a bar. With SW5 up too, the buttons and LEDs are the volume's. Added 2026-12-21 (6.18). On the board (2026-12-23, the image of 6.80) the stripes look right, as reported by the user; the alternating lines tried in 6.27 only dimmed and greyed the picture on the same monitor. In `ng_zed_core_tb` with `+sw=40` the first copy of each line is unchanged and the second is at 33-47% brightness (45% on average); with `+btn=8` too, 40% |
| USB controllers (iCESugar PMOD-USBHOST in JC) | SNES-style USB controllers through [`../hdl/zedboard_usb_pad.sv`](../hdl/zedboard_usb_pad.sv): the first is player 1 (with the buttons), the second player 2. B = A, A = B, Y = C, X = D, Start, Select. LD6 lights when one is ready |
| SW4 | Not used |
| BTNC | Reset: the SD card is read again |
| LD0 | Blinks every 30 frames (about once a second); fast while the SD card is read |
| LD1 | ng is running |
| LD2 | The audio codec is set up |
| LD3 | The codec never answered (three attempts); should stay off |
| LD4 | SD card error (a card that answered, then failed) or DDR read error |
| LD5 | No cartridge descriptor in the DDR |
| LD7 | MMCM locked |

## Board test

With the demo:

1. All switches (SW0-SW7) down. Monitor on VGA, headphones in HPH OUT, PROG USB to the host, power on.
2. `make program`.
3. LD7, LD1 and LD2 on, LD0 blinking about once a second, LD3, LD4 and LD5 off.
4. Ten colour bars (white, yellow, cyan, green, magenta, red, blue, grey, then white and yellow again) over a dark-blue
   backdrop, moving left one pixel a frame; a 440 Hz tone plays. With SW5 up, BTNU raises it and BTND lowers it.
5. BTNR: the bars move right; BTNL: left again. BTNU / BTND (SW5 down): they move up / down while held.
6. SW1 up (B): the tone rises to 554 Hz; SW2 up (C): 659 Hz; SW3 up (D): silence; SW0 up (A): 440 Hz again.
7. A USB controller in JC: LD6 on; its D-pad and buttons do the same.
8. Any bar with a missing band of lines, or bars that flicker, means sprite rows came late: note it with the game.

Then a game with an AES BIOS from the SD card: `make sd_image NG_CART="..."`, write the image to a card, put it in
the PmodSD in JA, then `make program`. Without the card, `make program NG_CART="..."` loads it over JTAG instead.
With only a card image left, unpack it: block 0 has the file count in byte 16, then from byte 32 four little-endian
words per file (DDR address, length, first block, 0). Give the files to `../tcl/ps7_program.tcl` as `FILE@ADDRESS`
(done for `Metal Slug 3`, 101 MB in 4.6 minutes).
