# EP4CE6 TurboGrafx-16 / PC Engine Top-Level Spec

![TurboGrafx-16 on FPGA - Top-Level Block Diagram](doc/tg16_fpga_top.png)

*Top-level block diagram of `tg16_fpga_top` on the Cyclone IV EP4CE6. The current board-integrated path contains the HuC6280 baseline system, M9K-backed boot ROM and mirrored WRAM, debug outputs, and a temporary VGA diagnostic pattern. Gate M composes controller, VDC, background, sprite, VCE, and PSG behavior in deterministic simulation; these paths still await board-top integration. Board I/O is annotated with its actual pin assignments from `syn/fpga_top.qsf`. Source: [`doc/tg16_fpga_top.svg`](doc/tg16_fpga_top.svg).*

This document defines a staged top-level architecture for a PC Engine / TurboGrafx-16 target using existing IADTM IP first, then adding TG16-specific control, video, audio, and cartridge behavior.

Target board and style match the existing Cyclone IV EP4CE6 console flows:

- `iadtm_fpga/altera/cyclone_iv_ep4ce6_nes`
- `iadtm_fpga/altera/cyclone_iv_ep4ce6_sms`

## Goals

1. Build a compile-clean HuC6280 top-level wrapper for EP4CE6.
2. Reuse existing CPU, memory, and display IP where possible.
3. Keep timing and interfaces deterministic enough for incremental bring-up.
4. Validate each subsystem with a directed gate before board integration.
5. Preserve a reproducible Quartus fit, SOF, and TimeQuest flow.

## Quick Start

Activate the host compiler toolset used by Verilator, then run from this directory:

```bash
source /opt/rh/gcc-toolset-15/enable
unset VERILATOR_ROOT
cd iadtm_fpga/altera/cyclone_iv_ep4ce6_tg16
make verilator_sim
make tg16_gate_m
make verilator_sim_cart
make bit
```

Convert and run an external HuCard image with:

```bash
make tg16_rom_hex TG16_ROM=/path/to/game.pce
make verilator_sim_cart_rom
```

Override the Quartus installation when needed:

```bash
make QUARTUS=/path/to/quartus/bin bit
```

## Reuse Inventory

### Existing IP we can use now

- HuC6280 CPU and support RTL: `iadtm_ip/units/cpu/huc_6280/hdl/`
- Memory primitive: `iadtm_ip/units/memory/simple_dual_port_memory/hdl/simple_dual_port_memory.sv`
- VGA timing: `iadtm_ip/units/display/vga/hdl/vga_syn_counters.sv`
- Shared FPGA tooling: `iadtm_fpga/inc/tools.mk`

### Implemented TG16-specific modules

- `tg16_system.sv`: HuC6280 integration, 21-bit physical decode, boot ROM, mirrored WRAM, internal peripheral windows, and simulation cartridge selection.
- `tg16_controller_port.sv`: SEL/CLR protocol model for two-button, six-button, and multitap modes.
- `tg16_vdc.sv`: HuC6270-style registers, 64 KB VRAM model, raster state, IRQ, SATB DMA, and VRAM DMA.
- `tg16_bg_renderer.sv`: BAT/pattern background rendering with scroll, dimensions, and transparency.
- `tg16_sprite_renderer.sv`: SAT parsing, size/flip selection, palette/priority, collision, and per-line overflow.
- `tg16_vce.sv`: 512x9-bit GRB palette, CTA/data-port semantics, dot-clock enables, blanking, and VGA-ready RGB expansion.
- `tg16_fpga_top.sv`: EP4CE6 clock/reset, baseline system, debug outputs, and temporary VGA diagnostic pattern.
- `sw/tg16_tools/tg16_rom_to_hex.py`: raw `.pce` to linear `$readmemh` conversion with manifest and SHA-256.

### Remaining TG16-specific modules

- Board-integrated VDC/VCE video pipeline.
- Board-integrated PSG output and external audio conversion.
- Board-level controller electrical interface and connector mapping.
- Hardware-qualified HuCard interface or external storage loader.

## Proposed Top Module

- Module: `tg16_fpga_top`
- File: `hdl/tg16_fpga_top.sv`
- Quartus project: `syn/fpga_top.qpf`
- Device: Cyclone IV E `EP4CE6E22C8`
- Board interface: the same pin-list style used by the EP4CE6 NES and SMS tops.

The module already exists as the baseline board wrapper. Its proposed final form extends that wrapper with the directed-test-proven controller and VDC subsystems, then adds VCE and audio integration.

