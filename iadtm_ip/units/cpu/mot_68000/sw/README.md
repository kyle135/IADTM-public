# mot_68000 Software Tree

Self-checking 68000 test programs for the `mot_68000` core (Gate 10's regression
floor). Each program is assembled with vasm and run on
`hvl/mot_68000_program_tb.sv` until it reaches its pass or fail point.

## Running

From the unit directory, the whole suite on Verilator (every unit bench, the EA bench,
this software regression, Gates 12 and 13, and `mot_68000_tb`):

```bash
make regression
```

From this directory:

```bash
make tools          # optional: rebuild vasm from source into tools/
make regression     # every directed test, the functional test three ways, and MCL68
make directed       # directed tests only
make functional     # functional test only
python3 run_regression.py alu shift      # chosen directed tests
python3 run_regression.py --trace exc    # print every retired instruction
python3 run_regression.py --mcl68-only   # the third-party MCL68 test only
```

`--design` runs the suite on another mot_68000 (Gate 11's sv2v output or a
synthesized netlist) in place of `hdl/*.sv`, with the bench's peeks into the RTL
hierarchy compiled out (`PROGRAM_TB_NO_PEEK`). `--gate-level` also honours the
cells' `specify` delays and slows `i_clk` to 40 ns (`+CLK_HALF=20`). From the unit
directory, `make gate11_sim_sv2v` and `make gate11_sim_osu018` do this. MCL68 runs
with `--design` (on Verilator) but not at gate level.

## How a test works

A test body in `tests/` is assembled between `include/harness_head.inc` and
`include/harness_tail.inc`:

- The program signals its result with `TRAP #0` (pass) or `TRAP #1` (fail). The
  bench ends the run when it sees the CPU fetch vector 32 or 33, so it never needs to
  look inside the core to decide. A run that exhausts its cycle budget, or halts on a
  double bus fault, also fails.
- The check macros (`CHECK_L`, `CHECK_W`, `CHECK_A`, `CHECK_CCR`, `CHECK_SR`) compare a
  register, the CCR or the SR with a constant and execute `TRAP #1` on a mismatch.
  `TEST <id>` puts an id in D7; the bench prints D7 on failure, so the id points at the
  failing check.
- Every exception vector enters a common handler. An exception the test didn't ask
  for fails the run, with its vector number in D6. `EXPECT_EXC <vector>,<label>`
  announces one. The handler then marks it taken (`CHECK_TAKEN`) and either returns
  with RTE (label 0; only for exceptions that stack the next PC) or drops the frame
  and continues at the label.
- `LDI <value>,Dn` loads a 32-bit constant with `LEA (value).L,A6` then
  `MOVE.L A6,Dn` rather than MOVE #imm, so every check depends only on the
  earliest-verified instructions.
- Test bodies use D0-D3 and A0-A4. D4-D7 and A5-A6 belong to the harness, and every
  check macro changes the CCR, so a flag check must directly follow the instruction
  under test. `NO_EXC`/`CHECK_NOT_TAKEN` check that no exception happened.
