# TurboGrafx-16 / PC Engine

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

The TurboGrafx-16 (PC Engine) console on one 21.477 MHz master clock: the HuC6280 CPU and
PSG ([`huc_6280`](../../cpu/huc_6280/README.md)), 8 KB of work RAM, the HuCard ROM in block
RAM, the HuC6270 VDC with 64 KB of VRAM, the HuC6260 VCE and one pad, two-button or six-button. The picture
is line-doubled to VGA (512 x 480 clocks of a 640 x 480-class mode) from the same clock.

| Field | Value |
| --- | --- |
| Status | Simulation: every bench passes (15 in `make verilator_all`), `Bonk's Adventure` reaches gameplay in `tg16_rom_tb` (rerun 2026-12-06), and with `CD_ENA` the Super System Card 3.0 boots to its title screen (`FEAT-049` phase 1, no drive yet) |
| Boards | [ZedBoard](../../../../iadtm_fpga/xilinx/zedboard_xc7z020/tg16/README.md): **Hardware Verified** (2026-12-04) with `Bonk's Adventure`: picture and every pad input; sound Hardware Verified 2026-12-05. |
| Top level | [`hdl/tg16.sv`](hdl/tg16.sv) |
| Clock | One 21.477 MHz clock from the board; memories read on its falling edge |
| Not modelled | The multitap, CD-ROM (`FEAT-049`), the SuperGrafx and Arcade Card (`FEAT-050`) |

![Top-level block diagram](doc/tg16_fpga_top.svg)

*The diagram predates the 2026-12-04 rewrite: it still shows the deleted raster engine and
two clock domains.*

## Modules