```mermaid
flowchart LR
    CLK[50 MHz clock/reset] --> PLL[Master-clock PLL]
    PLL --> CPU[HuC6280]
    CPU --> SYS[tg16_system]
    SYS --> ROM[8 KB boot ROM]
    SYS --> WRAM[8 KB mirrored WRAM]
    SYS -. simulation .-> CART[HuCard image]
    PAD[tg16_controller_port] -. pending .-> CPU
    CPU -. pending .-> VDC[tg16_vdc]
    VDC -. pending .-> BG[tg16_bg_renderer]
    VDC -. pending .-> SPR[tg16_sprite_renderer]
    BG -. pending .-> VCE[HuC6260 VCE]
    SPR -. pending .-> VCE
    VCE -. planned RGB .-> VGA[VGA pins]
    CPU --> DBG[LEDs / seven-segment]
```

## Clocking Strategy

The baseline uses two clock domains:

- `i_clk`: 50 MHz board clock and temporary VGA timing domain.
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
- The board top emits a deterministic counter-based RGB pattern.
- VGA and board pin assignments pass Quartus fit.

### Phase 2 (VDC register, timing, and DMA) - directed-test complete

- HuC6270-style register/VRAM behavior is implemented in `tg16_vdc.sv`.
- Raster/vblank IRQ, SATB DMA, and VRAM DMA have directed regressions.
- The block is not yet connected to the HuC6280 board-top bus.

### Phase 3 (background and sprite renderers) - directed-test complete

- BAT/pattern background semantics pass `tg16_bg_renderer_tb`.
- SAT, flip, size, priority, collision, and overflow semantics pass `tg16_sprite_renderer_tb`.
- Full-frame capture through a VCE/VGA path remains required.

### Remaining video work

- Integrate controller, VDC, background, and sprite modules into `tg16_fpga_top`.
- Integrate the directed-test-proven VCE palette/dot-clock/RGB path with VDC pixel output.
- Add deterministic frame comparison.
- Re-run fit and TimeQuest after each integration step.

## TG16 Verification Status

Gates A-M are implemented. Gates N-P remain open. A gate is complete only when its directed simulation passes and the relevant FPGA path still passes Quartus analysis and synthesis.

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
| M | Deterministic tile, sprite, scroll, VCE, controller, raster IRQ, and PSG demo | Complete |
| N | Repeatable HuCard compatibility suite | Planned |
| O | Long-run CPU/system trace parity | Planned |
| P | Physical-board sign-off | Planned |

