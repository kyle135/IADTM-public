# Sega Mega Drive / Genesis

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

Mega Drive / Genesis core, top module `md`, NTSC, on one 53.693175 MHz master clock:
[`mot_68000`](../../cpu/mot_68000/README.md) at MCLK/7,
[`zil_z80`](../../cpu/zil_z80/README.md) at MCLK/15, the VDP (315-5313), and the YM2612
and PSG. No BIOS or TMSS: the 68000 boots the cartridge, as on an
early model 1.

**How it works:** [doc/MD_HARDWARE.md](doc/MD_HARDWARE.md) describes the RTL block by
block. **Gates:** [doc/MD_GATES.md](doc/MD_GATES.md) defines each gate in full.

## Status

| | |
| --- | --- |
| **Maturity** | Hardware Verified (2026-12-16): Gates 0-10 done; on the ZedBoard (the sign-off board) Streets of Rage 3 runs from the SD card with picture, YM2612 and PSG sound and a USB controller |
| **Works** | Self-written cartridges boot; 3- and 6-button pads; the Z80 with its RAM, bank window and BUSREQ/RESET; the YM2612 (FM, DAC, timers) matching ymfm sample for sample; the PSG; stereo output; the VDP's ports, FIFO, memories, H32/H40 timing, interrupts, planes, window, scrolling, sprites, shadow/highlight and DMA (68000 bus, fill, copy), matching a reference pixel for pixel; cartridges with battery RAM; commercial and homebrew titles (see [Compatibility](#compatibility)) |
| **Missing** | More commercial titles tried on the board |
| **Boards** | ZedBoard (sign-off): [`iadtm_fpga/xilinx/zedboard_xc7z020/md`](../../../../iadtm_fpga/xilinx/zedboard_xc7z020/md/README.md), Hardware Verified |
| **Open issues** | None |

## Quick Start

Needs Verilator 5.052 and vasm (68000). From this directory:

```bash
make verilator_all                    # the twenty benches
make verilator_all MD_TOPS=md_gate5   # one of them
make fm_ref_check YMFM=<ymfm dir>     # the YM2612 against ymfm (not stored here)
```

To play a cartridge image in simulation (about 2 seconds a frame), and to compare it with
MAME, which must be installed:

```bash
make play ROM=game.bin FRAMES=600 PPM=20 SAVE=game.srm PADS="300:6:START 400:60:RIGHT+A"
make mame_check ROM=game.bin FRAMES=600     # the same, then every frame and the sound
make timing_check                           # CPU and DMA throughput against MAME
```

`PADS` is a list of `frame:length:BUTTONS`. Pictures, `sound.wav` and raw frames go to
`PLAY_OUT` (default under `/tmp/md_play`). ROMs are yours to supply; none are stored here.

## Layout

| Path | Contents |
| --- | --- |
| `hdl/` | RTL (see Modules) |
| `hvl/` | A bench per block, a system bench per gate, `md_rom_model.sv`, `md_map_ref.svh` (reference decoder), `md_play_top.sv` (`md` with `md_cart`) |
| `sw/md_gate*.s` | 68000 test cartridges, one per gate |
| `sw/md_gate*_z80.asm`, `sw/z80asm.py` | Z80 test programs and a small Z80 assembler |
| `sw/md_gate5_gen.py`, `sw/md_gate6_gen.py` | Test-screen generators with their own reference renderers |
| `sw/md_fm_gen.py`, `sw/md_fm_ref.cpp` | The YM2612's test script and model, and the ymfm player it is checked against |
| `sw/md_play.cpp` | The cartridge player: ROM, pads and save in; frames and sound out |
| `sw/md_mame_dump.lua`, `sw/md_mame_cmp.py` | Record MAME's frames; compare frames and sound |
| `sw/md_timing.s`, `sw/md_timing.py` | Throughput under 14 loads, against MAME |
| `doc/` | Hardware description and gates |

## Modules

