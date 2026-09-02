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

The 68000 path has cleared Gates 1, 2, and 3. Smoke regression baselines
exist for `hvl/mot_68000_tb.sv` (fetch sequencing and reset state) and
`hvl/mot_68000_ea_tb.sv` (effective-address computation for all 14 addressing
modes), both passing with Icarus Verilog. The top-level external interface is
a lint-clean skeleton with the one-shot fetch-pulse mechanism and extension-word
inputs wired to the EA unit. The architectural state (D0-D7, A0-A6, A7 banked,
PC, SR/CCR) exists as real, reset-correct storage sub-modules. Gate 4 now
executes its register-only data-movement subset plus `LEA <ea>,An` for valid
memory effective-address forms that need no data bus cycle. Gate 5 now executes
the register-direct arithmetic subset: `ADD`/`SUB`/`CMP`, `ADDA`/`SUBA`/`CMPA`,
`ADDQ`/`SUBQ`, `ADDX`/`SUBX`, `CLR`/`NOT`/`NEG`/`NEGX`/`TST`, and `EXT`, with
size-qualified byte/word/long writeback and X/N/Z/V/C updates where applicable.
Gate 6 has begun with register-form AS/LS/ROX/RO shift and rotate execution,
dynamic Dn-direct BTST/BCHG/BCLR/BSET execution, Dn-direct Scc execution, and
Dn-direct TAS execution.
The fetch/decode front end decodes every opcode line — the full CISC opcode map is either
resolved to a named instruction or flagged illegal, confirmed by an exhaustive
65,536-opcode sweep with zero unclassified encodings and zero overlaps. The
effective-address unit computes the memory address or register-direct/immediate
classification for all 14 addressing modes from already-fetched extension words,
with size-qualified pre-decrement/post-increment adjustments and full support for
indexed addressing (word/long index register sign-extension, 68020-only formats
flagged illegal). The MOVEM register-list mask decoder resolves the datasheet's
mode-dependent bit-to-register ordering, the MOVE/SWAP unit computes MOVE/MOVEA/
MOVEQ CCR flags and the swap transform, a size-qualified integer ALU implements
ADD/SUB/CMP/ADDX/SUBX/AND/OR/EOR/NOT/NEG/NEGX/CLR/TST with full N/Z/V/C/X, a
size-qualified shift/rotate unit implements ASL/ASR/LSL/LSR/ROL/ROR/ROXL/ROXR with
the same full flag set, a bit unit implements BTST/BCHG/BCLR/BSET/TAS, a condition-code
unit evaluates all 16 conditions (already wired live to the status register, not tied
off), and a branch-target unit computes Bcc/BRA/BSR/DBcc targets from the live PC
(also not tied off); Gates 4-8 add the control FSM and instruction families, Gate 9
adds the fetch sequencer that supplies real extension words and applies the
pre-decrement/post-increment adjustment. Other instructions remain inert pending
the control unit, source/destination multiplexers, and bus sequencer.

### Implemented and build-proven

- `hvl/mot_68000_tb.sv` — smoke regression baseline for the MOT_68000
  top level. Verifies reset state (all registers zero, SR reset value
  2700h, bus strobes deasserted), idle bus state, and sequential fetch
  progression: each fetch-enable pulse loads the instruction register
  with the fetched word and advances the PC by 2 bytes, tested across
  multiple back-to-back fetch cycles. The testbench uses a `fetch_word_pulse`
  task to generate one-shot fetch pulses, matching the intended hardware
  semantics and preventing double-advance timing bugs. It also executes
  `MOVEQ #-1,D2`, `MOVEQ #0,D3`, `MOVEQ #127,D0`, and `SWAP D0/D3`, verifying
  longword sign extension, Dn selection, word-half exchange, byte/word lane
  preservation for Dn writes, MOVEA.W sign-extension, and N/Z/V/C CCR updates
  (with X preserved where required).
  Passes under `make iverilog_all` with Icarus Verilog and `vvp`.
- `hvl/mot_68000_ea_tb.sv` — Gate 3 regression for the effective-address unit.
  Verifies combinational EA computation for all 14 addressing modes:
  Dn (data-reg direct), An (addr-reg direct), (An) (indirect), (An)+ (postinc),
  -(An) (predec), (d16,An) (displacement), (d8,An,Xn) (indexed), (xxx).W
  (16-bit absolute), (xxx).L (32-bit absolute), (d16,PC) (PC-relative),
  (d8,PC,Xn) (PC-relative indexed), #<data> (immediate), plus the three
  reserved mode-7 sub-registers (should flag illegal). Exercises the index
  register's word/long sign-extension, size-qualified pre-decrement/post-increment
  adjustments, extension-word consumption counts, and illegal brief-format
  detection (full-format bit, scaled-index bits). Passes under `make iverilog_all`.
