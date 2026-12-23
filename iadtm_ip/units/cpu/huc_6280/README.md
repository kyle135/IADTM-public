# huc_6280 — HuC6280 (PC Engine / TurboGrafx-16 CPU)

![HuC6280 — Top-Level Block Diagram](doc/huc_6280_top_level.svg)

*Current RTL hierarchy: the owned CPU core feeds an eight-MPR MMU and a shared
peripheral/read-data path for the timer, PSG, GPIO, and external bus. Core-internal
decode, execution, and interrupt sequencing are inline logic, not separate modules.
The PSG is omitted in `XILINX_ISE` builds. Source:
[`doc/huc_6280_top_level.svg`](doc/huc_6280_top_level.svg); top-level RTL:
[`hdl/huc6280.sv`](hdl/huc6280.sv).*

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

The HuC6280 is the CMOS 8-bit CPU of the PC Engine / TurboGrafx-16, designed by
Hudson Soft. It couples a Western Design Center (WDC) 65C02-derived core with
on-chip integration that the bare 65C02 never had: a memory management unit
(eight 8-bit Memory Programmable Registers mapping the 16-bit logical space into
a 21-bit / 2 MB physical space), a 6-channel programmable sound generator (PSG),
an interval timer, an 8-bit parallel I/O port, an interrupt controller, block
transfer instructions, and a software-selectable CPU speed (1.79 MHz low /
7.16 MHz high). The core adds a `T` (memory-operation) status flag on top of the
65C02 programmer's model.

## Goals

1. Build a synthesisable, behavioural HuC6280-compatible core in staged,
   verifiable steps, reusing the structural decomposition proven on
   [`mos_6502`](../mos_6502/README.md) (control FSM + separate datapath
   sub-modules).
2. Stand up the 65C02 instruction set first so early gates can be validated
   against the existing, passing 6502 test infrastructure before the HuC6280
   extensions (MMU, block moves, speed control, integrated peripherals) land.
3. Keep the external interface stable from day one: the 21-bit physical address
   bus, 8-bit bidirectional data bus, the `/CER` / `/CE7` / `/CEK` chip-enable
   decode, and the interrupt and flow-control pins (see `hdl/huc6280.sv`).
4. Add the HuC6280-specific integrated peripherals (interval timer, PSG,
   parallel I/O) only after the bare CPU core plus MMU is regression-clean.

## Current State

The HuC6280 path now owns its architectural state, decode metadata, classic
6502 execution engine, CMOS extensions, HuC6280 miscellaneous operations,
block transfers, memory management, and interrupt control. Gates 0-13 are
complete: one aggregate target passes all 73 applicable classic directed tests,
the Gate 4-8 directed suites, a HuC6280 functional ROM boot-to-pass run, and
mapped synthesis/timing closure. Gates 11-12 add the integrated timer, PSG and
parallel I/O blocks plus a wrapper-level PC Engine-style system smoke ROM. The
NMOS indirect-JMP wrap case is replaced by a directed CMOS-correct expectation.

On 2026-12-04 the TurboGrafx-16 core's first commercial HuCard showed two gaps that
every bench had missed, because they all ran on a flat memory: zero page and the
stack were at logical `$0000`/`$0100`, not the HuC6280's `$2000`/`$2100`, and the
65C02 `(zp)` mode (`$12`, `$32`, `$52`, `$72`, `$92`, `$B2`, `$D2`, `$F2`) was not
decoded. Both are fixed, and Gate 13 (`hvl/huc_6280_zp_tb.sv`) checks them. The
flat-memory benches now mirror `$2000-$21FF` onto `$0000-$01FF`, and the Gate 6
and 8 block-transfer destinations moved from `$2000` to `$3000`.

### Implemented and build-proven

- `hdl/huc6280.sv` — stable external interface integrating the owned core and
  translating its 16-bit logical bus to the 21-bit physical address bus.
- `hdl/huc_6280_regs.sv` — A/X/Y/S/P (including `T`) and PC architectural state.
- `hdl/huc_6280_inst.sv` and `hdl/huc_6280_decoder.sv` — synchronous instruction
  capture and deterministic classic/CMOS/HuC opcode metadata.
