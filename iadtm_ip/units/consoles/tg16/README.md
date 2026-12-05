# TurboGrafx-16 / PC Engine

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

The TurboGrafx-16 (PC Engine) console on one 21.477 MHz master clock: the HuC6280 CPU and
PSG ([`huc_6280`](../../cpu/huc_6280/README.md)), 8 KB of work RAM, the HuCard ROM in block
RAM, the HuC6270 VDC with 64 KB of VRAM, the HuC6260 VCE and one standard pad. The picture
is line-doubled to VGA (512 x 480 clocks of a 640 x 480-class mode) from the same clock.

| Field | Value |
| --- | --- |
| Status | Simulation: every bench passes (14 in `make verilator_all`), and `Bonk's Adventure` reaches gameplay in `tg16_rom_tb` |
| Boards | [ZedBoard](../../../../iadtm_fpga/xilinx/zedboard_xc7z020/tg16/README.md): **Hardware Verified** (2026-12-04) with `Bonk's Adventure`: picture and every pad input; sound Hardware Verified 2026-12-05. [Cmod A7-35T](../../../../iadtm_fpga/xilinx/cmod_a7_xc7a35t/tg16/README.md): wrapper only, never built |
| Top level | [`hdl/tg16.sv`](hdl/tg16.sv) |
| Clock | One 21.477 MHz clock from the board; memories read on its falling edge |
| Not modelled | Sprite 0 collision (status bit 0 reads 0), HSR/VPR/VCR window placement, the six-button pad and multitap at the top level, CD-ROM, the SuperGrafx |

![Top-level block diagram](doc/tg16_fpga_top.svg)

*The diagram predates the 2026-12-04 rewrite: it still shows the deleted raster engine and
two clock domains.*

## Modules

| File | What it is |
| --- | --- |
| `tg16.sv` | The console: system, VDC, VCE, pad port; aligns sync and data enable with the VCE's registered color; the PSG's signed stereo samples (`o_audio_left`, `o_audio_right`, +/-24,575 at full volume) |
| `tg16_system.sv` | HuC6280 integration: 21-bit physical decode, boot ROM or HuCard ROM, mirrored work RAM, VDC/VCE bus, internal PSG, timer and I/O windows, optional external cartridge bus |
| `tg16_vdc.sv` | HuC6270 registers and status, 64 KB VRAM (`true_dual_port_memory`), raster counter and compare, vertical blank, VRAM-VRAM and SATB DMA, line timing |
| `tg16_vdc_render.sv` | The picture, one line at a time: sprite evaluation from the internal SAT, background fetch, sprite cells, two line buffers, scan-out |
| `tg16_vce.sv` | HuC6260: 512-entry GRB palette, color table address and data ports, dot clock select (`o_dot_div`), registered 8-bit RGB |
| `tg16_controller_port.sv` | Standard pad: SEL and CLR select the nibble the I/O port reads |

## Memory map (physical, 21 bits)

| Banks | Use |
| --- | --- |
| `$00-$7F` | HuCard ROM (`CARTRIDGE_ENA = 1`). 384 KB cards are mapped as the real 3 Mbit HuCard: `$00-$3F` the first 256 KB, `$40-$7F` the last 128 KB twice. Other sizes mirror |
| `$00` | 8 KB boot ROM instead, when `CARTRIDGE_ENA = 0` |
| `$F8-$FB` | 8 KB work RAM, mirrored |
| `$FF` | I/O: VDC `$0000-$03FF`, VCE `$0400-$07FF`, PSG `$0800`, timer `$0C00`, I/O port `$1000` |
| Anything else | Open bus, reads `$FF` |

The I/O port reads bit 7 = 1 (no CD-ROM), bit 6 = 0 (a TurboGrafx, not a PC Engine), bits
5:4 = 1 and the pad's nibble in bits 3:0. Writing bit 0 sets SEL (1: Up, Right, Down, Left;
0: I, II, Select, Run), bit 1 CLR (1: all four read pressed, as on the real pad).

## Video

- **Timing.** One TG-16 line is 1,364 clocks, shown as two VGA lines of 682 (31.5 kHz); 263
  TG-16 lines, so 526 VGA lines (59.9 Hz). Hsync is low for clocks 0-81, the picture is
  clocks 123-634; vsync is low on VGA lines 490-491, the picture is lines 0-479.
