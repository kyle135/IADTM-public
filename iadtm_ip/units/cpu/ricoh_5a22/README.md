# ricoh_5a22 — Ricoh 5A22 (SNES S-CPU)

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

The Ricoh 5A22 is the CPU of the Super Nintendo Entertainment System: a custom
processor built around the Western Design Center (WDC) 65C816 16-bit core. While
it features a 16-bit instruction set, the 5A22 utilizes an 8-bit external data
bus with a 24-bit bank:offset address space. Beyond the 65C816 core, the real
chip integrates SNES-specific hardware: a programmable master-clock divider,
an 8-channel DMA/HDMA controller, H/V interrupt timers, hardware
multiply/divide registers, and joypad auto-read.

Here are the specs from a 1999 Video Game Buyer's Guide:

- Work RAM for CPU — 128 Kilobytes (CPU temp. storage)

## Goals

1. Build a synthesisable, behavioural 65C816-compatible core in staged,
   verifiable steps, reusing the structural decomposition proven on
   [`mos_6502`](../mos_6502/README.md) (control FSM + separate datapath
   sub-modules).
2. Boot in 6502 emulation mode first so early gates can be validated against
   the existing, passing 6502 test infrastructure before native-mode
   complexity lands.
3. Keep the external interface stable from day one: the 65C816 bus with
   VDA/VPA cycle qualifiers, VPB vector pull, MLB memory lock, and M/X and E
   mode status (see `hdl/rico_5a22.sv`).
4. Add the 5A22-specific SNES integration blocks (clocking, DMA/HDMA, timers,
   joypad auto-read, math registers) only after the bare CPU core is
   regression-clean.

## Current State

The 5A22 path is at the very start of its ladder: the top-level external
interface exists as a lint-clean skeleton; no datapath sub-modules are
implemented yet.

### Implemented and build-proven

- `hdl/rico_5a22.sv` — top-level with the full 65C816 external interface
  (24-bit address, 8-bit data, RWB, VDA/VPA, VPB, MLB, M/X, E, BE, RDY,
  /IRQ, /NMI, /ABORT), outputs held in the correct post-reset idle state.
  Lints clean under `verilator -Wall`.

### Still missing

- All architectural state, fetch/decode, control FSM, ALU, and bus sequencing.
- All 65C816 native-mode behavior (16-bit datapath, new addressing modes,
  new instructions, native vector table).
- All SNES-specific integration (clock divider, DMA/HDMA, H/V timers,
  multiply/divide, joypad auto-read).
- Verification harness, regression suite, and synthesis results.

## Design Work Spec

This section documents the design areas and the next work boundaries in the
order they should be tackled.

| Area | Current State | Next Work | Success Criteria |
|---|---|---|---|
| External interface | Top-level skeleton with full 65C816 pin set; outputs tied to post-reset idle. | Keep the port contract stable while sub-modules replace the tie-offs. | Interface unchanged through Gate 8; every tie-off replaced by a driven signal. |
| Architectural state | None. | Register file (16-bit A/X/Y/S/D, DBR/PBR banks), PC, and P/E status per the 65C816 programmer's model. | Registers reset to documented 65C816 values (E=M=X=1, D=0, DBR=PBR=0, S=$01xx); width behavior follows M/X. |
| Fetch/decode | None. | Instruction register plus a 256-entry decoder covering all 65C816 opcodes (no illegal gaps — all 256 are defined). | Decoder emits mode/class/width fields for all 256 opcodes; spot-checked against the WDC datasheet tables. |
| Execution control | None. | Moore control FSM executing the 6502-compatible subset in emulation mode first, then native-mode sequencing. | Emulation-mode directed regression passes; then native-mode sequences pass their directed gates. |
| ISA coverage | None. | Variable-width ALU, 65816 addressing modes, 65816-only instructions, block moves. | Per-gate directed tests pass; 65816 functional test ROM runs clean. |
| Interrupts / bus fidelity | None. | Dual vector tables, VPB/VDA/VPA cycle-type accuracy, RDY/WAI, ABORT. | Vector fetches assert VPB; cycle qualifiers match datasheet cycle-by-cycle tables for sampled opcodes. |
| Verification | None. | Directed regression harness patterned on `mos_6502/sw/` plus a 65816 functional ROM flow. | Regression suite green in CI-style `make` target; functional ROM reaches its pass PC. |
| Synthesis | None. | Lint + synthesis flow matching the repo standard (Verilator lint, then mapped synthesis). | Zero lint warnings; mapped netlist meets timing at ≥3.58 MHz-equivalent CPU clock. |
| SNES integration | None. | Clock divider, math registers, H/V timers, joypad auto-read, then DMA/HDMA. | Register-level directed tests pass; DMA arbitration provably stalls the core via RDY/BE. |