- `hdl/huc_6280_core.sv` — owned classic-6502 datapath and Moore execution FSM,
  including `TAM`/`TMA`, interrupt-resumable block transfers, and the HuC
  vector/controller behavior.
- `hdl/huc_6280_mmu.sv` — eight MPRs, logical-to-physical translation, and
  work-RAM/VDC/VCE chip-select decode.
- `hdl/huc_6280_timer.sv`, `hdl/huc_6280_psg.sv`, and
  `hdl/huc_6280_gpio.sv` — integrated timer/TIQ, six-channel wavetable/DDA PSG,
  and parallel I/O port.
- `hvl/` and `sw/` — register, decode, smoke, 73-case classic regression,
  extension-gate suites, Klaus harness, and HuC functional-ROM flow.
- `inc/` — synthesis filelist plus the 7.16 MHz timing constraint and OpenSTA
  reporting flow.

### Still missing

- Nothing in the CPU's gate ladder. The PC Engine around it (HuC6270 VDC, HuC6260
  VCE, HuCard, controller and audio output) is the
  [TurboGrafx-16 core](../../consoles/tg16/README.md), which runs on the ZedBoard.
- The six `make gate10_lint` warnings are fixed in the source (2026-12-08: `huc_6280_psg`
  drops its `timescale`, the only one among the core's files, and the timer's prescale
  terminal is sized), and the rerun has none (CHANGELOG 3.45). The mapped synthesis and
  timing, rerun on 2026-12-19 after the zero-page and `(zp)` fixes, pass (Gate 10 below).

## Design Work Spec

This section documents the design areas and the next work boundaries in the
order they should be tackled.

| Area | Current State | Next Work | Success Criteria |
|---|---|---|---|
| External interface | Full HuC6280 pin set driven by the core, MMU and peripherals (21-bit address, bidirectional `t_dat`, `/CER`/`/CE7`/`/CEK`, `/RD`/`/WR`, interrupts, `HSM`, `SYNC`, `RDY`, PSG audio). | Keep the port contract stable. | Interface unchanged. |
| Architectural state | Done (Gate 1): A/X/Y/S, P with `T`, PC. | None. | Registers reset to documented values; `T` round-trips through PHP/PLP. |
| Fetch/decode | Done (Gate 2, Gate 13 for `(zp)`): 256-entry decoder for the 65C02 base set, CMOS additions and HuC6280 opcodes. | None. | Checked against the hardware-manual opcode matrix. |
| Execution control | Done (Gates 3-6): Moore FSM, classic set, CMOS and HuC6280 extensions, block transfers. | None. | Directed regression and the Gate 4-6 suites pass. |
| ISA coverage | Done: 65C02 CMOS extensions, `T`-flag mode, block transfers, speed control, `TAM`/`TMA`; zero page at `$20xx`, stack at `$21xx`. | None. | Per-gate tests and the HuC6280 functional ROM pass. |
| Memory management | Done (Gate 7): eight MPRs, 21-bit translation, chip-select decode. | None. | All 2,048 page/bank mappings checked. |
| Interrupts / bus fidelity | Done (Gate 8): HuC vectors and priority, `$1402`/`$1403`, `SYNC`, `RDY`. | None. | Per-source entry/exit tests pass. |
| Verification | Done (Gates 9 and 13): `make gates`. | None. | `make gates` green. |
| Synthesis | Verilator lint, OSU018 mapped synthesis and pre-layout OpenSTA at 7.16 MHz (last run 2026-12-19). | Retarget when a production PDK is selected. | Zero lint warnings; timing met at 7.16 MHz. |
| Integrated peripherals | Done (Gate 11): timer/TIQ, 6-channel PSG with signed stereo outputs, parallel I/O. | None in this unit. | Register-level and instruction-level tests pass. |

### Staged Design Gates