- `hdl/mot_68000.sv` — top-level with the full 68000 external interface
  (word address `A1-A23`, 16-bit bidirectional data bus, the asynchronous
  `/AS` / `R/W` / `/UDS` / `/LDS` / `/DTACK` handshake, `FC0-FC2`, `/IPL0-2`,
  `/BERR`, `/HALT`, `/BR` / `/BG` / `/BGACK`, and the M6800 `E` / `/VMA` /
  `/VPA` bus), outputs held in the correct post-reset idle state (all strobes
  deasserted, data bus and `/HALT` released). The fetch interface accepts
  `i_fetch_en`, `i_fetch_word`, `i_ext1`, and `i_ext2` for the opcode and
  up to two extension words. Includes a one-shot fetch-pulse generator that
  converts level-driven `i_fetch_en` into a synchronous pulse (`w_fetch_pulse`),
  so the instruction register and PC increment exactly once per valid fetch
  even if `i_fetch_en` remains held. The Gate 1 register file, PC, and status
  register plus the Gate 2 instruction register and decoder are instantiated
  underneath, with the Gate 3 EA unit receiving extension words from the
  top-level ports. Its initial Gate 4 control path retires MOVEQ and SWAP on a
  one-shot rising `i_fetch_en` edge, driving the selected D-register and CCR
  write port; all other register writes remain tied off pending the control unit.
  Lints clean under `verilator -Wall`.
- `hdl/mot_68000_register_file.sv` — D0-D7 (32-bit) and A0-A6 (32-bit)
  general registers plus the user/supervisor-banked USP/SSP standing in for
  A7, on a single shared write port with per-register one-hot enables. A7
  writes route to USP or SSP by the current `i_s` (SR[S]); dedicated
  USP/SSP strobes reach the inactive stack pointer directly for MOVE USP
  and exception-entry stacking. Resets all registers to 0 (USP/SSP's
  datasheet reset value comes from the vector-0 fetch added in Gate 9).
- `hdl/mot_68000_program_counter.sv` — 32-bit PC with a single load port;
  wired to the top-level one-shot fetch pulse so each fetch advances the
  PC by 2 bytes (the 68000's word increment). Resets to 0 pending the
  vector-1 fetch.
- `hdl/mot_68000_status_register.sv` — SR (system byte T/S/I2-I0) and CCR
  (X/N/Z/V/C), with a privileged whole-SR write and an unprivileged
  CCR-only write; reserved bits always read 0. Resets to `16'h2700`
  (T=0, S=1, I2-I0=7, CCR=0) per the datasheet.
- `hdl/mot_68000_instruction_register.sv` — latches the 16-bit operation
  word for the decoder; load strobe wired to the top-level one-shot fetch
  pulse (`w_fetch_pulse`), so each fetch pulse captures exactly one word.
- `hdl/mot_68000_decoder.sv` — combinational decode of the operation word.
  Extracts the generic field positions shared by most of the opcode map
  (instruction line, the single-EA mode/register pair, the `[11:9]`
  register/opmode field, the `[11:8]` condition-code field, the `[7:0]`
  low byte), and fully resolves every opcode line: MOVE/MOVEA/MOVEQ (lines
  1-3, 7); Bcc/BSR/BRA (line 6); Bit Manipulation/MOVEP/Immediate — ORI/
  ANDI/EORI/SUBI/ADDI/CMPI, BTST/BCHG/BCLR/BSET, MOVEP (line 0);
  ADDQ/SUBQ/Scc/DBcc (line 5); OR/DIVU/DIVS/SBCD (line 8); SUB/SUBA/SUBX
  (line 9); AND/MULU/MULS/ABCD/EXG (line C); ADD/ADDA/ADDX (line D);
  CMP/CMPA/EOR/CMPM (line B); ASx/LSx/ROXx/ROx (line E); and the
  Miscellaneous line — NEGX/CLR/NEG/NOT/TST, MOVE-from/to-SR/CCR, NBCD/
  SWAP/PEA/EXT/EXTB/MOVEM, CHK/LEA, and the TRAP/LINK/UNLK/MOVE-USP/RESET/
  NOP/STOP/RTE/RTS/TRAPV/RTR/JSR/JMP cluster (line 4). The two permanently
  unassigned lines (A, F) and every 68010+/68020+-only encoding this
  68000-only core doesn't implement (MOVE-from-CCR, BKPT, RTD, MOVEC,
  PACK/UNPK, CAS/CAS2/MOVES, CHK.L, and the bit-field instructions) are
  flagged illegal, along with a handful of genuinely unclaimed reserved
  slots. Verified against hand-computed opcodes with an Icarus Verilog
  testbench (not yet checked in — no `hvl/` baseline lands until Gate 10),
  and confirmed by an exhaustive sweep of all 65,536 possible opcodes:
  every one decodes to exactly one recognized instruction or is flagged
  illegal, with zero unclassified encodings and zero overlaps.
  Extension-word decode (displacements, immediate data, the MOVEM
  register-list mask) is added as Gate 3's addressing modes and Gates
  4-7's instruction families need it.