- **Window.** (HDR + 1) x 8 dots at the VCE's dot clock (/4, /3 or /2 of the master clock),
  VDW + 1 lines, centered; the overscan color (VCE entry `$100`) is around it.
- **Composing.** Each line is composed during the one before it into one half of two
  512-entry line buffers (background and sprite) while the other half is shown: up to 16
  sprite cells from the internal SAT (a 17th sets the overflow flag), then 8 clocks per
  background tile, then 16 clocks per sprite cell, about 900 of the 1,364 clocks.
- **Raster compare.** The raster counter is 64 on the first display line; the interrupt is
  raised one line before the line is composed, so the CPU has a line to change BXR, BYR
  or CR before they are latched.
- **SATB DMA.** 256 words into the internal SAT during vertical blank, through the
  renderer's VRAM port.

`tg16_vdc_tb` compares five random frames (BAT sizes, scroll, sprite sizes and flips,
priority, dot clocks, window sizes) with a reference model pixel for pixel; `+SEED=<n>`
picks the frames.

## Benches

```bash
export VERILATOR_HOME=/NAS/tools/verilator/5.052
make verilator_all                    # The 14 benches
make verilator_all TOPS=tg16_vdc      # One of them
```

| Bench | Checks |
| --- | --- |
| `tg16_vdc` | Registers, VRAM ports, status and IRQ, DMA, raster compare, five random frames against a model (34 checks) |
| `tg16_vce` | Palette ports, dot clock select, RGB and blanking (10) |
| `tg16_controller_port` | Every button combination with SEL and CLR (1,024) |
| `tg16_fpga_top` | The whole console running `sw/tg16_test_card.hex`: VGA timing, the card's picture, the pad (17) |
| `tg16_system`, `tg16_cart`, `tg16_clocking`, `tg16_bus_control`, `tg16_wram_mirror`, `tg16_video_bus`, `tg16_psg` | CPU integration, ROM and RAM decode, CPU speed modes, RDY/NMI, PSG |
| `tg16_hucard_compat`, `tg16_external_cart`, `tg16_trace_parity` | HuCard bank decode, the external cartridge bus, a frozen 512-fetch trace |

`sw/tg16_test_card.py` builds `sw/tg16_test_card.hex`, an 8 KB HuCard: stripes in a red
border, their color following the direction buttons. It is the default ROM of the board
builds.

### Running a HuCard

`hvl/tg16_rom_tb.sv` runs a ROM image on the whole console and saves frames as PPM files.
It is not in `TOPS`, because no commercial ROM is kept here. Convert the image with
`sw/tg16_tools/tg16_rom_to_hex.py` (or the ZedBoard build's `sw/tg16_rom_image.py`), then
build with Verilator, giving the ROM size:

```bash
verilator --binary -j 0 -Wno-fatal --top-module tg16_rom_tb -GCART_BYTES=393216 \
    <the HDL files of inc/tg16_filelist.mk> hvl/tg16_rom_tb.sv -o rom_tb
obj_dir/rom_tb +ROM=game.hex +FRAMES=900 +FRAME_OUT=f +FRAME_AT=300,600,900 +PAD=400:80,410:00
```

`+WAV=<file>` records the PSG as a 16-bit stereo WAV file, each sample the mean of 512
clocks (41.95 kHz), as the ZedBoard's codec receives it. `+PAD=f:v,...` sets the pad from vertical blank f on (pressed = 1: Run, Select, II, I, Left,
Down, Right, Up, so `80` is Run); `+TRACE_VDC`, `+TRACE_CPU`, `+TRACE_AT` and `+DEBUG` print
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
- [Cmod A7-35T](../../../../iadtm_fpga/xilinx/cmod_a7_xc7a35t/tg16/README.md): the test card,
  2 bits a color on a Pmod; never built.

## Open items

- Loading HuCards at run time, for example from a PmodSD as the ZedBoard SNES does (`FEAT-041`).
- Sprite 0 collision, HSR/VPR/VCR, and wider game compatibility.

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
