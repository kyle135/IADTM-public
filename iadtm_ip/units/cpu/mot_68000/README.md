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
fix already applied, and not yet exercised by any checked-in test.

Gate 8 (exception/interrupt model) is now in progress. Its first slice
landed a generic exception-entry mechanism, reusing `mot_68000_stack_unit.sv`'s
bus-cycle sequencer via a new `EXCEPTION` op that pushes the short-format
6-byte stack frame (old SR at SP-6, old PC at SP-4/SP-2) and reads back the
2-word vector-table entry, exercised end-to-end through the simplest concrete
trap: the explicit `ILLEGAL` instruction (`$4AFC`, vector 4). Its second
slice wired every other architecturally-undefined opcode to the same
mechanism: `w_dec_illegal` (decoder's `o_illegal`, covering both permanently-
unassigned lines A/F and the other undefined encodings already resolvable at
this gate) now traps too, routed to vector 10 for Line A, vector 11 for
Line F, and vector 4 for everything else (the explicit `ILLEGAL` opcode's own
line is 4, so it shares that vector with no special-casing needed). On
retire, the top level forces SR's S=1/T=0 (entering supervisor mode, tracing
off, I2-I0 and the CCR untouched) and reuses the exact same stack-op/PC-
write/fetch-restart plumbing BSR/JSR/RTS/RTR already use — no new top-level
control path was needed beyond the trigger condition, the vector-select mux,
and the SR-write mux. Its third slice added privilege violation (vector 8):
the two privileged forms that already had a real (if S-gated) execution
path — MOVE to SR and MOVE USP — now trap through the same mechanism when
attempted outside supervisor state, instead of just silently not executing.
ANDI/ORI/EORI to SR are also privileged but aren't executed at all yet
(their immediate-source memory-referencing sequencing is Gate 9 work), so
their privilege check is follow-on work alongside that.

Verified by a directed `EXCEPTION`-op case in `hvl/mot_68000_stack_tb.sv`
(real bus cycles: exact SR/PC push addresses and values, exact vector-fetch
address, correct resulting SP/PC) plus an integration regression,
`hvl/mot_68000_exception_tb.sv`, that fetches real Line-A, Line-F, and (with
S forced to 0, standing in for Gate 9's still-unwired RTE) a privileged
MOVE USP opcode through the CPU's own autonomous pipeline and confirms the
top-level vector-select glue lands on the right vector each time, including
that the attempted privileged instruction genuinely did not execute. That
migration also surfaced a real, pre-existing typo in `hvl/mot_68000_tb.sv`'s
own stimulus (`$75FF` for "MOVEQ #-1,D2" has bit 8 set, an invalid MOVEQ
encoding decoder correctly flagged `illegal` all along — harmless before
Gate 8 gave that flag real consequences, since nothing acted on it; now
fixed to the real encoding, `$74FF`).

Its fourth slice added the two software traps, TRAP #n (vector 32+n,
unconditional) and TRAPV (vector 7, only when V is set) — both
self-contained (no dependent datapath, just a decode field and, for TRAPV,
the already-live V flag), verified by three more phases in
`hvl/mot_68000_exception_tb.sv`: a real `TRAP #3` traps through vector 35;
a real ADD.B that overflows a signed byte (setting V=1) followed by a real
`TRAPV` traps through vector 7; and a second `TRAPV` with V=0 (a non-
overflowing ADD.B) is confirmed to *not* trap, falling through to the next
instruction instead. CHK was deliberately **not** wired this slice: unlike
every trap type above, it has no execution path at all yet — it's decoded
(`w_dec_is_chk`) but never given a real bounds-check datapath (Dn compared
against 0 and the source operand), the same reason ANDI/ORI/EORI to SR's
privilege check waits on Gate 9. Wiring a trap for it now would mean
inventing a condition with no real comparison behind it; building CHK's
actual range-check logic is follow-on work in its own right, not just a
trigger-wiring exercise like TRAP/TRAPV were.

