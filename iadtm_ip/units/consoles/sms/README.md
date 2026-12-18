# Sega Master System

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

Board-independent Master System core: the `zil_z80` CPU, the Sega mapper and work RAM,
the VDP (Mode 4 background, sprites, line interrupt) and the SN76489 PSG.

**How it works:** [doc/SMS_HARDWARE.md](doc/SMS_HARDWARE.md) describes the RTL block by
block. **Phases:** [doc/SMS_GATES.md](doc/SMS_GATES.md) defines each bring-up phase and
its checks.

## Status

| | |
| --- | --- |
| **Maturity** | Simulation Verified; the ZedBoard image (the sign-off board) is written and simulated, not yet built or run |
| **Works** | Phases P0-P4 pass in simulation: memory and I/O decode, Sega mapper (512 KB), VDP registers, background, sprites, scrolling, line and frame interrupts, PSG |
| **Missing** | Background-over-sprite priority, native VDP timing, V/H counters, cartridge RAM |
| **Boards** | ZedBoard (sign-off): [`iadtm_fpga/xilinx/zedboard_xc7z020/sms`](../../../../iadtm_fpga/xilinx/zedboard_xc7z020/sms/README.md), Hardware Verified (2026-12-16, `Alex Kidd in Miracle World`) |
| **Open issues** | None |

## Quick Start

Needs Verilator 5.052 and SDCC (for the test ROMs). Board-level targets run from the
EP4CGX150 board directory, which pulls this unit's sources in by path:

```bash
cd iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/sms
make verilator_sim_map                              # memory and I/O decode bench
make verilator_sim_top_sms SMS_ROM=/path/to/rom.sms # run a ROM through the whole top
make verilator_check_all                            # every renderer and status check
```

Unit benches run from this directory with `make verilator_all`.

## Layout

| Path | Contents |
| --- | --- |
| `hdl/` | RTL (see Modules) |
| `hvl/` | `sms_cpu_map_tb.sv` (decode), `sms_joypad_tb.sv` (pad ports) and `sms_fpga_top_tb.sv` (whole top, ROM from `+rom_hex=`, frame capture) |
| `sw/ball_bounce.c` | The test ROM source; build options select each check's case |
| `sw/sms_tools/sms_rom_to_hex.py` | `.sms` to `$readmemh` hex (64 KB to 512 KB) |
| `doc/` | Block diagram, hardware description, phases, Sega Mk3 manual text |

## Modules

| Module | Role |
| --- | --- |
| `sms` | Top level: CPU clock divider, reset, interrupt combine |
| `sms_joypad` | The two pads packed into ports `$DC` and `$DD` (0 = pressed) |
| `sms_cpu_map` | Z80 memory and I/O decode, Sega mapper, read mux |
| `sms_wram` | 8 KB work RAM |
| `sms_vdp_regs` | VDP ports `$BE`/`$BF`: command protocol, registers, status, frame interrupt |
| `sms_vdp_render` | VRAM, CRAM, background and sprite rendering, line interrupt, VGA output. Each 16-clock window (one SMS tile on the doubled screen) fetches the name entry and then, a clock later, the four planes of the tile two tiles ahead, into a two-entry buffer tagged by column; each pixel takes its bit from the buffer holding its scrolled column, so fine scroll needs no extra fetch. Sprite slots 0-1 are read at h_count 24-31, before the first background window at 32. The sprite table's shadow copy matches on the address's top bits (the table at `$3F00` ends at `$4000`) |
| `sms_vram`, `sms_ram_dp` | Dual-port VRAM (16 KB) and CRAM |
| `sms_vdp_render_ise` | 1-bit stub renderer for the Basys 2's ISE flow |
| `sms_psg` | SN76489: three tones, noise, attenuation, PWM output |

## Memory Map and Clocking

| Z80 address | Contents |
| --- | --- |
| `$0000-$03FF` | ROM page 0 (fixed) |
| `$0400-$3FFF`, `$4000-$7FFF`, `$8000-$BFFF` | Mapper slots 0, 1, 2 (16 KB pages) |
| `$C000-$DFFF` | Work RAM, mirrored at `$E000-$FFF7` |
| `$FFFC-$FFFF` | Mapper registers |

| Z80 port | Function |
| --- | --- |
| `$7F` (write) | PSG |
| `$BE` | VDP data |
| `$BF` | VDP command (write), status (read) |
| `$DC`, `$DD` (read) | Pads |

`i_clk` is the 25 MHz pixel clock of a 640 x 480 frame; the CPU clock is `i_clk` divided
by `CPU_DIV` (7 for a 25 MHz pixel clock: 3.571 MHz). The 256 x 192 picture is doubled and centred.

## Verification

| Command | What it checks |
| --- | --- |
| `make verilator_all` (unit) | The decode and whole-top benches |
| `make verilator_sim_map` (board) | Memory windows, WRAM mirror, I/O strobes |
| `make verilator_check_all` (board) | Background, border, sprites, overflow, collision, priority, scrolling, inhibits, line interrupt, integration |

## Board Builds

| Board | Directory | State |
| --- | --- | --- |
| QMTECH EP4CGX150 | `iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/sms` | Simulation flow only; no board build (not required) |
| ZedBoard (sign-off) | `iadtm_fpga/xilinx/zedboard_xc7z020/sms` | Hardware Verified 2026-12-16: `Alex Kidd in Miracle World` from the SD card, with picture, sprites, sound, the USB controller and the volume |

## Gates

Full definitions and checks: [doc/SMS_GATES.md](doc/SMS_GATES.md).

| Phase | Scope | Status |
| --- | --- | --- |
| P0 | Skeleton and decode | Done |
| P1 | VDP registers and frame interrupt | Done |
| P2 | Tile renderer | Done |
| P3 | PSG and mapper | Done |
| P4 | Sprites, scrolling, line interrupt | Done |
| Board | Hardware | No console board yet |

## References

- [`doc/SMS_HARDWARE.md`](doc/SMS_HARDWARE.md): how the RTL works
- [`doc/SMS_GATES.md`](doc/SMS_GATES.md): phases and checks
- [`zil_z80`](../../cpu/zil_z80/README.md): the CPU
- `doc/mk3man.txt`: Sega Mark III hardware reference manual (text)
- [Console status](../CATEGORY.md#console-status)
