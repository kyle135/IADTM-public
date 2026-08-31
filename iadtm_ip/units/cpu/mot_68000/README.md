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

The 68000 path has cleared Gate 1 and is one opcode line short of closing
Gate 2: the top-level external interface is a lint-clean skeleton, the
architectural state exists as real, reset-correct storage sub-modules, and
the fetch/decode front end now resolves the MOVE/MOVEA/MOVEQ families, the
entire Bcc/BSR/BRA line, the entire Bit Manipulation/MOVEP/Immediate line,
the entire ADDQ/SUBQ/Scc/DBcc line, the entire OR/DIVU/DIVS/SBCD line, the
entire SUB/SUBA/SUBX line, the entire ADD/ADDA/ADDX line, the entire
AND/MULU/MULS/ABCD/EXG line, the entire CMP/CMPA/EOR/CMPM line, the entire
ASx/LSx/ROXx/ROx line, and the two permanently-unassigned opcode lines.
Line 4 (Miscellaneous) is the only line left undecoded, and closes out
Gate 2 once resolved.

### Implemented and build-proven

- `hdl/mot_68000.sv` — top-level with the full 68000 external interface
  (word address `A1-A23`, 16-bit bidirectional data bus, the asynchronous
  `/AS` / `R/W` / `/UDS` / `/LDS` / `/DTACK` handshake, `FC0-FC2`, `/IPL0-2`,
  `/BERR`, `/HALT`, `/BR` / `/BG` / `/BGACK`, and the M6800 `E` / `/VMA` /
  `/VPA` bus), outputs held in the correct post-reset idle state (all strobes
  deasserted, data bus and `/HALT` released), with the Gate 1 register file,
  PC, and status register plus the Gate 2 instruction register and decoder
  instantiated underneath (write/load ports tied off pending the control
  unit). Lints clean under `verilator -Wall`.
- `hdl/mot_68000_register_file.sv` — D0-D7 (32-bit) and A0-A6 (32-bit)
  general registers plus the user/supervisor-banked USP/SSP standing in for
  A7, on a single shared write port with per-register one-hot enables. A7
  writes route to USP or SSP by the current `i_s` (SR[S]); dedicated
  USP/SSP strobes reach the inactive stack pointer directly for MOVE USP
  and exception-entry stacking. Resets all registers to 0 (USP/SSP's
  datasheet reset value comes from the vector-0 fetch added in Gate 9).
- `hdl/mot_68000_program_counter.sv` — 32-bit PC with a single load port;
  increment-on-fetch is added once the fetch sequencer drives it. Resets to
  0 pending the vector-1 fetch.
- `hdl/mot_68000_status_register.sv` — SR (system byte T/S/I2-I0) and CCR
  (X/N/Z/V/C), with a privileged whole-SR write and an unprivileged
  CCR-only write; reserved bits always read 0. Resets to `16'h2700`
  (T=0, S=1, I2-I0=7, CCR=0) per the datasheet.
- `hdl/mot_68000_instruction_register.sv` — latches the 16-bit operation
  word for the decoder; load strobe tied off pending the fetch sequencer
  (Gate 9).
