# TurboGrafx-16 / PC Engine

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

The TurboGrafx-16 (PC Engine) on one 21.477 MHz master clock: the HuC6280 CPU and PSG
([`huc_6280`](../../cpu/huc_6280/README.md)), 8 KB of work RAM, the HuCard ROM, the HuC6270
VDC with 64 KB of VRAM, the HuC6260 VCE and a two- or six-button pad. With `CD_ENA` it is a
TurboDuo: the Super System Card, the CD-ROM drive, ADPCM and CD audio; with `AC_ENA` too,
the Arcade Card. With `SGX_ENA` it is a SuperGrafx: a second VDC, the HuC6202 and 32 KB
of work RAM.

**How it works:** [doc/TG16_HARDWARE.md](doc/TG16_HARDWARE.md) describes the RTL block by
block. **Gates:** [doc/TG16_GATES.md](doc/TG16_GATES.md) defines each gate in full.

## Status

| | |
| --- | --- |
| **Maturity** | Hardware Verified on the ZedBoard (HuCard, TurboDuo and SuperGrafx; the Arcade Card in simulation only) |
| **Works** | Gates A-P: every bench passes; `Bonk's Adventure` plays on the board with sound. TurboDuo phases 0-6: `Exile` boots from an SD card on the ZedBoard with its pictures and CD music, and `Rondo of Blood` plays into its first stage. Arcade Card phases 0-1 in simulation. SuperGrafx phases 0-2 in simulation, and `1941` and `Daimakaimura` on the board, loaded over JTAG |
| **Boards** | ZedBoard: the HuCard build runs. QMTECH XC7K325T: TurboDuo and SuperGrafx since 2026-12-27, simulated so far; both ran on the ZedBoard before |
| **Open issues** | `FEAT-049` (TurboDuo compatibility, phase 7), `FEAT-050` (the Arcade Card on the board; choices to settle with the user's Arcade Card and SuperGrafx games), `FEAT-093` (large HuCards from the SD card: board runs left) |

## Quick Start

Needs Verilator 5.052. From this directory:

```bash
make verilator_all                    # the 20 benches
make verilator_all TOPS=tg16_vdc      # one of them
```

To run a HuCard image on the whole console (not in `verilator_all`; no commercial ROM is
stored here), convert it with the ZedBoard build's `sw/tg16_rom_image.py`, then:

```bash
verilator --binary -j 0 -Wno-fatal --top-module tg16_rom_tb -GCART_BYTES=393216 \
    <the HDL files of inc/tg16_filelist.mk> hvl/tg16_rom_tb.sv -o rom_tb
obj_dir/rom_tb +ROM=game.hex +FRAMES=900 +FRAME_OUT=f +FRAME_AT=300,600,900 +PAD=400:80
```

| Plusarg | Effect |
| --- | --- |
| `+FRAMES`, `+FRAME_OUT`, `+FRAME_AT` | Run length and PPM frame dumps |
| `+PAD=f:v,...` | Pad from frame f: bits Run, Select, II, I, Left, Down, Right, Up (`80` = Run); bits 11-8 VI-III with `+PAD6` |
| `+WAV=<file>` | Record the audio as a 16-bit stereo WAV |
| `+CD_IMAGE=<img>` | Disc image (with `-GCD_ENA=1 -GCART_BYTES=262144` and the System Card as the ROM) |
| `+TRACE_VDC`, `+TRACE_CPU`, `+TRACE_CD`, `+TRACE_CDREG`, `+DEBUG` | Traces |

## Layout

| Path | Contents |
| --- | --- |
| `hdl/` | RTL (see Modules) |
| `hvl/` | Benches, `tg16_rom_tb.sv` (whole console), `tg16_cd_disc_model.sv`, `reference/` traces |
| `sw/tg16_test_card.py` | Builds the 8 KB test HuCard the benches and board builds use |
| `sw/tg16_cd_image.py` | CUE/BIN to the drive's disc image format |
| `sw/tg16_syscard_test.py` | Builds the TurboDuo memory-map test |
| `sw/tg16_arcade_test.py` | Builds the Arcade Card test |
| `sw/tg16_sgx_test.py` | Builds the SuperGrafx test |
| `sw/tg16_tools/` | ROM conversion |
| `doc/` | Hardware description, gates, block diagram (the diagram predates the 2026-12-04 rewrite) |

## Modules

| Module | Role |
| --- | --- |
| `tg16` | The console: system, VDC, VCE, pad, CD unit; sync alignment; audio mix |
| `tg16_system` | HuC6280 integration: physical decode, ROM, work RAM, video bus, external cartridge bus, TurboDuo RAMs |
| `tg16_vdc` | HuC6270: registers, status, 64 KB VRAM, raster counter, DMA, display window |
| `tg16_vdc_render` | The picture, a line at a time: sprite evaluation, background, sprite cells, collision, line buffers |
| `tg16_vce` | HuC6260: 512-colour palette, dot clock, RGB |
| `tg16_controller_port` | Pad multiplexer, two- or six-button |
| `tg16_cd` | CD interface registers, IRQ2, System Card signature (`CD_ENA`) |
| `tg16_cd_drive` | The CD-ROM drive as a SCSI target, CD audio |
| `tg16_cd_adpcm` | ADPCM RAM, ports, DMA and MSM5205 decoder |
| `tg16_arcade` | Arcade Card: four ports into 2 MB, the shift/rotate register, the ID (`AC_ENA`) |
| `tg16_vpc` | HuC6202 (SuperGrafx): the two VDCs' mixing in four window regions, the ST redirect (`SGX_ENA`) |

## Memory Map and Clocking

| Physical banks | Contents |
| --- | --- |
| `$00-$7F` | HuCard ROM (384 KB mapped as the real 3 Mbit card) |
| `$68-$7F`, `$80-$87`, `$F7` | Super RAM, CD RAM, backup RAM (`CD_ENA`) |
| `$40-$43`, `$FF:$1A00-$1AFF` | Arcade Card ports and registers (`AC_ENA`); with `i_hucard` high (a plain HuCard, not the System Card, in the slot) these and Super RAM are off, and the banks are the HuCard's |
| `$F8-$FB` | 8 KB work RAM, mirrored (`SGX_ENA`: 32 KB) |
| `$FF` | I/O: VDC, VCE, PSG, timer, pad port, CD interface |

Everything runs on the 21.477 MHz master clock; the CPU is enabled every 3 clocks (high
speed) or 12 (low speed), and memories read on the falling edge. Each 1,364-clock TG16
line is shown as two 682-clock VGA lines (31.5 kHz, 59.9 Hz).

## Verification

| Bench | Checks |
| --- | --- |
| `tg16_vdc` | Registers, VRAM, status, DMA, raster compare, five random frames against a model, sprite 0 collision (43) |
| `tg16_vce` | Palette ports, dot clocks, RGB (10) |
| `tg16_controller_port` | Every button combination, two- and six-button (1,767) |
| `tg16_fpga_top` | The whole console running the test card (17) |
| `tg16_system`, `tg16_cart`, `tg16_clocking`, `tg16_bus_control`, `tg16_wram_mirror`, `tg16_video_bus`, `tg16_psg` | CPU integration, ROM and RAM decode, speed modes, RDY/NMI, PSG |
| `tg16_hucard_compat`, `tg16_external_cart`, `tg16_trace_parity` | HuCard bank decode, external cartridge bus, frozen 512-fetch trace |
| `tg16_cd` | The CD interface, drive, ADPCM and CD audio against a synthetic disc (258) |
| `tg16_syscard` | The TurboDuo memory map (33) |
| `tg16_arcade` | The Arcade Card's registers against a model in the bench (81 directed checks, 40,000 random cycles) |
| `tg16_arcade_sys` | The Arcade Card from the CPU on the whole console (23) |
| `tg16_vpc` | The HuC6202 against a model in the bench (545,617 checks) |
| `tg16_sgx_sys` | The SuperGrafx from the CPU in both modes, and a picture through both VDCs (33) |

## Board Builds

| Board | Directory | State |
| --- | --- | --- |
| ZedBoard | [`iadtm_fpga/xilinx/zedboard_xc7z020/tg16`](../../../../iadtm_fpga/xilinx/zedboard_xc7z020/tg16/README.md) | HuCard build Hardware Verified (`Bonk's Adventure`, sound) |
| QMTECH XC7K325T | [`iadtm_fpga/xilinx/qmtech_xc7k325t/tg16`](../../../../iadtm_fpga/xilinx/qmtech_xc7k325t/tg16/README.md) | TurboDuo (`IMAGE=tg16`) and SuperGrafx (`IMAGE=sgx`): Simulation Verified (moved here 2026-12-27); not run on the board yet |
| ZedBoard, until 2026-12-27 | [its record](../../../../iadtm_fpga/xilinx/qmtech_xc7k325t/tg16/doc/TG16_DUO_ZEDBOARD.md) | TurboDuo build Hardware Verified (`Exile`, 2026-12-07; `Rondo of Blood`, 2026-12-09; `Bonk 3`, a 1 MB HuCard from the SD card, 2026-12-19); SuperGrafx build (`SGX=1`) Hardware Verified over JTAG (`1941`, `Daimakaimura`, 2026-12-19) |

## Gates

Full definitions and checks: [doc/TG16_GATES.md](doc/TG16_GATES.md).

| Gate | Scope | Status |
| --- | --- | --- |
| A-O | System, clocking, pad, VDC, VCE, PSG, bus, whole console, compatibility, trace parity | Done |
| P | Board | ZedBoard: Hardware Verified |
| TurboDuo 0-6 | CD-ROM² unit and System Card | Done; phase 6 Hardware Verified on the ZedBoard |
| TurboDuo 7 | Compatibility | Open: `Exile` and `Rondo of Blood` tried |
| Arcade Card 0-1 | Registers, ports, console decode | Done in simulation |
| Arcade Card 2-3 | Board, games | Open |
| SuperGrafx 0-2 | HuC6202, console, picture | Done in simulation |
| SuperGrafx 3-4 | Board, games | Open: `1941` and `Daimakaimura` run on the ZedBoard over JTAG; not yet from the SD card |

## References

- [`doc/TG16_HARDWARE.md`](doc/TG16_HARDWARE.md): how the RTL works
- [`doc/TG16_GATES.md`](doc/TG16_GATES.md): gate definitions
- [`huc_6280`](../../cpu/huc_6280/README.md): the CPU and PSG
- Mednafen's `pcecd.cpp` and `scsicd.cpp`: the reference for the CD unit
- The Arcade Card's register table: the "Otaku no PCE" crib sheet (as given on
  ChibiAkumas' HuC6280 page) and Bonknuts' description of the card; no code
- The SuperGrafx: Charles MacDonald's "NEC SuperGrafx hardware notes"; no code
- [Console status](../CATEGORY.md#console-status)