| Module | Role |
| --- | --- |
| `md` | System board: enables, CPUs, work RAM, the device ports, the three-master 68000 bus, the [expansion port](doc/MD_HARDWARE.md#the-expansion-port) for the [32X](../s32x/README.md) |
| `md_cart` | Cartridge: the ROM's header, 64 KiB battery RAM, `$A130F1`, the save port. Sits outside `md` |
| `md_clkgen` | Clock enables: 68000 (two per 7 clocks), Z80 and PSG /15, FM /7, pixel |
| `md_cpu_map` | 68000 decode, mirrors, `/DTACK`, `/VPA`, read mux |
| `md_io` | Version, controller and serial registers; 3- and 6-button pads; TH interrupt |
| `md_irq` | V, H and external interrupt flags and the `/IPL` encoder |
| `md_zbus` | Z80 decode and RAM, bank register, the window (as a 68000 bus master), BUSREQ and RESET |
| `md_ym2612` | YM2612: register port, busy bit, timers |
| `md_fm` | Its six FM channels, channel 6 DAC and output stage |
| `md_psg` | The PSG (SN76489 as Sega integrated it) |
| `md_snd_mix` | YM2612 plus PSG: one 16-bit stereo sample every 1,008 clocks |
| `md_vdp` | VDP: ports, FIFO, prefetch, VRAM, CRAM, VSRAM, raster timing, access slots, DMA, interrupts, HV counter, planes, window, sprites, RGB |

## Memory Map and Clocking

| 68000 address | Device |
| --- | --- |
| `$000000-$3FFFFF` | Cartridge: ROM, and battery RAM where its header says (often `$200001-$20FFFF`) |
| `$A00000-$A0FFFF` | Z80 space |
| `$A10000-$A1001F` | I/O |
| `$A11100`, `$A11200` | Z80 BUSREQ and RESET |
| `$A130F1` | Battery RAM enable and write protect |
| `$C00000-$C0001F` | VDP and PSG |
| `$E00000-$FFFFFF` | 64 KiB work RAM, mirrored |

| Z80 address | Device |
| --- | --- |
| `$0000-$3FFF` | 8 KiB RAM, mirrored |
| `$4000-$4003` | YM2612 |
| `$6000` | Bank register |
| `$7F00-$7F1F` | VDP |
| `$8000-$FFFF` | Window into 68000 space |

Everything runs on the 53.693175 MHz master clock with clock enables. Every line is 3,420
master clocks in both H32 and H40, every frame 262 lines.

## Verification

| Bench | Gate | Checks |
| --- | --- | --- |
| `md_clkgen_tb`, `md_cpu_map_tb`, `md_tb` | 1 | Enables; 8,921 decoded bus cycles, the expansion port's and TAS's among them; a ROM on the whole board |
| `md_io_tb`, `md_irq_tb`, `md_gate2_tb` | 2 | Registers, pads, interrupts and acknowledge order |
| `md_ym2612_tb`, `md_gate3_tb` | 3 | Timers; the Z80, window, stall, BUSREQ, RESET |
| `md_vdp_tb`, `md_gate4_tb` | 4 | VDP registers (the display bit and backdrop in mid-line too), memories, FIFO, slots, raster timing, interrupts, HV counter |
| `md_gate5_tb` | 5 | Five plane screens against a reference, pixel for pixel, and where the backdrop shows |
| `md_gate6_tb` | 6 | Five sprite screens against a reference, pixel for pixel; sprite flags |
| `md_vdp_dma_tb`, `md_gate7_tb` | 7 | DMA transfers, fills and copies against a model; rates and end times by slot; the bus handover; Gate 6's screens uploaded by DMA |
| `md_fm_tb`, `md_psg_tb`, `md_snd_mix_tb`, `md_gate8_tb` | 8 | The YM2612 against a model that equals ymfm, every sample; PSG tones, noise and volumes; the mix; a 68000 and Z80 sound program at `md`'s output |
| `md_cart_tb`, `md_gate9_tb` | 9 | 18 cartridge headers, the RAM, its register and the save port; a cartridge that saves, resets and finds its save |

## Compatibility

Run on `md` with `md_cart` in simulation and compared with MAME 0.285 at the same button
presses. "Equal" is pixel for pixel, all 224 lines. MAME charges the 68000 almost nothing for
DMA, so it runs ahead of the core (15 frames by Sonic 3's menu). A frame is therefore
matched to the same picture nearby in MAME's recording. Nothing here has run on a board or
been compared with a console.

| Title | Frames equal | Known failures, and why the rest differ |
| --- | --- | --- |
| **Sonic the Hedgehog 3** (USA), title to Angel Island Zone | 2,698 of 2,699 | None known in these 45 seconds. The other frame was caught half updated. Sound within 1.4 dB a band (median second); the 512-byte save is identical |
| **Cave Story MD** 0.8.8 (homebrew), intro and title | 489 of 898 | The intro's sparkles land elsewhere: its random numbers read the HV counter. Sound within 1.4 dB |
| SGDK: hello-world, tile-animation, h-int wobble, gentris, sound-test, tmx-map, benchmark | All | |
| SGDK: image, starfield-donut, sprite-masking, platformer | All but 1-2 | Caught half updated |
| SGDK: sprites-sharing-tiles, silhouette, linescroll | All but 1-5 | Different only while the screen is being set up |
| SGDK: cube-3D, partic | 219 and 201 of 237 | The frame-rate readout. `partic` also turns the display off during line 191, which ends there here and is drawn whole by MAME |
| SGDK: multitasking, xgm-player | 27 of 238, 132 of 418 | Their own loop counters and Z80 load meter |
| SGDK: highlight-shadow | 28 of 238 | Uploads its sprite table by DMA during the picture; the DMA takes lines here and no time in MAME |
| SGDK: h-int scaling | 32 of 238 | MAME applies a scroll written in the H-interrupt one line earlier |

For Sonic 3, MAME's presses were moved earlier by the frames it is ahead, and the second one
chosen so that Super Sonic's colour cycle is in step. The SGDK samples are commit
`d63c5bd24088bf4ef0cdb8ff371e0399ad6023fb`, 240 to 600 frames each, without input. Their
menus and music were not exercised.

## Board Builds

| Board | Directory | State |
| --- | --- | --- |
| ZedBoard (sign-off) | `iadtm_fpga/xilinx/zedboard_xc7z020/md` (Gate 10) | Hardware Verified (2026-12-16): timing met at 53.69 MHz (WNS +1.020 ns); Streets of Rage 3 from the SD card. Rebuilt 2026-12-20 (`mot_68000` rev 1.40, TAS's write to work RAM ignored), WNS +0.410 ns. Rebuilt 2026-12-24 (`mot_68000` rev 1.46), WNS +0.795 ns: Streets of Rage 3, loaded over JTAG, runs with picture, music and a USB controller |

## Gates

Full definitions and checks: [doc/MD_GATES.md](doc/MD_GATES.md).

| Gate | Scope | Status |
| --- | --- | --- |
| 0 | `mot_68000` clock enable | Done |
| 1 | Skeleton, clocks, 68000 memory map | Done |
| 2 | I/O, pads, interrupts | Done |
| 3 | Z80 subsystem | Done |
| 4 | VDP ports, memories, timing | Done |
| 5 | Planes, window, scroll | Done |
| 6 | Sprites, shadow/highlight | Done |
| 7 | DMA and access slots | Done |
| 8 | Sound | Done |
| 9 | Cartridge SRAM, compatibility | Done |
| 10 | ZedBoard | Done |

## References

- [`doc/MD_HARDWARE.md`](doc/MD_HARDWARE.md): how the RTL works
- [`doc/MD_GATES.md`](doc/MD_GATES.md): gate definitions
- [`mot_68000`](../../cpu/mot_68000/README.md), [`zil_z80`](../../cpu/zil_z80/README.md): the CPUs
- [`ng`](../ng/README.md): `ng_fm`, which `md_fm` is built from (it shares its sine and exponent tables)
- [ymfm](https://github.com/aaronsgiles/ymfm): the reference for the YM2612
- [MAME](https://www.mamedev.org/) 0.285 (GPL-2.0+): run as a separate program to compare games; none of it is built in
- [SGDK](https://github.com/Stephane-D/SGDK) (MIT): the sample ROMs in the compatibility table
- Genesis Plus GX: the reference for the VDP's command, timing and rendering model, and for the PSG
- [Console status](../CATEGORY.md#console-status)
