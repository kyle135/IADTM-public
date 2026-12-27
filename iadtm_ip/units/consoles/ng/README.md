# Neo Geo

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

Neo Geo AES core, top module `ng`, on one 24.167829 MHz master clock:
[`mot_68000`](../../cpu/mot_68000/README.md) at 12 MHz,
[`zil_z80`](../../cpu/zil_z80/README.md) at 4 MHz, the LSPC video (fix layer and 381
sprites), and the YM2610 (FM, SSG, ADPCM-A, ADPCM-B). Each of the cartridge's five ROMs is a
request and acknowledge port, so a board can serve them from SDRAM.

**How it works:** [doc/NG_HARDWARE.md](doc/NG_HARDWARE.md) describes the RTL block by block.
**Gates:** [doc/NG_GATES.md](doc/NG_GATES.md) defines each gate in full.

## Status

| | |
| --- | --- |
| **Maturity** | Hardware Verified (2026-12-16): `Samurai Shodown IV` on the ZedBoard from the SD card, with the AES system ROM, and since 2026-12-23 `Garou`, `Metal Slug X` and `Metal Slug 3`; Simulation Verified through Gate 8 |
| **Works** | ngdevkit's open BIOS boots ngdevkit examples, which display correctly; every sound source matches its reference sample for sample; all 18 ngdevkit examples match MAME frame for frame and in sound; `Samurai Shodown IV`, `The King of Fighters '98`, `The Last Blade 2`, `Garou`, `Metal Slug X` and `Metal Slug 3` run in simulation, the first five compared with MAME (see [Gate 9](doc/NG_GATES.md#commercial-games)) |
| **Missing** | Other cartridges with special hardware are not supported (see [Limitations](doc/NG_HARDWARE.md)) |
| **Boards** | ZedBoard (sign-off): [`iadtm_fpga/xilinx/zedboard_xc7z020/ng`](../../../../iadtm_fpga/xilinx/zedboard_xc7z020/ng/README.md), Hardware Verified |
| **Open issues** | None of its own (`FEAT-092` and `FEAT-097` closed 2026-12-23); `BUG-101`, the shared SD card loader, has a board run left on the Neo Geo |

## Quick Start

Needs Verilator 5.052 or Questa 2021.1, vasm (68000) and SDCC (Z80). From this directory:

```bash
make questa_all                             # the 24 benches in Questa
make verilator_all                          # the same in Verilator
make fm_ref_check YMFM=<ymfm>               # ng_fm against ymfm, three seeds
make bios_boot_check NGDEVKIT=<ngdevkit>    # nullbios boots a test cartridge
make examples_check NGDEVKIT=<ngdevkit> NGEX=<ngdevkit-examples>
make mame_check NGDEVKIT=<ngdevkit> CART=<rom prefix> MAME=<mame>
make game_check GAME=<image files> FRAMES=2100 MAME_GAME=<set> MAME_ROMS=<path> MAME=<mame>
```

`game_check` runs a commercial game from the user's own ROMs, as the ZedBoard's
`ng_cart_image.py` lays them out, with a fixed button script, and compares a picture a second
with MAME's. It takes one to two seconds a frame.

The last four run on `NG_SIM`: Questa when `QUESTA_HOME` holds it, otherwise Verilator
(each bench built alone into `obj_dir_<bench>_ext/`). `NG_SIM=verilator` forces Verilator.

The outside tools and images (ngdevkit and its m68k toolchain, ngdevkit-examples, ymfm,
MAME) are built outside the repository and never committed; [doc/NG_SETUP.md](doc/NG_SETUP.md)
says how.

## Layout

| Path | Contents |
| --- | --- |
| `hdl/` | RTL (see Modules); `ng_fm_tables.svh` is generated from formulas |
| `hvl/` | A bench per block and per gate; `ng_rom_model.sv`; reference decoders `ng_map_ref.svh`, `ng_spr_ref.svh`; `ng_boot_tb`, `ng_cart_tb` for outside images; `ng_snd_replay_tb` plays MAME's YM2610 writes; `ng_game_tb` runs a commercial game |
| `sw/ng_gate*.s`, `sw/ng_gate3_z80.s` | Self-written 68000 system ROMs and Z80 programs |
| `sw/ng_*_gen.py` | Generators of stimuli and expected results, each with its own model |
| `sw/ng_fm_ref.cpp` | `fm_ref_check`'s harness around ymfm |
| `sw/ng_mame_cmp.py`, `sw/ng_ym_cmp.py`, `sw/ng_snd_cmp.py` | Frame, YM2610 write and sound comparison with MAME |
| `sw/ng_mame_game.lua`, `sw/ng_game_cmp.py`, `sw/ng_game_input.txt` | `game_check`: MAME's side, the comparison, the button script |
| `sw/ng_mame_roms.lua` | Has MAME write an encrypted cartridge's ROMs decrypted |
| `doc/` | Hardware description and gates |

## Modules

| Module | Role |
| --- | --- |
| `ng` | System board: clock enables, CPUs, work RAM, ROM ports, video and sound outputs |
| `ng_clkgen` | YM (/3), pixel (/4) and Z80 (/6) enables |
| `ng_cpu_map` | 68000 decode, mirrors, wait states, `/DTACK`, vector latch |
| `ng_io`, `ng_irq`, `ng_watchdog` | Joypads, status, system latch; interrupt levels 1-3; watchdog |
| `ng_cart` | P ROM port and bank register: the standard latch, `Metal Slug 3`'s and `Garou`'s SMA chips, `Metal Slug X`'s question chip |
| `ng_zmc` | Z80 decode, four bank windows, command and reply latches, NMI gate, M ROM port |
| `ng_lspc` | LSPC registers, 64 KiB + 4 KiB VRAM, raster, timer, auto-animation |
| `ng_fix` | Fix layer; S ROM port |
| `ng_fix_bank` | The S ROM bank of each map row, for a cartridge with a 512 KB S ROM |
| `ng_sprite` | Sprite lists, shrink, chaining, line buffers; C ROM port |
| `ng_palette`, `ng_vout` | Two palette banks; composition to RGB, shadow, syncs |
| `ng_ym2610` | YM2610 registers and timers, containing `ng_ssg`, `ng_adpcma`, `ng_adpcmb`, `ng_fm` |
| `ng_snd_mix` | Stereo mix at 55.5 kHz |

## Memory Map and Clocking

| 68000 address | Device |
| --- | --- |
| `$000000-$0FFFFF` | P ROM, first MiB (BIOS vectors at reset) |
| `$100000-$1FFFFF` | 64 KiB work RAM, mirrored |
| `$200000-$2FFFFF` | P ROM bank window |
| `$300000-$39FFFF` | Joypads, sound latch, status, outputs |
| `$3A0000-$3A001F` | System latch |
| `$3C0000-$3C000F` | LSPC |
| `$400000-$7FFFFF` | Palette RAM |
| `$C00000-$CFFFFF` | System ROM |

Everything runs on the master clock with enables: the 68000 at 12 MHz, the YM2610 at 8 MHz,
pixels at 6 MHz, the Z80 at 4 MHz. Video is 384 x 264 total, 320 x 224 visible, 59.60 Hz
(15.6 kHz lines).

## Verification

| Bench | Gate | Checks |
| --- | --- | --- |
| `ng_clkgen_tb`, `ng_cpu_map_tb`, `ng_tb` | 1 | Enables; bus cycles over 16 MiB; a ROM on the whole board |
| `ng_io_tb`, `ng_irq_tb`, `ng_watchdog_tb`, `ng_gate2_tb` | 2 | Registers, interrupts, watchdog, against models every clock |
| `ng_zmc_tb`, `ng_ym2610_tb`, `ng_gate3_tb` | 3 | Z80 decode and banks, YM2610 registers and timers, round trips |
| `ng_lspc_tb`, `ng_palette_tb`, `ng_gate4_tb` | 4 | Raster in both modes, VRAM, timer, palette |
| `ng_gate5_tb` | 5 | Text screens pixel for pixel |
| `ng_sprite_tb`, `ng_gate6_tb` | 6 | Sprites against a MAME-derived reference, every pixel |
| `ng_gate7_tb` | 7 | The P ROM port and bank latch |
| `ng_sma_tb`, `ng_fix_bank_tb` | 7 | The SMA chips' P ROM banks (every word), `Garou`'s random numbers, `Metal Slug X`'s answers, and the S ROM banks, against MAME's rules |
| `ng_ssg_tb`, `ng_adpcma_tb`, `ng_adpcmb_tb`, `ng_fm_tb`, `ng_snd_mix_tb` | 8 | Every sample against each generator's model |

## Board Builds

| Board | Directory | State |
| --- | --- | --- |
| ZedBoard (sign-off) | `iadtm_fpga/xilinx/zedboard_xc7z020/ng` (Gate 10) | Hardware Verified 2026-12-16: `Samurai Shodown IV` from the SD card. Rebuilt 2026-12-21 (`mot_68000` rev 1.42, ymfm's ADPCM level and alignment, the cartridge hardware of `Metal Slug 3`, `Garou` and `Metal Slug X`), setup slack 1.332 ns, run on the board 2026-12-23. Rebuilt 2026-12-24 (`mot_68000` rev 1.46), setup slack 0.641 ns: `Metal Slug 3`, loaded over JTAG, runs with picture, music and a USB controller |
| QMTECH EP4CGX150 | `iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/ng` | Not required (the ZedBoard is the sign-off board) |

## Gates

Full definitions and checks: [doc/NG_GATES.md](doc/NG_GATES.md).

| Gate | Scope | Status |
| --- | --- | --- |
| 0 | CPU fixes, Z80 clock enable, toolchain | Done |
| 1 | Skeleton, clocks, memory map | Done |
| 2 | I/O, interrupts, watchdog | Done |
| 3 | Z80 sound subsystem without sound | Done |
| 4 | LSPC registers, VRAM, raster, palette | Done |
| 5 | Fix layer | Done |
| 6 | Sprites | Done |
| 7 | Cartridge ports and BIOS boot | Done |
| 8 | YM2610 sound | Done |
| 9 | Compatibility against MAME | Done (2026-12-21) |
| 10 | Board | Done (ZedBoard, 2026-12-16) |

## References

- [`doc/NG_HARDWARE.md`](doc/NG_HARDWARE.md): how the RTL works
- [`doc/NG_GATES.md`](doc/NG_GATES.md): gate definitions
- [`doc/NG_SETUP.md`](doc/NG_SETUP.md): building the outside tools and images
- [NeoGeo Development Wiki](https://wiki.neogeodev.org/): registers and timings
- MAME (`neogeo_spr.cpp` for sprites, the `aes` driver for Gate 9), [ymfm](https://github.com/aaronsgiles/ymfm), [ngdevkit](https://github.com/dciabrin/ngdevkit): references, used from outside the repository
- [Console status](../CATEGORY.md#console-status)