- `hdl/mot_68000_ea_unit.sv` — combinational effective-address generator
  for all 14 addressing modes. Classifies the decoded EA mode/register as
  register-direct (Dn/An), memory-referencing, or immediate; computes the
  memory effective address from the register file/PC and up to two
  extension words (brief index format only -- the 68020-only full-format
  extension word and scaled index are flagged illegal, as are the three
  reserved mode-111 sub-registers); and reports the pre-decrement/
  post-increment byte-count adjustment and the extension-word count the
  fetch sequencer must supply, without performing the bus cycles or
  applying the register adjustment itself (Gate 9's job). Instantiated
  from `hdl/mot_68000.sv` with its extension-word inputs tied off and its
  per-instruction size tied to word, both pending the control unit and
  fetch sequencer. Verified against 17 hand-computed directed cases (one
  per addressing mode plus the illegal/reserved encodings) with an Icarus
  Verilog testbench, which caught and fixed a bug where the indexed
  modes' index register ignored the brief extension word's word/long bit
  and always used the full 32-bit register value instead of sign-
  extending the low word.
- `hdl/mot_68000_ea_unit.sv` — combinational effective-address generator
  for all 14 addressing modes. Classifies the decoded EA mode/register as
  register-direct (Dn/An), memory-referencing, or immediate; computes the
  memory effective address from the register file/PC and up to two
  extension words (brief index format only -- the 68020-only full-format
  extension word and scaled index are flagged illegal, as are the three
  reserved mode-111 sub-registers); and reports the pre-decrement/
  post-increment byte-count adjustment and the extension-word count the
  fetch sequencer must supply, without performing the bus cycles or
  applying the register adjustment itself (Gate 9's job). Instantiated
  from `hdl/mot_68000.sv` with extension-word inputs routed to the
  top-level `i_ext1` / `i_ext2` ports (driven by the fetch sequencer
  when it arrives in Gate 9) and per-instruction size tied to word,
  pending the control unit. Verified by the Gate 3 regression `hvl/mot_68000_ea_tb.sv`,
  which tests all 14 addressing modes with hand-computed expected values,
  exercising index register word/long sign-extension, size-qualified
  pre-decrement/post-increment, extension-word counts, and illegal flags
  for the 68020-only full-format and scaled-index encodings.
- `hdl/mot_68000_movem_unit.sv` — combinational MOVEM register-list mask
  decoder. Given a 16-bit mask extension word and a step index (0-15,
  driven one per cycle by a future sequencer), reports whether that mask
  bit is set and which architectural register it names. Implements the
  datasheet's mode-dependent bit-to-register mapping: bit 0-7/8-15 name
  D0-D7/A0-A7 for every mode except predecrement, where the mapping and
  transfer order both reverse (bit 0-7 name A7-A0, bit 8-15 name D7-D0).
  Instantiated from `hdl/mot_68000.sv` with the mask and step tied off
  pending the fetch sequencer, `i_predec` wired from the EA unit's
  `o_predec`. Verified against the full D0-A7 mask in both orderings plus
  a sparse-mask case with an Icarus Verilog testbench.
- `hdl/mot_68000_move_unit.sv` — combinational MOVE/MOVEA/MOVEQ CCR
  computation and the SWAP transform. Produces size-qualified N/Z from a
  source value with V/C always cleared (X unaffected -- the control unit
  simply does not apply the CCR write for MOVEA, which touches no
  flags), and the 16-bit-half-swapped SWAP result. Instantiated from
  `hdl/mot_68000.sv` with tied-off inputs pending the ALU-side source
  mux. Verified against byte/word/long sign/zero edge cases and the SWAP
  transform with an Icarus Verilog testbench.
- `hdl/mot_68000_alu.sv` — size-qualified (byte/word/long) integer ALU
  for Gate 5: ADD, SUB, CMP, ADDX, SUBX, AND, OR, EOR, NOT, NEG, NEGX,
  CLR, and TST, with full N/Z/V/C/X computation. Widens size-masked
  operands by one bit so the carry/borrow-out and size-masked result are
  read from the size-correct bit position (not a fixed 32-bit position),
  which avoids a subtraction borrow sign-extending into the unused upper
  bits. ADDX/SUBX/NEGX report their own zero result rather than the
  datasheet's "cleared if nonzero, unchanged if zero" Z rule, which the
  caller must apply by ANDing with the previously latched Z. Instantiated
  from `hdl/mot_68000.sv` with tied-off inputs pending the control unit's
  operand mux. Verified against 21 hand-computed directed cases spanning
  every operation, all three sizes, and the byte/word/long overflow and
  carry/borrow boundary conditions with an Icarus Verilog testbench.
- `hdl/mot_68000_shift_unit.sv` — size-qualified (byte/word/long)
  shift/rotate datapath for Gate 6: ASL/ASR, LSL/LSR, ROL/ROR, and
  ROXL/ROXR for any register-form count (0-63) or the memory form's fixed
  count of 1. Built from Verilog's native variable-amount shift operators
  rather than a bit-serial loop -- ASL overflow is detected by re-shifting
  the signed operand and comparing against an all-sign-bit value rather
  than inspecting every intermediate step, and ROXL/ROXR are modeled as a
  circular rotate of `{X, data}` one bit wider than the operand, which
  naturally reproduces the datasheet's zero-count behavior (X unaffected,
  C=X, data unchanged) without a special case. Instantiated from
  `hdl/mot_68000.sv` with tied-off inputs pending the control unit's
  operand/count mux. Verified against 17 hand-computed directed cases
  covering all eight operations, overflow, zero-count, and count-at/past-
  operand-width edge cases with an Icarus Verilog testbench, which caught
  and fixed a bug where ASR's result was sign-extended into the unused
  upper bits instead of zero-extended like every other operation's
  result.
- `hdl/mot_68000_bit_unit.sv` — combinational bit-manipulation datapath
  for BTST/BCHG/BCLR/BSET and the read-modify-write TAS. Bit number is
  taken modulo 32 against a data-register-direct destination or modulo 8
  against a byte memory destination, per the datasheet; Z is set from the
  tested bit's original value for BTST/BCHG/BCLR/BSET, while TAS instead
  evaluates N/Z from the whole original byte before unconditionally
  setting bit 7. Instantiated from `hdl/mot_68000.sv` with tied-off
  inputs pending the control unit's bit-number/destination-kind mux.
  Verified against 8 hand-computed directed cases (including the
  modulo-8 reduction and both TAS branches) with an Icarus Verilog
  testbench.
- `hdl/mot_68000_condition_unit.sv` — combinational evaluator for all 16
  condition codes (T, F, HI, LS, CC, CS, NE, EQ, VC, VS, PL, MI, GE, LT,
  GT, LE) shared by Bcc, DBcc, and Scc, closing out the shared
  condition-code-evaluation piece of Gate 7 ahead of the branch/jump
  control flow itself. Instantiated from `hdl/mot_68000.sv` wired
  directly to the decoder's `o_cond` and the live status register's
  N/Z/V/C outputs (a real connection, not tied off -- the CCR bits just
  stay at their reset value until a real instruction writes them).
  Verified against all 16 conditions across five representative flag
  combinations (36 cases) with an Icarus Verilog testbench.
- `hdl/mot_68000_branch_unit.sv` — combinational branch-target generator
  for Bcc/BRA/BSR (byte displacement from the operation word's low byte,
  or a 16-bit extension-word displacement when that byte is exactly 0 --
  the 68020-only 32-bit form, selected there by 0xFF, is not implemented)
  and DBcc (always a 16-bit extension-word displacement, no byte form).
  Instantiated from `hdl/mot_68000.sv` with `i_base_pc` wired to the live
  PC (a real connection, not tied off) and the extension-word input tied
  off pending the fetch sequencer. Verified against forward/backward byte
  displacements, both signs of the word-form displacement, and DBcc's
  always-word behavior (5 cases) with an Icarus Verilog testbench.

### Still missing

- The control microsequencer and bus sequencing that will drive the
  Gate 1 registers' write ports, the Gate 2 instruction register's load
  port, the Gate 3/4 EA and MOVEM units' extension-word/step inputs, the
  Gate 4/5/6 MOVE, ALU, shift, and bit units' operand muxes, and the
  Gate 7 branch unit's extension-word input (all currently tied off).
- Extension-word decode for the instructions that still need it beyond EA
  calculation and MOVEM ordering (dynamic bit-op bit numbers, etc.), and
  the actual execution behind every decoded instruction, plus the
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
| Fetch/decode | Instruction register plus a decoder resolving the entire opcode map (every line decoded to a named instruction or flagged illegal, confirmed by an exhaustive 65,536-opcode sweep). Gate 2 complete. | Add extension-word decode (displacements, immediate data, MOVEM register-list mask) once addressing modes (Gate 3) and instruction families (Gates 4-7) need it. | Decoder resolves operation, size, and addressing fields for the full opcode map; spot-checked against the programmer's reference. |
| Addressing modes | `mot_68000_ea_unit.sv` computes the effective address (or register-direct/immediate classification) for all 14 modes from already-fetched extension words; the fetch sequencer that supplies those words and applies the pre-dec/post-inc adjustment is not yet built. | Wire real extension words and register-write strobes in from the control unit/fetch sequencer once they exist. | Directed tests cover each mode's effective address, size behaviour, and extension-word handling. |
| ISA coverage | `mot_68000_movem_unit.sv`/`mot_68000_move_unit.sv` (Gate 4), `mot_68000_alu.sv` (Gate 5), `mot_68000_shift_unit.sv`/`mot_68000_bit_unit.sv` (Gate 6), and `mot_68000_condition_unit.sv` (Gate 7) implement leaf datapaths for MOVEM ordering, MOVE/SWAP flags, ADD/SUB/CMP/ADDX/SUBX/AND/OR/EOR/NOT/NEG/NEGX/CLR/TST, ASx/LSx/ROx/ROXx, BTST/BCHG/BCLR/BSET/TAS, and all 16 condition codes. Gate 4 now executes every register-only data-movement form (MOVEQ, SWAP, register-direct MOVE/MOVEA, all three EXG forms, and the Dn-direct MOVE SR/MOVE to CCR/MOVE to SR plus MOVE USP) plus memory-address-only LEA forms through the top-level register-file, USP, EA and SR/CCR write paths, and Gate 5 executes the register-direct ALU forms (ADD/SUB/AND/OR/CMP `<ea>,Dn`, EOR `Dn,<ea>`, NOT/NEG/NEGX/CLR/TST Dn, ADDQ/SUBQ on Dn or An, ADDA/SUBA/CMPA, ADDX/SUBX `Dy,Dx`, and EXT), and Gate 6 executes the register-direct shifts/rotates, dynamic `Dn,Dn` bit ops, `Scc Dn` and `TAS Dn`; all other decoded instructions remain inert. | Add the memory-referencing MOVE/MOVEA, ALU, shift, bit, Scc and TAS forms, the static bit-number BTST/BCHG/BCLR/BSET, the multi-cycle MULU/MULS/DIVU/DIVS, and the remaining movement and program-control sequencers. | Per-gate directed tests pass; a 68000 functional test program runs clean. |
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

### In-Progress Gates

- Gate 3: effective-address unit. `hdl/mot_68000_ea_unit.sv` computes the
  effective address / operand classification for all 14 addressing modes
  from already-fetched extension words. The checked-in Icarus regression
  `hvl/mot_68000_ea_tb.sv` covers all 14 modes, extension-word counts,
  size-qualified auto-index adjustments, indexed word/long behavior, and
  the reserved/68020-only illegal encodings. Still needed: fetch-sequencer
  wiring that supplies extension words and applies pre-decrement/post-
  increment adjustments (Gate 9).
- Gate 4: data-movement instructions. `hdl/mot_68000_movem_unit.sv`
  decodes the MOVEM register-list mask's datasheet-defined,
  mode-dependent bit-to-register ordering (including the predecrement
  reversal); `hdl/mot_68000_move_unit.sv` computes MOVE/MOVEA/MOVEQ CCR
  flags and the SWAP transform. The top-level executes every Gate 4 form that
  needs no memory cycle or extension word at the following one-shot fetch
  boundary: `MOVEQ #<data>,Dn`, register-direct `SWAP Dn`, register-direct
  `MOVE`/`MOVEA` (Dn/An source to Dn/An destination), all three `EXG` forms,
  the Dn-direct `MOVE SR,Dn`, `MOVE Dn,CCR`, `MOVE Dn,SR` and
  `MOVE An,USP`/`MOVE USP,An` encodings, plus `LEA <ea>,An` for valid memory
  effective-address forms that need no data bus cycle. `EXG` exchanges its pair
  in one cycle through the register file's second write port; `LEA` writes the
  EA unit's computed address to An without touching CCR; the privileged forms
  are suppressed outside supervisor state (the privilege-violation trap itself
  arrives with the exception unit in Gate 11). All of the above are verified by
  `hvl/mot_68000_tb.sv`. Still needed: the memory-referencing MOVE/MOVEA forms
  plus MOVEP/PEA/LINK/UNLK execution, which all require the control unit/
  sequencer to drive the EA, MOVEM, and MOVE units and supply extension words.
- Gate 5: integer arithmetic. `hdl/mot_68000_alu.sv` implements
  ADD/SUB/CMP/ADDX/SUBX/AND/OR/EOR/NOT/NEG/NEGX/CLR/TST with full
  size-qualified N/Z/V/C/X, verified against 21 hand-computed directed
  cases with an Icarus Verilog testbench (not yet checked in). The top level
  now retires the register-direct forms at the fetch boundary: ADD/SUB/AND/OR/CMP
  in their `<ea>,Dn` direction, EOR in its only direction (`Dn,<ea>`), the
  single-operand NOT/NEG/CLR/TST on a data register, ADDQ/SUBQ on either a
  data or an address register, ADDA/SUBA/CMPA with a register-direct source,
  the ADDX/SUBX `Dy,Dx` register form, NEGX Dn, and EXT.W/EXT.L.
  A single `ALU_CONTROL` block routes operands
  (destination on `i_a`, source on `i_b`) and raises `w_alu_writes_reg`,
  `w_alu_affects_x` and `w_alu_sticky_z`, so CMP/CMPA and TST post flags without a
  writeback, CMP/TST/AND/OR/EOR/NOT/CLR/EXT preserve X while ADD/SUB/NEG/ADDX/SUBX/NEGX
  latch it, and ADDX/SUBX/NEGX apply the datasheet's conditional-Z rule (`Z & o_z`)
  so a zero result leaves an already-clear Z clear. EXT reuses the ALU's TST path,
  which reports N/Z for the pre-extended value at the destination size. The
  ADDQ/SUBQ address-register forms use the whole An regardless of the encoded size
  and leave the CCR alone; ADDA/SUBA do the same and sign-extend the source in their
  word forms, while CMPA posts flags but never writes An. Still needed:
  MULU/MULS/DIVU/DIVS (which need a
  multi-cycle sequencer, not a single-cycle combinational datapath), the
  memory-referencing forms of the above (including the `-(Ay),-(Ax)` ADDX/SUBX
  form selected by the R/M bit), and EXTB.L, which is 68020-only.
- Gate 6: logic, shift/rotate, and bit instructions. `hdl/mot_68000_shift_unit.sv`
  implements ASL/ASR/LSL/LSR/ROL/ROR/ROXL/ROXR with full size-qualified
  N/Z/V/C/X, verified against 17 hand-computed directed cases (including
  the ASL overflow, zero-count, and count-at/past-operand-width edge
  cases) with an Icarus Verilog testbench (not yet checked in). AND/OR/EOR/
  NOT already exist in `mot_68000_alu.sv` from Gate 5.
  `hdl/mot_68000_bit_unit.sv` implements BTST/BCHG/BCLR/BSET (with the
  datasheet's modulo-32-vs-modulo-8 bit-number reduction) and TAS,
  verified against 8 hand-computed directed cases. The top level retires the
  register-direct forms of all of these: the shift/rotate register form with
  either an immediate 1-8 count or a Dn-sourced 0-63 count, the dynamic
  `Dn,Dn` bit ops, `Scc Dn`, and `TAS Dn`. Rotates leave X alone, and so does a
  zero shift count, which is the one case where X does not track C; only the
  Dn-sourced count can reach zero. The bit ops post Z alone and leave N/V/C/X
  untouched, while TAS posts N/Z for the byte as it was read, before setting the
  high bit. Still needed: the memory forms of the shifts, bit ops, Scc and TAS,
  which need the control unit to sequence their read-modify-write, and the
  static (immediate bit number) BTST/BCHG/BCLR/BSET forms, which need an
  extension word.
- Gate 7: program control. `hdl/mot_68000_condition_unit.sv` evaluates
  all 16 condition codes, wired directly to the decoder's `o_cond` and
  the live status register outputs (a real connection, not tied off).
  Verified against all 16 conditions across five flag combinations (36
  cases) with an Icarus Verilog testbench. `hdl/mot_68000_branch_unit.sv`
  computes Bcc/BRA/BSR/DBcc branch targets (byte or word-extension
  displacement) from the live PC, verified against 5 hand-computed
  directed cases. Still needed: JMP/JSR/RTS/RTR (JMP/JSR reuse the
  Gate 3 EA unit directly; RTS/RTR need the stack pop, which needs the
  bus) and the control unit to sequence every Gate 7 instruction (DBcc
  additionally needs the ALU's decrement and the condition unit's NE
  evaluation of its own loop-continuation test).

### Completed Gates

- Gate 0: external interface and top-level skeleton (`hdl/mot_68000.sv`,
  lint-clean under `verilator -Wall`, outputs in post-reset idle state).
  **Complete.**
- Gate 1: architectural state (`hdl/mot_68000_register_file.sv`,
  `hdl/mot_68000_program_counter.sv`, `hdl/mot_68000_status_register.sv`,
  instantiated from `hdl/mot_68000.sv` with write ports tied off pending the
  control unit; lint-clean under `verilator -Wall`). **Complete.**
- Gate 2: fetch/decode front end (`hdl/mot_68000_instruction_register.sv`,
  `hdl/mot_68000_decoder.sv`). The full opcode map is decoded: MOVE/MOVEA/
  MOVEQ (lines 1-3, 7); Bcc/BSR/BRA (line 6); Bit Manipulation/MOVEP/
  Immediate (line 0); ADDQ/SUBQ/Scc/DBcc (line 5); OR/DIVU/DIVS/SBCD
  (line 8); SUB/SUBA/SUBX (line 9); AND/MULU/MULS/ABCD/EXG (line C);
  ADD/ADDA/ADDX (line D); CMP/CMPA/EOR/CMPM (line B); ASx/LSx/ROXx/ROx
  (line E); Miscellaneous (line 4); and Lines A/F flagged illegal.
  Confirmed by an exhaustive sweep of all 65,536 opcodes: every one
  decodes to exactly one recognized instruction or is flagged illegal,
  zero unclassified, zero overlaps. **Complete.**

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
size behaviour, and extension-word decoding. **In progress:**
`hdl/mot_68000_ea_unit.sv` computes the effective address (or register-
direct/immediate classification), the pre-decrement/post-increment byte-
count adjustment, and the extension-word count for all 14 modes, taking
already-fetched extension words as input; it does not perform bus cycles or
apply the register adjustment itself. Verified against 17 hand-computed
directed cases with an Icarus Verilog testbench (not yet checked in -- no
`hvl/` baseline lands until Gate 10).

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
branch ranges, subroutine call/return, and DBcc termination. **In
progress:** `hdl/mot_68000_condition_unit.sv` implements the shared
16-condition evaluator, wired directly to the decoder's `o_cond` and the
live status register outputs (a real, non-tied-off connection -- the
CCR bits simply stay at their reset value until a real instruction
writes them). Verified against all 16 conditions across five
representative flag combinations (36 cases) with an Icarus Verilog
testbench (not yet checked in). `hdl/mot_68000_branch_unit.sv` computes
the Bcc/BRA/BSR/DBcc target address from the live PC and either the
operation word's low byte or a 16-bit extension-word displacement (DBcc
always uses the word form), verified against 5 hand-computed directed
cases with an Icarus Verilog testbench (not yet checked in). The top-level
smoke now executes byte- and word-displacement `BRA`, taken/not-taken `Bcc`,
`DBcc`, and `JMP` through already-computed control effective addresses, latching
each redirect for the PC's delayed fetch-pulse writeback. DBcc coverage includes
false-condition decrement/branch, decrement-to-`0xffff` fallthrough, and
true-condition no-decrement fallthrough. `BSR`, `JSR`, and RTS/RTR (which need
stack traffic) remain unimplemented.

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
| 2026-08-31 | — | Gate 2 | Extended the decoder to fully resolve line 4 (Miscellaneous), the last opcode line: NEGX/CLR/NEG/NOT/TST with their reserved-size-11 MOVE-from/to-SR/CCR and TAS companions (plus the explicit ILLEGAL opcode $4AFC carved out of TAS's one unreachable EA); NBCD/SWAP/PEA/BKPT/EXT/EXTB/MOVEM sharing the reg9=4/6 opmode space through the same EA-based carve-out pattern as line C's ABCD/EXG; CHK.W and LEA sharing the opcode[8]=1 opmode=110/111 space across every reg9 value, with EXTB carved out of what would otherwise be "LEA A4,A4"; and the reg9=7 TRAP/LINK/UNLK/MOVE-USP/RESET/NOP/STOP/RTE/RTS/TRAPV/RTR/JSR/JMP cluster, decoded from the low byte. The 68020+-only CHK.L, MOVE-from-CCR, BKPT, RTD, MOVEC encodings, an entirely unclaimed low-byte range ($00-$3F) within the reg9=7 cluster, and a few other genuinely unclaimed slots are flagged illegal. Verified against 40+ hand-computed opcodes with an Icarus Verilog testbench, and by an exhaustive sweep of all 65,536 possible opcodes across the whole decoder: every one decodes to exactly one recognized instruction or is flagged illegal, with zero unclassified encodings and zero overlaps. **Gate 2 (fetch/decode) is now complete.** |
| 2026-09-01 | — | Gate 3 | Added `hdl/mot_68000_ea_unit.sv`, a combinational effective-address generator covering all 14 addressing modes: register-direct/immediate classification, memory effective-address computation (indirect, pre-dec/post-inc, displacement, brief-format indexed, absolute short/long, PC-relative displacement/indexed, immediate), the pre-decrement/post-increment byte-count adjustment, and the extension-word count each mode consumes. The 68020-only full-format extension word and scaled index are flagged illegal, as are the three reserved mode-111 sub-registers. Instantiated from `hdl/mot_68000.sv` with its extension-word inputs tied off and per-instruction size tied to word, both pending the control unit and fetch sequencer. Verilator `--lint-only -Wall` clean on both the module and the full top-level. Verified against 17 hand-computed directed cases with an Icarus Verilog testbench (not yet checked in), which caught and fixed a bug where the indexed modes' index register ignored the brief extension word's word/long bit and always used the full 32-bit register value instead of sign-extending the low word. Gate 3 remains in progress until a checked-in regression harness lands with Gate 10.
| 2026-09-01 | — | Gate 4 | Added `hdl/mot_68000_movem_unit.sv`, a combinational MOVEM register-list mask decoder: given the 16-bit mask extension word and a sequencer-driven step index (0-15), reports whether that mask bit is set and which architectural register it names, implementing the datasheet's mode-dependent bit-to-register mapping (D0-D7/A0-A7 in ascending order for every mode except predecrement, where both the mapping and transfer order reverse to A7-A0/D7-D0). Instantiated from `hdl/mot_68000.sv` with the mask and step tied off pending the fetch sequencer and `i_predec` wired from the EA unit's `o_predec`. Verilator `--lint-only -Wall` clean. Verified against the full D0-A7 mask in both orderings plus a sparse-mask case with an Icarus Verilog testbench (not yet checked in). Gate 4 (data movement) is now in progress; MOVE/MOVEA/MOVEQ/MOVEP/LEA/PEA/EXG/SWAP/LINK/UNLK execution still needs the control unit/sequencer.
| 2026-09-01 | — | Gate 4 | Added `hdl/mot_68000_move_unit.sv`, a combinational MOVE/MOVEA/MOVEQ CCR generator and SWAP transform: size-qualified N/Z with V/C always cleared (X unaffected). Instantiated from `hdl/mot_68000.sv` with tied-off inputs pending the ALU-side source mux. Verilator `--lint-only -Wall` clean. Verified against byte/word/long sign/zero boundary cases and the SWAP halves-exchange with an Icarus Verilog testbench (not yet checked in).
| 2026-09-01 | — | Gate 5 | Added `hdl/mot_68000_alu.sv`, a size-qualified (byte/word/long) integer ALU: ADD, SUB, CMP, ADDX, SUBX, AND, OR, EOR, NOT, NEG, NEGX, CLR, and TST with full N/Z/V/C/X computation. Widens size-masked operands by one bit and extracts the carry/borrow-out and result at the size-correct bit position (not a fixed 32-bit position) so a subtraction's borrow does not sign-extend into the unused upper bits -- an early version of this module got that wrong and was caught by the directed testbench. ADDX/SUBX/NEGX report their own zero result rather than the datasheet's "cleared if nonzero, unchanged if zero" rule, which callers must apply by ANDing with the previously latched Z. Instantiated from `hdl/mot_68000.sv` with tied-off inputs pending the control unit's operand mux. Verilator `--lint-only -Wall` clean on the module and the full top-level. Verified against 21 hand-computed directed cases spanning every operation, all three sizes, and byte/word/long overflow and carry/borrow boundary conditions with an Icarus Verilog testbench (not yet checked in). Gate 5 (integer arithmetic) is now in progress; MULU/MULS/DIVU/DIVS remain unimplemented (multi-cycle, need the control unit/sequencer), as does the control unit itself.
| 2026-09-01 | — | Gate 6 | Added `hdl/mot_68000_shift_unit.sv`, a size-qualified (byte/word/long) shift/rotate datapath: ASL/ASR, LSL/LSR, ROL/ROR, and ROXL/ROXR for any register-form count (0-63) or the memory form's fixed count of 1, with full N/Z/V/C/X. Built from Verilog's native variable-amount shift operators rather than a bit-serial loop: ASL overflow is detected by re-shifting the signed operand right by a computed amount and comparing against an all-sign-bit value (true iff any bit shifted through the sign position differed from the original sign) rather than inspecting every intermediate shift step, and ROXL/ROXR are modeled as a circular rotate of `{X, data}` one bit wider than the operand, which reproduces the datasheet's zero-count behaviour (X unaffected, C=X, data unchanged) without a special case. Instantiated from `hdl/mot_68000.sv` with tied-off inputs pending the control unit's operand/count mux. Verilator `--lint-only -Wall` clean on the module and the full top-level. Verified against 17 hand-computed directed cases covering all eight operations plus overflow, zero-count, and count-at/past-operand-width edge cases with an Icarus Verilog testbench (not yet checked in), which caught and fixed a bug where ASR's result was sign-extended into the unused upper bits instead of zero-extended like every other operation. Gate 6 (logic/shift/bit) is now in progress; AND/OR/EOR/NOT already existed from Gate 5's ALU. BTST/BSET/BCLR/BCHG, Scc, and TAS remain unimplemented.
| 2026-09-01 | — | Gate 6 | Added `hdl/mot_68000_bit_unit.sv`, a combinational bit-manipulation datapath for BTST/BCHG/BCLR/BSET and TAS: bit number is reduced modulo 32 against a data-register-direct destination or modulo 8 against a byte memory destination per the datasheet, Z is set from the tested bit's original value for the four bit-test/modify ops, and TAS evaluates N/Z from the whole original byte before unconditionally setting bit 7. Instantiated from `hdl/mot_68000.sv` with tied-off inputs pending the control unit's bit-number/destination-kind mux. Verilator `--lint-only -Wall` clean on the module and the full top-level. Verified against 8 hand-computed directed cases (including the modulo-8 reduction and both TAS branches) with an Icarus Verilog testbench (not yet checked in). Every leaf datapath Gate 6 needs now exists (Scc reuses the condition unit added alongside this); only the control unit to sequence the instructions remains.
| 2026-09-01 | — | Gate 7 | Added `hdl/mot_68000_condition_unit.sv`, a combinational evaluator for all 16 condition codes (T, F, HI, LS, CC, CS, NE, EQ, VC, VS, PL, MI, GE, LT, GT, LE) shared by Bcc, DBcc, and Scc. Instantiated from `hdl/mot_68000.sv` wired directly to the decoder's `o_cond` and the live status register's N/Z/V/C outputs -- a real connection rather than a tie-off, since the condition logic is genuinely correct today even though the CCR bits it reads stay at their reset value until a real instruction writes them. Verilator `--lint-only -Wall` clean on the module and the full top-level. Verified against all 16 conditions across five representative flag combinations (36 cases) with an Icarus Verilog testbench (not yet checked in). Gate 7 (program control) is now in progress; Bcc/BRA/BSR/JMP/JSR/RTS/RTR/DBcc branch-target computation and the control unit to sequence them remain unimplemented.
| 2026-09-01 | — | Gate 7 | Added `hdl/mot_68000_branch_unit.sv`, a combinational branch-target generator for Bcc/BRA/BSR (the operation word's low-byte displacement, or a 16-bit extension-word displacement when that byte is exactly 0 -- the 68020-only 32-bit form, selected there by 0xFF, is not implemented) and DBcc (always a 16-bit extension-word displacement). Instantiated from `hdl/mot_68000.sv` with `i_base_pc` wired to the live PC (a real connection, not tied off) and the extension-word input tied off pending the fetch sequencer. Verilator `--lint-only -Wall` clean on the module and the full top-level. Verified against forward/backward byte displacements, both signs of the word-form displacement, and DBcc's always-word behavior (5 cases) with an Icarus Verilog testbench (not yet checked in). JMP/JSR (which reuse the Gate 3 EA unit), RTS/RTR (which need the bus), and the control unit to sequence every Gate 7 instruction remain unimplemented.
