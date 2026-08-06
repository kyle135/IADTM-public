# EP4CE6 TurboGrafx-16 / PC Engine Bring-Up

This project is the Cyclone IV EP4CE6 starting point for a PC Engine /
TurboGrafx-16 implementation. It follows the repository's NES and Sega Master
System board-project layout while reusing the verified `huc6280` CPU unit.

## Current State

Gates A and B are implemented and simulation-proven:

- HuC6280 core, MMU, timer, GPIO, and register-level PSG integration.
- 8 KB boot ROM at physical bank `$00`.
- One 8 KB work RAM mirrored across physical banks `$F8-$FB`.
- Reset-vector fetch from physical `$01FFE-$01FFF` with reset MPR7=`$00`.
- Board keys connected to the HuC6280 GPIO input.
- CPU activity, speed mode, and heartbeat exposed on LEDs.
- 640x480 VGA timing with a temporary diagnostic pattern.
- Quartus project and EP4CE6 board pin assignments.

The smoke ROM proves HuC6280 execution, TAM-based MPR remapping, work-RAM
writes, timer setup, and GPIO access. This is not yet a playable console core,
but the project now also has an optional cartridge-ROM simulation path.

Current simulation-regression status:

- `make verilator_sim`: PASS (`tg16_system_tb`)
- `make verilator_sim_wram_mirror`: PASS (`tg16_wram_mirror_tb`)
- `make verilator_sim_cart`: PASS (`tg16_cart_tb`)
- `make verilator_sim_controller`: PASS (`tg16_controller_port_tb`)
- `make verilator_sim_vdc`: PASS (`tg16_vdc_tb`)
- `make verilator_sim_vdc_timing_dma`: PASS (`tg16_vdc_timing_dma_tb`)
- `make verilator_sim_bg_renderer`: PASS (`tg16_bg_renderer_tb`)
- `make verilator_sim_sprite_renderer`: PASS (`tg16_sprite_renderer_tb`)

## Quick Start

Run the HuC6280 system integration test:

```bash
cd iadtm_fpga/altera/cyclone_iv_ep4ce6_tg16
make verilator_sim
```

Run the WRAM mirror regression:

```bash
make verilator_sim_wram_mirror
```

Run the smoke regression with optional trace output:

```bash
make verilator_sim SIM_PLUSARGS='+TRACE=1'
```

Run the controller-port directed protocol regression:

```bash
make verilator_sim_controller
```

Run the VDC register/VRAM directed regression:

```bash
make verilator_sim_vdc
```

Run the VDC timing/DMA directed regression:

```bash
make verilator_sim_vdc_timing_dma
```

Run the background renderer directed regression:

```bash
make verilator_sim_bg_renderer
```

Run the sprite renderer directed regression:

```bash
make verilator_sim_sprite_renderer
```

Lint the FPGA top:

```bash
make verilator_lint_top
```

Build the Quartus bitstream:

```bash
make bit
```

Convert a raw HuCard image into a linear hex file for simulation:

```bash
make tg16_rom_hex TG16_ROM=/path/to/game.pce
```

Run the cartridge-ROM simulation path:

```bash
make verilator_sim_cart
```

Run a converted external HuCard image:

```bash
make tg16_rom_hex TG16_ROM=/path/to/game.pce
make verilator_sim_cart_rom
```

Hex-file formatting note for ROM images loaded via `$readmemh`:

- Keep vector bytes in explicit address blocks (for example `@1FFA`).
- Ensure the file ends with a trailing newline, or the final token can be
    dropped by some simulation flows.

Override the Quartus binary directory when necessary:

```bash
make QUARTUS=/path/to/quartus/bin bit
```

## Directory Structure

- `hdl/tg16_system.sv`: HuC6280, boot ROM, and work-RAM integration.
- `hdl/tg16_fpga_top.sv`: EP4CE6 clocks, reset, board I/O, LEDs, and VGA test output.
- `hvl/tg16_system_tb.sv`: reset, execution, RAM, and GPIO integration gate.
- `hvl/tg16_wram_mirror_tb.sv`: directed `$F8-$FB` WRAM alias and `$FC` boundary gate.
- `hvl/tg16_cart_tb.sv`: optional cartridge-ROM bring-up path.
- `hdl/tg16_controller_port.sv`: SEL/CLR-driven controller serial protocol model
    (2-button, 6-button, and multitap modes).
