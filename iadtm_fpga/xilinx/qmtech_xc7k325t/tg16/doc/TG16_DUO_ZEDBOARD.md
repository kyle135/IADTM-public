# TurboDuo and SuperGrafx on the ZedBoard

> **A record, not instructions.** The TurboDuo moved to the
> [QMTECH XC7K325T board](../README.md) on 2026-12-27, and its ZedBoard build was removed. This is
> its part of the ZedBoard README as it stood then: what was built, measured and tested there. The last commit
> that builds it is `7d7967b1`: check that out in a separate clone and run `make bit DUO=1` or
> `SGX=1` in `iadtm_fpga/xilinx/zedboard_xc7z020/tg16` there. Files
> named here without a link are in that commit.

| Field | Value |
| --- | --- |
| TurboDuo (`DUO=1`) | `hdl/tg16_duo_zedboard_top.sv`: 7,517 LUTs (14%), 57.5 / 140 block RAM tiles, 24 DSPs; setup slack 5.07 ns, hold 0.033 ns, no critical warnings (2026-12-07, with the OLED and volume). **Hardware Verified** 2026-12-07: `Exile` boots from the SD card with its pictures and CD music; the OLED status and the volume work. With the USB pad and the reset fixes (2026-12-09): setup slack 4.93 ns, hold 0.033 ns. **Hardware Verified** 2026-12-09: `Rondo of Blood` played from its name screen into the first stage with the USB pad (direction pad, A, B and Start); 30 loads out of 30 after resets, 8 of the 29 resets between them during a disc read. The game's opening and story scenes take no buttons; Start works at the title, about 2 minutes in. With the cartridge loader (`FEAT-093`, 2026-12-19; **Hardware Verified** 2026-12-19: `Bonk 3`, 1 MB, loads from a 256 MB card and plays its opening, with the System Card in the DDR before it; the DDR read back equals the file. A PS1 card is ignored and the System Card starts. Not run: a disc with this build): 10,476 LUTs (20%), 57.5 / 140 block RAM tiles, 24 DSPs; setup slack 0.70 ns (the CPU's address through the memory map to the work RAM's write port, half a clock), hold 0.046 ns, no critical warnings |
| SuperGrafx (`SGX=1`) | The TurboDuo top built with `TG16_SGX`: no CD unit, a second VDC and the HuC6202 (`FEAT-050`). On the board 2026-12-19: `1941: Counter Attack`, written to the DDR by `make program`, plays with picture, sound and USB pad right, as reported by the user (after the mixing modes were corrected). `Daimakaimura` plays into its first level and `Bonk 3` (1 MB) plays, both loaded the same way. Loading from the SD card is not yet run with this build. 10,136 LUTs (19%), 63 / 140 block RAM tiles, 19 DSPs; setup slack 5.66 ns, hold 0.024 ns, no critical warnings. In simulation (`make duo_sys_check SGX=1`) the SuperGrafx test card from the modelled DDR gives its split picture |

## TurboDuo (`DUO=1`, `FEAT-049`)

The TurboDuo: the core with `CD_ENA` (the Super System Card 3.0 and the CD-ROM² unit). It needs 576 KB beyond the
console, which does not fit the block RAM, so the external cartridge bus goes to the Zynq PS DDR and the disc comes
from an SD card.

```sh
make bit DUO=1                                         # Synthesis, place and route, bitstream
make program DUO=1 TG16_ROM=<syscard3.pce>             # ps7_init, the ROM into the DDR, the bitstream (xsdb)
sudo dd if=<game.img> of=/dev/sdX bs=1M conv=fsync     # The disc, raw from block 0 (the whole card is overwritten)
sudo cmp -n 1048576 /dev/sdX <game.img> && echo SAME   # Check it, after taking the card out and back in
make check                                             # The cartridge, SD and OLED benches
make duo_sys_check SYS_ROM=<syscard3.pce> SYS_DISC=<game.img> SYS_FRAMES=1000 SYS_ARGS="+PAD=400:80,410:00"
```

