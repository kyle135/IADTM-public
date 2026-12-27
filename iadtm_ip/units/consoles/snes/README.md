# Super Nintendo Entertainment System

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

The SNES around the [`ricoh_5a22`](../../cpu/ricoh_5a22/README.md) CPU core: the 5A22's
on-chip I/O, DMA and HDMA, work RAM, the PPU, and the APU (the
[`sony_spc700`](../../cpu/sony_spc700/README.md) with the S-DSP).

**How it works:** [doc/SNES_HARDWARE.md](doc/SNES_HARDWARE.md) describes the RTL block by
block. **Gates:** [doc/SNES_GATES.md](doc/SNES_GATES.md) defines each gate in full.

## Status

| | |
| --- | --- |
| **Maturity** | Hardware Verified on the ZedBoard |
| **Works** | Gates 10-14: clocking, math, timers, joypad auto-read, DMA and HDMA, the memory map, PPU modes 0-7 with sprites, windows and colour math, the APU and S-DSP; third-party CPU and SPC700 test ROMs pass; 21 PPU test ROMs match their reference images exactly |
| **Boards** | ZedBoard (runs, with sound, cartridges from an SD card); QMTECH EP4CGX150 (builds, not yet loaded) |
| **Open issues** | `FEAT-096` (cartridges with a DSP-1, such as `Super Mario Kart`) |

## Quick Start

Needs Verilator 5.052. Everything runs from this directory:

```bash
make check                          # lint and every bench
make snes_check                     # the system smoke ROM
make rom_check SNES_ROM=<rom.sfc>   # a third-party ROM on the whole console
make ppu_render_check               # every dot against the Python model
```

## Layout

| Path | Contents |
| --- | --- |
| `hdl/` | RTL (see Modules) |
| `hvl/` | A bench per block, plus `snes_rom_tb` (whole console, frame dumps) |
| `sw/ppu_model.py` | Python PPU model for `ppu_render_check` |
| `sw/ppu_frame.py` | Frame dump to PNG, and comparison with a reference image |
| `sw/dsp_ref.cpp`, `sw/dsp_stim_gen.py` | DSP comparison against snes_spc |
| `doc/` | Hardware description and gates |

## Modules

| Module | Role |
| --- | --- |
| `snes` | CPU side: the 5A22 core, on-chip I/O, DMA, 128 KB WRAM, cartridge and B-bus ports |
| `snes_cpu_io` | Decodes `$4016/$4017` and `$4200-$421F`; holds the four blocks below |
| `snes_clkdiv` | 6/8/12-clock bus cycles, the PPU dot tick, the CPU's RDY |
| `snes_muldiv` | Multiply and divide |
| `snes_timing` | H/V counters, NMI, IRQ timer |
| `snes_joypad` | Joypad ports and auto-read |
| `snes_dma` | Eight DMA / HDMA channels |
| `snes_bbus` | APU ports, H/V counter latch, `$213F` |
| `snes_ppu`, `snes_ppu_render`, `snes_ppu_linebuf` | PPU registers and memories; the line renderer |
| `snes_apu`, `snes_dsp`, `snes_dsp_rate` | SPC700 system: RAM, boot ROM, timers; the S-DSP |
| `snes_cart_map` | LoROM and HiROM decode |
| `snes_joy_pins` | Controller connector |
| `snes_vga_out`, `snes_audio_sdm` | Line doubler to VGA; 1-bit audio |

The board wrapper `snes_board`, which puts these together, is in
`iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/snes`.

## Memory Map and Clocking

| CPU banks | Offset | Contents |
| --- | --- | --- |
| `$00-$3F`, `$80-$BF` | `$0000-$1FFF` | Work RAM (first 8 KB) |
| | `$2100-$21FF` | B-bus: PPU, APU ports, WRAM port |
| | `$4016-$4017`, `$4200-$421F` | On-chip I/O |
| | `$420B-$420C`, `$4300-$437F` | DMA |
| | `$6000-$FFFF` | Cartridge |
| `$7E-$7F` | all | Work RAM, 128 KB |
| `$40-$7D`, `$C0-$FF` | all | Cartridge |

Everything runs on the 21.477 MHz master clock with clock enables: CPU cycles of 6, 8 or
12 clocks, PPU dots of 4, the SPC700 at 1.024 MHz, and VGA at 31.49 kHz by showing each
SNES line twice.

## Verification

| Command | What it checks |
| --- | --- |
| `make check` | Lint and every bench below |
| `make muldiv_check`, `timing_check`, `joypad_check`, `clkdiv_check`, `cpu_io_check` | Gate 10 blocks |
| `make dma_check`, `hdma_check` | Gate 11 |
| `make snes_check`, `bbus_check`, `cart_map_check` | Gate 12 |
| `make dsp_check`, `apu_check`, `dsp_ref_check SNES_SPC=<dir>` | Gate 13 |
| `make ppu_check`, `ppu_sys_check`, `ppu_render_check`, `output_check` | Gate 14 |
| `make rom_check SNES_ROM=<rom>` | A third-party ROM on the whole console |
| `make quartus_check` | Each block mapped, fitted and timed alone |

## Board Builds

| Board | Directory | State |
| --- | --- | --- |
| ZedBoard | [`iadtm_fpga/xilinx/zedboard_xc7z020/snes`](../../../../iadtm_fpga/xilinx/zedboard_xc7z020/snes/README.md) | Hardware Verified: ROMs up to 4 MB from an SD card through the PS DDR, sound through the ADAU1761 |
| QMTECH EP4CGX150 | [`iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/snes`](../../../../iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/snes/README.md) | Builds and meets timing; not yet loaded |

## Gates

Full definitions and checks: [doc/SNES_GATES.md](doc/SNES_GATES.md). Gates 0-9 belong
to the [`ricoh_5a22`](../../cpu/ricoh_5a22/README.md) core.

| Gate | Scope | Status |
| --- | --- | --- |
| 10 | 5A22 integration | Done |
| 11 | DMA and HDMA | Done |
| 12 | System bring-up | Done |
| 13 | S-DSP | Done |
| 14 | PPU renderer | Done |
| Board | Hardware | ZedBoard verified; QMTECH not yet loaded |

## References

- [`doc/SNES_HARDWARE.md`](doc/SNES_HARDWARE.md): how the RTL works
- [`doc/SNES_GATES.md`](doc/SNES_GATES.md): gate definitions
- [`ricoh_5a22`](../../cpu/ricoh_5a22/README.md), [`sony_spc700`](../../cpu/sony_spc700/README.md): the CPUs
- [gilyon/snes-tests](https://github.com/gilyon/snes-tests), [PeterLemon/SNES](https://github.com/PeterLemon/SNES): third-party test ROMs (not stored here)
- [Console status](../CATEGORY.md#console-status)
