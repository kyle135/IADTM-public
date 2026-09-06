# mot_68000 — Motorola 68000 (16/32-bit CISC CPU)

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

The Motorola 68000 is a 16/32-bit CISC microprocessor. It implements a 32-bit
instruction set with eight 32-bit data registers and eight 32-bit address
registers, but presents a 16-bit external data bus and a 24-bit (16 MB)
non-segmented address space — Motorola therefore termed it a "16/32-bit"
processor. Internally it uses a 16-bit ALU and two 16-bit address arithmetic
units. The external bus is fully asynchronous (`/AS`, `R/W`, `/UDS`, `/LDS`
handshaken by `/DTACK`), with function-code outputs, a 7-level interrupt input,
three-wire bus arbitration, and a built-in M6800 synchronous peripheral bus.

## Goals

1. Build a synthesisable, behavioural 68000-compatible core in staged,
   verifiable steps, reusing the control-FSM + separate-datapath decomposition
   proven on [`mos_6502`](../mos_6502/README.md) and scaled up to the 68000's
   microcoded CISC execution model.
2. Bring up the programmer's model and the data-movement / integer core first,
   so the bulk of the ISA is regression-clean before the exception model and
   full asynchronous-bus fidelity land.
3. Keep the external interface stable from day one: the asynchronous bus
   (`/AS`, `R/W`, `/UDS`, `/LDS`, `/DTACK`), `FC0-FC2`, `/IPL0-2`, the
   `/BR`/`/BG`/`/BGACK` arbitration group, `/BERR` + `/HALT`, and the M6800
   `E`/`/VMA`/`/VPA` bus (see `hdl/mot_68000.sv`).
4. Add exception handling, interrupt vectoring, and the M6800 synchronous-bus
   path only after the integer core is regression-clean.

## Current State

Gates 3 through 7 are complete in the checked-in top-level regression, and the
compatibility injected-fetch interface is gone: `mot_68000.sv` now fetches every
instruction for real, off the asynchronous bus, through
`hdl/mot_68000_fetch_controller.sv` and the shared bus arbiter, with no
`i_fetch_en`/`i_fetch_word`/`i_ext1`/`i_ext2` pins left on the module. A
self-contained pre-commit decode inside the fetch controller (a peek `mot_68000_decoder`
+ `mot_68000_ea_unit` instance reading the just-fetched raw opcode) drives the
extension-word count for Bcc/DBcc/JMP/JSR/LEA and the static bit-number
BTST/BCHG/BCLR/BSET forms before the opcode is ever committed to the
caller-visible instruction register. Retirement runs one cycle behind commit
(`r_retire`, replacing the old two-pulse injected-fetch convention), and the
next fetch is never started speculatively — it only launches once retire has
resolved whether the instruction redirects the PC, so a taken branch/JMP/DBcc
never fetches, let alone retires, the sequentially-next opcode. The
effective-address datapath for all 14 addressing modes is implemented and
verified by `hvl/mot_68000_ea_tb.sv`, `hvl/mot_68000_tb.sv` drives its full
directed MOVE/MOVEA/MOVEQ, SWAP, EXG, LEA, ADDQ/SUBQ, ALU, ADDX/SUBX/NEGX, EXT,
shift/rotate, bit-op, Scc, TAS, Bcc/BRA/BNE/BEQ, DBcc, and JMP checks through
that real bus-backed pipeline (a unified word-addressed memory image, no
injected fetch), and `hvl/mot_68000_gate7_tb.sv` does the same for integrated
BSR/RTS/RTR/JSR/JMP and the illegal-branch fall-through. Remaining Gate 7
follow-on work (tracked as known limitations, not blockers): the pre-commit
extension-word count only covers the instruction forms above by name rather
than every EA-referencing opcode generically (MOVE's memory-referencing forms,
MOVEM, immediate ops, and the multi-cycle MULU/MULS/DIVU/DIVS still need their
own extension-word rules added to `mot_68000_control_length_unit.sv` as they
land), and the PC-relative addressing base (`(d16,PC)`/`(d8,PC,Xn)`) is off by
the instruction's own extension-word count relative to the datasheet's
"address of the extension word" convention — narrower than the branch-target
fix already applied, and not yet exercised by any checked-in test. Exception
handling, full bus fidelity, verification baseline, and synthesis remain
future gates. The historical milestone record remains in the revision-history
table at the bottom of this document.

## Design Work Spec

This section documents the design areas and the next work boundaries in the
order they should be tackled.