### Staged Design Gates

- Gate 0: external interface and top-level skeleton.
- Gate 1: architectural state (register file, PC/PBR/DBR, P/E status).
- Gate 2: fetch/decode front end (IR + full 256-entry opcode decoder).
- Gate 3: emulation-mode baseline (6502-compatible execution, E=1).
- Gate 4: native mode and variable-width datapath (XCE, REP/SEP, 8/16-bit ALU).
- Gate 5: 65816 addressing modes (long, stack-relative, relocatable direct page).
- Gate 6: 65816-only instructions (PEA/PEI/PER, XBA, TCD-family, MVN/MVP, WAI/STP, COP).
- Gate 7: interrupts, vectors, and bus-status fidelity (VPB/VDA/VPA, RDY, ABORT).
- Gate 8: verification baseline (directed regression + 65816 functional ROM).
- Gate 9: synthesis closure (lint-clean, mapped, timing met).
- Gate 10: 5A22 SNES integration (clocking, math, timers, joypad auto-read).
- Gate 11: DMA/HDMA controller and bus arbitration.
- Gate 12: system bring-up (SNES-style memory map, real test ROMs).

### Completed Gates

- Gate 0: external interface and top-level skeleton (`hdl/rico_5a22.sv`,
  lint-clean under `verilator -Wall`, outputs in post-reset idle state).
  **Complete.**

### Roadmap Ladder

- Gate 1: architectural state.
- Gate 2: fetch/decode front end.
- Gate 3: emulation-mode baseline.
- Gate 4: native mode and variable-width datapath.
- Gate 5: 65816 addressing modes.
- Gate 6: 65816-only instructions.
- Gate 7: interrupts, vectors, and bus-status fidelity.
- Gate 8: verification baseline.
- Gate 9: synthesis closure.
- Gate 10: 5A22 SNES integration.
- Gate 11: DMA/HDMA.
- Gate 12: system bring-up.

## Gate Definitions

Define Gate 1 as the architectural-state gate: the 65C816 programmer's model
implemented as reset-correct registers. The executable boundary is a register
file holding 16-bit A (C = B:A), X, Y, S, and D, plus 8-bit DBR and PBR, a
16-bit PC, and the P status register with the hidden E emulation flag. Width
semantics follow M/X (index high bytes forced to zero while X=1; stack high
byte forced to $01 while E=1). Reset state matches the datasheet: E=1, M=X=1,
D=$0000, DBR=PBR=$00, S=$01FF-region. Success criteria: a directed
register-level testbench exercises reset values, width forcing, and XBA-style
byte access before any instruction execution exists.

Define Gate 2 as the fetch/decode gate: an instruction register and a
combinational 256-entry decoder. Unlike the 6502, the 65C816 defines all 256
opcodes — there are no illegal encodings — so the decoder table must be
complete from the start. The boundary is decode only: addressing-mode,
instruction-class, width-select, and cycle-shape fields for every opcode, with
no execution behind them. Success criteria: table-driven checks of the decoder
outputs against the WDC 65C816 datasheet opcode matrix.

Define Gate 3 as the emulation-mode baseline: a Moore control FSM (patterned
on `mos_6502_control_unit`) that executes the classic 6502 instruction set
with E=1. This is the keystone gate — it produces the first executing CPU and
can be validated with the proven 6502 test infrastructure (directed regression
patterned on `mos_6502/sw/run_regression.py`, then the Klaus Dormann 6502
functional ROM). Success criteria: directed 6502 regression passes end-to-end
on the 5A22 core running in emulation mode.

