# TurboGrafx-16 / PC Engine FPGA Target

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

**Platforms:** no board image matches the current RTL (`HW-025`). The
Digilent Cmod A7-35T has a wrapper in `iadtm_fpga/xilinx/cmod_a7_xc7a35t/tg16`
and builds with `make TARGET=tg16 bit` from `iadtm_fpga/xilinx/cmod_a7_xc7a35t`;
no result of that build is recorded. There is no EP4CE6 project: it was deleted
in `25e40b63` (2026-09-07). The installed Basys 2 (XC3S100E) has no console
targets (`VER-003`). See the [console status](../CATEGORY.md#console-status).

![TurboGrafx-16 on FPGA - Top-Level Block Diagram](doc/tg16_fpga_top.svg)

*Top-level block diagram of `tg16` (this diagram predates the renderer-driven video wiring described below and still shows the earlier diagnostic-RGB path; see [Revision History](#revision-history)). Source: [`doc/tg16_fpga_top.svg`](doc/tg16_fpga_top.svg).*

This document defines a staged top-level architecture for a PC Engine / TurboGrafx-16 target using existing IADTM IP first, then adding TG16-specific control, video, audio, and cartridge behavior.

The deleted Quartus project targeted the RZRD Altera Cyclone IV board
(`EP4CE6E22C8N`) with the VGA 2.0 / microSD module installed on P2. The
`trozodejamon/ep4ce6CoreBoard` repository is the third-party pinout source, not
the board's product name.
The P2 mapping is Rev A and remains unverified against this specific unit; see
[`P2_VGA_SD_Module_Pinout.md`](../../../../iadtm_fpga/altera/cyclone_iv/rzrd_ep4ce6/doc/P2_VGA_SD_Module_Pinout.md) before
first power-up. The top drives the module's RGB565 ladder; the microSD pins are
wired for SPI and parked idle until a HuCard loader is integrated.

The Cmod A7 wrapper is built from `iadtm_fpga/xilinx/cmod_a7_xc7a35t` with
`make TARGET=tg16 bit`. The Basys 2 wrapper and the board Makefile with the
EP4CE6 Quartus flow were deleted in `25e40b63`. This unit's Makefile runs the
Verilator benches.

## Basys 2 Implementation Results (Historical)

These results are for an earlier revision, before the renderer pipeline
(`8817fab6`). The ISE flow and the Basys 2 wrapper are no longer in the tree.
On 2026-10-31 the current RTL stopped in XST 14.7 (`VER-003`).

Native Xilinx ISE 14.7 implementation for `XC3S250E-4CPG132`:

| Resource | Used | Available | Utilization |
| --- | ---: | ---: | ---: |
| Slice flip-flops | 821 | 4,896 | 16% |
| 4-input LUTs used as logic | 3,623 | 4,896 | 73% |
| Total 4-input LUTs | 3,802 | 4,896 | 77% |
| Occupied slices | 2,083 | 2,448 | 85% |
| RAMB16 blocks | 6 | 12 | 50% |
| Bonded I/Os | 31 | 92 | 33% |

| Clock domain | Constraint | Minimum period | Maximum frequency | Result |
| --- | ---: | ---: | ---: | --- |
| Board/VGA clock | 20.000 ns | 11.423 ns | 87.542 MHz | Met |
| TG16 master clock | 46.667 ns | 46.504 ns | 21.504 MHz | Met |

TRCE reports zero timing errors and all timing constraints met.

## Goals

1. Build a compile-clean HuC6280 top-level wrapper for EP4CE6.
2. Reuse existing CPU, memory, and display IP where possible.
3. Keep timing and interfaces deterministic enough for incremental bring-up.
4. Validate each subsystem with a directed gate before board integration.
5. Preserve a reproducible Quartus fit, SOF, and TimeQuest flow.

## Quick Start

The earlier Quick Start ran `make verilator_sim`, `make tg16_gate_o`,
`make tg16_gate_p_preflight`, `make verilator_sim_cart`, `make tg16_rom_hex`,
`make verilator_sim_cart_rom` and `make bit` from
`iadtm_fpga/xilinx/basys2_xc3s250e/tg16`. That directory and its Makefile were
deleted in `25e40b63`, and none of these targets exists now.

This unit's Makefile runs every bench, or one bench with `TOPS`. Activate the
host compiler toolset used by Verilator, then run from this directory:

```bash
source /opt/rh/gcc-toolset-15/enable
unset VERILATOR_ROOT
cd iadtm_ip/units/consoles/tg16
make verilator_all
make verilator_all TOPS=tg16_vdc
```

Build the Cmod A7 bitstream (no result is recorded):

```bash
cd iadtm_fpga/xilinx/cmod_a7_xc7a35t
make TARGET=tg16 bit
```

## Reuse Inventory

### Existing IP we can use now

- HuC6280 CPU and support RTL: `iadtm_ip/units/cpu/huc_6280/hdl/`
- Memory primitive: `iadtm_ip/units/memory/simple_dual_port_memory/hdl/simple_dual_port_memory.sv`
- Dual-clock palette primitive: `iadtm_ip/units/memory/true_dual_port_memory/hdl/true_dual_port_memory.sv`
- VGA timing: `iadtm_ip/units/display/vga/hdl/vga_syn_counters.sv`
- Shared FPGA tooling: `iadtm_fpga/inc/tools.mk`

### Implemented TG16-specific modules

- `tg16_system.sv`: HuC6280 integration, 21-bit physical decode, boot ROM, mirrored WRAM, qualified VDC/VCE peripheral bus, internal peripheral windows, and simulation cartridge selection.
- `tg16_controller_port.sv`: SEL/CLR protocol model for two-button, six-button, and multitap modes.
- `tg16_vdc.sv`: HuC6270-style registers, a real 64 KiB VRAM (`true_dual_port_memory`, CPU port + a second raster-side read port on the pixel clock), raster state, IRQ, SATB DMA, VRAM DMA, and BXR/BYR/MWR scroll/map-size registers.
- `tg16_bg_renderer.sv` / `tg16_sprite_renderer.sv`: pure combinational address-generator + pixel-decoder blocks (own no storage) driven by `tg16_raster_engine`; BAT/pattern background rendering with scroll and transparency, SAT parsing with size/flip selection, palette/priority, and collision.
- `tg16_raster_engine.sv`: pixel-clock-domain scanline compose sequencer. Once per world line, evaluates the 64-entry SAT, fetches/decodes up to 16 hit sprites, walks all 40 background tile columns against the shared VRAM, and composes the result into the line buffer.
- `tg16_line_buffer.sv`: double-buffered scanline store decoupling the compose engine (writes the next world line) from VGA scanout (reads the current one).
- `tg16_vce.sv`: dual-clock M9K-backed 512x9-bit GRB palette, CTA/data-port semantics, dot-clock enables, blanking, and VGA-ready RGB expansion.
- `tg16_board_io.sv`: controller protocol and VDC-facing raster/vblank strobes (the former diagnostic pixel generator is gone; pixel data now comes from the renderer pipeline above).
- `tg16.sv`: board-independent top -- clock/reset, CPU-connected VDC/VCE, the renderer pipeline, synchronized board/master crossings, VGA output, PSG PWM audio, and an optional technology-neutral external cartridge bus. No FPGA-target conditionals gate the renderer path; it is the same design on every target.
- `sw/tg16_tools/tg16_rom_to_hex.py`: raw `.pce` to linear `$readmemh` conversion with manifest and SHA-256.

### Remaining TG16-specific modules

- Hardware-qualified PSG analog output and controller connector behavior.
- Hardware-qualified HuCard physical adapter or external storage loader; the core now exposes an optional external cartridge address/data/control/ready bus, but no SD-card loader owns it yet.
- Physical/electrical validation of the renderer-driven video path (see [Open Items](#open-items) below) -- it is simulation-proven but has not yet been synthesized or run on a board with the real VRAM/renderer sizing.

## Top Module

- Module: `tg16`
- File: `hdl/tg16.sv`
- Board interface: the same pin-list style used by the EP4CE6 NES and SMS tops.
- Per-board Quartus/Vivado projects live under the board-specific directories in `iadtm_fpga/` (see [Directory Layout](#directory-layout)); this unit is the board-independent core.

The board-independent core integrates the CPU-connected VDC/VCE register path, the full renderer-driven video pipeline (shared VRAM -> raster engine -> line buffer -> VCE), controller protocol, VDC raster IRQ, and PSG PWM audio -- the same design on every target, with no FPGA-specific gating.

```mermaid
flowchart LR
    CLK[Board clock/reset] --> PLL[Clock generation]
    PLL --> CPU[HuC6280]
    CPU --> SYS[tg16_system]
    SYS --> ROM[8 KB boot ROM]
    SYS --> WRAM[8 KB mirrored WRAM]
    SYS -. simulation .-> CART[HuCard image]
    KEYS[Board keys] --> PAD[tg16_controller_port]
    PAD --> CPU
    CPU --> VDC[tg16_vdc: registers + 64 KiB VRAM]
    VDC --> CPU
    VDC -- raster read port --> RASTER[tg16_raster_engine]
    RASTER --> LINEBUF[tg16_line_buffer]
    LINEBUF --> VCE[tg16_vce]
    VCE --> VGA[VGA pins]
    CPU --> PWM[PSG PWM audio]
    CPU --> DBG[LEDs / seven-segment]
```

## Clocking Strategy

The baseline uses two clock domains:

- `i_clk`: 50 MHz board and VGA timing domain.
- `w_master_clk`: 21.4772727 MHz from an exact 189/440 Cyclone IV PLL ratio.
- HuC6280 logic runs from `w_master_clk`.
- CPU state advances at master/12 in CSL mode and master/3 in CSH mode.
- Boot ROM and WRAM use the inverted master-clock edge for registered reads, preserving CPU bus phase while inferring embedded memory.
- Reset release is synchronized after PLL lock.

Gate D is closed by `tg16_clocking_tb`, which checks both CPU speed modes and registered-memory phasing, plus Quartus synthesis of the exact PLL ratio.

## TG16 CPU Physical Memory Map Contract

| Physical Region | Function |
| --- | --- |
| `$00000-$01FFF` | 8 KB boot ROM |
| `$1F0000-$1F7FFF` | Four physical-bank aliases of one 8 KB WRAM |
| `$1FE800-$1FEBFF` | Internal HuC6280 PSG window |
| `$1FEC00-$1FEFFF` | Internal HuC6280 timer window |
| `$1FF000-$1FF3FF` | Internal HuC6280 GPIO window |
| Other regions | Unmapped reads return `$EA` |

All MPRs reset to `$00`, so the logical reset vector at `$FFFE-$FFFF` resolves to physical `$01FFE-$01FFF`. Software then uses TAM instructions to establish logical-to-physical mapping.

### HuCard decode (simulation path)

- `CARTRIDGE_ENABLE=0`: bank `$00` selects the bundled boot ROM.
- `CARTRIDGE_ENABLE=1`: the linear HuCard image supplies cartridge reads while WRAM and internal `$1FE000-$1FFFFF` retain priority.
- The converter supports linear images up to the 2 MB model depth.
- Mapper quirks, split images, and hardware loading remain open.

## VDC/VGA Integration Plan

### Phase 1 (smoke video) - complete

- `vga_syn_counters` drives stable 640x480 hsync/vsync.
- VGA and board pin assignments passed Quartus fit on the EP4CE6 for the 2026-08-05 diagnostic-scene design. That project was deleted in `25e40b63` (`HW-025`). No Vivado/Cmod A7 result is recorded; see [Open Items](#open-items).

### Phase 2 (VDC register, timing, and DMA) - board-integrated

- HuC6270-style register/VRAM behavior is implemented in `tg16_vdc.sv`, backed by a real 64 KiB `true_dual_port_memory` VRAM (CPU port + raster-side read port).
- Raster/vblank IRQ, SATB DMA, and VRAM DMA have directed regressions.
- Connected to the HuC6280 board-top bus in `tg16.sv`.

### Phase 3 (background and sprite renderers) - board-integrated

- BAT/pattern background semantics pass `tg16_bg_renderer_tb`.
- SAT, flip, size, priority, collision, and overflow semantics pass `tg16_sprite_renderer_tb`.
- `tg16_raster_engine.sv` drives both renderers from the shared VRAM once per world line and composes their output into `tg16_line_buffer.sv`; `tg16_integrated_demo_tb.sv` proves this end-to-end through real CPU-style VDC register writes (not synthetic pokes into renderer internals).

### Remaining video work

- Physical/synthesis validation: the renderer pipeline has not yet been run through Quartus or Vivado with its real sizing (full 64 KiB VRAM + raster engine + line buffer), so board fit and timing are currently unknown -- see [Open Items](#open-items).
- Add deterministic full-frame comparison beyond the current column-level checks in `tg16_raster_engine_tb.sv` / `tg16_integrated_demo_tb.sv`.

## TG16 Verification Status

Gates A-O pass in simulation, including the renderer pipeline now wired end-to-end. The Gate N and O benches (`tg16_hucard_compat` and `tg16_trace_parity`) pass again since 2026-11-27 (see [Revision History](#revision-history)). Gate P's automated preflight (SOF, fit, TimeQuest) predates the renderer pipeline, and its EP4CE6 project was deleted (`HW-025`); see [Open Items](#open-items). A gate is complete only when its required evidence exists.

### Coverage summary

| Gate | Scope | Status |
| --- | --- | --- |
| A | Reset, ROM, TAM, WRAM, timer/GPIO, VGA, Quartus | Complete |
| B | Exact `$F8-$FB` WRAM aliases and `$FC` boundary | Complete |
| C | HuCard conversion, metadata, vectors, and simulation | Complete |
| D | Exact clock, CPU speed modes, bus phasing, constraints | Complete |
| E | Two/six-button and multitap controller protocol | Complete |
| F | VDC registers, VRAM buffering, status, and IRQ1 | Complete |
| G | Raster/vblank, SATB DMA, VRAM DMA, interrupt edges | Complete |
| H | BAT/pattern background rendering | Complete |
| I | SAT sprite rendering, collision, and overflow | Complete |
| J | VCE, palette, dot clocks, and VGA conversion | Complete |
| K | Six-channel PSG wavetable, DDA, stereo balance, noise, and LFO | Complete |
| L | Interrupt priority, open bus, wait states, bus quirks | Complete |
| M | Deterministic tile, sprite, scroll, VCE, controller, raster IRQ, and PSG demo, driven end-to-end through real CPU-style VDC register writes | Complete |
| N | Repeatable HuCard compatibility suite | Complete |
| O | 512-fetch CPU/system architectural trace parity | Complete |
| P | Physical-board sign-off | Preflight recorded for the 2026-08-05 design only; its project was deleted (`HW-025`); hardware pending |

### Main verification targets

These targets were defined in the deleted board Makefile
(`iadtm_fpga/xilinx/basys2_xc3s250e/tg16`, removed in `25e40b63`). None of them
exists now. This unit's `make verilator_all` runs the benches; `make help`
lists them.

```bash
make verilator_sim
make verilator_sim_clocking
make verilator_sim_wram_mirror
make verilator_sim_cart
make verilator_sim_controller
make verilator_sim_vdc
make verilator_sim_vdc_timing_dma
make verilator_sim_bg_renderer
make verilator_sim_sprite_renderer
make verilator_sim_vce
make verilator_sim_psg
make verilator_sim_cpu_interrupts
make verilator_sim_bus_control
make verilator_sim_integrated_demo
make verilator_sim_hucard_compat
make verilator_sim_external_cart
make test_tg16_rom_converter
make verilator_sim_trace_parity
make verilator_sim_board_top
make tg16_gate_o
make tg16_gate_p_preflight
```

The August 31, 2026 renderer-pipeline run replaced the diagnostic-scene video path with the real shared-VRAM renderer (see [Revision History](#revision-history)) and passed the full Verilator regression (16/18 testbenches; the 2 pre-existing failures are unrelated -- confirmed via `git stash` against the unmodified tree). This run did not include a Quartus or Vivado pass: the fit/timing numbers below predate the renderer pipeline and no longer describe the current design, which carries a full 64 KiB VRAM and the raster engine/line buffer instead of the old diagnostic scene. A fresh synthesis pass against at least one real target is an open item (see [Open Items](#open-items)).

### Verification artifacts

- SOF and Quartus reports: none. `syn/fpga_top.sof` and `syn/fpga_top.{map,fit,asm,sta}.rpt` were in the board directory deleted in `25e40b63`.
- Frozen trace: `hvl/reference/huc6280_system_smoke.trace`
- Trace SHA-256: `7526b72df07a72987e653d9e31a7ac7139d17dba251c5c6fa2947c2d9e4536b9`
- Converted HuCard: `sw/out/tg16_rom.hex`
- HuCard manifest: `sw/out/tg16_rom_manifest.txt`
- Simulators: generated under `obj_dir_tg16*`

### Notes on simulation scope

- Gate M proves deterministic composition across controller, VDC, renderers, VCE, and PSG interfaces, driven end-to-end through real CPU-style VDC register writes rather than synthetic pokes into renderer internals.
- `verilator_sim_video_bus` proves the `$1FE000-$1FE7FF` VDC/VCE decode and one qualified write per CPU bus cycle.
- Board-top simulation proves the full renderer pipeline (shared VRAM, raster engine, line buffer), VCE RGB, PSG PWM, controller, CPU-connected VDC/VCE, and VDC IRQ paths; electrical quality and post-synthesis fit/timing still require a fresh synthesis pass plus Gate P hardware evidence.
- Gate N covers source-built low/high bank access, internal aperture priority, deterministic conversion, padding, truncation, and size rejection; it is not a commercial-ROM claim.
- VGA and PWM audio are asynchronous observed outputs, consistent with the neighboring console SDCs; both internal clock domains and synchronized crossings are constrained.

## Bring-Up Phases and Deliverables

### P0: HuC6280 baseline and board wrapper - complete

- Baseline top/system RTL, reset-vector execution, TAM remap, WRAM, timer/GPIO.
- VGA diagnostic pattern, debug outputs, Quartus fit, SOF, and timing.

### P1: Physical memory map and HuCard flow - complete

- One M9K-backed 8 KB WRAM mirrored across `$F8-$FB`.
- Deterministic `.pce` conversion, manifest, and cartridge smoke.
- Registered ROM/WRAM preserved EP4CE6 fit closure in the 2026-08-05 fit (that project has since been deleted).

### P2: Controller and VDC register path - board-integrated

- Two/six-button and multitap protocol.
- CPU-visible VDC/VCE register windows, qualified bus writes, VDC status, and IRQ1.
- The board design carries the VDC's real 64 KiB VRAM; the earlier 16-word register-path-only placeholder is gone.

### P3: VDC timing, DMA, background, and sprites - directed-test complete

- Raster/vblank, SATB DMA, VRAM DMA, BAT/pattern backgrounds, and SAT sprites.
- Collision, priority, flip, size, transparency, and overflow coverage.

### P4: Integrated console video and audio - simulation complete, board fit pending

- VCE palette/dot-clock/RGB and complete PSG sample generation are directed-test complete.
- Gate M proves a deterministic sprite-over-background scene, horizontal scroll, VCE RGB lookup, six-button sampling, raster IRQ/clear, and nonzero stereo PSG output, driven end-to-end through real CPU-style VDC register writes.
- The board design routes CPU VDC/VCE accesses, the full renderer pipeline (shared VRAM -> raster engine -> line buffer -> VCE), controller protocol, VDC raster IRQ, and PSG PWM through the same design on every target.
- Open: a fresh Quartus/Vivado synthesis pass against the current (larger) design, and physical observation.

## Directory Layout

This unit (`iadtm_ip/units/consoles/tg16`) holds the board-independent TG16 core:

- `hdl/`: top, system, controller, VDC, background, sprite, and VCE RTL.
- `hvl/`: system, clocking, bus control, WRAM, cartridge, controller, VDC, DMA, background, sprite, VCE, and PSG testbenches.
- `sw/`: smoke images, HuCard tools, and generated `out/` artifacts.
- `doc/`: top-level PNG and editable SVG.

Board directory (`iadtm_fpga/xilinx/cmod_a7_xc7a35t/tg16`, see its
[README](../../../../iadtm_fpga/xilinx/cmod_a7_xc7a35t/tg16/README.md)):

- `hdl/cmod_a7_top.sv` — Cmod A7 pin-level top wrapper around `tg16`
- The constraints (`cmod_a7.xdc`), Vivado scripts (`tcl/`) and `Makefile` are
  in the parent directory, `iadtm_fpga/xilinx/cmod_a7_xc7a35t`.

The Basys 2 / EP4CE6 board directory (`hdl/basys2_top.sv`, the Quartus
project, reports and SOF, and its Makefile) was deleted in `25e40b63`.

## Software Setup

The checked-in `sw/huc6280_system_smoke.hex` and `sw/huc6280_wram_mirror.hex` need no cross-compiler. For a HuCard image, the converter is `sw/tg16_tools/tg16_rom_to_hex.py`. The `make tg16_rom_hex TG16_ROM=/path/to/game.pce` target that ran it was in the deleted board Makefile and no longer exists. The converter writes `sw/out/tg16_rom.hex` and `sw/out/tg16_rom_manifest.txt`. Keep sparse vector bytes in explicit blocks such as `@1FFA`, and retain a trailing newline for `$readmemh`. Commercial ROMs are not included.

## Verification Strategy

1. Unit: controller, VDC, renderers, VCE palette/timing, and PSG audio checks.
2. Top simulation: reset vector, clock modes, bus stalls, interrupts, ROM, WRAM, timer, GPIO, and cartridge selection.
3. FPGA smoke: PLL/reset, activity, VGA, M9K inference, fit, SOF, and TimeQuest.
4. Hardware sign-off: program the recorded SOF and complete `doc/GATE_P_HARDWARE_SIGNOFF.md`.

## Risks and Mitigations

- Unknown board fit: the renderer pipeline (full 64 KiB VRAM, raster engine, line buffer) has not yet been run through Quartus or Vivado. It was deliberately designed technology/size-agnostically (the same `true_dual_port_memory` abstraction already used elsewhere in this unit, no FPGA-vendor-specific logic outside clock generation) rather than sized to a specific device's known-tight budget, but actual fit/timing on any given target is unverified until that synthesis pass runs.
- Real-time compose budget: the raster engine must finish composing one world line's worth of tiles/sprites within that line's display time. This was verified analytically and in simulation against this project's actual clock ratios (not assumed), but a synthesis timing pass is still needed to confirm it holds after place-and-route.
- Clock/bus phase: close Gate D before relying on cycle-level VDC or IRQ behavior.
- Simulation versus board integration: Gate M closes deterministic subsystem composition, not physical routing.
- Compatibility: use source-built demos and licensed/public tests; never commit commercial ROMs.
- Physical evidence: Gate P remains blocked when `jtagconfig` reports no attached hardware.

## Immediate Next Actions

1. Build the current renderer-driven design on a board: `make TARGET=tg16 bit` for the Cmod A7, or a new EP4CE6 project, since none exists (`HW-025`).
2. Attach a board and program the freshly-built SOF.
3. Complete VGA, audio, key/controller, reset, and long-run observations in `doc/GATE_P_HARDWARE_SIGNOFF.md`.
4. Record the cable/device identity and sign-off result, then change Gate P to Complete.

This spec is implementation-first: it defines concrete module boundaries and phase exits without treating isolated module regressions as a finished console core.

### Implementation Status

**Implemented and build-proven:**

- HuC6280 baseline, ROM execution, MPR remap, WRAM, timer, and GPIO.
- Embedded-memory boot ROM and mirrored WRAM.
- HuCard conversion and cartridge simulation.
- Controller, VDC, background, and sprite directed tests.
- Exact master clock with CSL/CSH cadence and registered-memory phase checks.
- VCE 512-color palette, register increment, dot-clock, RGB, and blanking behavior.
- Six-channel PSG wavetable/DDA, signed stereo balance, channel 4/5 noise, and channel 0/1 LFO behavior.
- Interrupt priority/masks plus external RDY and NMI retention through the TG16 wrapper.
- Gate M deterministic integration of sprite/background composition, scroll, VCE color, controller input, raster IRQ, and stereo PSG output, driven end-to-end through real CPU-style VDC register writes.
- Gate N source-built HuCard bank/decode matrix and deterministic converter regression.
- Optional technology-neutral external cartridge bus on `tg16_system.sv` / `tg16.sv`, including address, chip-select, read/write strobes, write data, read data, and ready handshake. `tg16_external_cart_tb.sv` exercises the existing HuCard compatibility image through that bus.
- Gate O frozen 512-fetch architectural trace parity.
- Full renderer-driven video pipeline (shared VRAM, raster engine, line buffer) wired into the board top and Verilator-proven.

**Superseded by the renderer-pipeline work (August 31, 2026) -- predate the current design:**

- The Gate P board path's SOF, Quartus map/fit/asm/sta reports, and 3.859 ns/0.186 ns/zero-TNS timing numbers were measured against the diagnostic-scene design. They no longer describe the current RTL (real 64 KiB VRAM, raster engine, line buffer replace the diagnostic scene) and must be re-measured; see [Open Items](#open-items).

**Closed via directed and integrated simulation, not board-top integration:**

- Controller protocol.
- VDC register, VRAM, raster, interrupt, and DMA behavior.
- Background and sprite semantics.
- Cross-subsystem video, input, raster IRQ, and audio demo behavior.
- Linear HuCard access, including the internal simulation-ROM path and the optional external cartridge bus hook.

**Not yet production-accurate or physically signed off:**

- Quartus/Vivado synthesis, fit, and timing closure against the current renderer-driven design (not yet attempted; see [Open Items](#open-items)).
- SD-card/external-storage loader or physical HuCard adapter that drives the external cartridge bus in a deployed system.
- Broad commercial HuCard compatibility beyond the source-built Gate N matrix.
- Physical board behavior under real workloads.

## Open Items

The TG16 path is a validated subsystem bring-up implementation, not yet a production-accurate, physically-qualified console core. Renderer-driven video is now real (CPU-authored BAT/pattern/SAT data renders through the actual VDC VRAM and VCE, not a synthetic scene) and Verilator-proven, but has not been synthesized or run on a board.

1. Build the current renderer-driven design on a board and record fit/timing (`HW-025`). The Cmod A7 has `make TARGET=tg16 bit` with no recorded result; there is no EP4CE6 project. The last recorded numbers describe the pre-renderer diagnostic-scene design and no longer apply.
2. Qualify the connected PSG PWM output electrically on hardware.
3. Close remaining timer/VDC interaction and bus quirks during board integration.
4. Add deterministic full-frame/audio artifact capture to the integrated demo, beyond the current column-level checks.
5. Expand the source-built compatibility and reference-trace suites.
6. Add an SD-card loader or physical HuCard adapter around the external cartridge bus.
7. Add external I/O constraints and complete physical-board sign-off (`doc/GATE_P_HARDWARE_SIGNOFF.md`).

### Practical Assessment

- Current: Gates A-M are reproducibly closed in simulation; the Gate N and O benches fail (`VER-023`). Gates A-M include the renderer pipeline, now wired end-to-end. The core also exposes an optional external cartridge bus, so the main HuCard RTL hook no longer requires targeting a specific FPGA or storage technology.
- Validation note: `tg16_external_cart_tb.sv` runs under `make verilator_all` and passes (`external bus banks=01,FE vdc=FF wram=F8`, Verilator 5.052, 2026-10-28). Two benches fail: `tg16_hucard_compat` (`bank $FF VDC aperture was not isolated from cartridge: 00`) and `tg16_trace_parity` (`trace mismatch[24]` against `hvl/reference/huc6280_system_smoke.trace`); both are tracked as `VER-023`.
- Missing: a synthesis pass against the current design, attached-board evidence, an SD/physical HuCard loader around the external bus, broad compatibility, and production electrical qualification.

## Revision History

| Date | Commit | Phase | Summary |
| --- | --- | --- | --- |
| 2026-08-02 | `3005ccc3` | P0 | Initial HuC6280 EP4CE6 baseline, smoke test, VGA diagnostics, fit, SOF, and timing. |
| 2026-08-04 | `e3f2e4ae` | P1 | HuCard conversion, cartridge simulation, WRAM/debug regressions, and gate stabilization. |
| 2026-08-05 | `e7552514` | Gates D-M | Added exact master/CPU clocking, VCE palette and dot clocks, complete PSG audio behavior, external wait/interrupt controls, and deterministic integrated regression through Gate M. |
| 2026-08-05 | `930f38d6` | Gates N-O / P preflight | Added HuCard compatibility, frozen trace parity, fitted board video/audio/input/IRQ paths, CDC constraints, SOF, and positive TimeQuest closure. |
| 2026-08-31 | `8817fab6` | Renderer pipeline | Replaced the diagnostic pixel scene with real renderer-driven video: `tg16_vdc.sv`'s VRAM is now a real 64 KiB dual-port memory (was a 16-word placeholder) with a new pixel-domain raster read port and BXR/BYR/MWR scroll/map-size registers; `tg16_bg_renderer.sv`/`tg16_sprite_renderer.sv` rewritten as stateless decode blocks (no private memory); added `tg16_raster_engine.sv` (scanline compose sequencer) and `tg16_line_buffer.sv` (double-buffered scanout); wired into `tg16.sv`/`tg16_board_io.sv` with no FPGA-target conditionals. Not yet synthesized against a real target -- see [Open Items](#open-items). |
| 2026-10-13 | `37f72ad5` | FPGA synthesis | `tg16_sprite_renderer.sv`: the slot loop index is now local to the loop. As a module-scope variable assigned only under `i_enable` it inferred a latch, which Quartus rejects in `always_comb`. No functional change; `make sim` passes. With the same commit's `huc_6280_psg` fix the unit completes `xilinx_synth` and `altera_synth`. |
| 2026-10-28 | _pending_ | Verification | `tg16_external_cart_tb.sv` loads its image by the same unit-relative path as the other benches (it used a repository-root path, so `$readmemh` found nothing when the bench ran from the unit directory) and expects the image's reset vector `$E000` (it compared byte `$1FFF` with `$00`). It now passes; `make verilator_all` also reports every failing bench (BUG-021). |
| 2026-11-01 | _pending_ | ASIC preparation | `make librelane_prepare` elaborates `tg16_system` (`LIBRELANE_TOP`), since the board top `tg16` instantiates Altera's `altpll`, with `--best-effort-hierarchy` because yosys-slang cannot inline the `t_dat` inout connection (yosys-slang issue #143). Part of VER-018. |
| 2026-11-27 | `f3a40c58` | Gates N-O | `tg16_hucard_compat` and `tg16_trace_parity` pass again; both benches predated RTL that is right. The HuCard bench left `i_video_rdat` unconnected, so its bank `$FF` read (the VDC page, decoded onto the video bus since the bench was written) saw `$00` instead of the old open-bus `$EA`; it now drives the bus with `$EA`, so the check still tells a video-bus read from a cartridge leak (`$99`). The frozen trace had been generated by an older core whose `TAM` corrupted Y, S and P (`1F`/`FF`/`FF` from fetch 24 on); the address and opcode streams of all 512 fetches match the current core, so `hvl/reference/huc6280_system_smoke.trace` is regenerated from it. All 20 `verilator_all` benches pass (`VER-023`). |