### Main verification targets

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
make tg16_gate_m
make bit
```

The August 5, 2026 validation run passed the focused and cumulative regressions through Gate M. Quartus reports 2,561 / 6,272 logic elements (41%), 65,536 / 276,480 memory bits (24%), 3.859 ns worst-corner setup slack, 0.186 ns worst-corner hold slack, and zero TNS.

### Verification artifacts

- SOF: `syn/fpga_top.sof`
- Reports: `syn/fpga_top.{map,fit,asm,sta}.rpt`
- Converted HuCard: `sw/out/tg16_rom.hex`
- HuCard manifest: `sw/out/tg16_rom_manifest.txt`
- Simulators: generated under `obj_dir_tg16*`

### Notes on simulation scope

- Gate M proves deterministic composition across controller, VDC, renderers, VCE, and PSG interfaces, not CPU-bus or board-top integration.
- VCE RGB conversion and PSG stereo output are simulation results; physical VGA/audio output remains an integration task.
- Cartridge simulation proves deterministic conversion and reads, not broad game compatibility.
- Internal timing is positive, but external output delays are not yet constrained.

## Bring-Up Phases and Deliverables

### P0: HuC6280 baseline and board wrapper - complete

- Baseline top/system RTL, reset-vector execution, TAM remap, WRAM, timer/GPIO.
- VGA diagnostic pattern, debug outputs, Quartus fit, SOF, and timing.

### P1: Physical memory map and HuCard flow - complete

- One M9K-backed 8 KB WRAM mirrored across `$F8-$FB`.
- Deterministic `.pce` conversion, manifest, and cartridge smoke.
- Registered ROM/WRAM preserve EP4CE6 fit closure.

### P2: Controller and VDC register path - directed-test complete

- Two/six-button and multitap protocol.
- VDC registers, VRAM buffering, status, and IRQ1.

### P3: VDC timing, DMA, background, and sprites - directed-test complete

- Raster/vblank, SATB DMA, VRAM DMA, BAT/pattern backgrounds, and SAT sprites.
- Collision, priority, flip, size, transparency, and overflow coverage.

### P4: Integrated console video and audio - simulation complete

- VCE palette/dot-clock/RGB and complete PSG sample generation are directed-test complete.
- Gate M proves a deterministic sprite-over-background scene, horizontal scroll, VCE RGB lookup, six-button sampling, raster IRQ/clear, and nonzero stereo PSG output.
- Board-top controller, VDC/VCE, and PSG routing remains open.

## Directory Layout

- `hdl/`: top, system, controller, VDC, background, sprite, and VCE RTL.
- `hvl/`: system, clocking, bus control, WRAM, cartridge, controller, VDC, DMA, background, sprite, VCE, and PSG testbenches.
- `sw/`: smoke images, HuCard tools, and generated `out/` artifacts.
- `syn/`: Quartus project, constraints, reports, and SOF.
- `doc/`: top-level PNG and editable SVG.

## Software Setup

The checked-in `sw/huc6280_system_smoke.hex` and `sw/huc6280_wram_mirror.hex` need no cross-compiler. For a HuCard image:

```bash
make tg16_rom_hex TG16_ROM=/path/to/game.pce
```

This writes `sw/out/tg16_rom.hex` and `sw/out/tg16_rom_manifest.txt`. Keep sparse vector bytes in explicit blocks such as `@1FFA`, and retain a trailing newline for `$readmemh`. Commercial ROMs are not included.

## Verification Strategy

1. Unit: controller, VDC, renderers, VCE palette/timing, and PSG audio checks.
2. Top simulation: reset vector, clock modes, bus stalls, interrupts, ROM, WRAM, timer, GPIO, and cartridge selection.
3. FPGA smoke: PLL/reset, activity, VGA, M9K inference, fit, SOF, and TimeQuest.
4. Hardware sign-off: controller electrical behavior, integrated video/audio, external timing, JTAG, voltage, and temperature.

## Risks and Mitigations

- EP4CE6 pressure: keep memory M9K-backed and run synthesis/fit after each integration.
- Clock/bus phase: close Gate D before relying on cycle-level VDC or IRQ behavior.
- Simulation versus board integration: Gate M closes deterministic subsystem composition, not physical routing.
- Compatibility: use source-built demos and licensed/public tests; never commit commercial ROMs.
- External timing: add board I/O delays before claiming complete timing closure.

## Immediate Next Actions

1. Establish the licensed/public HuCard compatibility suite for Gate N.
2. Establish long-run CPU/system reference traces for Gate O.
3. Route the proven controller, VDC/VCE, and PSG paths through the board top for Gate P.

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
- Gate M deterministic integration of sprite/background composition, scroll, VCE color, controller input, raster IRQ, and stereo PSG output.
- Full Quartus map/fit/asm/sta and SOF on `EP4CE6E22C8`.
- Positive internal timing: 3.859 ns setup, 0.186 ns hold, zero TNS.

**Closed via directed and integrated simulation, not board-top integration:**

- Controller protocol.
- VDC register, VRAM, raster, interrupt, and DMA behavior.
- Background and sprite semantics.
- Cross-subsystem video, input, raster IRQ, and audio demo behavior.
- Linear HuCard access.

**Not yet production-accurate:**

- Integrated VDC/VCE output and complete PSG audio.
- Broad HuCard compatibility and long-run trace parity.
- Physical EP4CE6 behavior under real workloads.

## Open Items for Production-Accurate FPGA

The TG16 path is a validated subsystem bring-up implementation, not yet a production-accurate console core. The FPGA image still displays a diagnostic pattern rather than VDC/VCE-rendered console video.

### Open Items

1. Integrate controller and VDC register paths and prove CPU-visible behavior.
2. Connect VCE palette/dot-clock/RGB output to the integrated VDC pipeline.
3. Connect the completed PSG digital mix to board audio conversion/output.
4. Close remaining timer/VDC interaction and bus quirks during board integration.
5. Add deterministic full-frame/audio artifact capture to the integrated demo.
6. Establish licensed/public compatibility and reference-trace suites.
7. Add external I/O constraints and complete physical-board sign-off.

### Practical Assessment

- Current: CPU system, memory, cartridge conversion, controller, VDC, and renderers are reproducibly tested; the fitted baseline has EP4CE6 headroom.
- Missing: exact bus timing, board-top integration, VCE/video, complete audio, broad compatibility, trace parity, external constraints, and hardware validation.

## Revision History

| Date | Commit | Phase | Summary |
| --- | --- | --- | --- |
| 2026-08-02 | `3005ccc3` | P0 | Initial HuC6280 EP4CE6 baseline, smoke test, VGA diagnostics, fit, SOF, and timing. |
| 2026-08-04 | `e3f2e4ae` | P1 | HuCard conversion, cartridge simulation, WRAM/debug regressions, and gate stabilization. |
| 2026-08-05 | Working tree | Gates D-M | Added exact master/CPU clocking, VCE palette and dot clocks, complete PSG audio behavior, external wait/interrupt controls, and deterministic integrated regression through Gate M. |
