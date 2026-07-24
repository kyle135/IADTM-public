
# EP4CE6 Sega Master System Top-Level Spec

![Sega Master System on FPGA — Top-Level Block Diagram](doc/sms_fpga_top.png)

*Top-level block diagram of `sms_fpga_top` on the Cyclone IV EP4CE6: the Z80 core and
`sms_cpu_map` (Sega mapper + 8 KB WRAM) run in the ~3.58 MHz CPU clock domain alongside
`sms_vdp_regs` and the `sms_psg` SN76489; the `sms_vdp_render` Mode-4 renderer (VRAM/CRAM)
and `vga_syn_counters` run in the 50 MHz pixel domain, with the register/VRAM/CRAM writes and
vsync/sprite status crossing between domains. Board I/O is annotated with its actual EP4CE6
pin assignments (see `syn/fpga_top.qsf`). Source: [`doc/sms_fpga_top.svg`](doc/sms_fpga_top.svg).*

This document defines a practical, staged top-level architecture for a Sega Master System (SMS) target using existing IADTM IP first, then adding SMS-specific glue and cores.

Target board and style match the existing Cyclone IV EP4CE6 flows used in:
|             |            |
| ----------- | ---------- |
| GND (2)     | 3.3 (1)    |
| VGA_R0 (4)  | GND (3)    | 
| VGA_R2 (6)  | VGA_R1 (5) |
| VGA_G1 (8)  | VGA_G2 (7) |
| VGA_B0 (10) | VGA_B1 (11)|
| VGA_VS (12) | VGA_HS (13)|
| SD_CLK (14) | SD_MISO (15|
| SD_MOSI (16)| SD_CS (17) |

Pin 16 SD_MOSI (Data In)──>PIN_133o_sd_mosi
Pin 17 SD_CS (Chip Select)──>PIN_132o_sd_cs
Pin 18 NC (No Connect)──>SkipUnused
Pin 19 NC (No Connect)──>SkipUnused
Pin 20 NC (No Connect)──>SkipUnused

|     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| VC  | VC  | VC  | VC  | 144 | 142 | 138 | 136 | 133 | 129 | 127 | 125 | 121 | 119 | 113 | 111 |  5V |  5V | 3.3 | 3.3 | 2.5 | 2.5 | GND |
| 3.3 | 2.5 | 1.8 | 1.2 | 143 | 141 | 137 | 135 | 132 | 128 | 126 | 124 | 120 | 115 | 112 | 110 |  5V |  5V | 3.3 | 3.3 | 2.5 | 2.5 | GND |
|     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     | 105 | 106 |
|     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     | 103 | 104 |
|     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     | 100 | 101 |
|     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |  98 |  99 |
|     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |  85 |  86 |
|     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |  77 |  83 |
|     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |  76 |  28 |
|     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |  30 |  31 |
|     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |  32 |  33 |
|     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |  34 |  NC |
|     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     | GND | GND |
|     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     |     | GND | GND |
| 1.2 | 1.8 | 2.5 | 3.3 |  38 |  42 |  44 |  49 |  51 |  53 |  55 |  59 |  64 |  66 |  68 |  70 |  72 | 1.8 | 1.8 | 1.2 | 1.2 | GND | GND |
|  VB |  VB |  VB |  VB |  39 |  43 |  46 |  50 |  52 |  54 |  58 |  60 |  65 |  67 |  69 |  71 |  NC | 1.8 | 1.8 | 1.2 | 1.2 | GND | GND |



- 16 Bit True Color with 65536 Colors This VGA Module delivers vibrant visuals with 16 Bit True Color support, enabling up to 65536 colors for high-quality image capture and display in camera applications.
- SD Card Interface for Easy Storage Equipped with an SD Card Interface, the module allows seamless video and image data storage, making it ideal for standalone camera systems requiring reliable on-board memory.
- 5V Supply Voltage for Stable Operation Designed to operate at a stable 5V Supply Voltage, this Drive IC ensures consistent performance and compatibility with common power sources in embedded systems.
- Wide Operating Temperature Range Functioning reliably within a temperature range of -10 to 40°C, the module is suitable for diverse environments, from indoor setups to industrial or outdoor applications.
- Compact and Lightweight Design Measuring 15 x 15 x 5 cm and weighing only 0.100 kg, the module offers a compact, lightweight solution ideal for space-constrained projects and portable camera systems.

OMDAZZ Card PinOMDAZZ Signal LabelConnect with Wire to...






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

4. Run top-level simulation with VCD waveform capture:

```bash
cd iadtm_fpga/altera/cyclone_iv_ep4ce6_sms
make verilator_sim_top_sms_vcd SMS_ROM=/path/to/rom.sms
gtkwave sms_fpga_top_tb.vcd
```

5. Run full Quartus build:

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
	- `iadtm_ip/units/cpu/zil_z80/hdl/z80.sv`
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

### Implemented SMS-specific modules

- `sms_cpu_map.sv` ✓
	- Z80 memory and I/O decode.
	- Sega mapper (512 KB, 3 slots, 16 KB pages).
	- Work RAM (8 KB) + mirror behavior.
	- `o_vdp_data_rd` / `o_vdp_ctrl_rd` read-pulse outputs.
- `sms_vdp_regs.sv` ✓
	- CPU-facing VDP data/control ports (I/O 0xBE / 0xBF).
	- 11-register file with power-on defaults.
	- VRAM/CRAM address register with auto-increment and all 4 access modes.
	- VSYNC-edge interrupt (IE gated by reg1 bit 5); status cleared on ctrl read.
- `sms_vdp_render.sv` ✓
	- 16 KB VRAM + 32-byte CRAM with CPU write ports.
	- Combinational Mode 4 tile renderer (name table + 4 bit-planes + palette).
	- H/V tile flip support.
	- SMS 256×192 scaled 2× (512×384) and centered in 640×480 VGA active area.
- `sms_psg.sv` ✓
	- Full SN76489: 3 tone channels + 1 LFSR noise channel.
	- 4-bit attenuation per channel; volume-weighted 6-bit PWM mix → `o_beep`.
- `sw/sms_tools/sms_rom_to_hex.py` ✓
	- Converts `.sms` binary to `$readmemh`-compatible hex.
	- Auto-detects image size (next power of 2, clamped [64 KB, 512 KB]).

### Remaining SMS-specific modules

- `sms_joypad.sv` — dedicated joypad module (currently board keys mapped inline in top).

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

### Phase 1 (smoke video) ✓ — complete

- VGA test pattern path confirmed working; hsync/vsync stable.

### Phase 2 (tile renderer) ✓ — complete

- `sms_vdp_render.sv` implements full Mode 4 BG tile renderer.
- CPU can write VRAM/CRAM via VDP ports; tile pixels output to VGA RGB.
- Test pattern replaced by actual tile-map output.

### Phase 3 (audio + mapper) ✓ — complete

- `sms_psg.sv` implements SN76489; audio live on `o_beep` via PWM.
- Sega mapper slots active; supports up to 512 KB banked ROMs.

### Remaining video work

- Tighten sprite path from staged bring-up behavior to full production-accurate
	SMS VDP behavior.
- Validate scroll, priority, and sprite edge cases against software and test ROMs.
- Confirm line interrupt timing and status side effects against hardware-visible expectations.

## Ball Demo Verification Status

The `ball_bounce` ROM path is now validated end-to-end in simulation with
visible motion and targeted sprite-status correctness checks.

### Coverage summary

- Sprite visibility and motion checks pass with frame capture enabled.
- SAT high-slot rendering has dedicated proofs (active sprites in slots 6/7 and
	12/13).
- Sprite overflow status is sticky and verified.
- Sprite collision status is sticky and clear-on-read behavior is verified.
- Aggregate regression target includes BG and sprite-oriented checks.

### Main verification targets

Run from `iadtm_fpga/altera/cyclone_iv_ep4ce6_sms`:

```bash
make verilator_check_bg
make verilator_check_sprite
make verilator_check_sprite_slot67
make verilator_check_sprite_slot1213
make verilator_check_sprite_ovr
make verilator_check_sprite_col
make verilator_check_sprite_ovr_read
make verilator_check_all
```

### Ball demo artifacts

- Captured sprite frames are written to `sw/out/check_sprite/`.
- A smooth looping GIF can be produced from captured frames (current checked-in
	flow writes `sw/out/check_sprite/ball_bounce_smooth.gif`).

### Notes on motion cadence

- The sprite demo build is configured for fast update cadence (`FRAME_HOLD_TICKS=1u`)
	to avoid visible jumpiness in capture output.
- Status-semantic ROM variants retain their dedicated compile-time knobs
	(`SPRITE_ACTIVE_COUNT`, `SPRITE_OVERLAP_MODE`, `STATUS_READ_*`) so targeted
	assertions remain deterministic.

## Bring-Up Phases and Deliverables

### P0: Skeleton top and decode ✓

- `hdl/sms_fpga_top.sv`, `hdl/sms_cpu_map.sv`
- ROM load via `$readmemh` (`+rom_hex=`), JP 0x0000 stub default.
- LEDs show CPU bus activity and heartbeat.

### P1: VDP register shell + interrupt ✓

- `hdl/sms_vdp_regs.sv`
- Full 11-register file, VRAM/CRAM address counter, all 4 access modes.
- VSYNC interrupt live; status byte clears on ctrl-port read.

### P2: Tile renderer + VRAM/CRAM ✓

- `hdl/sms_vdp_render.sv`
- 16 KB VRAM + 32-byte CRAM; CPU write path through VDP data port.
- Mode 4 BG tile fetch: name table → 4-plane pattern → CRAM palette → 1-bit RGB.
- 2× scaled, centered 256×192 in 640×480 VGA; H/V flip support.

### P3: SN76489 PSG + Sega mapper ✓

- `hdl/sms_psg.sv`
- 3 tone + 1 noise, 4-bit attenuation, volume-weighted 6-bit PWM → `o_beep`.
- `sms_cpu_map` expanded to 512 KB with full Sega slot mapper (16 KB pages).
- `sw/sms_tools/sms_rom_to_hex.py` auto-detects ROM size (min 64 KB, max 512 KB).

### P4: Staged sprites + scroll + line interrupt ✓

- Sprite path, scroll path, and line interrupt path are present in the RTL.
- The implementation is currently fit-safe for EP4CE6, but not yet treated as
	production-accurate SMS VDP behavior.

## Directory Layout

- `hdl/`
	- `sms_fpga_top.sv` ✓
	- `sms_cpu_map.sv` ✓
	- `sms_vdp_regs.sv` ✓
	- `sms_vdp_render.sv` ✓
	- `sms_psg.sv` ✓
- `hvl/`
	- `sms_cpu_map_tb.sv` ✓
	- `sms_fpga_top_tb.sv` ✓ (ROM fetch + hsync/vsync edge checks; VCD-capable)
- `sw/`
	- `sms_tools/sms_rom_to_hex.py` ✓
	- `smoke_halt.sms` / `smoke_halt.hex` — minimal local test ROM
	- `out/` — generated hex and VCD output (gitignored)
	- `README.md` ✓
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

1. Validate staged sprite behavior against real SMS software and public test ROMs.
2. Improve sprite accuracy beyond the current fit-safe implementation.
3. Prove scroll and interrupt timing against software-visible expectations.
4. Write a minimal Z80 homebrew ROM (SDCC/z88dk) that initialises VDP, writes tiles, and plays a tone for closed-loop hardware testing.

This spec is intentionally implementation-first: it defines concrete module boundaries and phase exits so we can move directly into RTL bring-up while still reusing as much existing repository IP as possible.

### Implementation Status

**Implemented and build-proven:**
- ✅ Z80 CPU integration with SMS-oriented memory/I/O decode
- ✅ Sega mapper path and cartridge ROM embedding flow
- ✅ VDP register shell with VRAM/CRAM access and VSYNC interrupt path
- ✅ Mode 4 background rendering path with fit-safe staged sprite-related restoration work
- ✅ SN76489-compatible PSG path
- ✅ EP4CE6 `make bit` closure on the current fit-safe SMS design

**Not yet proven as production-accurate SMS behavior:**
- Sprite system completeness and per-line limits need hardware-accurate validation.
- VDP status edge cases such as sprite overflow/collision are now wired, but still need hardware-accurate validation.
- Game compatibility and timing accuracy have not yet been demonstrated broadly enough
  to call the design production accurate.

## Open Items for Production-Accurate FPGA

The SMS path is substantially further along than the NES path, but the current
design should still be treated as an advanced bring-up implementation rather
than a production-accurate console core.

### Open Items

1. Complete and validate sprite behavior.
	The live renderer contains staged sprite restoration work, but a
	production-accurate SMS core still needs full sprite evaluation limits,
	priority rules, masking, overflow behavior, and broad game-level validation.
2. Implement/validate missing VDP status semantics.
	Sprite overflow and collision status are now wired through the renderer and
	VDP status path, but the behavior is still staged rather than proven against
	real hardware/software expectations.
3. Prove scroll and interrupt timing against software.
	Horizontal/vertical scroll and the reg10 line interrupt path need accuracy
	checks against known-good behavior, not just synthesis success.
4. Expand compatibility testing beyond smoke demos.
	The project needs a repeatable suite of real SMS ROMs and public tests to
	establish confidence in mapper, VDP, PSG, and interrupt behavior.
5. Close remaining hardware-polish items.
	That includes board-level input handling cleanup, optional debug removal or
	hardening, and confirmation that timing/resource margins stay safe across
	real ROM workloads.

### Practical Assessment

- Current state: strong functional bring-up core with meaningful SMS-specific
  subsystems already present.
- Missing before "production accurate": hardware-faithful sprite/status/timing
  behavior plus compatibility proof on real software.

## Revision History

| Date | Commit | Phase | Summary |
|------|--------|-------|---------|
| 2026-07-02 | 262e1eab | P0 | Initial EP4CE6 SMS scaffold, docs, and standards alignment. |
| 2026-07-02 | 75b1415f | P1 | VDP register shell + interrupt — 11-register file (r0–r10), two-byte write protocol, VSYNC-edge interrupt, status byte with vblank flag. |
| 2026-07-02 | 5a43578a | P2 | Tile renderer + VRAM/CRAM — 16 KB VRAM, 32-byte CRAM, Mode 4 background tiles with H/V flip support, 2× scaled 256×192 → 512×384 centered in 640×480 VGA. |
| 2026-07-02 | 501bb4f0 | P3 | SN76489 PSG + Sega mapper — 3-tone + 1-noise channels with PWM audio, 512 KB cartridge support (3 slots × 16 KB pages), ROM auto-size converter. |
| 2026-07-02 | 7cd7e062 | Docs | README update documenting P0–P3 completion and remaining P4 work. |
| 2026-07-02 | 1abc6d83 | P4 | Sprites, scroll, and line interrupt — sprite SAT fetch, background H/V scroll from reg8/reg9, and reg10 line-counter interrupt path. |
| 2026-07-02 | aa6f0835 | Tools | Frame capture BFM + PNG converter — PPM frame writer in testbench and one-shot frame capture flow. |
| 2026-07-03 | 92dddfbe | Closure | RAM-wrapper-based staged VRAM/SAT fetch restoration to preserve synthesis closure while restoring renderer behavior. |
| 2026-07-03 | d870c948 | Docs | Added SMS bring-up revision history and phase tracking to the README. |
| 2026-07-04 | 74ebd525 | Status | Wired sprite overflow/collision status from the renderer into the VDP status register path and kept SMS synthesis passing. |
| 2026-07-04 | 74ebd525 | Sprite Accuracy | Expanded sprite fetch/collision logic from slot0-only behavior toward multi-sprite, non-zero-pixel-based collision detection while preserving `make synth` closure. |
| 2026-07-04 | 7494fa8d | Fit Closure | Reworked SMS VRAM implementation and trimmed sprite-path complexity so `make bit` succeeds on EP4CE6 with Quartus fit and assembler passing. |

