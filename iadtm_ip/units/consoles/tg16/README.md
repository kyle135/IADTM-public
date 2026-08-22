# TurboGrafx-16 / PC Engine FPGA Target

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

**Platforms:** RZRD Cyclone IV EP4CE6 through the target-local Quartus flow,
and Digilent Basys 2 XC3S250E through the parent ISE flow.

![TurboGrafx-16 on FPGA - Top-Level Block Diagram](doc/tg16_fpga_top.svg)

*Top-level block diagram of `tg16_fpga_top` on the Cyclone IV EP4CE6. The fitted board path contains the HuC6280 system, M9K-backed boot ROM, controller protocol, CPU-visible VDC/VCE registers, VDC raster IRQ, a dual-port M9K VCE palette, diagnostic RGB, and PSG PWM audio. Full renderer-driven video remains future production-accuracy work. Board I/O is annotated with its pin assignments from `syn/fpga_top.qsf`. Source: [`doc/tg16_fpga_top.svg`](doc/tg16_fpga_top.svg).*

This document defines a staged top-level architecture for a PC Engine / TurboGrafx-16 target using existing IADTM IP first, then adding TG16-specific control, video, audio, and cartridge behavior.

The Quartus hardware target is the RZRD Altera Cyclone IV board
(`EP4CE6E22C8N`) with the VGA 2.0 / microSD module installed on P2. The
`trozodejamon/ep4ce6CoreBoard` repository is the third-party pinout source, not
the board's product name.
The P2 mapping is Rev A and remains unverified against this specific unit; see
[`P2_VGA_SD_Module_Pinout.md`](../../../altera/rzrd_altera_cyclone_iv/doc/P2_VGA_SD_Module_Pinout.md) before
first power-up. The top drives the module's RGB565 ladder; the microSD pins are
wired for SPI and parked idle until a HuCard loader is integrated.

The Basys 2 wrapper is built from the parent directory with
`make TARGET=tg16 bit`. The target-local Makefile retains the EP4CE6 Quartus
and Verilator flows.

## Basys 2 Implementation Results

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

Activate the host compiler toolset used by Verilator, then run from this directory:

```bash
source /opt/rh/gcc-toolset-15/enable
unset VERILATOR_ROOT
cd iadtm_fpga/xilinx/basys2_xc3s250e/tg16
make verilator_sim
make tg16_gate_o
make tg16_gate_p_preflight
make verilator_sim_cart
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
- Dual-clock palette primitive: `iadtm_ip/units/memory/true_dual_port_memory/hdl/true_dual_port_memory.sv`
- VGA timing: `iadtm_ip/units/display/vga/hdl/vga_syn_counters.sv`
- Shared FPGA tooling: `iadtm_fpga/inc/tools.mk`

### Implemented TG16-specific modules

- `tg16_system.sv`: HuC6280 integration, 21-bit physical decode, boot ROM, mirrored WRAM, qualified VDC/VCE peripheral bus, internal peripheral windows, and simulation cartridge selection.
- `tg16_controller_port.sv`: SEL/CLR protocol model for two-button, six-button, and multitap modes.
- `tg16_vdc.sv`: HuC6270-style registers, 64 KB VRAM model, raster state, IRQ, SATB DMA, and VRAM DMA.
- `tg16_bg_renderer.sv`: BAT/pattern background rendering with scroll, dimensions, and transparency.
- `tg16_sprite_renderer.sv`: SAT parsing, size/flip selection, palette/priority, collision, and per-line overflow.
- `tg16_vce.sv`: dual-clock M9K-backed 512x9-bit GRB palette, CTA/data-port semantics, dot-clock enables, blanking, and VGA-ready RGB expansion.
- `tg16_board_io.sv`: fitted controller, raster strobes, diagnostic pixel scene, and board-domain integration.
- `tg16_fpga_top.sv`: EP4CE6 clock/reset, CPU-connected VDC/VCE, synchronized board/master crossings, VGA output, and PSG PWM audio.
- `sw/tg16_tools/tg16_rom_to_hex.py`: raw `.pce` to linear `$readmemh` conversion with manifest and SHA-256.

### Remaining TG16-specific modules

- Full renderer-driven board video backed by shared video memory.
- Hardware-qualified PSG analog output and controller connector behavior.
- Hardware-qualified HuCard interface or external storage loader.

The EP4CE6 cannot host the complete video-memory architecture: its 276,480 embedded RAM bits are less than the 524,288 bits required by one 64 KiB VDC VRAM, before boot ROM, WRAM, palette, or renderer storage. The current fitted image is already at 91% logic utilization. Completing renderer-driven video and an SD HuCard loader therefore requires a larger FPGA with external RAM rather than additional wiring in this project.

## Top Module

- Module: `tg16`
- File: `hdl/tg16.sv`
- Quartus project: `syn/fpga_top.qpf`
- Device: Cyclone IV E `EP4CE6E22C8`
- Board interface: the same pin-list style used by the EP4CE6 NES and SMS tops.

The fitted wrapper integrates the board-facing controller, VDC raster IRQ, VCE diagnostic RGB, and PSG PWM paths. Full renderer output and CPU-visible VDC/VCE registers remain outside the current board image.

```mermaid
flowchart LR
    CLK[50 MHz clock/reset] --> PLL[Master-clock PLL]
    PLL --> CPU[HuC6280]
    CPU --> SYS[tg16_system]
    SYS --> ROM[8 KB boot ROM]
    SYS --> WRAM[8 KB mirrored WRAM]
    SYS -. simulation .-> CART[HuCard image]
    KEYS[Board keys] --> PAD[tg16_controller_port]
    PAD --> CPU
    VDC[tg16_vdc raster/IRQ] --> CPU
    TIMING[VGA timing / diagnostic scene] --> VCE[HuC6260 VCE]
    VCE --> VGA[VGA pins]
    CPU --> PWM[PSG PWM audio]
    BG[tg16_bg_renderer] -. Gate M only .-> VCE
    SPR[tg16_sprite_renderer] -. Gate M only .-> VCE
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

