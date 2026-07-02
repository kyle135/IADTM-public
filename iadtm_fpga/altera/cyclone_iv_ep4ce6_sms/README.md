
# EP4CE6 Sega Master System Top-Level Spec

This document defines a practical, staged top-level architecture for a Sega Master System (SMS) target using existing IADTM IP first, then adding SMS-specific glue and cores.

Target board and style match the existing Cyclone IV EP4CE6 flows used in:

- `iadtm_fpga/altera/cyclone_iv_ep4ce6`
- `iadtm_fpga/altera/cyclone_iv_ep4ce6_nes`

## Goals

1. Build a compile-clean SMS top-level wrapper for EP4CE6.
2. Reuse existing CPU, memory, display, and peripheral IP where possible.
3. Keep timing and interfaces deterministic enough for incremental bring-up.
4. Decompose work into phases so software-visible behavior can be validated early.

## Quick Start

1. Install dependencies (Ubuntu/Debian):

```bash
sudo apt-get update && sudo apt-get install -y \
	build-essential make git python3 python3-pip python3-venv \
	verilator clang lld ccache
```

2. Run map-level simulation smoke test:

```bash
cd iadtm_fpga/altera/cyclone_iv_ep4ce6_sms
make verilator_sim_map
```

3. Run top-level simulation with a Sega Master System ROM:

```bash
cd iadtm_fpga/altera/cyclone_iv_ep4ce6_sms
make verilator_sim_top_sms SMS_ROM=/path/to/rom.sms
```

This converts `.sms` to `sw/out/sms_rom.hex` and runs `sms_fpga_top_tb` with
`+rom_hex=sw/out/sms_rom.hex`.

4. Run full Quartus build:

```bash
cd iadtm_fpga/altera/cyclone_iv_ep4ce6_sms
make bit
```

If Quartus is not installed at the default location, override the tool path:

```bash
make QUARTUS=/path/to/quartus/bin bit
```

## Reuse Inventory

### Existing IP we can use now

- CPU:
	- `iadtm_ip/units/cpu/z80/hdl/z80.sv`
- Memory primitives:
	- `iadtm_ip/units/memory/simple_dual_port_memory/hdl/simple_dual_port_memory.sv`
	- `iadtm_ip/units/memory/true_dual_port_memory/hdl/true_dual_port_memory.sv`
- Video output path:
	- `iadtm_ip/units/display/vga/hdl/vga_controller.sv`
	- `iadtm_ip/units/display/vga/hdl/vga_syn_counters.sv`
	- `iadtm_ip/units/display/vga/hdl/vga_pixel_ram.sv`
- Basic I/O and debug options:
	- `iadtm_ip/units/peripheral/uart/hdl/*.sv`
	- `iadtm_ip/units/peripheral/spi/hdl/spi_master.sv`

### New SMS-specific modules required

- `sms_cpu_map.sv`
	- Z80 memory and I/O decode.
	- Cartridge mapper control registers.
	- Work RAM + mirror behavior.
- `sms_vdp_regs.sv`
	- CPU-facing VDP data/control ports.
	- Internal VDP register file and status behavior.
- `sms_vdp_render.sv`
	- Tile/sprite fetch and line/pixel generation.
	- VRAM + CRAM path.
- `sms_psg_stub.sv` (phase-1 stub) and later `sms_psg.sv`
	- Start with write-capture/no audio, then add tone/noise generation.
- `sms_joypad.sv`
	- Mapping from board keys to SMS input bits.
- `sms_rom_loader.py` (optional utility)
	- Convert `.sms` ROM to SV include/case form similar to NES flow.

## Proposed Top Module

- Module name: `sms_fpga_top`
- File: `hdl/sms_fpga_top.sv`
- Board interface: keep the same pin list pattern used by existing EP4CE6 tops.

High-level dataflow:

```mermaid
flowchart LR
		CLK[50 MHz board clk/reset] --> DIV[Clock enables / divisors]
		DIV --> CPUCLK[CPU enable ~3.58 MHz]
		DIV --> PIXCLK[Pixel enable path]

		CPU[Z80 core] --> MAP[sms_cpu_map]
		MAP --> ROM[Cart ROM + mapper]
		MAP --> WRAM[8 KB work RAM]
		MAP --> VDPREG[sms_vdp_regs]
		MAP --> PSG[sms_psg_stub/sms_psg]
		MAP --> JOY[sms_joypad]

		VDPREG --> VDPR[sms_vdp_render]
		VDPR --> VRAM[16 KB VRAM]
		VDPR --> CRAM[SMS palette RAM]
		VDPR --> VGA[vga_controller input RGB]

		VGA --> VGAPINS[VGA pins]
		PSG --> BEEP[buzzer PWM/DAC path]
		CPU --> DBG[LEDs/7seg/UART optional debug]
```

## Clocking Strategy

Initial bring-up should avoid PLL dependency where possible and use clock-enable strobes.

- `i_clk`: 50 MHz board clock.
- CPU effective rate:
	- target SMS-compatible rate around 3.58 MHz using a cycle-enable divider.
	- keep Z80 itself in one clock domain if possible and gate state progression with CE.
- Video path:
	- Phase 1: drive existing VGA test path and verify stable sync.
	- Phase 2: connect SMS VDP renderer output into VGA pipeline.

## SMS CPU Memory Map Contract

Implement this contract in `sms_cpu_map.sv`.

