# PS1 on the ZedBoard

> **A record, not instructions.** The PS1 moved to the
> [QMTECH XC7K325T board](../README.md) on 2026-12-27, and its ZedBoard build was removed. This is
> its ZedBoard README as it stood then: what was built, measured and tested there. The last commit
> that builds it is `7d7967b1`: check that out in a separate clone and run `make bit` in
> `iadtm_fpga/xilinx/zedboard_xc7z020/ps1` there. Files
> named here without a link are in that commit.

![PS1 on the ZedBoard: block diagram](ps1_zedboard_blocks.png)

<sub>Drawn by [`../doc/block_diagrams.py`](../../../zedboard_xc7z020/doc/block_diagrams.py).</sub>

The whole [PS1](../../../../../iadtm_ip/units/consoles/ps1/README.md) on the ZedBoard: the CPU, the GPU and the SPU in the
programmable logic. Main RAM, BIOS and sound RAM are in the Zynq PS's DDR, reached over the PS's `S_AXI_HP0` port, and
since rev 1.17 all 512 rows of VRAM are there too, over `S_AXI_HP1`, behind an on-chip cache. A
small demo program runs as the BIOS. It spins a textured, lit cube (the GTE, DMA and the GPU) and plays a four-chord
arpeggio with reverb on two SPU voices through the ADAU1761 codec. A second demo reads its picture and music from a
disc image on an SD card, through the PS1's CD-ROM drive. Since rev 1.18 the same SD card can also hold the BIOS, which is
loaded into the DDR at each reset, so no JTAG load is needed for it.

| Field | Value |
| --- | --- |
| Status | **Rev 1.25 (2026-12-19), on the board: a 4 KB data cache for main RAM. `Silent Hill`'s first street runs at 19 to 22 frames a second, from 17 to 20 on rev 1.24, and the attract demo's fight at 15 to 16, from 11 to 13: see "Revs 1.24 and 1.25: the 3D scenes" below.** **Rev 1.24 (2026-12-19), on the board: `Silent Hill`'s first street runs at 17 to 20 frames a second, from 12 to 14 on rev 1.23, in similar but not identical views. The CPU waits less for memory and fetches its next line early: see "Revs 1.24 and 1.25: the 3D scenes" below. The title still runs at a frame every vblank.** **Rev 1.23 (2026-12-19), on the board: `Silent Hill`'s title screen is steady and clean, with a new frame every vblank (735 of 746 frames measured) and its textures whole. The GPU draws faster, only on the field not on display, and waits little for VRAM: see "Revs 1.19 to 1.23: the title screen" below. The 3D scenes are clean too, in the demo and in play, but slow: about 12 frames a second in the first street (141 in 720 vblanks), limited by the CPU. The BIOS shell and the CD demo are still to be checked.** **Rev 1.19 (2026-12-18): no more wiped textures and hangs in `Silent Hill` (the CPU lost a GTE command when an interrupt arrived at it), the VGA frame locked to the PS1's so buffer swaps do not tear, and only the rows the game displays shown. On the board the film was clean, but the title still flickered.** **Rev 1.18 (2026-12-18): the BIOS from the SD card (`FEAT-084`). A card made by `make sd_card` holds the
shared loader's table (tag `PS1`), the BIOS and the disc after it; `zedboard_sd_loader` copies the BIOS into the DDR at
each reset and the disc reader starts after it. `make cd_sd_sim` passes (the CD demo as the BIOS from the card, the
disc's picture and tune exact). Built 2026-12-18, timing met; not yet run on the board: see "The BIOS from the SD card:
the board test" below.** Rev 1.17 (2026-12-18): VRAM in the PS DDR on HP1, all 512 rows (`FEAT-091` step 4,
[plan](../../../../../iadtm_ip/units/consoles/ps1/doc/PS1_VRAM_512_PLAN.md)); `make sim` and `make cd_sim` pass, the cube
demo's frame equal to rev 1.16's pixel for pixel. Built as part of rev 1.18, not yet run on the board: see "512 VRAM
rows: the board test" below.** Rev 1.16 (2026-12-17): `Silent Hill`'s opening film plays at its full 15 frames a second, by the counters and a 30 frames-a-second webcam (`FEAT-087` closed).** Rev 1.15: the DMA moves a word in 3 cycles instead of about 6 (`FEAT-087` step 4). Rev 1.14 (2026-12-17): an 8 KB read cache for main RAM and the BIOS in `ps1_ddr` (`FEAT-087` step 3): a hit takes 2 clocks instead of 16-17. On the board 84.5% of the film's reads hit, main RAM takes 37% of the clocks (was 67.5%), and the film decodes about 14 frames a second (was 7.5; a PS1 does 15).** Rev 1.13 (2026-12-16): posted, combined main RAM writes (`FEAT-087` step 2): a write takes 2 clocks instead of 13, and the film does about 18% more work a second (about 5 frames a second).** Rev 1.12: performance counters (`make perf_read`, `FEAT-087` step 1); during the film main RAM accesses take 73% of the PS1's clocks. Films (rev 1.11, 2026-12-16): with the MDEC and 24-bit display, `Silent Hill`'s opening film plays in full colour, silent (no XA-ADPCM yet) and at about 4 frames a second (`FEAT-087`), and the game goes on to its 3D scenes. The user's SCPH-5501 BIOS boots (its logos, chime, shell and disc check). The 256 VRAM rows wrap the BIOS's 480-line screens and damage the game's 3D scenes.** Hardware Verified 2026-12-16 (rev 1.9): the CD demo from an SD card in JA (the disc's picture and its audio track, the card's LEDs, the SW5 volume) and the cube demo with a USB controller (every button, the D-pad, the tune), as reported by the user.** The BIOS still comes over JTAG (`FEAT-084`). Hardware Verified 2026-12-09 with one controller (rev 1.6): the demo shows every button. `make sim` passes (the whole top against a modelled DDR with random latency: the cube's first frame and the tune). Hardware verified (2026-12-06) with the cube demo on the earlier aoR3000 CPU (rev 1.4) |
| FPGA | Zynq-7000 `XC7Z020-1CLG484C` (Vivado part `xc7z020clg484-1`) |
| Toolchain | Vivado 2024.2, non-project flow (`iadtm_ip/tools/run_xilinx_impl.tcl`); xsdb for `make program`; Verilator 5.052; MIPS binutils (`mips-linux-gnu-`) for the demo |
| Top level | `hdl/ps1_zedboard_top.sv` |
| Constraints | `syn/ps1_zedboard.xdc` |
| Clocks | `hdl/ps1_zedboard_clk.sv`: one MMCM, 100 MHz x 40.625 / 4 = VCO 1015.625 MHz. PS1, HP0 and HP1 33.854 MHz (/30); codec MCLK 22.569 MHz (/45); VGA 25.155 MHz (/40.375) |
| Resources | Rev 1.25: 49,381 LUTs (93%), all 13,300 slices, 33,956 registers, 139.5 / 140 block RAM tiles. Rev 1.24: 49,363 LUTs (93%), all 13,300 slices, 33,944 registers, 139.5 / 140 block RAM tiles. Rev 1.23: 48,995 LUTs (92%; 4,038 as memory), all 13,300 slices, 33,741 registers, 139.5 / 140 block RAM tiles, 167 DSPs. Rev 1.22: 48,828 LUTs, 13,297 slices. Rev 1.21: 48,632 LUTs, 13,295 slices. Rev 1.19: 48,622 LUTs (91%), 13,297 of the 13,300 slices, 33,621 registers, 139.5 / 140 block RAM tiles, 167 DSPs. Rev 1.18: 48,268 LUTs (91%; 4,036 as memory), 13,292 of the 13,300 slices, 33,575 registers, 139.5 / 140 block RAM tiles (the VRAM cache 128, the line buffer 2), 167 DSPs: the device is full, and anything added must first free slices. Rev 1.16: 44,236 LUTs (83%; 4,148 as memory), 137.5 / 140 block RAM tiles (VRAM 128, CD-ROM sector slots 2.5), 156 DSPs (rev 1.15; rev 1.14 44,581 LUTs; rev 1.13 42,647 LUTs; rev 1.12 41,405 LUTs; rev 1.11 40,971 LUTs, with the MDEC; 33,900 LUTs and 141 DSPs before) |
| Timing | A rev 1.31 with the 2026-12-25 USB host (CHANGELOG 7.89, at `7a745f79`) did not route (2026-12-25): after 5.4 hours and three router passes, each from about 75,000 overlapping nodes down to about 20,000, the last at -0.035 ns, the build was stopped. The PS1 stays at rev 1.30. Rev 1.30 rebuilt with the core of `5c9f1a5a` (2026-12-24, not run on the board): setup slack 0.050 ns, from the GPU's `r_tri` into its state register, hold 0.018 ns; 49,637 LUTs (93%), every slice in use. Rev 1.30 build (2026-12-24): setup slack 0.251 ns, hold 0.018 ns. Rev 1.26 build (2026-12-20): setup slack 0.501 ns, hold 0.047 ns. Rev 1.25 build (2026-12-19): setup slack 0.381 ns, hold 0.042 ns. Rev 1.24 build (2026-12-19): setup slack 0.712 ns, hold 0.037 ns. Rev 1.23 build (2026-12-19): setup slack 0.297 ns, hold 0.036 ns. Rev 1.22: setup 0.623 ns, hold 0.010 ns. Rev 1.21: setup 0.118 ns, hold 0.024 ns. Rev 1.19 build (2026-12-18): setup slack 0.175 ns (the same path as rev 1.18), hold 0.034 ns. Rev 1.18 build (2026-12-18, VRAM in the DDR): setup slack 0.331 ns (the GPU's command register into its state register), hold 0.020 ns. Rev 1.15 build (2026-12-17, the faster DMA): setup slack 1.279 ns, hold 0.025 ns. Rev 1.14 build (2026-12-17, with the read cache): setup slack 0.654 ns, hold 0.076 ns (Fmax 34.6 MHz). Rev 1.13 build (2026-12-16, with the write buffer): setup slack 0.227 ns (the GPU's triangle setup), hold 0.030 ns. Rev 1.12 build: setup slack 1.647 ns, hold 0.035 ns. Rev 1.11 build (2026-12-16, with the MDEC): worst setup slack 1.733 ns, hold 0.019 ns, every clock. Rev 1.9: setup 1.071 ns, hold 0.012 ns. The rev 1.8 build: PS1 clock setup slack 0.337 ns, hold 0.047 ns at 33.854 MHz (Fmax 34.2 MHz). The worst paths are the GPU's triangle setup into its state register and the SPU's voice registers; no CPU path is among the ten worst (each has at least 0.450 ns). VGA, codec and USB (48 MHz) clocks: 22.1 ns, 34.4 ns and 10.5 ns of setup slack |

## Build and run

```sh
make demo       # The demo program: build/ps1_zed_demo.bin (and .hex for the bench)
make sim        # The bench: build/sim/frame.png (one VGA frame) and build/sim/audio.wav
make bit        # Synthesis, place and route, bitstream
make program    # ps7_init, the demo into the DDR, the bitstream (xsdb over J17)
make boot       # The same as a BOOT.BIN for the ZedBoard's own SD slot, no PC needed: ../boot/README.md

make disc       # The CD demo's disc: build/ps1_zed_cd.img, written raw to an SD card
make cd_sim     # The CD demo on the bench, the disc on a modelled SD card
make cd_program # As make program, with the CD demo
make btnc_sim   # The cube demo with BTNC pressed in the middle of DDR bursts
make cd_sd_sim  # The CD demo on the bench as the BIOS from the modelled SD card, the disc after it

make sd_card BIOS=<scph5501.bin> DISC=build/game.img   # build/ps1_sd.img: the BIOS, then the disc (both optional)

make bios_program BIOS=<scph5501.bin>   # As make program, with a real BIOS (never committed)
make game_disc CHD=<game.chd>           # A game's disc for the SD card: build/game.img (or CUE=<game.cue>)

make perf_read SECS=2 WINDOWS=80        # The performance counters while the PS1 runs (after a program target)
```

`build/` is not committed.

`make program` runs the ZedBoard's shared [`../tcl/ps7_program.tcl`](../../../zedboard_xc7z020/tcl/ps7_program.tcl). It sets up the PS (clocks,
DDR) with Vivado's ZedBoard `ps7_init.tcl`. It then writes `build/ps1_zed_demo.bin` to the BIOS's DDR address
(0120_0000h), loads the bitstream, and turns on the PS-PL level shifters. It is volatile: a power cycle clears it all.