Define Gate 4 as the native-mode gate: XCE exchanges C and E to enter native
mode; REP/SEP clear/set M and X; the ALU, register writeback, and memory
sequencing become width-conditional (8 or 16 bits per M/X). Every
memory-operand instruction gains a second data-byte cycle when its width flag
selects 16 bits. Success criteria: directed tests toggle E/M/X at runtime and
verify 8↔16-bit arithmetic, load/store, and stack behavior in all four M/X
combinations.

Define Gate 5 as the addressing-mode gate: the 65816-only modes — absolute
long (24-bit), absolute long indexed, direct-page indirect long `[dp]` and
`[dp],Y`, stack-relative `sr,S` and `(sr,S),Y`, relocatable direct page (D
register base with the D≠0 extra-cycle penalty), and program-counter-relative
long (BRL). Success criteria: directed tests cover each mode's effective
address, bank-crossing behavior, and cycle counts.

Define Gate 6 as the instruction-completion gate: the remaining 65816-only
instructions — PEA/PEI/PER, PHB/PHD/PHK/PLB/PLD, TCD/TDC/TCS/TSC, TXY/TYX,
XBA, MVN/MVP block moves (with interrupt-resumable semantics), WAI, STP, and
COP. Success criteria: directed per-mnemonic tests pass; MVN/MVP correctly
resume after an interrupt mid-move.

Define Gate 7 as the interrupt/bus-fidelity gate: dual vector tables (native
$FFE4-$FFEF, emulation $FFF4-$FFFF), correct stack frames per mode (PBR pushed
in native mode only), VPB asserted during vector fetches, VDA/VPA emitted
per-cycle to datasheet cycle tables, RDY wait-states and the WAI/RDY
interaction, and ABORT terminating an in-flight instruction without
architectural side effects. Success criteria: interrupt-entry/exit directed
tests in both modes; sampled opcodes' VDA/VPA traces match the datasheet.

Define Gate 8 as the verification-baseline gate: the harness becomes the
project's regression floor — a `sw/` directed-test flow patterned on
`mos_6502/sw/` plus a public 65816 functional test ROM boot-to-pass run.
Success criteria: one `make` target runs the full suite green; this suite then
gates every later change.

Define Gate 9 as the synthesis-closure gate: zero-warning Verilator lint, a
filelist under `inc/`, and mapped synthesis with timing met at a
3.58 MHz-equivalent CPU clock (the fastest 5A22 bus speed), mirroring the
`mos_6502` synthesis section. Success criteria: documented area/timing results
in this README.

Define Gate 10 as the SNES-integration gate: the blocks that make a 5A22 more
than a bare 65C816 — the 21.477 MHz master-clock divider with per-region
fast/slow (÷6/÷8/÷12) cycle timing and the $420D speed register, hardware
multiply/divide ($4202-$4206, $4214-$4217), H/V counters and IRQ timer
($4207-$420A, $4211-$4212), NMI generation ($4200/$4210), and joypad auto-read
($4016/$4017, $4218-$421F). Success criteria: register-level directed tests
for each block against documented SNES behavior.

Define Gate 11 as the DMA/HDMA gate: the 8-channel general-purpose DMA
controller ($43x0-$43xA, $420B) and H-blank DMA ($420C), including CPU stall
during DMA via the RDY/BE arbitration path defined at Gate 0. Success
criteria: directed DMA transfer tests (all addressing modes/directions) and
HDMA table-walk tests pass; CPU provably pauses and resumes around transfers.

Define Gate 12 as the system bring-up gate: integrate the core into an
SNES-style memory map (the analog of `nes_cpu_map`) and run real test ROMs,
following the staged FPGA bring-up pattern of
`iadtm_fpga/altera/cyclone_iv_ep4ce6_nes`. Success criteria: a smoke ROM
reaches its pass PC with reset-vector, PC-progress, and bus-side-effect checks
— the entry point for a future SNES board-level ladder.

## Revision History

| Date | Commit | Area | Summary |
|------|--------|------|---------|
| 2026-07-21 | — | Scaffold | Created the top-level external-interface skeleton (`hdl/rico_5a22.sv`) and this gate-ladder design plan. |