- Gate 0: external interface and top-level skeleton.
- Gate 1: architectural state (register file A/X/Y/S/P with `T` flag, PC).
- Gate 2: fetch/decode front end (IR + 256-entry opcode decoder).
- Gate 3: 65C02 baseline execution (classic 6502 instruction set).
- Gate 4: 65C02 CMOS extensions (BRA, STZ, PHX/PHY/PLX/PLY, TRB/TSB, RMB/SMB, BBR/BBS, INC A/DEC A).
- Gate 5: HuC6280 core extensions (`T`-flag memory mode, `CSH`/`CSL` speed control, misc 6280 opcodes).
- Gate 6: block transfer instructions (TII/TDD/TIN/TIA/TAI, interrupt-resumable).
- Gate 7: memory management unit (eight MPRs, `TAM`/`TMA`, logical-to-physical translation, chip-select decode).
- Gate 8: interrupts, vectors, and bus fidelity (TIQ/IRQ1/IRQ2/NMI, interrupt controller, SYNC/RDY).
- Gate 9: verification baseline (directed regression + HuC6280 functional ROM).
- Gate 10: synthesis closure (lint-clean, mapped, timing met at 7.16 MHz).
- Gate 11: integrated peripherals (interval timer, 6-channel PSG, parallel I/O port).
- Gate 12: system bring-up (PC Engine-style memory map, real test ROMs).
- Gate 13: zero page, stack page and `(zp)` addressing.

### Completed Gates

- Gate 0: external interface and top-level skeleton (`hdl/huc6280.sv`,
  lint-clean under `verilator -Wall`, outputs in post-reset idle state).
  **Complete.**
- Gate 1: architectural state (`hdl/huc_6280_regs.sv`) with directed reset,
  write/hold, PC, and status `T`-flag round-trip checks. **Complete.**
- Gate 2: instruction register plus deterministic 256-opcode decode front end,
  including CMOS and HuC6280 extension metadata checked against the hardware
  manual matrix. **Complete.**

- Gate 3: HuC6280-owned classic-6502 FSM and datapath, with no MOS execution-core
  dependency. The smoke test, all 74 directed tests, and the Klaus functional
  ROM pass; Klaus reached the `$3469` pass loop after 127,283,467 core cycles.
  **Complete.**

- Gate 4: 65C02 CMOS extensions, including all bit-operation encodings,
  accumulator increment/decrement, stack extensions, CMOS decimal flags, and
  corrected indirect jumps. **Complete.**

- Gate 5: HuC6280 `SET` redirected ALU mode, register swaps and clears,
  `CSH`/`CSL`, `ST0`/`ST1`/`ST2`, `BSR`, and all four `TST` addressing forms.
  **Complete.**

- Gate 6: all five block-transfer modes, 16-bit and zero-length behavior,
  architectural-register preservation, and persistent state for interrupt
  resumption. **Complete.**

- Gate 7: eight MPRs, `TAM`/`TMA`, 16-to-21-bit address translation, and
  `/CER`/`/CE7`/`/CEK` decode. Directed coverage checks every MPR against all
  256 bank values and an instruction-level live-remapping flow. **Complete.**

- Gate 8: HuC vectors and priority, interrupt entry/RTI, `$1402` mask and
  `$1403` status/acknowledge behavior, transfer resumption, and stable
  `SYNC`/address under `RDY` stalls. **Complete.**

- Gate 9: architecture-selectable shared regression ROM generation, a HuC6280
  functional ROM, and one aggregate target covering every completed gate.
  **Complete.**

- Gate 10: zero-warning Verilator lint, a synthesis filelist, OSU018 mapped
  synthesis, and pre-layout OpenSTA closure at 7.16 MHz. The mapped result is
  26,493 cells, including 1,734 flip-flops, with 928,316 um2 cell area
  (2026-12-19). At a 139.665 ns clock period, worst setup slack is 125.2768 ns
  and TNS is zero.
  **Complete.**

- Gate 11: the 7-bit `/3072` interval timer, six-channel PSG register/wavetable
  engine, and parallel I/O port are integrated through translated physical
  decode. Unit and instruction-level tests cover timer reload/start/borrow,
  TIQ acknowledge, PSG channel isolation/DDA mixing, and GPIO reset/read/write.
  **Complete.**

- Gate 12: a sparse HuCard smoke ROM boots through the external `huc6280`
  wrapper, maps bank `$F8` work RAM and bank `$FF` peripherals, services TIQ,
  and reaches a stable pass PC. The harness checks reset-vector reads, PC
  progress, physical bus writes, and memory/GPIO side effects. **Complete.**