- `hvl/tg16_controller_port_tb.sv`: directed controller protocol checks for
    SEL/CLR sequencing, six-button extra phase, and multitap scan order.
- `hdl/tg16_vdc.sv`: HuC6270-style register/VRAM model for Gate F (MAWR/MARR,
    VWR/VRR buffering, status, and IRQ1 pending/clear behavior).
- `hvl/tg16_vdc_tb.sv`: directed VDC register and VRAM access checks plus IRQ1
    status/clear sequencing.
- `hvl/tg16_vdc_timing_dma_tb.sv`: directed VDC raster, vblank IRQ edge,
    SATB DMA, and VRAM DMA status/timing checks.
- `hdl/tg16_bg_renderer.sv`: deterministic BAT/pattern background renderer model
    with scroll, map-size, and transparency behavior.
- `hvl/tg16_bg_renderer_tb.sv`: directed renderer checks for BAT/pattern fetch,
    horizontal scroll, map-width wrap, and transparent pixel handling.
- `hdl/tg16_sprite_renderer.sv`: deterministic SAT and pattern sprite renderer
    model with 8x8/16x16 size, flip, palette, priority, collision, and per-line
    overflow behavior.
- `hvl/tg16_sprite_renderer_tb.sv`: directed sprite checks for SAT parsing,
    size/flip behavior, overlap collision, and per-line sprite overflow.
- `sw/huc6280_system_smoke.hex`: deterministic 8 KB bring-up image.
- `sw/huc6280_wram_mirror.hex`: deterministic physical-memory-map test image.
- `sw/tg16_tools/tg16_rom_to_hex.py`: raw HuCard-to-hex converter.
- `syn/`: Quartus project, source list, timing constraints, and pin assignments.

## Physical Address Contract

| Physical range | Current function |
|---|---|
| `$00000-$01FFF` | 8 KB boot ROM |
| `$1F0000-$1F7FFF` | Four physical-bank aliases of one 8 KB work RAM |
| `$1FE800-$1FEBFF` | Internal HuC6280 PSG window |
| `$1FEC00-$1FEFFF` | Internal HuC6280 timer window |
| `$1FF000-$1FF3FF` | Internal HuC6280 GPIO window |
| Other ranges | Unmapped simulation reads return `$EA` (NOP) |

All MPRs reset to `$00`, so the logical reset vector at `$FFFE-$FFFF` is read
from physical `$01FFE-$01FFF`. Software then programs the MPRs with TAM.

## Production-Accuracy Gate Ladder

Each gate is cumulative. A gate is complete only when its directed simulation
passes and the integrated FPGA top still passes Quartus analysis and synthesis.
Video and audio gates additionally require deterministic captured-output checks.

