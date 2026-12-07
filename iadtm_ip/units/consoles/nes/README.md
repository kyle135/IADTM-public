# Nintendo Entertainment System FPGA Target

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

**Platforms:** the NES boards are the ZedBoard
(`iadtm_fpga/xilinx/zedboard_xc7z020/nes`, built, not yet run on the board) and the
QMTECH EP4CGX150 with its I/O board (`iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/nes`,
the board-level simulation flow; no NES wrapper yet). Running on either one closes
`HW-026`. The EP4CE6 is too small for the NES: its Quartus project was removed on
2026-12-06. The installed Basys 2 (XC3S100E) has no console targets (`VER-003`). See the
[console status](../CATEGORY.md#console-status).

![NES on FPGA — Top-Level Block Diagram](doc/nes_fpga_top.png)

*Current board-independent `nes` hierarchy. It distinguishes the CPU bus, cartridge/mappers, DMA engines,
sample-accurate APU, authoritative fractional-tick 2C02 timing, current hardware
VGA renderer, and verification-only native framebuffer/golden paths. Source:
[`doc/nes_fpga_top.svg`](doc/nes_fpga_top.svg).*

This document defines the shared NES implementation. It combines a repository
6502 CPU, NES CPU/PPU/APU behavior, mapper-aware cartridge storage, DMA engines,
and native 2C02 timing. The EP4CGX150 board directory has a Basys 2 wrapper
(`hdl/basys2_top.sv`), which no flow reads.

This unit (`iadtm_ip/units/consoles/nes`) holds the board-independent NES
core: `hdl/`, `hvl/`, `sw/` (ROM tooling and examples), and `doc/`. Board
integration — the board-level simulation `Makefile` — lives in `iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/nes/`, and pulls
these sources in by path (see `IADTM_CONSOLE_DIR` in that Makefile). Run the
board-level `make` targets from `iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/nes`.

## Basys 2 Implementation Results (Historical)

These results are for an earlier revision and predate Gates J-V. The ISE flow
that produced them is no longer in the tree. On 2026-10-31 the current RTL
stopped in XST 14.7 on both the XC3S250E and the XC3S100E (`VER-003`,
`HW-026`).

Native Xilinx ISE 14.7 implementation for `XC3S250E-4CPG132`:

| Resource | Used | Available | Utilization |
| --- | ---: | ---: | ---: |
| Slice flip-flops | 424 | 4,896 | 8% |
| 4-input LUTs used as logic | 2,138 | 4,896 | 43% |
| Total 4-input LUTs | 2,227 | 4,896 | 45% |
| Occupied slices | 1,225 | 2,448 | 50% |
| RAMB16 blocks | 1 | 12 | 8% |
| Bonded I/Os | 31 | 92 | 33% |

The 50 MHz clock constraint passes with no timing errors. The minimum period is
3.192 ns, corresponding to a maximum reported frequency of 313.283 MHz. All
timing constraints were met.

## Goals

1. Run the NES on one of its boards (the ZedBoard or the QMTECH EP4CGX150 with its I/O board).
2. Preserve software-visible CPU, PRG ROM, joypad, and PPU register semantics
   needed for staged ROM bring-up.
3. Support direct ROM compilation/conversion flows for repeatable FPGA and
   simulation validation.
4. Leave a clear path from hardware bring-up scaffold to a more
   production-accurate NES implementation.

## Current NES State

The NES path has executable subsystem accuracy through Gate V and whole-system
golden parity (Gate W). It is not yet a production-qualified NES: public
conformance, reproducible CI and current FPGA closure remain, and several 6502
bus-cycle sequences differ from the NMOS part's (`BUG-064`). The CPU runs one
cycle per three PPU dots, as the 2A03 does (`BUG-063`, fixed 2026-11-28).

### Implemented and build-proven

- CPU integration and memory mapping for RAM, joypad reads, PPU register space,
  PRG RAM, and PRG ROM.
- CPU-visible PPU register semantics for `$2000-$2007`, including scroll and
  address latches, PPUDATA buffering, vblank/sprite status bits, open-bus
  status low bits, OAMDATA read/write behavior, and NMI policy.
- NES/Ricoh 2A03 decimal behavior: the D flag remains software-visible, but
  ADC/SBC run in binary mode instead of MOS 6502 BCD mode.
- Mapper 0 (NROM), mapper 1 (MMC1), mapper 2 (UxROM), mapper 3 (CNROM),
  mapper 4 (MMC3), and mapper 7 (AxROM)
  PRG handling,
  including exact five-write MMC1 serial commits, reset behavior, its four PRG banking modes,
  switchable mapper-2 `$8000-$BFFF` banking, CNROM CHR bank writes, and
  fixed upper-bank vectors.
- MMC1 CHR bank and mirroring state is routed through the cartridge, CPU-map,
  and renderer boundaries; background, sprite, and CPU pattern-table accesses
  preserve the expanded CHR bank address.
- CHR ROM write protection versus CHR RAM mutability from generated cartridge
  metadata.
- Deterministic ROM conversion and simulation flows for smoke, video, and demo
  ROMs.
- A fit-safe VGA transport that can render staged demos and capture frames.
- A simulation-first 256x240 RGB framebuffer transport with native PPU pixel
  coordinates and frame-ready signaling, independent of VGA timing.
- A composed simulation-first native PPU video path connecting 2C02 timing,
  background/sprite pixel production, sprite-0 hit/overflow outputs, and
  framebuffer writes, including PPUMASK grayscale and color emphasis.
- An independent NTSC 2C02 raster timing foundation with 341 dots per scanline,
  262 scanlines per frame, visible/vblank/pre-render windows, and odd-frame dot
  skipping when rendering is enabled. Its vblank events are aligned to scanline
  241 dot 1 and pre-render dot 1, and its background-fetch phase covers dots
  1-256 and 321-336. Visible dots 1-256 map to zero-based pixels 0-255 on
  scanlines 0-239. The owner is now instantiated at the console level with an
  explicit fractional NTSC PPU-dot enable and drives CPU-visible vblank/NMI
  timing; the VGA bridge remains the temporary pixel transport and still
  consumes VGA-coordinate renderer pixels.

### Staged validation gates

- Level A: smoke ROM, color video, and bounce demo validation.
- Level A+: Level A plus directed PPU register semantics.
- Level B: Level A plus directed PPU register semantics.
- Level C: Level B plus directed joypad serial semantics.
- Level C+: Level C plus directed OAM register semantics.
- Level D: Level C plus OAM register semantics.
- Level D+: Level D plus staged sprite visibility in the VGA bridge.
- Level E: Level D plus staged sprite visibility in the VGA bridge.
- Level F: real background pipeline.

### Still missing for production accuracy

- Mapper support beyond the declared NROM/MMC1/UxROM/CNROM/MMC3/AxROM
  compatibility boundary and any cartridge-specific behavior required by
  future compatibility targets.
- Broader compatibility across public tests and known games.

## NES Work Spec

This section documents the current NES implementation and the next work
boundaries in the order they should be tackled.

| Area | Current State | Next Work | Success Criteria |
|---|---|---|---|
| CPU / memory map | CPU integration, internal RAM mirroring, PRG RAM, PRG ROM, joypad reads, 2A03 decimal-disable behavior, and source-derived fetch-trace parity are in place. | Keep the CPU-facing contract stable while the PPU and renderer become more accurate. | Existing smoke ROMs boot and progress, the 2A03 decimal test passes, cart PRG RAM tests pass, and the Level P long-run trace gate passes. |
| PPU register path | `$2000-$2007` semantics are modeled with scroll/address latches, PPUDATA buffering, vblank clear, sprite status bits, write-only and palette-read open-bus behavior, OAMDATA read/write behavior, and NMI policy. | Preserve the CPU-visible register contract while CPU/bus timing becomes cycle-exact. | Directed register and native 2C02 hardware-quirk tests continue to pass unchanged. |
| Background rendering | The VGA bridge now uses CHR-backed nametable, attribute, pattern, and palette fetch for tile output. | Extend the renderer toward fuller NES PPU behavior, including broader sprite integration and tighter timing. | color_tiles and bounce-style demos render through the real background path. |
| Sprite rendering | CHR-backed 8x8/8x16 sprites, transparency, flips, OAM priority, background priority, sprite-0 hit, the eight-sprite scanline limit, native-dot secondary-OAM evaluation, overflow-bug indexing, and OAM decay are implemented. | Preserve these boundaries while system parity and public conformance coverage expand. | Directed Level K and `make nes_gate_s_check` checks cover pattern selection, priority, hit, overflow, OAM, and boundary-dot behavior. |
| Audio | NTSC frame-counter edges and write delays, frame-clocked channel units, hardware-cadence timers, DMC buffering/loop/IRQ behavior, nonlinear pulse/TND mixing, and an expansion-audio hook are implemented. | Preserve the APU contract while system parity and public conformance coverage expand. | `make nes_gate_u_check` covers per-cycle state, a fixed 256-cycle pulse-output hash, DMC DMA, IRQ behavior, and legacy Level L audio behavior. |
| Cartridge support | Mappers 0, 1, 2, 3, 4, and 7 are supported with explicit rejection of other mapper numbers. Discrete bus conflicts, AxROM bit-4 one-screen selection, four-screen VRAM, trainer loading at `$7000-$71FF`, 8 KB battery-save initialization, raw save conversion, and MMC3 IRQ delivery are implemented. | Run public mapper conformance ROMs and expand the declared mapper boundary only when compatibility targets require it. | `make nes_gate_v_check` covers converter policy, both four-screen renderers, restart persistence, mapper-local behavior, and integrated MMC3 PRG/CHR/mirroring/IRQ behavior. |
| Timing / quirks | Loopy-style PPU scrolling, OAM and DMC DMA arbitration, CPU stalls, open-bus retention, independent PPU NMI/APU IRQ routing, interrupt clear semantics, an independently validated NTSC 2C02 raster schedule, exact sprite-0 edge windows, left-edge clipping, palette aliases, grayscale, and emphasis are implemented. | Expand system-level golden parity and public conformance coverage. | Directed Level J, M, and N checks pass, the raster schedule matches 341x262 NTSC timing including odd-frame skip, and `make nes_gate_s_check` passes. |
| Compatibility | Three source-built demos and the self-authored public-domain NROM pass reset-vector, PC-progress, and VGA-liveness checks; optional external NROMs use the same gate. | Add licensed public test ROMs and known-game bring-up. | A growing set of public test ROMs and games runs reproducibly. |

### Completed Gates

- Level A: smoke ROM, color video, and bounce demo validation.
- Level A+: Level A plus directed PPU register semantics.
- Level B: Level A plus directed PPU register semantics.
- Level C: Level B plus directed joypad serial semantics.
- Level C+: Level C plus directed OAM register semantics.
- Level D: Level C plus OAM register semantics.
- Level D+: Level D plus staged sprite visibility in the VGA bridge.
- Level E: Level D plus staged sprite visibility in the VGA bridge.
- Level F: real background pipeline.
- Level G: sprite evaluation/rendering and sprite-0-hit/overflow behavior.
- Level H: APU implementation and audio validation.
- Level I: CHR-backed cartridge support and mirroring-aware background data handling.
- Level J: PPU scroll timing, vertical increment behavior, and fine-X cross-tile selection.
- Level K: CHR-backed sprite rendering, flips, priority, sprite-0 hit, and overflow behavior.
- Level L: frame-sequenced APU envelopes, sweeps, length/linear counters, noise modes, and DMC output behavior.
- Level M: OAM DMA, DMC sample-memory fetch and bus stealing, DMA arbitration, and CPU open-bus retention.
- Level N: independent PPU NMI/APU IRQ routing, frame/DMC IRQ status and clear semantics, and vblank NMI edge timing.
- Level O: repeatable mapper-0 compatibility checks across four repository ROMs plus optional external NROMs.
- Level P: source-derived PC/opcode trace parity plus long-run CPU fetch, write, RAM-side-effect, and VGA-liveness checks.
- Level P+: compatibility-focused regression validation plus ROM/Quartus checks when available.
- Level Q: cart-directed checks for PRG RAM, mapper-0 mirroring, and mapper-2 UxROM bank switching.
- Gate R: integrated MMC3 PRG/CHR modes, mirroring, filtered A12 IRQ delivery,
  CPU vector entry, and acknowledgement.
- Gate S: native-dot PPU sprite evaluation/overflow quirks, OAM behavior,
  palette aliases, sprite-0 boundaries, clipping, grayscale, and emphasis.
- Gate T: official-opcode CPU bus timing, indexed/branch dummy cycles, NMOS RMW
  writes, interrupt polling/vectoring, and parity-aligned OAM/DMC DMA.
- Gate U: NTSC APU frame edges and write delays, channel-unit timing, DMC
  buffering/loop/IRQ behavior, nonlinear mixing, expansion-audio hook, and a
  fixed-window audio-output checksum.
- Gate V: supported-mapper policy, discrete bus conflicts, four-screen VRAM,
  trainer loading, battery-backed save initialization and conversion,
  cross-process persistence, and integrated MMC3 behavior.

### Roadmap Ladder

Levels A through Q are summarized above. Gates W through Z below define the
remaining path from directed subsystem correctness to production-accuracy
qualification. Later completed gates are recorded in revision history rather
than retained in the active roadmap.

### Toward Perfect Emulation

The completed ladder establishes reproducible bring-up, directed timing and
interrupt behavior, compatibility boot checks, and long-run trace parity. It
does not by itself establish cycle-perfect emulation or broad game compatibility.

### Remaining 100% Accuracy Work

This list is technology-agnostic: it describes NES correctness work, not what
fits on any specific FPGA.

The native 2C02 reference path is complete through timing, background/sprite
pixel production, and 256x240 framebuffer composition. Its remaining accuracy
work is organized into implementation gates. A gate closes only when its RTL
behavior and named exit checks are both complete.

### Remaining Verification Work

The focused MMC3 target is `make nes_mapper4_check`. It runs directly under
the Linux shell with Verilator and does not require `wsl`; it performs fresh
mapper-core and renderer builds on every invocation. The core bench validates
all R0-R7 register selections; all four PRG windows in both PRG modes; CHR mode
and both mirroring selections; IRQ latch, reload, enable, disable, and pending
behavior; and the PPU A12 low-time filter. The renderer bench checks all eight
1 KB PPU pattern windows in both CHR modes, including CHR banks above 127. The
cartridge and CPU-map interfaces route all six CHR registers, CHR mode,
mapper-active state, mirroring, filtered A12, and active-low IRQ to their
renderer and CPU consumers. The board-level
`make nes_mapper4_integrated_check` target generates a legal deterministic MMC3
ROM and verifies those paths through the complete `nes` top level, including
real CPU IRQ-vector entry and acknowledgement. Overall production accuracy
still requires Gates X-Y and qualification Gate Z.

| Gate | Status | Scope | Exit Criteria |
| --- | --- | --- | --- |
| W: System Golden Parity | Complete (2026-11-28); `make nes_gate_w_check` runs four golden comparisons from one command, names each failing subsystem, and each reports the first divergent CPU cycle: `nes_gate_w_state_check` (smoke ROM: PC/opcode fetch trace, PPU dot/scanline, NMI/IRQ edges and whole-frame CRC32), `nes_mapper4_integrated_check` (Gate R MMC3 ROM through the full `nes` top, with its event trace), `nes_gate_u_window_check` (the Gate U APU bench; the 256-cycle pulse window compared sample by sample) and `nes_gate_w_system_check` (`sw/nes_examples/gate_w_system.s` runs NMI, PPU writes, OAM DMA, the joypad, three APU channels and MMC3 scanline IRQs with mid-frame CHR switching together; event trace, frame CRC32 and NMI/IRQ edge counts). The event trace in `nes_fpga_rom_tb` logs, stamped with the CPU cycle, every CPU write from `$2000` up, every PPU or APU/joypad register read whose value changed, every change of mapper state and every NMI/IRQ line change; `+debug_bus_from`/`+debug_bus_to` then print each bus cycle around a divergence. `make nes_gate_w_record` regenerates every golden after a reviewed change. The goldens pin current behaviour, including `BUG-064`. | Extend fetch-trace parity to include PPU dot/scanline state, NMI and IRQ edges, mapper state, frame CRCs, and fixed audio sample windows. | Deterministic golden artifacts are versioned or reproducibly generated, comparisons run from one command, and mismatches identify the first divergent cycle and subsystem. |
| X: Public Conformance | In progress (2026-12-06): 69 of 87 public test ROMs pass on Verilator 5.052 (24 at the first run on 2026-11-28, 27 after the `BUG-064` cycle-count fixes, 30 after the Questa cross-check, 65 on both Verilator 5.052 and Questa 2021.1 before the unofficial opcodes; the 21 CPU ROMs were re-run on Questa after them and agree). The step from 30 to 65 came from iterating on Questa against the ROMs' sources: the 2C02 vblank flag set, cleared and suppressed to the PPU clock with NMI sampled in phi2 (`ppu_vbl_nmi` 01-10, `vbl_clear_time`), `$2001` rendering enable seen a dot early for the odd-frame skip, APU frame-sequencer, length and DMC timing (`apu_test` 1-8, all `apu_reset`, `blargg_apu_2005` 01-11), MMC3 A12 from the real fetch pattern and PPUADDR with a 4-cycle low filter and a per-CPU-cycle A12 sample (`mmc3_test_2` 1-5), and NMOS 6502 interrupt polling (NMI hijacking `BRK`/IRQ, the dummy read second in IRQ/NMI, no poll after an interrupt sequence or in a taken same-page branch's last cycle, RDY holding the poll; `cpu_interrupts_v2` 1-5, `branch_timing_tests`, `cpu_timing_test6`). `cpu_dummy_writes_oam`'s earlier pass was false (the core crashed on its first unofficial opcode, `$0F`, in every build, and the garbage it ran reported success). `mos_6502` now executes the NMOS unofficial opcodes (`UNDOCUMENTED`, OI-R9 in its README), which took the count from 65 to 68 (`cpu_dummy_writes_oam`, `1-instr_timing`, and `04-dummy_reads_apu`, which had timed out), and `nestest` is checked through its whole log, the unofficial section included (8991 of 8991 states and cycle counts). `5-MMC3` and `6-MMC3_alt` check different MMC3 IRQ counters (revision B, and the NEC MMC3A's revision A, which sets the IRQ on a reload to 0 only when `$C001` requested it); `nes_mapper4` takes a `REVISION` parameter (`"B"` by default), set from `NES_CART_MMC3_REVISION`, which `nes_ines_to_cart.py` writes for mapper 4 ROMs (`"A"` for a NES 2.0 mapper 4 submapper 4 header or `--mmc3-revision A`), and `gate_x_roms.tsv`'s optional `cart` column builds `6-MMC3_alt` as revision A (`NES_PUBLIC_CART_ARGS`), so both pass. `11.edge_timing` passed by chance before: sprite 0 hit timing comes from the VGA-scan renderer and is approximate (`09`/`10` too). On 2026-12-06 the suite was cross-checked on Questa 2021.1 (memories initialised to 0 with `+initmem+0`, as FPGA block RAM powers up and Verilator models it; registers left X so a missing reset shows): every verdict agrees with Verilator's, and every failure reports the same reason except `ppu_read_buffer` (the same CNROM 16 KB PRG rejection, worded differently). Getting there found and fixed: the `$4017` write-delay drop (`01.len_ctr`); the never-cleared PPUSTATUS sprite-overflow flag; MMC3 outputs that mapper 0, 1, 2, 3, 5 and 7 builds left undriven (`o_cart_mapper4_active` was Z, so the renderer's CHR address went X); a CPU clock that rose on the same system-clock edge as the PPU timing, so CPU-side flops sampled PPU signals as they changed (vblank at scanline 241 dot 1: Verilator took the new value, Questa the old, and `apu_reset/4017_written` synced a frame apart) -- `r_cpu_clk` now copies the waveform on the falling edge; and, in the bench, a 32-bit truncation that had kept `instr_test-v5/official_only` from ever running (it passes), a cycle counter that started at X and a nestest check that required unwritten RAM to read `$00`. `sw/nes_tools/fetch_test_roms.py` downloads the ROMs listed in `gate_x_roms.tsv` (blargg's CPU, PPU, APU and MMC3 suites, `nestest` and others, from a pinned commit of the nes-test-roms mirror, each checked by SHA-256; not committed); `run_gate_x.py` runs each through `make nes_public_rom_check` in its own build directory, judges the result by the ROM's own protocol (`$6000` status and text, zero-page `$F8`, the on-screen text, or `nestest.log` state by state; GATE_X in `hvl/nes_fpga_rom_tb.sv`), and writes `sw/out/public/gate_x_results.tsv`. `run_gate_x.py --sim questa` runs the same suite through `make nes_public_rom_questa` (Windows Questa from WSL, `+initmem+0`; results in `sw/out/public_questa/`) against the same list. `gate_x_known_failures.tsv` names the issue behind each of the 18 failures; the run fails on any change against it. What remains: PPU sprite 0 hit, sprite overflow and OAM behaviour (11 ROMs, mostly the VGA-scan renderer's timing), PPU open bus, read buffer, VRAM access, power-up palette and a single `$2006` write in vblank (6), and one CPU dummy-read ROM (`03-dummy_reads`, `BUG-064`) | Run licensed `nestest`, Blargg CPU/APU/PPU suites, `instr_test`, `cpu_dummy_reads`, `cpu_interrupts_v2`, `ppu_vbl_nmi`, `sprite_hit`, `sprite_overflow`, `oam_read`, `oam_stress`, `scanline`, and mapper-specific IRQ/banking tests. | The supported public suite passes with recorded ROM provenance, expected signatures, emulator configuration, and no manually waived failures. |
| Y: Reproducible CI and Coverage | Partial; closes with Gate X. `make nes_sim_all` runs the 24 board checks (Levels A-Q, Gates R-W, mappers, DMA, audio, cartridge) with one log each and a summary; `.github/workflows/nes_ci_gate.yml` runs it and the unit benches from a clean checkout on `ubuntu-latest` (Verilator 5.052 built from its tag and cached, cc65 from Ubuntu), fails if a tracked file changed, and uploads the logs (first pass: run 46159100351 at `8e1e46f6`, 2026-11-28). [doc/NES_QUIRK_COVERAGE.md](doc/NES_QUIRK_COVERAGE.md) maps each hardware-visible behaviour to its RTL owner, directed check, planned public ROM and Gate W golden, with a status. Since 2026-12-06 the workflow's `nes-gate-x` job also fetches the Gate X ROMs (pinned commit, SHA-256 checked, cached) and runs `run_gate_x.py`, which fails on any change against `gate_x_known_failures.tsv`. Its first run (47701354432) hit the 90-minute job limit with 55 of 87 ROMs done (each ROM is its own Verilator build, about 140 minutes on one 4-core runner), so it now runs as four shards (`run_gate_x.py --shard I/4`, split by frame budget), each on its own runner. Open: a first green `nes-gate-x` run, and the matrix's Not covered and Partial rows. | Promote ROM-dependent APU, DMA, interrupt, cartridge, mapper, and full-ROM tests into self-contained CI. Maintain a matrix from each hardware-visible quirk to its RTL owner, directed test, public ROM, golden reference, and last pass. | A clean checkout generates required legal fixtures, runs all prior gates without WSL-specific commands, publishes logs and coverage artifacts, and reports every requirement as covered, blocked, or intentionally unsupported. |
| Z: Production Qualification | Blocked by Gates X-Y | Combine Gates W-Y with target-FPGA synthesis, fit, timing, resource, and hardware-output evidence. | All prior gates are closed; supported ROMs run reproducibly on simulation and hardware; timing closes on each supported target; and remaining deviations are documented as explicit compatibility limits. Only then may the design be described as production-accurate. |