- Gate 13: zero page at `$20xx` and the stack at `$21xx` (zp stores, `PHA`,
  `JSR`, `PHP`), and `LDA`, `ORA`, `AND`, `EOR`, `ADC`, `SBC`, `CMP` and `STA`
  through a `(zp)` pointer, each two bytes long (15 checks). **Complete.**

### Roadmap Ladder

All gates are complete.

## Gate Definitions

Define Gate 1 as the architectural-state gate: the 65C02/HuC6280 programmer's
model implemented as reset-correct registers. The executable boundary is a
register file holding 8-bit A, X, Y, and S, a 16-bit PC, and the P status
register — including the HuC6280 `T` (memory-operation) flag that redirects
accumulator operations through zero page. Success criteria: a directed
register-level testbench exercises reset values and PHP/PLP flag round-trips
before any instruction execution exists.

Define Gate 2 as the fetch/decode gate: an instruction register and a
combinational 256-entry decoder. The boundary is decode only — addressing-mode,
instruction-class, width, and cycle-shape fields for every opcode, with no
execution behind them. The table must cover the 65C02 base set, the CMOS
additions, and the HuC6280-only encodings. Success criteria: table-driven checks
of the decoder outputs against the HuC6280 hardware-manual opcode matrix.

Define Gate 3 as the 65C02-baseline gate: a Moore control FSM (patterned on
`mos_6502_control_unit`) that executes the classic 6502 instruction set. This is
the keystone gate — it produces the first executing CPU and can be validated
with the proven 6502 test infrastructure (directed regression patterned on
`mos_6502/sw/run_regression.py`, then the Klaus Dormann 6502 functional ROM).
Success criteria: directed 6502 regression passes end-to-end on the HuC6280 core.

Define Gate 4 as the CMOS-extensions gate: the 65C02 additions over the NMOS
6502 — `BRA`, `STZ`, `PHX`/`PHY`/`PLX`/`PLY`, `TRB`/`TSB`, the Rockwell
`RMB`/`SMB`/`BBR`/`BBS` bit group, `INC A`/`DEC A`, and the corrected CMOS
behaviours (e.g. `JMP (abs)` page-boundary fix, decimal-mode flag handling).
Success criteria: directed per-mnemonic tests pass for every CMOS-only encoding.

Define Gate 5 as the HuC6280-core gate: the CPU-level extensions beyond the
65C02 — the `T`-flag memory-operation mode (`SET` prefix redirecting ALU ops
through a zero-page pseudo-accumulator), the `CSH`/`CSL` speed-control opcodes
selecting the 7.16 MHz / 1.79 MHz clock (reflected on `HSM`), and the remaining
miscellaneous 6280 opcodes. Success criteria: directed tests verify `T`-mode
arithmetic against zero page and confirm `CSH`/`CSL` drive `o_hsm` correctly.

Define Gate 6 as the block-transfer gate: the five 7-byte block move
instructions — `TII` (increment/increment), `TDD` (decrement/decrement), `TIN`
(increment source, fixed dest), `TIA`/`TAI` (alternating dest). Each moves a
16-bit length and must be interrupt-resumable mid-transfer. Success criteria:
directed tests cover each mode's source/dest walk, length handling, and correct
resume after an interrupt taken mid-move.

Define Gate 7 as the memory-management gate: the eight Memory Programmable
Registers (MPR0-MPR7), each mapping one 8 KB logical page (selected by logical
address bits [15:13]) to an 8-bit physical bank, forming the 21-bit physical
address on `o_adr`. Includes `TAM`/`TMA` to load/read the MPRs and the
`/CER` / `/CE7` / `/CEK` chip-enable decode from the physical bank. Success
criteria: directed tests map each page through every MPR value and confirm the
chip-select decode matches the documented physical memory map.

Define Gate 8 as the interrupt/bus-fidelity gate: the HuC6280 vector table
(`$FFF6` IRQ2/BRK, `$FFF8` IRQ1, `$FFFA` TIQ timer, `$FFFC` NMI, `$FFFE` RESET),
the NMI/TIQ/IRQ1/IRQ2 source priority order, the interrupt-controller mask and
status registers (`$1402`/`$1403`), `SYNC` asserted only during opcode fetch,
and `RDY` wait-state behaviour. Success criteria: interrupt-entry/exit directed
tests per source; the disable/status registers mask and report correctly.