| Gate | Scope | Success criteria | Status |
|---|---|---|---|
| A | HuC6280 system baseline | Reset-vector fetch, ROM execution, TAM remap, WRAM writes, timer/GPIO side effects, VGA timing, and full Quartus build pass. | Complete |
| B | Console physical memory map | One 8 KB WRAM instance mirrors across banks `$F8-$FB`; peripheral and open-bus regions remain distinct; directed alias test passes. | Complete |
| C | HuCard loading | Deterministic `.pce` conversion, linear ROM images through at least 1 MB, reset vectors, hashes, and external-ROM simulation work. | Complete |
| D | Master clock and CPU bus timing | PLL-derived 21.47727 MHz master clock, correct HuC6280 speed modes, memory phasing, and timing constraints pass. | Complete |
| E | Controller port | SEL/CLR serial protocol, two-button pad, six-button pad, and multitap behavior pass directed tests. | Complete |
| F | HuC6270 register and VRAM path | CPU register protocol, 64 KB VRAM, status semantics, VRAM read/write buffering, and VDC IRQ1 pass. | Complete |
| G | HuC6270 timing and DMA | Raster counter, vblank, SATB DMA, VRAM DMA, busy/status timing, and interrupt edges pass. | Complete |
| H | Background renderer | BAT/pattern fetch, scroll, dimensions, transparency, and deterministic frame checks pass. | Complete |
| I | Sprite renderer | SAT parsing, sizes, flips, priority, collision, overflow, and per-line limits pass. | Complete |
| J | HuC6260 VCE and video output | 512-color palette, dot-clock modes, VDC/VCE protocol, sync timing, and VGA conversion pass frame checks. | Planned |
| K | HuC6280 PSG audio | Six channels, DDA, noise, balance, LFO, timing, mixing, and board PWM/DAC output pass sample checks. | Planned |
| L | Interrupt and bus quirks | IRQ priority/acknowledge, timer/VDC interaction, open bus, wait states, and read/write edge behavior pass. | Planned |
| M | Integrated console demos | Source-built tile, sprite, scrolling, controller, raster, and audio demos run with frame/audio captures. | Planned |
| N | HuCard compatibility | Repeatable licensed or user-supplied HuCard boot/progress suite passes without ROM-specific RTL changes. | Planned |
| O | CPU and system trace parity | Long-run fetch, bus, interrupt, frame, and audio traces agree with a trusted reference or captured hardware. | Planned |
| P | Hardware sign-off | Real-board video, audio, controller, reset/programming, CDC, I/O timing, voltage, and temperature tests pass. | Planned |

### Completed Gates

- Gate A: HuC6280 Phase-0 system baseline, behavioral smoke test, EP4CE6 fit,
  programming-image generation, and positive setup/hold timing.
- Gate B: exact `$F8-$FB` WRAM aliases backed by one 8 KB memory, with a
    directed HuC6280 test proving all four writes share storage and bank `$FC`
    remains open bus.
- Gate D: PLL-based console master clock integration and CPU bus timing
    qualification in the FPGA top with updated timing constraints.
- Gate E: directed SEL/CLR controller protocol coverage for two-button,
  six-button, and multitap scan behavior via `tg16_controller_port_tb`.
- Gate F: directed HuC6270 register-path verification (address registers,
  VRAM read/write buffering, status semantics, and IRQ1 pending/clear behavior)
  via `tg16_vdc_tb`.
- Gate G: directed HuC6270 timing/DMA verification for raster and vblank IRQ
    edges plus SATB/VRAM DMA busy and completion semantics via
    `tg16_vdc_timing_dma_tb`.
- Gate H: directed background renderer checks for BAT/pattern fetch and pixel
    generation semantics (scroll, map dimensions, and transparency) via
    `tg16_bg_renderer_tb`.
- Gate I: directed sprite renderer checks for SAT parsing, 8x8/16x16 size
    selection, hflip/vflip semantics, sprite overlap collision, index-priority
    selection, and per-line overflow semantics via `tg16_sprite_renderer_tb`.

### Gate Commands

```bash
make tg16_gate_a
make tg16_gate_b
make tg16_gate_e
make tg16_gate_f
make tg16_gate_g
make tg16_gate_h
make tg16_gate_i
```

Gate D is now integrated: the FPGA top uses the PLL-derived console master
clock, and CPU-bus timing is qualified under that clock domain.

## Verified FPGA Build

Verified with Quartus Prime 18.0 on August 2, 2026:

| Item | Result |
|---|---|
| Device | `EP4CE6E22C8` |
| Analysis and synthesis | Pass |
| Fit | Pass |
| Assembler / SOF generation | Pass |
| Logic cells after synthesis | 2,692 |
| Embedded RAM segments | 8 |
| Worst-case setup slack | 1.998 ns |
| Worst-case hold slack | 0.173 ns |
| Total negative slack | 0.000 ns |

TimeQuest constrains the 50 MHz board clock and generated 25 MHz CPU clock.
Board I/O delay models are not yet supplied, so TimeQuest reports the design as
not fully constrained for external setup and hold requirements.