## Quick Start

1. Install dependencies (Ubuntu/Debian):

```bash
sudo apt-get update && sudo apt-get install -y \
  build-essential make git python3 python3-pip python3-venv \
  verilator clang lld ccache cc65
```

2. Build the bundled hello-world NES example:

```bash
cd iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/nes
make nes_hello
```

3. Run NES ROM simulation:

```bash
cd iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/nes
make nes_sim NES_ROM=/path/to/rom.nes
```

4. Run VGA frame-capture simulation:

```bash
cd iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/nes
make nes_sim_video NES_ROM=/path/to/rom.nes
```

5. Run every board-level check (Levels A-Q, Gates R-W, mappers, DMA, audio,
   cartridge) with a summary:

```bash
cd iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/nes
make nes_sim_all
```

The board Makefile has no Quartus targets: the EP4CE6 project and its `nes_ci`
compile were removed on 2026-12-06. The ZedBoard flow is in
`iadtm_fpga/xilinx/zedboard_xc7z020/nes`.

## Directory Structure

This unit (`iadtm_ip/units/consoles/nes`):

- `hdl/`
  - RTL sources: `fpga_top.sv`, `nes_cpu_map.sv`, `nes_ppu_regs.sv`,
    `nes_vga_bg_test.sv`, `nes_joypad.sv`, `nes_cart.sv`, `nes_mapper0.sv`, `nes_mapper2.sv`, `nes_prg_banks.sv`