| Part | How |
| --- | --- |
| Top | `hdl/tg16_duo_zedboard_top.sv` (clock, PS7, codec, LEDs) around [`hdl/tg16_duo_board.sv`](../hdl/tg16_duo_board.sv) (the console, the cartridge bus, the SD disc), with `syn/tg16_duo_zedboard.xdc` |
| ROM, Super RAM, CD RAM | In the PS DDR over S_AXI_HP0 ([`hdl/tg16_ddr_cart.sv`](../hdl/tg16_ddr_cart.sv)): the HuCard image at `0x1000_0000` (1 MB, mirrored by [`sw/tg16_cart_image.py`](../sw/tg16_cart_image.py), written by `make program` with the shared `tcl/ps7_program.tcl`), CD RAM and Super RAM at `0x1010_0000` (256 KB), the Arcade Card's RAM at `0x1020_0000` (2 MB, `FEAT-050`; the build has `AC_ENA`, not yet built or run on the board). A 64 KB direct-mapped, write-through cache in block RAM: a hit answers a clock after the address (no wait at the CPU's 7.16 MHz); a miss fetches a 32-byte line while the CPU waits; writes queue (8 deep) and go out as single bytes, and a miss waits for them. The HuCard can be up to 1 MB |
| Disc | A Digilent PmodSD in JA ([`hdl/tg16_sd_disc.sv`](../hdl/tg16_sd_disc.sv)): the image from [`tg16_cd_image.py`](../../../../../iadtm_ip/units/consoles/tg16/sw/tg16_cd_image.py), raw from block 0; the header is block 0 and sector s blocks 1 + 5 s to 5 + 5 s. SPI at 250 kHz to set the card up, then 5.37 MHz; one CMD17 a block, about 4.3 ms a sector with a quick card (the drive's pace is 16.25 ms a sector, and since 2026-12-06 its sector timer runs from the request, so the card's time overlaps it). Swap discs with BTNC: it resets the console and sets up a new card; a card that is still ready is left as it is (see *Resets and the SD card*) |
| Backup RAM, ADPCM RAM | Block RAM (the backup RAM is lost at power-off) |
| Sound | The mix of PSG, CD audio and ADPCM. The codec's core runs from its PLL at 1024 x fs with fs = master clock / 487 = 44,101 Hz ([`adau1761_out`](../../../../../iadtm_ip/units/peripheral/adau1761/README.md) with `PLL_ENA`: MCLK / 2 x (4 + 100 / 487)), so each frame carries one CD sample |
| Volume | SW5 up: BTNU / BTND step the volume 3 dB up and down (16 levels, mute to 0 dB; -12 dB after `make program`, kept across BTNC) instead of the pad's Up and Down. Applied to the mix before the codec. Not with the six-button pad (SW5 is its VI) |
| Scanlines | SW6 up: as the HuCard build (BTNU / BTND step the amount, SW5 wins if both are up; with the six-button pad SW5 is VI, and SW6 works alone) |
| OLED | Status on the ZedBoard's 128 x 32 OLED ([`../hdl/zedboard_oled_text.sv`](../../../zedboard_xc7z020/hdl/zedboard_oled_text.sv), four lines of sixteen 5 x 7 characters): `SD:V2 SC E0 RD P` (the card's version, high or standard capacity, error code, reading, a USB pad ready), `HDR:OK SEC:01A3` (the disc header's `IADTMPCE`: `--` not asked, `...` reading, `OK` or `BAD`; sectors asked, hex), `LBA:00ABC CD:PLY` (the last sector asked, CD audio playing, paused or stopped), `VOL:-12DB DDR:OK` |
| SD clock | SW4 up as a reset ends (BTNC): 2.68 MHz after setup instead of 5.37 MHz, for a card that misreads at the faster clock |
| USB pad | An SNES-style USB controller in either socket of an iCESugar PMOD-USBHOST in JC ([`../hdl/zedboard_usb_pad.sv`](../../../zedboard_xc7z020/hdl/zedboard_usb_pad.sv) around [`iCESugar_usbhost`](../../../../../iadtm_ip/units/peripheral/pmod/iCESugar_usbhost/README.md)'s host): the direction pad, A = I, B = II, Start = Run, Select = Select, and Y / X / L / R = III / IV / V / VI with the six-button pad. The buttons and switches keep working beside it. It can be plugged in at any time and BTNC does not disconnect it; a `P` at the end of the OLED's first line shows it is ready |
| Pad, picture | As the HuCard build |

LEDs (DUO=1): LD0 blinks every 30 frames, LD1 the SD card is set up, LD2 the card is being read (it glows while a
disc is read or CD audio plays), LD3 the card failed, LD4 the DDR failed or never answered (has `ps7_init` run?), LD5
the codec is set up, LD6 the pad is a six-button one, LD7 MMCM locked.

The card must hold the image raw, from block 0: `dd` it to the whole device (`/dev/sdX`, not a partition), never copy
the `.img` onto the card's filesystem. A card that still has its filesystem shows `HDR:BAD` (the System Card stops at
"Just a moment"). A desktop may mount a freshly formatted card on insertion; unmount it before `dd`.

### HuCards and the System Card from the SD card

After each power-up and each BTNC the board reads the SD card before the console starts (`FEAT-093`). A card made by
`make sd_image` carries a HuCard of up to 1 MB, or the System Card and a disc after it:

```sh
make sd_image DUO=1 TG16_ROM=<game.pce>                          # build/sd/tg16_duo_sd.img: a HuCard
make sd_image DUO=1 TG16_ROM=<syscard3.pce> DISC=<game.img>      # The System Card and a disc on one card
make sd_image SGX=1 TG16_ROM=<a SuperGrafx .pce>                 # build/sd/tg16_sgx_sd.img, for the SuperGrafx build
sudo dd if=build/sd/tg16_duo_sd.img of=/dev/sdX bs=1M conv=fsync # check sdX first; erases the card
```

The shared [`zedboard_sd_loader`](../../../zedboard_xc7z020/hdl/zedboard_sd_loader.sv) copies the image into the PS DDR through
[`zedboard_ddr_writer`](../../../zedboard_xc7z020/hdl/zedboard_ddr_writer.sv) (3.58 MHz SPI, about 2.7 s for 1 MB) with the console in reset;
the OLED's second line shows `LOADING CARD...`, then `HUCARD FROM CARD`. The image holds two files:

| DDR address | File | Contents |
| --- | --- | --- |
| `0x1000_0000` | `cart.bin` | The HuCard over its 1 MB ([`sw/tg16_cart_image.py`](../sw/tg16_cart_image.py)) |
| `0x1014_0000` | `type.bin` | 512 bytes; the first is 1 for a System Card, 0 for a plain HuCard |

The type matters: the TurboDuo's Super RAM (banks `$68`-`$7F`) and the Arcade Card's ports (`$40`-`$43`) lie over the
HuCard's own banks. With a plain HuCard from the card both are switched off (`tg16`'s `i_hucard`). `make program`
alone cannot say which it wrote, so it is taken for the System Card: a 1 MB HuCard, or a 384 KB one (its last 128 KB
is in banks `$40`-`$7F`), must come from the card.

