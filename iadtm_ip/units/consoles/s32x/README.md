# Sega 32X

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

The Sega 32X: the [Mega Drive core](../md/README.md) with two SH-2s
([`hit_sh2`](../../cpu/hit_sh2/README.md)), a second video processor and PWM sound. It is
being built gate by gate. So far, in simulation, both SH-2s start from a cartridge, share it with
the Mega Drive, take their interrupts, get data from the 68000 through the FIFO, draw with the
32X's own video processor and play its PWM sound. Picture and sound are mixed with the Mega
Drive's. In simulation it runs our own demo, the 240p Test Suite's 32X port and three homebrew
programs. The [ZedBoard image](../../../../iadtm_fpga/xilinx/zedboard_xc7z020/s32x/README.md) runs on the
board: our demo passes its board test, and four commercial games play.

**Documents:** [doc/S32X_SCOPE.md](doc/S32X_SCOPE.md) holds what the machine contains, what is
reused, the decisions, the memory plan, the fit and the risks;
[doc/S32X_GATES.md](doc/S32X_GATES.md) the gates, what each one built and its checks.

## Status

| | |
| --- | --- |
| **Works** | In simulation: the address map the 32X gives the 68000, the Z80 and the Mega Drive VDP's DMA (Gate 1); both SH-2s, their boot ROMs, SDRAM, registers and interrupts (Gate 2); the cartridge shared by all of them, and the FIFO with the SH-2s' DMA (Gate 3); the 32X's VDP, which draws seven test screens dot for dot like a reference renderer (Gate 4); both machines' pictures mixed by priority, and the PWM with its DMA, mixed with the Mega Drive's sound (Gate 5); whole programs: our demo, the 240p Test Suite, `Anarch`, `Noudar` and `GameTap`, their pictures compared with MAME's (Gate 6) |
| **Fit** | The whole console, with the Mega Drive's board core, fits the XC7Z020 (45,274 of 53,200 LUTs, 99% of the slices, 133 of 140 block RAM tiles) and meets timing (+0.397 ns; out of context, 2026-12-19). The ZedBoard image: 47,004 LUTs, 99% of the slices, +0.003 ns (2026-12-25, with the save written back to the SD card; that build not yet on the board) |
| **Missing** | Games from the SD card (Gate 8): the four tried were loaded into the DDR over JTAG |
| **Boards** | [ZedBoard](../../../../iadtm_fpga/xilinx/zedboard_xc7z020/s32x/README.md): Hardware Verified (2026-12-20) with the demo and `After Burner Complete`; since then `Knuckles' Chaotix`, `NBA Jam Tournament Edition` and `Star Wars Arcade` play too ([Gate 8](doc/S32X_GATES.md#gate-8-commercial-games)) |
| **Open issues** | `FEAT-095` |

## Quick Start

From this directory:

```bash
make verilator_all   # the benches
make questa_all      # the same in Questa
```

To run a cartridge image on the simulated console (Verilator, about 0.5 frames a second) and
compare its pictures with MAME's:

```bash
make demo                                        # our demo: sw/out/s32x_demo.bin
make play ROM=sw/out/s32x_demo.bin FRAMES=60 PPM=20   # pictures and sound in /tmp/s32x_play/s32x_demo
make roms                                        # the test suite and homebrew, into /tmp/s32x_play/roms
make mame_check ROM=/tmp/s32x_play/roms/240p.32x FRAMES=130 PADS="119:7:DOWN"
```

`sw/s32x_play.cpp` describes the options and the files it writes.

The fit trial needs Vivado 2024.2:

```bash
make s32x_fit        # the Mega Drive's board core with the 32X in it, on the XC7Z020
make s32x_fit_md     # the same flow with md_zed_core alone, to compare
make s32x_fit_lint   # Verilator lint of the trial
```

The SH-2 programs need the `sh-elf` toolchain, which `/NAS/tools/src/sh-elf/build.sh` builds
into `/NAS/tools/sh-elf`. Check it with `make sh2_trace` in [`../ss`](../ss/README.md). The demo and the Gate 2 to 5 cartridges need it; our
boot ROMs are committed, and `make boot_rom` builds them again after a change in `sw/boot`
(`make boot_rom_check` compares).

## Boot ROMs

The 32X's three boot ROMs are Sega's, so the console has its own, written from the manual:
`sw/boot` for the two SH-2s, and the 68000's vector ROM in `s32x_md_map`. Dumps of the
originals can be loaded over them through `s32x`'s `i_rom_wr` port; none are in the repository.

## Layout

| Path | Contents |
| --- | --- |
| `hdl/s32x.sv` | The console: the Mega Drive, the SH-2s and the modules below |
| `hdl/s32x_md_map.sv` | The 68000-side map, vector ROM and cartridge windows |
| `hdl/s32x_sys.sv`, `s32x_dreq.sv`, `s32x_pwm.sv`, `s32x_raster.sv` | Registers and interrupts; the FIFO; the PWM; H and V blank |
| `hdl/s32x_sh2.sv`, `s32x_bus.sv` | The SH-2s with their clock enable, address map and boot ROMs; their bus |
| `hdl/s32x_sdram.sv`, `s32x_cart.sv` | The SDRAM in the DDR; the cartridge for both sides |
| `hdl/s32x_vdp.sv`, `s32x_line.sv`, `s32x_fb.sv` | The 32X's VDP: registers, palette, fill and swap; the picture; a frame buffer |
| `hdl/s32x_mix.sv`, `s32x_snd.sv` | One picture and one sound from both machines |
| `hdl/s32x_boot_rom.svh` | Our SH-2 boot ROMs, built from `sw/boot` |
| `hvl/` | The benches ([what each checks](doc/S32X_GATES.md)), `s32x_map_ref.svh`, the reference map, and `s32x_play_top.sv`, the player's console |
| `sw/` | The test cartridges, the demo (`s32x_demo*`), the player and its MAME comparison (`s32x_play.cpp`, `s32x_mame_*`), and the boot ROMs in `boot/` |
| `doc/` | The scope and the gates |
| `inc/` | File lists |
| `syn/` | The fit trial: `s32x_fit.sv` and its constraints. Not part of the console |