- `hvl/`
  - `nes_fpga_rom_tb.sv` — simulation testbench with direct pixel-capture BFM
- `sw/`
  - `nes_tools/` — ROM conversion and utility scripts
  - `nes_examples/` — hello-world and demo ROM sources (6502 ASM / C via cc65)
  - `out/` — generated ROM and build artifacts

Board directory (`iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/nes`):

- `hdl/basys2_top.sv` — Basys 2 XC3S250E pin-level top wrapper around
  `fpga_top`; no flow in the tree reads it
- `rom/public_domain_smoke.nes` — self-authored public-domain smoke ROM
- `Makefile` — drives the shared core's simulation and checks (via `IADTM_CONSOLE_DIR`)

## Implemented NES-Specific Modules

- `nes_cpu_map.sv`
  - 2 KB CPU RAM mirror region, joypad reads, PPU register window, cartridge PRG RAM, and PRG ROM path.
- `nes_ppu_regs.sv`
  - CPU-visible PPU register semantics for `$2000-$2007`, including scroll/address
    latches, buffered PPUDATA reads, and vblank/NMI behavior.
- `nes_joypad.sv`
  - NES serial joypad latch/shift behavior.
- `nes_cart.sv` / `nes_mapper0.sv` / `nes_mapper2.sv` / `nes_mapper4.sv` / `nes_prg_banks.sv`
  - Cartridge/mapper abstraction. `nes_cart` selects a mapper implementation at
    elaboration time (`` `NES_CART_MAPPER_NUM``, generated from the ROM's iNES
    header). `nes_mapper0` reproduces NROM-128 hardware-mirrored PRG addressing;
    `nes_mapper2` implements UxROM switchable `$8000-$BFFF` PRG banking with the
    last bank fixed at `$C000-$FFFF`; `nes_mapper4` implements MMC3 PRG/CHR
    banking, mirroring, filtered A12, and scanline IRQ behavior;
    `nes_prg_banks` is the shared `$readmemh`-loaded, combinational-read PRG
    storage primitive.
- `nes_vga_bg_test.sv`
  - Resource-light VGA bridge used for early bring-up while a full PPU pixel
    pipeline is still pending.

## Current Top Module

- Module name: `fpga_top`
- File: `hdl/fpga_top.sv`
- Board interface follows the same top-level pin style used elsewhere in
  the repository.

Current high-level dataflow:

```mermaid
flowchart LR
    CLK[50 MHz board clk/reset] --> DIV[Divide by 2: 25 MHz system clock]
    DIV --> TICK[PPU dot tick, 5.37 MHz]
    TICK --> TIMING[nes_2c02_timing]
    TICK --> CPUCLK[6502 clock: one edge per three dots]

    CPU[mos_6502] --> MAP[nes_cpu_map]
    MAP --> RAM[2 KB internal RAM]
    MAP --> PPUREGS[nes_ppu_regs]
    MAP --> JOY[nes_joypad]
    MAP --> PRG[nes_prg_rom]

    PPUREGS --> VGA[nes_vga_bg_test]
    VGA --> VGAPINS[VGA pins]
    CPU --> DBG[LEDs and simple board debug]
```

## NES CPU Memory Map Contract

Implemented in `nes_cpu_map.sv`:

| Region | Function |
|---|---|
| `0x0000-0x1FFF` | 2 KB internal RAM mirrored |
| `0x2000-0x3FFF` | PPU register window mirrored |
| `0x4016` | Joypad 1 serial read |
| `0x4017` | Joypad 2 serial read |
| `0x6000-0x7FFF` | Cartridge PRG RAM |
| `0x8000-0xFFFF` | Cartridge PRG ROM through mapper 0, mapper 1, mapper 2, mapper 3, or mapper 4 |

## NES ROM Compilation

The repository supports direct source compilation to iNES ROM via cc65.
Requires `cl65`, `ca65`, and `ld65` on `PATH`.

### Build from source

Compile a 6502 assembly program:

```bash
make nes_build NES_SRC=sw/nes_examples/color_tiles.s
```

Compile C source (with cc65 NES runtime):

```bash
make nes_build NES_SRC=sw/nes_examples/hello_nes.c
```

### Convert supported ROM to FPGA SVH

Convert any supported iNES mapper-0 through mapper-4 ROM for simulation or FPGA
integration:

```bash
make nes_rom NES_ROM=/path/to/rom.nes
```

Outputs:
- `hdl/nes_cart_data.svh` — mapper number and PRG init-file `` `define``s for `nes_cart`
- `hdl/nes_prg_data.hex` — `$readmemh`-format PRG bank data
- `sw/out/nes_rom_manifest.txt` — ROM metadata (mapper, banks, SHA256, vectors)

## FPGA Utilization and Timing

No current fitted resource or timing report exists for the NES. The ZedBoard
image builds (`iadtm_fpga/xilinx/zedboard_xc7z020/nes`, 2026-12-05) but has not run
on the board; the QMTECH EP4CGX150 has no NES wrapper yet (`HW-026`).

The RZRD EP4CE6 (`EP4CE6E22C8`) Quartus project was removed on 2026-12-06: the
EP4CE6 is too small for the NES. Its last recorded result was analysis and
elaboration only; Quartus 18.0 did not finish synthesis of the asynchronous
renderer lookup arrays in `hdl/nes_vga_bg_test.sv`, and the EP4CE6 fits on record
predate Gates J-V.

## Compatibility ROM Gate

Run the Level O mapper-0 compatibility suite:

```bash
make nes_compat_check
```

The gate builds and tests `hello_nes`, `color_tiles`, `bounce_ball`, and the
self-authored `syn/public_domain_smoke.nes` baseline. Each ROM must enter its
reset vector, execute at least six unique instruction addresses within 1.2
million board clocks, and produce a VGA vertical-sync pulse.

Additional licensed or public-domain NROM images can be appended without adding
them to the repository:

```bash
make nes_compat_check \
  NES_EXTRA_COMPAT_ROMS="/path/to/test-one.nes /path/to/test-two.nes"
```

External images must satisfy the converter's supported mapper and PRG-size limits.
Commercial ROM images are not included in the repository.

## Trace Parity Gate

Run the focused Level P check:

```bash
make nes_trace_parity_check
```

The gate rebuilds `smoke_progress.s`, compares the first 64 top-level CPU
instruction fetches against `hvl/reference/smoke_progress_fetch.trace`, and
continues for six million board clocks. It requires at least 500,000 instruction
fetches, 100,000 CPU writes, the expected `$0002 = $5A` write, and active VGA
vertical sync. The golden PC/opcode sequence is derived from the checked-in
assembly source and its cc65 assembler listing, not captured from the RTL.

## FPGA Simulation & Video Capture

The testbench includes a direct pixel-capture BFM that writes VGA output to a
PPM bitmap file during simulation. No VCD dump is required; the frame buffer is
captured in simulation memory and written as binary PPM at the end of the run.

## Boot Correctness Criteria

The staged NES bring-up flow is considered boot-correct when all of the
following are true in simulation:

1. ROM reset vector resolves to the expected entry point.
2. First instruction fetch occurs at that reset-vector address.
3. Program counter shows forward progress (minimum unique fetch addresses).
4. Directed CPU bus-side effect checks pass for deterministic smoke ROMs.
5. VGA path remains active (at least one `vsync`) during run.

Use the deterministic smoke target to validate criteria 1-4 quickly:

```bash
make nes_sim_smoke
```

Run the full Level A gate (smoke + color video + bounce video):

```bash
make nes_level_a
```

Run the Level A+ gate (Level A + directed PPU register semantics):

```bash
make nes_level_a_plus
```

Run the Level B gate (Level A + directed PPU register semantics):

```bash
make nes_level_b
```

Run the Level C gate (Level B + directed joypad serial semantics):

```bash
make nes_level_c
```

Define Level D as the next roadmap gate after Level C: directed OAM register
checks. The executable boundary is CPU-visible OAM semantics (`$2003/$2004`),
including address writes, data writes, auto-increment behavior, and the basic
register-side state needed before sprite evaluation/rendering work begins.
Sprite overflow, sprite-0-hit behavior, and a real sprite renderer remain
later follow-on items.

Level E established the directed sprite evaluation/rendering boundary. Its
coverage includes sprite fetch/evaluation behavior, sprite attributes and
position handling, sprite-0-hit and overflow checks, and visibility in the
staged renderer. The native-dot path now adds secondary-OAM clear/evaluation,
hardware overflow indexing, and boundary-dot status coverage.

Define Level G as the next roadmap gate after Level F: sprite
evaluation/rendering checks against the real background pipeline. The intended
boundary is OAM-based sprite fetch and selection, sprite attribute decoding,
priority handling, sprite-0-hit detection, overflow behavior, and visible
sprite output mixed with the background renderer.

Define Level H as the completed gate after Level G: APU bring-up and audio
validation. The intended boundary is CPU-visible APU register behavior,
basic pulse/triangle/noise/DMC output plumbing, and enough audio path coverage
to run ROMs that expect NES sound hardware.

Run the Level E gate (Level D + staged sprite visibility):

```bash
make nes_level_e
```

Run the Level F gate (Level E + real background pipeline checks):

```bash
make nes_level_f
```

Run the Level H gate (Level G + APU/audio checks):

```bash
make nes_level_h
```

Use the color-tile video helper directly to exercise the CHR-backed tile path:

```bash
make nes_color_video
```

The staged sprite visibility check validates that OAM writes can place a
visible sprite-0 overlay into the renderer output:

```bash
make nes_sprite_check
```

The directed PPU register check validates staged CPU-visible behavior for
`$2000-$2007` including control/mask writes, scroll/address latch sequencing,
PPUSTATUS vblank clear semantics, PPUDATA buffered reads, palette reads, and
NMI enable behavior:

```bash
make nes_ppu_regs_check
```

The directed joypad check validates strobe/latch/shift behavior for `$4016`
style serial controller reads, including bit order and post-shift high-fill:

```bash
make nes_joypad_check
```

### Run video simulation

Simulate the color_tiles demo ROM with VGA frame capture (default: 6M board clocks):

```bash
make nes_sim_video
```

Expected pass indicators include:
- Reset vector resolved to the ROM entry point (for current demo ROM: `0x8010`).
- First instruction fetch occurring from that same entry address.
- Testbench summary reporting pass with frame capture output.

Or with a custom ROM and cycle count:

```bash
make nes_sim_video NES_ROM=/path/to/rom.nes NES_VIDEO_CYCLES=20000000
```

The target:
1. Builds/converts the ROM.
2. Compiles Verilator RTL.
3. Runs the simulation with the pixel-capture BFM.
4. Writes `sw/out/nes_frame.ppm`.
5. Converts to `sw/out/nes_frame.png` using Python stdlib.

### Pixel-Capture BFM Details

Located in `hvl/nes_fpga_rom_tb.sv`, the BFM:
- Monitors `vga_hsync`, `vga_vsync`, `vga_r`, `vga_g`, `vga_b` directly.
- Triggers frame capture on the selected `vsync` edge.
- Samples pixel RGB on each pixel-clock rising edge within the visible area.
- Writes framebuffer as P6 binary PPM at end of simulation.

### PPM to PNG Conversion

The `sw/nes_tools/ppm_to_png.py` tool converts binary PPM frames to PNG using
only Python stdlib:

```bash
python3 sw/nes_tools/ppm_to_png.py sw/out/nes_frame.ppm sw/out/nes_frame.png
```

## Software Examples

- `sw/nes_examples/hello_nes.c` — minimal cc65 hello-world
- `sw/nes_examples/color_tiles.s` — 6502 ASM tile/palette demo

## Legacy SDRAM Monitor

The original SDRAM boot OS layer remains available as a secondary flow:

```bash
python3 sw/sdram_os/monitor_generator.py \
  --boot-rom-out hdl/boot_rom_ahb.sv \
  --out-dir sw/out
```

## Make Targets

| Target | Purpose |
|--------|---------|
| `make nes_build NES_SRC=...` | Compile ROM source (C or ASM) |
| `make nes_from_src NES_SRC=...` | Build + convert ROM to SVH |
| `make nes_hello` | Quick build of hello-world example |
| `make nes_rom NES_ROM=...` | Convert existing iNES ROM to SVH |
| `make nes_sim` | Run RTL simulation with ROM |
| `make nes_sim_smoke` | Run deterministic smoke ROM with reset-vector/PC-progress/write checks |
| `make nes_sim_video` | Run simulation with VGA frame capture to PNG |
| `make nes_mapper4_integrated_check` | Generate and run the full-system integrated MMC3 regression |
| `make nes_gate_s_check` | Run native 2C02 register, sprite-evaluation, pixel-boundary, palette, and frame checks |
| `make nes_gate_t_check` | Run CPU unit/integration/opcode/bus-cycle checks plus OAM/DMC DMA and interrupt integration |
| `make nes_gate_u_check` | Run per-cycle APU state, fixed-window audio, legacy Level L, DMC DMA, and interrupt checks |
| `make nes_gate_v_check` | Run cartridge metadata, four-screen, trainer, persistence, mapper 0/1/2/3/4/7, and integrated MMC3 checks |
| `make nes_level_a` | Run Level A gate: smoke + color video + bounce video |
| `make nes_level_a_plus` | Run Level A+ gate: Level A + directed PPU register checks |
| `make nes_ppu_regs_check` | Run directed unit checks for `$2000-$2007` register semantics |
| `make nes_level_b` | Run Level B gate: Level A + directed PPU register checks |
| `make nes_joypad_check` | Run directed joypad serial interface checks (strobe/latch/shift) |
| `make nes_level_c` | Run Level C gate: Level B + directed joypad behavior checks |
| `make nes_level_c_plus` | Run Level C+ gate: Level C + directed OAM register checks |
| `make nes_oam_check` | Run directed OAMADDR/OAMDATA register checks |
| `make nes_level_d` | Run Level D gate: Level C + directed OAM register checks |
| `make nes_level_d_plus` | Run Level D+ gate: Level D + staged sprite visibility checks |
| `make nes_sprite_check` | Run staged sprite visibility checks |
| `make nes_level_e` | Run Level E gate: Level D + staged sprite visibility checks |
| `make nes_color` | Build the color_tiles demo ROM and generate `hdl/nes_cart_data.svh` |
| `make nes_color_video` | Run `nes_sim_video` using the color_tiles demo ROM |
| `make nes_level_f` | Run Level F gate: Level E + real background pipeline checks |
| `make nes_ppu_timing_check` | Run directed loopy-scroll, vertical increment, and fine-X timing checks |
| `make nes_level_j` | Run Level J gate: Level I + directed PPU timing checks |
| `make nes_level_k` | Run Level K gate: Level J + pattern-backed sprite parity checks |
| `make nes_level_l` | Run Level L gate: Level K + frame-sequenced APU behavior checks |
| `make nes_oam_dma_check` | Run directed 256-byte OAM DMA, wrap, stall, and held-write checks |
| `make nes_dmc_dma_check` | Run directed DMC fetch, CPU stall, address advance, and open-bus checks |
| `make nes_level_m` | Run Level M gate: Level L + OAM and DMC DMA checks |
| `make nes_interrupt_check` | Run directed frame IRQ, DMC IRQ, and simultaneous PPU NMI/APU IRQ checks |
| `make nes_level_n` | Run Level N gate: Level M + directed interrupt checks |
| `make nes_compat_check` | Run reset-vector, PC-progress, and VGA-liveness checks across local and optional external NROMs |
| `make nes_level_o` | Run Level O gate: Level N + mapper-0 compatibility suite |
| `make nes_trace_parity_check` | Run source-derived fetch-trace comparison and long-run activity checks |
| `make nes_level_p` | Run Level P gate: Level O + trace parity and long-run checks |
| `make nes_cart_check` | Run directed cart PRG RAM and mapper-0 PRG mirroring checks |
| `make nes_mapper2_check` | Run directed mapper-2 UxROM PRG bank-switch checks |
| `make nes_level_q` | Run Level Q gate: Level P+ plus cart and mapper-2 checks |
| `make nes_level_p_plus` | Run Level P+ gate: compatibility-focused regression checks plus ROM/Quartus validation when available |
| `make clean` | Remove build artifacts, Verilator, and temp files |

## Open Items for Production-Accurate FPGA

The core has strong directed subsystem evidence, but “production accurate” is
reserved for the point where Gates W-Z are closed together. Passing R-V does
not substitute for game-level compatibility or target-hardware qualification.

### Verified Baseline

- Gates R-V provide executable coverage for integrated MMC3 behavior, native
  2C02 hardware quirks, official-opcode CPU/bus timing, DMA alignment,
  interrupt routing, NTSC APU sequencing, DMC fetch/output behavior, and
  nonlinear audio output.
- Supported cartridge logic currently includes mappers 0, 1, 2, 3, 4, and 7,
  PRG RAM, generated PRG/CHR images, mapper-controlled and four-screen
  mirroring, trainer loading, persistent battery saves, discrete bus conflicts,
  and CHR ROM-versus-RAM write policy.
- The hardware top includes authoritative 2C02 raster timing and the current
  mapper-aware VGA renderer. The native 256x240 framebuffer composition path
  remains a simulation reference and is intentionally shown separately in the
  top-level diagram.
- Historical EP4CE6 and Basys 2 implementation results prove earlier revisions
  fit and met timing. They are not current closure evidence for the post-Gate-U
  hierarchy.

### Remaining Accuracy Gates

| Gate | Production Risk Still Open | Required Evidence |
| --- | --- | --- |
| W: System Golden Parity | Closed 2026-11-28. A divergence inside the CPU shows at the next bus event, not on the cycle it happens; the bus debug window covers the gap. The goldens record a core with `BUG-064`, so fixing it means re-recording them. | None for the gate; re-record with `make nes_gate_w_record` after each reviewed timing change. |
| X: Public Conformance | Repository fixtures do not establish broad compatibility with licensed public CPU/APU/PPU and mapper suites or known games, and `BUG-064` would fail the CPU timing tests today. | Recorded ROM provenance, expected signatures, repeatable commands, and no unreviewed failures. |
| Y: Reproducible CI and Coverage | Clean-checkout CI runs every check through Gate W, and the quirk matrix marks each behaviour covered, partial, golden only, blocked, not covered or unsupported. The Gate X ROM runs are in `nes_ci_gate.yml` (`nes-gate-x`, 2026-12-06, four shards since its first run hit the job time limit) but have not passed there yet. | A green `nes-gate-x` run; close the matrix's Not covered and Partial rows. |
| Z: FPGA Qualification | Current post-U fit, timing, resources, audio output, controller input, and sustained video behavior are unverified on every supported board. | Reproducible synthesis/fit/STA reports and hardware captures for each supported target, with deviations documented as compatibility limits. |

### Toolchain Constraint

Quartus 18.0 full synthesis can spend an unbounded amount of time optimizing
the renderer's asynchronously read lookup arrays after successful elaboration.
The board Makefile no longer has a bounded analysis target (`synth_check`).
Gate Z still requires a completed synthesis run, fit/resource/timing reports,
and board evidence; analysis/elaboration alone is not closure.

## Revision History

| Date | Commit | Area | Summary |
|------|--------|------|---------|
| 2026-06-26 | 930f1591 | Scaffold | Created the initial NES and SMS FPGA top-level project structure. |
| 2026-06-26 | 759edae9 | Tooling | Added `nes_hello` flow and fixed EP4CE6 NES Quartus build issues for early bring-up. |
| 2026-06-26 | f644dfb1 | Build | Updated project build and Quartus configuration for the NES path. |
| 2026-06-26 | 795ee4cf | Input | Expanded joypad mapping to the full NES controller button set. |
| 2026-06-26 | 1e27daf0 | PPU | Implemented PPUDATA read buffering and VRAM address auto-increment behavior. |
| 2026-06-26 | 37b66da0 | PPU | Added palette mirroring behavior in the video memory model. |
| 2026-06-26 | eaa1f751 | Simulation | Added NES ROM simulation flow and fixed 6502 reset-vector boot behavior. |
| 2026-06-26 | 13145ece | Simulation | Added direct pixel-capture BFM and fixed vblank timing behavior. |
| 2026-07-03 | 16bdebad | Closure | Updated FPGA build/timing path and resolved EP4CE6 NES synthesis/fitter integration issues. |
| 2026-07-03 | e8bcbca4 | Closure | Fixed PRG ROM inference and fit closure on EP4CE6 by adding explicit PRG ROM handling and a fit-safe VGA bring-up path. |
| 2026-07-04 | 74ebd525 | Docs | Restructured the NES README to match the SMS README layout more closely, while keeping all completed items consolidated in revision history. |
| 2026-07-10 | 888054ba | Audio/Docs | Added the Level H APU bring-up gate, CPU-visible audio path, and updated the NES ladder documentation. |
| 2026-08-01 | 5822073c | PPU/Verification | Completed Level J with loopy-style scroll state, scanline vertical increments, fine-X cross-tile selection, and a directed timing gate. |
| 2026-08-01 | de1dd654 | Sprite/Verification | Completed Level K with CHR-backed 8x8/8x16 sprites, flips, OAM/background priority, sprite-0 hit, overflow behavior, and directed parity checks. |
| 2026-08-01 | 126fee28 | APU/Verification | Completed Level L with frame-sequenced envelopes, sweeps, length and linear counters, noise modes, DMC output behavior, IRQ semantics, and directed checks. |
| 2026-08-01 | ba444bed | DMA/Verification | Completed Level M with OAM DMA, DMC memory fetch and CPU bus stealing, DMA arbitration, open-bus retention, directed checks, and bounded Quartus elaboration. |
| 2026-08-01 | 752fc05f | Interrupts/Compatibility | Completed Levels N and O with independent NMI/IRQ behavior, directed interrupt checks, and a four-ROM mapper-0 compatibility gate. |
| 2026-08-01 | 1bddaea7 | Parity/Verification | Completed Level P with a source-derived golden fetch trace and six-million-clock CPU activity, RAM side-effect, and VGA-liveness checks. |
| 2026-09-01 | 7cb94bf0 | NES Accuracy/Verification | Added 2A03 decimal-disable behavior, PRG RAM, PPUSTATUS sprite/open-bus bits, corrected OAMDATA read semantics, CHR ROM/RAM write policy, mapper-2 UxROM PRG banking, and directed checks for the new behavior. |
| 2026-09-02 | 7cb94bf0 | 2C02 Timing/Verification | Added an independently validated NTSC raster timing owner with 341-dot scanlines, 262-line frames, dot-accurate vblank edges, visible pixels at dots 1-256, background-fetch windows at dots 1-256 and 321-336, and odd-frame dot skipping. |
| 2026-09-02 | 12ee77be | 2C02 Phase Integration | Instantiated the 2C02 timing owner at the console level, made its vblank authoritative for CPU-visible NMI timing, and replaced the fixed PPU divider with a fractional NTSC-rate phase accumulator. |
| 2026-09-02 | 7cb94bf0 | MMC1/Verification | Added mapper-1 MMC1 serial register handling, four PRG banking modes, ROM-converter acceptance, cartridge selection, and directed serial/PRG banking checks. |
| 2026-09-02 | 7cb94bf0 | MMC1 CHR/Integration | Preserved multi-bank CHR data, routed MMC1 CHR and mirroring state through the CPU/cartridge/top-level path, and applied banked addressing to background, prefetch, sprite, and CPU pattern-table accesses. |
| 2026-09-02 | 0fbe740b | MMC1 Sprite/Verification | Corrected MMC1 8x16 sprite bank addressing and added a four-bank directed Level K regression proving CHR bank 1 supplies the rendered sprite pattern. |
| 2026-09-02 | 8da1082e | PPU Status/Verification | Latched sprite-overflow status across scanlines and added a directed regression proving the CPU-visible status persists after the evaluation scanline. |
| 2026-09-02 | 8da1082e | Sprite-0 Status/Verification | Latched sprite-0 hit status through the frame, cleared it at pre-render, consolidated its sequential ownership, and added persistence coverage. |
| 2026-09-02 | 8da1082e | MMC1 Protocol/Verification | Replaced MMC1 shift-register sentinel completion with an explicit five-write counter, preserving reset-on-bit-7 behavior and validating serial PRG/CHR register commits. |
| 2026-09-02 | 611339f9 | 2C02 Framebuffer/Verification | Added the simulation-first native 256x240 RGB framebuffer transport, frame-ready signaling, and directed native-coordinate pixel read/write checks independent of VGA timing. |
| 2026-09-02 | 39e9c916 | 2C02 Native Raster/Verification | Composed timing, background/sprite pixel production, and framebuffer writes into the native reference path, with end-to-end RGB frame-readback validation. |
| 2026-09-02 | c1c47223 | Native PPU Pixel/Verification | Added native background/sprite RGB production, MMC1-aware CHR fetches, PPUMASK grayscale/emphasis processing, and full timing-to-framebuffer composition checks. |
| 2026-09-02 | 2a80dc09 | CNROM/Verification | Added mapper-3 CNROM PRG compatibility, CHR bank register handling, native renderer bank routing, and directed PRG/CHR bank checks. |
| 2026-09-02 | dc6007b6 | CNROM Pixel/Verification | Added native bank-0/bank-1 CHR pixel regression coverage and corrected the CNROM 8 KB bank offset in background and sprite fetch addressing. |
| 2026-09-02 | dc6007b6 | AxROM/Verification | Added mapper-7 AxROM 32 KB PRG bank selection, one-screen mirroring state, and directed PRG/mirroring checks. |
| 2026-09-04 | f82fa9c9 | Gate R: Integrated MMC3 | Added a deterministic mapper-4 ROM fixture and full-system regression covering both PRG modes, all eight CHR windows in both CHR modes, mirroring, filtered A12 IRQ delivery, CPU vector entry, and `$E000` acknowledgement. |
| 2026-09-04 | cdab31e9 | Gate S: PPU Hardware Quirks | Added native-dot secondary-OAM clear/evaluation and overflow-bug indexing, rendering-time OAM reads and deterministic decay, exact sprite-0 and left-edge boundaries, palette aliases, grayscale/emphasis reference checks, PPU open-bus edges, and a four-part executable regression. |
| 2026-09-04 | aff36f31 | Gate T: CPU and Bus Fidelity | Added 2A03 operand and branch cycle scheduling, indexed wrong-page reads, NMOS RMW original/final writes, instruction-boundary IRQ/NMI acceptance, 513/514-cycle OAM DMA, 3/4-cycle DMC alignment, and `nes_gate_t_check`; all 74 official-opcode regressions pass and undocumented opcodes remain explicitly out of scope. |
| 2026-09-04 | 7c0306dd | Gate U: Sample-Accurate APU | Added NTSC four/five-step frame edges and delayed `$4017` resets, hardware-cadence pulse/triangle/noise/DMC units, pulse duty and sweep mute behavior, buffered DMC get/put overlap with loop/IRQ handling, nonlinear pulse/TND mixing, an expansion-audio hook, and `nes_gate_u_check` with per-cycle state plus a fixed 256-cycle output hash. |
| 2026-09-04 | aca098f8 | Gate V: Cartridge and Persistence | Added discrete mapper bus conflicts, corrected AxROM bank sizing and bit-4 one-screen selection, four-screen VRAM in both renderers, trainer and battery-save startup images, raw save conversion, cross-process persistence checks, explicit mapper policy, and `nes_gate_v_check`; corrected PPUDATA bus-cycle timing exposed by the integrated MMC3 ROM. |
| 2026-10-13 | e235f1f6, 407431e6 | FPGA Synthesis | Added the shared `xilinx_synth` / `altera_synth` targets, with `FPGA_SYNTH_TOP` naming the eight blocks the unit filelist carries (the `nes` top needs generated ROM data and is built from a board target). Added `nes_2c02_sprite_eval.sv` to the filelist: `nes_2c02_background` instantiates it. |
| 2026-10-13 | 948239d9 | 2C02 Native Raster: Synchronous Reads | `nes_2c02_background` evaluated all 64 sprites and their pattern bytes within one dot from asynchronously read memories, which Quartus could not synthesize. It is now a two-clock pixel pipeline (nametable read, then pattern read), with sprites prepared one scanline ahead: the OAM is scanned from dot 65 for the first eight sprites of the next scanline, their pattern bytes are fetched from dot 257, and the set takes effect at dot 0. The pixel formulas are unchanged. `nes_2c02_framebuffer` registers its read. Renderer outputs are two clocks later and framebuffer reads one clock later; a scanline's sprites are latched during the scanline before; a pattern address beyond the storage wraps. `nes_2c02_background_tb` runs a free-running raster with the same stimulus and expected values, and `nes_2c02_framebuffer_tb` waits a clock before reading. Checked against the original renderer side by side with each frame's memories and settings static: 600 random frames (50.3 million per-clock comparisons) and a slower, irregular PPU tick (10.5 million) with no mismatch. All eight blocks complete synthesis on both tools. The original's 11-bit attribute address and off-screen sprite-0 hits are kept (BUG-012); the pattern storage maps to LUT RAM in Vivado (HW-021). |
| 2026-11-01 | (pending) | 2C02 Native Raster/BUG-012 | Corrected the attribute fetch address to 12 bits, placing the attribute table at page offset `0x3C0` with the coarse-tile quadrant offset. Sprite-0 hit now requires the pipelined visible signal and a dot from 1 through 255, excluding x=255 and post-visible dots. The renderer test checks the `0x3C0` base, opaque overlaps at dots 256-263 and on vblank scanline 240, and the absence of hits there. `make -C iadtm_ip/units/consoles/nes verilator_all TOPS=nes_2c02_background` passes under Verilator 5.052. `BUG-012` is removed from `ISSUES.md`. |
| 2026-11-01 | (pending) | ASIC Preparation | `nes_ppu_regs.sv` clears OAM in its reset loop with nonblocking assignments (it used blocking `=` inside the clocked block), so `make librelane_prepare` passes. The `nes_ppu_regs` bench and the Cmod A7 `nes_ppu_regs_check` pass. Part of VER-018. |
| 2026-11-28 | f386c443 | Gate W: System Golden Parity / BUG-062 | CPU reads of work RAM returned the byte from two cycles earlier: `nes_cpu_map` registered the read address and `nes_cpu_ram` registered the data, while the 6502 core takes read data in the cycle it drives the address. Programs that read RAM back, and every `RTI`, went wrong; no fixture read RAM, so nothing failed. Work RAM now reads and writes on the falling edge of the CPU clock with the unregistered bus address, and OAM DMA latches the byte in its get cycle instead of relying on the two-cycle delay. Added the CPU-cycle-stamped event trace and bus debug window to `nes_fpga_rom_tb`, a sample-by-sample Gate U audio window, the `gate_w_system.s` fixture and `nes_gate_w_system_check`, and a same-cycle RAM read check to `nes_oam_dma_tb`; Gate W is complete. Opened `BUG-063` (CPU-to-PPU clock ratio) and `BUG-064` (6502 bus-cycle sequences). |
| 2026-11-28 | 04285920 | CPU/PPU Clock Ratio / BUG-063 | The CPU ran one cycle per 25 MHz system clock while the PPU advanced 0.215 dots per clock, about 14 times too fast against the PPU (a frame was about 416,000 CPU cycles). `nes.sv` now keeps the PPU dot tick, `nes_2c02_timing` and the VGA renderer on the 25 MHz system clock and derives the CPU clock from the dot tick, one rising edge per three dots (1.79 MHz on average); the CPU side (the 6502 and `nes_cpu_map` with the APU, DMA, mappers and work RAM) runs on it and leaves reset after three of its edges. A frame is 29,781 CPU cycles. `nes_fpga_rom_tb` captures pixels on the system clock; the Gate W goldens are re-recorded (the smoke ROM's PC/opcode stream is unchanged; the MMC3 scanline IRQ now arrives at CPU cycle 789, not 1,498), and `nes_trace_parity_check`'s fetch and write minimums are scaled to the real CPU rate. |
| 2026-11-28 | cfec1f27 | Gate Y: Clean-Checkout CI and Coverage | Added `make nes_sim_all` (the 24 board checks, one log each, summary of failures), `.github/workflows/nes_ci_gate.yml` (unit benches and `nes_sim_all` from a clean checkout with Verilator 5.052 built from its tag and cached; Ubuntu's 5.020 hits an internal error on `nes_2c02_background.sv` and `nes_vga_bg_test.sv`; fails if a tracked file changed; uploads logs) and [doc/NES_QUIRK_COVERAGE.md](doc/NES_QUIRK_COVERAGE.md). Gate Y stays partial until Gate X's ROM runs join the workflow. |
| 2026-11-28 | 70896c35 | Gate X: Public Test ROMs | Added the public-ROM mode to `nes_fpga_rom_tb` (blargg's `$6000` protocol with reset presses, zero-page `$F8`, on-screen text read from the nametable, and `nestest.log` state comparison), `nes_public_rom_check` (one ROM per build directory, so ROMs build in parallel and the tracked headers stay untouched; `nes_ines_to_cart.py --absolute-paths`), `fetch_test_roms.py`, `run_gate_x.py`, the ROM manifest and the known-failures list. First full run: 24 of 86 pass. The system reset synchronizer now asserts asynchronously, so a second reset reaches the CPU. |
| 2026-11-28 | 79d259fa | 6502 Cycle Counts / BUG-064 | Gate X's `instr_timing` and `nestest` drove the fixes in `mos_6502`: `JSR` 6 cycles and no longer writing P, `PLA`/`PLP` 4 and `RTS` 6 through a dummy stack read (new `S_STACK_DUMMY`), `RTI` 6, `BRK` 7 and `JMP` 3 (PC loaded from the data bus in the high-byte cycle), `JMP (ind)` 5, zero-page,X read-modify-write 6, `STA (zp,X)` 6 and no longer writing its pointer's low byte in the index cycle, IRQ pushing P with B clear, and a 7-cycle reset that leaves S at $FD. `nestest` matches all 5,003 official-opcode states and its cycle counts; Gate X: 27 of 86 pass. The Gate W goldens are re-recorded (the smoke ROM's instruction stream is unchanged). |
| 2026-12-06 | 651ef365 | Gate X in CI; Questa Cross-Check | `nes_ci_gate.yml` gains a `nes-gate-x` job (ROMs fetched and cached, `run_gate_x.py -j $(nproc)`, results and logs uploaded). Running the suite on Questa 2021.1 beside Verilator found: `nes_apu` dropped a `$4017` write landing on the cycle the previous write's delay expired (the countdown's later nonblocking assignment won), so `01.len_ctr` saw one length clock instead of two depending on CPU-cycle parity; the countdown now comes first. `nes_vga_bg_test` never reset or cleared the PPUSTATUS sprite-overflow flag; it now clears at the pre-render line with sprite 0 hit. `nes_fpga_rom_tb`: `repeat (sim_cycles)` truncated to 32 bits so `official_only`'s 3000-frame budget ended the run at once (now a 64-bit loop; it passes), `public_enabled` was used before its declaration, the event cycle counter started at X, and the nestest check required unwritten RAM to read `$00`. `nes.sv`: the CPU clock rose on the system-clock edge on which the PPU timing changes, so CPU-side flops sampled vblank, dot and A12 as they changed (a simulator-dependent result and an FPGA hold race); `r_cpu_clk` now copies the waveform (`r_cpu_clk_pre`) on the falling edge, and the ZedBoard XDC's generated clock moves to edges 2, 10, 28. `nes_cart`: mapper 0, 1, 2, 3, 5 and 7 builds left MMC3 outputs undriven (`w_mapper4_active` and banks); they are tied off. Questa and Verilator now agree on every Gate X verdict; `make nes_public_rom_questa` and `run_gate_x.py --sim questa` run the suite on Questa. Gate X: 30 of 87; `nes_sim_all`, the Gate W goldens and the unit benches unchanged. |
| 2026-12-06 | _pending_ | EP4CE6 Removed | The EP4CE6 is too small for the consoles: the NES Quartus project (`qmtech_ep4cgx150/nes/syn`) and `make nes_ci` are removed, the smoke ROM moves to `qmtech_ep4cgx150/nes/rom/`, and the unreferenced `sw/sdram_os` copy, `sw/Makefile` and the EP4CE6 bring-up documents go. The NES boards are the ZedBoard and the QMTECH EP4CGX150 with its I/O board; one is enough for `HW-026`. |
| 2026-12-06 | _pending_ | Gate X: 65 of 87 / BUG-064 | The vblank flag sets, clears and suppresses to the PPU clock, NMI is sampled in phi2, and `$2001` rendering enable reaches the 2C02 a dot early (odd-frame skip); APU frame sequencer, length-counter and DMC timing fixes; MMC3 A12 follows the real fetch pattern with a 4-cycle low filter, sampled once per CPU cycle; `mos_6502` rev 1.8 polls interrupts as the NMOS part does (NMI hijacking, no poll after an interrupt or in a taken same-page branch's last cycle). Gate W, smoke-progress and MMC3 goldens re-recorded; CI's `nes-gate-x` job runs in four shards. |
| 2026-12-06 | _pending_ | Gate X: 68 of 87 / Unofficial Opcodes | `mos_6502` rev 1.9 executes the NMOS unofficial opcodes (`UNDOCUMENTED`, default 1); `run_gate_x.py` checks `nestest` through its whole log (8,991 states and cycles). `cpu_dummy_writes_oam`, `1-instr_timing` and `04-dummy_reads_apu` pass. |
| 2026-12-07 | _pending_ | Gate X: 69 of 87 / MMC3 Revision | `nes_mapper4` gains `REVISION` (`"B"` by default, `"A"` for the NEC MMC3A, whose reload to 0 sets the IRQ only after a `$C001` write), set from `NES_CART_MMC3_REVISION`, which `nes_ines_to_cart.py` writes for mapper 4 (NES 2.0 submapper 4, or `--mmc3-revision`). `gate_x_roms.tsv` gains a `cart` column; `6-MMC3_alt` builds as revision A and passes. |
| 2026-12-01 | 6fd9c740 | 2C02 Native Raster: Block RAM (HW-021) | `nes_2c02_background`'s pattern storage had three read ports (background low plane, high plane, sprite fetch), which Vivado mapped to LUT RAM. It is now two memories split on address bit 3 (`r_chr_lo`, `r_chr_hi`), each with one write port and one registered read port. The sprite fetch borrows both read ports for eight clocks from dot 257, reading a slot's two planes together, while the background pipeline is reading off-screen dots (257 onwards). `nes_2c02_framebuffer` stores each pixel's 9-bit colour (`i_pixel_color`: PPUMASK emphasis bits 7:5 and the palette index after greyscale) instead of 24-bit RGB and converts it on read; the renderer adds `o_pixel_color`, and the palette functions are in `hdl/nes_2c02_rgb.svh`. Outputs and latencies are unchanged. Vivado (`xc7a35t`, CHR RAM, one bank), `nes_2c02_reference`: 50 of 50 block RAM tiles (framebuffer 48, nametable and OAM pushed to LUT RAM) to 21.5 (framebuffer 18, pattern planes 2), 2,097 to 1,446 LUTs; four CHR banks take 27.5 tiles. Quartus 18.0 maps the pattern planes and the framebuffer to M9K. Checked against the previous renderer and framebuffer in lockstep with random memories, settings and vblank CHR/nametable/palette/OAM port writes each frame: 600 frames at one tick per clock (53.2 million per-clock comparisons) and 150 with an irregular tick (39.7 million), framebuffers read at a random position every clock, no mismatch; planted faults in the sprite planes and the stored colour are caught. `nes_2c02_background_tb` and `nes_2c02_reference_tb` poke the plane arrays, and `nes_2c02_framebuffer_tb` writes colours and checks the RGB, emphasis included. |
| 2026-12-01 | 6fd9c740 | 2C02 Greyscale and CHR ROM Load | PPUMASK greyscale masked the palette index with `$3C`; the 2C02 masks with `$30`, so greyscale now gives the four greys of the palette's column 0. Fixed in `nes_2c02_rgb.svh` and in `nes_vga_bg_test` (RGB and frame-buffer index), and `nes_2c02_background_tb` checks `$16` reads as `$10`. `nes_2c02_background` now loads the cartridge's CHR ROM: `sw/nes_tools/nes_ines_to_cart.py` also writes `nes_chr_rom_planes.svh`, the ROM as direct `r_chr_lo`/`r_chr_hi` assignments (`NES_CHR_ROM_PLANES_FILE` in `nes_chr_rom_data.svh`), included in the renderer's initial block, since synthesis keeps only constant initial values. The pattern storage grows to the ROM's size when that exceeds `CHR_STORAGE_BANKS`, and a cart header without the planes file stops elaboration and simulation. `nes_2c02_background_tb` compares every stored byte with the ROM rebuilt from `NES_CHR_ROM_INIT_FILE` (the tracked `bounce_ball` CHR ROM is all zero; checked with `hello_nes` and a synthetic 8-bank CNROM cart), and Vivado and Quartus both keep the ROM contents in block RAM. |