The tags are `TG16DUO` and `TG16SGX`. A card without this build's tag (a disc alone, as above, another console's or
build's card, or none) changes nothing: the console runs what `make program` wrote, with the disc from block 0.
`make program` is still needed after each power-up, for `ps7_init`.

### Resets and the SD card

BTNC resets the console, not the SD card or the DDR: both keep what they were doing. Until 2026-12-09 a reset dropped
the read in progress:

- A 1 GB SDSC card deselected inside a block keeps the rest of it and gives it as the answer to the next commands, so
  the disc header could read wrong after a reset (`HDR:BAD`).
- A burst in progress at the DDR port stayed there and answered the first read after the reset (found in simulation).

Now a block or burst in progress is finished. Since `FEAT-093` every reset first hands the card to the loader, which sets
it up again to look for an image; the disc reader then finds it ready (CMD58). A reset during a load lets the load run
to its end, then reads the card again.

Do not test resets by reading only the header over and over. That 1 GB card (its controller calls itself `Chipsbank`)
goes into a mode of its own after 64 reads of block 0 with no other block between: every address then reads 440 blocks
early, with good CRCs, and `HDR:BAD` stays until the board is switched off and on. The card's contents are not changed.
A disc that loads reads other blocks, so playing does not get there.

### Driving it over JTAG

[`sw/tg16_remote.tcl`](../sw/tg16_remote.tcl) presses the pad, holds the reset and reads the disc status through the PS
GPIO (EMIO), with no hands on the board: `xsdb sw/tg16_remote.tcl status`, or `load 10` for ten loads of the disc in
the card, each from a reset, with the sectors each one read.

The ZedBoard's boot-mode jumpers should select JTAG (or no bootable card in its own SD slot), as for the SNES and PS1
builds. Everything set up by `make program` is lost at power-off.

### Simulation

