# huc_6280 — HuC6280 (PC Engine / TurboGrafx-16 CPU)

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

The HuC6280 path is at the very start of its ladder: the top-level external
interface exists as a lint-clean skeleton; no datapath sub-modules are
implemented yet.

### Implemented and build-proven

- `hdl/huc6280.sv` — top-level with the full external interface (21-bit physical
  address bus, 8-bit bidirectional data bus, `/RD` / `/WR` strobes, `/CER` /
  `/CE7` / `/CEK` chip enables, parallel I/O port, `/IRQ1` / `/IRQ2` / `/NMI`
  interrupts, `RDY`, `SYNC`, `HSM`, and the `/EAT` test pins), outputs held in
  the correct post-reset idle state (low-speed mode, chip selects deasserted,
  data bus released). Lints clean under `verilator -Wall`.

### Still missing

- All architectural state, fetch/decode, control FSM, ALU, and bus sequencing.
- All 65C02 CMOS extensions and the HuC6280-only instructions (block transfers,
  `T`-flag memory mode, `CSH`/`CSL` speed control, `TAM`/`TMA`).
- The memory management unit (eight MPRs, logical-to-physical translation, and
  chip-select decode) and the integrated peripherals (interval timer, 6-channel
  PSG, parallel I/O port, interrupt controller).
- Verification harness, regression suite, and synthesis results.

## Design Work Spec

This section documents the design areas and the next work boundaries in the
order they should be tackled.

| Area | Current State | Next Work | Success Criteria |
|---|---|---|---|
| External interface | Top-level skeleton with the full HuC6280 pin set; outputs tied to post-reset idle. | Keep the port contract stable while sub-modules replace the tie-offs. | Interface unchanged through Gate 9; every tie-off replaced by a driven signal. |
| Architectural state | None. | Register file (A/X/Y/S, P with the `T` memory-op flag) and a 16-bit PC per the 65C02/HuC6280 programmer's model. | Registers reset to documented values (S initialised, P with I=1, D=0, T=0); status bits readable/writable via PHP/PLP. |
| Fetch/decode | None. | Instruction register plus a 256-entry decoder covering the 65C02 base set, the CMOS additions, and the HuC6280-only opcodes. | Decoder emits mode/class/width fields for every implemented opcode; spot-checked against the HuC6280 hardware manual. |
| Execution control | None. | Moore control FSM executing the 65C02 subset first, then the HuC6280 extensions. | 6502/65C02 directed regression passes; then HuC6280-specific sequences pass their directed gates. |
| ISA coverage | None. | 65C02 CMOS extensions, `T`-flag memory mode, block transfers, speed control, `TAM`/`TMA`. | Per-gate directed tests pass; a HuC6280 functional test ROM runs clean. |
| Memory management | None. | Eight MPRs, logical-to-physical translation, and `/CER` / `/CE7` / `/CEK` decode from the physical bank. | Directed tests map each 8 KB page through every MPR value; chip-enable decode matches the documented physical map. |
| Interrupts / bus fidelity | None. | HuC6280 vector table (`$FFF6`-`$FFFF`), TIQ/IRQ1/IRQ2/NMI priority, interrupt-controller registers, `SYNC`/`RDY` behaviour. | Interrupt-entry/exit directed tests per source; SYNC asserts only on opcode fetch; RDY stalls the core. |
| Verification | None. | Directed regression harness patterned on `mos_6502/sw/` plus a HuC6280 functional ROM flow. | Regression suite green in a CI-style `make` target; functional ROM reaches its pass PC. |
| Synthesis | None. | Lint + synthesis flow matching the repo standard (Verilator lint, then mapped synthesis). | Zero lint warnings; mapped netlist meets timing at the 7.16 MHz high-speed CPU clock. |
| Integrated peripherals | None. | Interval timer (`$0C00`-`$0C01`), 6-channel PSG (`$0800`-`$0809`), parallel I/O (`$1000`). | Register-level directed tests pass against documented behaviour; timer generates TIQ at the programmed period. |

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

### Completed Gates

- Gate 0: external interface and top-level skeleton (`hdl/huc6280.sv`,
  lint-clean under `verilator -Wall`, outputs in post-reset idle state).
  **Complete.**

### Roadmap Ladder

- Gate 1: architectural state.
- Gate 2: fetch/decode front end.
- Gate 3: 65C02 baseline execution.
- Gate 4: 65C02 CMOS extensions.
- Gate 5: HuC6280 core extensions.
- Gate 6: block transfer instructions.
- Gate 7: memory management unit.
- Gate 8: interrupts, vectors, and bus fidelity.
- Gate 9: verification baseline.
- Gate 10: synthesis closure.
- Gate 11: integrated peripherals.
- Gate 12: system bring-up.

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
(`$FFF6` RESET, `$FFF8` NMI, `$FFFA` TIQ timer, `$FFFC` IRQ1, `$FFFE` IRQ2/BRK),
the source priority order, the interrupt-controller registers (`$1400`-`$1403`
disable/status), `SYNC` asserted only during opcode fetch, and `RDY` wait-state
behaviour. Success criteria: interrupt-entry/exit directed tests per source; the
disable/status registers mask and report correctly.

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

## Verification

No HVL testbench directory is present yet; the verification baseline lands at
Gate 9. See [`NO_HVL.md`](NO_HVL.md).

## Revision History

| Date | Commit | Area | Summary |
|------|--------|------|---------|
| 2026-07-21 | — | Scaffold | Built out the top-level external-interface skeleton (`hdl/huc6280.sv`) and this gate-ladder design plan. |