- `SCRATCH` ($8000-$8FFF) is free RAM for tests. Tests must not read $80-$87 (the
  TRAP #0/#1 vectors): the bench would take that read for the result.

Memory in the bench is 128 KB of RAM from `$000000`, filled with `ILLEGAL` ($4AFC)
wherever the image doesn't reach, so a runaway program traps. Anything at or above
`$020000` answers /BERR (`+RAM_TOP` moves the limit; the bench holds 1 MB, mirrored
above that), and so does any write to `$000000`-`$006FFF` (`+ROM_TOP`): the vectors,
harness and test code are read-only. A stray write, or a write cycle an
instruction shouldn't make at all (BTST, CMP, TST), fails the run. Programs must
stay below `$7000`. Vectors are at `$000`, the handler at `$400`, and tests from
`$1000`.

The bench also has word-wide I/O registers at `$F00000` (`BENCH_IO` and the names
below are defined in `harness_head.inc`):

| Address | Name | Access | Use |
| --- | --- | --- | --- |
| `$F00000` | `IRQ0_DELAY` | W | Bus states from arming request 0 until it is raised |
| `$F00002` | `IRQ0_LEVEL` | W | Request 0's level, 1-7 (0 cancels it); writing it arms the request |
| `$F00004` | `IRQ1_DELAY` | W | The same for request 1 |
| `$F00006` | `IRQ1_LEVEL` | W | |
| `$F00008` | `RESET_LEN` | R | Bus states `/RESET` was low during the last RESET instruction |
| `$F0000A` | `RESET_COUNT` | R | RESET instruction pulses so far |
| `$F00010` | `MARK` | W | With `+MARKS=<file>`, logs the bus-state count at the start of the write cycle |
| `$F00012` | `IRQ_VECTOR` | W | 0 (after reset): `/VPA` answers an interrupt acknowledge, an autovector. Otherwise `/DTACK` answers it with this vector |

`/IPL` carries the higher of the raised levels. Interrupts are autovectored (vector
24 + level) unless `IRQ_VECTOR` says otherwise, and acknowledging a level withdraws the requests at that level. A bus
cycle while the CPU drives `/RESET` low fails the run.

## Tests

| File | Covers |
| --- | --- |
| `smoke.s` | The harness itself: constants, checks, an RTE-returning and a label-continuing exception |
| `move.s` | MOVEQ, register MOVE/MOVEA (B/W/L), SWAP, EXG, EXT, LEA in every control mode |
| `alu.s` | ADD/SUB/CMP/AND/OR/EOR/NOT/NEG/CLR/TST, ADDQ/SUBQ on Dn and An, ADDA/SUBA/CMPA, ADDX/SUBX/NEGX |
| `shift.s` | ASx/LSx/ROx/ROXx with immediate and register counts, including zero and modulo-64 counts, and ROL/ROR by zero and by multiples of the size |
| `bit.s` | BTST/BSET/BCLR/BCHG (dynamic and static), Scc, TAS |
| `branch.s` | All Bcc conditions taken and not taken, BRA, DBcc, JMP/JSR modes, BSR/RTS nesting |
| `sr.s` | MOVE to CCR/SR, MOVE from SR, ANDI/ORI/EORI to SR, MOVE USP, user mode, privilege violations |
| `exc.s` | TRAP #2-#15, TRAPV, CHK (all source forms), ILLEGAL and Line A/F, address errors (odd JMP target, CHK operand, branch target, return address), calls and returns on an odd USP, bus errors (with their frames), an address error with a trace owed or an interrupt pending, CHK with an illegal source, trace, traced traps (TRAP, TRAPV, CHK, divide by zero) |
| `alu_mem.s` | ALU family with An/#<data>/memory operands: <ea>,Dn, ADDA/SUBA/CMPA, Dn,<ea> read-modify-write, ADDI/SUBI/ANDI/ORI/EORI/CMPI (to 5 words), ADDQ/SUBQ, NEG/NEGX/NOT/CLR/TST on memory, ANDI/ORI/EORI to CCR, illegal EAs, address/bus errors, trace |
| `shift_bit_mem.s` | Memory shifts/rotates (word, by one) and BTST/BCHG/BCLR/BSET on memory and #<data> (static and dynamic, modulo 8), PC-relative BTST, static forms' EA words after the bit number, illegal EAs, address error |
| `sr_scc_mem.s` | MOVE to CCR/SR from memory and #<data>, MOVE from SR to memory, Scc and TAS on memory, user-mode privilege rules, illegal EAs, address errors |
| `stack_mem.s` | PEA, LINK/UNLK (including LINK A7), MOVEM to and from memory: control modes, -(An) reversed, (An)+, PC-relative, sign extension, An in its own list, empty mask, illegal EAs, address and bus errors |
| `muldiv.s` | MULU/MULS/DIVU/DIVS with Dn, #<data> and memory sources: products, {remainder, quotient}, signed truncation and remainder sign, overflow, divide by zero (vector 5, C cleared), flags |
| `prefetch.s` | Self-modifying code (Gate 14): after each kind of write, which of the next words the 68000 had already read and runs unchanged, and that a jump, a branch or MOVE to CCR reads them again |
| `quirk.s` | What the chip does that the manual leaves out or undefined: reads before writes, MOVEM's extra read, long write order, undefined BCD, divide and CHK flags, an expired DBcc's extra read (Gate 16; list in the unit README) |
| `movep.s` | MOVEP.W/.L to and from memory: even and odd addresses, negative displacements, the bytes in between untouched, Dx's upper word on .W loads, flags, A7 as the base, a bus error part-way through a store (long frame, bytes already written, recovery) |
| `stop_reset.s` | STOP: woken by a later interrupt (stacked PC and SR checked), a request already pending, a masked request that must not wake it, level 7 with a mask of 7, a trace owed by STOP, STOP into user mode; RESET: `/RESET` pulse length (248 bus states) and count, no state change; both privilege violations |
| `xy_bcd.s` | ABCD/SBCD `Dy,Dx` and `-(Ay),-(Ax)`, NBCD on Dn and memory, ADDX/SUBX `-(Ay),-(Ax)` (multi-precision, sticky Z, A7 byte step), CMPM `(Ay)+,(Ax)+` (string compare, Ax = Ay), address error |
| `move_mem.s` | MOVE/MOVEA with immediate and memory operands: every mode, byte lanes and long word order, (An)+/-(An) including A7's byte step and `MOVE (An)+,(An)+`, 3-5 word instructions, memory-to-memory copies, flags, address/bus errors, illegal forms, trace, a PC-relative source with destination extension words |

Every body runs on its own as a directed test. The functional test is all of them
in one program run to a single pass point. It runs three times: with zero-wait
memory, with two wait clocks on every cycle (`+WAITS=2`), and with another bus
master taking the bus every 300 bus states (`+ARB=300`).

The suite covers every 68000 instruction, each through its own directed tests.

## System programs (Gate 12)

`system/` holds two programs for `hdl/mot_68000_system.sv` (a ROM, RAM and I/O
system; see the unit README): `sys_smoke.s` and `sys_primes.s`, each with a `.expect`
file of the console text the bench checks and `sys_head.inc` (vectors, equates, the
common stubs). `make system` here assembles them into `out/sys_*.hex`; the unit's
`make gate12` runs them on `hvl/mot_68000_system_tb.sv` (`+ROM`, `+NAME`, `+EXPECT`,
`+MAX_CYCLES`, `+VERBOSE`).

## Cycle timing (Gate 13)

`cycle_table.py` is the datasheet model: every case is a body of assembly (one execution
of the instruction under test) and the clocks the MC68000 User's Manual gives for it.
`timing_regression.py` (the unit's `make gate13`) assembles the cases in batches, runs each
batch on the program bench with `+COMMITS=<file>` (every instruction's retire, with its
address) and reads one instruction's time as the gap between the third and the fourth of
four back-to-back copies. Branches and jumps land past a run of NOPs so that the destination
really has to be fetched.

```bash
python3 timing_regression.py                 # every case, exact match required
python3 timing_regression.py -k move.w -v    # cases whose name contains 'move.w', every result
python3 timing_regression.py --natural       # only fail on cases slower than the datasheet
python3 timing_regression.py --no-compile    # reuse out/timing/verilator/ptb
python3 timing_regression.py --list          # the cases and their clocks
```

`timing_known.txt` lists the cases that exceed the datasheet and by how much; a listed case
fails if its excess changes. Other bench options: `+BUSTRACE` prints every bus cycle as it
starts (the state count, function code, direction and address), and `+WAITS=<n>` adds wait
clocks to every cycle.

## Third-party test: MCL68

The regression also runs Ted Fried's MCL68 opcode test (MicroCore Labs, MIT
licence). It is a self-checking program exercising every opcode, addressing mode
and flag, kept as published under `third_party/mcl68/` (see its
[README](third_party/mcl68/README.md)). The published S-record is loaded with 23
documented errata: checks whose expected values are the EASy68K simulator's rather
than the 68000's (SR reserved bits, invalid-BCD arithmetic).

It runs to its pass point in about 50 million bus states, on a Verilator build of
the program bench (about 25 s). The bench options it uses are general:

| Plusarg | Use |
| --- | --- |
| `+RAM_TOP=<hex>` | End of RAM (default `20000`; `1000000` maps all 16 MB) |
| `+ROM_TOP=<hex>` | End of the read-only window (default `7000`; `0` for none) |
| `+PASS_PC=<hex>` | Pass when the CPU fetches from this address |
| `+STUCK_CONTINUE` | Triage: log every taken branch to itself, NOP it out, carry on |

A taken branch to itself (`Bcc.S *`, `Bcc.W *`) fails any run at once with its
address; a correct program can never leave one.

## Tools

vasm 2.0f (`vasmm68k_mot`, Motorola syntax) is not checked in. The flow runs it
through `bin/vasm`, which on first use builds it from the release archive into
`tools/vasm/` (`make tools`; needs `curl` and a C compiler). `bin/VASM_LICENSE.txt`
records the archive and vasm's licence, which permits non-commercial use and
redistributing only the unmodified archive. To rebuild, delete `tools/vasm/` and run
`make tools`; `run_regression.py --vasm <path>` selects an
assembler explicitly. `make tools` fetches the 2.0f source archive and warns if it
builds anything else.
Programs are assembled with `-Fbin -m68000 -no-opt`, so every instruction keeps the
exact encoding written in the source.

`bin/` also holds an unrelated 1989 NCSU 68000 assembler/simulator for DOS (see
`bin/README`), which this flow doesn't use.