`make check`: `tg16_ddr_cart_tb` (the cache against a modelled HP port with random handshakes and latency, driven as
the HuC6280 drives the bus, fast and slow cycles, the write strobe held or only in the cycle's last clock: about 61,000
reads all correct, the RAM bytes in the DDR equal to the reference after a drain, the HuCard untouched, a dead port
raises `o_err`; and 300 resets in the middle of traffic, with Super RAM switched on or off at each; 12 checks) and `tg16_sd_disc_tb` (SDHC and v1 cards, a failing block, no card, sectors asked back to
back as CD audio asks, 80 resets in the middle of a read on a card that keeps a block cut off, a swapped card; 795
checks) and `zedboard_oled_text_tb` (the OLED driver against a model of the SSD1306's
write side: the power-up order, the set-up commands, whole 512-byte screens, the text drawn as expected; 9 checks) and
`zedboard_usb_pad_tb` (in Vivado's xsim: a modelled low-speed controller in each socket, every button's report as
recorded from the real one, unplugging, and a keyboard's report ignored; 32 checks).

`make duo_sd_check` (part of `make check`) runs the whole board on nine cards: a 1 MB test HuCard
([`sw/tg16_bank_test.py`](../sw/tg16_bank_test.py)) that reads two known bytes in each of its 128 banks, a System Card and
disc on one card, resets during and after the load, a disc alone, the HuCard build's and the SuperGrafx's cards, no
card, and the SuperGrafx build with its own and the TurboDuo's card. The DDR must hold the image, the console must not
start before, no card block or DDR burst may be cut short, and the test HuCard must read every bank right as a plain
HuCard, and 56 bytes wrong (banks `$40`-`$43` and `$68`-`$7F`) as a System Card.

`make duo_sys_check` runs the whole board (`tg16_duo_board`) with the System Card in the modelled DDR and a disc image
on the modelled card. With the user's Super System Card 3.0 and `Exile` (2026-12-06, 1,400 frames, Run at frame 400):
the System Card runs from the DDR through the cache (391 line fetches to its title screen), the game loads from the
card (its loader and the ADPCM DMA), the intro text is on screen at frame 600 and the hero's portrait at frame 1400,
as in `tg16_rom_tb`; from frame 940 CD audio streams at 75 sectors a second from the card, and the recording
(`+WAV`, each sample the mean of 487 clocks, as the codec gets it) matches track 19 read straight from the image:
correlation 0.983, gain 0.493 (the mix's halving), as in the core-only result. No DDR, SD or AXI fault.

Found by these benches and fixed before the first build: `tg16` never drove `o_cart_cs`/`o_cart_wr`; the cache's
`o_ready` depended on `i_wr` and the address, which the HuC6280 drives from RDY in the same clock (a combinational loop
that Vivado's DRC refuses), so it now comes from registers only and writes allocate their line; the SD reader lost a
request that came while it finished the last block of the one before (CD audio asks at once).

### Board test (Hardware Verified 2026-12-07)

On 2026-12-07 with a 1 GB SDSC card (v2, byte-addressed): `Exile` boots from the card through the System Card in the
DDR, with the intro pictures right and its CD music playing. The first try stopped at "Just a moment": the card still
held its FAT filesystem (the image had not reached block 0); written again with `dd` and checked with `cmp`, it
booted. The OLED status and the volume buttons were added after that and work on the board (same day).

1. All switches down. PmodSD in JA with a card holding `Exile`'s image (`dd`, above); monitor on VGA, headphones in
   HPH OUT (held away for the first try), PROG USB to the host, boot-mode jumpers on JTAG. Power on.
2. `make program DUO=1 TG16_ROM=<syscard3_us.pce>`.
3. LD7 on, LD1 on (the card is set up), LD5 on (the codec, with its PLL), LD3 and LD4 off, LD0 blinking.
4. The System Card's title screen and "PUSH RUN BUTTON!".
5. SW7 up, then down (Run): LD2 glows while the game loads; the intro text, then the portraits, with the music
   (track 19) in both ears, steady (no clicks or drift: the codec's rate is the CD's).
6. If LD4 lights: `ps7_init` or the DDR failed (check the xsdb output). If LD3 lights or LD1 stays off: the card did
   not answer (try another card, or rebuild with `SD_HALF_FAST` 3 or 4 in `tg16_duo_board` for a slower SPI clock).

## SuperGrafx (`SGX=1`, `FEAT-050`)

The SuperGrafx is the TurboDuo build without its CD unit: the core with `SGX_ENA` (a
second VDC, the HuC6202, 32 KB of work RAM) and the HuCard in the PS DDR behind the same
cache, so SuperGrafx cards of up to 1 MB fit (`tg16_ddr_cart` with `CD_RAM = 0` keeps banks
`$68-$87` for the HuCard). The HuCard comes from the SD card (`make sd_image SGX=1`,
[above](#hucards-and-the-system-card-from-the-sd-card)) or `make program`. SW4, read at reset, is the console's
switch: down for SuperGrafx mode, up for PC Engine mode (for PC Engine cards that use the
VDC's mirrors).

```bash
make bit SGX=1
make program SGX=1 TG16_ROM=<a SuperGrafx .pce>      # ps7_init, the card into the DDR, the bitstream
make duo_sys_check SGX=1 SYS_ROM=<card.pce> [SYS_FRAMES=n]   # the board in simulation
```

`iadtm_ip`'s `sw/tg16_sgx_test.py` builds an 8 KB test card. Run through `duo_sys_check`
(as a `.pce`, the hex's bytes), it shows VDC 1's red screen in window 1 and VDC 2's green
screen to its right.
