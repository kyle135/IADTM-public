# ricoh_5a22 — Ricoh 5A22 (SNES S-CPU)

![Ricoh 5A22 — Top-Level Block Diagram](doc/ricoh_5a22_top_level.svg)

*Current RTL hierarchy: `rico_5a22` wraps the owned 65C816-compatible core, with
inline sequencing/address generation and separate register, instruction, decoder,
and ALU modules. BE and RDY stall the core rather than tri-stating its outputs.
The dashed SNES integration group is not instantiated in this unit; it lives in
[`consoles/snes`](../../consoles/snes/README.md). Source:
[`doc/ricoh_5a22_top_level.svg`](doc/ricoh_5a22_top_level.svg); top-level RTL:
[`hdl/rico_5a22.sv`](hdl/rico_5a22.sv).*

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
4. Keep SNES-specific hardware (math registers, timers, joypad, DMA/HDMA, system
   bring-up) out of this unit; it lives in
   [`consoles/snes`](../../consoles/snes/README.md).

## Current State

Gates 0 through 7 (7A interrupts, 7B cycle-exact bus timing) and the synthesis half of Gate 9 are complete.
`rico_5a22` boots from the reset vector and runs the full 65C816 instruction
set in emulation and native mode, with 8/16-bit M/X widths, every addressing
mode, block moves, and interrupts: /NMI, /IRQ, /ABORT, BRK, COP, and WAI, with
the emulation and native frames and vectors. Gate 7B is complete: every
addressing mode, branch, stack, jump, call, return, and block-move
instruction matches the WDC cycle tables and VDA/VPA/MLB traces
(`make cycle_modes`, also under random `/RDY` wait states), and interrupt
sampling, WAI, and ABORT are checked by `make irq_check`.

### Implemented and build-proven

- `hdl/rico_5a22.sv` — top-level with the full 65C816 external interface
  (24-bit address, 8-bit data, RWB, VDA/VPA, VPB, MLB, M/X, E, BE, RDY,
  /IRQ, /NMI, /ABORT). Instantiates `ricoh_5a22_core`; BE low stalls the core
  (the interface has separate read/write data buses, so nothing is tri-stated
  yet). /IRQ, /NMI, and /ABORT are wired to the core. Lints clean under
  `verilator -Wall`.
- `hdl/ricoh_5a22_register_file.sv` — Gate 1 architectural-state storage:
  16-bit C (B:A), X, Y, S, D; 8-bit DBR, PBR, P; 16-bit PC; and the hidden
  E emulation flag. Byte-granular write strobes support 8-bit (M/X=1) and
  16-bit (M/X=0) writes and the B/A byte swap used by XBA. Models the
  65C816 width-forcing rules: X/Y high bytes held at `$00` while X=1, and
  S's high byte held at `$01` while E=1. Verified by
  `hvl/ricoh_5a22_register_file_tb.sv` (reset values, width forcing, and an
  XBA-style byte swap); lints clean under `verilator -Wall`.
- `hdl/ricoh_5a22_instruction_register.sv` and `hdl/ricoh_5a22_decoder.sv` —
  Gate 2 front end. The decoder is combinational and defines all 256 opcodes,
  emitting mnemonic ID, addressing mode, operand-width select (M/X/8/16),
  operand bytes, instruction length for the current M/X widths, and cycle-shape
  flags (memory read/write/RMW, branch, jump, call, return, trap, push, pull,
  direct-page use). Encodings live in `inc/ricoh_5a22_defs.svh`. Per-opcode
  base cycle counts are not decoded here; they belong to the Gate 3/7 control
  sequencing. `hvl/ricoh_5a22_decoder_tb.sv` checks every opcode against the
  WDC opcode matrix, lengths in all four M/X combinations, flag spot checks,
  structural invariants, and the IR-to-decoder path; lints clean under
  `verilator -Wall`.