Its fifth slice added address error (vector 3) and bus error (vector 2).
Address error: JMP/JSR only actually redirect when their computed target is
even (`!w_ea_adr[0]`, added to `w_exec_jmp`/`w_exec_jsr`'s own guards); an
odd target traps instead of executing. Bcc/BRA/BSR/DBcc targets and
RTS/RTR's pulled PC can architecturally be odd too, but checking those
safely means touching already-verified Gate 7 branch/stack `exec_*`
conditions, so that's follow-on work, not part of this slice. Bus error:
`w_fc_err`/`w_stack_err` (one-cycle completion pulses from
`mot_68000_bus_arbiter`, exactly like `w_fc_valid`/`w_stack_done`) OR
together into `w_exc_buserr`, which -- unlike every other Gate 8 trigger --
isn't gated by `r_retire`; it fires whenever an errored fetch or stack bus
cycle completes, async to decode/retire. Its saved PC uses `w_pc` (not
`w_fc_next_pc`, which may be stale for a fetch that never committed) -- a
real but approximate stand-in; genuine bus/address-error fidelity (the
long-format frame capturing the actual faulting address/function-code/
instruction register, plus double-bus-fault handling for an error during
exception entry itself) is explicitly **Gate 15** work per this document's
own roadmap, not this gate's.

Verified by two more phases in `hvl/mot_68000_exception_tb.sv`: a real
`LEA (xxx).L,A0` loading an odd address, followed by a real `JMP (A0)`,
traps through vector 3 without executing the jump (confirmed by checking
A0 still holds the LEA's result, not a redirected PC); and a real
`JMP (POISON_ADR).L` to a genuinely unmapped address (decoded from the
testbench's own address bus, not a testbench-forced signal disconnected
from what the DUT is doing -- `berr_n` asserts precisely when a real bus
cycle addresses that location) executes normally, then the *fetch* at that
address bus-errors and traps through vector 2.

Getting the bus-error phase working surfaced a real, pre-existing bug in
`mot_68000_bus_arbiter.sv`, never before exercised because nothing had ever
triggered a genuine `/BERR` through it: `o_fetch_done`/`o_stack_done` were
defined mutually exclusive with the error case (`... & !r_done_err`), but
both `mot_68000_fetch_sequencer.sv` and `mot_68000_stack_unit.sv` structure
their own bus-completion handling as `if (i_bus_done) begin if (i_bus_err)
... end` -- expecting `done` to fire unconditionally on completion with
`err` as a qualifier, exactly matching `mot_68000_bus_cycle_unit.sv`'s own
convention one level down. With the old arbiter logic, a real bus error
never signaled completion to either client at all, permanently deadlocking
whichever one was waiting -- invisible until this slice's bus-error test
finally drove a genuine `/BERR` all the way through the arbiter instead of
directly against `bus_cycle_unit` (as `mot_68000_stack_tb.sv`'s own
existing error-path coverage does). Fixed by removing the `!r_done_err`
qualifier from `o_fetch_done`/`o_stack_done`; `mot_68000_bus_arbiter_tb.sv`'s
own bus-error case had baked in the bug as its expected behavior
(asserting `stack_done` must stay low during a stack error) and needed
updating to the corrected semantics (`stack_done` now correctly asserts
alongside `stack_error`; only the wrong-client routing is a real bug).

Its sixth slice added RTE, completing the entry/return round trip for
every trap built so far -- reusing `OP_RTR`'s pull mechanism completely
unchanged, just exposing the full pulled word (a new `o_sr` output)
alongside the existing CCR-only `o_ccr`. A seventh attempt at reset's own
SSP/PC vector-0/1 load was implemented and then reverted within this
slice: the RTL itself was clean, but every existing top-level testbench
places its test program directly at address 0 -- the exact range real
vector loading would read as the SSP/PC table instead -- so making it real
immediately broke the main regression. Landing it properly means
relocating every testbench's program and adding matching vector entries,
real work in its own right; see [Gate Definitions](#gate-definitions)
below for the full account.

Every other Gate 8 trap type (CHK, once it has a real execution path;
reset's own vector-0/1 load; and the prioritized interrupt system with
autovector/IACK) reuses this same mechanism and remains follow-on work —
see [Gate Definitions](#gate-definitions) below.

Full bus fidelity, verification baseline, and synthesis remain future gates.
The historical milestone record remains in the revision-history table at the
bottom of this document.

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
| Exceptions / interrupts | `mot_68000_stack_unit.sv`'s new `EXCEPTION` op implements the generic entry mechanism (push old SR+PC short-format frame, read the 2-word vector-table entry), wired to the top level's SR-write mux and reusing the existing stack-op/PC-write/fetch-restart plumbing. Exercised by the explicit `ILLEGAL` instruction, every other architecturally-undefined opcode (vectors 4/10/11 by line), privilege violation on MOVE to SR/MOVE USP/RTE (vector 8), TRAP #n (vector 32+n), TRAPV when V is set (vector 7), an odd JMP/JSR target (vector 3), and a fetch/stack bus error (vector 2, short-format frame with an approximate saved PC). RTE (vector 8's counterpart on the way out) reuses the existing `OP_RTR` pull unchanged, restoring the full SR via a new `o_sr` output. | ANDI/ORI/EORI to SR's privilege check once Gate 9 makes them executable; CHK's range-check datapath (no execution path exists yet) and its trap; odd Bcc/BRA/BSR/DBcc targets and RTS/RTR's pulled PC for address error; the long-format bus/address-error frame and double-bus-fault handling (Gate 15); the 256-entry table's remaining vector assignments; reset's own SSP/PC vector-0/1 load (attempted and reverted - needs every testbench's program relocated first); the 7-level auto/vectored interrupt system. | Exception-entry stack frames match the datasheet (done for the short format); autovector and vectored IACK cycles both work. |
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

Gate 8 (exception and interrupt model): the generic exception-entry
mechanism and its first exercised trap (`ILLEGAL`, vector 4) are complete and
verified; every other trap type and the interrupt system remain. See the
Gate 8 entry under [Gate Definitions](#gate-definitions) below for what's
landed versus outstanding.

Gates 0 through 7 are complete in the checked-in regression. See the Gate 7
entry under [Gate Definitions](#gate-definitions) below for what "complete"
covers, and the Current State and Design Work Spec sections above for the
narrower follow-on items (generic EA-referencing extension-word coverage, the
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
fetch, and interrupt masking per level. **In progress:** the generic
entry mechanism is implemented in `mot_68000_stack_unit.sv`'s new
`EXCEPTION` op -- given the (old) SR/PC and a vector number, it pushes the
short-format 6-byte frame (SR at SP-6, PC high word at SP-4, PC low word at
SP-2 -- the same word layout RTR already reads back, just the full SR
instead of only its low byte) and then reads the 2-word vector-table entry
at `vector*4`, returning it the same way RTS/RTR return a pulled PC. The top
level triggers this on `r_retire && (w_dec_is_illegal_instr || w_dec_illegal)`
-- the explicit `ILLEGAL` opcode (`$4AFC`) plus decoder's `o_illegal` (every
other architecturally-undefined encoding this gate can already resolve,
including both permanently-unassigned lines A and F). A 3-way vector-select
mux routes Line A to vector 10, Line F to vector 11, and everything else
(including the explicit `ILLEGAL` opcode, whose own line is 4, not A or F)
to vector 4 -- no special-casing needed since that opcode's line naturally
falls into the "everything else" case. The top level forces SR's S=1/T=0
that same cycle (leaving I2-I0 and the CCR alone) via the existing
privileged-SR-write mux, and reuses BSR/JSR/RTS/RTR's existing
stack-op/PC-write/fetch-restart plumbing unchanged for the post-entry
redirect -- no new top-level control path was needed beyond the trigger
condition and the vector-select mux. Verified by a directed `EXCEPTION`-op
case in `hvl/mot_68000_stack_tb.sv` against real bus cycles (exact push
addresses/values, exact vector-fetch address, correct resulting SP/PC), plus
a new integration regression, `hvl/mot_68000_exception_tb.sv`, that fetches
real `$A000`/`$F000` opcodes through the CPU's own autonomous pipeline and
confirms the vector-select mux itself (not just the stack_unit op) resolves
to the right vector and pushes the right frame each time -- the pushed PC in
both cases is the address *after* the trapping opcode, not the opcode's own
address, matching the "next sequential address" convention already used for
BSR/JSR return addresses. The full existing regression
(`iverilog_gate7_unit_all`, `iverilog_ea_all`, and a Verilator run)
re-passes; getting there surfaced and fixed a real, pre-existing typo in
`hvl/mot_68000_tb.sv`'s own MOVEQ #-1,D2 stimulus (`$75FF`, bit 8 set, an
invalid MOVEQ encoding decoder had always correctly flagged `illegal` --
harmless before this gate gave that flag real consequences; now `$74FF`).

Privilege violation (vector 8) came next: `w_exc_priv` fires when MOVE to SR
or MOVE USP -- the two privileged forms that already had a real (if
S-gated) execution path -- is attempted with `!w_sr_s` (user mode), folded
into the same `w_exc_trigger`/vector-select mux (`w_exc_priv` takes priority
over the Line A/F/generic-illegal cases, though the two conditions can never
overlap in practice since MOVE to SR/MOVE USP are never themselves
`w_dec_illegal`). Attempting the privileged form no longer silently does
nothing in user mode; it now genuinely traps. ANDI/ORI/EORI to SR are also
privileged but aren't executed at all yet (their immediate-source
memory-referencing sequencing is Gate 9 work), so their privilege check is
follow-on work alongside that -- not a gap in this trigger's logic, just
nothing to gate yet. Verified by a third phase in
`hvl/mot_68000_exception_tb.sv`: with SR's S bit forced to 0 (standing in
for Gate 9's still-unwired RTE, the normal way back to user mode -- the same
kind of non-PC-state setup poke already used for SSP), a real MOVE USP
opcode traps through vector 8, pushes the correct (old, user-mode) SR and
post-opcode PC, re-enters supervisor mode, and -- critically -- leaves A0
unwritten, confirming the privileged instruction genuinely did not execute.
The full regression re-passes unchanged.

TRAP #n and TRAPV came next -- the two software traps, and the first two
trap types in this gate needing no S-gated execution path at all: TRAP
always traps (vector `32 + opcode[3:0]`, decoded directly as
`w_dec_disp8[3:0]`); TRAPV traps only when V is set at retire
(`w_dec_is_trapv && w_sr_v`, vector 7 -- decoder flags being mutually
exclusive per opcode means the vector-select mux doesn't need to re-check
`w_sr_v` once it knows `w_exc_trigger` fired for a `w_dec_is_trapv` opcode).
Verified by three more phases in `hvl/mot_68000_exception_tb.sv`: a real
`TRAP #3` traps through vector 35; a real byte-sized ADD that overflows
(setting V=1) followed by a real `TRAPV` traps through vector 7; and a
second `TRAPV` with V=0 is confirmed to fall through instead of trapping.
CHK was deliberately **not** wired alongside these: it has no execution
path at all yet (decoded via `w_dec_is_chk` but never given a real
bounds-check datapath comparing Dn against 0 and the source operand), so
there is nothing real to trap on -- the same category of gap as
ANDI/ORI/EORI to SR's privilege check, which waits on Gate 9 giving those
forms a real execution path first.

Address error and bus error came next. Address error (vector 3): JMP/JSR
only actually redirect when their computed target is even
(`w_exec_jmp`/`w_exec_jsr` gained a `!w_ea_adr[0]` guard); an odd target
reaches `w_exc_addr_err` instead and traps rather than executing. Bcc/BRA/
BSR/DBcc targets and RTS/RTR's pulled PC can architecturally be odd too,
but checking those safely means touching already-verified Gate 7 branch/
stack `exec_*` conditions, so that stays follow-on work. Bus error
(vector 2): `w_exc_buserr = w_fc_err || w_stack_err` -- unlike every other
trigger in this gate, not gated by `r_retire`, since it fires whenever an
errored fetch or stack bus cycle completes, async to decode/retire. Its
saved PC uses `w_pc` rather than `w_fc_next_pc` (which may be stale for a
fetch that never committed) -- a real but approximate stand-in; the
long-format frame (faulting address/function-code/instruction register)
and double-bus-fault handling are explicitly **Gate 15** work per this
document's own roadmap. Verified by two more phases in
`hvl/mot_68000_exception_tb.sv`: a real odd-target `JMP (A0)` traps through
vector 3 without executing (A0 itself, loaded by the preceding LEA, is
confirmed unchanged); a real `JMP` to a genuinely unmapped address (decoded
from the testbench's own address bus -- `/BERR` asserts precisely when a
real cycle addresses that location, not a testbench-forced signal
disconnected from the DUT) executes normally, then the *fetch* at that
address bus-errors and traps through vector 2.

Getting the bus-error phase working surfaced a real, pre-existing bug in
`mot_68000_bus_arbiter.sv`, never before exercised because nothing had ever
driven a genuine `/BERR` through it end-to-end: `o_fetch_done`/
`o_stack_done` were defined mutually exclusive with the error case, but
both `mot_68000_fetch_sequencer.sv` and `mot_68000_stack_unit.sv` expect
`done` to fire unconditionally on completion with `err` as a qualifier
(`if (i_bus_done) begin if (i_bus_err) ... end`), matching
`mot_68000_bus_cycle_unit.sv`'s own convention one level down. The old
arbiter logic meant a real bus error never signaled completion to either
client, permanently deadlocking whichever one was waiting. Fixed by
removing the `!r_done_err` qualifier from `o_fetch_done`/`o_stack_done`.
`mot_68000_bus_arbiter_tb.sv`'s own existing bus-error case had the bug
baked into its expected behavior and needed updating to match (`stack_done`
now correctly asserts alongside `stack_error`; only wrong-client routing
remains a real bug to check for).

Its sixth slice added RTE, completing the entry/return round trip: at the
`mot_68000_stack_unit.sv` level, RTE reuses `OP_RTR` completely unchanged
(identical word-then-long-PC pull) -- only which output the caller reads
differs, so the unit gained a new `o_sr` port exposing the full pulled word
alongside the existing `o_ccr` (RTR's low-byte-only view). At the top
level, `w_exec_rte` retires RTE only in supervisor mode (`w_sr_s`);
outside it, RTE folds into `w_exc_priv` and traps (vector 8) like MOVE to
SR/MOVE USP, rather than executing. On completion, `w_stack_restore_sr`
(mirroring the existing `w_stack_restore_ccr`/`r_stack_is_rtr` pattern with
a new `r_stack_is_rte`) writes the pulled word back into SR via the
existing privileged-SR-write mux -- no forcing, unlike entry, since RTE
restores the SR exactly as it was pushed. PC/SP restore fall out for free
from the same generic `w_stack_done` plumbing every other stack op already
uses. Verified by a new phase in `hvl/mot_68000_exception_tb.sv`: a real
`TRAP #5` traps through a fresh vector (37), whose handler is a real `RTE`
that pulls the pushed SR+PC back and lands exactly on the instruction after
the trap, with SP and SR both confirmed restored.

A seventh attempt -- reset's own SSP/PC vector-0/1 load, replacing the
placeholder PC=0/SSP=0 boot state -- was **implemented and then reverted**
within this same slice after exposing a real problem: every existing
top-level testbench (`mot_68000_tb.sv`, `mot_68000_gate7_tb.sv`,
`hvl/mot_68000_exception_tb.sv`) places its test program directly at
address 0, the exact range real vector-0/1 loading would instead read as
the SSP/PC table. The RTL change itself was clean (a new `OP_RESET_BOOT`
stack_unit op, four fixed-address word reads, wired through the same
generic `w_stack_done` PC/SP-write plumbing every other op already uses --
no new top-level control path needed), but making it real broke
`mot_68000_tb.sv` (the ~960-line main regression) immediately, since
`IDLE`'s program no longer starts at PC=0. Landing it properly means
relocating every existing testbench's program to a real code address and
giving each one a matching vector-0/1 entry -- real work in its own right,
not a quick add, so it was backed out rather than done partially. This
remains real, well-scoped follow-on work; the CPU currently boots via the
Gate 1 placeholder exactly as before this slice.

Not yet wired: CHK (needs its own range-check datapath first), the
256-entry table's remaining vector assignments, the 7-level interrupt
system (`/IPL0-2`, autovector, IACK), and reset's own SSP/PC vector-0/1
load (attempted and reverted this slice; see above -- still the Gate 1
placeholder noted in `mot_68000_register_file.sv`). None of these change
the mechanism already built; they each add a new trigger condition (and,
for interrupts, real priority/masking logic) that drives the same
`EXCEPTION`/`OP_RTR` primitives.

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
alongside the dedicated EA-only regression `mot_68000_ea_tb.sv`. Gate 8 added a directed `EXCEPTION`-op case to `hvl/mot_68000_stack_tb.sv`
(checked against real bus cycles for the exact push addresses/values and
vector-fetch address) plus a new integration regression,
`hvl/mot_68000_exception_tb.sv` (real Line-A/Line-F opcodes, a real
privileged MOVE USP attempted with SR's S bit forced to 0, a real `TRAP #3`,
a real `TRAPV` checked both when V is set and when it isn't, a real
odd-target `JMP (A0)`, a real `JMP` to a genuinely address-decoded
unmapped location whose subsequent fetch bus-errors, and a real `TRAP #5`
whose handler's real `RTE` pulls the pushed SR+PC back and returns exactly
to the instruction after the trap, all through the CPU's own autonomous
pipeline, confirming the top-level vector-select mux lands on the right
vector, that the privileged/odd-target instructions genuinely did not
execute, that TRAPV only traps when V is actually set, and that RTE
restores both SP and SR correctly), both grouped under
`iverilog_gate7_unit_all` via `iverilog_stack_all`/`iverilog_exception_all`;
the full existing suite (`iverilog_gate7_unit_all`, `iverilog_ea_all`, and a
Verilator run of `iverilog_all`) re-passes -- after fixing a real,
pre-existing typo in `hvl/mot_68000_tb.sv`'s own stimulus that Gate 8's
second slice surfaced (`$75FF` for MOVEQ #-1,D2 had bit 8 set, an invalid
encoding decoder had always correctly flagged `illegal`; harmless until
this gate gave that flag real consequences), and a real, pre-existing bug
in `mot_68000_bus_arbiter.sv` that Gate 8's fifth slice surfaced
(`o_fetch_done`/`o_stack_done` were mutually exclusive with the error case,
deadlocking either client on a real `/BERR` -- fixed, with
`mot_68000_bus_arbiter_tb.sv`'s own bus-error case updated to the corrected
expected behavior). A seventh-slice attempt at reset's own SSP/PC vector
load was implemented, found to break `mot_68000_tb.sv`'s boot assumption
(every existing testbench's program starts at address 0, the same range
real vector loading would read as the SSP/PC table), and reverted rather
than partially landed -- see the Gate 8 narrative above and its Gate
Definition entry for the full account. The broader Gate 10 functional-test
baseline remains the longer-term verification target.

## Revision History

Newest entries on top. Rows track each completed gate (or major gate milestone) against
the commit that landed it, not every intermediate commit; see `git log -- iadtm_ip/units/cpu/mot_68000/`
for the full step-by-step history. Update each _pending_ row with the real commit hash
after `git commit`.

| Rev | Date | Commit | Summary | Resolved Issues |
| --- | ---- | ------ | ------- | --------------- |
| 1.2 | 2026-09-26 | _pending_ | **Gate 8 sixth slice: RTE, completing entry/return. Seventh-slice reset-vector-load attempted and reverted.** RTE reuses `mot_68000_stack_unit.sv`'s `OP_RTR` pull completely unchanged (identical word-then-long-PC pull); the unit gains a new `o_sr` output exposing the full pulled word alongside the existing CCR-only `o_ccr`. At the top level, `w_exec_rte` retires RTE only in supervisor mode; outside it, RTE folds into `w_exc_priv` and traps (vector 8) instead of executing. `w_stack_restore_sr` (mirroring the existing `w_stack_restore_ccr`/`r_stack_is_rtr` pattern with a new `r_stack_is_rte`) writes the pulled word back to SR unforced via the existing privileged-SR-write mux; PC/SP restore reuse the same generic `w_stack_done` plumbing every other stack op already drives. New phase in `hvl/mot_68000_exception_tb.sv`: a real `TRAP #5` traps through vector 37, whose handler's real `RTE` pulls the pushed SR+PC back and lands exactly on the instruction after the trap, with SP and SR both confirmed restored. Separately attempted reset's own SSP/PC vector-0/1 load (a new `OP_RESET_BOOT` stack_unit op, four fixed-address word reads through the same generic completion plumbing) and reverted it after finding every existing top-level testbench places its program directly at address 0 -- the same range real vector loading would read as the table -- immediately breaking `mot_68000_tb.sv`. Landing it properly needs every testbench's program relocated first; tracked as real follow-on work, not implemented this slice. Full existing regression (`iverilog_gate7_unit_all`, `iverilog_ea_all`, Verilator) re-passes unchanged. | _none_ |
| 1.1 | 2026-09-26 | _pending_ | **Gate 8 fifth slice: address error and bus error, plus a real bus_arbiter fix.** Address error (vector 3): `w_exec_jmp`/`w_exec_jsr` gain a `!w_ea_adr[0]` guard, so an odd target traps (`w_exc_addr_err`) instead of executing; odd Bcc/BRA/BSR/DBcc targets and RTS/RTR's pulled PC remain follow-on (touching already-verified Gate 7 exec_* conditions). Bus error (vector 2): `w_exc_buserr = w_fc_err || w_stack_err`, the first Gate 8 trigger not gated by `r_retire` (fires async on either client's bus-cycle completion pulse); saved PC uses `w_pc` (approximate; the real long-format frame and double-bus-fault handling are Gate 15). Two new phases in `hvl/mot_68000_exception_tb.sv`: a real odd-target `JMP (A0)` traps through vector 3 without executing; a real `JMP` to an address-decoded unmapped location (real `/BERR` from the testbench's own bus model, not a forced signal) executes normally, then its *fetch* bus-errors through vector 2. This surfaced a real, pre-existing bug in `mot_68000_bus_arbiter.sv`: `o_fetch_done`/`o_stack_done` were mutually exclusive with the error case, but `mot_68000_fetch_sequencer.sv`/`mot_68000_stack_unit.sv` both expect `done` to fire unconditionally with `err` as a qualifier (matching `mot_68000_bus_cycle_unit.sv`'s own convention) -- meaning a real bus error previously deadlocked whichever client hit it, invisible until this slice finally drove one through the arbiter. Fixed by dropping the `!r_done_err` qualifier; `mot_68000_bus_arbiter_tb.sv`'s own bus-error case had the bug baked into its expected result and was updated to match. Full existing regression (`iverilog_gate7_unit_all`, `iverilog_ea_all`, Verilator) re-passes. | _none_ |
| 1.0 | 2026-09-26 | _pending_ | **Gate 8 fourth slice: TRAP/TRAPV software traps.** Extends the Gate 8 mechanism to the two software-trap instructions: TRAP #n traps unconditionally to vector `32 + opcode[3:0]`; TRAPV traps to vector 7 only when V is set (`w_dec_is_trapv && w_sr_v`), both folded into the existing trigger/vector-select mux with no new datapath (decoder flags being mutually exclusive per opcode means the vector-select for TRAPV doesn't need to re-check V). CHK deliberately not wired: it's decoded (`w_dec_is_chk`) but has no execution path at all yet -- no bounds-check datapath comparing Dn against 0 and the source operand exists -- so there is nothing real to trap on; building that comparison logic is its own follow-on work, not a trigger-wiring exercise like TRAP/TRAPV were. Three new phases in `hvl/mot_68000_exception_tb.sv`: a real `TRAP #3` traps through vector 35; a real byte ADD overflow (V=1) followed by `TRAPV` traps through vector 7; a second `TRAPV` with V=0 is confirmed to fall through instead. Full existing regression (`iverilog_gate7_unit_all`, `iverilog_ea_all`, Verilator) re-passes unchanged. | _none_ |
| 0.9 | 2026-09-26 | _pending_ | **Gate 8 third slice: privilege-violation trap.** Extends the Gate 8 mechanism to MOVE to SR and MOVE USP attempted outside supervisor state: `w_exc_priv = !w_sr_s && (w_dec_is_move_to_sr \|\| w_dec_is_move_usp)` folds into the existing trigger/vector-select mux, routing to vector 8. These forms no longer silently no-op in user mode; they now genuinely trap. ANDI/ORI/EORI to SR are also privileged but not executed at all yet (Gate 9 work), so their privilege check remains follow-on. New third phase in `hvl/mot_68000_exception_tb.sv`: forces SR's S bit to 0 (standing in for Gate 9's still-unwired RTE), fetches a real MOVE USP opcode through the autonomous pipeline, and confirms it traps through vector 8 with the correct pushed SR/PC and that A0 stays unwritten. Full existing regression (`iverilog_gate7_unit_all`, `iverilog_ea_all`, Verilator) re-passes unchanged. | _none_ |
| 0.8 | 2026-09-26 | _pending_ | **Gate 8 second slice: generic illegal-opcode/Line-A/Line-F traps.** Extends the Gate 8 mechanism to every architecturally-undefined opcode: `mot_68000.sv` now triggers on `r_retire && (w_dec_is_illegal_instr \|\| w_dec_illegal)` and a 3-way mux routes Line A to vector 10, Line F to vector 11, and everything else (including the explicit `ILLEGAL` opcode) to vector 4. New integration regression `hvl/mot_68000_exception_tb.sv` fetches real `$A000`/`$F000` opcodes through the CPU's own autonomous pipeline and confirms the top-level vector-select glue itself, not just the stack_unit op; new `iverilog_exception_all` Makefile target, grouped into `iverilog_gate7_unit_all`. Surfaced and fixed a real, pre-existing typo in `hvl/mot_68000_tb.sv`'s stimulus (`$75FF` for "MOVEQ #-1,D2" had bit 8 set, an invalid encoding decoder had always correctly flagged `illegal` -- harmless until this gate gave that flag real consequences; now `$74FF`). Full existing regression (`iverilog_gate7_unit_all`, `iverilog_ea_all`, Verilator) re-passes. | _none_ |
| 0.7 | 2026-09-26 | _pending_ | **Gate 8 first slice: generic exception-entry mechanism + ILLEGAL-instruction trap.** `mot_68000_stack_unit.sv` gains a new `EXCEPTION` op (`OP_EXCEPTION`, 2'b11) that pushes the short-format 6-byte stack frame (old SR at SP-6, old PC at SP-4/SP-2, mirroring RTR's existing read layout) and then reads the 2-word vector-table entry at `vector*4`, returned via the existing `o_pc`/`o_sp` outputs. `mot_68000.sv` triggers this on `r_retire && w_dec_is_illegal_instr` (vector 4), forces SR's S=1/T=0 that cycle via the existing privileged-SR-write mux, feeds the raw SSP register (not the S-banked `w_reg_a7`, which would still read USP the same cycle) as the push pointer, and otherwise reuses BSR/JSR/RTS/RTR's existing stack-op/PC-write/fetch-restart plumbing unchanged for the post-entry redirect. Verified by a new directed case in `hvl/mot_68000_stack_tb.sv` against real bus cycles; the full existing regression (`iverilog_gate7_unit_all`, `iverilog_ea_all`, Verilator) re-passes unchanged. Every other trap trigger, the interrupt system, and RTE remain follow-on work within Gate 8. | _none_ |
| 0.6 | 2026-09-06 | _pending_ | **Gate 7 complete: bus-backed fetch controller replaces the injected-fetch interface.** Removed `i_fetch_en`/`i_fetch_word`/`i_ext1`/`i_ext2` from `mot_68000.sv` entirely; `hdl/mot_68000_fetch_controller.sv` is now a self-contained fetch engine with an internal pre-commit peek decode (opcode + EA mode/register + static-bit-op detection) driving `mot_68000_control_length_unit.sv`'s extension-word count for Bcc/DBcc/JMP/JSR/LEA/static-bit-ops. Retirement is a registered one-cycle-behind-commit pulse (`r_retire`) so a taken branch/JMP/DBcc resolves before the next fetch ever starts, eliminating the old two-pulse injected-fetch convention along with its would-be delay-slot bug. Rewrote `hvl/mot_68000_tb.sv` (960 lines) and `hvl/mot_68000_gate7_tb.sv` to drive every check through a real unified memory image and the CPU's own autonomous fetch/retire pipeline instead of manual stimulus, including bridging taken branches/JMPs that land on already-consumed program memory. Also fixed several pre-existing bugs this migration surfaced (never previously exercised because the old suite couldn't compile/run to completion in this environment): async-vs-sync reset, Icarus-incompatible indexed part-selects, a backwards DTACK-sense condition dropping bus read data, non-mutually-exclusive arbiter done/error, wrong RTS low-word address, swapped RTR hi/lo words, and a branch-target base that was off by one extension word for word-displacement forms. Also swept the unit's signal-naming convention (`addr`->`adr`, `_valid`->`_val`, `_next`->`_nxt`, `_data`/`wdata`/`rdata`->`_dat`/`wdat`/`rdat`, `_size`->`_siz`, `_result`->`_res`, `_active`->`_act`, `_mask`->`_msk`, `_write`->`_wr`, `_read`->`_rd`) across every `hdl`/`hvl` file. | _none_ |
| 0.5 | 2026-09-03 | `7cf769a2` | **Gate 7 infrastructure landed.** `mot_68000_condition_unit.sv` (all 16 conditions) and `mot_68000_branch_unit.sv` (Bcc/BRA/BSR/DBcc targets, 0xFF long-form rejection) wired to live decoder/status-register outputs. `mot_68000_bus_cycle_unit.sv`, `mot_68000_stack_unit.sv` (BSR/JSR push, RTS/RTR pull), `mot_68000_bus_arbiter.sv` (stack-priority fetch/stack sharing), and `mot_68000_fetch_sequencer.sv`/`mot_68000_control_length_unit.sv`/`mot_68000_fetch_controller.sv` (opcode-first extension-word fetch and length decode) all landed with focused regressions, but the top-level still retired instructions through the compatibility injected-fetch path. | _none_ |
| 0.4 | 2026-09-02 | `8cb2d3c7` | **Gates 4-6 register-direct execution baseline; canonical README gate-plan format.** Landed the register-only/LEA execution path for MOVEQ, SWAP, register-direct MOVE/MOVEA, all three EXG forms, Dn-direct MOVE SR/CCR/SR and MOVE USP, LEA, ADDQ/SUBQ, the register-direct ALU family (ADD/SUB/AND/OR/CMP/EOR/NOT/NEG/NEGX/CLR/TST), ADDA/SUBA/CMPA, ADDX/SUBX/EXT, register-form shift/rotate, dynamic and static bit ops, Scc, TAS, and DBcc, through the top-level register-file/EA/SR write paths. Also expanded the README into the canonical CPU format with a concrete status snapshot, the staged Gates 0-18 ladder, and per-gate success criteria. | _none_ |
| 0.3 | 2026-09-01 | `66ddca96` | **Gate 3 complete: effective-address unit.** `hdl/mot_68000_ea_unit.sv` computes the effective address (or register-direct/immediate classification), the pre-decrement/post-increment byte-count adjustment, and the extension-word count for all 14 addressing modes; verified by the checked-in `hvl/mot_68000_ea_tb.sv` regression (all 14 modes, extension-word counts, size-qualified auto-index adjustment, and the reserved/68020-only illegal encodings). | _none_ |
| 0.2 | 2026-08-31 | `ab58ef55` | **Gate 2 complete: full opcode decode map.** `mot_68000_instruction_register.sv` and `mot_68000_decoder.sv` resolve the generic field positions and every opcode line to a named instruction or flagged illegal, confirmed by an exhaustive 65,536-opcode sweep with zero unclassified encodings and zero overlaps. | _none_ |
| 0.1 | 2026-08-29 | `57fb32dd` | **Gate 1 complete: architectural state.** Register file (D0-D7, A0-A7 with banked USP/SSP), 32-bit PC, and SR/CCR implemented as reset-correct sub-modules; reset loads SSP/PC from the vector table and enters supervisor mode with interrupts masked. | _none_ |
| 0.0 | 2026-07-21 | `6cd8d8e7` | **Initial MOT_68000 design plan.** Created the top-level external-interface skeleton (`hdl/mot_68000.sv`) and established the gate-ladder roadmap for the 68000 effort. | _none_ |
