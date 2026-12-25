# mot_68000 — Motorola 68000 (16/32-bit CISC CPU)

![Motorola 68000 — Top-Level Block Diagram](doc/mot_68000_top_level.svg)

*Current RTL grouped by function: fetch/read-ahead, decode and effective-address
generation, execution, architectural state, and the shared asynchronous bus.
Execution/exception sequencing is inline top-level logic; labeled groups may contain
multiple modules. The implemented ALU datapath is 32 bits, distinct from the original
chip's internal organization. Source:
[`doc/mot_68000_top_level.svg`](doc/mot_68000_top_level.svg); top-level RTL:
[`hdl/mot_68000.sv`](hdl/mot_68000.sv).*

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

## Remaining Work

**Where things stand.** Gates 0-13 are complete; Gates 14-18 (`FEAT-054`) are listed
under it with what each has passed and what is open. Gates 4-6 (data movement,
arithmetic, logic/shift/bit) were first closed for register-direct operands. Their
memory-operand forms, and the instructions that didn't execute at all, were
finished in nine slices: MOVE/MOVEA (1), the ALU family and immediates (2), memory
shifts and bit operations (3), MOVE to/from SR/CCR and Scc/TAS on memory (4),
PEA/LINK/UNLK/MOVEM (5), MULU/MULS/DIVU/DIVS (6), ADDX/SUBX/CMPM memory forms and
the BCD instructions (7), STOP/RESET (8), and MOVEP (9). Every 68000 instruction
now executes. Gate 11 closed synthesis: the RTL is lint-clean, and it meets a
16.67 MHz CPU clock on OSU018 standard cells (see
[Synthesis Results](#synthesis-results)). A third-party test, Ted Fried's MCL68
opcode test, now runs clean in the regression, which completes Gate 10's deferred
item (see [Current State](#current-state) for what it found and its errata). The
Gate 8 exception-model gaps are closed as well.
`make regression` passes and gates every change (see
[Verification](#verification)). The narrative under [Current State](#current-state)
is the history of how each piece landed; this section is the to-do list.

### 1. Bus model: not modelled (Gate 9)

The choices that were open here were checked against the MC68000 User's Manual on
2026-12-19 (rev 1.39): the `/VMA`-to-`E` rule and the bus hand-over were wrong and are
fixed; `E` may come up in any phase after reset, so starting low is as good as any.

`/BERR` during an M6800 wait, TAS's indivisible read-modify-write cycle and the address bus
float followed in rev 1.40.

- **Not modelled:** synchronizers for truly asynchronous inputs (these belong in the board
  wrapper).
- **Our reading, where the manual is silent:** `/BERR` in an M6800 cycle is sampled on each CLK
  falling edge and the cycle ends three states later, `/VMA` negating with `/AS`; at `E`'s own
  falling edge it is too late.

### 2. Synthesis follow-ons (after Gate 11)

- **OSU018 results are pre-layout.** No placement, routing or parasitics, and the
  I/O paths have no external delay budgeted; a board wrapper sets real I/O timing
  (Gate 12's `mot_68000_system.sv` is a simulation system, not a board wrapper).
- **The 30 ns `i_clk` still closes after Gate 13 and the clock enable** (`make gate11`,
  rerun at rev 1.40 on 2026-12-19, and at rev 1.47 on 2026-12-25), with less margin: OSU018
  setup slack fell from +16.6 ns to +7.7 ns at rev 1.40 (+7.9 ns at rev 1.47). The added
  depth is where the bus request chain now runs through one state (the prefetch unit's
  demand read, the operand unit's chained requests, the cycle table feeding the timing
  governor).
- **`ea_ext` has one result variable and no early `return`** (in
  `mot_68000_control_length_unit.sv`, `BUG-080` closed): sv2v turned the early returns into
  `_sv2v_jump` flags, and XST inferred six 3-bit latches from them. XST now infers none.
- **No `>>>` in the RTL.** XST 14.7 builds it as an unsigned shift without a warning; use `>>`
  and fill in the sign.

### 3. Later gates

- **Open from Gates 12 and 13** (see Gate Definitions). Gate 13 has seven documented
  exceptions to the datasheet table, all listed in `sw/timing_known.txt` and explained under
  [Cycle Timing (Gate 13)](#cycle-timing-gate-13): all are jumps and calls to an absolute long
  address, 2 clocks over. A bus error on JSR's target, 5 clocks over until rev 1.42, is exact.
- **Neo Geo (`FEAT-038`):** the slow `tst.w d16(sp)` / taken `bne.s` loop came from a masked
  interrupt deferring every instruction boundary, fixed 2026-12-09 (rev 1.30). The MAME
  comparison, rerun 2026-12-19, found another: a branch, call or return to an instruction of
  three or more words ran long; fixed the same day (rev 1.37, the overrun carry under
  [Cycle Timing (Gate 13)](#cycle-timing-gate-13)).
- **Gates 14-18** are tracked together as `FEAT-054`.
- **Gate 14:** done for everything the vectors cover (rev 1.44): see
  [Bus Schedule (Gate 14)](#5-bus-schedule-gate-14). The vectors leave out an expired `DBcc`
  (its third read added in rev 1.46) and a divide by zero (checked in rev 1.47).
- **Gate 15:** done but for what only a real chip can settle (rev 1.45; its frames checked
  against MAME, and several corrected, in rev 1.47): see
  [Exception Priority and Frames (Gate 15)](#6-exception-priority-and-frames-gate-15).
- **Gate 17:** `make step_check` runs the SingleStepTests/m68000 vectors; all 317,500 pass,
  state and bus order (rev 1.44). `make golden_check` replays what they leave out (divide by zero,
  an empty MOVEM mask, bus errors, interrupts) from MAME: 366 of 373 cases follow the recording
  cycle by cycle (rev 1.47). The other seven are one known difference: running off the end of
  mapped memory. See [Golden-Reference Vectors (Gate 17)](#golden-reference-vectors-gate-17).
- **Gate 16:** done (rev 1.46): see [Silicon Quirks (Gate 16)](#7-silicon-quirks-gate-16).
- **Gate 18:** the Mega Drive and Neo Geo runs passed 2026-12-24 (rev 1.46): Streets of Rage 3 on the ZedBoard's
  Mega Drive image and Metal Slug 3 on its Neo Geo image, each with picture, music and a USB
  controller. The 32X image ran NBA Jam Tournament Edition on 2026-12-25 (rev 1.46) the same way,
  but its saved record seemed lost after a reset; it had worked with the core before Gate 14
  (2026-12-24). The game's EEPROM routines give the same result on both cores in simulation, and
  the cause is not known: to be tried again. All judged by eye, no captures.

### 4. Tooling notes

- **Simulators:** every bench, the `sw/` regression, Gates 12 and 13, and
  `gate11_sim_sv2v` run on Verilator 5.052 (`make regression` takes about 4 CPU
  minutes). Only `gate11_sim_osu018`, the gate-level OSU018 netlist run
  (`sw/run_regression.py --gate-level`), uses Icarus: Verilator ignores the cells'
  `specify` delays.
- **Icarus 11 workarounds still in the RTL**, from when Icarus ran every bench (see
  the memory-operand slice 1 notes and the `hvl/mot_68000_bus_tb.sv` task comment):
  - the EA unit's decode block is `always @*`;
  - the `(An)+`/`-(An)` arithmetic lives in continuous assigns;
  - one bench task avoids a `for (int i ...)` loop.
- **vasm:** not checked in. The flows call `sw/bin/vasm`, which builds vasm 2.0f
  from source into `sw/tools/vasm/` on first use (`make -C sw tools`; needs `curl`
  and a C compiler); see `sw/bin/VASM_LICENSE.txt`.
- **ccache:** the Makefile sets `CCACHE_DISABLE`. With ccache on, stale objects made
  `mot_68000_exception_tb` and `mot_68000_interrupt_tb` end at time 0 with exit status
  0 and no PASS line.
- **Synthesis front ends (Gate 11):** keep the RTL within what all of these accept.
  - Yosys 0.30's `read_verilog -sv` can't read unpacked-array ports, so Yosys
    reads sv2v v0.0.13's Verilog (`make gate11_sv2v`).
  - XST 14.7, no longer a target, rejects `function automatic`, `%` by anything but a power of 2, and the `localparam`
    sv2v puts inside a generate loop.
  - Icarus 11 rejects an assignment pattern (`'{default: ...}`) as a port
    connection.
  - Yosys treats `'z` as don't-care unless `tribuf` runs before `synth`, and
    0.30's delay-driven ABC script doesn't buffer or size gates
    (`syn/mot_68000_osu018.abc` adds both).

### 5. Bus Schedule (Gate 14)

The 68000 starts an instruction with two words of it read, the opcode and the word after, and
reads one more for each word it uses, at a place its microcode fixes among the data cycles. The
core reproduces the order of those bus cycles, and with it what a program sees when it writes
ahead of itself.

- `mot_68000_bus_schedule.sv` is the table: from the opcode, how far the program must have been
  read before each data cycle, counted from the next instruction's address (NP). Most operand
  reads wait for all of the instruction and one word more; a read-modify-write's write waits for
  two; a MOVE's depend on its destination; a change of flow, a trap or a write to SR or CCR
  stops reading until it is decided.
- `mot_68000.sv` (`BUS_SCHEDULE`) turns that into one address, `r_lim`. `mot_68000_prefetch`
  reads the program in sequence up to it and no further, and the arbiter lets a data cycle out
  only when everything below it has been read (`o_data_ok`). When the last data cycle has gone
  out, the limit moves to the next instruction's.
- After a change of flow, even to a word already read, and after a write to SR or CCR, the words
  are read again. Where an interrupt or a trace is taken at a boundary, the next two words are
  read first, at a jump's destination too.
- A MOVE from memory starts before its destination's words are in (`X_LATE`): the 68000 reads
  the last word of an `(xxx).L` destination only after the source operand.
- A long goes low word first in ADDX and SUBX, to `-(An)` in MOVE and MOVEM, and when a
  read-modify-write instruction writes its result. A MOVEM load ends with one word read past the
  last register, which is dropped.
- `READ_AHEAD = 0` turns all of this off: only the words an instruction needs are read, when it
  needs them.

`make step_check` compares every bus cycle with the vectors, and `sw/tests/prefetch.s` runs
self-modifying code: which of the next words are still the old ones after a write, for each kind
of write. `mot_68000_prefetch_queue.sv`, from an earlier plan for this gate, is a pass-through.

### 6. Exception Priority and Frames (Gate 15)

What is taken when several causes meet, each with a directed test:

| Together | What happens | Test |
| --- | --- | --- |
| Address error in an instruction with T set | The address error only: an aborted instruction owes no trace (User's Manual, trace exceptions). T is in the frame's SR | `exc.s` $080F |
| Address error and a pending interrupt | The address error's entry, then the interrupt before its handler's first instruction | `exc.s` $0810 |
| Trace and a pending interrupt | The trace's entry, then the interrupt before its handler's first instruction | `mot_68000_interrupt_tb` F |
| A trap (TRAP, TRAPV, CHK, divide by zero) with T set | The trap's entry, then the trace before its handler's first instruction | `exc.s` $080C |
| Any exception with SSP odd | The first push is an address error, and that one's frame meets the same SSP: a double fault. The CPU halts and writes nothing | `mot_68000_bus_tb` ODD |
| Bus error while a bus or address error's frame is stacked | Double bus fault: halt | `mot_68000_bus_tb` DBF |

`BSR`, `JSR`, `RTS` and `RTR` in user mode on an odd USP take an address error at their
first stack access and leave USP alone (`exc.s` $080D); `JSR` has read its destination's
first word by then. In supervisor mode, as for `RTE`,
the same access halts the CPU.

The long frame's stacked PC:

- **Address error:** where the 68000's PC stands when the access faults, checked against the
  vectors (rev 1.35), and the access address with it.
- **Bus error on a data cycle** (rev 1.45): the PC an address error on the same access would
  stack, since the chip stops at the same point. Before, it was the instruction's own address,
  which the manual rules out (2 to 10 bytes past it). `exc.s` $080E.
- **Bus error on an instruction fetch:** the address of the instruction being fetched, unless it
  is where a jump, branch, return or exception led (below).

`make golden_check` compares these with MAME's 68000 (rev 1.47, see
[Recordings of the Rest](#recordings-of-the-rest-gate-17)). It moved several: `BSR` and `MOVEP`
stack their own address plus 2, `PEA` and `LINK` the next instruction plus 2, and a byte or word
MOVE to `-(An)` the next opcode as IR. A destination's first word that fails stacks what an odd
destination would (after an exception, the vector's address), and the word behind it is no
longer read. `JSR` on an odd USP reads its destination first, as on the chip. MAME runs the
chip's microcode, but no real 68000 has been measured.

### 7. Silicon Quirks (Gate 16)

What the MC68000 does that its manual leaves out or leaves undefined, or that later members of
the family do differently. "Vectors" are SingleStepTests/m68000 cases (`make step_check`); each
entry has a directed test as well, in `sw/tests/quirk.s` unless another is named.

| Quirk | Known from | Test |
| --- | --- | --- |
| `CLR`, `Scc` and `MOVE SR,<ea>` read memory before they write it | Vectors | $1100 |
| `MOVE SR,<ea>` is not privileged (it is from the 68010 on) | Manual | $1101 |
| `MOVE <ea>,CCR` reads a word, so an odd address faults | Vectors | $1102 |
| `MOVEM` to registers reads one word past the last one it loads | Vectors | $1103 |
| `MOVEM` with its own An in the list: `-(An)` stores An as it was, `(An)+` ends with the final address and not the loaded value; a word load sign-extends into data registers too | Vectors, manual | $1104 |
| `MOVE.L` to `-(An)`, and long read-modify-writes, write the low word first | Vectors | $1105 (`MOVE.L`) |
| `ABCD`, `SBCD`, `NBCD` with digits above 9, and their undefined N and V | Vectors | $1106 |
| A divide overflow sets N and V, clears Z and C, and keeps Dn | Vectors | $1107 |
| `CHK` clears Z, V and C, and N when it doesn't trap | Vectors | $1108 |
| Shift counts are modulo 64; a count of 0 clears C, but `ROXL`/`ROXR` copy X to it | Manual | $1109 |
| A byte pushed or popped with A7 moves it by 2 | Manual | $110A |
| `LINK A7` pushes A7 as it was before the push | Vectors | $110B |
| The brief extension word's bits 10-8 (the 68020's) are ignored | Vectors | $110C |
| Address bits 31-24 don't leave the chip | Manual | $110D |
| Unused SR bits read as 0 | Vectors | $110E |
| `BTST Dn` takes an immediate or PC-relative destination | Manual | $110F |
| A `DBcc` whose count runs out reads one word at its destination and drops it | Manual's 14(3/0); the address is inferred | $1110 |
| Self-modifying code runs the words already prefetched | Vectors | `prefetch.s` |
| TAS holds `/AS` through its read and write | Manual | `mot_68000_bus_tb` |

An expired `DBcc` with an odd destination doesn't make that read; the chip probably takes an
address error there.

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
than every EA-referencing opcode generically (MOVEM, immediate ops, and the
multi-cycle MULU/MULS/DIVU/DIVS still need their own extension-word rules added to
`mot_68000_control_length_unit.sv` as they land; MOVE/MOVEA's rule, up to four
extension words, landed with the memory-operand slice 1 below). (The PC-relative addressing base (`(d16,PC)`/`(d8,PC,Xn)`) was
previously off by one word from the datasheet's "address of the extension
word" convention; it was fixed alongside the CHK memory forms -- see below.)

Gate 8 (exception/interrupt model) is complete (see the closing paragraphs
of this section for the final slice). Its first slice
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
trigger-wiring exercise like TRAP/TRAPV were. (CHK's range check and trap
were built later in this gate -- see the CHK paragraph below.)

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

CHK came next, and with it CHK's first real execution path: `CHK Dm,Dn`
(the Dn-direct source form -- the same register-direct-first convention
every other ALU op followed) compares Dn's low word, signed, against the
bounds 0..Dm and traps through vector 6 if Dn<0 or Dn>Dm. Per the
datasheet, CHK sets N as part of the instruction itself, before exception
processing (N=1 if Dn<0, N=0 if Dn>bound -- Dn's own sign bit in either
trapping case), so the SR that gets pushed carries the updated N; Z/V/C
are architecturally undefined and left unchanged. An in-bounds CHK retires
with no side effect. The immediate (`CHK #n,Dn`) and memory-referencing
source forms aren't executed yet: they need the same extension-word/bus
sequencing no instruction has yet (see the Gate 7 control-length note and
Gate 9). Verified with real `CHK D1,D0` opcodes through the autonomous
pipeline, with vector 6's handler a bare `RTE` so every case runs
straight-line: Dn<0 and Dn>bound both trap (with N deliberately set to the
*opposite* value beforehand, proving CHK itself updated it); Dn==bound and
Dn==0 both stay in bounds (checked by sentineling the stack frame slots,
since an RTE handler would otherwise make a spurious trap invisible to a
PC-only check). Mutation-checked: an off-by-one upper bound (`>=`) and a
CHK that skips the N update are each caught by the check designed for
them.

The final slice completed the gate. Reset now really loads SSP and PC from
vectors 0/1 (a new `OP_RESET_BOOT` stack op; every top-level testbench's
program was relocated off the table first, which is what sank the earlier
attempt). Bus and address error push the 14-byte long-format frame: status
word (R/W, I/N, FC2-0), access address, instruction register, SR, PC. The
bus layer now drives real function codes on `FC2-0` (supervisor/user x
program/data, CPU space for IACK), and the arbiter captures the faulting
cycle's address, direction and function code for that frame. The 7-level
interrupt system is in: `/IPL2-0` is synchronised and accepted once it reads
the same twice; levels 1-6 are taken when above I2-I0, and level 7 is
non-maskable and edge-triggered. The IACK cycle (FC=111, level on A3-A1)
takes its vector from D7-D0 on `/DTACK`, uses the autovector (24+level) on
`/VPA`, or treats `/BERR` as a spurious interrupt (vector 24). Entry sets
S=1, T=0 and I2-I0 to the level. Trace (vector 9) is in as well: an
instruction that begins with T=1 traps after it completes, and trace is
taken ahead of a simultaneous interrupt. Both are decided at instruction
boundaries, one cycle after the retiring instruction's SR/SP/PC writes have
settled, so an interrupt unmasked by a MOVE to SR or RTE is taken straight
after it. Timing is unchanged when neither is armed.

**Correction to earlier Gate 8 slices:** illegal, Line-A, Line-F and
privilege-violation traps pushed the address of the *next* instruction.
Those are group-1 exceptions, and the 68000 pushes the address of the
faulting instruction itself. Now fixed, together with the matching
testbench expectations, which had encoded the wrong behaviour. TRAP, TRAPV,
CHK, trace and interrupts still (correctly) push the next instruction.

Verified by a new integration regression, `hvl/mot_68000_interrupt_tb.sv`,
driven by an interrupt-controller model that answers IACK cycles. It covers:
autovector at level 4 (not taken at mask 4, taken right after a MOVE to SR
lowers the mask to 3); vectored at level 5 with a device vector of $40;
spurious at level 2 (a short frame, not a bus error); level 7 taken at mask
7, taken only once while held, and taken again on a fresh transition;
trace; trace and an interrupt at the same boundary; and a drop to user
mode, where an interrupt from user mode stacks on SSP, and RTE returns to
user mode with A7 reading USP again. IACK address and function codes are
checked throughout. `hvl/mot_68000_exception_tb.sv` now checks the exact
long-frame contents for both address and bus error. 13 mutations of the new
logic are each caught.

After the gate closed, the first two known limits below were cleared.
ANDI/ORI/EORI to SR now execute in supervisor mode (SR op the immediate
word) and trap through vector 8 in user mode, stacking their own address.
CHK now accepts every source form: `#<data>` and every memory mode. A
memory source is read by a new one-word `READ` op on the stack unit (the
CPU's first data-operand read), in supervisor/user data space, or program
space for PC-relative modes. `(An)+`/`-(An)` update An by 2. The bounds
check runs when the read completes, and a trap starts straight from there.
An odd operand address raises address error (long frame, data-space status)
without reading, and a bus error on the read raises bus error. Both needed
extension-word lengths the fetch path didn't count: one word for the three
SR ops, and the source EA's count for CHK (one word for `#<data>`, not the
long-sized count the peek EA unit reports). The EA unit's PC-relative base
was also corrected to the address of the extension word (it had been the
address after the instruction, one word too far). No existing test used
PC-relative JMP/JSR/LEA, and those now compute the datasheet target too.
Verified by `hvl/mot_68000_operand_tb.sv` (`make iverilog_operand_all`) and
new cases in the length and stack unit benches; 17 RTL mutations are each
caught. CHK with an address-register or reserved-mode source is still not
flagged illegal; it retires as a no-op (fixed after Gate 11, below).

Known limits carried past this gate: odd
Bcc/BSR/DBcc targets and odd RTS/RTR/RTE return addresses don't raise
address error yet; zero divide (vector 5) waits on DIVU/DIVS; tracing a
TRAP/TRAPV/CHK itself is not modelled; the bus-error stacked PC and
address-error access address are approximations. (The double-bus-fault
halt and the `E`-synchronised `/VPA` autovector landed in Gate 9.) Exact
group priority when several causes land together, and exact stacked-PC
fidelity, belong to Gate 15.

Gate 9 (bus fidelity) is complete. The bus is modelled at half-clock
resolution: `i_clk` runs at twice the CPU clock, each `i_clk` period is one
bus state, and the derived CPU clock comes out on a new `o_clk` port.
`mot_68000_bus_cycle_unit.sv` was rewritten as an S0-S7 state machine:
- FC is valid from S0 and the address from S1.
- /AS asserts in S2; for a write, R/W goes low in S2, data is driven from
  S3, and /UDS and /LDS assert in S4.
- /DTACK, /BERR and /VPA are sampled at the end of S4. With none of them,
  whole-clock wait states follow.
- Read data is latched at the end of S6, and the strobes drop in S7.
- /UDS and /LDS select byte lanes; a byte write is replicated on both lanes.

/BERR ends a cycle as a bus error. /BERR with /HALT reruns it: the bus
floats until /HALT is released, then the same cycle runs again. /HALT
alone stops the CPU between cycles with the bus floated.

/VPA turns a cycle into an M6800 cycle synchronised to E (CLK/10, low for
6 clocks and high for 4). /VMA asserts 2 clocks before E rises, at least one
clock after /VPA is recognised, and the cycle ends as E falls. That gives 10
to 19 clocks per cycle depending on E's phase, as in the manual's figures B-4
and B-5 (9 to 18 until rev 1.39). The IACK autovector now runs as such a cycle. /BERR
still ends the cycle while it waits for E (rev 1.40), and with /HALT reruns it.

TAS on memory is one read-modify-write cycle of 20 states (rev 1.40): /AS stays
asserted from S2 to S18, the data strobes negate between the read (S0-S7) and the
write (S12-S19), and neither a bus grant, /HALT nor a fetch gets in between. /BERR in
the read ends it with no write, and /BERR with /HALT is a bus error in either half,
because the 68000 never reruns this cycle. A slave that counts wait states from /AS
must start again when the strobes negate, or the write gets none.

New `mot_68000_bus_grant.sv` implements /BR, /BG and /BGACK arbitration:
- /BG asserts 1.5 clocks after /BR.
- The CPU finishes its own cycle and then floats the bus until 1.5 clocks
  after /BGACK is released, re-granting, with no cycle of its own in between,
  if /BR is still asserted.
- /BG negates 1.5 clocks after the device has the bus.
- A /BR withdrawn before /BGACK is ignored.

A bus error while stacking a group-0 frame, or during the reset vector
load, is now a double bus fault: the CPU drives /HALT low, floats the bus
and stops until reset.

The core has no tri-states apart from the data bus and /HALT. A new
`o_bus_oe_n` port tells the pads or board wrapper when to float the
address, FC, /AS, /UDS, /LDS and R/W pins; `o_adr_oe_n` (rev 1.40) floats the
address alone, in S0 and between cycles as the chip does, while `o_adr` itself
holds the last address for on-chip users. `o_halted` (rev 1.41) is high once a double
bus fault has halted the core: the level `t_halt_n` drives low, as a plain signal. /HALT needs an external
pull-up (the benches use `tri1`). /DTACK, /BERR, /VPA, /HALT, /BR and
/BGACK are sampled directly, which assumes bus logic synchronous to the
CPU clock; truly asynchronous sources need a synchronizer in the wrapper.

Verification:
- `hvl/mot_68000_bus_cycle_tb.sv` checks state-by-state traces against the
  datasheet state table.
- `hvl/mot_68000_bus_grant_tb.sv` checks the arbitration sequences.
- `hvl/mot_68000_bus_tb.sv` runs a real program while another master takes
  the bus, /HALT pauses it, a fetch is rerun, CHK reads an M6800
  peripheral, and a double bus fault halts it.
- 22 RTL mutations are each caught.

E's phase after reset is unspecified in the manual; here E starts low. Not
modelled: the RESET instruction's /RESET output (since added, with RESET, in
memory-operand slice 8) and address error from an odd SSP during exception
stacking (since added, rev 1.45).
Byte transfers, first verified at the unit level, are now exercised by the
byte-sized MOVE, ALU and bit instructions (memory-operand slices 1-3).

Gate 10 (verification baseline) is complete. `make regression` is the regression
floor: every unit bench, the EA bench, the software regression, and `mot_68000_tb`,
green in one target and exiting non-zero on any failure. The new `sw/` flow (see
[sw/README.md](sw/README.md)) assembles self-checking 68000 programs with vasm 2.0f,
which `sw/bin/vasm` builds from source on first use (`make -C sw tools`; licence
in `sw/bin/VASM_LICENSE.txt`). It runs them
on a new generic bench, `hvl/mot_68000_program_tb.sv`, which loads the image, runs
it, and reads pass or fail from which trap vector the CPU fetches (TRAP #0 or
TRAP #1).

A shared harness supplies the vector table, check macros, and an exception handler
that lets a test expect a specific exception. Seven directed tests cover what the
core executes today: data movement, ALU, shifts, bit operations, program control,
the SR and privilege, and exceptions. A smoke test checks the harness itself. The
functional test runs all of them in one program to a single pass point, with
zero-wait memory, with wait states, and under bus-arbitration noise.

Nine RTL faults were injected to check the suite has teeth, and all nine are
caught: V flag, GT condition, index sign extension, MOVEA.W, DBcc termination, the
zero-count shift X rule, SR-immediate privilege, CHK's N update, and EXT.L. The
last was a gap in the test that the mutation exposed, now fixed.

The functional test is our own program for the implemented subset. A third-party
68000 functional test couldn't pass until the memory-operand forms of the ALU and the
other instructions executed (MOVE's landed after Gate 10, below). It landed after
Gate 11: the MCL68 opcode test, described at the end of this section.

Synthesis came later: Gate 11, after the memory-operand slices below.

After Gate 10, work began on the memory-operand forms of the Gate 4-6 instructions
(the largest functional gap), in slices. Slice 1 covers MOVE and MOVEA with
immediate and memory operands: every source mode and every data-alterable
destination, byte/word/long, including memory-to-memory moves. The
infrastructure it added is what later slices build on:
- The fetch path now reads up to four extension words (a 68000 instruction is at
  most five words). The length unit counts MOVE's source and destination EAs,
  and a `#<data>` source is one word for .B/.W and two for .L.
- New `mot_68000_operand_unit.sv` reads or writes one operand: a byte on its lane,
  a word, or a long as two word cycles, high word first. It shares the arbiter's
  second client port with the stack unit.
- A second EA unit forms MOVE's destination address from the extension words that
  follow the source's. The source EA unit now gets the real operand size, so
  `(An)+`/`-(An)` step by 1 (2 for A7), 2 or 4, and `#<data>` is sized.
- An execute sequencer in `mot_68000.sv` reads the source, then writes the
  destination. The destination EA is formed after the source's `(An)+`/`-(An)`
  update, as on the 68000, so `MOVE (A0)+,(A0)+` behaves correctly. Flags are
  set when the write completes, and trace and interrupts wait for the sequence
  to finish.
- A word or long operand at an odd address raises address error before any bus
  cycle; the status word gives read or write, and data or program space for
  PC-relative reads. /BERR on an operand raises bus error.
- MOVE.B from An, a PC-relative or immediate destination, and invalid EAs are
  illegal instructions.

Verified by `sw/tests/move_mem.s` (17 checks); 13 injected RTL faults are each
caught. Two Icarus 11 scheduling faults showed up along the way, neither a real
combinational loop (Verilator finds none):
- The EA unit's decode block had to become `always @*` rather than `always_comb`.
- The `(An)+`/`-(An)` arithmetic moved out of the register write-port block into
  continuous assigns.

Otherwise simulated time stopped advancing. The EA unit also no longer reads its
own output inside that block.

Slice 2 covers the ALU family with any EA, plus the immediate instructions. One
operand descriptor drives the ALU for all of these forms:
- ADD/SUB/AND/OR/CMP <ea>,Dn and ADDA/SUBA/CMPA <ea>,An, from An, #<data> or
  memory;
- ADD/SUB/AND/OR/EOR Dn,<ea>;
- ADDI/SUBI/ANDI/ORI/EORI/CMPI #<data>,<ea> on Dn or memory;
- ADDQ/SUBQ, NEG/NEGX/NOT/CLR and TST on memory.

The register-direct paths are unchanged. Memory EAs reuse slice 1's
sequencer:
- compares and TST stop after the read;
- everything else computes and writes back to the address it read (latched, so
  `ADD D0,(A0)+` writes where it read);
- flags are set when the result is computed. CLR reads before it writes, as the
  68000 does.

For the immediates, the EA's extension words follow the data words. The source
EA unit gets shifted extension inputs, and the length unit counts data plus EA
words (up to five-word forms such as ADDI.L #imm,(xxx).L). ANDI/ORI/EORI to CCR
execute too.

EAs the 68000 doesn't allow now raise illegal instruction instead of doing
nothing: TST/NEG/NOT/CLR/immediates on An or on a PC-relative or immediate EA,
AND/OR from An, byte ADD/SUB/CMP from An, and ADDQ.B to An. Verified by
`sw/tests/alu_mem.s`; 12 injected RTL faults are each caught.

Slice 3 covers memory shifts and bit operations:
- ASL/ASR/LSL/LSR/ROL/ROR/ROXL/ROXR `<ea>` on memory (word, by one bit);
- BTST/BCHG/BCLR/BSET on memory, dynamic and static (byte, bit number modulo 8),
  plus BTST on PC-relative EAs and BTST Dn,#<data>.

They reuse the execute sequencer: BTST only reads, and the rest write back to the
address read. For the static forms, the EA's extension words follow the
bit-number word. EAs the 68000 disallows are illegal instructions.

The program bench's code area (`$0000`-`$6FFF`) is now read-only (writes answer
/BERR), so an instruction that makes a write cycle it shouldn't fails the run. A
"BTST writes back" fault only became catchable once this was in place. Verified by
`sw/tests/shift_bit_mem.s`; 9 injected RTL faults are each caught.

Slice 4 covers MOVE to CCR/SR from memory or `#<data>` (so `MOVE #$2700,SR`
works), MOVE from SR to memory, and Scc and TAS on memory:
- MOVE from SR, Scc and TAS read their EA before writing it, as the 68000 does;
  the MOVE-to forms only read.
- MOVE to SR stays privileged, and MOVE from SR isn't, as on the 68000.
- TAS on memory takes its flags from the byte read, in one indivisible
  read-modify-write cycle (rev 1.40; two ordinary cycles before).

Verified by `sw/tests/sr_scc_mem.s`; 8 injected RTL faults are each caught.

Slice 5 covers PEA, LINK/UNLK and MOVEM:
- **PEA and LINK:** one long push to SP−4. LINK also sets An to the new SP on the
  register file's second write port, then adds its displacement to SP. LINK A7
  pushes SP as it was before the decrement, as the 68000 does (until rev 1.33 it
  pushed the decremented SP, as the Programmer's Reference Manual's sequence reads).
- **UNLK:** one long pop at An, then An takes the popped value and SP becomes
  An+4.
- **MOVEM:** loops one transfer per mask bit in a new sequencer state, with
  `mot_68000_movem_unit.sv` (previously tied off) mapping bits to registers.
  - Transfers go at increasing addresses, or decreasing with the mask reversed
    for `-(An)`.
  - Word loads sign-extend.
  - `-(An)`/`(An)+` update An once at the end, so a stored An is its original
    value and a loaded An is overwritten by the updated address, as on the 68000.
  - An empty mask moves nothing, and a bus error mid-list stops after the
    completed transfers.

The 68000's extra read cycle after a MOVEM load isn't modelled (a Gate 16 quirk).
Verified by `sw/tests/stack_mem.s`; 13 injected RTL faults are each caught.

Slice 6 covers MULU/MULS/DIVU/DIVS through a new `mot_68000_muldiv.sv`:
- Multiply takes one cycle.
- Divide is a 16-step restoring division on magnitudes with signs fixed up
  afterwards: the quotient truncates toward zero, and the remainder takes the
  dividend's sign.
- A quotient too large in magnitude is caught before the loop, and a signed
  quotient beyond -32768..32767 at the end. Either way Dn is left unchanged, V is
  set, N/Z are kept and C is cleared.
- A zero divisor traps to vector 5 as a group-2 exception (the next PC is
  stacked), with C cleared in the stacked SR.
- The sequencer waits in a new `X_MD` state, and sources can be Dn, `#<data>` or
  memory.

Instruction timing is not the 68000's (up to 70 cycles for MULU, up to 158 for
DIVS); that's Gate 13. Verified by `hvl/mot_68000_muldiv_tb.sv` (80,310 checks
against a reference built from SystemVerilog's own `/` and `%`, covering edge
cases and 80,000 random operand pairs, plus cycle counts) and
`sw/tests/muldiv.s`, whose expected values come from a Python model of the
Programmer's Reference Manual rules. 9 injected RTL faults are each caught.

Slice 7 covers the two-operand memory forms and the BCD instructions:
- ADDX/SUBX `-(Ay),-(Ax)` and CMPM `(Ay)+,(Ax)+` read the source, then the
  destination, in a new `X_SRC2` sequencer state; ADDX/SUBX write the result back
  to the destination address. Ay steps when its read starts and Ax when its read
  starts, so `Ax = Ay` works as on the 68000 (CMPM `(A0)+,(A0)+` compares adjacent
  operands).
- Byte operands through A7 step by two.
- ADDX/SUBX keep their sticky Z (cleared by a nonzero result, otherwise unchanged)
  so multi-precision loops work; CMPM sets Z normally and leaves X alone.
- A new combinational `mot_68000_bcd.sv` does ABCD/SBCD (`Dy,Dx` and
  `-(Ay),-(Ax)`) and NBCD (`Dn` and memory, read-modify-write through the slice 4
  path). C and X take the decimal carry/borrow, and Z is sticky. N and V are
  undefined on the 68000; they followed the Musashi core at first, and since rev 1.31
  follow the 68000's datapath (see Gate 17).
- An odd word/long operand address is an address error.

Verified by `hvl/mot_68000_bcd_tb.sv` (all 262,656 ABCD/SBCD/NBCD inputs, including
non-BCD inputs, against a transcription of Musashi's algorithms; since rev 1.31 against
the 68000's datapath) and
`sw/tests/xy_bcd.s` (4-byte BCD and 64-bit binary adds through memory, SUBX on A7,
string compare, NBCD on memory, address error). 10 injected RTL faults are each
caught.

Slice 8 covers STOP and RESET, both privileged (vector 8 in user mode, stacking
the instruction's own address):
- STOP loads SR from its immediate word (the length unit now counts that word),
  then stops at its boundary instead of fetching the next instruction.
  - A trace owed by STOP (T set when it began), or an interrupt already above the
    new mask, is taken at that boundary as usual.
  - Otherwise the processor waits with no bus activity until an interrupt above
    the mask, or a level-7 transition, arrives. That interrupt is taken from the
    stopped state and stacks the address of the next instruction.
  - STOP can load S = 0, dropping to user mode while stopped.
- RESET holds the execute sequencer in a new `X_RST` state for 124 CPU clocks
  (248 `i_clk` periods), driving a new `o_rst_n` output low, then ends. No
  processor state changes.
  - The chip's bidirectional `/RESET` is split: `i_rst_n` resets the core,
    `o_rst_n` is what the pads drive open-drain.
  - `o_rst_n` must not feed `i_rst_n`: the instruction resets external devices,
    not the processor.
  - The 68000's 132-clock total is Gate 13 timing.

The program bench gains an I/O window at `$F00000`: two timed interrupt requests
(autovectored, withdrawn when acknowledged) and a monitor that measures the
`/RESET` pulse and fails the run on any bus cycle while it is low. Verified by
`sw/tests/stop_reset.s`: wake by a later interrupt with the stacked PC and SR
checked, a request already pending, a masked request that must not wake it, level
7 with a mask of 7, trace, STOP into user mode, the `/RESET` pulse length and
count, and both privilege violations. 10 injected RTL faults are each caught.

Slice 9 covers MOVEP, the last instruction that didn't execute:
- MOVEP moves Dx's bytes, most significant first, to or from Ay+d16, +2, +4 and +6
  (two bytes for .W, four for .L), for 8-bit peripherals on one byte lane.
- Each byte is its own byte-lane cycle, so any address works and the bytes in
  between are never touched. A new `X_MP` sequencer state loops through them like
  MOVEM.
- A load merges each byte into Dx as it arrives (.W keeps Dx[31:16]). Flags are
  unaffected.
- The EA field reads as An-direct (mode 001), so the address is formed at the top
  level from Ay and the displacement word, which the length unit now counts.
  Before this, the no-op MOVEP ran that word as the next opcode.

Verified by `sw/tests/movep.s`: .W and .L each way, even and odd addresses,
negative displacements, the bytes in between, Dx's upper word, flags, A7 as the
base, and a bus error on the third byte of a store (its long frame, the two bytes
written before it, and a MOVEP afterwards). 11 injected RTL faults are each caught.

With MOVEP, every decoded instruction executes.

Gate 11 (synthesis closure) is complete; the numbers are under
[Synthesis Results](#synthesis-results).
- **Lint:** `verilator --lint-only -Wall` on the RTL reports no warnings. It
  reported 71. Fixes:
  - the flops in the register file, PC, SR and instruction register now reset
    asynchronously like the rest of the core;
  - the BCD unit's constants are sized;
  - a dead register and an unused multiply register are gone;
  - address bits above A23 and other deliberately unread bits go to `w_unused`
    sinks;
  - the fetch controller's peek decoder and EA unit name every port.
  - Four inline waivers remain: three for outputs left open on purpose, one for
    the stack unit's RTS encoding.
- **Synthesis file list:** `inc/mot_68000_filelist.mk`, which every flow reads.
- **Targets:** a 16.67 MHz CPU clock (a 30 ns `i_clk`; `syn/mot_68000_sta.sdc`),
  mapped to OSU018 standard cells (Yosys, OpenSTA), which meet it.
- **Two changes for synthesis tools:**
  - The shift unit's ROXL/ROXR counts modulo 9, 17 and 33 are now conditional
    subtractions, because XST only accepts `%` by a power of 2.
  - The peek EA unit's unused register inputs are tied to zero one element at a
    time.
- **The synthesized design runs the software:**
  - `run_regression.py --design` runs the suite on any mot_68000 netlist.
  - sv2v's Verilog, which Yosys reads, passes all 20 runs with bus
    counts identical to the RTL.
  - The OSU018 gate-level netlist also passes all 20, with the cells' `specify`
    delays and a 40 ns `i_clk`. It takes one extra bus state in every run, from
    how reset release meets the first clock edge.

After Gate 11, the third-party functional test Gate 10 deferred landed:
- **The test:** Ted Fried's MCL68 opcode test (MicroCore Labs, MIT licence), a
  self-checking program exercising every opcode, addressing mode and flag. It is
  kept as published under `sw/third_party/mcl68/`: the source, the EASy68K
  S-record and the listing, pinned to upstream commit `59e8c7e7`.
- **Running it:** the program bench gained `+RAM_TOP` (all 16 MB mapped, 1 MB
  mirrored), `+ROM_TOP`, `+PASS_PC` and `+STUCK_CONTINUE`. A taken branch to itself
  now fails any run at once, and `run_regression.py` names the MCL68 source line
  of a failure from the listing.
  - The run is about 50 million bus states: 25 seconds on a Verilator build of
    the bench, about half an hour on Icarus 11 (where it also passes).
- **Two core bugs found, both fixed, each with a new directed test:**
  - A MOVE with a PC-relative source took its base from the instruction's last
    word, not the source's own extension word. That is wrong whenever the
    destination has extension words, e.g. `move.b d8(PC,Dn),(xxx).W`
    (`move_mem.s` `$0911`).
  - ROL/ROR by a register count: a zero count left C set from a boundary bit
    instead of clearing it. A nonzero multiple of the size took C from the wrong
    end, where it should be the last bit rotated out (`shift.s` `$040c`).
- **18 errata (`errata.txt`), each checked against the image before use:** checks
  whose expected values are EASy68K's rather than the 68000's.
  - 8 MOVE-from-SR checks expect reserved SR bits back.
  - 8 ABCD/SBCD checks sum results over operands that aren't valid BCD, where the
    68000's results are undefined. `bcd_models.py` shows that EASy68K's arithmetic
    reproduces all 16 of MCL68's BCD constants; the errata use its independent
    model of the 68000's datapath, which the core follows (23 errata with Musashi's
    algorithm before rev 1.31).
  - 2 DIVU/DIVS checks sum N and Z over overflowing divides, where they are
    undefined: EASy68K clears both, the 68000 sets N (since rev 1.31, as the core).
- **It has teeth:** of 7 faults injected in areas it covers, it catches 6. The
  seventh, a BCD carry not reaching X, is caught by `xy_bcd.s`.

Then the exception-model gaps left from Gate 8 were closed:
- **Odd next PC:** a fetch from an odd address is an address error (vector 3). This
  covers a taken Bcc, BRA, DBcc or BSR to an odd target, and an odd PC pulled by
  RTS, RTR or RTE (or read from a vector).
  - It is taken at the instruction boundary, using the deferral trace and
    interrupts already use, so SP and SR have settled: RTS has popped, RTE has
    restored SR (an RTE into user mode faults in user program space), and BSR has
    pushed its return address.
  - The long frame's access address and stacked PC are the odd PC, and its status
    word says program read.
  - It outranks trace and interrupts. JMP/JSR keep catching an odd target at
    retire.
- **CHK with an address-register or reserved-mode source** is an illegal
  instruction (vector 4, stacking CHK's own address). Before, it retired as a
  no-op.
- **Traced traps:** a TRAP, TRAPV, CHK or divide by zero raised by a traced
  instruction is taken first, then the trace, before the trap handler's first
  instruction, as on the 68000. The trace frame's PC is the trap handler's
  address, and its SR the trap's entry SR (S set, T clear).
- **Tests:** new `exc.s` cases `$0809`-`$080c` check the frames (access address,
  stacked PC and SR, status, IR, the pushed BSR return, the trap frame left under
  the trace frame). 9 of 10 injected RTL faults are caught. The tenth, letting
  trace and the address error fire together, is equivalent: the exception mux
  already picks the address error.

The historical milestone record remains in the revision-history table at the
bottom of this document.

## Design Work Spec

This section documents the design areas and the next work boundaries in the
order they should be tackled.

| Area | Current State | Next Work | Success Criteria |
| --- | --- | --- | --- |
| External interface | Full 68000 pin set, all driven (Gate 9): the bus engine runs S0-S7 at half-clock resolution (`i_clk` = 2x CPU clock, derived `o_clk`), `FC2-0`, `/IPL2-0`, `/VPA`, `E`, `/VMA`, `/BR`/`/BG`/`/BGACK` and `/HALT` (open drain, for the double bus fault) are live, and `o_bus_oe_n` tells the pads when to float the bus. | None: the RESET instruction's `/RESET` output is `o_rst_n` (memory-operand slice 8; the pads drive `/RESET` open-drain from it). | Met through Gate 9: every tie-off replaced by a driven signal. |
| Architectural state | Register file (D0-D7, A0-A6 + banked USP/SSP), 32-bit PC, and SR/CCR implemented as reset-correct sub-modules; Gate 4-7 register writeback paths are active. | Reset-vector loading is done (Gate 8: SSP/PC from vectors 0/1). Wire the remaining memory write strobes through the control unit. | Registers reset per the datasheet (SSP and PC loaded from the vector table; S=1, T=0, I=7); user/supervisor A7 banking works. |
| Fetch/decode | Instruction register plus a decoder resolving the entire opcode map (every line decoded to a named instruction or flagged illegal, confirmed by an exhaustive 65,536-opcode sweep). `mot_68000_fetch_controller.sv` is now the top level's only fetch path: a pre-commit peek decode drives the extension-word count for Bcc/DBcc/JMP/JSR/LEA/static-bit-ops, and commit (opcode+extensions+length+next PC) plus one-cycle-later retirement replace the old injected-fetch two-pulse convention. | None for the 68000 ISA: `mot_68000_control_length_unit.sv` counts every instruction's extension words (MOVE/MOVEA with up to four, the ALU family and immediates, bit operations and memory shifts, CHK, the SR/CCR immediates and STOP, MOVE to/from SR/CCR, Scc/TAS/NBCD, PEA, LINK, MOVEM, MOVEP and MULx/DIVx), and the PC-relative EA base is fixed. | Decoder resolves operation, size, and addressing fields for the full opcode map; extension words and PC progression are bus-backed and verified for every implemented instruction. |
| Addressing modes | Gate 3 complete: `mot_68000_ea_unit.sv` computes the effective address (or register-direct/immediate classification) for all 14 modes from already-fetched extension words; the fetch sequencer that supplies those words and applies the pre-dec/post-inc adjustment remains future work for the bus/control layer. | Wire real extension words and register-write strobes in from the control unit/fetch sequencer once they exist. | Directed tests cover each mode's effective address, size behaviour, and extension-word handling. |
| ISA coverage | `mot_68000_movem_unit.sv`/`mot_68000_move_unit.sv` (Gate 4), `mot_68000_alu.sv` (Gate 5), `mot_68000_shift_unit.sv`/`mot_68000_bit_unit.sv` (Gate 6), and `mot_68000_condition_unit.sv` (Gate 7) implement leaf datapaths for MOVEM ordering, MOVE/SWAP flags, ADD/SUB/CMP/ADDX/SUBX/AND/OR/EOR/NOT/NEG/NEGX/CLR/TST, ASx/LSx/ROx/ROXx, BTST/BCHG/BCLR/BSET/TAS, and all 16 condition codes. Gate 4 now executes every register-only data-movement form (MOVEQ, SWAP, register-direct MOVE/MOVEA, all three EXG forms, and the Dn-direct MOVE SR/MOVE to CCR/MOVE to SR plus MOVE USP) plus memory-address-only LEA forms through the top-level register-file, USP, EA and SR/CCR write paths, and Gate 5 executes the register-direct ALU forms (ADD/SUB/AND/OR/CMP `<ea>,Dn`, EOR `Dn,<ea>`, NOT/NEG/NEGX/CLR/TST Dn, ADDQ/SUBQ on Dn or An, ADDA/SUBA/CMPA, ADDX/SUBX `Dy,Dx`, and EXT), and Gate 6 executes the register-direct shifts/rotates, dynamic `Dn,Dn` bit ops, `Scc Dn` and `TAS Dn`; all other decoded instructions remain inert. | Memory-operand slices 1-9 made every decoded instruction execute: MOVE/MOVEA, the ALU family and immediates, memory shifts and bit operations, MOVE to/from SR/CCR and Scc/TAS on memory, PEA/LINK/UNLK/MOVEM, MULU/MULS/DIVU/DIVS, ADDX/SUBX/CMPM memory forms and ABCD/SBCD/NBCD, STOP and RESET, and MOVEP. The third-party MCL68 opcode test runs clean (18 documented EASy68K errata). Next, golden-reference instruction vectors (Gate 17). | Met: per-gate directed tests pass, and the MCL68 functional test program runs clean. |
| Exceptions / interrupts | Gate 8 complete. `mot_68000_stack_unit.sv` sequences reset (SSP/PC from vectors 0/1), short-frame entry (SR, PC), the 14-byte long frame for bus/address error (status, access address, IR, SR, PC), and interrupt entry with an IACK cycle (vector from `/DTACK` data, autovector on `/VPA`, spurious on `/BERR`); RTE reuses the `OP_RTR` pull. Traps: illegal/Line A/Line F (4/10/11), privilege (8, including RTE and ANDI/ORI/EORI to SR), TRAP #n (32+n), TRAPV (7), CHK with every source form (6), odd JMP/JSR target or CHK operand address (3), fetch/stack bus error (2), trace (9). A bus error during group-0 stacking or the reset load is a double bus fault (halt, Gate 9). Interrupts: 7 levels with per-level masking, the autovector IACK E-synchronised, level 7 edge-triggered and non-maskable, trace ahead of interrupt at a boundary. | Address error from an odd SSP while stacking; multi-cause priority and exact stacked-PC fidelity (Gate 15). | Met: directed tests verify stack frames (short and long), vector fetch, IACK vector/autovector/spurious, and interrupt masking per level. |
| Bus fidelity | Gate 9 complete. `mot_68000_bus_cycle_unit.sv`: S0-S7 read/write cycles, whole-clock wait states, `/UDS`/`/LDS` byte lanes, `/BERR` termination, `/BERR`+`/HALT` rerun, `/HALT` between cycles, M6800 cycles with `/VMA` synchronised to `E` (10-19 clocks), `/BERR` in them too. `mot_68000_bus_grant.sv`: three-wire arbitration with bus release after our cycle. Double-bus-fault halt at the top level. Inputs are sampled directly (synchronous bus logic assumed). TAS's read-modify-write cycle and the address float (`o_adr_oe_n`) are modelled. | Synchronizers for asynchronous sources (board wrapper). | Met: state-by-state traces for read, write, wait states, byte lanes, `/BERR`, rerun, IACK, M6800 and arbitration match the datasheet state tables (`mot_68000_bus_cycle_tb.sv`, `mot_68000_bus_grant_tb.sv`), and the whole CPU runs correctly under arbitration, `/HALT` and rerun (`mot_68000_bus_tb.sv`). |
| Verification | Gate 10 complete. `make regression` runs every unit bench, the EA bench, the `sw/` software regression and `mot_68000_tb` in one target (Verilator). `sw/` assembles self-checking 68000 programs with vasm and runs them on `hvl/mot_68000_program_tb.sv` (pass/fail read from the trap vector fetched): 17 directed tests plus a functional test (all of them in one program) run with zero waits, wait states, and bus-arbitration noise; the bench's I/O window supplies timed interrupts and monitors `/RESET`. The third-party MCL68 opcode test runs clean (Verilator build of the bench, 18 documented errata). | Golden-reference instruction vectors (Gate 17). | Met: one `make` target runs the full suite green; it gates every later change. |
| Synthesis | Gate 11 complete. `make gate11`: zero-warning Verilator `-Wall` lint; sv2v conversion; Yosys mapped to OSU018 with OpenSTA; and the software regression on both sv2v's output and the OSU018 gate-level netlist. It meets a 30 ns `i_clk` (16.67 MHz CPU clock). | Place and route for OSU018; I/O timing once the board wrapper exists (Gate 12). | Met: zero lint warnings; mapped netlist meets timing at the target CPU clock; area and timing documented under [Synthesis Results](#synthesis-results). |
| System bring-up | Gate 12 complete. `hdl/mot_68000_system.sv` wraps the core in a 68000-style system: ROM `$000000`-`$00FFFF` (writes answer through the `/BERR` watchdog), RAM `$100000`-`$10FFFF`, and an I/O window at `$F00000` (console, GPIO, a timer with a level-5 autovectored interrupt, an external level-2 request, a result register), per-region `/DTACK` wait states, a 32-clock `/BERR` watchdog, and `/VPA` autovector for interrupt acknowledge. `hvl/mot_68000_system_tb.sv` checks the reset-vector reads, the first fetch at the reset PC, PC progress to `STOP`, console text, RAM contents, the GPIO byte lane, the `/BERR` and IACK counts and the pass code. Two programs in `sw/system/` run on it: `sys_smoke` (every kind of access, an interrupt, a bus error) and `sys_primes` (sieve; prints the primes). `make gate12`. | A board wrapper with real I/O timing and constraints (the pad-level work in `iadtm_fpga/`). | Met: both programs reach their pass code with every check (reset vector, PC progress, bus side effects) green. |
| Cycle timing | Gate 13 complete, with documented exceptions. Every instruction takes the clocks the MC68000 User's Manual (section 8) gives for its form: `hdl/mot_68000_cycle_table.sv` is the table (EA times, MOVE source plus destination, shifts by count, MOVEM by register count, BCHG/BCLR/BSET by bit, MULx and DIVx from the operands through `mot_68000_muldiv.sv`'s J. Cwik cycle counts, DBcc/Bcc/Scc by outcome, and the exception times), and a timing governor in `mot_68000.sv` holds the next instruction until the current one has run its table time. The bus cycles themselves run back to back (`mot_68000_bus_cycle_unit.sv`, `_arbiter`, `_operand_unit`, `_stack_unit`, `_prefetch`, `_fetch_sequencer` request the next cycle in the state the last one ends). `make gate13` measures 1,745 cases, 12 of them with a masked interrupt pending and 23 that end in a bus error. | Seven cases exceed the table, each by 2 clocks (`sw/timing_known.txt`, see [Cycle Timing (Gate 13)](#cycle-timing-gate-13)). | Met except as listed: 1,738 of 1,745 cases meet the datasheet; the other seven are pinned to their measured excess. |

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
- Gate 12: system bring-up (68000-style memory map, real test programs). Complete.

Gates 0-12 get a functionally correct 68000 — right results, right exceptions,
right pins. Gates 13-18 are the "perfect" tier: cycle-exact timing, documented
silicon-quirk fidelity, and golden-reference/real-software verification, the
gap between "passes directed tests" and "indistinguishable from real silicon."

- Gate 13: cycle-accurate instruction timing (datasheet bus-cycle counts per
  instruction/addressing-mode combination). Complete, with seven documented exceptions.
- Gate 14: prefetch-queue fidelity (two-word pipeline, branch/jump flush
  behaviour, self-modifying-code timing).
- Gate 15: exception priority and stack-frame fidelity; done in rev 1.45, its frames
  checked against MAME in rev 1.47 (see
  [Exception Priority and Frames](#6-exception-priority-and-frames-gate-15)).
- Gate 16: documented silicon-quirk reproduction (known MC68000 corner-case
  behaviour beyond the idealized datasheet model).
- Gate 17: golden-reference verification (instruction-level test vectors
  cross-checked against a trusted cycle-exact model, 100% opcode coverage).
- Gate 18: real-software regression (booting real 68000 ROMs/binaries) and
  FPGA timing closure / board bring-up at historical or better clock rates.

### In-Progress Gates

Gate 17 (golden-reference vectors) passes `step_check` and `golden_check`, with the open points in
[Golden-Reference Vectors (Gate 17)](#golden-reference-vectors-gate-17). Gate 13
(cycle-accurate timing) is done, with the exceptions in
[Cycle Timing (Gate 13)](#cycle-timing-gate-13), and Gate 12 (system bring-up) and
Gate 11 (synthesis closure) before it. Gate 14 (prefetch-queue fidelity) matches every
bus cycle of the vectors ([Bus Schedule](#5-bus-schedule-gate-14)). See [Remaining Work](#remaining-work) for the smaller open items.

Gates 0 through 13 are complete in the checked-in regression. See the Gate 7
entry under [Gate Definitions](#gate-definitions) below for what "complete"
covers, and the Current State and Design Work Spec sections above for the
narrower follow-on item (generic EA-referencing extension-word coverage)
tracked as a known limitation rather than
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
`verilator_gate7_unit_all`, alongside the integrated
`hvl/mot_68000_gate7_tb.sv` and the full top-level `hvl/mot_68000_tb.sv`
(`verilator_all`) — all real bus traffic, no injected-fetch shortcut anywhere.

### Roadmap Ladder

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
fetch, and interrupt masking per level. **Complete** (the last paragraph of
this entry covers the final slice). The generic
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
falls into the "everything else" case. (The pushed-PC convention described
below for this slice was wrong for these group-1 traps and was corrected in
the final slice.) The top level forces SR's S=1/T=0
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
forms a real execution path first. (CHK's execution path was built later
in this gate; see the CHK paragraph below.)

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
not a quick add, so it was backed out rather than done partially. (It
landed in the final slice, after that relocation was done.)

CHK came next, getting its first real execution path. `w_exc_chk` fires
for `CHK Dm,Dn` (`w_dec_is_chk && w_dec_ea_mode == 3'b000`) when Dn's low
word is out of the signed range 0..Dm's low word: two `logic signed
[15:0]` values (`w_chk_dn`, `w_chk_bound`, following
`mot_68000_shift_unit.sv`'s existing signed-declaration convention) and
two native signed compares -- no new module needed. It folds into the
retire-gated `w_exc_trigger` group at vector 6. The datasheet has CHK
update N before exception processing starts (N=1 if Dn<0, N=0 if
Dn>bound), so the pushed SR must carry the new N. That couldn't be a
separate CCR write: `mot_68000_status_register.sv` gives `i_wr_sr`
priority over `i_wr_ccr`, and exception entry's own whole-SR write fires
on the same cycle, so a CCR write would be silently dropped. Instead a new
`w_exc_old_sr` -- "the SR as it stands when exception processing begins"
-- substitutes Dn's sign bit into N when CHK is what's trapping (and is
plain `w_sr` otherwise, including when a bus error happens to arrive the
same cycle), and feeds both the pushed SR (`i_exc_sr`) and the base the
entry-forced SR (S=1, T=0) is built from. Z/V/C are architecturally
undefined for CHK and left unchanged; an in-bounds CHK retires with no
side effect. Only the Dn-direct form executes -- the immediate and
memory-referencing source forms need extension-word/bus sequencing no
instruction has yet. Verified with real `CHK D1,D0` opcodes in
`hvl/mot_68000_exception_tb.sv`, vector 6's handler being a bare `RTE` so
all four cases run straight-line: Dn<0 traps with N=1 pushed (N was 0
going in) and Dn>bound traps with N=0 pushed (N was 1 going in), each
with the correct pushed PC and SP restored by the RTE; Dn==bound and
Dn==0 are confirmed in-bounds by sentineling the stack frame slots, since
with an RTE handler a spurious trap would return to the same next
instruction and be invisible to a PC-only check. Mutation-checked against
scratch copies of the RTL: an off-by-one upper bound (`>=` for `>`) trips
the sentinel check, and a CHK that skips the N update trips the pushed-SR
check.

The final slice completed the gate:

- **Reset:** `OP_RESET_BOOT` reads SSP from address 0 and PC from address 4
  (supervisor program space), and fetching starts at that PC. All three
  top-level testbenches now place their programs above the table and supply
  vectors 0/1.
- **Group-0 long frame:** `OP_EXCEPTION_LONG` pushes 14 bytes, lowest
  address first: status word `{11'b0, R/W, I/N, FC2-0}`, access address
  hi/lo, IR, SR, PC hi/lo. For a bus error, `mot_68000_bus_arbiter.sv`
  latches the address, direction and function code of the errored cycle,
  and I/N comes from whether the stack unit was already processing an
  exception. Address error (the odd JMP/JSR target) reports a
  program-space read of the target.
- **Function codes:** fetches use `{S,10}`, stack data cycles `{S,01}`, and
  IACK and the reset vector reads use `111` and `110`. They are latched per
  cycle in `mot_68000_bus_cycle_unit.sv`, which also accepts `/VPA` as the
  terminator for a CPU-space cycle.
- **Interrupts:** `/IPL2-0` passes through two flops and is accepted once
  two samples agree. A level is pending when it is above I2-I0. A
  transition into level 7 latches a non-maskable request, cleared when that
  level-7 interrupt is taken, so a held level 7 is taken only once.
  `OP_INTERRUPT` pushes the short frame, runs an IACK read at
  `$FFFFF0 | level<<1` in CPU space, and takes the vector from D7-D0
  (`/DTACK`), 24+level (`/VPA`) or 24 (`/BERR`, spurious; not a bus error),
  then loads the handler from the table. Entry writes S=1, T=0,
  I2-I0=level.
- **Trace:** T at the start of an instruction arms trace. Stack-sequenced
  instructions (BSR/JSR/RTS/RTR/RTE) carry it through to their completion.
  Trace is taken as vector 9 with the next PC stacked.
- **Boundaries:** interrupts and trace are only decided at instruction
  boundaries, and when either could apply, the decision waits one cycle so
  it sees the SR/SP/PC the retiring instruction just wrote (for example, an
  interrupt unmasked by MOVE to SR or RTE is taken immediately after it).
  Trace wins over a pending interrupt, and the interrupt is then taken at
  the next boundary, before the trace handler's first instruction.
- **Group-1 stacked PC fix:** illegal, Line A, Line F and privilege
  violation now push the faulting instruction's own address (`w_pc`), as
  the 68000 does. Earlier slices pushed the next instruction's address, and
  their testbench expectations had been written to match; both are now
  corrected.

Verified by `hvl/mot_68000_interrupt_tb.sv` (new, `make
iverilog_interrupt_all`, in `iverilog_gate7_unit_all`). It covers
autovector, vectored and spurious acknowledge; masking at the level
boundary (mask 4 holds off level 4, mask 3 lets it in); the level-7 edge
behaviour; trace; trace plus an interrupt at the same boundary; and a round
trip from user mode through an interrupt and back. IACK address, function
codes, entry SR and every stacked frame are checked, and an unused-vector
catch-all fails the run if anything unexpected is taken. Also verified by
the EXCEPTION_LONG case in `hvl/mot_68000_stack_tb.sv` and exact long-frame
checks for both address and bus error in `hvl/mot_68000_exception_tb.sv`.
Mutation-checked with 13 separate RTL faults, each caught: mask compare
`>=`, no NMI latch, level-sensitive NMI, mask not raised on entry,
interrupt ignoring trace, interrupt before trace, autovector fixed at 24,
spurious to vector 2, trace armed from the new T, no boundary deferral,
entry on the banked A7, fetch FC always supervisor, and entry not setting S.

Follow-on, after the gate closed: ANDI/ORI/EORI to SR execute in
supervisor mode and trap (vector 8, own address stacked) in user mode; both
need the new one-word length rule in `mot_68000_control_length_unit.sv`. CHK
gains `#<data>` (one extension word -- the peek EA count is sized long, so
CHK's immediate is special-cased) and every memory source mode. A memory
source is read by `mot_68000_stack_unit.sv`'s new `OP_READ` (3'b111): one
word at `i_target_pc` in data space, or program space when
`i_read_program` is set for a PC-relative EA. It returns the word on `o_sr`,
and passes `i_return_pc`/`i_sp` through so the generic completion plumbing
continues at the next instruction. At the top level, `w_exec_chk_mem`
starts the read at retire and applies the `(An)+`/`-(An)` update by 2 on
register port A. `r_stack_is_chk` marks the read; its completion skips the
usual A7 write-back (which would undo `-(A7)`/`(A7)+`) and evaluates the
bounds against the read word. `w_exc_chk` now carries its own timing
(retire for `Dm`/`#<data>`, read completion for memory), and the N update
in `w_exc_old_sr` follows it. A trap starting on the read's completion
cycle is not an instruction boundary (`w_boundary` now excludes any cycle
that starts a stack op). An odd memory operand address is an address error
whose status word reports a data-space read (program space if
PC-relative), and the operand is never read. The EA unit's PC-relative base
is now `w_fc_next_pc - 2`, the address of the extension word; every
executed PC-relative EA is its instruction's only extension word. Verified
by `hvl/mot_68000_operand_tb.sv`: ORI/ANDI/EORI results in supervisor mode
(the last clearing S, with A7 then reading USP), each trapping in user mode
with its own address and SR unmodified; CHK through every source mode, with
a monitor logging each vector-6 entry and requiring exactly the 9 expected
traps, each with the stacked PC, SR (including the N update on the
read-completion path) and A0 checked; `-(A7)`/`(A7)+` round trip; FC 101
on data operand reads and 110 on PC-relative ones; and exact long frames for
a CHK address error (odd A1, no read) and bus error (unmapped operand).
Mutation-checked with 17 RTL faults, each caught: no SR-immediate privilege
check, ANDI/EORI computing OR, SR-immediate length 0, CHK `#<data>` length
2, the old PC-relative base, postincrement by 4, no predecrement
write-back, N update only at retire, the old boundary rule, PC-relative
reads in data space, no CHK address error, address-error status in program
space, the read restoring A7, the memory bound taken from Dn, the read
result never checked, and `OP_READ` returning the operand address as PC.
CHK with an address-register or reserved-mode source still isn't flagged
illegal (it retires as a no-op; fixed after Gate 11).

Deferred past this gate: address error for odd
Bcc/BSR/DBcc targets and odd pulled return PCs, and tracing TRAP/TRAPV/CHK
themselves (both done after Gate 11); zero divide (done with DIVU/DIVS); the double-bus-fault halt
and `E`-synchronised `/VPA` cycles (both done in Gate 9); and multi-cause priority plus
exact stacked-PC/access-address fidelity for group 0 (Gate 15).

Define Gate 9 as the bus-fidelity gate: the fully asynchronous read/write cycle
(`/AS`, `R/W`, `/UDS`/`/LDS` byte selection, `/DTACK` termination and wait
states), the `FC0-FC2` function codes qualifying each cycle, three-wire bus
arbitration (`/BR`/`/BG`/`/BGACK`), the M6800 synchronous bus (`E` clock, `/VMA`
generated in response to `/VPA`), and `/BERR` + `/HALT` handling including the
double-bus-fault halt. Success criteria: cycle-by-cycle traces match the
datasheet for sampled read, write, IACK, M6800, and arbitration sequences.
**Complete.** Clocking: `i_clk` = 2x CPU clock, one bus state per period,
`o_clk` = CPU clock; `o_bus_oe_n` tells the pads when to float the bus.
`mot_68000_bus_cycle_unit.sv` runs S0-S7 with wait states, byte lanes, bus
error, /BERR+/HALT rerun, /HALT between cycles, and M6800 cycles (/VMA
synchronised to E, the IACK autovector included). `mot_68000_bus_grant.sv`
does /BR, /BG and /BGACK arbitration. The top level raises a double bus
fault (/HALT driven low, bus floated, stopped until reset) on a bus error
during group-0 stacking or the reset vector load. Verified by
`mot_68000_bus_cycle_tb.sv` (state traces for read, write, wait states,
byte lanes, /BERR, rerun, /HALT, hold, M6800 from all 20 E phases, and IACK
by /VPA and /DTACK), `mot_68000_bus_grant_tb.sv` (arbitration sequences),
and `mot_68000_bus_tb.sv` (the whole CPU under arbitration, /HALT, rerun, an
M6800 operand read, and a double bus fault). 22 RTL mutations are each
caught. See Current State for the modelling choices to check against the
MC68000 user's manual and for what is not modelled.

Define Gate 10 as the verification-baseline gate: the harness becomes the
project's regression floor — a `sw/` directed-test flow patterned on
`mos_6502/sw/` plus a 68000 functional-test program run to a pass point.
Success criteria: one `make` target runs the full suite green; this suite then
gates every later change. **Complete.** `make regression` (unit directory) runs
every unit bench, the EA bench, `sw/`'s software regression and `mot_68000_tb`. The
`sw/` flow has these parts:
- vasm 2.0f, checked in under `sw/bin/` with its licence notice, or rebuilt from
  source by `make -C sw tools`;
- a harness with the vector table, check macros and an expected-exception handler;
- `hvl/mot_68000_program_tb.sv`, which reports pass or fail by which of TRAP #0 or
  TRAP #1 the CPU fetches;
- `run_regression.py`.

There are eight directed tests (smoke, move, alu, shift, bit, branch, sr, exc). The
functional test is all of them in one program to a single pass point, run with
zero-wait memory, two wait clocks per cycle, and another bus master taking the bus
every 300 states. Nine injected RTL faults are each caught. The third-party
functional test was deferred until every instruction executed. It landed after
Gate 11: Ted Fried's MCL68 opcode test, run clean in `make regression` with 23
documented errata (see `sw/third_party/mcl68/`).

Define Gate 11 as the synthesis-closure gate: zero-warning Verilator lint, a
filelist under `inc/`, and mapped synthesis with timing met at the target CPU
clock, mirroring the `mos_6502` synthesis section. Success criteria: documented
area/timing results in this README. **Complete.** `make gate11` runs the lint, the
OSU018 synthesis and both simulations. The target is a 16.67 MHz CPU clock (30 ns `i_clk`):
- **OSU018** (Yosys + OpenSTA, pre-layout) meets it with +8.6 ns of slack (2026-12-07; +16.6 ns at Gate 11).
- The OSU018 gate-level netlist passes the whole software regression.

Define Gate 12 as the system bring-up gate: integrate the core into a
68000-style memory map and run real test programs, following the staged
bring-up pattern used elsewhere in the repo. Success criteria: a smoke program
reaches its pass point with reset-vector, PC-progress, and bus-side-effect
checks — the entry point for a future board-level ladder. **Complete.**
`make gate12` runs two programs on `hdl/mot_68000_system.sv`
(`hvl/mot_68000_system_tb.sv`). Memory map: ROM `$000000`-`$00FFFF` (a write is
answered by the `/BERR` watchdog), RAM `$100000`-`$10FFFF`, I/O at `$F00000`
(`+$00` console write, `+$02` console status, `+$04`/`+$06` GPIO out/in, `+$10`
timer reload, `+$12` control, `+$14` acknowledge, `+$16` count, `+$FE` result),
`/DTACK` after 2 wait states in ROM, 0 in RAM and 1 in I/O, `/BERR` after 32 clocks
with no `/DTACK`, interrupt acknowledge answered by `/VPA` (the timer is level 5,
an external request level 2). The bench checks the four reset-vector reads
(`FC` 110), that the first fetch is at the reset PC, that execution reaches `STOP`
with the pass code `$600D`, the console text, RAM contents, the GPIO byte lane, two
`/BERR`s and at least three IACKs. `sys_smoke` exercises every kind of access, a
timer interrupt, a bus error and a trap; `sys_primes` is a sieve that prints its
primes. The timer's reload is 1999: with a smaller one the interrupt handler's own
bus cycles (two wait states in ROM) take the program's every cycle.

Define Gate 13 as the cycle-accurate-timing gate: replace "eventually
finishes and asserts /DTACK-terminated" execution with the exact bus-cycle
counts the datasheet specifies for every instruction/addressing-mode/size
combination (e.g. `MOVE.W Dn,Dn` = 4 cycles, `MOVE.L (An)+,Dn` = 12 cycles,
`DIVU.W` = 76-136 cycles depending on the quotient). Includes correct
insertion of `/DTACK` wait states and the read-modify-write cycle's internal
hold time. Success criteria: a per-instruction cycle-count table, checked
against the datasheet, matches simulation for every implemented opcode across
every addressing mode it supports. **Complete, with seven documented exceptions**:
`hdl/mot_68000_cycle_table.sv` is the table, `sw/cycle_table.py` the independent
datasheet model, and `make gate13` (`sw/timing_regression.py`) runs 1,745 cases
on the program bench; 1,738 meet the datasheet and the seven others
(`sw/timing_known.txt`) are pinned to their measured excess. See
[Cycle Timing (Gate 13)](#cycle-timing-gate-13).

**In progress.** The datasheet ground truth is now checked in:
`doc/mc68000_timing_tables.md` transcribes Tables 8-1 through 8-14 of the
*MC68000 8-/16-/32-Bit Microprocessors User's Manual* (Motorola Rev. 8, 1993),
sourced from bitsavers.org and extracted with `pdftotext -layout`, with OCR
artifacts called out. The measurement harness also landed:
`hvl/mot_68000_timing_tb.sv` runs a fixed, known instruction sequence
(`sw/system/timing.s`) on an always-zero-wait-state memory, measures the real
retire-to-retire bus-state count for every retired instruction (halved, since
this core's `i_clk` is twice the modeled CPU clock), and compares it against
the datasheet value for 43 register-direct/immediate-operand cases (the
subset with no effective-address-time bookkeeping, so the least ambiguous to
check first). `make timing_probe` runs it. It is a diagnosis tool, not part of
`regression`: it always exits 0 and prints no PASS line. `make gate13` is the pass/fail
timing check.

On the current RTL, all 43 cases match. Until revision 1.24 `ADDI.W #imm,Dn` took 10
clocks here against the datasheet's 8 (`BUG-037`): it is followed by the three-word
`ADDI.L`, and the read-ahead, then two words deep, had to read `ADDI.L`'s last word during
`ADDI.W`. Until revision 1.23 the bench credited each interval to the
next instruction, so its earlier reports put most results one row late.

The first run of that harness shows the gap Gate 13 has to close: before any
RTL work, almost every one of those 43 instructions actually took a fixed 8
CPU clocks (16 bus states) to retire — `ADDQ.L #n,Dn` (8) and `ADD.L Dn,Dn`
(8) happened to match the datasheet by coincidence, and the two `DBcc` cases
landed within a few clocks of the real 10/14, but the other ~40 cases
(`NOP`=4, `MOVE.W Dn,Dn`=4, `EXG`=6, `CLR.L Dn`=6, `ASL.W #3,Dn`=12, `Bcc`
taken=10, etc.) were all measured at 8 regardless of what the datasheet says
they should cost.

Tracing the bus-cycle unit and fetch controller cycle-by-cycle (an
`` `ifdef DEBUG_TRACE `` block in `hvl/mot_68000_timing_tb.sv`, built with
`-DDEBUG_TRACE`) pinned down where that fixed 8-clock floor actually comes
from: the zero-wait bus read itself is already exactly correct (8 bus
states = 4 CPU clocks, matching the datasheet unit-for-unit), but there is
roughly another 4 CPU clocks of fixed overhead around every fetch — about
1.5 clocks between `i_start` and the bus cycle actually starting, and about
2.5 clocks between the bus cycle finishing and the fetch controller's
peek-decode/control-length/commit staging (Gate 7/9's `o_valid`) actually
landing. That overhead is structural to the current (non-overlapped)
fetch/execute pipeline — the core explicitly does not prefetch the next
instruction speculatively while the current one executes — and closing it
for the *simplest* instructions (the ones whose datasheet time is already at
or below today's floor) requires real instruction-prefetch overlap, which is
this project's own Gate 14, not something that can be bolted onto Gate 13
without restructuring code that every currently-passing gate already depends
on. That is being treated as an explicit, accepted Gate 13 → Gate 14
dependency rather than something to rush: this round of RTL work deliberately
stayed inside the part of the gap that does *not* require touching the
fetch-controller pipeline.

That tractable part is register-direct shift/rotate timing: the datasheet
specifies `6+2n` clocks (word/byte) or `8+2n` (long) for `ASn/LSn/ROn/ROXn
Dx,Dy` and `ASn/LSn/ROn/ROXn #n,Dy`, i.e. real hardware spends 2 extra clocks
per shift/rotate position, because the 68000's shifter is serial, not a
single-cycle barrel shifter. The RTL previously retired every register-direct
shift/rotate in the same fixed time regardless of count — functionally
correct, but not cycle-accurate. `hdl/mot_68000.sv`'s execute sequencer
(`r_xs`) gained a new `X_SHF` state, built the same way the existing `X_RST`
state already stalls for `RESET`'s 124 clocks: on a register-direct
shift/rotate retire with a nonzero count, `r_shift_cnt` loads
`4 * w_shift_count` (i_clk periods) and `w_xs_start`/`w_xs_done` hold off the
next fetch until it counts down, adding exactly 2 CPU clocks of stall per
shift/rotate position. The register write-back and flags (`w_exec_shift_d` in
`RF_WRITE_PORT_A`) are unaffected — they still happen combinationally in the
same cycle as retire, as before; only the next instruction's fetch is
deferred. (One measurement nuance worth noting: because the stall defers the
*next* fetch rather than delaying the shifting instruction's own retire
pulse, the timing harness's simple retire-to-retire-delta convention
attributes the extra cycles to whatever instruction follows the shift in
program order, not the shift itself — confirmed by tracing `ASL.W #3,D0`,
where the next instruction's measured time rose from 8 to 14, exactly the
expected +6. This is a harness/attribution artifact, not an RTL bug, and
applies to any instruction whose post-retire sequencing defers the next
fetch — not something introduced by this change.) `make regression` passes
unchanged after this RTL work, including the Verilator shift/rotate execution
checks.

Also still open: the ~4-clock fixed fetch-controller overhead described
above (deferred to Gate 14, see above), the first instruction's own measured
time includes post-reset vector-fetch overhead (not itself checked against
Table 8-14's separate 132-clock RESET figure), EOR/MULU/MULS/DIVU/DIVS were
deliberately left out of this first slice (see the doc for why), BCD
(`ABCD`/`SBCD`/`NBCD`) and immediate (`ADDI`/`SUBI`) timing haven't been
re-examined since the fetch-controller floor was found, and no addressing
mode beyond register-direct/immediate has been measured at all yet.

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
instruction/privilege violation; Group 2 — TRAP/TRAPV/CHK/zero-divide) when
several causes are pending at once, exact silicon values in the long-format
bus/address-error frame (Gate 8 already pushes the frame, but the stacked PC
and the address-error access address are approximations), and address
error from an odd SSP during Group-0 stacking (the bus-error double-bus-fault
halt itself landed in Gate 9). Success criteria: directed tests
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

## Clock Enable

`i_ce` (added 2026-12-06 for the Mega Drive, `FEAT-047` Gate 0) is a clock enable. The core
changes state only on `i_clk` edges where it is high: every register (26 `always_ff`
blocks in 16 modules) takes `else if (i_ce)` after its asynchronous reset, as `zil_z80`
does, and inputs are sampled on enabled edges only. With `i_ce` tied high the core is the
same as before; `ng`, `mot_68000_system` and every unit bench tie it high.

A bus state is one enabled clock, so a CPU clock is two enables. A system that clocks
the core from a faster master clock raises `i_ce` twice per CPU clock. The Mega Drive's
68000 runs at MCLK/7, so its enable comes 3 and 4 master clocks apart, the uneven high and
low phases of the real chip's clock.

`mot_68000_program_tb` takes `+CE_PERIOD=<n>`: `i_clk` periods per CPU clock (2, the
default, holds `i_ce` high; `n` gives enables `n/2` and `n - n/2` apart). The bench's own
counters (bus states, wait states, interrupt delays, the timing marks, arbitration) advance
only with `i_ce`, so every count it reports must equal the always-enabled run's.
`run_regression.py` and `timing_regression.py` take `--plusarg` to pass it.

```bash
make ce_check                 # sw/ suite and gate13 at CE_PERIOD=7 (part of make regression)
make ce_check CE_PERIOD=9     # another pattern
```

Results (2026-12-06):

| Check | Result |
| --- | --- |
| `make regression`, `i_ce` high | Pass; all 23 result lines (the sw/ suite, MCL68, gate12) give the same bus-state counts as before the change, and gate13 is unchanged (1,606 cases, the seven known exceptions) |
| `make ce_check` (`CE_PERIOD=7`) | Pass in 4 minutes; the 21 sw/ results, MCL68 and the waits and arbitration variants included, match the baseline counts exactly, and gate13 is unchanged |
| Mutation | With the status register's enable removed, `alu` and `sr` fail at `CE_PERIOD=7` and pass at 2, so the check sees a register that misses its enable |

**Timing on the XC7Z020** (Vivado 2024.2, out of context, `xc7z020clg484-1`, placed and
routed with `i_clk` at 18.624 ns, the Mega Drive's 53.693 MHz): 9,705 LUTs and 2,238
registers. As a single-cycle design it fails by 8.29 ns: the worst path, from the opcode
register to the read-ahead address, is 26.9 ns through 38 logic levels (about 37 MHz).
With every register-to-register path given a 3-cycle setup and 2-cycle hold multicycle
constraint, which the Mega Drive pattern allows (enables never fewer than 3 clocks
apart), the same routing has 28.96 ns of setup slack and 0.13 ns of hold slack. A board
build must scope that constraint to the core's registers and time `i_ce` itself (a net to
every register) and the bus inputs as single-cycle paths.

## /HALT Input

`t_halt_n` is the 68000's open-drain `/HALT`: the core pulls it low on a double bus fault
and, with `HALT_INPUT = 1` (the default), also reads it, so a system that wires it to a
pulled-up net (`tri1`) shared with other devices can halt the CPU. Vivado builds a `tri1`
net that only open-drain drivers reach (`1'b0` or `z`) as a constant 0, not as a pull-up
(Verilator models the pull-up, so simulation passes): on the board the bus unit never
saw `/HALT` high and the CPU never ran a bus cycle. A system where nothing else drives
`/HALT` sets `HALT_INPUT = 0`; the bus unit then halts only on the core's own double
fault. `md` and `ng` set it to 0 (2026-12-16, found on the Mega Drive's ZedBoard image
with an ILA: `/AS` never fell after reset).

For the same reason a system must not read the halt from its `/HALT` net: on the ZedBoard,
`md`'s `o_halted = !w_halt_n` said the 68000 had halted while it ran (`BUG-092`). Since rev
1.41 the core gives it as `o_halted`, which `md`, `ng` and `mot_68000_system` use.

## Synthesis Results

Gate 11. Target: a 16.67 MHz CPU clock (the fastest MC68000 speed grade), so a
30 ns `i_clk`, from `syn/mot_68000_sta.sdc` (OpenSTA):
- `/RESET` is a false path;
- bus inputs have no external input delay, and outputs no output delay, so every
  path through the core, pin to pin included, is timed against one period.

From the unit directory:

```bash
make gate11             # all of the below
make gate11_lint        # verilator --lint-only -Wall: zero warnings
make gate11_sim_sv2v    # software regression on sv2v's Verilog
make gate11_osu018      # Yosys -> OSU018, OpenSTA at 30 ns
make gate11_sim_osu018  # software regression on the gate-level netlist
```

Outputs go to `syn/out/` (git-ignored); the scripts are in `syn/`.

### OSU018 standard cells (pre-layout)

The flow:
- sv2v v0.0.13 converts the RTL to Verilog.
- Yosys 0.30 runs `tribuf`, then `synth`, keeping the data bus and `/HALT`
  tri-state.
- `syn/mot_68000_osu018_map.sv` maps the tri-states to `TBUFX1`.
- `dfflibmap` maps the flops, and ABC runs with `syn/mot_68000_osu018.abc`, which
  adds buffering and gate sizing.
- OpenSTA 2.0.17 runs `syn/mot_68000_sta.tcl` against
  `osu018_stdcells.lib` (typical, 1.8 V, 25 C).

| Metric | Value |
| --- | --- |
| Cells | 42,493 (2,496 `DFFSR` flops, 17 `TBUFX1`) |
| Cell area | 1.56 mm² (1,559,203 µm²) |
| Setup, worst slack at 30 ns | +7.9 ns (TNS 0) |
| Hold, worst slack | +0.05 ns |

These (rev 1.47, 2026-12-25, `make gate11` at `3173f1de4`) are estimates with ideal clocks and
no placement, routing or parasitics; rev 1.40 had 40,872 cells, 1.50 mm² and +7.7 ns. The
gate-level netlist passes the whole software regression (`make gate11_sim_osu018`, cell
`specify` delays, 40 ns `i_clk`: 22 of 22 programs, MCL68 being left out at gate level), and
sv2v's output passes it with MCL68 (23 of 23).

### Nangate45: routed layout

![mot_68000 routed on Nangate45: the whole die and a close-up](doc/mot_68000_layout_nangate45.png)

The core placed and routed on 2026-12-22 with OpenROAD-flow-scripts (commit `2f6e9c9bd`) and
the Nangate45 open cell library. Left, the whole die; right, a 12 x 12 µm close-up near its
centre, with the transistors under the wiring. Nangate45 is a 45 nm teaching library: it can't
be manufactured, and only its typical corner was timed.

| Metric | Value |
|--------|-------|
| Die | 414 x 414 µm |
| Cells, without fill and tap cells | 39,277 (2,420 sequential) |
| Cell area, without fill and tap cells | 59,982 µm² |
| Clock | 10 ns; inputs and outputs each given 2 ns outside the core |
| Worst setup slack | +4.57 ns |
| Worst hold slack | +0.011 ns (0.05 ns uncertainty) |
| Routing rule violations (the router's own check) | 0 |
| Electrical limits exceeded | 4 over maximum fanout, 33 over maximum capacitance |

Timing uses the wiring's extracted resistance and capacitance. No sign-off design-rule or
layout-versus-schematic check was run. The picture is not refreshed by `make librelane`.

## Cycle Timing (Gate 13)

Every instruction takes the clocks the MC68000 User's Manual (section 8) gives for it.
A clock is two `i_clk` periods (bus states); a bus cycle is four clocks. Two parts do it.

**The table.** `hdl/mot_68000_cycle_table.sv` maps the opcode (and the few run-time values
some times depend on) to clocks: the base time plus the effective-address time, MOVE as
source plus destination, shifts and rotates by count (register count modulo 64), MOVEM by
register count, BCHG/BCLR/BSET by whether the bit is in the upper word, DBcc/Bcc/Scc by
outcome, and the exception times by vector. MULU, MULS, DIVU and DIVS take their times from
the operands: `mot_68000_muldiv.sv` counts them as it runs (MULU 38 + 2n for n ones in the
multiplier; MULS 38 + 2n for n bit transitions; DIVU and DIVS by J. Cwik's cycle-exact
analysis, the algorithm WinUAE and Musashi use: 76-136 clocks for DIVU, data dependent for
DIVS, and 10 / 16-18 when the quotient overflows). The table is checked against
`sw/cycle_table.py`, which holds the same figures independently, in the form of the
manual's tables.

**The governor.** The core runs the instruction's bus cycles as fast as it can; a timing
governor in `mot_68000.sv` then keeps the next instruction (and any trace, interrupt or
address error taken at the boundary) waiting until the window that began when this
instruction's prefix was committed has lasted the table's clocks. An instruction that takes
longer is not shortened, but its overrun is carried: the next window's count starts at it
(up to 31 clocks), so the instructions that follow give it back from their idle clocks. The
core needs this because it commits an instruction only when its whole prefix (up to three
words) is here, where the 68000 starts with two words and reads the rest in the instruction's
own time; after a branch, call, return or exception, the third and later words of the
destination are read in the window before. Time the bus was granted away or halted, or spent
in STOP or RESET, is real and is not carried. `/DTACK` wait clocks add to the window (the bus unit's
`o_wait`), so a wait state lengthens an instruction as it does on the chip. An exception has a
window of its own: it begins at the entry when the exception is taken at a boundary (interrupt,
trace, reset) or a bus cycle fails (bus error), and is the instruction's own window when the
instruction raises it (TRAP, CHK, privilege, illegal, and an address error, which adds the
time the instruction had used by the access that failed). The run-time values the table reads (the
condition, the DBcc counter, a shift count, a bit number) are taken at retire, before the
instruction changes them.

**Back-to-back bus cycles.** The governor can only wait, so the core has to be fast enough
that nothing exceeds the table. Every unit therefore asks for its next cycle in the state
the last one completes (the bus unit's S7), and the bus unit starts a cycle in the very
next state:

- `mot_68000_bus_cycle_unit.sv` accepts a request in S7 (and in an idle CLK-low state) and
  starts at once; `mot_68000_bus_arbiter.sv` grants in S7, holds a data request until it
  can be granted, and routes completion in S7.
- `mot_68000_operand_unit.sv` requests a start in the state it is accepted, a long's low
  word in the state the high word ends, and takes the next start in the state the last
  operation ends, so a read-modify-write or a MOVE has no idle clock between its read and
  its write (the write data comes from the read data in that same state).
- `mot_68000_stack_unit.sv` requests each next cycle of a push, pop, vector fetch or
  reset load as the last one ends.
- `mot_68000_prefetch.sv` (new) reads instruction words ahead of the fetch sequencer, up to
  three words counting the one in flight (an instruction is committed only once its whole
  prefix, up to three words, is here), hands a waiting client a word the state it arrives, requests a
  demand read the state a miss is found, and stops reading ahead past a branch, jump, call
  or return (`o_flow_end` from the fetch controller). `mot_68000_fetch_sequencer.sv`
  requests each word in the state that decides it.
- The execute sequencer starts the destination fetch of a BSR or JSR at retire. A BSR's
  return address is pushed while it runs; a JSR's push waits for the destination's first
  word and is requested in the state that word completes, so the bus runs np nS ns np as on
  the chip (rev 1.42). If that word ends in `/BERR` nothing is pushed and the error is
  delivered at once, not held to the end of JSR's datasheet time. A next prefix is assembled during an instruction that has bus
  work and delivered at its boundary, gated by the governor.

**Measuring.** `sw/timing_regression.py` (`make gate13`) builds batches of cases from
`sw/cycle_table.py` (1,745: MOVE with every source and destination, the ALU family, the
immediates, single-operand instructions, shifts, bit operations, control flow, MOVEM,
extended-precision and BCD, CHK, MOVE to SR, MOVEP, MULx/DIVx with edge-case operands, and
12 of these again with a masked level-3 interrupt pending, which must cost no time),
four back-to-back copies of each, and runs them on the program bench, which logs every
instruction's retire (`+COMMITS`); a case's time is the gap from the third copy to the
fourth. Branches and jumps land past a run of NOPs so that the destination really has to be
fetched; 31 more cases send branches, jumps, calls, returns and TRAP to destinations of one to
five words, 17 take a CHK, zero-divide or TRAPV trap, and one is a polling loop. Another 53
cover the other exceptions (illegal instruction, lines A and F, privilege violation, trace,
address error), interrupts with a supplied vector and by autovector, raised at different points
of different instructions, RESET and STOP; two run a multiply or divide from memory straight
after a divide that overflowed. In 23, a read, write or fetch ends in a bus error (`+BERRS`
logs where the failed cycle ended, and the 50 clocks count from there). Sixteen `exg` before the copies let the setup's own
overrun run out first. `sw/timing_known.txt` pins the exceptions.

**Results.** No case is faster than the datasheet, and 1,738 of 1,745 are no slower. The seven
exceptions:

| Case | Datasheet | Measured | Why |
| ---- | --------- | -------- | --- |
| `jmp abs.L`, `jsr abs.L` | 12, 20 | +2 | The datasheet's time is all bus cycles. The core leaves the bus idle for 2 clocks between the last word of the address and the first fetch from it, and these loops have no idle clock to win them back in. |
| `jmp abs.L` to a destination of 2 to 5 words (five cases) | 24-40 | +2 | The same. |

Before the overrun was carried (rev 1.36), 37 of the then 1,650 cases were slow, by up to 18 clocks.

Every other jump, call and return matches, though each can still run over in its own window and
be made up in the next: the total is right, but a bus cycle just after a change of flow can come
a few clocks later than on the chip.

**Known deviations from silicon.**

- The exception times: TRAP #n, TRAPV, illegal instruction, lines A and F, privilege violation
  and trace 34; CHK 38, or 40 when Dn is negative and bound - Dn comes out positive in 16 bits,
  plus the operand's address time; zero divide 38 plus the same; interrupt 44; bus and address
  error 50. An address error also adds the clocks the instruction had used by the access that
  failed. TRAP, TRAPV, CHK, lines A and F, the privilege violation and all 55,606 address
  errors agree with the SingleStepTests/m68000 vectors (checked 2026-12-19), which come from
  MAME's microcoded core; the others are the manual's. None has been checked against a chip.
- The manual does not say how soon a stopped 68000 sees an interrupt, or when in an
  instruction a request is last looked at. The STOP cases pin this core's own wake-up time,
  and a request that arrives once a shift or multiply has begun is taken an instruction later.
- An interrupt's 44 clocks count the acknowledge cycle as four; an autovectored one is
  synchronised to `E` and takes 10 to 19.
- After a bus error the 50 clocks run from the end of the failed bus cycle to the handler's
  first instruction. The manual doesn't say where they start and the vectors have no bus errors,
  so this is our reading. A bad word read ahead counts only once the program reaches it.
- JSR reads its destination's first word before it pushes the return address, as the chip
  does, so a bus error there leaves nothing of the JSR on the stack and takes 50 clocks like any
  other (rev 1.42; before, the core pushed first and took the error 5 clocks late).
- Wait states: each `/DTACK` wait clock extends the window by one clock. This is verified
  functionally with 0, 1 and 2 wait states (the cycle cases run with none).
- Program words are read as far ahead as on the chip and no further (rev 1.44, see
  [Bus Schedule (Gate 14)](#5-bus-schedule-gate-14)), so self-modifying code sees the same stale
  words. The three oldest benches write each instruction into memory just ahead of its fetch, and
  set `READ_AHEAD = 0`.
- An instruction is delivered with its whole prefix, so its third and later words are read before
  its window opens, where the chip reads them in the instruction's own time. The governor allows
  for exactly those reads (rev 1.44), so the bus cycles still fall where the chip has them.

## Golden-Reference Vectors (Gate 17)

`make step_check STEP_TESTS=<dir>` runs the
[SingleStepTests/m68000](https://github.com/SingleStepTests/m68000) vectors: 127 files
(one per instruction and size), 2,500 tests each, generated from MAME's microcoded
68000. The suite isn't in this repository; clone it and point `STEP_TESTS` at its
`v1/` directory. `sw/step_tests.py` converts each `.json.bin` file to a text
vector file, and `hvl/mot_68000_step_tb.sv` runs it:

- Memory is a sparse byte array loaded with the test's RAM. A small preamble ROM
  (normally at `$FFF000`; moved when that window would cover the test's RAM or the
  `RTE` frame), reached through the reset vectors, loads USP, D0-D7/A0-A6 and SSP, then
  `RTE`s through a frame holding the test's SR and PC, so every test starts with the
  trace bit, the supervisor bit and the prefetch exactly as specified. The preamble
  and the frame are switched out of memory once the `RTE` has read them.
- The test instruction is the first instruction boundary after the `RTE`'s. One clock
  later the bench compares D0-D7, A0-A6, USP, SSP, SR, the PC (MAME's PC is the next
  instruction's address plus 4, the prefetch; plus 0 after `STOP`) and every RAM byte
  the test lists. An odd next PC is followed to the address-error boundary.
- The bus cycles are compared too (since rev 1.43), in order: read or write, address,
  function code, strobes and write data, from the test's third program read on (the first
  two words are the `RTE`'s prefetch). They are counted apart from the passes, as the
  fourth column of `sw/step_baseline.txt`; `+SHOWBUS=n` prints the first n mismatches, the
  vectors' cycles beside the core's. A TAS counts as a read and a write without its data.
- Clock counts are only reported (histograms of measured minus expected, one of them for
  address errors; `+CLOCKS` lists each difference), not checked: Gate 13 covers timing. An
  instruction's time ends when the governor lets the next one go, or with its last bus cycle
  if that is later; the two words at the next instruction's address count as its own, since
  the 68000 reads them in its time (rev 1.44: the boundary can now come before the last
  cycle, so it no longer marks the end). Every address error is exact, and so is everything
  else that is timed, but for four cases: `JMP (xxx).L` and `JSR (xxx).L` run 2 clocks over
  (Gate 13's known exceptions); `BTST Dn,#imm` takes 8 clocks, as the manual's table has it,
  where the vectors have 10 (58 tests); and an untaken `TRAPV` shows 5 for 4, because its
  read waits for the commit and stands two states later on the bus. That one costs no time:
  the next instruction starts 4 clocks after it, and Gate 13's loop of them is exact.

`sw/run_step_tests.py` runs every file and compares the passes with
`sw/step_baseline.txt`; any file that passes fewer tests fails the check, and
`STEP_RECORD=1` rewrites the baseline. Files run in parallel (`STEP_JOBS`), about two
minutes on eight processors; `STEP_MAX=n` runs only each file's first n tests, unchecked.

Results (2026-12-24, rev 1.44, Verilator 5.052): **317,500 of 317,500**, in state and in bus
order. The last 120 failures were a word MOVE to `-(An)` whose write takes an address error:
the 68000 has loaded the next opcode into IR by then (the frame's IR and the status word's
bits 15-5 carry it), and so has this core since rev 1.44 (Gate 14). Before rev 1.35 most
failures were address errors: the long frame's stacked PC, status word and SR, and how far an
instruction gets (a predecrement, a `DBcc`'s count) before the fault, differ per instruction on
the 68000. That is Gate 15 work (exact stack frames). `run_step_tests.py` prints each file's address-error failures beside
its pass count, and the bench marks each failing address-error test.

Fixes the vectors found (rev 1.31):

- Brief extension words: the 68000 ignores bits 10-8 (the 68020's scale and
  full-format bits), where the EA unit had flagged them as illegal.
- An address error from an odd PC (`RTS`, `RTR`, `RTE`, `JMP`, `Bcc` and others) stacks
  the faulting instruction's address plus 2, as the 68000 does.
- The long frame's status word carries IR bits 15-5 in its upper bits.
- `CHK` traps with Z, V and C clear; a divide overflow leaves N=1, Z=0, V=1, C=0.
- `ASL` by the operand width or more sets V for any nonzero operand, all ones included
  (every bit passes through the sign and a zero follows them; rev 1.32).
- `LINK A7` pushes A7 as it was before the decrement (the manual's sequence reads as
  the decremented value), and a `CHK` that doesn't trap clears N, Z, V and C (rev 1.33).
- An `(An)+` or `-(An)` operand at an odd address has already stepped An when the
  address error is taken, except a long `(An)+`, which leaves An unchanged; `CMPM`'s
  `(An)+` steps by 2 at any size (rev 1.34; rev 1.35 narrows it: MOVE's destination
  steps only for a word `-(An)`, and `CMPM`'s `(Ax)+` and `ADDX`/`SUBX.L`'s operands
  not at all).
- Address-error frames (rev 1.35). The stacked PC is where the 68000's microcode has
  its PC when the access faults: for a source read, after any words ahead of the EA's
  own, with `(d16,An)`/`(d8,An,Xn)`/PC-relative words not yet counted, `(xxx).W`/`.L`
  counted, and 2 more for a byte or word `-(An)`; for MOVE's destination write, the
  next instruction, plus 2 when the destination has no extension words (minus 2 for
  `(xxx).L` from memory); for MOVEM, UNLK and `ADDX`/`SUBX`/`CMPM`, the next instruction
  plus 2; for `CHK`, the source-read rule; for `JMP` to an odd address the instruction
  + 2 (`JSR`: the next instruction); for `BSR`, the odd target; for `DBcc`, the
  instruction + 4 (and Dn is not written). A long `-(An)` in `ADDX`/`SUBX`, MOVEM or
  MOVE's destination reports An + 2 as the access address. A MOVE whose write faults
  stacks the flags it has set by then (`w_mv_ae_sr`; a long MOVE sets fewer).
- A branch displacement byte of `$FF` is -1, as on the 68000 (it was treated as the
  68020's 32-bit form and ignored), so its odd target takes an address error.
- `+AEDUMP` makes the step bench print the frame it stacked for each address-error
  test, for comparing with the vectors.
- `ABCD`, `SBCD` and `NBCD` follow the 68000's datapath: a binary add or subtract
  corrected by 6 per digit that carried or borrowed, so invalid (non-BCD) digits and
  the undefined N and V come out as on the chip. `mot_68000_bcd_tb` now checks all
  262,656 cases against that model; its old reference, Musashi's algorithm, differs
  from the chip on 19,204 of them (invalid digits) and in V.

### Recordings of the Rest (Gate 17)

`make golden_check` (rev 1.47, under a minute) covers what those vectors leave out.
`sw/golden/golden_cases.py` writes a program of 373 small cases that stands in for the boot ROM of
MAME's Atari ST (no Atari code is used), whose 68000 runs the chip's microcode, as the one behind
the vectors does. The ST gives it interrupts at levels 4 (autovectored) and 6 (vectored) and a bus
error on every unmapped address. `golden_trace.lua` logs each bus cycle, and
`sw/golden/golden.trc` holds the result, so the check needs no MAME. `hvl/mot_68000_golden_tb.sv`
runs each case from reset and compares every cycle's kind, address, strobes and write data, which
includes the stacked frames; reads, vectors and bus errors are answered from the recording.

| Cases | What |
| --- | --- |
| 26 | Divide by zero: `DIVU` and `DIVS` in each addressing mode, in user mode, traced, the flags |
| 28 | MOVEM with an empty mask, both ways, word and long, each addressing mode |
| 180 | Bus errors on operands (each size in the main addressing modes, a long's second word, MOVEM, stack accesses), at the destination of a jump, call, return, branch or exception; calls and returns with USP odd |
| 132 | Interrupts: pending when SR is written, from STOP, user mode, masked; and arriving in a run of one instruction, 33 of them |
| 7 | Running off the end of mapped memory (below) |

What it found (rev 1.47): `DIVS` by zero stacks Z set and every divide by zero N, V and C clear
(C alone was cleared); the bus error frames under
[Exception Priority and Frames](#6-exception-priority-and-frames-gate-15); the word after a jump's
destination was read after the first had failed.

What it doesn't settle:

- **Known to differ:** the chip takes a bus error as soon as a word it reads ahead fails, before
  the last good instruction has run; this core takes it when the program reaches the bad word, so
  that instruction still runs. The 68000 cannot resume from either. The bench reports the seven
  cases (`be_off_*`) without failing.
- **When IPL is sampled:** the recordings don't say when a request arrived, so the bench tries
  arrival times until the core follows. The sequence is checked, not the moment.
- **Clocks** are printed (`GOLDEN_ARGS=+TIMES`), not checked. MAME takes an interrupt in 44 clocks
  after some instructions and 46 after others; the manual and this core say 44.
- **Left out:** TAS, which MAME special-cases (the vectors' authors mark it unverified), and an
  interrupt taken at the same boundary as a trace, where MAME acknowledges level 0 and goes through vector 0, which
  no 68000 does. `mot_68000_bus_tb` and `mot_68000_interrupt_tb` have those.

To record again: `make golden_record` (needs MAME; about 5 seconds). It assembles the program as the
`st` machine's boot ROM, with a blank keyboard ROM, and runs MAME without a window.

## Verification

Everything here runs on Verilator 5.052 (`make regression`) except the gate-level
netlist run (`make gate11_sim_osu018`, Icarus). `make regression` passes (2026-12-06, rev
1.25), and `make ce_check` repeats the sw/ suite and gate13 with `i_ce` high one clock in
seven. The
`mot_68000_tb` flow (`make verilator_all`) covers the Gate 3-7 register-level and program-control
checks (MOVE/MOVEA, SWAP, EXG, LEA, ADDQ/SUBQ, ALU, ADDX/SUBX/NEGX, EXT,
shifts/rotates, bit ops, Scc, TAS, Bcc/BRA/BNE/BEQ, DBcc, and JMP) — all driven
through the real bus-backed fetch pipeline against a unified word-addressed
memory image, not an injected fetch interface. Gate 7's focused targets
(condition evaluation, branch targets, control lengths, bus cycles,
arbitration, stack sequencing, opcode/extension fetching, fetch-controller
handshake, and atomic instruction-prefix commit) and the integrated
`hvl/mot_68000_gate7_tb.sv` (BSR/JSR/RTS/RTR/JMP and illegal-branch
fall-through, also real-bus-backed) are grouped by `make
verilator_gate7_unit_all`; `make verilator_all` runs the full top-level suite
alongside the dedicated EA-only regression `mot_68000_ea_tb.sv`. Gate 8 added a directed `EXCEPTION`-op case to `hvl/mot_68000_stack_tb.sv`
(checked against real bus cycles for the exact push addresses/values and
vector-fetch address) plus a new integration regression,
`hvl/mot_68000_exception_tb.sv` (real Line-A/Line-F opcodes, a real
privileged MOVE USP attempted with SR's S bit forced to 0, a real `TRAP #3`,
a real `TRAPV` checked both when V is set and when it isn't, a real
odd-target `JMP (A0)`, a real `JMP` to a genuinely address-decoded
unmapped location whose subsequent fetch bus-errors, a real `TRAP #5`
whose handler's real `RTE` pulls the pushed SR+PC back and returns exactly
to the instruction after the trap, and real `CHK D1,D0` opcodes covering
both trapping bounds (with the pushed N checked) and both in-bounds edges
(Dn==bound, Dn==0, checked via stack-frame sentinels), all through the
CPU's own autonomous pipeline, confirming the top-level vector-select mux lands on the right
vector, that the privileged/odd-target instructions genuinely did not
execute, that TRAPV only traps when V is actually set, and that RTE
restores both SP and SR correctly), both grouped under
`verilator_gate7_unit_all` via `verilator_stack_all`/`verilator_exception_all`;
the full existing suite (`verilator_gate7_unit_all`, `verilator_ea_all`, and a
run of `verilator_all`) re-passes -- after fixing a real,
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
Definition entry for the full account (it landed in the final slice). The
final Gate 8 slice added `hvl/mot_68000_interrupt_tb.sv` (`make
verilator_interrupt_all`, grouped under `verilator_gate7_unit_all`): IACK
autovector/vectored/spurious acknowledge, per-level masking, level-7 edge
behaviour, trace, trace-before-interrupt ordering, and user/supervisor
switching, all through the autonomous pipeline with an interrupt-controller
model. It also added exact long-frame checks to the stack and exception
benches. The broader Gate 10 functional-test baseline was then the
longer-term verification target (MCL68 met it after Gate 11). After Gate 8,
`hvl/mot_68000_operand_tb.sv` (`make verilator_operand_all`, also in
`verilator_gate7_unit_all`) covers ANDI/ORI/EORI to SR and every CHK source
form, including CHK's address and bus error frames. Gate 9 rewrote
`hvl/mot_68000_bus_cycle_tb.sv` as a state-by-state trace check against the
datasheet state tables, and added `hvl/mot_68000_bus_grant_tb.sv`
(arbitration) and `hvl/mot_68000_bus_tb.sv` (the whole CPU under bus
arbitration, `/HALT`, a `/BERR`+`/HALT` rerun, an M6800 operand read and a
double bus fault), all in `verilator_gate7_unit_all`. Top-level benches
declare `/HALT` as `tri1` (the pull-up the chip needs). One Icarus 11 quirk
to know: an automatic task declaring a `for (int i ...)` loop variable
broke this DUT's unpacked register-array ports in `mot_68000_bus_tb.sv`
(every D register read as X), so that bench's task uses a declared
counter instead.

## Revision History

Newest entries on top. Rows track each completed gate (or major gate milestone) against
the commit that landed it, not every intermediate commit; see `git log -- iadtm_ip/units/cpu/mot_68000/`
for the full step-by-step history. Update each _pending_ row with the real commit hash
after `git commit`.

| Rev | Date | Commit | Summary | Resolved Issues |
| --- | ---- | ------ | ------- | --------------- |
| 1.47 | 2026-12-25 | `def39217` | **Gate 17: divide by zero, empty MOVEM masks, bus errors and interrupts against MAME recordings.** New `make golden_check`: 366 of 373 cases follow MAME's 68000 bus cycle by bus cycle; seven, running off the end of mapped memory, are a known difference. Fixed: the flags a divide by zero stacks; the PC of a bus error in `MOVEP`, `PEA`, `LINK`, `BSR` and at a jump's or a vector's destination, and I/N there; the IR of a byte or word MOVE to `-(An)`; the word read after a destination that failed; `JSR` on an odd USP reads its destination first. The core before this follows 319 of the 373. `mot_68000_exception_tb` and `exc.s` $080D each expected one stacked PC that the recordings contradict, and now expect the recorded one. `make regression`'s targets, `make -C sw ce` and `gate11_lint` pass; `make step_check` 317,500 of 317,500 in state and bus order; Gate 13 1,745 cases with the same seven known. Synthesis not rerun; no board image has it. | |
| 1.46 | 2026-12-24 | `30946d15` | **Gate 16: the chip's quirks, listed, each with a directed test.** [Silicon Quirks](#7-silicon-quirks-gate-16) has 19 entries with where each is known from; the new `sw/tests/quirk.s` covers 17, `prefetch.s` and `mot_68000_bus_tb` the others. The core had all but one right, most of them since the vectors corrected it. The one: a `DBcc` whose count runs out makes three reads (the manual's 14(3/0)) and this core made two. It now reads one word at its destination and drops it (new `X_DB` state); the vectors have no such case, so the address is inferred from the count of reads. Seven faults put into the core on purpose are each caught by `quirk.s`. `make regression`'s targets, `make -C sw ce` and `gate11_lint` pass; `make step_check` 317,500 of 317,500 in state and bus order; Gate 13 1,745 cases with the same seven known. | |
| 1.45 | 2026-12-24 | `9b4e0724` | **Gate 15: an odd stack pointer, and the PC in a bus error's frame.** The stack unit never looked at bit 0 of SP. Now any exception taken with SSP odd is a double fault, as on the chip (its first push is an address error, whose own frame meets the same SSP): the CPU halts and writes nothing. `BSR`, `JSR`, `RTS` and `RTR` in user mode on an odd USP take an address error at their first stack access. A bus error on a data cycle stacks the PC an address error on the same access would (new `r_ae_pc`), not the instruction's own address, which the User's Manual rules out. New tests: `exc.s` $080D-$0810, among them an address error with a trace owed and with an interrupt pending (both were right already), and eight causes with SSP odd in `mot_68000_bus_tb`; the core before this fails both files. The vectors have no odd SP and no bus errors, so these PCs follow the manual's range, not a measurement. `make regression`'s targets, `make -C sw ce` and `gate11_lint` pass; `make step_check` 317,500 of 317,500 in state and bus order; Gate 13 1,745 cases with the same seven known. | |
| 1.44 | 2026-12-24 | `4bae9486` | **Gate 14: program words are read where the 68000 reads them; every SingleStepTests vector passes, in state and in bus order.** New `mot_68000_bus_schedule` gives, for each opcode, how many program words the chip has read before each of its data cycles; the prefetch reads up to that limit and the operand and stack units wait for it. A MOVE to memory from memory commits before its destination's words, JSR reads its target's first word before the pushes and the second after them, BSR both after them, an instruction that changes SR reads its two words again, longs go low word first where the chip does, and MOVEM's load reads its extra word. This also closes the last 120 state failures (the next opcode is in IR when a word MOVE to `-(An)` faults). `make step_check`: 317,500 of 317,500 in state (317,380) and in bus order (228,145). New `sw/tests/prefetch.s` (13 self-modifying-code checks; the core before this fails it). `mot_68000_step_tb` ends an instruction's time with its last bus cycle, since the boundary can now come before it, and counts the next address's two words as its own. `mot_68000_program_tb` stops on a branch to itself only when it reads A, A+2, A: a MOVE to SR's second read looked like one. `make regression`'s targets, `make -C sw ce`, `gate11_lint` pass; Gate 13 1,745 cases with the same seven known. Vivado, xc7z020, out of context: 10,684 LUTs (10,221), 26.7 ns longest path (29.2). OSU018 synthesis not rerun. | |
| 1.43 | 2026-12-24 | `0b61698d` | **Gate 14: the vectors' bus cycles are checked in order; exception frames go out in the 68000's order.** `mot_68000_step_tb` compares every bus cycle of each SingleStepTests case with the vectors (kind, address, function code, strobes, write data): 50.7% matched on a sample before this revision, 228,145 of 317,500 (71.9%) now; the rest is where the prefetches fall among an instruction's data cycles. `mot_68000_stack_unit` pushes PC lo, SR, PC hi, and for the long frame then IR, access address lo, status word, access address hi (it went up from the lowest address). An interrupt pushes PC lo before its acknowledge cycle, SR and PC hi after it; the vectors have no interrupts, so that order is not checked against them. Frame contents and times are unchanged. `run_step_tests.py`, `run_regression.py` and `timing_regression.py` run their simulations in parallel. `make regression`'s targets and `gate11_lint` pass, `step_check` 317,380 as before, Gate 13 1,745 cases with the seven known. | |
| 1.43 | 2026-12-22 | `23f4d8d6b` | **Routed layout picture on Nangate45.** New section with the picture and the layout's size and timing at 10 ns (typical corner). No RTL change. | |
| 1.42 | 2026-12-21 | `819e082` | **A bus error on JSR's destination is taken as the chip takes it (`VER-069`).** JSR now reads its destination's first word before it pushes the return address (`mot_68000_stack_unit`'s CALL waits for it: new inputs `i_call_wait`, `i_call_go`, `i_call_abort`). If that read ends in `/BERR` nothing is pushed, SP is unchanged, and the error is delivered at once rather than at the end of JSR's datasheet time. Before, the core pushed first, so the bus error frame sat 4 bytes lower over a stacked return address and the exception came 5 clocks late. Gate 13's case for it now measures 50 clocks and is gone from `sw/timing_known.txt`; its handler no longer drops a return address. Two new cases, bus errors on the destination of `jsr d16(An)` and `jsr abs.L`, make 1,745 (the old RTL fails all three, by 5, 4 and 3 clocks). JSR's own times are unchanged. `mot_68000_stack_tb` checks the wait, the push after it and the abort. `make gate11_lint`, `make regression` (with vasm 2.0e, as 2.0f's hosts were not reachable from the session) and `step_check` (317,380 of 317,500, as before) pass. Not rebuilt for a board. | `VER-069` (JSR bus error) |
| 1.41 | 2026-12-20 | `d66136db` | **New output `o_halted`: the double bus fault as a plain signal (`BUG-092`).** `md`, `ng` and `mot_68000_system` took their halted status from the open-drain `/HALT` net (`!w_halt_n`), which Vivado builds as a constant 0, so on the ZedBoard the 32X's `make read` said the 68000 had halted while it ran. They now connect `o_halted`; `ss_scsp` leaves it open. No change to the core's behaviour. `mot_68000_bus_tb` checks on every clock that `o_halted` follows the double fault, and that it stays low while another device holds `/HALT`. `make gate11_lint` (no warnings) and `make regression` pass. | `BUG-092` (CPU part) |
| 1.40 | 2026-12-19 | `521903b5` | **The bus details `VER-069` still listed.** (1) TAS on memory is one read-modify-write cycle: `/AS` stays asserted from the read to the write, 20 states in all, and neither a bus request nor `/HALT` gets in between. A bus error in either half ends it without a rerun. (2) `/BERR` ends an M6800 cycle that is waiting for `E`; before, it was ignored until `E` came round. (3) The address bus floats between cycles (new output `o_adr_oe_n`). (4) 21 bus error cases in Gate 13 (1,743 in all); they found the exception starting up to 3.5 clocks off, now corrected except on JSR's target (5 over, `sw/timing_known.txt`). Memory maps that count wait states from `/AS` alone see only one cycle in a TAS, so `mot_68000_system`, `md_cpu_map` and `ng_cpu_map` restart the count when the data strobes negate, and drive data only on a strobed read. `make regression`, `questa_all`, `step_check` (317,380 of 317,500, as before) and `make gate11` pass: OSU018 40,872 cells, setup +7.7 ns; ML505 12,604 LUTs, 30 ns met at 29.968 ns. The ML505 netlist also runs with its routed delays (new `make gate11_sdf_ml505`): 18 of 18 programs at the maximum and at the minimum delays, no timing violations. | - |
| 1.39 | 2026-12-19 | `6c63319f` | **Exception, interrupt and bus hand-over timing corrected against the manual; the ML505 netlist simulated, and a fault in it fixed (`VER-069`).** (1) Interrupts and traces came out a clock short; an overrun before one is now carried into it. (2) An address error adds the clocks the instruction had used by then: all 55,606 in the SingleStepTests vectors are exact (before, the 50 clocks started afresh). (3) A multiply or divide read the previous one's time until its own was ready, so one after an overflowing divide could be released early; `AND.L Dn,(An)` and `(An)+` had EXG's time in the table. (4) An M6800 cycle takes 10 to 19 clocks (was 9 to 18): `/VMA` asserts 2 clocks before E rises, at least one after `/VPA` is recognised. (5) `/BG` negates 1.5 clocks after `/BGACK`, the bus comes back 1.5 clocks after its release, and a request still pending is granted with no cycle of the core's in between. (6) `ASR` of a negative value and `ASL`'s V were wrong in XST's netlist, because XST 14.7 builds `>>>` as an unsigned shift; rewritten without it. 55 new Gate 13 cases (1,722 in all); new `make gate11_sim_ml505`. `make regression`, `questa_all`, `step_check` (317,380 of 317,500, as before) and `make gate11` pass: OSU018 40,579 cells, setup +7.7 ns; ML505 12,556 LUTs, 30 ns met at 29.932 ns; the ML505 netlist passes all 21 programs. | - |
| 1.38 | 2026-12-19 | `bd8e8dab` | **TRAP, CHK and zero-divide times corrected; lint clean again.** The table had TRAP #n 38 clocks, CHK 44 and zero divide 42, with no operand address time. They are 34, 38 or 40 plus the address time, and 38 plus the address time. TRAP and CHK match every trap in the SingleStepTests vectors; zero divide is the manual's. 17 new Gate 13 cases (1,667 in all). `make gate11_lint` failed on two unused signals: `mot_68000_branch_unit`'s `i_is_branch` input is gone, and `mot_68000_bcd` no longer computes a carry it drops. | - |
| 1.37 | 2026-12-19 | `2d2f4255` | **An instruction's overrun is made up in the next ones (`FEAT-038`).** The core commits an instruction only when its whole prefix (up to three words) is here, where the 68000 starts with two, so a branch, jump, call, return or exception onto a longer instruction cost up to 18 clocks too many, and the timing governor never gave them back. The governor now starts the next window's count at the overrun; time lost to bus grant, `/HALT`, STOP or RESET is not carried. Gate 13 gains 32 cases (changes of flow onto one to five words, TRAP, a polling loop): of 1,650, the old core ran 37 slow and this one 7, all an absolute long jump or call 2 clocks over; none is fast. `jmp (An)`, `jsr (An)`, `rtr`, `rte` and `bsr.w` + `rts` now match. On the Mega Drive, plain 68000 loops went from 2-4% slower than MAME 0.242 to within 0.1%. `sw/Makefile` fetches vasm from the Internet Archive if the author's link fails (it did in December 2026) and checks its SHA-256. | `FEAT-038` (CPU part) |
| 1.36 | 2026-12-16 | `4ce688cc` | **`HALT_INPUT` parameter: Vivado builds a `tri1` `/HALT` as a constant 0.** With `HALT_INPUT = 0` the bus unit's halt input is the core's own double fault, not `t_halt_n`; the default (1) is unchanged. `md` and `ng` set it to 0: on the Mega Drive's ZedBoard image the 68000 never started a bus cycle, because Vivado synthesised `md`'s pulled-up `/HALT` net, driven only by `1'b0` or `z`, as a constant 0. See [/HALT Input](#halt-input). The Mega Drive and Neo Geo ZedBoard `make sim_check` pass. | `FEAT-047` |
| 1.35 | 2026-12-14 | _pending_ | **Gate 17: address-error frames; `$FF` branch displacement.** The stacked PC of every operand address error follows the 68000's microcode (source reads, MOVE's destination, MOVEM, UNLK, `ADDX`/`SUBX`/`CMPM`, `CHK`, `JMP`/`JSR`, `BSR`, `DBcc`), with the access address of a long `-(An)`, the flags a faulting MOVE has set, and which registers have stepped, as in the vectors; `DBcc` to an odd target leaves Dn. `Bcc`/`BRA`/`BSR` with a `$FF` byte branch by -1 (it was taken as the 68020's long form and ignored). `mot_68000_step_tb` has `+AEDUMP`; `mot_68000_branch_tb`, `mot_68000_fetch_controller_tb` and `mot_68000_gate7_tb` now expect a `$FF` byte to branch by -1 (Gate 7's BSR and BRA take address errors, the BSR stacking its odd target). Vectors: 317,380 of 317,500 (99.96%, from 89.8%), 126 of 127 files complete; the 120 left are a word MOVE to `-(An)` whose frame IR should hold the next opcode, which this core has not fetched yet. `make regression` passes (Verilator 5.052). | |
| 1.34 | 2026-12-11 | _pending_ | **Gate 17: An is stepped before an operand address error.** An `(An)+`/`-(An)` operand at an odd address updates An before the address error, as the 68000 does: the source of the ALU, MOVE, CHK and `ADDX`/`SUBX`/`CMPM` families and MOVE's destination; a long `(An)+` leaves An unchanged, and `CMPM`'s `(An)+` steps by 2. Vectors: 285,225 of 317,500 (89.8%, from 87.7%); all 32,275 failures end in an address error. `make regression` passes (Verilator 5.052). | |
| 1.33 | 2026-12-11 | _pending_ | **Gate 17: `LINK A7` and `CHK` flags; every remaining vector failure is an address error.** `LINK A7` pushes A7 as it was before the decrement, as the 68000 does (was the decremented value; `sw/tests/stack_mem.s` updated). A `CHK` that doesn't trap clears N, Z, V and C (the 194 failures put down to a stacked-PC difference were these flags). Vectors: 278,550 of 317,500 (87.7%), 68 files complete; all 38,950 failures end in an address error. `make regression` passes (Verilator 5.052). | |
| 1.32 | 2026-12-11 | _pending_ | **Gate 17: `ASL` overflow and a bench fix.** `ASL` by a count of the operand width or more now sets V for any nonzero operand (it missed all ones, whose sign changes only when the first zero arrives). `mot_68000_step_tb` moves its preamble ROM away from `$FFF000` when that window would cover the test's RAM or `RTE` frame (one `TST.w` and one `MOVEA.l` test have SSP just above it), and marks failing address-error tests. Vectors: 278,030 of 317,500; the 520 failures that aren't address errors are `LINK A7` and `CHK` with a memory source. `make regression` passes (Verilator 5.052). | |
| 1.31 | 2026-12-10 | _pending_ | **Gate 17 started: SingleStepTests/m68000 vectors (`FEAT-054`).** New `make step_check STEP_TESTS=<v1 dir>` (`hvl/mot_68000_step_tb.sv`, `sw/step_tests.py`, `sw/run_step_tests.py`, baseline `sw/step_baseline.txt`): 278,022 of 317,500 MAME-generated tests pass (87.6%, from 80.2% on the first run), 66 of 127 files completely; 38,951 of the 39,478 failures end in an address error (Gate 15). RTL fixes the vectors found: brief extension words ignore bits 10-8; an odd-PC address error stacks the instruction's address + 2; the long frame's status word carries IR bits 15-5; `CHK` clears Z, V and C as it traps; a divide overflow sets N=1, Z=0, V=1, C=0; `mot_68000_bcd` follows the 68000's datapath for invalid digits, N and V (was Musashi's algorithm). Benches updated to match: `mot_68000_bcd_tb` (new reference, 262,656 cases), `mot_68000_ea_tb`, `mot_68000_exception_tb`, `mot_68000_operand_tb`, `sw/tests/exc.s` and `muldiv.s`; MCL68's errata are now 18 (8 SR, 8 BCD, 2 divide-flag). `make regression` passes, run in two parts after the last bench edit (Verilator 5.052; sw 21/21 with mcl68, gate12, gate13 1,618 cases with the seven known, `ce_check`). | |
| 1.30 | 2026-12-09 | _pending_ | **A masked interrupt no longer slows every instruction (`FEAT-038`).** Any interrupt request deferred the instruction-boundary decision a cycle, so while a request the mask held off was pending each instruction ran several clocks long: a `tst.w d16(sp)` / taken `bne.s` loop took 31 clocks instead of 22 under the Neo Geo's pending level-3 reset interrupt (the timing `FEAT-038` measured against MAME). The boundary now waits only when an interrupt could be taken: an NMI, a level above the current mask, or one above the mask the boundary cycle's SR write sets (`w_int_could_take`, replacing `w_int_request`). Gate 13 gains 12 cases with a masked level-3 request pending (1,618 cases: 1,611 exact, the seven known); against the old logic 9 of them fail. `make regression` passes (sw 21/21, `gate12`, `gate13`, `ce_check`, `verilator_all`), and `consoles/ng` and `consoles/md` `verilator_all` pass; Verilator 5.052 with the `verilator#8346` patch. Gate 11 synthesis not rerun. | `FEAT-038` (68000 part) |
| 1.29 | 2026-12-07 | `e6fd39f1` | **`gate11_ml505` passes the ISE licence (`BUG-081` closed).** `GATE11_ISE` set only `XILINX`, so MAP stopped for want of a licence in a shell without `XILINXD_LICENSE_FILE`; it now adds `LM_LICENSE_FILE` from `tools.mk`'s `XILINX_ISE_LICENSE`, as `XILINX_ISE_ENV` does. `make gate11_ml505` with `XILINXD_LICENSE_FILE` unset: 30 ns met at 29.901 ns, 0 timing errors (as rev 1.28). | `BUG-081` |
| 1.28 | 2026-12-07 | `0285ea04` | **`ea_ext` rewritten without early returns (`BUG-080` closed).** XST inferred six 3-bit latches from the `_sv2v_jump` flags sv2v makes of the early `return`s; the function now builds one result and returns it once (same logic). XST infers no latches. `make regression` passes (sw 21/21 with mcl68, `gate12`, `gate13`, `ce_check`, `verilator_all`), and `questa_all` passes. `make gate11`: lint clean, sv2v regression 21/21, OSU018 39,020 cells (2,359 flops), 1.44 mm², setup +8.6 ns, hold +0.05 ns, gate-level regression 20/20; ML505 11,278 LUTs, 2,253 slice registers, 3,706 slices, 30 ns met at 29.901 ns, 0 timing errors (`XILINXD_LICENSE_FILE` still set by hand, `BUG-081`). | `BUG-080` |
| 1.27 | 2026-12-07 | `eef7451e` | **Gate 11 flows re-run after Gate 13 and the clock enable (`VER-049` closed).** `make gate11`: lint clean, sv2v regression 21/21, OSU018 39,353 cells (2,359 flops), 1.45 mm², setup +8.5 ns, hold +0.05 ns, gate-level regression 20/20; ML505 (ISE 14.7) 11,282 LUTs, 2,251 registers, 30 ns met at 29.973 ns. XST's six `ea_ext` latches recorded as `BUG-080`. The ISE steps needed `XILINXD_LICENSE_FILE` set by hand (`BUG-081`). | `VER-049` |
| 1.26 | 2026-12-07 | `6cb6f4d9` | **Documentation accuracy pass.** Verification no longer says the full-core benches hang at `HEAD` (`make regression` passes at rev 1.25, and `ce_check` with it); Gate 13 has seven documented exceptions (`sw/timing_known.txt`), not nine; the current-state and Verification sections name the Verilator targets (`verilator_gate7_unit_all`, `verilator_all`, ...) instead of the old `iverilog_*` ones; the empty Gate status paragraph and a stray roadmap line are gone; Remaining Work lists the Neo Geo timing mismatch (`FEAT-038`). | |
| 1.25 | 2026-12-06 | `ddf865bf` | **Clock enable (`FEAT-047` Gate 0).** New `i_ce` input: the core changes state only on enabled clocks, so the Mega Drive can run it at MCLK/7 in its 53.69 MHz domain. `mot_68000_program_tb` takes `+CE_PERIOD`, the runners `--plusarg`, and `make ce_check` (in `make regression`) runs the sw/ suite and gate13 at `CE_PERIOD=7` with every count equal to the always-enabled run. Vivado on the XC7Z020: fails 53.69 MHz single-cycle (-8.29 ns), meets it with a 3-cycle multicycle constraint (+28.96 ns). See [Clock Enable](#clock-enable). | |
| 1.24 | 2026-11-24 | `1194a7da` | **Closed `BUG-037`: the read-ahead is three words deep.** `ADDI.W #imm,Dn` took 10 clocks in `timing_probe`, not 8, because of the instruction after it, not the one before: an instruction is committed only once its whole prefix has arrived, and the three-word `ADDI.L` that follows needed a third word the two-word read-ahead hadn't fetched yet (with a `NOP` in between, the `NOP` took 6). `mot_68000_prefetch.sv` now keeps three words ahead (a third FIFO entry). `timing_probe` matches all 43 cases; `make gate13` now has `divu abs.L` and `divs abs.L` exact too (the same cause), so `sw/timing_known.txt` drops them: 1,599 of 1,606 exact, seven exceptions. | `BUG-037` |
| 1.23 | 2026-11-08 | `06df7cf4` | **`timing_probe` attribution fixed.** A retire edge marks the start of an instruction, so `hvl/mot_68000_timing_tb.sv` now uses the first edge only to start the count and credits each later interval to the instruction before it. 42 of 43 cases now match the datasheet; `ADDI.W #imm,Dn` after `SUBQ.W` takes 10 clocks, not 8 (`BUG-037`). |
| 1.22 | 2026-11-07 | `cf78e36d` | **Restored the passing baseline after merge `d704b1cb`.** The merge kept Gate 14 step 2's queue wiring but dropped `FETCH_AHEAD_STATE`, leaving `w_pfq_pop` undriven, so no instruction reached the core and the PC stuck at `$000008`. The queue is now the step 1 pass-through (`w_pfq_pop` = 1, `w_pfq_flush` = 0). The merge also dropped the load of `r_shift_cnt`, so a register shift with a non-zero count never left `X_SHF`; the stall is removed because the Gate 13 cycle table already times shifts. The unused fetch-ahead nets and `u_decoder_early` are removed, which clears `gate11_lint`. `make regression` passes with ccache off and the checked-in vasm run through a newer loader; `gate13` reports 1606 cases, 9 slower and 0 faster than the datasheet. The Makefile now sets `CCACHE_DISABLE`. | `VER-017` |
| 1.21 | 2026-10-09 | `b40ae867` | **Gate 13 complete: cycle-accurate timing, with nine documented exceptions.** `mot_68000_cycle_table.sv` (the User's Manual's times by opcode, operand and outcome; exception times by vector) and a timing governor in `mot_68000.sv` that holds the next instruction, and any trace, interrupt or address error taken at the boundary, until the instruction has run its table time; `/DTACK` wait clocks add to it. `mot_68000_muldiv.sv` counts MULx/DIVx clocks from the operands (Cwik). The bus now runs back to back: the bus unit accepts a request in S7 and starts the next cycle at once, the arbiter holds and grants in S7, the operand unit chains a read-modify-write or MOVE with no idle clock and a long's two words, the stack unit chains its pushes, pops and vector fetches, and a new `mot_68000_prefetch.sv` reads two words ahead (stopping at the end of a branch), hands a word over the state it arrives and requests a demand read the state a miss is found; the fetch sequencer requests each word in the state that decides it, and a BSR/JSR fetches its destination while the return address is pushed. A fetch takes its function code from the S bit an SR write in the same state is setting (found by the interrupt bench). `sw/cycle_table.py` (the datasheet model, 1,606 cases) and `sw/timing_regression.py` (`make gate13`, measured from the program bench's `+COMMITS` log; `sw/timing_known.txt` pins the nine exceptions of 1-3 clocks: register-indirect and absolute-long `jmp`/`jsr`, `rtr`, `rte`, `bsr.w`+`rts`, `divu`/`divs abs.L`). New core parameter `READ_AHEAD` (the three oldest benches write each instruction just ahead of its fetch and set it to 0). The Gate 11 synthesis flows were not available and have not been re-run; lint is clean. | _none_ |
| 1.20 | 2026-10-09 | `b40ae867` | **Gate 12 complete: system bring-up.** `mot_68000_system.sv` wraps the core in a 68000-style system (ROM, RAM, an I/O window with console, GPIO, a timer interrupt and a result register, per-region `/DTACK` wait states, a `/BERR` watchdog, autovectored interrupt acknowledge) and `hvl/mot_68000_system_tb.sv` runs `sw/system/sys_smoke.s` and `sys_primes.s` on it, checking the reset-vector reads, the first fetch, PC progress to `STOP`, the console text, RAM, the GPIO lane, the `/BERR` and IACK counts and the pass code. `make gate12`, in `make regression`. The program bench gained a trace of bus cycles (`+BUSTRACE`), a 32-byte I/O window and a mark register. | _none_ |
| 1.19 | 2026-09-28 | `a000c387` | **Gate 8 exception-model gaps closed.** An odd next PC (taken Bcc/BRA/DBcc/BSR target, PC pulled by RTS/RTR/RTE, or an exception vector) is an address error, taken at the deferred instruction boundary with SP/SR settled (BSR's push done, RTE's SR restored), ahead of trace and interrupts; the long frame's access address and PC are the odd PC, status program read. CHK with an An or reserved-mode source is an illegal instruction (vector 4). A trap raised by a traced instruction (TRAP, TRAPV, CHK, divide by zero) is followed by the trace before the handler's first instruction. New `exc.s` cases `$0809`-`$080c`; 9 of 10 RTL mutations caught (the tenth equivalent). Remaining Work's Gate 8 section removed. | _none_ |
| 1.18 | 2026-09-27 | `2275263e` | **Third-party functional test: MCL68 (Gate 10's deferred item).** Ted Fried's MCL68 opcode test (MIT) under `sw/third_party/mcl68/`: source, EASy68K S-record and listing as published (commit `59e8c7e7`, SHA-256 recorded), 23 verified errata for checks that encode EASy68K rather than the 68000 (8 SR reserved-bit, 15 words for 12 invalid-BCD ABCD/SBCD checks; `bcd_models.py` reproduces MCL68's BCD constants with EASy68K's arithmetic and computes the Musashi values). Runs clean in `make regression` on a Verilator build of the program bench (50 M bus states, about 25 s). Bench: `+RAM_TOP` (1 MB, mirrored), `+ROM_TOP`, `+PASS_PC`, a branch-to-itself failure detector, `+STUCK_CONTINUE`; `mkhex.py --srec`; `run_regression.py --mcl68-only/--no-mcl68/--mcl68-sim`, failures named by MCL68 source line. **Two core bugs fixed:** PC-relative MOVE source based on the instruction's last word (wrong when the destination has extension words; `move_mem.s` `$0911`), and ROL/ROR C for a zero register count (should clear) and for multiples of the size (`shift.s` `$040c`). 6 of 7 injected faults caught by MCL68. Gate 11 re-run after the fixes: OSU018 +16.6 ns, 31,784 cells; ML505 met (28.928 ns), 10,373 LUTs; sv2v's Verilog also passes MCL68. Stale third-party-test notes updated; `iadtm_ip/README.md` catalog line brought up to date (Timing Closed on the ML505). | _none_ |
| 1.17 | 2026-09-27 | `33a2869f` | **Gate 11 complete: synthesis closure.** Zero-warning `verilator -Wall` lint (from 71): asynchronous reset for the register file/PC/SR/IR, sized BCD constants, dead registers removed, `w_unused` sinks, every peek-instance port named, four inline waivers. `make gate11`: sv2v conversion; Yosys 0.30 to OSU018 (`tribuf` + `TBUFX1` map, ABC with buffering/sizing) and OpenSTA at a 30 ns `i_clk` (16.67 MHz CPU clock): +16.9 ns slack, 1.17 mm²; ISE 14.7 on the ML505's XC5VLX50T-1: met (29.863 ns), 10,328 LUTs; the software regression on sv2v's Verilog and on the OSU018 gate-level netlist (20/20 each). Shift unit's ROX count modulo 9/17/33 rewritten as conditional subtraction (XST accepts `%` only by a power of 2). `run_regression.py --design/--gate-level`; program bench `+CLK_HALF` and `PROGRAM_TB_NO_PEEK`. | _none_ |
| 1.16 | 2026-09-27 | `f0caea9a` | **Memory operands, slice 9: MOVEP; every instruction now executes.** MOVEP.W/.L between Dx and every other byte from Ay+d16, one byte-lane cycle per byte in a new `X_MP` sequencer state (any address; the bytes between untouched). A load merges each byte into Dx as it arrives (.W keeps Dx[31:16]); flags unaffected. The address is formed at the top level (the EA field reads as An-direct), and the length unit now counts the displacement word. New `sw/tests/movep.s`; 11 RTL mutations each caught. | _none_ |
| 1.15 | 2026-09-27 | `8dca900a` | **Memory operands, slice 8: STOP and RESET.** Both privileged. STOP loads SR from its immediate word (now counted by the length unit) and stops at its boundary; a trace it owes or an interrupt already above the new mask is taken there, otherwise it waits (no bus activity) for an interrupt above the mask or a level-7 transition, stacking the next instruction's address. RESET holds a new `X_RST` sequencer state for 124 CPU clocks, driving a new `o_rst_n` output (`/RESET`, open-drain at the pads) low. Program bench: I/O window at `$F00000` with two timed autovectored interrupt requests and a `/RESET` pulse monitor (a bus cycle during the pulse fails the run). New `sw/tests/stop_reset.s`; 10 RTL mutations each caught. | _none_ |
| 1.14 | 2026-09-27 | `de120518` | **Memory operands, slice 7: ADDX/SUBX/CMPM memory forms and ABCD/SBCD/NBCD.** ADDX/SUBX `-(Ay),-(Ax)` and CMPM `(Ay)+,(Ax)+` read both operands through a new `X_SRC2` sequencer state (Ay/Ax step as each read starts, so `Ax = Ay` works; A7 byte steps are two); ADDX/SUBX write back with sticky Z; CMPM leaves X. New combinational `mot_68000_bcd.sv` for ABCD/SBCD (`Dy,Dx`, `-(Ay),-(Ax)`) and NBCD (`Dn`, memory): decimal carry into C/X, sticky Z, Musashi-compatible N/V. New `hvl/mot_68000_bcd_tb.sv` (exhaustive, 262,656 cases, in `iverilog_gate7_unit_all`) and `sw/tests/xy_bcd.s`; 10 RTL mutations each caught. | _none_ |
| 1.13 | 2026-09-27 | `dafbda0c` | **Memory operands, slice 6: MULU/MULS/DIVU/DIVS.** New `mot_68000_muldiv.sv`: one-cycle 16×16 multiply; 16-step restoring divide on magnitudes with sign fix-up (quotient toward zero, remainder takes the dividend's sign); magnitude overflow caught before the loop, signed-range overflow at the end (Dn unchanged, V set, N/Z kept, C clear). Zero divisor traps to vector 5 (group 2; C cleared in the stacked SR). Sequencer `X_MD` state; sources Dn, `#<data>` or memory. New `hvl/mot_68000_muldiv_tb.sv` (80,310 checks against a SystemVerilog-arithmetic reference, in `iverilog_gate7_unit_all`) and `sw/tests/muldiv.s` (expected values from a Python model); 9 RTL mutations each caught. | _none_ |
| 1.12 | 2026-09-27 | `ce3fe948` | **Memory operands, slice 5: PEA, LINK/UNLK, MOVEM.** PEA/LINK push a long to SP−4 (LINK: An ← SP−4 via register port B, then SP += d; LINK A7 pushes the decremented SP). UNLK pops at An (An ← popped, SP ← An+4). MOVEM loops one transfer per mask bit in a new `X_MM` sequencer state using the previously tied-off `mot_68000_movem_unit.sv`: reversed mask and decreasing addresses for `-(An)`, word loads sign-extend, `-(An)`/`(An)+` update An once at the end (port B), so a stored An is its original value and a loaded An is overwritten. The mask is the first extension word, and the EA's words follow it. Length unit counts PEA/LINK/MOVEM words. Illegal MOVEM/PEA EAs trap. New `sw/tests/stack_mem.s`; 13 RTL mutations each caught. | _none_ |
| 1.11 | 2026-09-27 | `d4fb7b6d` | **Memory operands, slice 4: MOVE to/from SR/CCR, Scc and TAS on memory.** MOVE to CCR/SR from memory or `#<data>`, MOVE from SR to memory, Scc and TAS on memory (`w_sx_*`). MOVE from SR, Scc and TAS read their EA before writing it; MOVE to SR stays privileged; TAS takes its flags from the byte read, as two ordinary bus cycles. Length unit counts their EA words. `TO_USER`/`CHECK_SYS` moved into the harness. New `sw/tests/sr_scc_mem.s`; 8 RTL mutations each caught. | _none_ |
| 1.10 | 2026-09-27 | `19e3050d` | **Memory operands, slice 3: memory shifts and bit operations.** ASx/LSx/ROx/ROXx `<ea>` on memory (word, by one) and BTST/BCHG/BCLR/BSET on memory, dynamic and static (byte, bit number modulo 8), plus BTST PC-relative and BTST Dn,#<data>. Shift/bit descriptor (`w_sm`, `w_bo`, `w_sb_*`) feeds the shift and bit units from the value read; read-modify-write through the execute sequencer (BTST read-only). Static forms' EA extension words follow the bit number (shifted EA-unit inputs; length unit counts both). Disallowed EAs are illegal instructions. Program bench: `$0000`-`$6FFF` read-only (writes answer /BERR). New `sw/tests/shift_bit_mem.s`; 9 RTL mutations each caught. Full `make regression` passes. | _none_ |
| 1.9 | 2026-09-27 | `75f1375c` | **Memory operands, slice 2: the ALU family with any EA, and the immediate instructions.** ADD/SUB/AND/OR/CMP <ea>,Dn and ADDA/SUBA/CMPA from An/#<data>/memory; ADD/SUB/AND/OR/EOR Dn,<ea>; ADDI/SUBI/ANDI/ORI/EORI/CMPI on Dn or memory; ADDQ/SUBQ, NEG/NEGX/NOT/CLR, TST on memory; ANDI/ORI/EORI to CCR. One operand descriptor (`w_ae_*`) drives the ALU; memory EAs reuse the execute sequencer as read (compare/TST) or read-modify-write to the latched read address (`r_xadr`). Immediates' EA extension words follow the data (shifted EA-unit inputs; length unit counts data + EA words). EAs the 68000 disallows are illegal instructions. New `sw/tests/alu_mem.s`; 12 RTL mutations each caught. Full `make regression` passes. | _none_ |
| 1.8 | 2026-09-27 | `ed9b53c3` | **Memory operands, slice 1: MOVE/MOVEA with immediate and memory operands.** Fetch reads up to four extension words (`mot_68000_fetch_sequencer.sv` rewritten with an indexed extension loop; `mot_68000_instruction_prefix.sv` carries ext3/ext4; `mot_68000_control_length_unit.sv` sums MOVE's source and destination EA extension words, and a `#<data>` source is size-dependent). New `mot_68000_operand_unit.sv` (byte-lane, word, and two-cycle long operand reads and writes), sharing the arbiter's data port with the stack unit. Second EA unit for MOVE's destination. Top-level execute sequencer: source read, then destination write, with the 68000's `(An)+`/`-(An)` ordering, flags on write completion, and trace/interrupts after the sequence. Operand address error (odd word/long, before any cycle) and bus error. MOVE.B An / PC-relative or immediate destinations are illegal. New `sw/tests/move_mem.s` (17 checks); 13 RTL mutations each caught. Icarus 11 scheduling workarounds: EA decode block is `always @*`, `(An)+/-(An)` arithmetic lives in continuous assigns. Full `make regression` passes. | _none_ |
| 1.7 | 2026-09-26 | `7861615c` | **Gate 10 complete: verification baseline.** `make regression` runs the full suite (Icarus benches, EA bench, software regression, Verilator) in one target. New `sw/` flow: vasm 2.0f checked in as `sw/bin/vasmm68k_mot` with `sw/bin/VASM_LICENSE.txt` (its licence covers only redistributing the unmodified source archive non-commercially; `make -C sw tools` rebuilds it from source), `include/harness_head.inc`/`harness_tail.inc` (vector table, check macros, expected-exception handler), `mkhex.py`, `run_regression.py`, and eight self-checking test bodies covering the implemented ISA. The functional test runs them all in one program with zero waits, wait states and arbitration noise. New generic `hvl/mot_68000_program_tb.sv` reads pass/fail from the TRAP #0/#1 vector fetch. Nine RTL faults injected, each caught (one exposed an EXT.L test gap, fixed). | _none_ |
| 1.6 | 2026-09-26 | `8cf3b0df` | **Gate 9 complete: bus fidelity.** Half-clock bus model (`i_clk` = 2x CPU clock; new `o_clk` and `o_bus_oe_n` ports). `mot_68000_bus_cycle_unit.sv` rewritten as an S0-S7 state machine: wait states, byte lanes, `/BERR`, `/BERR`+`/HALT` rerun, `/HALT` between cycles, M6800 cycles with `/VMA` synchronised to `E` (IACK autovector included). New `mot_68000_bus_grant.sv` (`/BR`/`/BG`/`/BGACK`). Double bus fault (bus error during group-0 stacking or the reset load) halts with `/HALT` driven low. `/HALT` needs a pull-up (benches now `tri1`). Rewritten `mot_68000_bus_cycle_tb.sv` (state traces) and `mot_68000_bus_arbiter_tb.sv` stimulus; new `mot_68000_bus_grant_tb.sv` and `mot_68000_bus_tb.sv` (system: arbitration, `/HALT`, rerun, M6800 operand, double bus fault); 22 RTL mutations each caught. Full regression (`iverilog_gate7_unit_all`, `iverilog_ea_all`, Verilator) passes. | _none_ |
| 1.5 | 2026-09-26 | `871ea3fd` | **ANDI/ORI/EORI to SR; CHK immediate and memory forms; PC-relative EA base fix.** The three SR-immediate ops execute in supervisor mode and raise privilege violation (vector 8, own address stacked) in user mode; `mot_68000_control_length_unit.sv` gives them one extension word. CHK gains `#<data>` (one word) and every memory source mode through a new `mot_68000_stack_unit.sv` `OP_READ` (one operand word, data space or program space for PC-relative, `(An)+`/`-(An)` update by 2 at retire). The bounds check runs on read completion, and a trap starts there. An odd operand address is an address error with no read, and `/BERR` on the read is a bus error. `w_boundary` now excludes any cycle that starts a stack op. Fixed the EA unit's PC-relative base (it was one word past the extension word; no existing test used it). New `hvl/mot_68000_operand_tb.sv` (`iverilog_operand_all`, in `iverilog_gate7_unit_all`), plus new length and stack unit cases; 17 RTL mutations each caught. Full regression (`iverilog_gate7_unit_all`, `iverilog_ea_all`, Verilator) passes. | _none_ |
| 1.4 | 2026-09-26 | `871ea3fd` | **Gate 8 complete: reset vectors, long frames, function codes, interrupts, trace; group-1 stacked-PC fix.** Reset loads SSP/PC from vectors 0/1 (`OP_RESET_BOOT`; programs in all three top-level benches relocated above the table). Bus/address error push the 14-byte long frame (`OP_EXCEPTION_LONG`: status, access address, IR, SR, PC) using the faulting cycle's address/direction/FC latched in `mot_68000_bus_arbiter.sv`. `FC2-0` is driven on every cycle (user/supervisor program/data, CPU space). 7-level interrupts: synchronised `/IPL`, level > mask, level 7 edge-triggered NMI; `OP_INTERRUPT` runs the IACK cycle (vector on `/DTACK`, autovector on `/VPA` via a new bus-cycle terminator, spurious vector 24 on `/BERR`) and enters with S=1, T=0, I=level. Trace (vector 9) armed from T at instruction start, taken ahead of interrupts. Interrupt/trace decisions wait one cycle at a boundary so they see the retiring instruction's SR/SP/PC. **Fixed a bug from slices 1-3:** illegal/Line A/Line F/privilege pushed the next PC instead of the faulting instruction's; RTL and the testbench expectations that encoded it are corrected. New `hvl/mot_68000_interrupt_tb.sv` (`iverilog_interrupt_all`, in `iverilog_gate7_unit_all`) covers autovector/vectored/spurious IACK, masking per level, NMI edge, trace, trace+interrupt, and user-mode round trip; 13 RTL mutations each caught. Full regression (`iverilog_gate7_unit_all`, `iverilog_ea_all`, Verilator) passes. | _none_ |
| 1.3 | 2026-09-26 | `871ea3fd` | **Gate 8: CHK bounds check and trap.** CHK gets its first real execution path: `w_exc_chk` fires for `CHK Dm,Dn` (Dn-direct source form only, the same register-direct-first convention as every other ALU op) when Dn's low word is outside the signed range 0..Dm's low word -- two `logic signed [15:0]` operands and native signed compares, folded into the retire-gated `w_exc_trigger` group at vector 6. The datasheet has CHK update N before exception processing, so a new `w_exc_old_sr` substitutes Dn's sign bit into N when CHK is trapping and feeds both the pushed SR and the base of the entry-forced SR (a separate CCR write wouldn't work: `mot_68000_status_register.sv` gives the whole-SR write priority, and exception entry's own SR write fires the same cycle). Z/V/C are architecturally undefined and left unchanged; in-bounds CHK retires with no side effect. Immediate and memory-referencing CHK source forms remain follow-on (need extension-word/bus sequencing). New phases in `hvl/mot_68000_exception_tb.sv` with vector 6's handler a bare `RTE`: Dn<0 and Dn>bound both trap with the correct pushed N (N deliberately set to the opposite value beforehand), PC, and restored SP; Dn==bound and Dn==0 confirmed not to trap via stack-frame sentinels. Mutation-checked: an off-by-one upper bound and a missing N update are each caught. Full existing regression (`iverilog_gate7_unit_all`, `iverilog_ea_all`, Verilator) re-passes. | _none_ |
| 1.2 | 2026-09-26 | `88440f1c` | **Gate 8 sixth slice: RTE, completing entry/return. Seventh-slice reset-vector-load attempted and reverted.** RTE reuses `mot_68000_stack_unit.sv`'s `OP_RTR` pull completely unchanged (identical word-then-long-PC pull); the unit gains a new `o_sr` output exposing the full pulled word alongside the existing CCR-only `o_ccr`. At the top level, `w_exec_rte` retires RTE only in supervisor mode; outside it, RTE folds into `w_exc_priv` and traps (vector 8) instead of executing. `w_stack_restore_sr` (mirroring the existing `w_stack_restore_ccr`/`r_stack_is_rtr` pattern with a new `r_stack_is_rte`) writes the pulled word back to SR unforced via the existing privileged-SR-write mux; PC/SP restore reuse the same generic `w_stack_done` plumbing every other stack op already drives. New phase in `hvl/mot_68000_exception_tb.sv`: a real `TRAP #5` traps through vector 37, whose handler's real `RTE` pulls the pushed SR+PC back and lands exactly on the instruction after the trap, with SP and SR both confirmed restored. Separately attempted reset's own SSP/PC vector-0/1 load (a new `OP_RESET_BOOT` stack_unit op, four fixed-address word reads through the same generic completion plumbing) and reverted it after finding every existing top-level testbench places its program directly at address 0 -- the same range real vector loading would read as the table -- immediately breaking `mot_68000_tb.sv`. Landing it properly needs every testbench's program relocated first; tracked as real follow-on work, not implemented this slice. Full existing regression (`iverilog_gate7_unit_all`, `iverilog_ea_all`, Verilator) re-passes unchanged. | _none_ |
| 1.1 | 2026-09-26 | `39443151` | **Gate 8 fifth slice: address error and bus error, plus a real bus_arbiter fix.** Address error (vector 3): `w_exec_jmp`/`w_exec_jsr` gain a `!w_ea_adr[0]` guard, so an odd target traps (`w_exc_addr_err`) instead of executing; odd Bcc/BRA/BSR/DBcc targets and RTS/RTR's pulled PC remain follow-on (touching already-verified Gate 7 exec_* conditions). Bus error (vector 2): `w_exc_buserr = w_fc_err || w_stack_err`, the first Gate 8 trigger not gated by `r_retire` (fires async on either client's bus-cycle completion pulse); saved PC uses `w_pc` (approximate; the real long-format frame and double-bus-fault handling are Gate 15). Two new phases in `hvl/mot_68000_exception_tb.sv`: a real odd-target `JMP (A0)` traps through vector 3 without executing; a real `JMP` to an address-decoded unmapped location (real `/BERR` from the testbench's own bus model, not a forced signal) executes normally, then its *fetch* bus-errors through vector 2. This surfaced a real, pre-existing bug in `mot_68000_bus_arbiter.sv`: `o_fetch_done`/`o_stack_done` were mutually exclusive with the error case, but `mot_68000_fetch_sequencer.sv`/`mot_68000_stack_unit.sv` both expect `done` to fire unconditionally with `err` as a qualifier (matching `mot_68000_bus_cycle_unit.sv`'s own convention) -- meaning a real bus error previously deadlocked whichever client hit it, invisible until this slice finally drove one through the arbiter. Fixed by dropping the `!r_done_err` qualifier; `mot_68000_bus_arbiter_tb.sv`'s own bus-error case had the bug baked into its expected result and was updated to match. Full existing regression (`iverilog_gate7_unit_all`, `iverilog_ea_all`, Verilator) re-passes. | _none_ |
| 1.0 | 2026-09-26 | `39443151` | **Gate 8 fourth slice: TRAP/TRAPV software traps.** Extends the Gate 8 mechanism to the two software-trap instructions: TRAP #n traps unconditionally to vector `32 + opcode[3:0]`; TRAPV traps to vector 7 only when V is set (`w_dec_is_trapv && w_sr_v`), both folded into the existing trigger/vector-select mux with no new datapath (decoder flags being mutually exclusive per opcode means the vector-select for TRAPV doesn't need to re-check V). CHK deliberately not wired: it's decoded (`w_dec_is_chk`) but has no execution path at all yet -- no bounds-check datapath comparing Dn against 0 and the source operand exists -- so there is nothing real to trap on; building that comparison logic is its own follow-on work, not a trigger-wiring exercise like TRAP/TRAPV were. Three new phases in `hvl/mot_68000_exception_tb.sv`: a real `TRAP #3` traps through vector 35; a real byte ADD overflow (V=1) followed by `TRAPV` traps through vector 7; a second `TRAPV` with V=0 is confirmed to fall through instead. Full existing regression (`iverilog_gate7_unit_all`, `iverilog_ea_all`, Verilator) re-passes unchanged. | _none_ |
| 0.9 | 2026-09-26 | `39443151` | **Gate 8 third slice: privilege-violation trap.** Extends the Gate 8 mechanism to MOVE to SR and MOVE USP attempted outside supervisor state: `w_exc_priv = !w_sr_s && (w_dec_is_move_to_sr \|\| w_dec_is_move_usp)` folds into the existing trigger/vector-select mux, routing to vector 8. These forms no longer silently no-op in user mode; they now genuinely trap. ANDI/ORI/EORI to SR are also privileged but not executed at all yet (Gate 9 work), so their privilege check remains follow-on. New third phase in `hvl/mot_68000_exception_tb.sv`: forces SR's S bit to 0 (standing in for Gate 9's still-unwired RTE), fetches a real MOVE USP opcode through the autonomous pipeline, and confirms it traps through vector 8 with the correct pushed SR/PC and that A0 stays unwritten. Full existing regression (`iverilog_gate7_unit_all`, `iverilog_ea_all`, Verilator) re-passes unchanged. | _none_ |
| 0.8 | 2026-09-26 | `39443151` | **Gate 8 second slice: generic illegal-opcode/Line-A/Line-F traps.** Extends the Gate 8 mechanism to every architecturally-undefined opcode: `mot_68000.sv` now triggers on `r_retire && (w_dec_is_illegal_instr \|\| w_dec_illegal)` and a 3-way mux routes Line A to vector 10, Line F to vector 11, and everything else (including the explicit `ILLEGAL` opcode) to vector 4. New integration regression `hvl/mot_68000_exception_tb.sv` fetches real `$A000`/`$F000` opcodes through the CPU's own autonomous pipeline and confirms the top-level vector-select glue itself, not just the stack_unit op; new `iverilog_exception_all` Makefile target, grouped into `iverilog_gate7_unit_all`. Surfaced and fixed a real, pre-existing typo in `hvl/mot_68000_tb.sv`'s stimulus (`$75FF` for "MOVEQ #-1,D2" had bit 8 set, an invalid encoding decoder had always correctly flagged `illegal` -- harmless until this gate gave that flag real consequences; now `$74FF`). Full existing regression (`iverilog_gate7_unit_all`, `iverilog_ea_all`, Verilator) re-passes. | _none_ |
| 0.7 | 2026-09-26 | `39443151` | **Gate 8 first slice: generic exception-entry mechanism + ILLEGAL-instruction trap.** `mot_68000_stack_unit.sv` gains a new `EXCEPTION` op (`OP_EXCEPTION`, 2'b11) that pushes the short-format 6-byte stack frame (old SR at SP-6, old PC at SP-4/SP-2, mirroring RTR's existing read layout) and then reads the 2-word vector-table entry at `vector*4`, returned via the existing `o_pc`/`o_sp` outputs. `mot_68000.sv` triggers this on `r_retire && w_dec_is_illegal_instr` (vector 4), forces SR's S=1/T=0 that cycle via the existing privileged-SR-write mux, feeds the raw SSP register (not the S-banked `w_reg_a7`, which would still read USP the same cycle) as the push pointer, and otherwise reuses BSR/JSR/RTS/RTR's existing stack-op/PC-write/fetch-restart plumbing unchanged for the post-entry redirect. Verified by a new directed case in `hvl/mot_68000_stack_tb.sv` against real bus cycles; the full existing regression (`iverilog_gate7_unit_all`, `iverilog_ea_all`, Verilator) re-passes unchanged. Every other trap trigger, the interrupt system, and RTE remain follow-on work within Gate 8. | _none_ |
| 0.6 | 2026-09-06 | `7c61b7e4` | **Gate 7 complete: bus-backed fetch controller replaces the injected-fetch interface.** Removed `i_fetch_en`/`i_fetch_word`/`i_ext1`/`i_ext2` from `mot_68000.sv` entirely; `hdl/mot_68000_fetch_controller.sv` is now a self-contained fetch engine with an internal pre-commit peek decode (opcode + EA mode/register + static-bit-op detection) driving `mot_68000_control_length_unit.sv`'s extension-word count for Bcc/DBcc/JMP/JSR/LEA/static-bit-ops. Retirement is a registered one-cycle-behind-commit pulse (`r_retire`) so a taken branch/JMP/DBcc resolves before the next fetch ever starts, eliminating the old two-pulse injected-fetch convention along with its would-be delay-slot bug. Rewrote `hvl/mot_68000_tb.sv` (960 lines) and `hvl/mot_68000_gate7_tb.sv` to drive every check through a real unified memory image and the CPU's own autonomous fetch/retire pipeline instead of manual stimulus, including bridging taken branches/JMPs that land on already-consumed program memory. Also fixed several pre-existing bugs this migration surfaced (never previously exercised because the old suite couldn't compile/run to completion in this environment): async-vs-sync reset, Icarus-incompatible indexed part-selects, a backwards DTACK-sense condition dropping bus read data, non-mutually-exclusive arbiter done/error, wrong RTS low-word address, swapped RTR hi/lo words, and a branch-target base that was off by one extension word for word-displacement forms. Also swept the unit's signal-naming convention (`addr`->`adr`, `_valid`->`_val`, `_next`->`_nxt`, `_data`/`wdata`/`rdata`->`_dat`/`wdat`/`rdat`, `_size`->`_siz`, `_result`->`_res`, `_active`->`_act`, `_mask`->`_msk`, `_write`->`_wr`, `_read`->`_rd`) across every `hdl`/`hvl` file. | _none_ |
| 0.5 | 2026-09-03 | `b85429d4` | **Gate 7 infrastructure landed.** `mot_68000_condition_unit.sv` (all 16 conditions) and `mot_68000_branch_unit.sv` (Bcc/BRA/BSR/DBcc targets, 0xFF long-form rejection) wired to live decoder/status-register outputs. `mot_68000_bus_cycle_unit.sv`, `mot_68000_stack_unit.sv` (BSR/JSR push, RTS/RTR pull), `mot_68000_bus_arbiter.sv` (stack-priority fetch/stack sharing), and `mot_68000_fetch_sequencer.sv`/`mot_68000_control_length_unit.sv`/`mot_68000_fetch_controller.sv` (opcode-first extension-word fetch and length decode) all landed with focused regressions, but the top-level still retired instructions through the compatibility injected-fetch path. | _none_ |
| 0.4 | 2026-09-02 | `20659e98` | **Gates 4-6 register-direct execution baseline; canonical README gate-plan format.** Landed the register-only/LEA execution path for MOVEQ, SWAP, register-direct MOVE/MOVEA, all three EXG forms, Dn-direct MOVE SR/CCR/SR and MOVE USP, LEA, ADDQ/SUBQ, the register-direct ALU family (ADD/SUB/AND/OR/CMP/EOR/NOT/NEG/NEGX/CLR/TST), ADDA/SUBA/CMPA, ADDX/SUBX/EXT, register-form shift/rotate, dynamic and static bit ops, Scc, TAS, and DBcc, through the top-level register-file/EA/SR write paths. Also expanded the README into the canonical CPU format with a concrete status snapshot, the staged Gates 0-18 ladder, and per-gate success criteria. | _none_ |
| 0.3 | 2026-09-01 | `fb32f246` | **Gate 3 complete: effective-address unit.** `hdl/mot_68000_ea_unit.sv` computes the effective address (or register-direct/immediate classification), the pre-decrement/post-increment byte-count adjustment, and the extension-word count for all 14 addressing modes; verified by the checked-in `hvl/mot_68000_ea_tb.sv` regression (all 14 modes, extension-word counts, size-qualified auto-index adjustment, and the reserved/68020-only illegal encodings). | _none_ |
| 0.2 | 2026-08-31 | `c97160de` | **Gate 2 complete: full opcode decode map.** `mot_68000_instruction_register.sv` and `mot_68000_decoder.sv` resolve the generic field positions and every opcode line to a named instruction or flagged illegal, confirmed by an exhaustive 65,536-opcode sweep with zero unclassified encodings and zero overlaps. | _none_ |
| 0.1 | 2026-08-29 | `594ecf80` | **Gate 1 complete: architectural state.** Register file (D0-D7, A0-A7 with banked USP/SSP), 32-bit PC, and SR/CCR implemented as reset-correct sub-modules; reset loads SSP/PC from the vector table and enters supervisor mode with interrupts masked. | _none_ |
| 0.0 | 2026-07-21 | `fd1c6e01` | **Initial MOT_68000 design plan.** Created the top-level external-interface skeleton (`hdl/mot_68000.sv`) and established the gate-ladder roadmap for the 68000 effort. | _none_ |