- `hdl/ricoh_5a22_alu.sv` — combinational 8/16-bit ALU (ADC/SBC with binary
  and BCD decimal modes, logic, shifts/rotates, INC/DEC, CMP, BIT, TSB/TRB).
  `hvl/ricoh_5a22_alu_tb.sv` checks 8-bit operation exhaustively over every
  operand pair, carry-in, and decimal setting, and 16-bit operation on random
  vectors, against an independently written reference (about 2.9 million
  checks, passing).
- `hdl/ricoh_5a22_core.sv` — Gate 3-7A execution core. A multi-state control FSM
  with one bus access per cycle (reset-vector fetch, opcode/operand fetch,
  effective-address generation, indirect pointer reads, read/execute/write,
  stack push/pull, RTS/RTI, BRK vector) around the register file, instruction
  register, decoder, and ALU. Direct-page accesses add D and wrap within the
  page when E=1 and D[7:0]=0. BRK sets I and clears D.
  Gate 4 adds `XCE`, `REP`, and `SEP`. With M=0 or X=0, immediates, loads,
  stores, read-modify-write, and PHA/PHX/PHY/PLA/PLX/PLY become two-byte
  operations; 16-bit RMW writes the high byte first, as the hardware does, and
  16-bit direct-page data wraps within bank 0. SEP/PLP/RTI/XCE that set X=1
  zero the index high bytes, entering emulation forces M=X=1 and S high to
  `$01`, and REP cannot clear M/X while E=1.
  Gate 5 adds the 65C816 addressing modes: absolute long and long,X (24-bit
  effective addresses that carry into the bank byte), `[dp]`, `[dp],Y` (24-bit
  pointers, wrapping within bank 0 and never within a page), `sr,S`, and `(sr,S),Y`. The direct page follows D,
  which is loaded by `TCD`/`PLD` and stored by `TDC`/`PHD`. It also adds `BRL`
  and the long jumps `JML` (long and `[abs]`), `JSL`, and `RTL`; `JSL` pushes
  PBR, PCH, PCL and `RTL` pulls them back.
  Gate 6 adds the remaining 65C816 instructions: `PEA`, `PER`, and `PEI`
  (16-bit pushes, high byte first), `PHB`/`PHK`/`PLB`, `TCS`/`TSC`, `TXY`/`TYX`,
  `XBA` (N/Z from the new low byte), `WDM` (two-byte NOP), and `STP` (halts until
  reset). `MVN`/`MVP` move one byte per pass and re-fetch the instruction until
  C wraps to `$FFFF`, so an interrupt between passes resumes the move; they
  set DBR to the destination bank, move X/Y by one (8-bit
  wrap when X=1), and decrement C.
  Gate 7A adds interrupts. /NMI is edge-triggered (a falling edge is latched
  until taken) and /IRQ is level-sensitive and masked by P.I; both are checked at
  each instruction boundary, NMI first. BRK, COP, and the hardware interrupts push
  PCH, PCL, and P (emulation) or PBR, PCH, PCL, and P (native), set I, clear D,
  clear PBR, and fetch the vector from bank 0 with VPB asserted: native COP
  `$FFE4`, BRK `$FFE6`, ABORT `$FFE8`, NMI `$FFEA`, IRQ `$FFEE`; emulation COP
  `$FFF4`, ABORT `$FFF8`, NMI `$FFFA`, IRQ/BRK `$FFFE`. In emulation mode the
  pushed B bit is 1 for BRK/COP and 0 for IRQ/NMI/ABORT. RTI pulls the frame for
  the current mode. `WAI` stops until /IRQ or /NMI is active: with I=1 it then
  continues, otherwise the interrupt is taken. /ABORT, honored in any
  instruction cycle, restores PC, S, and P to their start-of-instruction values,
  suppresses the instruction's register results, and takes the ABORT vector
  with the instruction address on the stack so an RTI retries it; bus writes
  already issued are not undone. RDY is an input only, so the WAI/RDY
  interaction (the part driving RDY low) is not modeled.