| File | What it is |
| --- | --- |
| `tg16.sv` | The console: system, VDC, VCE, pad port; aligns sync and data enable with the VCE's registered color; the PSG's signed stereo samples (`o_audio_left`, `o_audio_right`, +/-24,575 at full volume), with `CD_ENA` mixed with the CD audio and the ADPCM; with `EXTERNAL_CART_ENA` the HuCard (and with `CD_ENA` Super RAM and CD RAM) on the `o_cart_*` bus, which marks the clock the CPU ends its cycle in (`o_cart_ena`) and waits on `i_cart_ready` |
| `tg16_system.sv` | HuC6280 integration: 21-bit physical decode, boot ROM or HuCard ROM, mirrored work RAM, VDC/VCE bus, internal PSG, timer and I/O windows, optional external cartridge bus; with `CD_ENA` the TurboDuo's Super RAM, CD RAM (in block RAM, or on the external bus), backup RAM and the CD interface window |
| `tg16_cd.sv` | The CD-ROM² interface's registers at `$FF:$1800` and the Super System Card signature (`CD_ENA`): the host side of the SCSI bus (SEL, ACK, RST, `$1808`'s automatic ACK), the interrupt status and IRQ2, the backup RAM lock; holds the drive |
| `tg16_cd_drive.sv` | The CD-ROM drive as a SCSI target (after Mednafen's `scsicd.cpp`): bus phases, the PCE command set, a 2048-byte sector FIFO at the drive's 126,000 bytes a second, CD audio (a two-sector buffer played at 44.1 kHz); reads a disc image through its image port |
| `tg16_cd_adpcm.sv` | The ADPCM unit (after Mednafen's `pcecd.cpp`): 64 KB ADPCM RAM, its address, data, command and rate ports with their delays, DMA from the drive, the length counter with half and end, and an MSM5205 decoder |
| `tg16_vdc.sv` | HuC6270 registers and status, 64 KB VRAM (`true_dual_port_memory`), raster counter and compare, vertical blank, VRAM-VRAM and SATB DMA, line timing, the window placed by HSR and VPR |
| `tg16_vdc_render.sv` | The picture, one line at a time: sprite evaluation from the internal SAT, background fetch, sprite cells, sprite 0 collision, two line buffers, scan-out |
| `tg16_vce.sv` | HuC6260: 512-entry GRB palette, color table address and data ports, dot clock select (`o_dot_div`), registered 8-bit RGB |
| `tg16_controller_port.sv` | The pad: SEL and CLR select the nibble the I/O port reads; as a six-button pad, each CLR pulse switches to or from the second bank (III-VI) |

## Memory map (physical, 21 bits)

| Banks | Use |
| --- | --- |
| `$00-$7F` | HuCard ROM (`CARTRIDGE_ENA = 1`). 384 KB cards are mapped as the real 3 Mbit HuCard: `$00-$3F` the first 256 KB, `$40-$7F` the last 128 KB twice. Other sizes mirror |
| `$00` | 8 KB boot ROM instead, when `CARTRIDGE_ENA = 0` |
| `$68-$7F` | Super RAM, 192 KB (`CD_ENA`; over the HuCard) |
| `$80-$87` | CD RAM, 64 KB (`CD_ENA`) |
| `$F7` | Backup RAM, 2 KB at `$0000-$07FF` (`CD_ENA`): unlocked by writing `$1807` with bit 7 set, locked by reading `$1803` and at reset; locked, or past 2 KB, it reads `$FF` and ignores writes |
| `$F8-$FB` | 8 KB work RAM, mirrored |
| `$FF` | I/O: VDC `$0000-$03FF`, VCE `$0400-$07FF`, PSG `$0800`, timer `$0C00`, I/O port `$1000`, CD interface `$1800-$1BFF` (`CD_ENA`) |
| Anything else | Open bus, reads `$FF` |

The I/O port reads bit 7 = 1 (no CD-ROM; 0 with `CD_ENA`), bit 6 = 0 (a TurboGrafx, not a PC Engine), bits
5:4 = 1 and the pad's nibble in bits 3:0. Writing bit 0 sets SEL (1: Up, Right, Down, Left;
0: I, II, Select, Run), bit 1 CLR (1: all four read pressed, as on the real pad). With
`i_pad6_ena` (the six-button pad's 2/6 switch) each CLR pulse switches banks: in the second,
SEL 1 reads 0000 (all directions pressed, which a real pad cannot do: the sign games look
for) and SEL 0 reads III, IV, V, VI (`i_pad6`) on bits 0-3.

### TurboDuo (`CD_ENA`, `FEAT-049`)

The HuCard ROM holds the Super System Card 3.0 (256 KB). The CD interface (`tg16_cd`,
after Mednafen's `pcecd.cpp`) reads, by A3:A0: `0` SCSI status (BSY 7, REQ 6, MSG 5, C/D 4,
I/O 3; writing pulses SEL), `1` data, `2` ACK (bit 7) and interrupt enables, `3` interrupt
status (6 data ready, 5 transfer done, 4 subchannel, 3 ADPCM end, 2 ADPCM half; bit 1
toggles on each read, which also locks the backup RAM), `4` SCSI RST (bit 1), `5`/`6` CD
audio sample, `7` subchannel FIFO (writing bit 7 unlocks the backup RAM), `8` data with
automatic ACK, `A`-`D` ADPCM buffer, DMA control, status, command. `$18C0-$18C3` (any
address with A7:A6 set and A3:A2 clear) read `$00 $AA $55 $03`, the Super System Card's
signature. IRQ2 is (register 2 & register 3 & `$7C`) != 0.

The drive (`tg16_cd_drive`, after Mednafen's `scsicd.cpp`) answers on the bus: SEL in bus
free starts the command phase; bytes move by levels (REQ up with a byte, REQ and ACK both
up ends it, both down lets the next start); 6 command bytes for opcodes `$0x-$1x`, 12 for
`$Ax-$Bx`, else 10; then status (0 good, 1 check condition) and message 0. Commands: `$00`
test unit ready, `$03` request sense, `$08` read(6), `$D8`/`$D9` audio start and end (LBA,
MSF or track; play, pause, loop, interrupt), `$DA` pause, `$DD` subchannel Q, `$DE` TOC.
A read raises status bit 6 (data ready) as each sector reaches the FIFO and drops it when
the FIFO runs dry; after the last sector, bit 5 (done) comes with the status phase, and
bus free clears it. `$1808` returns the data byte and raises ACK for 45 clocks, the
System Card's fast path. RST (register 4 bit 1, rising) returns the drive to bus free.

The disc is an image from `sw/tg16_cd_image.py GAME.cue OUT.img` (raw 2352-byte BIN
tracks; `--toc` prints the table): a 512-byte header (`IADTMPCE`, first and last track,
lead-out LBA, each track's start LBA and control byte), then sector s at byte
512 + 2560 s (2352 raw bytes and 208 zero bytes, so a sector is five 512-byte SD blocks).
The drive asks its image port for the header (after reset, and when `i_cd_img_present`
rises) and for one sector at a time, and takes the bytes in order with a valid strobe. In
simulation `hvl/tg16_cd_disc_model.sv` answers from the file named by `+CD_IMAGE`; on the
ZedBoard, `tg16_sd_disc` reads the image from a PmodSD (the TurboDuo build in
`iadtm_fpga/xilinx/zedboard_xc7z020/tg16`). A data read asks for each sector when the FIFO
is empty and SECTOR_CLKS have passed since the last request (three times that from the
command for the first), so an image source slower than the disc model (an SD card) costs
no speed as long as a sector arrives within SECTOR_CLKS.

CD audio: while playing, the drive reads the sectors from the play position on into a
two-sector buffer (the image port is free then: a read(6) stops the audio, as in Mednafen)
and puts out one stereo sample (16-bit, little-endian, left first) every 487 clocks
(44,101 Hz, so a sector of 588 samples is 1/75 s); the position steps after each sector,
and at the end position play stops, loops or raises done. Paused, stopped or waiting for a
sector, the output is 0. `$1805`/`$1806` read the current sample (the right channel with
`$1803` bit 1 set, else the left: not yet checked against hardware). The fader (`$180F`)
fades the CD audio (bit 1 clear) or the ADPCM (bit 1 set) from full to silent over 6 s
(2.5 s with bit 2) while bit 3 is set. With `CD_ENA`, `o_audio_left`/`o_audio_right` are
(PSG + CD audio + 8 x ADPCM) / 2, saturated (levels not yet compared with hardware);
`o_cd_left`, `o_cd_right` and `o_cd_adpcm` give them apart.

The ADPCM unit (`tg16_cd_adpcm`) holds 64 KB of RAM. `$1808`/`$1809` (writes) set its
address register; `$180D` bit 1 rising sets the write pointer and bit 3 rising the read
pointer to it (to it - 1 with bit 0 or bit 2 clear), bit 4 loads the length counter from it
and holds it, bit 5 plays, bit 7 resets. A `$180A` write stores a byte 30 clocks later; a
`$180A` read returns the buffer and refills it 57 clocks later; `$180C` shows read pending
(7), playing (3), write pending (2) and end (0). With `$180B` bits 1:0 set, each data-in
byte goes to the RAM as a write, through the `$1808` automatic ACK (DMA). Each write counts
the length up and each read or played byte down; below 32768 is half (`$1803` bit 2), past
0 is end (bit 3). Playback decodes the high nibble of each byte first, at 32 kHz /
(16 - `$180E`), and stops one byte after end. Its 12-bit output (`o_cd_adpcm`) goes into the
mix above.

With the Super System Card 3.0 (`-GCD_ENA=1 -GCART_BYTES=262144`, 2026-12-06): the title
screen ("SUPER CD-ROM² SYSTEM VER. 3.00", the credits, then "PUSH RUN BUTTON!") by frame
600. With `+CD_IMAGE=exile.img` and Run at frame 400, the BIOS sends test unit ready and
reads the TOC (tracks 01-28, lead-out 50:41:03), reads the IPL (2 sectors at LBA 2493,
track 2) and the 4 after it, and the game's loader reads 124 sectors from LBA 4543, then 20
from LBA 4671 by DMA into the ADPCM RAM. The intro follows: "IN A WORLD TORN BY HATE / CAN
THERE EVER BE PEACE?" (frame 600), the hero's portraits (1350, 1950), the wizard (2399);
at frame 922 it reads subchannel Q and the TOC and plays CD audio from track 19 to track 20
in interrupt mode. The intro music, recorded with `+WAV`, matches track 19 read straight
from the image (correlation 0.986 to 0.994, gain 0.49 through the mix's halving; it runs
30 ppm fast, as 44,101 Hz does). The intro plays no ADPCM up to frame 3600. `+TRACE_CD=<n>` prints each command, its
status and each sector read; `+TRACE_CDREG=<n>` (from `+TRACE_CDREG_AT=<f>`) each CPU
access to `$1800-$1BFF`; every 60 frames the log shows how long the ADPCM has played.

## Video

- **Timing.** One TG-16 line is 1,364 clocks, shown as two VGA lines of 682 (31.5 kHz); 263
  TG-16 lines, so 526 VGA lines (59.9 Hz). Hsync is low for clocks 0-81, the picture is
  clocks 123-634; vsync is low on VGA lines 490-491, the picture is lines 0-479.
- **Window.** (HDR + 1) x 8 dots at the VCE's dot clock (/4, /3 or /2 of the master clock),
  VDW + 1 lines, placed as the chip places it: the first display line VSW + VDS + 3 lines
  after vertical sync (VPR), the first dot (HSW + HDS + 2) x 8 dots after horizontal sync
  (HSR). The VCE ends the frame after 263 lines, so VCR and HDE do not show. The VGA picture
  shows the 240 lines from 20 after vertical sync, starting 192 master clocks after
  horizontal sync (`V_REF`, `H_REF`), where the power-on values (VPR `$0F02`, HSR `$0202`,
  256 dots at /4) fill it exactly; a window placed elsewhere is cut where it leaves the
  picture, as a TV's overscan cuts it. The overscan color (VCE entry `$100`) is around it.
- **Composing.** Each line is composed during the one before it into one half of two
  512-entry line buffers (background and sprite) while the other half is shown: up to 16
  sprite cells from the internal SAT (a 17th sets the overflow flag), then 8 clocks per
  background tile, then 16 clocks per sprite cell, about 900 of the 1,364 clocks.
- **Raster compare.** The raster counter is 64 on the first display line and counts on
  through vertical blank to the next frame's first display line; the interrupt is
  raised one line before the line is composed, so the CPU has a line to change BXR, BYR
  or CR before they are latched.
- **SATB DMA.** 256 words into the internal SAT during vertical blank, through the
  renderer's VRAM port.
- **Sprite 0 collision.** SAT entry 0's cells are drawn last; if one of their opaque pixels
  falls on an opaque pixel of another sprite on the same line, status bit 0 is set (with
  CR bit 0) and raises IRQ1.

`tg16_vdc_tb` compares five random frames (BAT sizes, scroll, sprite sizes and flips,
priority, dot clocks, window sizes and places, some cut at the picture's edges) with a
reference model pixel for pixel; `+SEED=<n>`
picks the frames.

## Benches

```bash
export VERILATOR_HOME=/NAS/tools/verilator/5.052
make verilator_all                    # The 16 benches
make verilator_all TOPS=tg16_vdc      # One of them
```

| Bench | Checks |
| --- | --- |
| `tg16_vdc` | Registers, VRAM ports, status and IRQ, DMA, raster compare (in vertical blank too), five random frames against a model, sprite 0 collision (43 checks) |
| `tg16_vce` | Palette ports, dot clock select, RGB and blanking (10) |
| `tg16_controller_port` | Every button combination with SEL and CLR, as a two-button and as a six-button pad, and the bank alternation (1,767) |
| `tg16_fpga_top` | The whole console running `sw/tg16_test_card.hex`: VGA timing, the card's picture, the pad (17) |
| `tg16_system`, `tg16_cart`, `tg16_clocking`, `tg16_bus_control`, `tg16_wram_mirror`, `tg16_video_bus`, `tg16_psg` | CPU integration, ROM and RAM decode, CPU speed modes, RDY/NMI, PSG |
| `tg16_hucard_compat`, `tg16_external_cart`, `tg16_trace_parity` | HuCard bank decode, the external cartridge bus, a frozen 512-fetch trace |
| `tg16_cd` | The CD interface and drive through the CPU port, against a synthetic three-track image: no disc (not ready), the TOC (`$DE` 0, 1, 2, `AA`), read(6) of two sectors by `$1801` and `$1808` with the ready and done interrupts and IRQ2, read errors and request sense, a 10-byte unknown command, audio start by LBA, track and MSF, subchannel Q, pause, interrupt mode, RST in mid-read; ADPCM writes and reads by the pointers, DMA of a sector from the drive, the length counter with half, end and IRQ2, and a short playback; CD audio samples from the image, `$1805`/`$1806`, the fader, silence when paused; the disc taken out (258) |
| `tg16_syscard` | The TurboDuo memory map (`CD_ENA`), run by `sw/tg16_syscard_test.hex`: Super RAM and CD RAM banks, the HuCard below them, backup RAM locked, unlocked and past 2 KB, the signature, the CD registers with no drive, the I/O port's CD bit; IRQ2 stays high (33) |

`sw/tg16_test_card.py` builds `sw/tg16_test_card.hex`, an 8 KB HuCard: stripes in a red
border (HSR `$0402` centers them), their color following the direction buttons. It is the default ROM of the board
builds.

### Running a HuCard

`hvl/tg16_rom_tb.sv` runs a ROM image on the whole console and saves frames as PPM files.
It is not in `TOPS`, because no commercial ROM is kept here. Convert the image with
the ZedBoard build's `sw/tg16_rom_image.py <out dir> <game.pce>` (it keeps a 384 KB image at
384 KB; `sw/tg16_tools/tg16_rom_to_hex.py` pads it to 512 KB, which does not load into a
384 KB build), then build with Verilator, giving the ROM size (and `-GCD_ENA=1
-GCART_BYTES=262144` for the System Card):

```bash
verilator --binary -j 0 -Wno-fatal --top-module tg16_rom_tb -GCART_BYTES=393216 \
    <the HDL files of inc/tg16_filelist.mk> hvl/tg16_rom_tb.sv -o rom_tb
obj_dir/rom_tb +ROM=game.hex +FRAMES=900 +FRAME_OUT=f +FRAME_AT=300,600,900 +PAD=400:80,410:00
```

`+WAV=<file>` records the PSG as a 16-bit stereo WAV file, each sample the mean of 512
clocks (41.95 kHz), as the ZedBoard's codec receives it. `+PAD=f:v,...` sets the pad from vertical blank f on (pressed = 1: Run, Select, II, I, Left,
Down, Right, Up, so `80` is Run; bits 11:8 VI, V, IV, III, with `+PAD6` for a six-button pad); `+TRACE_VDC`, `+TRACE_CPU`, `+TRACE_AT` and `+DEBUG` print
VDC/VCE accesses, instruction fetches and register state. About 60 ms of console time a
second of simulation (900 frames in four minutes).

`Bonk's Adventure` (384 KB, 2026-12-04): the title screen with its scrolling logo and
credits, the intro after Run, then level 1-1 with sprites, the HUD and the volcano palette
cycle; holding Right walks Bonk on and scrolls the level, I jumps, II headbutts, and Run
pauses. Its title music, recorded with `+WAV`, is in tune: the pitches found are notes
(F2-F5, G3, A#3, D#4, E4), peaking around -15 dBFS.

## Board builds

- [ZedBoard](../../../../iadtm_fpga/xilinx/zedboard_xc7z020/tg16/README.md): `make bit
  TG16_ROM=<game.pce>` builds a HuCard of up to 384 KB into block RAM. With `Bonk's
  Adventure` (384 KB): 2,734 LUTs, 117.5 of 140 block RAM tiles, setup slack 6.1 ns; it
  plays on the board as in simulation.

## Open items

- Loading HuCards at run time, for example from a PmodSD as the ZedBoard SNES does (`FEAT-041`).
- Wider game compatibility.
- The TurboDuo: CD-ROM² unit and Super System Card 3.0 (`FEAT-049`); then the Arcade Card and the SuperGrafx (`FEAT-050`).

## Revision History

| Date | Commit | Phase | Summary |
| --- | --- | --- | --- |
| 2026-08-02 | `3005ccc3` | P0 | Initial HuC6280 EP4CE6 baseline, smoke test, VGA diagnostics, fit, SOF, and timing. |
| 2026-08-04 | `e3f2e4ae` | P1 | HuCard conversion, cartridge simulation, WRAM/debug regressions, and gate stabilization. |
| 2026-08-05 | `e7552514` | Gates D-M | Added exact master/CPU clocking, VCE palette and dot clocks, complete PSG audio behavior, external wait/interrupt controls, and deterministic integrated regression through Gate M. |
| 2026-08-05 | `930f38d6` | Gates N-O / P preflight | Added HuCard compatibility, frozen trace parity, fitted board video/audio/input/IRQ paths, CDC constraints, SOF, and positive TimeQuest closure. |
| 2026-08-31 | `8817fab6` | Renderer pipeline | Replaced the diagnostic pixel scene with real renderer-driven video: `tg16_vdc.sv`'s VRAM is now a real 64 KiB dual-port memory (was a 16-word placeholder) with a new pixel-domain raster read port and BXR/BYR/MWR scroll/map-size registers; `tg16_bg_renderer.sv`/`tg16_sprite_renderer.sv` rewritten as stateless decode blocks (no private memory); added `tg16_raster_engine.sv` (scanline compose sequencer) and `tg16_line_buffer.sv` (double-buffered scanout); wired into `tg16.sv`/`tg16_board_io.sv` with no FPGA-target conditionals. Not yet synthesized against a real target -- see [Open Items](#open-items). |
| 2026-10-13 | `37f72ad5` | FPGA synthesis | `tg16_sprite_renderer.sv`: the slot loop index is now local to the loop. As a module-scope variable assigned only under `i_enable` it inferred a latch, which Quartus rejects in `always_comb`. No functional change; `make sim` passes. With the same commit's `huc_6280_psg` fix the unit completes `xilinx_synth` and `altera_synth`. |
| 2026-10-28 | _pending_ | Verification | `tg16_external_cart_tb.sv` loads its image by the same unit-relative path as the other benches (it used a repository-root path, so `$readmemh` found nothing when the bench ran from the unit directory) and expects the image's reset vector `$E000` (it compared byte `$1FFF` with `$00`). It now passes; `make verilator_all` also reports every failing bench (BUG-021). |
| 2026-11-01 | _pending_ | ASIC preparation | `make librelane_prepare` elaborates `tg16_system` (`LIBRELANE_TOP`), since the board top `tg16` instantiates Altera's `altpll`, with `--best-effort-hierarchy` because yosys-slang cannot inline the `t_dat` inout connection (yosys-slang issue #143). Part of VER-018. |
| 2026-11-27 | `f3a40c58` | Gates N-O | `tg16_hucard_compat` and `tg16_trace_parity` pass again; both benches predated RTL that is right. The HuCard bench left `i_video_rdat` unconnected, so its bank `$FF` read (the VDC page, decoded onto the video bus since the bench was written) saw `$00` instead of the old open-bus `$EA`; it now drives the bus with `$EA`, so the check still tells a video-bus read from a cartridge leak (`$99`). The frozen trace had been generated by an older core whose `TAM` corrupted Y, S and P (`1F`/`FF`/`FF` from fetch 24 on); the address and opcode streams of all 512 fetches match the current core, so `hvl/reference/huc6280_system_smoke.trace` is regenerated from it. All 20 `verilator_all` benches pass (`VER-023`). |
| 2026-12-04 | `a60e9c4b` | VDC rewrite, ZedBoard | The VDC and VCE are rewritten to the real HuC6270/HuC6260 on one master clock: real register map and status, a line renderer (`tg16_vdc_render.sv`) with internal SAT, BYR/raster-compare timing as the chip's, and line-doubled VGA. The raster engine, line buffer, BG/sprite renderers and board I/O blocks and their benches are deleted; new benches compare whole frames with a model. The cartridge occupies banks `$00-$7F` with the 384 KB mapping, open bus reads `$FF`, and the pad port is the real SEL/CLR multiplexer. With two HuC6280 fixes (zero page and stack at `$2000`/`$2100`, the `(zp)` addressing mode), `Bonk's Adventure` reaches gameplay. New ZedBoard build. |
| 2026-12-04 | `55d5a7cf` | Board test | The ZedBoard build runs `Bonk's Adventure` on the board: title screen, Run, level 1-1, walking and scrolling, I and II, pause, reset. Hardware Verified. |
| 2026-12-04 | `255285bd` | Sound | `tg16` (and `tg16_system`, `huc6280`) bring out the PSG's signed stereo samples; the PSG's are 256 times larger (bits 22:7 of the mix, not 30:15), so they use the 16-bit range. The ZedBoard build plays them through the ADAU1761 codec. `tg16_rom_tb` gains `+WAV`. |
| 2026-12-05 | `2fcf8be1` | Sound board test | The ZedBoard build's sound is heard: the title music in both ears, and the music and the jump sound in play. Sound Hardware Verified. |
| 2026-12-06 | `271c76b9` | TurboDuo phase 0 | Sprite 0 collision; the window placed by HSR and VPR (cut at the picture's edges, raster counter through vertical blank, unseen display lines still cleared); the six-button pad (`i_pad6`, `i_pad6_ena`). `tg16_vdc_tb` and `tg16_controller_port_tb` extended; the test card sets HSR to stay centered. All 14 benches pass, and `Bonk's Adventure` runs as before (`FEAT-049`). |
| 2026-12-06 | `271c76b9` | TurboDuo phase 1 | `CD_ENA`: Super RAM ($68-$7F), CD RAM ($80-$87), backup RAM ($F7, lock and unlock), the I/O port's CD bit, and the new `tg16_cd` (the CD interface's registers, IRQ2, the Super System Card signature; no drive). New bench `tg16_syscard` (33 checks) with `sw/tg16_syscard_test.py`. The Super System Card 3.0 boots to its title screen in `tg16_rom_tb` (`-GCD_ENA=1`). All 15 benches pass (`FEAT-049`). |
| 2026-12-06 | `271c76b9` | TurboDuo phase 2 | The drive: new `tg16_cd_drive` (SCSI phases, the PCE commands, sector FIFO, audio position, image port) inside `tg16_cd` (SEL, ACK, RST, `$1808` automatic ACK, interrupt bits); `sw/tg16_cd_image.py` and `hvl/tg16_cd_disc_model.sv` (`+CD_IMAGE`, `+TRACE_CD`). New bench `tg16_cd` (229 checks). `Exile` boots to its loader, then stalls at its fourth read (`FEAT-049`). All 16 benches pass. |
| 2026-12-06 | `d482e56b` | TurboDuo phases 3 and 4 | New `tg16_cd_adpcm` (64 KB ADPCM RAM, ports, DMA from the drive, length with half and end, MSM5205); the drive plays CD audio (two-sector buffer, 44,101 Hz); `$1805`/`$1806`, the `$180F` fader, and the mix of PSG, CD audio and ADPCM in `tg16`. `tg16_cd` bench 258 checks. `Exile` gets past its ADPCM DMA and plays its intro with its music (`FEAT-049`). All 16 benches pass. |
| 2026-12-06 | `359cd701` | TurboDuo phase 6 (ZedBoard) | `tg16` brings the external cartridge bus out with `EXTERNAL_CART_ENA` (`o_cart_*`, and `o_cart_ena` from `tg16_system`: the clock the CPU ends its cycle in); the drive's sector timer runs from the request, so an image source's latency overlaps it. The ZedBoard TurboDuo build (`iadtm_fpga/xilinx/zedboard_xc7z020/tg16`, `DUO=1`) puts the bus in the PS DDR and reads the disc from a PmodSD; `Exile` runs on its board model to the intro with music (`FEAT-049`). All 16 benches pass. |