Define Gate 9 as the verification-baseline gate: the harness becomes the
project's regression floor — a `sw/` directed-test flow patterned on
`mos_6502/sw/` plus a HuC6280 functional test ROM boot-to-pass run. Success
criteria: one `make` target runs the full suite green; this suite then gates
every later change.

Define Gate 10 as the synthesis-closure gate: zero-warning Verilator lint, a
filelist under `inc/`, and mapped synthesis with timing met at the 7.16 MHz
high-speed CPU clock, mirroring the `mos_6502` synthesis section. Success
criteria: documented area/timing results in this README.

Define Gate 11 as the integrated-peripheral gate: the blocks that make a
HuC6280 more than a bare 65C02 core plus MMU — the interval timer (`$0C00`
reload, `$0C01` control, generating TIQ), the 6-channel wavetable PSG
(`$0800`-`$0809`), and the 8-bit parallel I/O port (`$1000`, wired to `i_gpi` /
`o_gpo`). Success criteria: register-level directed tests for each block against
documented behaviour; the timer generates TIQ at the programmed period.

Define Gate 12 as the system bring-up gate: integrate the core into a
PC Engine-style memory map and run real test ROMs, following the staged FPGA
bring-up pattern used elsewhere in the repo. Success criteria: a smoke ROM
reaches its pass PC with reset-vector, PC-progress, and bus-side-effect checks —
the entry point for a future PC Engine board-level ladder.

## 8. Verification

The verification floor combines register/decode unit tests, directed
instruction suites, instruction-level MMU and interrupt integration tests, a
HuC6280 functional ROM, lint, mapped synthesis, and pre-layout timing.

### 8.1 Files / Components

| File / Target | Purpose |
|---|---|
| `hvl/huc_6280_*_tb.sv` | Register, decode, extension, MMU, interrupt, and functional-ROM testbenches. |
| `sw/` | Directed ROM generation, functional ROM, and system smoke-ROM artifacts. |
| `make gates` | Aggregate Gates 1-13 behavioral and synthesis-closure regression. |
| `make gate10` | Zero-warning lint, OSU018 mapped synthesis, and 7.16 MHz OpenSTA timing. |
| `make gate11` | Timer, PSG/GPIO, and instruction-level peripheral/TIQ integration tests. |
| `make gate12` | Wrapper-level PC Engine-style ROM, work-RAM, and physical-bus bring-up. |
| `make gate13` | Zero page at `$2000`, stack at `$2100`, and `(zp)` addressing. |

### 8.2 Test Cases / Workloads

The aggregate covers 73 applicable classic-6502 directed cases, Gates 4-8
extension suites, all 2,048 MPR page/bank mappings, interrupt and bus checks,
the HuC6280 functional ROM, integrated peripherals, and the system smoke ROM.
The inherited NMOS-only `JMP ($xxFF)` page-wrap
case is excluded; Gate 4 directly checks the corrected CMOS behavior instead.
The shared regression writer selects the HuC reset and BRK vectors without
changing its MOS defaults.

The Klaus harness remains available through `make gate3_klaus_compile`; its
prior run reached the `$3469` pass loop after 127,283,467 core cycles.

### 8.3 How to Run

#### Software Tools Installation

