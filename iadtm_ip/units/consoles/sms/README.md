
# Sega Master System FPGA Target

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

**Platforms:** Hardware Verified on the ML505
([`ml505_xc5vlx50t/sms`](../../../../iadtm_fpga/xilinx/ml505_xc5vlx50t/sms/README.md),
2026-12-01). The RZRD Cyclone IV EP4CE6 Quartus project in
`iadtm_fpga/xilinx/cmod_a7_xc7a35t/sms` last completed `make bit` on 2026-07-04,
before the 2026-11-07 Z80 rework (`HW-008`). The SMS is not
ported to the Cmod A7 (`HW-027`), and the installed Basys 2 (XC3S100E) has no
console targets (`VER-003`). See the
[console status](../CATEGORY.md#console-status).

![Sega Master System on FPGA — Top-Level Block Diagram](doc/sms_fpga_top.svg)

*Top-level block diagram of `sms_fpga_top` on the Cyclone IV EP4CE6: the Z80 core and
`sms_cpu_map` (Sega mapper + 8 KB WRAM) run in the ~3.58 MHz CPU clock domain alongside
`sms_vdp_regs` and the `sms_psg` SN76489; the `sms_vdp_render` Mode-4 renderer (VRAM/CRAM)
and `vga_syn_counters` run in the 50 MHz pixel domain, with the register/VRAM/CRAM writes and
vsync/sprite status crossing between domains. Board I/O is annotated with its actual EP4CE6
pin assignments (see `syn/fpga_top.qsf`). Source: [`doc/sms_fpga_top.svg`](doc/sms_fpga_top.svg).*

This document defines a practical, staged top-level architecture for a Sega Master System (SMS) target using existing IADTM IP first, then adding SMS-specific glue and cores.

The Quartus hardware target is the RZRD Altera Cyclone IV board
(`EP4CE6E22C8N`) with the VGA 2.0 / microSD module installed on P2. The
`trozodejamon/ep4ce6CoreBoard` repository is the third-party pinout source, not
the board's product name.
The P2 mapping is Rev A and remains unverified against this specific unit; see
[`P2_VGA_SD_Module_Pinout.md`](../../../../iadtm_fpga/altera/cyclone_iv/rzrd_ep4ce6/doc/P2_VGA_SD_Module_Pinout.md) before
first power-up.

No Makefile builds the Basys 2 wrapper (`hdl/basys2_top.sv`). The parent
directory `iadtm_fpga/xilinx/cmod_a7_xc7a35t` builds only TG16;
`make TARGET=sms bit` there stops with an error (`HW-027`). The board Makefile
in `iadtm_fpga/xilinx/cmod_a7_xc7a35t/sms` runs the EP4CE6 Quartus and
Verilator flows.

The board's expansion-header pinout (previously kept here) now lives in
[`sfydosh_ep4ce6/io_board/header_pinout.md`](../../../../iadtm_fpga/altera/cyclone_iv/sfydosh_ep4ce6/io_board/header_pinout.md),
which also has a KiCad daughterboard design (VGA + SD card) built from it.

## Basys 2 Implementation Results (Historical)

This XC3S250E build was run on 2026-10-31 with an ISE flow rebuilt outside the
tree (`VER-003`), before the 2026-11-07 Z80 rework. The XC3S250E is not the
installed part: the board has an XC3S100E, which the SMS overfills (198% of
slices).

Native Xilinx ISE 14.7 implementation for `XC3S250E-4CPG132`:

| Resource | Used | Available | Utilization |
| --- | ---: | ---: | ---: |
| Slice flip-flops | 431 | 4,896 | 8% |
| 4-input LUTs used as logic | 3,548 | 4,896 | 72% |
| Total 4-input LUTs | 3,711 | 4,896 | 75% |
| Occupied slices | 2,031 | 2,448 | 82% |
| RAMB16 blocks | 12 | 12 | 100% |
| Bonded I/Os | 31 | 92 | 33% |

The 50 MHz clock constraint passes with no timing errors. The minimum period is
7.455 ns, corresponding to a maximum reported frequency of 134.138 MHz. All
timing constraints were met.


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
cd iadtm_fpga/xilinx/cmod_a7_xc7a35t/sms
make verilator_sim_map
```

3. Run top-level simulation with a Sega Master System ROM:

```bash
cd iadtm_fpga/xilinx/cmod_a7_xc7a35t/sms
make verilator_sim_top_sms SMS_ROM=/path/to/rom.sms
```

This converts `.sms` to `sw/out/sms_rom.hex` and runs `sms_fpga_top_tb` with
`+rom_hex=sw/out/sms_rom.hex`.

4. Run top-level simulation with VCD waveform capture:

```bash
cd iadtm_fpga/xilinx/cmod_a7_xc7a35t/sms
make verilator_sim_top_sms_vcd SMS_ROM=/path/to/rom.sms
gtkwave sms_fpga_top_tb.vcd
```

5. Run full Quartus build:

```bash
cd iadtm_fpga/xilinx/cmod_a7_xc7a35t/sms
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

- Module name: `sms`
- File: `hdl/sms.sv`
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

- Sprite Shift, Left Column Blank, H/V Scroll Inhibit, and per-scanline/per-frame
	scroll latching are implemented and covered by dedicated regressions (see
	"Open Items for Production-Accurate FPGA" below).
- Broad game-level validation against real/commercial SMS software is not
	possible in a sandboxed CI environment (no physical board, no commercial
	ROMs) and remains genuinely open.

## Ball Demo Verification Status

The `ball_bounce` ROM path is now validated end-to-end in simulation with
visible motion and targeted sprite-status correctness checks.

### Coverage summary

- Sprite visibility and motion checks pass with frame capture enabled.
- SAT high-slot rendering has dedicated proofs (active sprites in slots 6/7 and
	12/13).
- Sprite overflow status is sticky and verified; overflow and collision are
	proven to clear atomically from a single status read (`verilator_check_sprite_ovr_col_read`).
- Sprite collision status is sticky and clear-on-read behavior is verified.
- reg0 (VSI/HSI/Sprite-Shift/Left-Column-Blank/IE1) and reg7 (border color) are
	wired into the renderer and covered by dedicated pixel-level regressions.
- H-scroll is latched once per scanline and V-scroll once per frame (not
	sampled combinationally every pixel); the reg10 line-counter's
	reload/decrement window matches the documented spec, and IE1 gates the
	CPU-visible line interrupt.
- Sprite priority (lower SAT index wins an opaque-pixel conflict) is
	confirmed correct and covered by a regression.
- Aggregate regression target includes BG, sprite-oriented, and VDP-register
	(reg0/reg7/reg8/reg9/reg10) checks.

### Main verification targets

Run from `iadtm_fpga/xilinx/cmod_a7_xc7a35t/sms`:

```bash
make verilator_check_bg
make verilator_check_sprite
make verilator_check_sprite_slot67
make verilator_check_sprite_slot1213
make verilator_check_sprite_ovr
make verilator_check_sprite_col
make verilator_check_sprite_ovr_read
make verilator_check_border
make verilator_check_sprite_ovr_col_read
make verilator_check_hscroll
make verilator_check_hsi
make verilator_check_vscroll
make verilator_check_vsi
make verilator_check_line_int
make verilator_check_sprite_shift
make verilator_check_lcb
make verilator_check_sprite_priority
make verilator_check_integration
make verilator_check_all
```

If the local toolchain lacks `clang`/a `--binary`-capable Verilator (e.g. a
stock Ubuntu `apt` install), override the compiler/toolchain variables rather
than editing the Makefile: `make VERILATOR_BIN=... VERILATOR_CXX=g++
VERILATOR_COMPILER=gcc VERILATOR_MAKEFLAGS_EXTRA='CFG_CXXFLAGS_PCH_I=-include'
verilator_check_all` (the last flag works around a GCC/PCH quirk in some
Verilator packaging; not needed with clang).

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

This unit (`iadtm_ip/units/consoles/sms`) holds the board-independent SMS core:

- `hdl/`
	- `sms.sv` ✓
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

Board directory (`iadtm_fpga/xilinx/cmod_a7_xc7a35t/sms`):

- `hdl/basys2_top.sv` — Basys 2 XC3S250E pin-level top wrapper around `sms`
- `syn/`
	- `fpga_top.qpf`, `fpga_top.qsf`, `fpga_top.sdc` (Quartus, EP4CE6) plus
	  `basys2.prj`, `basys2.xst` (ISE; no Makefile target runs them)
- `Makefile` — drives both the shared core (via `IADTM_CONSOLE_DIR`) and the
  EP4CE6 Quartus flow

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

1. Validate behavior against real SMS software and public test ROMs once a
	physical board and/or licensable test ROMs are available (not possible in
	this sandboxed environment — see "Open Items for Production-Accurate
	FPGA" below).
2. Cross-validate the sprite/scroll/line-interrupt fixes below against real
	EP4CE6 hardware (the simulation-only regressions in `verilator_check_all`
	cannot substitute for this).
3. Write a minimal Z80 homebrew ROM (SDCC/z88dk) that initialises VDP, writes tiles, and plays a tone for closed-loop hardware testing.

This spec is intentionally implementation-first: it defines concrete module boundaries and phase exits so we can move directly into RTL bring-up while still reusing as much existing repository IP as possible.

### Implementation Status

**Implemented and build-proven:**
- ✅ Z80 CPU integration with SMS-oriented memory/I/O decode
- ✅ Sega mapper path and cartridge ROM embedding flow
- ✅ VDP register shell with VRAM/CRAM access and VSYNC interrupt path
- ✅ Mode 4 background rendering path with fit-safe staged sprite-related restoration work
- ✅ SN76489-compatible PSG path
- ✅ `make synth` (Quartus Analysis & Synthesis) closes cleanly: 0 errors, 27
  warnings, none introduced by the accuracy work below
- ✅ The board boundary converts internal 8-bit RGB to the P2 module's RGB565
	resistor ladder and constrains all 16 color pins plus HSYNC/VSYNC.
- ⚠️ The P2 microSD SPI pins are constrained, but the card is held deselected
	until a cartridge-loader/storage controller is integrated.
- ✅ reg0/reg7 wired into the renderer: VSI, HSI, Sprite Shift, Left Column
  Blank, and border color, each with a dedicated regression
- ✅ H-scroll latched per-scanline, V-scroll latched per-frame (matching the
  documented "changes don't affect the currently-drawing line/frame" behavior)
- ✅ reg10 line-counter reload/decrement window corrected to match the
  documented spec; IE1 now gates the CPU-visible line interrupt (previously
  unconditional)
- ✅ Sprite overflow/collision status confirmed to clear atomically on a
  single control-port read; sprite priority (lower SAT index wins) confirmed
  correct against the community-standard VDP reference documentation

**Closed via simulation against the documented spec, not physical hardware:**
- Everything above is proven in Verilator simulation against Charles
  MacDonald's SMS VDP documentation (the community-accepted reference for real
  hardware behavior) — it has not been cross-checked against a physical SMS or
  an oscilloscope/logic analyzer on real hardware.

**Remaining for full production accuracy (genuinely open, cannot be closed
without a physical board or commercial ROMs):**
1. Real commercial ROM validation — current coverage is against homebrew
   regression ROMs only; no commercial SMS software is available in this
   sandboxed environment.
2. Physical hardware validation — cross-check against an actual SMS/EP4CE6
   board has not been performed.
3. Board-level hardware confirmation — real timing margins under actual ROM
   workloads, input handling, and board-level behavior still need to be proven.
4. Final production-accuracy proof — the RTL is now simulation-accurate for
   the behaviors it can test, but the final “100% accurate” claim still
   requires real hardware and real software validation.

## Open Items for Production-Accurate FPGA

The SMS path is substantially further along than the NES path, but the current
design should still be treated as an advanced bring-up implementation rather
than a production-accurate console core.

### Open Items

1. ✅ Closed (for everything provable in simulation). Sprite evaluation limits
	(8-per-line + sticky overflow), priority (lower SAT index wins), masking
	(Sprite Shift + Left Column Blank), and overlap behavior are implemented
	and covered by dedicated regressions (`verilator_check_sprite_priority`,
	`verilator_check_sprite_shift`, `verilator_check_lcb`,
	`verilator_check_sprite_ovr_col_read`). **Still open:** broad game-level
	validation against real/commercial software — no such ROMs are available
	in this sandboxed environment.
2. ✅ Closed. The overflow/collision status RTL was already correct (both bits
	clear atomically from one `sms_vdp_regs.sv` control-port-read branch); the
	gap was regression coverage, not the implementation. Closed by
	`verilator_check_sprite_ovr_col_read`.
3. ✅ Closed (for everything provable in simulation). H-scroll now latches
	once per scanline and V-scroll once per frame instead of being sampled
	combinationally every pixel; HSI/VSI are implemented; the reg10
	line-counter's reload/decrement window was fixed to match the documented
	spec (it had the "one line after active display" boundary backwards); IE1
	now gates the CPU-visible line interrupt (previously unconditional).
	Covered by `verilator_check_hscroll`, `verilator_check_hsi`,
	`verilator_check_vscroll`, `verilator_check_vsi`, and
	`verilator_check_line_int`. **Still open:** the exact mid-line/mid-frame
	tear-boundary cycle isn't independently provable from free-running Z80 C
	code without a way to pin a write to a known raster line; these
	regressions prove steady-state and HSI/VSI-band correctness, which is the
	practical bar for this closure.
4. Partially closed. A real, repeatable homebrew regression suite now exists
	(`make verilator_check_all`, 18 targets covering BG/sprite rendering,
	status semantics, scroll, line interrupt, and an integration smoke test).
	**Still open, and not closeable here:** broad compatibility against real
	commercial SMS ROMs and cross-validation on physical hardware — this
	project's sandboxed development environment has neither a physical EP4CE6
	board nor access to commercial ROMs, and no third-party test ROM was
	vendored in without being able to independently verify its license.
5. Still open (unchanged). Board-level input handling cleanup, optional debug
	removal/hardening, and confirming timing/resource margins stay safe across
	real ROM workloads all require a physical board.

### Practical Assessment

- Current state: the RTL now matches the documented SMS VDP spec for
  everything a Verilator simulation can prove — sprite evaluation/priority/
  masking, status semantics, scroll latching, and line-interrupt timing all
  have dedicated regressions.
- Current status label: simulation-accurate, not yet production-accurate.
- Missing before "perfect 100% accurate": real hardware bring-up on an EP4CE6
  board, validation against real commercial SMS software, and board-level
  confirmation of timing/resource behavior under real ROM workloads.
- This is not a major functional gap in the RTL so much as an external
  validation gap: the project has strong evidence in simulation, but not yet
  the final proof from actual hardware and real software.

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
| 2026-07-29 | ff2e3fb4 | Accuracy | reg0/reg7 wired into the renderer (VSI, HSI, Sprite Shift, Left Column Blank, border color); H-scroll latched per-scanline and V-scroll per-frame instead of combinationally; reg10 line-counter reload/decrement window corrected to match the documented spec; IE1 now gates the CPU-visible line interrupt; sprite priority confirmed correct; 11 new `verilator_check_*` regressions plus an integration smoke test (18 total in `verilator_check_all`). Closes README Open Items 1-3 for everything provable in simulation; partially closes Open Item 4 (homebrew suite); Open Item 5 unchanged (needs physical hardware). |
| 2026-07-30 | ff2e3fb4 | Fixes | Ran all 18 `verilator_check_*` regressions end-to-end for real (sdcc + Verilator + the actual documented `make verilator_check_all` invocation, not just standalone equivalents) and found/fixed five pre-existing, unrelated bugs this surfaced: (1) `sw/ball_bounce.c`'s `STATUS_READ_PRELOOP` path never produces a detectable ctrl-port read (worked around by using the already-reliable `STATUS_READ_ONCE` path instead); (2) ~46 lines of orphaned "16x16 composite ball" code unconditionally overwrote sprite tiles 2-5 with garbage in every sprite-mode ROM ever built from this file, old and new (removed — confirmed via `git show HEAD` that this predates the accuracy work above); (3) SDCC 4.0.0 generates an unbalanced push/pop sequence for two consecutive 4-argument calls to `vdp_set_sprite_palette_rgb()` where the r/g arguments are both zero, leaking 2 stack bytes and corrupting a subsequent CRAM write (the two affected calls now bypass the helper and call `vdp_set_cram()` directly with precomputed values); (4) the pip-installed Verilator wrapper script reads its own `$ENV{VERILATOR_BIN}` to pick a binary variant by basename relative to its own directory, which collided with this Makefile's like-named `VERILATOR_BIN` override — since that variable is set on the `make` command line, Make auto-exported it into the wrapper's own subprocess environment as a full path pointing back at itself, so the wrapper's internal `--get-supported` self-probe recursed into its own re-entrancy guard and aborted every target (fixed with a targeted `unexport VERILATOR_BIN` so the value stays usable for `$(VERILATOR)` without leaking into the child environment); (5) fixing bug (2) above left sprite tile 4 (the odd-numbered sprite slot's pattern, used by every sprite test regardless of the newer `SPRITE_SOLID_TILES` knob) completely blank whenever `SPRITE_SOLID_TILES` wasn't set, since the dead code being removed had been the only thing incidentally putting opaque pixels there — this silently broke `verilator_check_sprite_col`'s collision detection (the second sprite was fully transparent, so it could never collide with the first) once the dead code was gone (fixed by giving tile 4 a real default pattern, reusing tile 2's shape, in the `SPRITE_SOLID_TILES == 0` case). Bugs (1)-(3) were invisible to the pre-existing motion/status-only checks; bugs (4)-(5) were invisible to every *individual* `verilator_check_*` target run standalone and only surfaced once the full, real `make verilator_check_all` command ran end-to-end — which is why both fixes were treated as release-blocking rather than optional polish. Also documented in the Makefile: this environment's Verilator/toolchain needed override variables (`VERILATOR_BIN`/`VERILATOR_CXX`/`VERILATOR_COMPILER`/`VERILATOR_MAKEFLAGS_EXTRA`, see Quick Start) because the pinned system Verilator predates `--binary` support and a `VERILATOR` variable-name collision with `inc/tools.mk` silently defeated the project's own `clang++` forcing. |
| 2026-07-03 | 92dddfbe | Closure | RAM-wrapper-based staged VRAM/SAT fetch restoration to preserve synthesis closure while restoring renderer behavior. |
| 2026-07-03 | d870c948 | Docs | Added SMS bring-up revision history and phase tracking to the README. |
| 2026-07-04 | 74ebd525 | Status | Wired sprite overflow/collision status from the renderer into the VDP status register path and kept SMS synthesis passing. |
| 2026-07-04 | 74ebd525 | Sprite Accuracy | Expanded sprite fetch/collision logic from slot0-only behavior toward multi-sprite, non-zero-pixel-based collision detection while preserving `make synth` closure. |
| 2026-07-04 | 7494fa8d | Fit Closure | Reworked SMS VRAM implementation and trimmed sprite-path complexity so `make bit` succeeds on EP4CE6 with Quartus fit and assembler passing. |
| 2026-10-13 | 37f72ad5 | Syntax Fix | Removed stray text (`plea`) left after the `w_mix` assignment in `sms_psg.sv` by `d9470bef`. It was a syntax error in every tool; `make sim` passes again, and the unit completes `xilinx_synth` and `altera_synth`. |
| 2026-11-01 | (pending) | ASIC Preparation | `sms_psg.sv`: the tone generators' reset test is the outer `if` around the per-channel loops instead of an `if` inside each loop, so yosys-slang sees the usual asynchronous-reset flip-flop and `make librelane_prepare` passes. A lockstep run against the previous RTL gave 0 output mismatches over 31,454 register writes. Part of VER-018. |