Gates A-O are implemented. Gate P automated preflight is complete; physical sign-off is blocked until a board is attached and the observations in `doc/GATE_P_HARDWARE_SIGNOFF.md` are recorded. A gate is complete only when its required evidence exists.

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
| N | Repeatable HuCard compatibility suite | Complete |
| O | 512-fetch CPU/system architectural trace parity | Complete |
| P | Physical-board sign-off | Preflight complete; hardware pending |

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
make verilator_sim_hucard_compat
make test_tg16_rom_converter
make verilator_sim_trace_parity
make verilator_sim_board_top
make tg16_gate_o
make tg16_gate_p_preflight
```

The August 8, 2026 CPU-video integration run passed the focused video-bus, VCE, integrated-demo, and board-top regressions. Quartus reports 5,700 / 6,272 logic elements (91%), 70,144 / 276,480 memory bits (25%), 3.113 ns worst-corner setup slack, 0.186 ns worst-corner hold slack, zero TNS, and fully constrained setup/hold analysis.

### Verification artifacts

- SOF: `syn/fpga_top.sof`
- SOF identity: record `sha256sum syn/fpga_top.sof` immediately before hardware programming; Quartus embeds build metadata, so clean-build hashes differ.
- Reports: `syn/fpga_top.{map,fit,asm,sta}.rpt`
- Frozen trace: `hvl/reference/huc6280_system_smoke.trace`
- Trace SHA-256: `7526b72df07a72987e653d9e31a7ac7139d17dba251c5c6fa2947c2d9e4536b9`
- Converted HuCard: `sw/out/tg16_rom.hex`
- HuCard manifest: `sw/out/tg16_rom_manifest.txt`
- Simulators: generated under `obj_dir_tg16*`

### Notes on simulation scope

- Gate M proves deterministic composition across controller, VDC, renderers, VCE, and PSG interfaces.
- `verilator_sim_video_bus` proves the `$1FE000-$1FE7FF` VDC/VCE decode and one qualified write per CPU bus cycle.
- Board-top simulation proves VCE RGB, PSG PWM, controller, CPU-connected VDC/VCE, and VDC IRQ paths; electrical quality still requires Gate P hardware evidence.
- Gate N covers source-built low/high bank access, internal aperture priority, deterministic conversion, padding, truncation, and size rejection; it is not a commercial-ROM claim.
- VGA and PWM audio are asynchronous observed outputs, consistent with the neighboring console SDCs; both internal clock domains and synchronized crossings are constrained.

## Bring-Up Phases and Deliverables

### P0: HuC6280 baseline and board wrapper - complete

- Baseline top/system RTL, reset-vector execution, TAM remap, WRAM, timer/GPIO.
- VGA diagnostic pattern, debug outputs, Quartus fit, SOF, and timing.

### P1: Physical memory map and HuCard flow - complete

- One M9K-backed 8 KB WRAM mirrored across `$F8-$FB`.
- Deterministic `.pce` conversion, manifest, and cartridge smoke.
- Registered ROM/WRAM preserve EP4CE6 fit closure.

### P2: Controller and VDC register path - board-integrated

- Two/six-button and multitap protocol.
- CPU-visible VDC/VCE register windows, qualified bus writes, VDC status, and IRQ1.
- The fitted board image retains a 16-word VDC memory for register-path validation; the full 64 KiB model remains simulation-only.

### P3: VDC timing, DMA, background, and sprites - directed-test complete

- Raster/vblank, SATB DMA, VRAM DMA, BAT/pattern backgrounds, and SAT sprites.
- Collision, priority, flip, size, transparency, and overflow coverage.

### P4: Integrated console video and audio - preflight complete

- VCE palette/dot-clock/RGB and complete PSG sample generation are directed-test complete.
- Gate M proves a deterministic sprite-over-background scene, horizontal scroll, VCE RGB lookup, six-button sampling, raster IRQ/clear, and nonzero stereo PSG output.
- The fitted top routes CPU VDC/VCE accesses, controller protocol, VDC raster IRQ, VCE RGB, and PSG PWM through the board design.
- Full renderer-driven board video and physical observation remain open.

## Directory Layout

This unit (`iadtm_ip/units/consoles/tg16`) holds the board-independent TG16 core:

- `hdl/`: top, system, controller, VDC, background, sprite, and VCE RTL.
- `hvl/`: system, clocking, bus control, WRAM, cartridge, controller, VDC, DMA, background, sprite, VCE, and PSG testbenches.
- `sw/`: smoke images, HuCard tools, and generated `out/` artifacts.
- `doc/`: top-level PNG and editable SVG.

Per board target (e.g. `iadtm_fpga/xilinx/basys2_xc3s250e/tg16`,
`iadtm_fpga/xilinx/cmod_a7_xc7a35t/tg16`):

- `hdl/basys2_top.sv` / `hdl/cmod_a7_top.sv` — board-specific pin-level top
  wrapper around `tg16`
- `syn/`: Quartus project, constraints, reports, and SOF (Basys2/EP4CE6 target)
- `Makefile` — drives both the shared core (via `IADTM_CONSOLE_DIR`) and the
  local board flow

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
4. Hardware sign-off: program the recorded SOF and complete `doc/GATE_P_HARDWARE_SIGNOFF.md`.

## Risks and Mitigations

- EP4CE6 capacity: the CPU-visible diagnostic image is at 91% logic; full VRAM/renderers require a larger FPGA and external RAM.
- Clock/bus phase: close Gate D before relying on cycle-level VDC or IRQ behavior.
- Simulation versus board integration: Gate M closes deterministic subsystem composition, not physical routing.
- Compatibility: use source-built demos and licensed/public tests; never commit commercial ROMs.
- Physical evidence: Gate P remains blocked when `jtagconfig` reports no attached hardware.

## Immediate Next Actions

1. Attach the EP4CE6 board and program the recorded SOF.
2. Complete VGA, audio, key/controller, reset, and long-run observations in `doc/GATE_P_HARDWARE_SIGNOFF.md`.
3. Record the cable/device identity and sign-off result, then change Gate P to Complete.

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
- Gate N source-built HuCard bank/decode matrix and deterministic converter regression.
- Gate O frozen 512-fetch architectural trace parity.
- Fitted Gate P board path with VCE RGB, PSG PWM, controller input, VDC raster IRQ, CDC synchronizers, SOF, and positive TimeQuest closure.
- Full Quartus map/fit/asm/sta and SOF on `EP4CE6E22C8`.
- Positive internal timing: 3.859 ns setup, 0.186 ns hold, zero TNS.

**Closed via directed and integrated simulation, not board-top integration:**

- Controller protocol.
- VDC register, VRAM, raster, interrupt, and DMA behavior.
- Background and sprite semantics.
- Cross-subsystem video, input, raster IRQ, and audio demo behavior.
- Linear HuCard access.

**Not yet production-accurate or physically signed off:**

- Full renderer-driven VDC/VCE board output and CPU-visible VDC/VCE bus.
- Broad commercial HuCard compatibility beyond the source-built Gate N matrix.
- Physical EP4CE6 behavior under real workloads.

## Open Items for Production-Accurate FPGA

The TG16 path is a validated subsystem bring-up implementation, not yet a production-accurate console core. The FPGA image displays a VCE-rendered deterministic diagnostic scene rather than full VDC background/sprite output.

### Open Items

1. Integrate the VDC/VCE register paths and prove CPU-visible behavior.
2. Connect VCE palette/dot-clock/RGB output to the integrated VDC pipeline.
3. Qualify the connected PSG PWM output electrically on hardware.
4. Close remaining timer/VDC interaction and bus quirks during board integration.
5. Add deterministic full-frame/audio artifact capture to the integrated demo.
6. Expand the source-built compatibility and reference-trace suites.
7. Add external I/O constraints and complete physical-board sign-off.

### Practical Assessment

- Current: Gates A-O and Gate P automated preflight are reproducibly closed; the integrated image fits at 79% with positive timing.
- Missing: attached-board evidence, full renderer/CPU VDC integration, broad compatibility, and production electrical qualification.

## Revision History

| Date | Commit | Phase | Summary |
| --- | --- | --- | --- |
| 2026-08-02 | `3005ccc3` | P0 | Initial HuC6280 EP4CE6 baseline, smoke test, VGA diagnostics, fit, SOF, and timing. |
| 2026-08-04 | `e3f2e4ae` | P1 | HuCard conversion, cartridge simulation, WRAM/debug regressions, and gate stabilization. |
| 2026-08-05 | `e7552514` | Gates D-M | Added exact master/CPU clocking, VCE palette and dot clocks, complete PSG audio behavior, external wait/interrupt controls, and deterministic integrated regression through Gate M. |
| 2026-08-05 | `930f38d6` | Gates N-O / P preflight | Added HuCard compatibility, frozen trace parity, fitted board video/audio/input/IRQ paths, CDC constraints, SOF, and positive TimeQuest closure. |