- `hdl/mot_68000_decoder.sv` — combinational decode of the operation word:
  the generic field positions shared by most of the opcode map (instruction
  line, the single-EA mode/register pair, the `[11:9]` register/opmode
  field, the `[11:8]` condition-code field, the `[7:0]` low byte), full
  resolution of MOVE/MOVEA (lines 1-3, including the MOVE.B-to-`An` illegal
  encoding), MOVEQ (line 7), Bcc/BSR/BRA (line 6 in full — condition 0000 is
  BRA, 0001 is BSR, 0010-1111 are the 14 true conditional branches, with no
  illegal encoding anywhere in this line), Bit Manipulation/MOVEP/Immediate
  (line 0 in full — ORI/ANDI/EORI with their CCR/SR forms, SUBI/ADDI/CMPI,
  the static and dynamic BTST/BCHG/BCLR/BSET forms, and MOVEP, with the
  68020-only reg9=111 slot and every reserved size=11 encoding flagged
  illegal), ADDQ/SUBQ/Scc/DBcc (line 5 in full — the size=11 encoding that
  would otherwise be ADDQ/SUBQ's reserved fourth size is entirely reused for
  Scc/DBcc, so the line has no illegal gap; confirmed by an exhaustive
  4096-opcode sweep), OR/DIVU/DIVS/SBCD (line 8 in full — OR's write-back
  opmodes redundantly permit a Dn/An-direct destination, so those slots are
  claimed by SBCD at the byte opmode and flagged illegal at word/long, the
  68020-only PACK/UNPK; confirmed by an exhaustive 4096-opcode sweep),
  SUB/SUBA/SUBX (line 9 in full — the same redundant Dn/An-direct
  write-back slot exists for SUB at every size, but SUBX claims all three,
  so unlike line 8 there is no illegal gap; confirmed by an exhaustive
  4096-opcode sweep), ADD/ADDA/ADDX (line D in full — structurally
  identical to line 9's SUB/SUBA/SUBX; confirmed by an exhaustive
  4096-opcode sweep), AND/MULU/MULS/ABCD/EXG (line C in full — AND's
  write-back opmodes carry the same redundant Dn/An-direct slot as
  OR/SUB/ADD, split between ABCD at the byte opmode and three distinct EXG
  register-pair forms across the word and long opmodes, leaving exactly
  one genuinely unclaimed illegal encoding — long opmode, Dn-direct EA;
  confirmed by an exhaustive 4096-opcode sweep), CMP/CMPA/EOR/CMPM (line B
  in full — EOR has no ea->Dn form, so a Dn-direct write-back destination
  is never redundant for it, unlike OR/SUB/ADD/AND; only the An-direct
  slot is structurally unavailable, and CMPM claims exactly that one at
  every size, leaving no illegal gap; confirmed by an exhaustive
  4096-opcode sweep), ASx/LSx/ROXx/ROx (line E in full — the size=11
  encoding is entirely reused for a separate single-bit memory-shift form
  rather than being a fourth register-shift size, exactly as line 5's
  size=11 is reused for Scc/DBcc; within that form, the 68020-only
  bit-field instructions occupy the one remaining bit and are flagged
  illegal; confirmed by an exhaustive 4096-opcode sweep), and the two
  permanently-unassigned lines (Line A, Line F) flagged illegal. Verified
  against hand-computed opcodes for each of these cases with an Icarus
  Verilog testbench (not yet checked in — no `hvl/` baseline lands until
  Gate 10). Line 4 (Miscellaneous) is the only line left unclassified.

### Still missing

- Line 4 (Miscellaneous) opcode decode, the control microsequencer, the
  ALU, effective-address datapath, and bus sequencing that will drive the
  Gate 1 registers' write ports and the Gate 2 instruction register's load
  port (all currently tied off).
- The full CISC instruction set (data movement, integer arithmetic including
  MUL/DIV, logic/shift/bit, program control), all 14 addressing modes, and the
  supervisor/user privilege model.
- The exception model (reset, bus/address error, traps, interrupts) and the
  256-entry vector table, plus full asynchronous- and M6800-bus fidelity.
- Verification harness, regression suite, and synthesis results.

## Design Work Spec

This section documents the design areas and the next work boundaries in the
order they should be tackled.

| Area | Current State | Next Work | Success Criteria |
|---|---|---|---|
| External interface | Top-level skeleton with the full 68000 pin set; outputs tied to post-reset idle. | Keep the port contract stable while sub-modules replace the tie-offs. | Interface unchanged through Gate 9; every tie-off replaced by a driven signal. |
| Architectural state | Register file (D0-D7, A0-A6 + banked USP/SSP), 32-bit PC, and SR/CCR implemented as reset-correct sub-modules; write ports tied off. | Wire real write strobes in from the control unit as later gates land; load SSP/PC from the vector table on reset once fetch/bus exist. | Registers reset per the datasheet (SSP and PC loaded from the vector table; S=1, T=0, I=7); user/supervisor A7 banking works. |
| Fetch/decode | Instruction register plus a decoder resolving MOVE/MOVEA/MOVEQ, Bcc/BSR/BRA (line 6, full), line 0 (Bit Manip/MOVEP/Immediate, full), line 5 (ADDQ/SUBQ/Scc/DBcc, full), line 8 (OR/DIVU/DIVS/SBCD, full), line 9 (SUB/SUBA/SUBX, full), line D (ADD/ADDA/ADDX, full), line C (AND/MULU/MULS/ABCD/EXG, full), line B (CMP/CMPA/EOR/CMPM, full), line E (ASx/LSx/ROXx/ROx, full), and the generic field positions; Lines A/F flagged illegal; line 4 undecoded. | Decode line 4 (Miscellaneous) to close Gate 2; add extension-word decode once addressing modes (Gate 3) need it. | Decoder resolves operation, size, and addressing fields for the implemented opcode map; spot-checked against the programmer's reference. |
| Addressing modes | None. | The 14 effective-address modes and the EA-calculation datapath. | Directed tests cover each mode's effective address, size behaviour, and extension-word handling. |
| ISA coverage | None. | Data movement, integer arithmetic (incl. MULU/MULS, DIVU/DIVS), logic/shift/bit, and program control. | Per-gate directed tests pass; a 68000 functional test program runs clean. |
| Exceptions / interrupts | None. | The 256-entry vector table, reset/bus-error/address-error/trap handling, and 7-level auto/vectored interrupts. | Exception-entry stack frames match the datasheet; autovector and vectored IACK cycles both work. |
| Bus fidelity | None. | Asynchronous bus handshake, function codes, bus arbitration, and the M6800 synchronous bus. | `/DTACK`-terminated cycles, `/VPA` autovector / M6800 `E`-synchronised cycles, and `/BR`/`/BG`/`/BGACK` hand-off all match datasheet timing. |
| Verification | None. | Directed regression harness patterned on `mos_6502/sw/` plus a 68000 functional-test flow. | Regression suite green in a CI-style `make` target; functional test reaches its pass point. |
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