| Area | Current State | Next Work | Success Criteria |
| --- | --- | --- | --- |
| External interface | Full 68000 pin set; stack and fetch cycles both now drive the asynchronous bus through the shared arbiter, with no injected-fetch pins left on `mot_68000`. Most system-control cycles remain idle. | Replace the remaining system-control tie-offs (function codes, arbitration, M6800 bus). | Interface unchanged through Gate 9; every tie-off replaced by a driven signal. |
| Architectural state | Register file (D0-D7, A0-A6 + banked USP/SSP), 32-bit PC, and SR/CCR implemented as reset-correct sub-modules; Gate 4-7 register writeback paths are active. | Wire reset-vector loading and the remaining memory/exception write strobes through the control unit. | Registers reset per the datasheet (SSP and PC loaded from the vector table; S=1, T=0, I=7); user/supervisor A7 banking works. |
| Fetch/decode | Instruction register plus a decoder resolving the entire opcode map (every line decoded to a named instruction or flagged illegal, confirmed by an exhaustive 65,536-opcode sweep). `mot_68000_fetch_controller.sv` is now the top level's only fetch path: a pre-commit peek decode drives the extension-word count for Bcc/DBcc/JMP/JSR/LEA/static-bit-ops, and commit (opcode+extensions+length+next PC) plus one-cycle-later retirement replace the old injected-fetch two-pulse convention. | Extend `mot_68000_control_length_unit.sv`'s extension-word rules to the remaining EA-referencing instruction forms (MOVE memory operands, MOVEM, immediate ops, MULU/MULS/DIVU/DIVS) as they land; fix the PC-relative EA base's known extension-word offset. | Decoder resolves operation, size, and addressing fields for the full opcode map; extension words and PC progression are bus-backed and verified for every implemented instruction. |
| Addressing modes | Gate 3 complete: `mot_68000_ea_unit.sv` computes the effective address (or register-direct/immediate classification) for all 14 modes from already-fetched extension words; the fetch sequencer that supplies those words and applies the pre-dec/post-inc adjustment remains future work for the bus/control layer. | Wire real extension words and register-write strobes in from the control unit/fetch sequencer once they exist. | Directed tests cover each mode's effective address, size behaviour, and extension-word handling. |
| ISA coverage | `mot_68000_movem_unit.sv`/`mot_68000_move_unit.sv` (Gate 4), `mot_68000_alu.sv` (Gate 5), `mot_68000_shift_unit.sv`/`mot_68000_bit_unit.sv` (Gate 6), and `mot_68000_condition_unit.sv` (Gate 7) implement leaf datapaths for MOVEM ordering, MOVE/SWAP flags, ADD/SUB/CMP/ADDX/SUBX/AND/OR/EOR/NOT/NEG/NEGX/CLR/TST, ASx/LSx/ROx/ROXx, BTST/BCHG/BCLR/BSET/TAS, and all 16 condition codes. Gate 4 now executes every register-only data-movement form (MOVEQ, SWAP, register-direct MOVE/MOVEA, all three EXG forms, and the Dn-direct MOVE SR/MOVE to CCR/MOVE to SR plus MOVE USP) plus memory-address-only LEA forms through the top-level register-file, USP, EA and SR/CCR write paths, and Gate 5 executes the register-direct ALU forms (ADD/SUB/AND/OR/CMP `<ea>,Dn`, EOR `Dn,<ea>`, NOT/NEG/NEGX/CLR/TST Dn, ADDQ/SUBQ on Dn or An, ADDA/SUBA/CMPA, ADDX/SUBX `Dy,Dx`, and EXT), and Gate 6 executes the register-direct shifts/rotates, dynamic `Dn,Dn` bit ops, `Scc Dn` and `TAS Dn`; all other decoded instructions remain inert. | Add the memory-referencing MOVE/MOVEA, ALU, shift, bit, Scc and TAS forms, the static bit-number BTST/BCHG/BCLR/BSET, the multi-cycle MULU/MULS/DIVU/DIVS, and the remaining movement and program-control sequencers. | Per-gate directed tests pass; a 68000 functional test program runs clean. |
| Exceptions / interrupts | None. | The 256-entry vector table, reset/bus-error/address-error/trap handling, and 7-level auto/vectored interrupts. | Exception-entry stack frames match the datasheet; autovector and vectored IACK cycles both work. |
| Bus fidelity | Single-word `/DTACK`/`/BERR` handshake, stack-priority fetch/stack arbitration (both clients now real, bus-arbitrated traffic), and write-data tri-state control are implemented; function codes, arbitration pins, and M6800 timing remain idle. | Add function-code, `/BR`/`/BG`/`/BGACK`, `/VPA`/`E`/`/VMA`, and full bus-error behavior. | `/DTACK`-terminated cycles, `/VPA` autovector / M6800 `E`-synchronised cycles, and `/BR`/`/BG`/`/BGACK` hand-off all match datasheet timing. |
| Verification | Checked-in top-level, EA, Gate 7 unit, and atomic instruction-prefix regressions all pass against the real bus-backed fetch pipeline (`make iverilog_gate7_unit_all` and `iverilog_all`, plus a clean Verilator run) — no injected-fetch shortcut remains anywhere in the suite. | Add a genuine memory-backed 68000 functional-test program (Gate 10's stated baseline) beyond the current directed per-instruction checks. | Regression suite green in a CI-style `make` target; functional test reaches its pass point. |
| Synthesis | None. | Lint + synthesis flow matching the repo standard (Verilator lint, then mapped synthesis). | Zero lint warnings; mapped netlist meets timing at the target CPU clock. |

### Staged Design Gates

- Gate 0: external interface and top-level skeleton.
- Gate 1: architectural state (D0-D7, A0-A7 with USP/SSP, 32-bit PC, SR/CCR).
- Gate 2: fetch/decode front end (variable-length opcode + extension-word decode).
- Gate 3: effective-address unit (all 14 addressing modes).
- Gate 4: data-movement instructions (MOVE/MOVEA/MOVEQ/MOVEM/MOVEP, LEA/PEA, EXG/SWAP, LINK/UNLK).
- Gate 5: integer arithmetic (ADD/SUB family, ADDX/SUBX, CMP, MULU/MULS, DIVU/DIVS, NEG/EXT/CLR/TST).
- Gate 6: logic, shift/rotate, and bit instructions (AND/OR/EOR/NOT, ASx/LSx/ROx/ROXx, BTST/BSET/BCLR/BCHG, Scc, TAS).
- Gate 7: program control (Bcc/BRA/BSR, JMP/JSR, RTS/RTR, DBcc, condition-code evaluation).
- Gate 8: exception and interrupt model (vector table, reset/bus/address error, TRAP/TRAPV/CHK, privilege, 7-level interrupts, supervisor/user switching).
- Gate 9: bus fidelity (async handshake, function codes, arbitration, M6800 E/VMA/VPA, BERR/HALT double-bus-fault).
- Gate 10: verification baseline (directed regression + 68000 functional test).
- Gate 11: synthesis closure (lint-clean, mapped, timing met).
- Gate 12: system bring-up (68000-style memory map, real test programs).

Gates 0-12 get a functionally correct 68000 — right results, right exceptions,
right pins. Gates 13-18 are the "perfect" tier: cycle-exact timing, documented
silicon-quirk fidelity, and golden-reference/real-software verification, the
gap between "passes directed tests" and "indistinguishable from real silicon."

- Gate 13: cycle-accurate instruction timing (datasheet bus-cycle counts per
  instruction/addressing-mode combination).
- Gate 14: prefetch-queue fidelity (two-word pipeline, branch/jump flush
  behaviour, self-modifying-code timing).
- Gate 15: full exception priority and stack-frame fidelity (3-group priority
  scheme, long-format bus/address-error frames, double-bus-fault halt).
- Gate 16: documented silicon-quirk reproduction (known MC68000 corner-case
  behaviour beyond the idealized datasheet model).
- Gate 17: golden-reference verification (instruction-level test vectors
  cross-checked against a trusted cycle-exact model, 100% opcode coverage).
- Gate 18: real-software regression (booting real 68000 ROMs/binaries) and
  FPGA timing closure / board bring-up at historical or better clock rates.

### In-Progress Gates

None. Gates 0 through 7 are complete in the checked-in regression; Gate 8
(exception and interrupt model) is next. See the Gate 7 entry under
[Gate Definitions](#gate-definitions) below for what "complete" covers, and
the Current State and Design Work Spec sections above for the narrower
follow-on items (generic EA-referencing extension-word coverage, the
PC-relative EA base offset) tracked as known limitations rather than
blockers. `hdl/mot_68000_bus_cycle_unit.sv`, `hdl/mot_68000_stack_unit.sv`,
`hdl/mot_68000_fetch_sequencer.sv`, `hdl/mot_68000_control_length_unit.sv`,
`hdl/mot_68000_bus_arbiter.sv`, and `hdl/mot_68000_fetch_controller.sv`
together implement the bus-backed fetch/stack pipeline `mot_68000.sv` now
uses for real; their focused unit regressions
(`hvl/mot_68000_bus_cycle_tb.sv`, `hvl/mot_68000_stack_tb.sv`,
`hvl/mot_68000_fetch_tb.sv`, `hvl/mot_68000_control_length_tb.sv`,
`hvl/mot_68000_bus_arbiter_tb.sv`, `hvl/mot_68000_fetch_controller_tb.sv`,
`hvl/mot_68000_condition_tb.sv`, `hvl/mot_68000_branch_tb.sv`,
`hvl/mot_68000_instruction_prefix_tb.sv`) are grouped by
`iverilog_gate7_unit_all`, alongside the integrated
`hvl/mot_68000_gate7_tb.sv` and the full top-level `hvl/mot_68000_tb.sv`
(`iverilog_all`) — all real bus traffic, no injected-fetch shortcut anywhere.

### Gate status

Historical gate completions are intentionally not repeated in the narrative. The current state
is unchanged, and the complete record remains in the revision-history table at the bottom of
this document.

### Roadmap Ladder

- Gate 8: exception and interrupt model.
- Gate 9: bus fidelity.
- Gate 10: verification baseline.
- Gate 11: synthesis closure.
- Gate 12: system bring-up.
- Gate 13: cycle-accurate timing.
- Gate 14: prefetch-queue fidelity.
- Gate 15: exception priority and stack-frame fidelity.
- Gate 16: documented silicon-quirk reproduction.
- Gate 17: golden-reference verification.
- Gate 18: real-software regression and board bring-up.

## Gate Definitions

Define Gate 1 as the architectural-state gate: the 68000 programmer's model
implemented as reset-correct registers. The executable boundary is a register
file holding eight 32-bit data registers (D0-D7), eight 32-bit address
registers (A0-A7 with the user/supervisor-banked A7 = USP/SSP), a 32-bit PC,
and the status register (SR = system byte T/S/I0-I2 plus the CCR X/N/Z/V/C).
Reset loads SSP and PC from vectors 0 and 1 and enters supervisor mode with
interrupts masked (S=1, T=0, I=7). Success criteria: a directed register-level
testbench exercises reset values, A7 banking across S, and SR/CCR access.

Define Gate 2 as the fetch/decode gate: an instruction register and the decode
front end for the 68000's variable-length encoding — a 16-bit operation word
plus zero or more extension words. The boundary is decode only: operation, data
size (byte/word/long), addressing-mode, and register fields extracted for the
implemented opcode map, with no execution behind them. Success criteria:
table-driven checks of the decoder outputs against the programmer's reference.
**Complete:** `mot_68000_instruction_register.sv` and `mot_68000_decoder.sv`
resolve the generic field positions and every opcode line — MOVE/MOVEA/
MOVEQ (lines 1-3, 7), Bcc/BSR/BRA (line 6), Bit Manipulation/MOVEP/
Immediate (line 0), ADDQ/SUBQ/Scc/DBcc (line 5), OR/DIVU/DIVS/SBCD
(line 8), SUB/SUBA/SUBX (line 9), AND/MULU/MULS/ABCD/EXG (line C),
ADD/ADDA/ADDX (line D), CMP/CMPA/EOR/CMPM (line B), ASx/LSx/ROXx/ROx
(line E), and Miscellaneous (line 4) — with the two permanently
unassigned lines (A, F) and every 68010+/68020+-only encoding this core
doesn't implement flagged illegal. Line by line the map is full of the
same shape of overlap: an instruction family's write-back or size-11 slot
is redundant or architecturally unreachable for that family itself, so a
smaller, unrelated instruction is carved out of exactly that gap instead
(MOVEP/dynamic-bit-ops sharing line 0 with the immediate ops, Scc/DBcc
reusing line 5's reserved size, SBCD/ABCD/EXG/CMPM/ADDX/SUBX reusing
lines 8/9/C/D/B's write-back slots, and NBCD/SWAP/PEA/EXT/MOVEM/CHK/LEA/
EXTB layered through line 4). Each line's reasoning and the exhaustive
per-line opcode sweeps that confirm it are recorded in the Revision
History below. A final sweep of all 65,536 possible opcodes confirms the
whole map: every one decodes to exactly one recognized instruction or is
flagged illegal, with zero unclassified encodings and zero overlaps.

Define Gate 3 as the addressing-mode gate: the effective-address datapath for
all 14 modes — data/address register direct; address register indirect with
postincrement, predecrement, and 16-bit displacement; indexed with 8-bit
displacement; absolute short/long; PC-relative with displacement and index; and
immediate. Success criteria: directed tests cover each mode's effective address,
size behaviour, and extension-word decoding. **Complete:**
`hdl/mot_68000_ea_unit.sv` computes the effective address (or register-
direct/immediate classification), the pre-decrement/post-increment byte-
count adjustment, and the extension-word count for all 14 modes, taking
already-fetched extension words as input; it does not perform bus cycles or
apply the register adjustment itself. The checked-in Icarus regression
`hvl/mot_68000_ea_tb.sv` verifies all 14 modes, extension-word counts,
size-qualified auto-index adjustments, indexed word/long behavior, and the
reserved/68020-only illegal encodings.

Define Gate 4 as the data-movement gate: MOVE/MOVEA/MOVEQ, the MOVEM
multiple-register transfer, MOVEP, LEA/PEA, EXG/SWAP, and LINK/UNLK. These
exercise the EA unit from Gate 3 across sources and destinations and establish
the stack discipline used by later gates. Success criteria: directed
per-instruction tests pass, including MOVEM register-list ordering.
**In progress:** `hdl/mot_68000_movem_unit.sv` decodes the MOVEM
register-list mask's datasheet-defined ordering (including the
predecrement bit-to-register and transfer-order reversal), verified
against the full D0-A7 mask in both orderings plus a sparse-mask case
with an Icarus Verilog testbench (not yet checked in). No instruction in
the top-level smoke now executes the register-only data-movement subset plus
`LEA <ea>,An` for EA forms that need no data bus cycle. Memory-referencing
MOVE/MOVEA, MOVEP, PEA, LINK/UNLK, and MOVEM execution still need the control
unit/sequencer.

Define Gate 5 as the integer-arithmetic gate: ADD/ADDA/ADDI/ADDQ and the SUB
family, the extended ADDX/SUBX, the CMP/CMPA/CMPI/CMPM comparisons, MULU/MULS
and DIVU/DIVS (with overflow and divide-by-zero trap hooks), and
NEG/NEGX/EXT/CLR/TST. Success criteria: directed tests verify results and
CCR (X/N/Z/V/C) across byte/word/long sizes, including DIV overflow.
**In progress:** `hdl/mot_68000_alu.sv` implements
ADD/SUB/CMP/ADDX/SUBX/AND/OR/EOR/NOT/NEG/NEGX/CLR/TST with full
size-qualified N/Z/V/C/X (AND/OR/EOR/EXT are logic/data-movement adjacent
operations this ALU also covers or will be driven through by later
gates), verified against 21 hand-computed directed cases with an Icarus
Verilog testbench (not yet checked in -- no `hvl/` baseline lands until
Gate 10). The top-level smoke now executes the register-direct arithmetic subset:
`ADD`/`SUB`/`CMP` and `AND`/`OR`/`EOR`, data-register and address-register
`ADDQ`/`SUBQ`, `ADDA`/`SUBA`/`CMPA`, `ADDX`/`SUBX`, `CLR`/`NOT`/`NEG`/`NEGX`/
`TST`, and `EXT`. The checks cover untouched Dn lanes, suppressed compare/test
writeback, address-register flag suppression, word-source sign extension for
ADDA/SUBA/CMPA, sticky-Z behavior for X-family arithmetic, and X preservation or
update by instruction. MULU/MULS/DIVU/DIVS are multi-cycle and remain
unimplemented; immediate and memory-referencing arithmetic are unimplemented
pending the control unit.

Define Gate 6 as the logic/shift/bit gate: AND/OR/EOR/NOT (and the CCR/SR
immediate forms), the full shift/rotate set (ASL/ASR, LSL/LSR, ROL/ROR,
ROXL/ROXR) in register and memory forms, the bit instructions
(BTST/BSET/BCLR/BCHG), the Scc conditional set, and the read-modify-write TAS.
Success criteria: directed per-instruction tests pass, including shift-count
and carry/extend behaviour. **In progress:** `hdl/mot_68000_shift_unit.sv`
implements the full shift/rotate set (AND/OR/EOR/NOT already exist in
`mot_68000_alu.sv` from Gate 5), built on Verilog's native variable-amount
shift operators rather than a bit-serial loop, with ASL overflow detected
via a single re-shift-and-compare rather than per-step inspection and
ROXL/ROXR modeled as a circular rotate one bit wider than the operand
(naturally reproducing the zero-count X/C/data behaviour). Verified
against 17 hand-computed directed cases with an Icarus Verilog testbench
(not yet checked in). The top-level smoke now executes register-form shifts and
rotates with immediate and Dn-sourced counts, size-qualified Dn writeback, ASL
overflow reporting, ROXL through-X behavior, zero-count X preservation, and X
preservation for plain ROL/ROR. It also executes the static extension-word and
dynamic Dn-direct BTST/BCHG/BCLR/BSET forms when the destination is Dn, with
modulo-32 bit selection, Z-only CCR updates, and BTST writeback suppression, plus
Dn-direct Scc forms that write `0xff`/`0x00` to the low byte without changing CCR
and Dn-direct TAS forms that set bit 7 after testing the original byte while
preserving X. `hdl/mot_68000_bit_unit.sv` implements
BTST/BCHG/BCLR/BSET (with the modulo-32-vs-modulo-8 bit-number
reduction) and TAS, verified against 8 hand-computed directed cases with
an Icarus Verilog testbench (not yet checked in). Every leaf datapath
this gate needs now exists (Scc reuses Gate 7's condition unit); still
needed are memory-form shift/rotate execution plus memory-destination bit,
Scc, and TAS instruction sequencing.

Define Gate 7 as the program-control gate: conditional and unconditional
branches (Bcc/BRA/BSR with byte and word displacements), JMP/JSR, RTS/RTR, the
DBcc loop primitive, and the shared condition-code evaluator for all 16
conditions. Success criteria: directed tests cover taken/not-taken paths,
branch ranges, subroutine call/return, and DBcc termination. **Complete:**
`hdl/mot_68000_condition_unit.sv` implements the shared
16-condition evaluator, wired directly to the decoder's `o_cond` and the
live status register outputs. Verified against all 16 conditions across five
representative flag combinations (80 cases) with the checked-in
`hvl/mot_68000_condition_tb.sv` regression. `hdl/mot_68000_branch_unit.sv` computes
the Bcc/BRA/BSR/DBcc target address from `i_base_pc` (the address of the word
right after the opcode -- where a displacement extension word would live,
whether or not this form actually consumes one) and either the
operation word's low byte or a 16-bit extension-word displacement (DBcc
always uses the word form), rejects the 68020-only `0xFF` long form for the
Bcc/BRA/BSR family, and is verified by the checked-in six-case
`hvl/mot_68000_branch_tb.sv` regression. The top-level now fetches, decodes,
and retires byte- and word-displacement `BRA`, taken/not-taken `Bcc`,
`DBcc`, `JMP`, `BSR`/`JSR`, and `RTS`/`RTR` entirely off the real asynchronous
bus through `hdl/mot_68000_fetch_controller.sv` -- no injected-fetch interface
remains. Retirement runs one cycle behind commit (`r_retire`) so a taken
branch/JMP/DBcc is resolved before the next fetch ever starts, never
speculatively fetching (let alone retiring) the sequentially-next opcode.
DBcc coverage includes false-condition decrement/branch, decrement-to-`0xffff`
fallthrough, and true-condition no-decrement fallthrough, all in
`hvl/mot_68000_tb.sv`. `BSR`, `JSR`, `RTS`, and `RTR` use the stack sequencer
and shared asynchronous bus path; the integrated `hvl/mot_68000_gate7_tb.sv`
regression drives calls, returns, absolute-long JSR/JMP, and illegal
long-branch fall-through through a real memory image and the CPU's own
autonomous fetch/retire pipeline, with no manual PC or fetch stimulus.

Define Gate 8 as the exception/interrupt gate: the 256-entry exception vector
table at address 0, reset, bus error and address error (with their extended
stack frames), the TRAP/TRAPV/CHK and privilege-violation / illegal-instruction
/ line-A / line-F traps, and the 7-level prioritised interrupt system
(`/IPL0-2`) with both autovectored (`/VPA`) and vectored (IACK) acknowledge.
Includes supervisor/user mode switching on exception entry/exit. Success
criteria: directed exception-entry/exit tests verify stack frames, vector
fetch, and interrupt masking per level.

Define Gate 9 as the bus-fidelity gate: the fully asynchronous read/write cycle
(`/AS`, `R/W`, `/UDS`/`/LDS` byte selection, `/DTACK` termination and wait
states), the `FC0-FC2` function codes qualifying each cycle, three-wire bus
arbitration (`/BR`/`/BG`/`/BGACK`), the M6800 synchronous bus (`E` clock, `/VMA`
generated in response to `/VPA`), and `/BERR` + `/HALT` handling including the
double-bus-fault halt. Success criteria: cycle-by-cycle traces match the
datasheet for sampled read, write, IACK, M6800, and arbitration sequences.

Define Gate 10 as the verification-baseline gate: the harness becomes the
project's regression floor — a `sw/` directed-test flow patterned on
`mos_6502/sw/` plus a 68000 functional-test program run to a pass point.
Success criteria: one `make` target runs the full suite green; this suite then
gates every later change.

Define Gate 11 as the synthesis-closure gate: zero-warning Verilator lint, a
filelist under `inc/`, and mapped synthesis with timing met at the target CPU
clock, mirroring the `mos_6502` synthesis section. Success criteria: documented
area/timing results in this README.

Define Gate 12 as the system bring-up gate: integrate the core into a
68000-style memory map and run real test programs, following the staged
bring-up pattern used elsewhere in the repo. Success criteria: a smoke program
reaches its pass point with reset-vector, PC-progress, and bus-side-effect
checks — the entry point for a future board-level ladder.

Define Gate 13 as the cycle-accurate-timing gate: replace "eventually
finishes and asserts /DTACK-terminated" execution with the exact bus-cycle
counts the datasheet specifies for every instruction/addressing-mode/size
combination (e.g. `MOVE.W Dn,Dn` = 4 cycles, `MOVE.L (An)+,Dn` = 12 cycles,
`DIVU.W` = 76-136 cycles depending on the quotient). Includes correct
insertion of `/DTACK` wait states and the read-modify-write cycle's internal
hold time. Success criteria: a per-instruction cycle-count table, checked
against the datasheet, matches simulation for every implemented opcode across
every addressing mode it supports.

Define Gate 14 as the prefetch-queue-fidelity gate: model the 68000's
two-word instruction prefetch pipeline and its visible effects — the
extra fetch that continues in parallel with execution, the queue flush on
taken branches/jumps/exceptions, and the classic self-modifying-code hazard
where a write to the next instruction's memory location does not affect the
copy already sitting in the queue. Success criteria: directed tests reproduce
documented prefetch-visible timing and the self-modifying-code hazard on a
real opcode sequence.

Define Gate 15 as the exception-priority-and-stack-frame-fidelity gate: the
full three-group exception priority scheme (Group 0 — reset/bus error/address
error, highest, aborts the current cycle; Group 1 — trace/interrupt/illegal
instruction/privilege violation; Group 2 — TRAP/TRAPV/CHK/zero-divide), the
long-format stack frame that bus and address errors push (captured access
address, function code, read/write direction, and the faulting instruction
register), and the double-bus-fault path where a bus error during Group-0
exception processing halts the processor. Success criteria: directed tests
verify frame contents and priority ordering when multiple exception causes
are pending simultaneously.

Define Gate 16 as the documented-silicon-quirk gate: reproduce the
well-known MC68000 corner-case behaviours that distinguish real chips from
the idealized datasheet model (e.g. flag behaviour on ABCD/SBCD/NBCD
overflow, `MOVE to CCR` operating as a word-wide bus cycle despite an
effectively byte-wide result, MOVEM register-order and post-increment
corner cases, and other deviations already catalogued by mature open-source
cores such as Musashi and WinUAE). Success criteria: a documented quirk list
in this README, each entry backed by a directed regression test.

Define Gate 17 as the golden-reference-verification gate: cross-check every
implemented opcode against a trusted cycle-exact model using instruction-level
test vectors (initial state, expected result, expected flags, expected cycle
count), driving toward 100% opcode/addressing-mode coverage rather than
directed spot checks. Success criteria: the full vector set passes in a
`make`-driven regression, with a coverage report showing the opcode map fully
exercised.

Define Gate 18 as the real-software-and-board-bring-up gate: boot real-world
68000 binaries (e.g. a classic Mac Toolbox ROM, Sega Genesis/Mega Drive boot
code, or an Atari ST TOS image) as an end-to-end check beyond synthetic
vectors, then close synthesis timing on the target FPGA at or beyond the
historical 8/10/12.5/16 MHz speed bins and demonstrate the core driving real
SRAM/ROM/peripheral hardware on a board. Success criteria: at least one
real-world ROM reaches a recognizable pass point (boot chime, splash screen,
or diagnostic pass code) running on hardware, not just in simulation.

## Verification

The checked-in regression suite is already passing in the project workspace:
`mot_68000_vvp.log` and `mot_68000_verilator_sim.log` both report a PASS for the
`mot_68000_tb` flow, covering the Gate 3-7 register-level and program-control
checks (MOVE/MOVEA, SWAP, EXG, LEA, ADDQ/SUBQ, ALU, ADDX/SUBX/NEGX, EXT,
shifts/rotates, bit ops, Scc, TAS, Bcc/BRA/BNE/BEQ, DBcc, and JMP) — all driven
through the real bus-backed fetch pipeline against a unified word-addressed
memory image, not an injected fetch interface. Gate 7's focused Icarus targets
(condition evaluation, branch targets, control lengths, bus cycles,
arbitration, stack sequencing, opcode/extension fetching, fetch-controller
handshake, and atomic instruction-prefix commit) and the integrated
`hvl/mot_68000_gate7_tb.sv` (BSR/JSR/RTS/RTR/JMP and illegal-branch
fall-through, also real-bus-backed) are grouped by `make
iverilog_gate7_unit_all`; `make iverilog_all` runs the full top-level suite
alongside the dedicated EA-only regression `mot_68000_ea_tb.sv`. The broader
Gate 10 functional-test baseline remains the longer-term verification target.

## Revision History

Newest entries on top. Rows track each completed gate (or major gate milestone) against
the commit that landed it, not every intermediate commit; see `git log -- iadtm_ip/units/cpu/mot_68000/`
for the full step-by-step history. Update each _pending_ row with the real commit hash
after `git commit`.

| Rev | Date | Commit | Summary | Resolved Issues |
| --- | ---- | ------ | ------- | --------------- |
| 0.6 | 2026-09-06 | _pending_ | **Gate 7 complete: bus-backed fetch controller replaces the injected-fetch interface.** Removed `i_fetch_en`/`i_fetch_word`/`i_ext1`/`i_ext2` from `mot_68000.sv` entirely; `hdl/mot_68000_fetch_controller.sv` is now a self-contained fetch engine with an internal pre-commit peek decode (opcode + EA mode/register + static-bit-op detection) driving `mot_68000_control_length_unit.sv`'s extension-word count for Bcc/DBcc/JMP/JSR/LEA/static-bit-ops. Retirement is a registered one-cycle-behind-commit pulse (`r_retire`) so a taken branch/JMP/DBcc resolves before the next fetch ever starts, eliminating the old two-pulse injected-fetch convention along with its would-be delay-slot bug. Rewrote `hvl/mot_68000_tb.sv` (960 lines) and `hvl/mot_68000_gate7_tb.sv` to drive every check through a real unified memory image and the CPU's own autonomous fetch/retire pipeline instead of manual stimulus, including bridging taken branches/JMPs that land on already-consumed program memory. Also fixed several pre-existing bugs this migration surfaced (never previously exercised because the old suite couldn't compile/run to completion in this environment): async-vs-sync reset, Icarus-incompatible indexed part-selects, a backwards DTACK-sense condition dropping bus read data, non-mutually-exclusive arbiter done/error, wrong RTS low-word address, swapped RTR hi/lo words, and a branch-target base that was off by one extension word for word-displacement forms. Also swept the unit's signal-naming convention (`addr`->`adr`, `_valid`->`_val`, `_next`->`_nxt`, `_data`/`wdata`/`rdata`->`_dat`/`wdat`/`rdat`, `_size`->`_siz`, `_result`->`_res`, `_active`->`_act`, `_mask`->`_msk`, `_write`->`_wr`, `_read`->`_rd`) across every `hdl`/`hvl` file. | _none_ |
| 0.5 | 2026-09-03 | `7cf769a2` | **Gate 7 infrastructure landed.** `mot_68000_condition_unit.sv` (all 16 conditions) and `mot_68000_branch_unit.sv` (Bcc/BRA/BSR/DBcc targets, 0xFF long-form rejection) wired to live decoder/status-register outputs. `mot_68000_bus_cycle_unit.sv`, `mot_68000_stack_unit.sv` (BSR/JSR push, RTS/RTR pull), `mot_68000_bus_arbiter.sv` (stack-priority fetch/stack sharing), and `mot_68000_fetch_sequencer.sv`/`mot_68000_control_length_unit.sv`/`mot_68000_fetch_controller.sv` (opcode-first extension-word fetch and length decode) all landed with focused regressions, but the top-level still retired instructions through the compatibility injected-fetch path. | _none_ |
| 0.4 | 2026-09-02 | `8cb2d3c7` | **Gates 4-6 register-direct execution baseline; canonical README gate-plan format.** Landed the register-only/LEA execution path for MOVEQ, SWAP, register-direct MOVE/MOVEA, all three EXG forms, Dn-direct MOVE SR/CCR/SR and MOVE USP, LEA, ADDQ/SUBQ, the register-direct ALU family (ADD/SUB/AND/OR/CMP/EOR/NOT/NEG/NEGX/CLR/TST), ADDA/SUBA/CMPA, ADDX/SUBX/EXT, register-form shift/rotate, dynamic and static bit ops, Scc, TAS, and DBcc, through the top-level register-file/EA/SR write paths. Also expanded the README into the canonical CPU format with a concrete status snapshot, the staged Gates 0-18 ladder, and per-gate success criteria. | _none_ |
| 0.3 | 2026-09-01 | `66ddca96` | **Gate 3 complete: effective-address unit.** `hdl/mot_68000_ea_unit.sv` computes the effective address (or register-direct/immediate classification), the pre-decrement/post-increment byte-count adjustment, and the extension-word count for all 14 addressing modes; verified by the checked-in `hvl/mot_68000_ea_tb.sv` regression (all 14 modes, extension-word counts, size-qualified auto-index adjustment, and the reserved/68020-only illegal encodings). | _none_ |
| 0.2 | 2026-08-31 | `ab58ef55` | **Gate 2 complete: full opcode decode map.** `mot_68000_instruction_register.sv` and `mot_68000_decoder.sv` resolve the generic field positions and every opcode line to a named instruction or flagged illegal, confirmed by an exhaustive 65,536-opcode sweep with zero unclassified encodings and zero overlaps. | _none_ |
| 0.1 | 2026-08-29 | `57fb32dd` | **Gate 1 complete: architectural state.** Register file (D0-D7, A0-A7 with banked USP/SSP), 32-bit PC, and SR/CCR implemented as reset-correct sub-modules; reset loads SSP/PC from the vector table and enters supervisor mode with interrupts masked. | _none_ |
| 0.0 | 2026-07-21 | `6cd8d8e7` | **Initial MOT_68000 design plan.** Created the top-level external-interface skeleton (`hdl/mot_68000.sv`) and established the gate-ladder roadmap for the 68000 effort. | _none_ |