| Region | Function |
|---|---|
| `0x0000-0x03FF` | ROM fixed/unpaged area |
| `0x0400-0x3FFF` | ROM mapper slot 0 |
| `0x4000-0x7FFF` | ROM mapper slot 1 |
| `0x8000-0xBFFF` | ROM/RAM mapper slot 2 |
| `0xC000-0xDFFF` | 8 KB work RAM |
| `0xE000-0xFFF7` | RAM mirror |
| `0xFFF8-0xFFFB` | 3D/glasses control mirror window (stub-safe) |
| `0xFFFC` | cart RAM mapper control |
| `0xFFFD` | mapper slot 0 control |
| `0xFFFE` | mapper slot 1 control |
| `0xFFFF` | mapper slot 2 control |

### Z80 I/O port decode (initial)

Start with minimal I/O decode required for boot software progress:

- VDP data/control ports.
- PSG write port.
- joypad read ports.
- unmapped ports return safe default (`0xFF` recommended for bring-up).

Exact port aliases for SMS variants should be parameterized once software tests lock expected behavior.

## VDP/VGA Integration Plan

### Phase 1 (smoke video)

- Keep a deterministic test pattern path to VGA (like NES staged approach).
- Confirm hsync/vsync stability and visible activity on monitor.

### Phase 2 (register-visible VDP)

- Implement CPU-visible VDP control/data behavior.
- Track status flags and basic interrupt source points.

### Phase 3 (tile/sprite renderer)

- Backdrop + tile map rendering first.
- Sprite overlay second.
- Output reduced RGB (board is 1-bit per color externally), with internal expanded color depth allowed.

## Audio Plan

- Phase 1: `sms_psg_stub.sv`
	- capture writes and expose debug state.
	- optional heartbeat/beep output so software activity is observable.
- Phase 2: implement SN76489-like tone/noise channels and downmix to buzzer/PWM output.

## Bring-Up Phases and Deliverables

### P0: Skeleton top and decode

- `hdl/sms_fpga_top.sv`
- `hdl/sms_cpu_map.sv`
- ROM include path and fixed reset vector behavior.
- LEDs show CPU bus activity and heartbeat.

Exit criteria:

- Quartus map/fit passes for EP4CE6.
- predictable ROM fetch bus waveforms in simulation.

### P1: Input + VDP register shell + video smoke

- `hdl/sms_joypad.sv`
- `hdl/sms_vdp_regs.sv`
- VGA test output under VDP register control bits.

Exit criteria:

- CPU can write/read selected VDP-facing registers and observe expected status transitions.

### P2: Basic playable graphics path

- `hdl/sms_vdp_render.sv`
- VRAM/CRAM integration and tile fetch path.

Exit criteria:

- tile background visible from ROM-driven initialization code.

### P3: Audio and mapper hardening

- `hdl/sms_psg.sv`
- mapper compatibility passes for selected test ROM set.

Exit criteria:

- basic game/demo ROM reaches steady loop with correct video and audible output.

## Suggested Directory Layout

Create these subdirs under this target:

- `hdl/`
	- `sms_fpga_top.sv`
	- `sms_cpu_map.sv`
	- `sms_vdp_regs.sv`
	- `sms_vdp_render.sv`
	- `sms_psg_stub.sv`
	- `sms_joypad.sv`
	- `sms_prg_rom_data.svh` (generated)
- `hvl/`
	- `sms_fpga_top_tb.sv`
	- focused decode and VDP register tests
- `sw/`
	- ROM conversion tooling
	- compiler and simulator setup notes (`sw/README.md`)
- `syn/`
	- `fpga_top.qpf`, `fpga_top.qsf`, `fpga_top.sdc`

## Software Setup

Software-side setup now has a dedicated guide:

- `sw/README.md`

It covers:

- base Linux build dependencies,
- Verilator + clang/C++20 requirements,
- Quartus path override usage, and
- optional Z80 cross-compiler options for homebrew ROM builds.

For `.sms` ROM simulation details, see `sw/README.md` and the targets below:

- `make sms_rom_hex SMS_ROM=/path/to/rom.sms`
- `make verilator_sim_top_sms SMS_ROM=/path/to/rom.sms`

## Verification Strategy

1. Unit-level:
	 - `sms_cpu_map` decode assertions and mirror behavior tests.
	 - VDP register side-effect tests.
2. Top-level simulation:
	 - reset vector fetch, ROM read, RAM read/write, I/O write traces.
3. FPGA smoke:
	 - heartbeat, key-to-joypad mapping, VGA sync stability.

## Risks and Mitigations

- Z80 completeness risk:
	- Mitigate with a CPU self-test ROM and instruction subset progression checks.
- EP4CE6 resource pressure:
	- Start with reduced sprite limits and simplified renderer pipeline.
- clocking/timing risk:
	- keep single-domain with CE where practical before introducing additional PLL domains.

## Immediate Next Actions

1. Add a ROM metadata manifest flow (mapper/banks/vectors) during `.sms -> .hex` conversion.
2. Expand `sms_fpga_top_tb` checks from fetch smoke to mapper/IO behavioral checks.
3. Add optional ROM conversion support for larger banked images beyond the current 64 KiB flat map.

This spec is intentionally implementation-first: it defines concrete module boundaries and phase exits so we can move directly into RTL bring-up while still reusing as much existing repository IP as possible.

