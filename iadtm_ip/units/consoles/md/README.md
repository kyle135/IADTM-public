# Sega Mega Drive / Genesis

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

Mega Drive / Genesis core, top module `md`, NTSC, on one 53.693175 MHz master clock:
[`mot_68000`](../../cpu/mot_68000/README.md) at MCLK/7,
[`zil_z80`](../../cpu/zil_z80/README.md) at MCLK/15, the VDP (315-5313), and the YM2612
built on the Neo Geo's FM engine. No BIOS or TMSS: the 68000 boots the cartridge, as on an
early model 1.

**How it works:** [doc/MD_HARDWARE.md](doc/MD_HARDWARE.md) describes the RTL block by
block. **Gates:** [doc/MD_GATES.md](doc/MD_GATES.md) defines each gate in full.

## Status

| | |
| --- | --- |
| **Maturity** | Simulation Verified through Gate 7 |
| **Works** | Self-written cartridges boot; 3- and 6-button pads; the Z80 with its RAM, bank window and BUSREQ/RESET; YM2612 timers; the VDP's ports, FIFO, memories, H32/H40 timing, interrupts, planes, window, scrolling, sprites, shadow/highlight and DMA (68000 bus, fill, copy), matching a reference pixel for pixel |
| **Missing** | Sound (Gate 8, next), cartridge SRAM and compatibility (Gate 9), the ZedBoard image (Gate 10) |
| **Boards** | ZedBoard planned (Gate 10) |
| **Open issues** | `FEAT-047` |

## Quick Start

Needs Verilator 5.052 and vasm (68000). From this directory:

```bash
make verilator_all                    # the fourteen benches
make verilator_all TOPS=md_gate5      # one of them
```

## Layout

| Path | Contents |
| --- | --- |
| `hdl/` | RTL (see Modules) |
| `hvl/` | A bench per block, a system bench per gate, `md_rom_model.sv`, `md_map_ref.svh` (reference decoder) |
| `sw/md_gate*.s` | 68000 test cartridges, one per gate |
| `sw/md_gate*_z80.asm`, `sw/z80asm.py` | Z80 test programs and a small Z80 assembler |
| `sw/md_gate5_gen.py`, `sw/md_gate6_gen.py` | Test-screen generators with their own reference renderers |
| `doc/` | Hardware description and gates |

## Modules

| Module | Role |
| --- | --- |
| `md` | System board: enables, CPUs, work RAM, the device ports, the three-master 68000 bus |
| `md_clkgen` | Clock enables: 68000 (two per 7 clocks), Z80 and PSG /15, FM /7, pixel |
| `md_cpu_map` | 68000 decode, mirrors, `/DTACK`, `/VPA`, read mux |
| `md_io` | Version, controller and serial registers; 3- and 6-button pads; TH interrupt |
| `md_irq` | V, H and external interrupt flags and the `/IPL` encoder |
| `md_zbus` | Z80 decode and RAM, bank register, the window (as a 68000 bus master), BUSREQ and RESET |
| `md_ym2612` | YM2612 register port and timers |
| `md_vdp` | VDP: ports, FIFO, prefetch, VRAM, CRAM, VSRAM, raster timing, access slots, DMA, interrupts, HV counter, planes, window, sprites, RGB |

## Memory Map and Clocking

| 68000 address | Device |
| --- | --- |
| `$000000-$3FFFFF` | Cartridge |
| `$A00000-$A0FFFF` | Z80 space |
| `$A10000-$A1001F` | I/O |
| `$A11100`, `$A11200` | Z80 BUSREQ and RESET |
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
| `md_clkgen_tb`, `md_cpu_map_tb`, `md_tb` | 1 | Enables; 4,481 decoded bus cycles; a ROM on the whole board |
| `md_io_tb`, `md_irq_tb`, `md_gate2_tb` | 2 | Registers, pads, interrupts and acknowledge order |
| `md_ym2612_tb`, `md_gate3_tb` | 3 | Timers; the Z80, window, stall, BUSREQ, RESET |
| `md_vdp_tb`, `md_gate4_tb` | 4 | VDP registers, memories, FIFO, slots, raster timing, interrupts, HV counter |
| `md_gate5_tb` | 5 | Five plane screens against a reference, pixel for pixel |
| `md_gate6_tb` | 6 | Five sprite screens against a reference, pixel for pixel; sprite flags |
| `md_vdp_dma_tb`, `md_gate7_tb` | 7 | DMA transfers, fills and copies against a model; rates and end times by slot; the bus handover; Gate 6's screens uploaded by DMA |

## Board Builds

| Board | Directory | State |
| --- | --- | --- |
| ZedBoard | `iadtm_fpga/xilinx/zedboard_xc7z020/md` (Gate 10) | Not started |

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
| 8 | Sound | Next |
| 9 | Cartridge SRAM, compatibility | Not started |
| 10 | ZedBoard | Not started |

## References

- [`doc/MD_HARDWARE.md`](doc/MD_HARDWARE.md): how the RTL works
- [`doc/MD_GATES.md`](doc/MD_GATES.md): gate definitions
- [`mot_68000`](../../cpu/mot_68000/README.md), [`zil_z80`](../../cpu/zil_z80/README.md): the CPUs
- [`ng`](../ng/README.md) (`ng_fm`), [`sms`](../sms/README.md) (`sms_psg`): the reused sound blocks
- Genesis Plus GX: the reference for the VDP's command, timing and rendering model
- [Console status](../CATEGORY.md#console-status)