The current flow requires GNU Make, Python 3, Verilator 5.x (every gate bench is
built with it), sv2v, Yosys, OpenSTA (`sta`), and the OSU018 standard-cell library
provided by Qflow. Gate 10 takes sv2v from `/NAS/tools/sv2v/bin` or `PATH`
(`GATE10_SV2V` overrides it): Yosys 0.30 cannot read the PSG's `integer'()` casts. No target cross compiler is required; the directed software
flow emits ROM images with Python.

```bash
# Ubuntu / Debian
sudo apt-get update
sudo apt-get install -y make python3 verilator yosys opensta qflow
```

The shared build prefers Verilator 5.052 from `/NAS/tools` when available. If a
vendor or locally built tool is outside the default shell `PATH`, export its
location before running Make:

```bash
export VERILATOR_HOME=/NAS/tools/verilator/5.052
export PATH="${VERILATOR_HOME}/bin:${PATH}"
```

Gate 10 defaults to
`/usr/share/qflow/tech/osu018/osu018_stdcells.lib`. Override it for another
installation without editing the Makefile:

```bash
make gate10 GATE10_LIBERTY=/path/to/osu018_stdcells.lib
```

Check tool and library availability:

```bash
make --version
python3 --version
verilator --version
yosys -V
sta -version
test -r /usr/share/qflow/tech/osu018/osu018_stdcells.lib
```

Run the complete regression or an individual closure stage from the unit
directory:

```bash
cd iadtm_ip/units/cpu/huc_6280
make gates          # Gates 1-13
make gate10         # Lint, mapped synthesis, and timing only
make gate11         # Integrated peripheral and TIQ tests
make gate12         # System-map smoke ROM
make gate13         # Zero page, stack page and (zp) addressing
make gate10_lint    # Verilator lint only
make gate10_synth   # Mapped synthesis only
make gate10_sta     # Mapped synthesis plus OpenSTA
make clean
```

Gate 10 uses OSU018 pre-layout estimates rather than placed-and-routed signoff.
The latest result (2026-12-19, Yosys 0.30 on sv2v's output) is no lint warnings,
26,493 cells, 1,734 flip-flops, 928,316 um2 cell area, 125.2768 ns worst setup slack
at a 139.665 ns period, and zero TNS. `make gate10_synth` writes the cell counts to
`huc6280_gate10_area.log`.

The earlier result (7,380 cells, 302 flip-flops, 225,837 um2) left out the PSG: its audio
output was unconnected in `huc6280`, so synthesis removed it. The outputs are ports now.
Synthesized without flattening, the PSG is 21,325 of 26,826 cells and 1,432 of 1,735
flip-flops.

## Routed Layout on Nangate45

![huc6280 routed on Nangate45: the whole die and a close-up](doc/huc6280_layout_nangate45.png)

The core placed and routed on 2026-12-22 with OpenROAD-flow-scripts (commit `2f6e9c9bd`) and
the Nangate45 open cell library. Left, the whole die; right, a 12 x 12 µm close-up near its
centre, with the transistors under the wiring. Nangate45 is a 45 nm teaching library: it can't
be manufactured, and only its typical corner was timed.

| Metric | Value |
|--------|-------|
| Die | 313 x 313 µm |
| Cells, without fill and tap cells | 20,469 (1,717 sequential) |
| Cell area, without fill and tap cells | 33,262 µm² |
| Clock | 10 ns; inputs and outputs each given 2 ns outside the core |
| Worst setup slack | +2.48 ns |
| Worst hold slack | +0.032 ns (0.05 ns uncertainty) |
| Routing rule violations (the router's own check) | 0 |
| Electrical limits exceeded | none |

Timing uses the wiring's extracted resistance and capacitance. No sign-off design-rule or
layout-versus-schematic check was run. The picture is not refreshed by `make librelane`.

Yosys stalls when it reads the converted Verilog's register arrays (mostly the PSG's), so for this
layout they were turned into flip-flops first, with Yosys's `memory_map`.

## Revision History

| Date | Commit | Area | Summary |
|------|--------|------|---------|
| 2026-07-21 | `fd1c6e01` | Gates 0-2 | Added the external-interface skeleton, architectural-state and decode contracts, and staged gate ladder. |
| 2026-08-02 | `e9511e8e` | Gate 3 | Completed the HuC6280-owned classic execution core; passed 74 directed cases and the Klaus functional ROM. |
| 2026-08-02 | `44631c54` | Gates 4-5 | Added CMOS and HuC6280 core extensions, directed Gate 4/5 suites, speed-mode output, and aggregate verification. |
| 2026-08-02 | `8ee96e54` | Gates 6, 8-9 | Added interrupt-resumable block transfers, HuC interrupts and bus controls, architecture-aware regression vectors, and the HuC functional-ROM gate. |
| 2026-08-02 | `65c16c67` | Gate 7 | Added eight MPRs, `TAM`/`TMA`, 21-bit physical translation, chip-select decode, and exhaustive mapping/integration coverage. |
| 2026-08-02 | `58cc7105` | Gate 10 | Added lint, mapped synthesis, and 7.16 MHz timing closure. |
| 2026-08-02 | `0e3394b5` | Gate 11 | Added the interval timer, PSG, GPIO, translated wrapper decode, and unit/instruction-level peripheral coverage. |
| 2026-08-02 | `0e3394b5` | Gate 12 | Added wrapper-level PC Engine-style ROM/work-RAM bring-up with reset-vector, PC-progress, and bus-side-effect checks. |
| 2026-10-13 | `1e8c47b2` | FPGA synthesis | `huc_6280_psg.sv`: the LFO temporaries (`lfo_sample`, `lfo_delta`, `effective_frequency`) get defaults at the top of the period `always_comb`. Assigned only inside the LFO branch they inferred latches, which Quartus rejects. They are read only where they are assigned, so behaviour is unchanged; `gate3_smoke` and `gate3_regression` pass, and the unit completes `xilinx_synth` and `altera_synth`. |
| 2026-12-04 | `c80a0e86` | Gate 13 | Zero page and the stack moved to logical `$2000`/`$2100` (`ZP_PAGE`, `STACK_PAGE`) for every zp, zp-indexed, `TST`, pointer, `T`-mode and stack access; the 65C02 `(zp)` mode (`AM_IZP`) decoded for its eight opcodes. New Gate 13 bench; the flat-memory benches mirror `$2000-$21FF` onto `$0000-$01FF`. Gates 3-9 and 11-13 pass. Found running `Bonk's Adventure` on the TG-16 core. |
| 2026-12-04 | `e626df53` | PSG output | `o_audio_left` / `o_audio_right` are bits 22:7 of the signed mix (were 30:15, which left about +/-96 of the 16-bit range): +/-24,575 with six channels at full volume. `huc6280` brings them out as ports. |
| 2026-12-08 | _pending_ | Gate 10 lint | `huc_6280_psg.sv` drops its `` `timescale `` (no other core file has one, which gave five `TIMESCALEMOD` warnings); `huc_6280_timer.sv` sizes `PRESCALE_TERMINAL` (`WIDTHTRUNC`). `make verilator_all` now runs the gates (all but `gate10`) instead of a `huc6280_tb` that does not exist (`VER-059`). Both pass (2026-12-08): `make verilator_all`, and `make gate10_lint` with no warnings. |
| 2026-12-07 | `6cb6f4d9` | Documentation | Accuracy pass: Gates 0-13 complete; the design-work table and roadmap no longer show finished areas as "None"; the PC Engine system is the TG16 core; the lint and synthesis rerun is `VER-047`. The core runs the 6502 directed regression with `--official-only` (the NMOS unofficial opcodes are off in the HuC6280). |
| 2026-12-18 | `053281d1` | ST0/ST1/ST2 marker | `huc6280` gains `o_st` (from `huc_6280_core`), high while the CPU writes for ST0, ST1 or ST2, so a SuperGrafx's HuC6202 can send those writes to its second VDC (`FEAT-050`). Nothing else changes: Gates 1-9 and 11-13 and the TG16's frozen trace pass. |
| 2026-12-19 | `abbeca25` | Gate 10 | `make gate10_synth` runs sv2v before Yosys, which cannot read `huc_6280_psg.sv`'s `integer'()` casts, and writes the cell counts to `huc6280_gate10_area.log`. `make gate10` passes: no lint warnings, 26,493 cells, 1,734 flip-flops, 125.2768 ns worst setup slack. The old 7,380 cells had no PSG. Closes `VER-047`; no RTL change. |
| 2026-12-22 | `0a1bfd837` | Functions, layout | The 14 functions in `huc_6280_core.sv` are `automatic`. Without it their arguments are shared storage, which the slang front end gave several drivers, and Yosys then removed most of the core (1,198 cells left of 8,755 after `opt`), so any LibreLane result was wrong. `make gates`, `make questa_all` and the TG16's `make verilator_all` pass; Gate 10 is unchanged (26,493 cells, 1,734 flip-flops). New section with the core's layout on Nangate45. |