### Completed Gates

- Gate 0: external interface and top-level skeleton (`hdl/mot_68000.sv`,
  lint-clean under `verilator -Wall`, outputs in post-reset idle state).
  **Complete.**
- Gate 1: architectural state (`hdl/mot_68000_register_file.sv`,
  `hdl/mot_68000_program_counter.sv`, `hdl/mot_68000_status_register.sv`,
  instantiated from `hdl/mot_68000.sv` with write ports tied off pending the
  control unit; lint-clean under `verilator -Wall`). **Complete.**

### In-Progress Gates

- Gate 2: fetch/decode front end (`hdl/mot_68000_instruction_register.sv`,
  `hdl/mot_68000_decoder.sv`). MOVE/MOVEA/MOVEQ, Bcc/BSR/BRA (line 6, full),
  line 0 (Bit Manip/MOVEP/Immediate, full), line 5 (ADDQ/SUBQ/Scc/DBcc,
  full), line 8 (OR/DIVU/DIVS/SBCD, full), line 9 (SUB/SUBA/SUBX, full),
  line D (ADD/ADDA/ADDX, full), line C (AND/MULU/MULS/ABCD/EXG, full),
  line B (CMP/CMPA/EOR/CMPM, full), line E (ASx/LSx/ROXx/ROx, full), and
  Lines A/F resolved; line 4 (Miscellaneous) is the only line still
  undecoded. **In progress** — closes out once line 4 is resolved.

### Roadmap Ladder

- Gate 3: effective-address unit.
- Gate 4: data-movement instructions.
- Gate 5: integer arithmetic.
- Gate 6: logic, shift/rotate, and bit instructions.
- Gate 7: program control.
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
**In progress:** `mot_68000_instruction_register.sv` and `mot_68000_decoder.sv`
resolve the generic field positions, MOVE/MOVEA/MOVEQ (lines 1-3, 7),
Bcc/BSR/BRA (line 6, in full — this line needed no other gate in place since
none of its 16 condition encodings are illegal), line 0 (Bit
Manipulation/MOVEP/Immediate, in full — ORI/ANDI/EORI with their CCR/SR
forms, SUBI/ADDI/CMPI, the static and dynamic BTST/BCHG/BCLR/BSET forms, and
MOVEP; the 68020-only reg9=111 slot and the reserved size=11 encoding are
flagged illegal), line 5 (ADDQ/SUBQ/Scc/DBcc, in full — the size=11
encoding that would otherwise be ADDQ/SUBQ's reserved fourth size is
entirely reused for Scc/DBcc instead, so the line has no illegal gap,
confirmed by an exhaustive 4096-opcode sweep), line 8 (OR/DIVU/DIVS/SBCD,
in full — OR's write-back opmodes redundantly permit a Dn/An-direct
destination, so those slots are claimed by SBCD at the byte opmode and
flagged illegal at word/long (68020 PACK/UNPK), confirmed by an exhaustive
4096-opcode sweep), line 9 (SUB/SUBA/SUBX, in full — the same redundant
Dn/An-direct write-back slot exists for SUB at every size, but SUBX claims
all three, so unlike line 8 there is no illegal gap, confirmed by an
exhaustive 4096-opcode sweep), line D (ADD/ADDA/ADDX, in full —
structurally identical to line 9, confirmed by an exhaustive 4096-opcode
sweep), line C (AND/MULU/MULS/ABCD/EXG, in full — AND's write-back
opmodes carry the same redundant Dn/An-direct slot as OR/SUB/ADD, split
between ABCD at the byte opmode and three distinct EXG register-pair
forms across the word and long opmodes, leaving exactly one genuinely
unclaimed illegal encoding, confirmed by an exhaustive 4096-opcode
sweep), line B (CMP/CMPA/EOR/CMPM, in full — EOR has no ea->Dn form, so
a Dn-direct destination is never redundant for it; only the An-direct
slot is unavailable, and CMPM claims exactly that one at every size,
leaving no illegal gap, confirmed by an exhaustive 4096-opcode sweep),
ASx/LSx/ROXx/ROx (line E, in full — the size=11 encoding is entirely
reused for a separate single-bit memory-shift form rather than being a
fourth register-shift size, exactly as line 5's size=11 is reused for
Scc/DBcc; the 68020-only bit-field instructions occupy the remaining bit
within that form and are flagged illegal, confirmed by an exhaustive
4096-opcode sweep), and the two permanently-unassigned lines (A, F); only
line 4 (Miscellaneous) remains, and this gate closes once it is decoded.

