# Nintendo Entertainment System

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

Board-independent NES core: the `mos_6502` CPU as a 2A03, the 2C02 PPU, the APU,
OAM and DMC DMA, and mapper-aware cartridges.

![NES on FPGA — Top-Level Block Diagram](doc/nes_fpga_top.png)

*The `nes` hierarchy. Source: [`doc/nes_fpga_top.svg`](doc/nes_fpga_top.svg).*

**How it works:** [doc/NES_HARDWARE.md](doc/NES_HARDWARE.md) describes the RTL block by
block. **Gates:** [doc/NES_GATES.md](doc/NES_GATES.md) defines each gate in full.

## Status

| | |
| --- | --- |
| **Maturity** | Hardware Verified on the ZedBoard: Gate Z closed 2026-12-20, `Punch-Out!!` (MMC2), `Mega Man 2`, `Metroid` and `The Legend of Zelda` (MMC1), `Contra` (UxROM) and `Super Mario Bros. 3` (MMC3) working as reported by the user (2026-12-09: `Castlevania III`) |
| **Works** | Whole-system golden parity (Gate W); all 91 public test ROMs pass (Gate X, the ZedBoard's configuration; locally and in CI, 2026-12-19); mappers 0, 1, 2, 3, 4 (MMC3 revisions A and B), 5 (MMC5), 7 and 9 (MMC2) |
| **Run-time cartridges** | With `NES_RUNTIME_CART` ([`hdl/nes_runtime_cart.svh`](hdl/nes_runtime_cart.svh), and `NES_EXTERNAL_PRG`) every mapper is built and the board picks one while it runs, with the PRG and CHR sizes, mirroring and CHR RAM, and writes the CHR planes itself: the ZedBoard image loads games from an SD card this way (on the board since 2026-12-16: `Super Mario Bros. 3`). Without it the build is as before |
| **Boards** | ZedBoard (runs); QMTECH EP4CGX150 with its I/O board (simulation flow only, no wrapper yet) |
| **Open issues** | None (`VER-032` and `FEAT-094` closed 2026-12-20) |

## Quick Start

Needs Verilator 5.052, cc65 and Python 3. Board-level targets run from the EP4CGX150
board directory, which pulls this unit's sources in by path (`IADTM_CONSOLE_DIR`):

```bash
cd iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/nes
make nes_hello                                   # build the hello-world ROM
make nes_sim NES_ROM=/path/to/rom.nes            # simulate a ROM
make nes_sim_video NES_ROM=/path/to/rom.nes      # simulate and capture a frame to sw/out/nes_frame.png
make nes_sim_all                                 # every board-level check, with a summary
```

Unit benches run from this directory:

```bash
make verilator_all                               # all unit benches
make nes_mapper4_check                           # MMC3 core and renderer
make nes_mapper9_check                           # MMC2, and its CHR latches in both renderer builds
```

## Layout

| Path | Contents |
| --- | --- |
| `hdl/` | RTL (see Modules) and generated cartridge headers (`nes_cart_data.svh`, `nes_prg_data.hex`, `nes_chr_rom_*.svh`) |
| `hvl/` | Unit benches and `nes_fpga_rom_tb.sv`, the whole-system ROM bench with frame capture, event trace and public-ROM checking |
| `sw/nes_tools/` | `nes_ines_to_cart.py` (iNES to cartridge headers), `run_gate_x.py` and `fetch_test_roms.py` (public test ROMs), `ppm_to_png.py`, `nes_save_ram.py`, `compare_mame_frame.py` |
| `sw/nes_examples/` | Demo and fixture ROM sources (cc65) |
| `doc/` | Block diagram, [quirk coverage matrix](doc/NES_QUIRK_COVERAGE.md), design notes |

## Modules

| Module | Role |
| --- | --- |
| `nes` | Top level: clocks, CPU, PPU, APU, DMA, cartridge |
| `nes_cpu_map` | CPU address decode |
| `nes_cpu_ram` | 2 KB work RAM |
| `nes_ppu_regs` | `$2000-$2007` register semantics, the 2C02's v and t, OAM, NMI |
| `nes_2c02_timing` | NTSC raster: 341 dots x 262 lines, odd-frame skip, vblank |
| `nes_vga_bg_test` | Hardware renderer (VGA scan) |
| `nes_2c02_background`, `nes_2c02_sprite_eval`, `nes_2c02_framebuffer`, `nes_2c02_reference` | Native 256 x 240 reference renderer (simulation) |
| `nes_apu` | Pulse, triangle, noise and DMC channels, frame counter, nonlinear mixer |
| `nes_oam_dma`, `nes_dmc_dma` | DMA engines and CPU stalls |
| `nes_joypad` | Serial controller ports |
| `nes_cart`, `nes_mapper{0,1,2,3,4,5,7,9}`, `nes_prg_banks` | Cartridge: mapper chosen at elaboration from the converted ROM's header |

## Memory Map and Clocking

| CPU address | Function |
| --- | --- |
| `$0000-$1FFF` | 2 KB work RAM, mirrored |
| `$2000-$3FFF` | PPU registers, mirrored every 8 bytes |
| `$4000-$4015`, `$4017` (write) | APU and OAM DMA |
| `$4016`, `$4017` (read) | Joypads |
| `$6000-$7FFF` | Cartridge PRG RAM |
| `$8000-$FFFF` | Cartridge PRG ROM through the mapper |

The system clock is 25 MHz. A fractional accumulator gives the PPU dot tick (about
5.37 MHz average), and the CPU clock has one rising edge per three dots (1.79 MHz),
changing on the system clock's falling edge.

## Verification

| Command | What it checks |
| --- | --- |
| `make verilator_all` (unit) | Unit benches: PPU, APU, DMA, joypad, cartridge and each mapper |
| `make nes_sim_all` (board) | The staged ladder (Levels A-Q, Gates R-W), one log per check |
| `make nes_gate_w_check` (board) | Golden traces: CPU fetches, PPU state, NMI/IRQ edges, frame CRCs, audio window. Re-record with `make nes_gate_w_record` after a reviewed change |
| `sw/nes_tools/run_gate_x.py` | Public test ROMs (blargg, `nestest` and others) against `gate_x_known_failures.tsv`; `--sim questa` runs them on Questa |

CI ([`nes_ci_gate.yml`](../../../../.github/workflows/nes_ci_gate.yml)) runs the unit
benches, `nes_sim_all` and the public ROMs from a clean checkout.

## Board Builds

| Board | Directory | State |
| --- | --- | --- |
| ZedBoard | [`iadtm_fpga/xilinx/zedboard_xc7z020/nes`](../../../../iadtm_fpga/xilinx/zedboard_xc7z020/nes/README.md) | Runs on the board (2026-12-09); since 2026-12-15 built with `NES_RUNTIME_CART` (any supported game from an SD card), on the board since 2026-12-16 (`Super Mario Bros. 3`) |
| QMTECH EP4CGX150 | [`iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/nes`](../../../../iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/nes/README.md) | Simulation flow; no board wrapper |

## Gates

Full definitions, checks and exit criteria: [doc/NES_GATES.md](doc/NES_GATES.md).

| Gate | Scope | Status |
| --- | --- | --- |
| Levels A-Q | Bring-up ladder: video, PPU registers, joypad, OAM, sprites, APU, scrolling, DMA, interrupts, mapper 0 compatibility, trace parity, cartridge | Done |
| R | Integrated MMC3 | Done |
| S | PPU hardware quirks | Done |
| T | CPU and bus timing | Done |
| U | Sample-accurate APU | Done |
| V | Cartridge and persistence | Done |
| W | System golden parity | Done |
| X | Public conformance ROMs | Done: 91 of 91, locally and in CI |
| Y | Clean-checkout CI and coverage matrix | Done |
| Z | Qualification on a board | Done (2026-12-20): seven games on the ZedBoard, by eye and ear; no recorded captures |

## References

- [`doc/NES_HARDWARE.md`](doc/NES_HARDWARE.md): how the RTL works
- [`doc/NES_GATES.md`](doc/NES_GATES.md): gate definitions
- [`doc/NES_QUIRK_COVERAGE.md`](doc/NES_QUIRK_COVERAGE.md): each hardware behaviour, its RTL owner and its evidence
- [`sw/nes_tools/README.md`](sw/nes_tools/README.md): ROM tools
- [Console status](../CATEGORY.md#console-status)