`make sim` runs `hvl/ps1_zedboard_tb.sv`. It is built with
`hvl/ps1_zedboard_ps7_model.sv` in place of the PS7: the PS1's AXI memory model on
each of HP0 and HP1, with random handshake delays, HP0's preloaded with the demo as `ps7_program.tcl` would. The bench saves the third VGA frame after
the display comes on (`+FRAMES=n` on the simulator's command line saves n frames from there, the later ones to
`frame.ppm.1`, `.2`, ...). It collects 6,000 samples as the codec clock takes them, and at least a tenth must be non-silent. A
modelled codec acknowledges every I2C byte, and the codec setup must have finished by the end. It fails on an AXI
error (either port), an SPU frame overrun, a scan-out line that came late or a VGA line of the wrong length. `make sim SIM_ARGS="+PAD1=818 +PAD2=0A0"` plugs in two
controllers with those buttons held; in every run the demo must have read exactly the buttons given, or empty ports.
It also runs the performance counters for 600,000 clocks from the demo's first DMA, through the GPIO model as xsdb
would, and checks them against its own count (`+ANY_CLASSES`, which `make cd_sim` passes, lets a window lack CPU data
accesses, as the CD demo's does).

`make perf_read` runs [`sw/ps1_perf.tcl`](../sw/ps1_perf.tcl) over J17, with the PS1 running. It starts and stops
`ps1_perf`'s counters through the PS's EMIO GPIO (no PS software) and prints, for each window, where the PS1's
clocks went: main RAM accesses by class (CPU fetches, data reads and writes, DMA reads and writes) with their
count and mean clocks, the DMA's time by channel, the CPU's waits for the DMA, sound RAM transactions and the MDEC's
busy time, and VRAM's hits, fills, the GPU's waiting share, late scan-out lines and HP1's transactions. Each line has
its start time, to match the windows to the screen. The results for `Silent Hill`'s film
are in [`PS1_FILM_SPEED_PLAN.md`](../../../../../iadtm_ip/units/consoles/ps1/doc/PS1_FILM_SPEED_PLAN.md#step-1-measure-done-2026-12-16).

## How it works

- **The SD card (rev 1.18, `FEAT-084`).** The card in JA holds either a disc alone, raw from block 0 as before, or a
  PS1 image: block 0 is the table of the ZedBoard's shared loader
  ([`../hdl/zedboard_sd_loader.sv`](../../../zedboard_xc7z020/hdl/zedboard_sd_loader.sv), tag `PS1`), the BIOS follows from block 1 with its
  address 0120_0000h, and the disc image follows the BIOS (`../sw/zedboard_sd_image.py --after`, outside the table).
  After each reset (power-up or BTNC), once the PS has released the PL, the loader reads the card and
  [`zedboard_ddr_writer`](../../../zedboard_xc7z020/hdl/zedboard_ddr_writer.sv) writes the BIOS into the DDR over HP0's write channels, which
  `ps1_ddr` gets back when the load is over; the PS1 stays in reset until then. `tg16_sd_disc` and the loader share
  the card's pins: the disc reader is held (`i_hold`) and stops between commands, never inside a block (`o_parked`),
  before the loader starts, and the disc starts at the loader's `o_next_blk` (`i_base`). Without a PS1 image (a disc
  alone, another console's card, no card) nothing is written: the BIOS is what `make program` wrote and the disc starts
  at block 0. The loader runs at 5.64 MHz after setup: a 512 KB BIOS takes about 0.8 s, the CD demo's (one block)
  about 30 ms.

- **Memories in the DDR.** `ps1 #(EXT_MEM = 1)` hands main RAM, BIOS and sound RAM to `ps1_ddr`, an AXI3 master on HP0
  (through [`hdl/ps1_zedboard_ps7.sv`](../../../zedboard_xc7z020/hdl/ps1_zedboard_ps7.sv), the PS7 with HP0 and HP1; the other consoles keep the
  shared [`../hdl/zedboard_ps7_hp0.sv`](../../../zedboard_xc7z020/hdl/zedboard_ps7_hp0.sv)). DDR map: main RAM 0100_0000h, BIOS
  0120_0000h, sound RAM 0140_0000h. The PS1 stays in reset until `ps1_ddr` has cleared its cache tags.
  - `ps1_ddr` keeps a 4 KB direct-mapped cache of sound RAM for the SPU. It is in distributed RAM: VRAM, the CPU's
    instruction cache and scratchpad, the GPU and the CD-ROM's sector slots take 137.5 of the 140 block RAM tiles.
  - CPU accesses go straight to the DDR, one at a time. The BIOS (kseg1) is never cached on a PS1, so the demo runs
    slowly, but it counts time in vblanks.
- **BTNC does not reset the PS's HP ports**, so nothing may cut a DDR burst short: `ps1_ddr` and `ps1_vram_ddr` finish
  the one in flight before they reset, the SD loader starts only after `ps1_ddr` has, and a reset during a load waits
  for the writer's burst. `make btnc_sim` and `make cd_sd_sim` press BTNC inside such bursts.
- **VRAM is all 512 rows, in the DDR** (rev 1.17, `FEAT-091`). `ps1 #(EXT_VRAM = 1)` hands the GPU's VRAM port and its
  scan-out to `ps1_vram_ddr`, an AXI3 master on HP1, at 0180_0000h (2048 bytes a row). It keeps a direct-mapped
  cache in block RAM (512 KB in 128 RAMB36 to rev 1.26; 256 KB from rev 1.27, `VRAM_CACHE_ROWS`, which gives the CPU
  32 KB instruction and data caches, `ICACHE_KB` and `DCACHE_KB`): a read hit answers the next cycle, a miss makes the GPU wait for a
  four-beat fill. Writes go through to the DDR in combined 32-byte bursts. The scan-out reads the DDR two VGA lines
  ahead into a four-row line buffer, so 24-bit colour now works at every width; a line not in time is black and
  counted. After reset it zeroes the 1 MB (about 4 ms) with the PS1 held in reset. The [hardware
  description](../../../../../iadtm_ip/units/consoles/ps1/doc/PS1_HARDWARE.md#vram-in-ddr-ps1_vram_ddr) has the details.
  `EXT_VRAM = 0` on `ps1_zedboard_top` builds the old way: VRAM is 256 rows of block RAM (1024 x 256 x 16 bits,
  128 RAMB36).
- **33.854 MHz, 0.04% below a PS1's 33.8688 MHz.** Two one-cycle dividers were the only paths too long for it. They
  now take more cycles:
  - the GPU's edge-slope divide: two cycles per edge, so three more cycles per triangle, matched in the reference model
  - the GTE's RTPS/RTPT divide: four steps inside the command's existing cycle count
- **Audio.** The codec clock is exactly 2/3 of the PS1 clock, so the codec's frame rate (MCLK / 512) is the SPU's
  sample rate, 44.08 kHz, and no sample is dropped or repeated.
  - Each SPU sample is held in a register. A toggle crosses to the codec clock through two flip-flops, and the codec
    side then takes the held sample. It is stable for 768 PS1 clocks.
  - [`adau1761_out`](../../../../../iadtm_ip/units/peripheral/adau1761/hdl/adau1761_out.sv) sets the codec up over I2C and
    plays the samples over I2S. SCL and SDA pass through two flip-flops first.
- **Video.** The GPU's 640 x 480 scan-out on its own 25.155 MHz clock (59.9 Hz) on the 12-bit VGA port, 4 bits per
  colour. VRAM is dual-clock, and the scan-out synchronises the display settings it takes from the PS1 clock.

The demo, [`sw/ps1_zed_demo.S`](../sw/ps1_zed_demo.S), spins a cube about two axes as it bobs up and down, at 60 frames a
second. Each frame:

- DMA channel 6 clears a 64-entry ordering table in main RAM.
- The CPU builds the rotation matrix from a sine table. The GTE rotates and projects the eight corners (three RTPTs).
- For each face, NCLIP drops it if it faces away, and AVSZ4 picks its ordering-table entry from its depth. The face
  becomes a textured, Gouraud-shaded quad (GP0 3Ch): brighter the more squarely it faces the viewer, darker with depth.
- A shaded background goes in the deepest entry and four step bars in entry 0.
- DMA channel 2 sends the list to the GPU as a linked list. At the next vblank (polled in I_STAT) that buffer goes on
  show.

There are three frame buffers, at VRAM x = 0, 320 and 640. The VGA scan-out runs on its own clock and takes a new display
start only at the end of its frame, so it may still show the previous buffer for up to a frame after a swap. With two
buffers, the GPU would redraw it while it was on screen. The texture is 64 x 64 at 4 bits (a check, rings in the middle
and a light border). The CPU builds it at start and writes it to VRAM (960, 0); each face has its own palette.

The tune is the first demo's. Voice 0 plays an arpeggio of C, Am, F and G, four steps per chord; voice 1 plays each
chord's bass note. Both voices play one looping ADPCM square-wave block, now through the SPU's reverb (a 16 KB buffer at
the top of sound RAM, cleared first, since the DDR holds garbage at power-on). The main volume is low (1000h; the
samples peak near -23 dBFS). Each step lights its bar yellow, and each chord colours the background's lower edge. A
step is 10 vblanks, about a sixth of a second.

The demo reads both controller ports once a frame, the way a game does (bytes 01 42 00 00 00, each after the pad's
`/ACK`). A pad's buttons show as a row of twelve squares at the top, lit while pressed, in the order they sit on the
pad: L1, left, up, down, right, Select, Start, Square, Triangle, Cross, Circle, R1. Player 2's row is under player 1's;
an empty port has none. The D-pad turns the cube that way in place of its own spin, Cross holds it still, and Start puts
it back to its first position.

### The CD demo

[`sw/ps1_zed_cd.S`](../sw/ps1_zed_cd.S) uses the CD-ROM drive
([`ps1_cdrom`](../../../../../iadtm_ip/units/consoles/ps1/doc/PS1_HARDWARE.md#the-cd-rom-drive)). It waits for a disc, with
a red screen after about two seconds without one. It then reads 75 sectors at double speed through DMA channel 3, shows
them as a 320 x 240 picture, and plays track 2 over and over at a low volume.

The disc is an SD card in a Digilent PmodSD in JA, holding an image as
[`ps1_cd_image.py`](../../../../../iadtm_ip/units/consoles/ps1/sw/tools/ps1_cd_image.py) writes it. The TurboDuo's card
reader ([`tg16_sd_disc`](../../tg16/hdl/tg16_sd_disc.sv)) serves it unchanged, at 5.64 MHz: a sector takes about 4 ms, and
double speed allows 6.67 ms. [`sw/ps1_zed_cd_disc.py`](../sw/ps1_zed_cd_disc.py) makes the demo's own disc, so no game is
needed.

`make cd_sim` compares the picture on the VGA pins and the samples to the codec with the disc's own.

## Board connections

| Board | Use |
| --- | --- |
| VGA | Picture: 640 x 480 at 60 Hz, 4 bits per colour |
| HPH OUT (headphone) or LINE OUT | Sound from the ADAU1761 |
| PROG USB (J17) | JTAG: `make program` |
| Boot-mode jumpers | JTAG (or no bootable SD card), so nothing else runs on the PS |
| BTNC | Reset the PS1 and the codec. The DDR keeps the demo, so it starts again (with a PS1 image on the card, the BIOS is read from it again first) |
| LD0 | Blinks about once a second (30 vsyncs on, 30 off) |
| LD1 | The PS1 is out of reset (the PS has released FCLK_RESET0_N and `ps1_ddr` has cleared its cache) |
| LD2 | The codec is set up |
| LD3 | The codec never answered over I2C |
| LD4 | AXI error or timeout in `ps1_ddr` (HP0), `ps1_vram_ddr` (HP1) or writing the SD card's BIOS (HP0) |
| LD5 | An SPU frame overran (sound RAM too slow), or a scan-out line came late from VRAM (sticky) |
| LD6 | The audio is not silent (a sample above 1/64 of full scale in the last second) |
| LD7 | MMCM locked |
| SW0 | Up: the LEDs show `ps1_ddr`'s debug byte instead (see below) |
| SW1 | Up (SW0 and SW5 down): the LEDs show the disc reader instead (see the CD demo's board test). With SW0 also up: the loader (see "The BIOS from the SD card") |
| SD card (Digilent PmodSD in JA) | The disc, and with a PS1 image the BIOS. The cube demo does not need it |
| SW5 + BTNU / BTND | Volume ([`zedboard_volume`](../../../zedboard_xc7z020/hdl/zedboard_volume.sv), as on every ZedBoard console): with SW5 up, BTNU / BTND step it 3 dB up and down (16 levels, mute to 0 dB, -12 dB after configuration), and the LEDs show the level as a bar (over SW0's debug byte) |
| SW6 + BTNU / BTND | Scanlines ([`zedboard_scanlines`](../../../zedboard_xc7z020/hdl/zedboard_scanlines.sv), as on every ZedBoard console): with SW6 up, every second VGA line is darkened for an interlaced look; the timing does not change. BTNU / BTND step the amount up and down (16 levels, none to black, level 8 (47% brightness) after configuration), and the LEDs show it as a bar. With SW5 up too, the buttons and LEDs are the volume's. Added 2026-12-21: simulated only, no bitstream built with it yet |
| USB controllers (iCESugar PMOD-USBHOST in JC) | SNES-style or (from rev 1.28) XInput USB controllers, such as the PlayStation-shaped izdtech AD-T408, through [`../hdl/zedboard_usb_pad.sv`](../../../zedboard_xc7z020/hdl/zedboard_usb_pad.sv): digital pads in the PS1's two controller ports ([`ps1_digital_pad`](../../../../../iadtm_ip/units/consoles/ps1/hdl/ps1_digital_pad.sv)). By position: B = Cross, A = Circle, Y = Square, X = Triangle; L = L1, R = R1, Start, Select, the D-pad (on an XInput pad the same positions: its bottom button is Cross, LB = L1, RB = R1, Back = Select; the triggers, so L2 and R2, and the sticks are not used yet). The izdtech AD-T408 needs the 2026-12-25 USB host (CHANGELOG 7.89), which does not fit beside the PS1 (a rev 1.31 build did not route): with rev 1.30 it stays at rest. Use an SNES-style controller for the PS1 A single controller is player 1 in either socket; with two, the top socket is player 1 and the bottom one player 2 |
| SW2-SW4, SW7, other buttons | Not used |

## Board test

1. All switches (SW0-SW7) down. Boot-mode jumpers on JTAG. Monitor on VGA, headphones or a speaker on HPH OUT (start
   quiet), PROG USB to the host, power on.
2. `make program`. xsdb prints `ps7_init done`, `wrote .../ps1_zed_demo.bin (... bytes) to 0x01200000`, `programmed
   the PL` and `ps7_post_config done`.
3. LEDs: LD7, LD1, LD2 and LD6 on; LD0 blinking about once a second; LD3, LD4 and LD5 off.
4. The monitor shows a textured cube turning smoothly and bobbing over a navy background, as in `build/sim/frame.png`
   (from `make sim`), with no tearing. The lit bar and the background's lower edge change with the tune.
5. The headphones play a quiet, repeating C, Am, F, G arpeggio over a bass note, about six notes a second, with a
   short room echo.
6. Plug a USB controller into the PMOD-USBHOST in JC. A row of twelve dark squares appears at the top. Each button
   lights one, the D-pad turns the cube, B (Cross) holds it and Start resets it. Unplug it: the row goes away.
7. Press BTNC: the picture blanks for a moment, then the cube and the tune start again from the beginning.

### The CD demo

Writing the image overwrites the start of the card: whatever disc it held is lost.

1. `make disc`. Put an SD card in the host and find its device with `lsblk`. Write the image to the whole card, not a
   partition: `sudo dd if=build/ps1_zed_cd.img of=/dev/sdX bs=1M conv=fsync`.
2. Power off. PmodSD in JA with the card in it. All switches (SW0-SW7) down. Power on.
3. `make cd_program`.
4. The monitor shows a compact disc on a dark blue background, as in `build/sim/cd_frame.png`. The headphones play a
   quiet tune, which starts again when it ends. LD7, LD1, LD2 and LD6 are on.
5. Put SW1 up. The LEDs show the card: LD7 set up, LD6 reading (on while the tune plays: a sector every 13.3 ms, each about 4 ms, too fast to see), LD1 version 2, LD0 high
   capacity. LD5 is off. Put SW1 down again.

A red screen means the drive has no disc. With SW1 up, LD5 on means a card error and LD4-LD2 give its place: 1 CMD0,
2 CMD8, 3 ACMD41, 4 CMD58 or CMD16, 5 CMD17, 6 the data token. With LD7 on and LD5 off, the card works but does not start
with the image's header.

What a failure of the cube demo points to:

- LD1 off: `ps1_ddr` is stuck clearing its tags, or `ps1_vram_ddr` clearing VRAM (HP1 not answering), which should
  not happen. Check that LD7 is on.
- LD1 off with LD7 on: the PS has not released FCLK_RESET0_N. `ps7_post_config` did not run.
- LD4 on: HP0 did not answer, or answered with an error. Put SW0 up and read the debug byte:

  | LEDs | Meaning |
  | --- | --- |
  | LD7-LD6 | The first error: 1 timeout, 2 error on a read, 3 error on a write; 0 no error |
  | LD5-LD3 | `ps1_ddr`'s state then: 2 read address, 3 read data, 4 write address and data, 5 write response |
  | LD2-LD1 | The access: 0 a CPU or GPU word, 1 an SPU cache fill, 2 an SPU write |
  | LD0 | At least one HP0 transaction has completed |

  ps1_ddr and the PS1 wait for FCLK_RESET0_N, which `ps7_post_config` releases after it turns the PS-PL level shifters
  on. Before that, HP0 does not see the PL's requests.
- LD3 on: the codec did not acknowledge over I2C.
- No picture with LD1 on: the CPU is not running the demo. Check that the `wrote ... to 0x01200000` line appeared.

### A real BIOS and a game

The BIOS and the game are the user's. Neither goes into the repository, and `build/` is
not committed.

1. `make game_disc CHD=<game.chd>` (`chdman` from MAME) or `CUE=<game.cue>`. Write
   `build/game.img` to the whole card, as for the CD demo. `Silent Hill (USA)` makes a
   671 MB image: one licensed (SCEA) Mode 2 track of 262,115 sectors.
2. Card in JA, all switches down, `make bios_program BIOS=<scph5501.bin>`.
3. What the SCPH-5501 BIOS showed on 2026-12-16 (times after programming, to within 4 s):

   | About | Screen |
   | --- | --- |
   | 8-24 s | The Sony logo, its lower part wrapped to the top (256 VRAM rows), with the chime |
   | 28-32 s | The PlayStation logo (the disc is licensed), with a second copy below it |
   | 36 s | `Silent Hill`'s warning screen |
   | 50-65 s | Pale, mostly blank screens |
   | 70 s | The film's opening quote ("The fear of blood tends to create fear for the flesh") |
   | 75 s on | The opening film, in colour, without sound: faces, the motorcycle, the house |
   | After the film | The game's 3D scenes (Harry in the snow), with doubled and blocked-out parts from the 256 VRAM rows |

   The film runs at about 4 frames a second (a webcam counted 4.3 picture changes a
   second; a PS1 shows 15), dropping frames to keep up with the disc (`FEAT-087`).
   `make perf_read SECS=2 WINDOWS=80` right after `make bios_program` covers the boot and
   the film: from about 56 s the MDEC is busy in every window, and main RAM accesses take
   about 73% of the clocks (rev 1.12).
   Before rev 1.11 the picture stopped at 44 s, grey, waiting for the MDEC; with the MDEC
   but without 24-bit display, the film showed its shapes covered in coloured speckle.

   With no card the BIOS goes to its shell (MAIN MENU), wrapped and speckled the same way:
   the BIOS keeps textures in VRAM rows the build does not have.
4. With the CD demo's card (licensed, but with no game on it) the screen goes black after
   the Sony logo, as the BIOS finds no executable.

### The BIOS from the SD card: the board test

Rev 1.18 (`FEAT-084`) passes `make cd_sd_sim`. **On the board, step 6 passes with the real BIOS (rev 1.25, 2026-12-23):**
a card written with a game's PS1 image (`Silent Hill.img`, made as step 6 makes it: the table, the BIOS, the disc from
block 1025), the board powered on, then `make program` alone: `Silent Hill` starts and plays.

**Correction to the 2026-12-21 run (rev 1.28), which this README first recorded as a pass.** Only the BIOS half passed: its
words at 0x01207FF0, past the 4,288-byte cube demo that `make program` writes, read over JTAG matched the BIOS file, and
the loader's view (SW0 and SW1 up) showed LD7 alone. The card had been made with `--after` a game image that already held
the table and the BIOS, so block 1025 held a second table, not the disc's `IADTMPS1` header: the drive found no disc and
the screen taken for the game's memory card screen was the BIOS's own menu (MEMORY CARD, CD PLAYER). Give `--after` a disc
alone (`ps1_cd_image.py`'s output), never a PS1 image: `xxd -l 8` on it must not show `IADTMIMG`. Steps 1-5 (the CD demo
as the BIOS) and BTNC with a game were not run separately. Writing the image overwrites the start of the card.

1. `make sd_card` (the CD demo as the BIOS, with `DISC=build/ps1_zed_cd.img` after `make disc`). Write
   `build/ps1_sd.img` to the whole card: `sudo dd if=build/ps1_sd.img of=/dev/sdX bs=1M conv=fsync`.
2. Card in JA, all switches down. `make program` writes the cube demo as the BIOS; the card's BIOS must replace it:
   the CD demo's picture and tune, as in the CD demo's board test, not the cube.
3. Put SW0 and SW1 up. The LEDs show the loader: LD7 on (a PS1 image was loaded), LD6-LD4 and LD0 off. Put them down.
4. Press BTNC: the BIOS is read again (the picture blanks for a moment) and the CD demo starts again from the card.
5. With a card that holds the CD demo's disc alone (`make disc`): `make cd_program` works as before (the loader finds
   no PS1 image: LD6 in the loader's view), and the disc is read from block 0.
6. A real BIOS: `make sd_card BIOS=<scph5501.bin> DISC=build/game.img`, then power on and `make program`. The Sony
   logo should come about a second later than with `make bios_program`, the time the loader takes for 512 KB.

The loader's view (SW0 and SW1 up): LD7 a PS1 image was loaded, LD6 the card has no PS1 image, LD5 it has another
console's image, LD4 the card failed, LD3-LD1 where (1 CMD0, no card; 2 CMD8; 3 ACMD41; 4 CMD58 or CMD16; 5 CMD17 or
CMD18; 6 the data token), LD0 an error writing the DDR.

### Rev 1.19: the board test

1. `make bios_program BIOS=<scph5501.bin>` with the `Silent Hill` card in JA, all switches down.
2. After the film, the title screen: no flicker, and nothing wrong in the bottom rows (the picture is 224 lines, with
   a black band above and below). Leave it for several minutes: it must not lose textures or stop.
3. Start a game: the 3D scenes the same way.
4. The monitor holds its picture when the PS1 changes its display mode: the frame is 522 to 528 lines long instead of
   always 525 while it locks (at most about 3 seconds), then 524 to 526.

### Revs 1.19 to 1.23: the title screen

`Silent Hill`'s title is 320 x 448 interlaced in one buffer, and the game asks for a new frame every vblank
(16.7 ms). Its GPU must then draw a frame inside that time, or the same field is drawn each time and the other is
never cleared. What each revision did on the board, timed over JTAG by a small program on the Zynq's ARM core:

| Rev | GPU done, after the frame starts | Vblanks a frame | The picture |
| --- | --- | --- | --- |
| 1.19, 1.20 | not measured | 3 (rev 1.20) | flickers |
| 1.21 | 20.8 ms | 2 | no flicker; one field fades to white |
| 1.22 | 14.8 ms | 2 | clean; the `N` of `OPTION` a dark block |
| 1.23 | 11.6 ms | 1 | clean |

The measured frame starts about 2 ms after the vblank (the game's own work), so about 14.6 ms are left: rev 1.22
missed by 0.3 ms. The same slowness damaged textures: the start-up logo's frames took so long that the game's queue of
GPU work fell behind, and a texture was sent after later files had overwritten its copy in RAM. Its place in VRAM held
noise on rev 1.21, and holds the picture on revs 1.22 and 1.23.

On rev 1.23, with the title running, VRAM's hit rate is 99.5-99.7%, the GPU waits 1.1-1.4% of the time and no scan-out
line is late.

### Revs 1.24 to 1.26: the 3D scenes

In `Silent Hill`'s first street on rev 1.23 a frame took 4 or 5 vblanks and the game never waited for the GPU, so
the CPU set the speed. Rev 1.24 has `ps1_cpu`'s posted stores, earlier reads and read-ahead in line fills
([The CPU](../../../../../iadtm_ip/units/consoles/ps1/doc/PS1_HARDWARE.md#4-the-cpu-ps1_cpu)), and `mips32_1`'s early
lookup of the next fetch line (CHANGELOG 5.57). Frames counted by the game's own counter over JTAG:

| Rev | Where | Frames a second |
| --- | --- | --- |
| 1.23 | first street, standing (141 frames in 720 vblanks) | 11.7 |
| 1.23 | first street, walking and standing (201 frames timed one by one) | 13.7 |
| 1.24 | further along the street, standing (237 frames in 719 vblanks) | 19.8 |
| 1.24 | the same stretch after another walk (203 frames in 719 vblanks) | 16.9 |
| 1.24 | the pause screen at the start of the street | 15.0 |
| 1.24 | the title's attract demo, the fight beside the car | 11.4-12.7 |
| 1.27 | the start of the first street, standing, two readings (rev 1.26 there: about 20) | 28.2, 28.2 |
| 1.27 | the title (720 frames in 720 vblanks, and in 721) | 59.9-60 |

The views differ between the revisions, so the gain is roughly 40%, not an exact figure. On rev 1.24 the CPU makes
about 25% more bus accesses a second, the GPU waits for VRAM 2% of the time and no scan-out line is late. The title
still takes one vblank a frame (719 frames in 722 vblanks).

**Where the CPU's time went on rev 1.24.** A hook in the PS1's exception vector, put there over JTAG, used timer 0
(which the game leaves alone) to record the interrupted instruction about 1,090 times a second during play. The CPU
was never idle. 58% of the samples followed a load (37% to 44% main RAM, about 14% the scratchpad), 9% a store and
about 6% were GTE commands and moves. No function took more than 19%.

**Rev 1.25** adds the [data cache](../../../../../iadtm_ip/units/consoles/ps1/doc/PS1_HARDWARE.md#data-cache). Frames a second in
the same places on both revisions:

| Where | Rev 1.24 | Rev 1.25 |
| --- | --- | --- |
| The start of the street, paused | 15.0 | 20.0 |
| The start of the street, standing | not measured | 19.1 |
| Open street after the first cutscene, standing | 19.8 | 22.5 |
| Open street after another walk | 16.9 | 19.6 |
| The attract demo's fight beside the car | 11.4-12.7 | 15.0-16.3 |

The CPU's reads on the bus fell from about 2.3 million to 0.6 million in two seconds, with more frames drawn. The title still
takes one vblank a frame (720 frames in 721 vblanks), and no scan-out line was late.

**Rev 1.26** (2026-12-20) fills the instruction cache two words a bus access. Frames a second in views like those of rev 1.25:

| Where | Rev 1.25 | Rev 1.26 |
| --- | --- | --- |
| The start of the street, standing | 19.1 | 19.9 |
| The start of the street, paused | 20.0 | 20.0 |
| Open street after another walk, standing | 19.6 | 20.4-20.6 |

Paused, the game holds one frame every three vblanks; in play it does not wait for one, so the rate follows the CPU's speed
(in the open street a frame took two to four vblanks, 401 frames timed one by one). The CPU's fetches on the bus fell from 3.5
to 2.0 million in two seconds, and from 21% to 17% of the clocks. The title takes one vblank a frame (720 frames
in 721 vblanks), the GPU waits for VRAM 2.7% of the time and no scan-out line was late. One run in each view: the gain of 4 to
5% is near what the simulation suggested, but not an exact figure.

### 512 VRAM rows: the board test

**Rev 1.18 on the board (2026-12-18).** The cube demo ran with no late scan-out line, VRAM's hit rate 94.5-94.7% and the
GPU waiting about 33% of the time. With the BIOS over JTAG, `Silent Hill`'s film played perfectly (about 15 frames a
second by the counters, no late lines, main RAM 3.5-6.4 clocks a read). The title screen then flickered, with parts
wiped, and the game hung: three faults, none in the VRAM path, fixed in rev 1.19 (below). The CD demo, the
BTNC presses, the Sony logo, LD4 and LD5, the 3D scenes and the BIOS shell are still to be checked.

The test ([plan](../../../../../iadtm_ip/units/consoles/ps1/doc/PS1_VRAM_512_PLAN.md#step-4-the-zedboard)):

1. `make bit`: done for rev 1.18, timing met (the table above). Press BTNC several times in each step below: the PS1
   must start again each time, with LD4 off.
2. `make program`: the cube demo as before (picture, tune, controllers), LD4 and LD5 off. `make cd_program`: the CD demo.
3. `make bios_program BIOS=<scph5501.bin>` with the `Silent Hill` card, then `make perf_read SECS=2 WINDOWS=80`:
   - the Sony logo whole, not wrapped (the table above shows how rev 1.16 looked);
   - the film still at 15 frames a second (49,920 DMA writes a frame, as in rev 1.16), with no late scan-out lines;
   - the 3D scenes and the title screen without the doubled and blocked-out parts;
   - from the counters: VRAM's hit rate and the GPU's waiting share in the 3D scenes (VERIFY V2 and V3), and main
     RAM's clocks a read against rev 1.16's 4.19-5.25 (V4).
4. With no card, the BIOS shell (MAIN MENU) unwrapped, with clean textures.

If a scan-out line comes late (LD5, or the late-line counter), the port is short of bandwidth at the PS1 clock (V1):
several reads in flight on HP1, or a faster AXI clock, are the plan's next steps.

**Rev 1.29** (2026-12-22) turns on the core's posted stores; simulated from snapshots of the first street, +3.8% and +4.3%. On the board (2026-12-23), each revision loaded after a power cycle and `Silent Hill` started from the card, the same place, the start of the first street, standing, two readings of 12 s each:

| Rev | Frames a second |
| --- | --- |
| 1.28 | 24.2, 24.3 (290 and 291 frames in 718 and 719 vblanks) |
| 1.29 | 25.3, 25.3 (303 frames in 718 vblanks, twice) |
| 1.30 | 27.0, 27.0, 27.1 (323 frames in 719 and 718 vblanks, 324 in 718; 2026-12-24) |

+4.5%, as the simulation said. The view is not the one rev 1.27's 28.2 was read in, so the two figures do not compare. The attract demo's fight and the title do not show the gain: they hold 4 vblanks and one vblank a frame either way. Load a new revision only after a power cycle when a game was reading the card (`BUG-100`).

## Revision history

| Version | Date | Description |
| --- | --- | --- |
| 1.0 | 2026-12-06 | First version: the PS1 at 33.854 MHz with its memories in the PS DDR, the demo, the bench; built and timed, not yet run on the board |
| 1.1 | 2026-12-06 | `ps1_ddr` and the PS1 wait for FCLK_RESET0_N; SW0 shows `ps1_ddr`'s debug byte on the LEDs; picture and sound verified on the board |
| 1.2 | 2026-12-06 | The PS1 includes its DMA controller (`ps1_dma`; the demo does not use it). Built and timed (figures above), `make sim` passes; on the board the picture and sound are as before |
| 1.3 | 2026-12-06 | `ps1_dma` gains chopping, the CPU running between DMA segments and the slice interrupt mode (the demo still uses no DMA). Rebuilt and timed, `make sim` passes; not yet run on the board |
| 1.4 | 2026-12-06 | `ps1_spu` gains reverb and IRQ9; rebuilt and timed (figures above). The demo becomes a spinning textured cube (GTE, DMA channels 2 and 6, an ordering table, three frame buffers) at 60 frames a second, with the tune through the reverb at a low volume. The bench can save several frames (`+FRAMES=n`). `make sim` passes; verified on the board |
| 1.5 | 2026-12-08 | The CPU is `mips32_1` in its R3000A mode (`FEAT-051`) in place of the vendored aoR3000; `ps1_cpu`'s instruction cache now has the PS1's 4 KB shape. Rebuilt and timed (figures above, 5 fewer block RAM tiles); `make sim` passes with the cube's picture and the tune; not yet run on the board |
| 1.6 | 2026-12-09 | USB controllers (`zedboard_usb_pad`) are digital pads in the two controller ports: `ps1_io` gains its SIO0 registers, and `ps1_digital_pad` is the pad's end. The demo reads them, shows every button and lets the D-pad turn the cube; the bench can plug pads in (`+PAD1=`, `+PAD2=`). Built and timed (figures above), `make sim` passes; one controller verified on the board |
| 1.7 | 2026-12-11 | The CD-ROM drive, its disc an SD card in a PmodSD in JA; SW1 shows the card on the LEDs. New CD demo and its disc (`make disc`, `cd_sim`, `cd_program`). Built and timed (figures above); `make sim` and `make cd_sim` pass; not yet run on the board |
| 1.8 | 2026-12-16 | Rebuilt and timed with every `mips32_1` change since 1.7 (`FEAT-051`: the R3000A mode's COP0 debug registers and DCIC trace break, 2026-12-12 and 12-13, and the 4KEc steps 4-5, which the mode leaves out): timing met (figures above; the PS1 clock's slack fell from 1.291 ns to 0.337 ns, on a GPU path, not the CPU's). `make sim` passes; not yet run on the board |
| 1.9 | 2026-12-16 | The 1.8 build's sources (main at CHANGELOG 4.58) run on the board: the CD demo from a real SD card (Gate 8) and the cube demo with a USB controller. Timing as built that day: setup 1.071 ns, hold 0.012 ns. The CD demo's board test corrected: LD6 looks steadily on while the tune plays |
| 1.10 | 2026-12-16 | No change to the hardware. A real BIOS and game: `make bios_program` and `make game_disc`; the SCPH-5501 BIOS boots, and `Silent Hill` runs to its warning screen (board test above). Next: the MDEC (`FEAT-085`) |
| 1.11 | 2026-12-16 | The MDEC (`ps1_mdec`, on DMA channels 0 and 1) and the GPU scan-out's 24-bit colour mode. `ps1_vram` no longer lets Vivado cascade its block RAMs: the first build with the new scan-out failed DRC REQP-1962 on three cascaded pairs. Setup slack 1.733 ns, hold 0.019 ns; 40,971 LUTs, 156 DSPs. On the board `Silent Hill`'s opening film plays in colour at about 4 frames a second, then the game's 3D scenes (board test above) |
| 1.12 | 2026-12-16 | Performance counters (`ps1_perf`, `FEAT-087` step 1) on the PS's EMIO GPIO, read by `make perf_read`. Setup slack 1.647 ns, hold 0.035 ns; 41,405 LUTs. On the board, during `Silent Hill`'s film: main RAM accesses 72.7% of the clocks, at 16.2-16.5 clocks a read and 12.8-13.0 a write; the DMA owns the bus 39.8% of the time |
| 1.13 | 2026-12-16 | Posted, combined main RAM writes in `ps1_ddr` (`FEAT-087` step 2): a write buffer of two 32-byte lines, each sent as one burst. Setup slack 0.227 ns, hold 0.030 ns; 42,647 LUTs. On the board, during `Silent Hill`'s film: CPU writes 2.45 clocks and DMA writes 2.02 (were 13.0 and 12.8), writes 4.1% of the clocks (were 20.8%), every kind of access 17-19% more often: about 5.1 frames a second, from 4.3 |
| 1.14 | 2026-12-17 | A read cache in `ps1_ddr` (`FEAT-087` step 3): 256 lines of 32 bytes for main RAM and the BIOS, in distributed RAM, filled by four-beat bursts; writes update it. A hit takes 2 clocks. `ps1_perf` counts hits and fills (counters 28, 29; `make perf_read` prints the hit rate). Setup slack 0.654 ns, hold 0.076 ns; 44,581 LUTs. On the board, during `Silent Hill`'s film: 84.5% of reads hit; fetches 4.19 clocks, CPU reads 5.25 and DMA reads 3.86 (were 16.3-17.3); main RAM 37% of the clocks (was 67.5%); about 14.0 frames a second decoded (was 7.5 by the same measure) |
| 1.15 | 2026-12-17 | `ps1_dma` starts a segment's next word as soon as the last is done (`FEAT-087` step 4): 3 cycles a word instead of about 6 (DMA3, the CD-ROM, keeps its pace). Setup slack 1.279 ns, hold 0.025 ns; 44,236 LUTs. On the board, during `Silent Hill`'s film: the DMA owns the bus 21.5% of the time (was 28.3%), the CPU waits for it 20.6% (was 27.6%), and the film decodes 14.9 frames a second on average and at least 14.1 in every 2-second window (was 14.0 and 11.2): its full 15 |
| 1.17 | 2026-12-18 | VRAM in the PS DDR on HP1, all 512 rows (`FEAT-091` step 4): `ps1 #(EXT_VRAM = 1)` and `ps1_vram_ddr` (its cache, write buffer and scan-out line buffer, CHANGELOG 5.12); the PS7 wrapper `hdl/ps1_zedboard_ps7.sv` with HP0 and HP1, and its bench model; six VRAM counters in `ps1_perf` (30-35); LD4 and LD5 also cover `ps1_vram_ddr`. `make sim` passes, its frame equal to rev 1.16's; `make cd_sim` passes. Not built on its own (rev 1.18's first build showed it did not fit) |
| 1.16 | 2026-12-17 | `FEAT-087` closed (step 5 of the film speed plan): `Silent Hill`'s opening film at its full 15 frames a second. A webcam at 29.5 frames a second sees a new picture every 2 camera frames (161 of 180 gaps), against every 4.9 at 21 frames a second on 2026-12-16; the counters show 14.9 frames a second decoded. No bitstream change |
| 1.18 | 2026-12-18 | The BIOS from the SD card (`FEAT-084`): `zedboard_sd_loader` (tag `PS1`) and `zedboard_ddr_writer` load it into the DDR at each reset over HP0's write channels, with the PS1 in reset; `tg16_sd_disc` is held between commands meanwhile and reads the disc from the loader's `o_next_blk`. A card without a PS1 image works as before. SW0 + SW1 show the loader on the LEDs; LD4 also covers the DDR writes. `make sd_card`, `make cd_sd_sim`. BTNC no longer cuts a DDR burst short, which could leave an HP port out of step until the next `make program`: `ps1_ddr`, `ps1_vram_ddr` and the loader finish it first (`make btnc_sim`). The first build did not fit; the VRAM cache's banks now map to block RAM, its tags to single-port LUT RAM, the write buffer of `ps1_ddr` to registers, and the loader's table holds 4 files (its new `FILES`). Setup slack 0.331 ns, hold 0.020 ns; 48,268 LUTs, 139.5 block RAM tiles. `make sim`, `make btnc_sim`, `make cd_sim` and `make cd_sd_sim` pass. Not yet run on the board |
| 1.19 | 2026-12-18 | Three faults seen in `Silent Hill` on rev 1.18, found by reading the stopped game's RAM and VRAM over JTAG. (1) Wiped textures, then a hang: the CPU killed a GTE command when an interrupt arrived at it, and the BIOS, which expects it to have run, skips it. The interrupt is now taken at the next instruction. (2) Flicker: the VGA frame ran free at 59.89 Hz against the PS1's 59.79, so buffer swaps fell inside the picture; it now locks to the PS1's vblank. (3) The bottom 16 rows came from the other buffer: GP1(07h)'s line range now applies. `make sim`, `make btnc_sim`, `make cd_sim` and `make cd_sd_sim` pass. Setup slack 0.175 ns, hold 0.034 ns; 48,622 LUTs, 13,297 of 13,300 slices. On the board: the film clean, the title still flickering |
| 1.20 | 2026-12-19 | The scan-out takes new display settings as late as it can before the first line is read ahead, and shows 480-line interlace one field a pass, rows doubled. On the board the title still flickered |
| 1.21 | 2026-12-19 | In 480-line interlace the GPU leaves out the rows of the field on display (E1h bit 10 clear), as the PS1 does. On the board: no flicker, but the title faded to white, its frames taking two vblanks. Setup slack 0.118 ns, hold 0.024 ns |
| 1.22 | 2026-12-19 | Less GPU work a pixel: no VRAM read under opaque pixels (one a cycle for flat shapes), texels reused within a word, gradients divided four bits a cycle. The captured title frame takes 11.9-12.8 ms in simulation, from 19.1-21.8. On the board the title is clean but still takes two vblanks. Setup slack 0.623 ns, hold 0.010 ns |
| 1.23 | 2026-12-19 | `ps1_vram_ddr` reads lines ahead, runs its reads and writes at once and sends buffer lines without waiting for each response; opaque flat shapes and fills write four pixels a cycle. The captured start-up logo frame takes 14.5-15.4 ms in simulation, from 20.9-23.7. A textured rectangle loads its own palette: the `N` of `OPTION` had the one before. On the board the title is clean and runs at a frame every vblank. Setup slack 0.297 ns, hold 0.036 ns; every slice in use |
| 1.24 | 2026-12-19 | `ps1_cpu` posts its stores, starts reads a cycle sooner and reads ahead in instruction-cache line fills; `mips32_1` looks the next fetch line up early (CHANGELOG 5.57). On the board `Silent Hill`'s first street runs at 17-20 frames a second, from 12-14. Setup slack 0.712 ns, hold 0.037 ns |
| 1.25 | 2026-12-19 | `ps1_cpu` has a 4 KB data cache for main RAM, cleared by the DMA's writes, and a scratchpad that answers a cycle sooner from one block RAM, not four. On the board `Silent Hill`'s first street runs at 19-22 frames a second, from 17-20. Setup slack 0.381 ns, hold 0.042 ns |
| 1.30 | 2026-12-24 | The core's load slot is on (`mips32_1`'s `LOAD_SLOT = 1`, its 7.85 and 7.88; CHANGELOG 6.78 and 7.03): a load leaves EX as its address goes out, and an instruction that reads its register waits in RD until the clock after the value arrives. `ps1_cpu`'s data cache forwards a line written in the clock it is read, after the block RAM's read register. On the board (after a power cycle, `Silent Hill` from the card, the start of the first street as for rev 1.29) 27.0 frames a second, +6.7% (simulated from snapshots: +6.6% and +5.3%). Setup slack 0.251 ns, hold 0.018 ns, 49,104 LUTs (92%). Built with `tg16_sd_disc` as before CHANGELOG 6.89: with that change (sampling MISO at SCLK's fall) the card's replies were read a bit late on the board, the BIOS found no disc, and it was taken out |
| 1.29 | 2026-12-22 | The core's posted stores are on (`mips32_1`'s `POSTED_STORES = 1`, CHANGELOG 7.77 of `mips32_1`): a store leaves EX into a two-entry buffer and the core goes on, where before it waited in EX for the bus. `ps1` passes the new parameter `POSTED_STORES` to `ps1_cpu` (0 by default); the ZedBoard top sets 1. Simulated from snapshots of `Silent Hill`'s first street: 27.76 to 28.81 and 23.89 to 24.91 frames a second (+3.8%, +4.3%); the title stays a frame every vblank and the attract demo's fight 4 vblanks a frame. `cpu_trace` 92/92, `system_trace` 70/70, `ddr_trace` 60/60 and `ddr_trace_big` 50/50 with them on; `make sim` and `make cd_sim` pass. Setup slack 0.093 ns, hold 0.035 ns, 49,331 LUTs, 13,282 of 13,300 slices, 90.5 of 140 block RAM tiles. On the board 2026-12-23: the start of the first street, standing, 25.3 frames a second against rev 1.28's 24.2 in the same place (+4.5%). Caches of 64 KB (instruction, or both) did not route: the 64/32 build still had 108,450 overlapping nodes after 2.5 hours |
| 1.27 | 2026-12-20 | On the board 2026-12-20: `Silent Hill`'s title a frame every vblank, the start of the first street 28.2 frames a second (rev 1.26: about 20); walking not yet measured. The CPU's instruction and data caches are 32 KB each, from 4, in block RAM the VRAM cache gives up at 128 rows, from 256 (CHANGELOG 5.97 and 6.04). Simulated from snapshots of `Silent Hill`: the first street 22.4 to 27.5 frames a second, the attract demo's fight 12 to 15, the title still a frame every vblank. Setup slack 0.647 ns, hold 0.022 ns, 49,014 LUTs, 33,804 registers, 90.5 of 140 block RAM tiles (85 RAMB36, 11 RAMB18) |
| 1.26 | 2026-12-20 | The instruction cache fills two words a bus access (CHANGELOG 5.87). On the board `Silent Hill`'s first street runs 4 to 5% faster than on rev 1.25 in the same views, 20-20.6 frames a second; the title still takes one vblank a frame and no scan-out line was late. Setup slack 0.501 ns, hold 0.047 ns, 49,402 LUTs, all slices |