Define Gate 3 as the addressing-mode gate: the effective-address datapath for
all 14 modes — data/address register direct; address register indirect with
postincrement, predecrement, and 16-bit displacement; indexed with 8-bit
displacement; absolute short/long; PC-relative with displacement and index; and
immediate. Success criteria: directed tests cover each mode's effective address,
size behaviour, and extension-word decoding.

Define Gate 4 as the data-movement gate: MOVE/MOVEA/MOVEQ, the MOVEM
multiple-register transfer, MOVEP, LEA/PEA, EXG/SWAP, and LINK/UNLK. These
exercise the EA unit from Gate 3 across sources and destinations and establish
the stack discipline used by later gates. Success criteria: directed
per-instruction tests pass, including MOVEM register-list ordering.

Define Gate 5 as the integer-arithmetic gate: ADD/ADDA/ADDI/ADDQ and the SUB
family, the extended ADDX/SUBX, the CMP/CMPA/CMPI/CMPM comparisons, MULU/MULS
and DIVU/DIVS (with overflow and divide-by-zero trap hooks), and
NEG/NEGX/EXT/CLR/TST. Success criteria: directed tests verify results and
CCR (X/N/Z/V/C) across byte/word/long sizes, including DIV overflow.

Define Gate 6 as the logic/shift/bit gate: AND/OR/EOR/NOT (and the CCR/SR
immediate forms), the full shift/rotate set (ASL/ASR, LSL/LSR, ROL/ROR,
ROXL/ROXR) in register and memory forms, the bit instructions
(BTST/BSET/BCLR/BCHG), the Scc conditional set, and the read-modify-write TAS.
Success criteria: directed per-instruction tests pass, including shift-count
and carry/extend behaviour.

Define Gate 7 as the program-control gate: conditional and unconditional
branches (Bcc/BRA/BSR with byte and word displacements), JMP/JSR, RTS/RTR, the
DBcc loop primitive, and the shared condition-code evaluator for all 16
conditions. Success criteria: directed tests cover taken/not-taken paths,
branch ranges, subroutine call/return, and DBcc termination.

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

No HVL testbench directory is present yet; the verification baseline lands at
Gate 10.

## Revision History

