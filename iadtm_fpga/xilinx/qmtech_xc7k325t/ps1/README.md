# PS1 on the QMTECH XC7K325T board

The whole [PS1](../../../../iadtm_ip/units/consoles/ps1/README.md) on the
[QMTECH XC7K325T board](../README.md): the CPU, GPU, SPU and CD-ROM drive in the FPGA, their memories in the
board's DDR3. It moved here from the ZedBoard on 2026-12-27; what it did there, revision by revision, is in
[PS1_ZEDBOARD.md](doc/PS1_ZEDBOARD.md).

| Field | Value |
| --- | --- |
| Status | **Simulation Verified** on this board; it has not run on it yet. The console itself is **Hardware Verified** on the ZedBoard (rev 1.30, `Silent Hill` from the SD card). |
| FPGA | Kintex-7 `XC7K325T-1FFG676C` |
| Top level | [`hdl/ps1_qk7_top.sv`](hdl/ps1_qk7_top.sv); image `IMAGE=ps1` of the [board's Makefile](../Makefile) |
| Constraints | [`ps1_qk7.xdc`](ps1_qk7.xdc), with the board's [`console.xdc`](../console.xdc) and [`ddr3_port.xdc`](../ddr3_port.xdc) |
| Clocks | [`hdl/ps1_qk7_clk.sv`](hdl/ps1_qk7_clk.sv): the PS1 and its two memory ports 33.854 MHz, the sound's I2S 22.569 MHz (2/3 of it), the picture 25.156 MHz |
| Resources and timing | Trial build for the XC7K160T (Vivado 2024.2, 2026-12-27): worst setup slack 0.988 ns, hold 0.029 ns; 56,179 LUTs, 40,152 registers, 90.5 block RAMs, 167 DSPs. That was before the memory card, which adds 32 block RAMs and about 1,800 LUTs (Yosys, its parts alone); its timing is not known. Not yet built for the XC7K325T ([why](../README.md#vivado)) |

## Build and run

The bitstream is the board's; the programs, card images and benches are made here.

```sh
make -C .. bit     IMAGE=ps1    # Vivado 2026.1 (see ../README.md, "Vivado")
make -C .. program IMAGE=ps1    # over the JTAG cable on J1

make game_disc CHD=<game.chd>                          # build/game.img, a game's disc (or CUE=<game.cue>)
make sd_card BIOS=<scph5501.bin> DISC=build/game.img   # build/ps1_sd.img: the BIOS, then the disc
# The next line replaces the whole card, and its saves: see "The memory card" to keep them
sudo dd if=build/ps1_sd.img of=/dev/sdX bs=1M conv=fsync   # the whole card; check sdX with lsblk first

make perf_read SECS=2 WINDOWS=80   # the performance counters of a running PS1, over JTAG
```

`make sd_card` without `BIOS` puts the CD demo ([`sw/ps1_zed_cd.S`](sw/ps1_zed_cd.S)) in the BIOS's place, and
`make disc` makes its disc. Give `DISC` a disc alone (`ps1_cd_image.py`'s output), never a card image that already
holds a BIOS. A BIOS and games are the user's own and are never stored in the repository; `build/` is not committed.

A program can also go in over JTAG, in the BIOS's place at 0120_0000h, with a card that holds no PS1 image or none:

```sh
make demo                                              # the spinning cube, build/ps1_zed_demo.bin
make -C .. load FILES="$PWD/build/ps1_zed_demo.bin@0x01200000"
```

Then press SW2. The PS1 has started once by then on whatever the DDR3 held at power-up, which does no harm.

## Connections

| Board | Use |
| --- | --- |
| J11, Sipeed PMOD DVI | Picture: 640 x 480 at 60 Hz, 8 bits a colour |
| J12, iCESugar PMOD-USBHOST | One or two USB controllers, as digital pads: B is Cross, A Circle, Y Square, X Triangle, L and R are L1 and R1 |
| J13, Digilent PmodSD | A card with the BIOS, a memory card's file and a disc (tag `PS1`), or a disc alone from block 0 (no memory card then) |
| JP5, an I2S DAC module | Sound, 44.08 kHz: [wiring](../README.md#sound-the-i2s-dac-on-jp5) |
| SW2 | Reset; a save still waiting is written, then the card's BIOS and memory card are read again. The DDR3 keeps its contents |
| SW3 held | Player 1's Up and Down set the volume, Left and Right the scanlines (the game does not see them meanwhile) |
| LED D2 | The PS1 is out of reset |
| LED D3 | On while the card is read and while a save is waiting or being written: don't cut the power then. Blinking fast after an error (DDR3, card, a save the card refused, a late SPU frame or scan-out line) |
| LED D7 | Blinks about once a second, with the picture |

## How it works

Everything above the memory port is as it was on the ZedBoard at rev 1.30 ([how](doc/PS1_ZEDBOARD.md#how-it-works)): the
same `ps1` core with the same caches, `ps1_ddr` on memory port 0, `ps1_vram_ddr` on port 1, the SD card's loader and the
disc reader sharing the card. What differs:

- **The memory** is [`qk7_ddr3_hp`](../README.md#the-memory-port) instead of the Zynq's DDR ports. Its first beat is
  expected about 50 ns later than the ZedBoard's; the caches hide most of that, and `make perf_read` will tell.
- **The picture** has 8 bits a colour instead of 4, straight from the GPU's scan-out, which already runs at DVI's rate.
- **No JTAG load is needed**, as there is no processing system to start: the DDR3 calibrates by itself.
- **The room:** about a quarter of the LUTs and block RAMs are used, so the caches can grow. They have not yet.

Memory map (addresses as the ZedBoard's): main RAM 0100_0000h, BIOS 0120_0000h, sound RAM 0140_0000h, VRAM 0180_0000h.

## The memory card

Controller port 1 has a PS1 memory card (`FEAT-040`), beside player 1's pad: 15 blocks, 128 KB, in block RAM. Its contents
are a file on the SD card, at 0200_0000h in the image, which `make sd_card` puts there.

- **Loading:** the loader reads the file with the BIOS. Without one (an older image, or a disc alone) the game sees an
  empty slot, and nothing is ever written to the SD card.
- **Saving:** [`ps1_qk7_save`](hdl/ps1_qk7_save.sv) starts a quarter of a second after the game's last write and writes only
  the 512-byte blocks that changed, one at a time. A disc sector that is waiting goes between two of them. SW2 writes
  what is left before anything is read again.
- **Errors:** a block that the SD card refuses three times ends it: D3 blinks and the memory card is gone for the game, so
  that it says so instead of saving to nowhere. SW2 starts again with what the SD card holds.

The file is plain, the same as an emulator's `.mcr`:

```sh
make sd_card BIOS=... DISC=...                    # a new, formatted memory card
make sd_card BIOS=... DISC=... SAVE=memcard.mcr   # one with saves; SAVE=none leaves it out
python3 ../../../../iadtm_ip/units/consoles/ps1/sw/tools/ps1_memcard.py list memcard.mcr
```

**Writing another image to the SD card erases the saves.** Read the memory card off first. `make sd_card` prints the
command with the right block, for a 512 KB BIOS:

```sh
sudo dd if=/dev/sdX of=memcard.mcr bs=512 skip=1025 count=256
```

There is no card in port 2.

## Benches

[`hvl/ps1_qk7_tb.sv`](hvl/ps1_qk7_tb.sv) runs the whole top on Verilator, on the memory port's own RTL with the timed
model of the DDR3 controller, and decodes nothing by hand: the picture is taken where it enters the DVI encoders, the
sound from the I2S wires.

| Target | What must hold |
| --- | --- |
| `make sim` | The cube demo with a pad: the picture, the sound, the pad's buttons, the performance counters |
| `make sw2_sim` | The same with SW2 pressed in the middle of the memory port's bursts, which it does not reset |
| `make cd_sim` | The CD demo with its disc on a modelled card: every picture value and sound sample is the disc's |
| `make cd_sd_sim` | As `cd_sim`, the BIOS from the card too, with SW2 pressed inside bursts |
| `make card_sim` | The SD card's three users alone, on an SDHC and an SDSC card and an image without a memory card: saves among disc sectors, a block written again while it is saved, SW2 at bad moments, refusals; every byte of the SD card compared |
| `make save_sim` | The whole image: a program ([`sw/ps1_card_test.S`](sw/ps1_card_test.S)) counts its starts on the memory card, across SW2 |

## Board test (not run yet)

1. Gates 1 to 4 of the [board](../README.md#gates) first. Modules as above, all plugged in with the power off.
2. A card made with `make disc && make sd_card DISC=build/ps1_zed_cd.img`. Power on, `make -C .. program IMAGE=ps1`.
3. D3 on for a moment, then D2 on and D7 blinking. The monitor shows a compact disc on dark blue; the tune plays.
4. SW2: the same again from the start. SW3 with Up and Down: louder and quieter.
5. A card with the real BIOS and `Silent Hill`: the Sony logo, the film at 15 frames a second, the title, the first street.
6. Save in a game: D3 lights for a moment. SW2, and the save is there; then power off and on, and again. Read the memory
   card off the SD card and `ps1_memcard.py list` names the save.
7. `make perf_read` in the first street, standing, against the ZedBoard's
   [27.0 frames a second](doc/PS1_ZEDBOARD.md#512-vram-rows-the-board-test).

## Revision history

| Version | Date | Description |
| --- | --- | --- |
| 2.1 | 2026-12-29 | A memory card in port 1, kept on the SD card. Simulated, not run on the board |
| 2.0 | 2026-12-27 | Moved from the ZedBoard (rev 1.30 there). Simulated, not run on the board |