- `hvl/ricoh_5a22_regression_tb.sv` with `sw/run_regression.py` — instruction-level
  regression on eight banks of flat memory (`make regression`). It reuses the
  `mos_6502` directed suite (`sw/ricoh_test_defs.py`; the NMOS-only
  `jmp_ind_page_wrap` is dropped and four BRK-pushed-status tests are rebased to
  the 65C816 reset stack pointer `$01FF`) and adds 65C02, emulation-mode,
  native-mode, 65816-addressing, and 65816-instruction tests (16-bit arithmetic
  with BCD, RMW, stack, indexed, indirect, long, stack-relative, relocated
  direct page, long jumps, block moves; each 16-bit result is checked byte by
  byte). 313 checks pass, and the
  bench fails any run that touches a bank beyond what the test declares
  (`+BANKS`, default 1). Interrupt tests drive the lines from the bench:
  writes to `$00DF00` (/IRQ level), `$00DF01` (/NMI pulse), `$00DF02`/`$00DF03`
  (delayed /IRQ//NMI), and `+ABORT_ADDR` (a one-shot /ABORT on the first data
  read of an address).

### Verification and closure status

- Gate 7B is complete. `make cycle_smoke` checks `LDA dp` at 3/4 cycles,
  `LDA dp,X` at 4/5 cycles for D[7:0] zero/nonzero, and BNE at 2/3/4 cycles
  when not taken, taken on-page, and taken across a page. `LDX dp,Y` is checked
  at 4/5 cycles; `LDA (dp)` and non-crossing `LDA (dp),Y` are checked at 5/6
  cycles for aligned/misaligned D. Branch checks include `BRA` at 3/4
  cycles (same/cross page) and `BRL` at 4 cycles in both cases. The test also
  checks branch displacement/penalty qualifiers, native NMI vector reads at
  `$FFEA/$FFEB` with VPB active-low and VDA-only qualification, and a two-clock
  RDY hold during a branch penalty. The native NMI handler runs `ASL $0010` to
  check MLB on the RMW read/write phases. `make cycle_modes` counts the clocks
  from opcode fetch to the next opcode fetch for 154 cases (stack, jump, call, return, XBA and block-move instructions, all eight conditional branches, BRA, and BRL in emulation and native mode, and (immediate, absolute,
  absolute long, indexed, `(dp,X)`, `(dp),Y`, `[dp]`, `[dp],Y`, `sr,S`,
  `(sr,S),Y`; loads, stores, and read-modify-write; M16, X16, D[7:0]!=0, and
  page-cross variants). A taken branch adds the page-cross cycle in emulation
  mode only. A register-only instruction executes in the cycle its
  last operand or data byte arrives, so the next opcode fetch follows it
  directly. `make irq_check` covers interrupt sampling and WAI: 8/7-cycle
  native/emulation entry, I-flag masking with the CLI/SEI/PLP one-instruction
  delay, NMI priority over IRQ, WAI wake-up, ABORT frames and vectors, and
  interrupt sampling under random `/RDY` stalls. `make cycle_modes` also
  compares per-cycle VDA/VPA/MLB traces (MLB held through the internal cycle of
  read-modify-write) and repeats every case with random `/RDY` stalls; pulls
  and RTS follow the datasheet order (internal cycles before the stack read,
  RTS trailing internal cycle).
- Synthesis closure (Gate 9) is met: `make synth_check` runs Yosys with a latch
  check, and Quartus 18.0 for the EP4CGX150 reports 3,440 LEs, 309
  registers, no RAM, and Fmax 43.34 MHz at the slow 100C corner for a 20 ns
  clock, far above the 3.58 MHz the 5A22 needs.
- `make check` is the Gate 8 regression floor: the register-file, decoder, and
  ALU benches, the 313-check directed regression, `make lint` (Verilator
  `-Wall`, zero warnings), `cycle_smoke`, `cycle_modes`, `irq_check`, and
  `synth_check`. `make klaus KLAUS_ROM=...` runs the third-party Klaus Dormann
  6502 functional test (not stored here); it reaches its success trap at
  `$3469` after 96M cycles. The public 65816 ROMs `cputest-basic` (1,107 tests) and
  `cputest-full` (1,610 tests) from [gilyon/snes-tests](https://github.com/gilyon/snes-tests)
  (v1.4, not stored here) pass with no failures through `make rom_check` in
  [`consoles/snes`](../../consoles/snes/README.md).
- Emulation-mode wrapping follows that ROM. `(dp,X)` wraps only the +1 for its high pointer
  byte within the page, for any D; `(dp)` and `(dp),Y` wrap their pointers only when
  D[7:0]=0; long pointers never wrap within a page. PEA, PEI, PER, PHD, PLD, PLB, JSL, RTL and
  `JSR (abs,X)` address outside page 1 (from S at the start of the instruction) while S keeps
  its high byte at `$01`.
- SNES-specific blocks (Gates 10-14) are tracked in
  [`consoles/snes`](../../consoles/snes/README.md), not here.

## Design Work Spec

This section documents the design areas and the next work boundaries in the
order they should be tackled.

| Area | Current State | Next Work | Success Criteria |
|---|---|---|---|
| External interface | Top-level with the full 65C816 pin set driven by the core; /IRQ, /NMI, /ABORT sampled; RDY and BE stall the core. | Keep the port contract stable. | Interface unchanged through Gate 8. |
| Architectural state | Done (Gate 1): register file with M/X and E width forcing. | None. | Registers reset to documented 65C816 values (E=M=X=1, D=0, DBR=PBR=0, S=$01FF); width behavior follows M/X. |
| Fetch/decode | Done (Gate 2): IR plus a 256-entry decoder; all 256 opcodes defined. | None. | Decoder emits mode/class/width fields for all 256 opcodes, checked against the WDC opcode matrix. |
| Execution control | Emulation and native FSM with interrupt entry, frames, vectors, and RTI (Gates 3-7A). | None. | Directed regressions pass in both modes. |
| ISA coverage | Full 65C816 instruction set; 8/16-bit data; all addressing modes; block moves. | None. | Per-gate directed tests pass; 65816 functional test ROM runs clean. |
| Interrupts / bus fidelity | /NMI, /IRQ, /ABORT, BRK, COP, WAI with both frame formats and VPB on vector fetches (Gate 7A). | None. | Vector fetches assert VPB; cycle qualifiers match datasheet cycle-by-cycle tables for sampled opcodes. |
| Verification | Directed regression (313 checks, 8 banks, both modes) plus unit benches for the register file, decoder, and ALU; Klaus 6502 functional test; `cputest-full` 65816 ROM. | None. | Regression suite green in CI-style `make` target; functional ROM reaches its pass PC. |
| Synthesis | Done (Gate 9): Verilator lint, Yosys `synth_check`, Quartus on the EP4CGX150. | None. | Zero lint warnings; mapped netlist meets timing at ≥3.58 MHz-equivalent CPU clock. |

### Staged Design Gates

- Gate 0: external interface and top-level skeleton.
- Gate 1: architectural state (register file, PC/PBR/DBR, P/E status).
- Gate 2: fetch/decode front end (IR + full 256-entry opcode decoder).
- Gate 3: emulation-mode baseline (6502-compatible execution, E=1).
- Gate 4: native mode and variable-width datapath (XCE, REP/SEP, 8/16-bit ALU).
- Gate 5: 65816 addressing modes (long, stack-relative, relocatable direct page, long jumps, BRL).
- Gate 6: 65816-only instructions (PEA/PEI/PER, PHB/PHK/PLB, XBA, TCS/TSC, TXY/TYX, MVN/MVP, STP, WDM).
- Gate 7A: interrupts and vectors (/NMI, /IRQ, /ABORT, BRK, COP, WAI, native and emulation frames).
- Gate 7B: cycle-exact bus timing and VDA/VPA/VPB status per datasheet cycle.
- Gate 8: verification baseline (directed regression + 65816 functional ROM).
- Gate 9: synthesis closure (lint-clean, mapped, timing met).

### Completed Gates

- Gate 0: external interface and top-level skeleton (`hdl/rico_5a22.sv`,
  lint-clean under `verilator -Wall`, outputs in post-reset idle state).
  **Complete.**
- Gate 1: architectural state (`hdl/ricoh_5a22_register_file.sv`, directed
  testbench `hvl/ricoh_5a22_register_file_tb.sv` passing, lint-clean under
  `verilator -Wall`). **Complete.**
- Gate 2: fetch/decode front end (`hdl/ricoh_5a22_instruction_register.sv`,
  `hdl/ricoh_5a22_decoder.sv`, directed testbench
  `hvl/ricoh_5a22_decoder_tb.sv` passing, lint-clean under `verilator -Wall`).
  **Complete.**
- Gate 3: emulation-mode baseline (`hdl/ricoh_5a22_core.sv`,
  `hdl/ricoh_5a22_alu.sv`; `make regression` passes 93/93 and the ALU bench
  passes; the Klaus Dormann `6502_functional_test.bin` reaches its success trap
  at `$3469` after about 112.6 million cycles via `sw/run_klaus.py`; lint-clean
  under `verilator -Wall`). **Complete.**
- Gate 4: native mode and variable-width datapath (`XCE`, `REP`/`SEP`, 8/16-bit
  data and stack cycles in `hdl/ricoh_5a22_core.sv`; 70 native-mode byte checks
  added, `make regression` passes 163/163, and the Klaus 6502 functional test
  still reaches `$3469`; a scratch-copy mutation that forces 8-bit M fails 42
  of the first 66 of them; lint-clean under `verilator -Wall`). **Complete.**
- Gate 5: 65816 addressing modes (`hdl/ricoh_5a22_core.sv`: absolute long and
  long,X, `[dp]`, `[dp],Y`, `sr,S`, `(sr,S),Y`, relocatable direct page, BRL,
  JML/JSL/RTL, plus TCD/TDC/PHD/PLD to load and store D; 29 checks added over
  eight banks, `make regression` passes 192/192, and the Klaus 6502 functional
  test still reaches `$3469`; a scratch-copy mutation that breaks long and
  stack-relative addressing fails 8 of them; lint-clean under `verilator -Wall`).
  **Complete.**
- Gate 6: 65816-only instructions (`PEA`/`PEI`/`PER`, `PHB`/`PHK`/`PLB`,
  `TCS`/`TSC`, `TXY`/`TYX`, `XBA`, `MVN`/`MVP`, `STP`, `WDM` in
  `hdl/ricoh_5a22_core.sv`; 49 checks added, `make regression` passes 241/241,
  and the Klaus 6502 functional test still reaches `$3469`; a scratch-copy
  mutation that breaks block moves, `PHK`, `XBA`, and `STP` fails 21 of them;
  lint-clean under `verilator -Wall`). `COP`, `WAI`, and interrupt-resumable
  block moves moved to Gate 7A with the interrupt work. **Complete.**
- Gate 7A: interrupts and vectors (`hdl/ricoh_5a22_core.sv`: /NMI, /IRQ, /ABORT,
  BRK, COP, WAI, native and emulation frames, native RTI, resumable MVN/MVP;
  `make regression` passes 283/283 with 42 interrupt checks added, and the Klaus
  6502 functional test still reaches `$3469`; scratch-copy mutations of the
  frame B bit, abort S restore, IRQ masking, native RTI, and the NMI vector fail
  the new checks; lint-clean under `verilator -Wall`). **Complete.**

### Roadmap Ladder

- Gate 7B: cycle-exact bus timing. **Complete.**
- Gate 8: verification baseline. **Complete** (`make check`; Klaus 6502 test passes via `make klaus`; the `cputest` 65816 ROMs pass via `make rom_check` in `consoles/snes`).
- Gate 9: synthesis closure. **Complete.**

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
long (BRL). Because D needs a way to be loaded, TCD/TDC/PHD/PLD land here, and
so do the long jumps JML/JSL/RTL (24-bit targets). Success criteria: directed
tests cover each mode's effective address and bank-crossing behavior; cycle
counts, including the D≠0 penalty, are checked at Gate 7B.

Define Gate 6 as the instruction-completion gate: the remaining 65816-only
instructions — PEA/PEI/PER, PHB/PHK/PLB, TCS/TSC, TXY/TYX, XBA, MVN/MVP block
moves, STP, and WDM. COP, WAI, and the interrupt-resume behavior of MVN/MVP
depend on interrupt sampling and stack frames, so they land with Gate 7A.
Success criteria: directed per-mnemonic tests pass; MVN/MVP move the right
bytes, leave X, Y, C, and DBR as the datasheet specifies, and wrap 8-bit
index offsets.

Define Gate 7A as the interrupt gate: /NMI (falling edge), /IRQ (level, masked
by P.I), /ABORT, BRK, and COP, each with the correct stack frame per mode (PBR
pushed in native mode only; B set for BRK/COP in emulation) and vector (native
$FFE4-$FFEF, emulation $FFF4-$FFFF) with VPB asserted on the vector fetch;
native-mode RTI; WAI; /ABORT terminating an in-flight instruction without
architectural side effects; and MVN/MVP interrupted between bytes and resumed.
Success criteria: interrupt entry/exit directed tests in both modes, WAI with
I set and clear, and an interrupted block move that still copies every byte.

Define Gate 7B as the bus-fidelity gate: VDA/VPA/VPB/MLB emitted per cycle to
the WDC cycle tables (including the D≠0 penalty, page-cross and branch-taken
cycles, and the interrupt-sampling cycle), RDY wait states, and the WAI/RDY
interaction. Success criteria: sampled opcodes' cycle counts and VDA/VPA traces
match the datasheet.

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

## Routed Layout on Nangate45

![rico_5a22 routed on Nangate45: the whole die and a close-up](doc/rico_5a22_layout_nangate45.png)

The core placed and routed on 2026-12-22 with OpenROAD-flow-scripts (commit `2f6e9c9bd`) and
the Nangate45 open cell library. Left, the whole die; right, a 12 x 12 µm close-up near its
centre, with the transistors under the wiring. Nangate45 is a 45 nm teaching library: it can't
be manufactured, and only its typical corner was timed.

| Metric | Value |
|--------|-------|
| Die | 178 x 178 µm |
| Cells, without fill and tap cells | 7,562 (288 sequential) |
| Cell area, without fill and tap cells | 10,267 µm² |
| Clock | 10 ns; inputs and outputs each given 2 ns outside the core |
| Worst setup slack | +2.59 ns |
| Worst hold slack | +0.053 ns (0.05 ns uncertainty) |
| Routing rule violations (the router's own check) | 0 |
| Electrical limits exceeded | none |

Timing uses the wiring's extracted resistance and capacitance. No sign-off design-rule or
layout-versus-schematic check was run. The picture is not refreshed by `make librelane`.

## Revision History

| Date | Commit | Area | Summary |
|------|--------|------|---------|
| 2026-07-21 | `fd1c6e01` | Scaffold | Created the top-level external-interface skeleton (`hdl/rico_5a22.sv`) and this gate-ladder design plan. |
| 2026-10-07 | `6b04ed92` | Gate 1 | Implemented `ricoh_5a22_register_file.sv` (C/X/Y/S/D/DBR/PBR/PC/P/E storage with M/X- and E-based width forcing) and its directed testbench; both lint clean under `verilator -Wall`. |
| 2026-10-07 | `6b04ed92` | Gate 2 | Implemented the instruction register and the full 256-opcode 65C816 decoder (`ricoh_5a22_decoder.sv`, `inc/ricoh_5a22_defs.svh`) with a directed testbench covering every opcode, lengths in all M/X combinations, and flag invariants; both lint clean under `verilator -Wall`. |
| 2026-10-07 | `6b04ed92` | Gate 3 | Added the emulation-mode execution core (`ricoh_5a22_core.sv`), the 8/16-bit ALU with BCD (`ricoh_5a22_alu.sv`, exhaustive 8-bit bench), the regression bench and runners (`sw/run_regression.py`, `sw/run_klaus.py`), and wired the core into `rico_5a22`. 93 directed tests and the Klaus 6502 functional test pass. |
| 2026-10-07 | `4c086bdf` | Gate 4 | Added native mode to `ricoh_5a22_core.sv`: `XCE`, `REP`/`SEP`, and 8/16-bit accumulator and index operation (two-byte immediates, loads, stores, RMW with high byte first, PHx/PLx), with the XCE and X=1 register-clearing rules. 70 native-mode byte checks added; 163 directed checks and the Klaus 6502 functional test pass. |
| 2026-10-07 | `a1b4e5c3` | Gate 5 | Added the 65816 addressing modes to `ricoh_5a22_core.sv`: absolute long and long,X, `[dp]`, `[dp],Y`, `sr,S`, `(sr,S),Y`, 24-bit pointers, a relocatable direct page (`TCD`/`TDC`/`PHD`/`PLD`), `BRL`, and `JML`/`JSL`/`RTL`. The regression bench now models eight banks (`+BANKS`); 29 checks added, 192 directed checks and the Klaus 6502 functional test pass. |
| 2026-10-07 | `a3b0cc8d` | Gate 6 | Added the remaining 65816-only instructions to `ricoh_5a22_core.sv`: `PEA`/`PEI`/`PER`, `PHB`/`PHK`/`PLB`, `TCS`/`TSC`, `TXY`/`TYX`, `XBA`, `MVN`/`MVP` (one byte per re-fetch pass), `STP`, and `WDM`. `COP`, `WAI`, and interrupt-resumable block moves deferred to Gate 7. 49 checks added; 241 directed checks and the Klaus 6502 functional test pass. |
| 2026-10-07 | `1f1f6e5e` | Gate 7A | Added interrupts to `ricoh_5a22_core.sv`: /NMI (edge), /IRQ (level, masked by I), /ABORT (restores PC, S, and P), BRK, COP, and WAI, each with the emulation 3-byte or native 4-byte frame and its vector with VPB asserted; native RTI pulls PBR; MVN/MVP resume after an interrupt. The regression bench gained memory-mapped /IRQ and /NMI stimulus and a one-shot abort trigger. 42 checks added; 283 directed checks and the Klaus 6502 functional test pass. Cycle-exact timing split out as Gate 7B. |
| 2026-11-04 | `98b40851` | Gate 7B | Completed cycle-exact bus timing: per-cycle VDA/VPA/MLB traces, random `/RDY` stalls, and ABORT frames and vectors (`make cycle_modes`, `make irq_check`). |
| 2026-11-04 | `27d95774` | Gate 9 | Synthesis closure: Yosys `make synth_check` with a latch check, and Quartus 18.0 numbers on the EP4CGX150. |
| 2026-11-04 | `980dede5` | Gate 8 | `make check` becomes the regression floor, with `make lint` and `make klaus`. |
| 2026-11-05 | `5d8403a3` | Gate 8 | The third-party `cputest-full` ROM found four emulation-mode faults, now fixed: the `(dp,X)` high-pointer wrap, `[dp]`/`[dp],Y` wrapping within the page, and the 65816-only stack instructions staying in page 1. 30 checks added; 313 directed checks, Klaus, and both `cputest` ROMs pass. `dpl_ptr_page_wrap_emu`, which asserted the old `[dp]` wrap, is now `dpl_ptr_emu_no_wrap`. |
| 2026-12-22 | `be0eb2608` | Layout | Routed layout picture on Nangate45: new section with the picture and the layout's size and timing at 10 ns (typical corner). No RTL change. |