| Date | Commit | Area | Summary |
|------|--------|------|---------|
| 2026-07-21 | — | Scaffold | Created the top-level external-interface skeleton (`hdl/mot_68000.sv`) and this gate-ladder design plan. |
| 2026-08-29 | — | Gate 1 | Added the register file, PC, and status-register sub-modules and instantiated them from the top level, closing Gate 1 (architectural state). |
| 2026-08-29 | — | Roadmap | Extended the gate ladder with Gates 13-18 (cycle-accurate timing, prefetch-queue fidelity, exception/stack-frame fidelity, documented silicon quirks, golden-reference verification, and real-software/board bring-up) marking the path from a functionally correct core to a reference-quality one. |
| 2026-08-29 | — | Gate 2 | Added the instruction register and decoder, resolving MOVE/MOVEA/MOVEQ and the two unassigned opcode lines; verified against hand-computed opcodes. Gate 2 stays in progress until the remaining lines are decoded alongside Gates 4-7. |
| 2026-08-31 | — | Gate 2 | Extended the decoder to fully resolve line 6 (Bcc/BSR/BRA) and added the generic `o_disp8` field; verified against hand-computed opcodes with an Icarus Verilog testbench. Line 6 needed no other gate in place first since all 16 condition encodings are legal. Gate 2 remains in progress for lines 0, 4, 5, 8, 9, B, C, D, E. |
| 2026-08-31 | — | Gate 2 | Extended the decoder to fully resolve line 0 (Bit Manipulation/MOVEP/Immediate): ORI/ANDI/EORI with their CCR/SR forms, SUBI/ADDI/CMPI, the static and dynamic BTST/BCHG/BCLR/BSET forms, and MOVEP, with the 68020-only reg9=111 slot and the reserved size=11 encoding flagged illegal. Verified against hand-computed opcodes with an Icarus Verilog testbench. Gate 2 remains in progress for lines 4, 5, 8, 9, B, C, D, E. |
| 2026-08-31 | — | Gate 2 | Extended the decoder to fully resolve line 5 (ADDQ/SUBQ/Scc/DBcc): the size=11 encoding that would otherwise be ADDQ/SUBQ's reserved fourth size is entirely reused for Scc/DBcc, so the line has no illegal gap. Verified against hand-computed opcodes plus an exhaustive 4096-opcode sweep confirming full, non-overlapping coverage. Gate 2 remains in progress for lines 4, 8, 9, B, C, D, E. |
| 2026-08-31 | — | Gate 2 | Extended the decoder to fully resolve line 8 (OR/DIVU/DIVS/SBCD): OR's write-back opmodes redundantly permit a Dn/An-direct destination that duplicates the ea->Dn form or can never be legal, so SBCD claims that slot at the byte opmode and it is flagged illegal at word/long (68020-only PACK/UNPK). Verified against hand-computed opcodes plus an exhaustive 4096-opcode sweep. Gate 2 remains in progress for lines 4, 9, B, C, D, E. |
| 2026-08-31 | — | Gate 2 | Extended the decoder to fully resolve line 9 (SUB/SUBA/SUBX): the same redundant Dn/An-direct write-back slot exists for SUB at every size (as it did for OR in line 8), but here SUBX claims all three sizes, so the line has no illegal gap. Verified against hand-computed opcodes plus an exhaustive 4096-opcode sweep confirming full, non-overlapping coverage. Gate 2 remains in progress for lines 4, B, C, D, E. |
| 2026-08-31 | — | Gate 2 | Extended the decoder to fully resolve line D (ADD/ADDA/ADDX), structurally identical to line 9's SUB/SUBA/SUBX split. Verified against hand-computed opcodes plus an exhaustive 4096-opcode sweep confirming the same split (2688/1024/384, zero illegal). Gate 2 remains in progress for lines 4, B, C, E. |
| 2026-08-31 | — | Gate 2 | Extended the decoder to fully resolve line C (AND/MULU/MULS/ABCD/EXG): AND's write-back opmodes carry the same redundant Dn/An-direct slot as OR/SUB/ADD, but here it is split between ABCD (byte opmode) and three distinct EXG register-pair forms (Dx,Dy and Ax,Ay at the word opmode; Dx,Ay at the long opmode), leaving exactly one genuinely unclaimed encoding (long opmode, Dn-direct EA) flagged illegal. Verified against hand-computed opcodes plus an exhaustive 4096-opcode sweep (AND=2688, MULU=512, MULS=512, ABCD=128, EXG=192, illegal=64, zero unclassified). Gate 2 remains in progress for lines 4, B, E. |
| 2026-08-31 | — | Gate 2 | Extended the decoder to fully resolve line B (CMP/CMPA/EOR/CMPM): unlike OR/SUB/ADD/AND, EOR has no ea->Dn form, so a Dn-direct write-back destination is never redundant for it -- only the An-direct destination is structurally unavailable, and CMPM claims exactly that one at every size, leaving no illegal gap. Verified against hand-computed opcodes plus an exhaustive 4096-opcode sweep (CMP=1536, CMPA=1024, EOR=1344, CMPM=192, illegal=0). Gate 2 remains in progress for lines 4, E. |
| 2026-08-31 | — | Gate 2 | Extended the decoder to fully resolve line E (ASx/LSx/ROXx/ROx): the size=11 encoding is entirely reused for a separate single-bit memory-shift form rather than being a fourth register-shift size, mirroring line 5's Scc/DBcc reuse; the 68020-only bit-field instructions occupy the remaining bit within that form and are flagged illegal. Verified against hand-computed opcodes plus an exhaustive 4096-opcode sweep (896 each of AS/LS/ROX/RO, illegal=512, zero unclassified). Line 4 (Miscellaneous) is now the only opcode line left to decode before Gate 2 closes. |
