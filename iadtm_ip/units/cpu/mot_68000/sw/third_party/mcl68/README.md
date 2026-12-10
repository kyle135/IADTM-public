# MCL68 opcode test (third party)

`MC68000_test_all_opcodes.X68` is Ted Fried's (MicroCore Labs) self-checking 68000
test program: it exercises "each opcode, addressing mode, and flag, going into a
hard loop upon failure". MIT licence, © 2020 Ted Fried (see `LICENSE`, copied from the
source header).

| File | What it is |
| --- | --- |
| `MC68000_test_all_opcodes.X68` | Easy68K assembly source |
| `MC68000_test_all_opcodes.S68` | The image, as assembled by EASy68K v5.16.01 (the one we run) |
| `MC68000_test_all_opcodes.L68` | EASy68K listing: maps a failure address back to its source line |
| `LICENSE` | The MIT licence, from the source header |
| `errata.txt` | Checks that encode EASy68K rather than the 68000, and the values used instead (ours) |
| `bcd_models.py` | Reproduces MCL68's BCD constants with EASy68K's arithmetic, and computes the BCD errata (ours) |

Source: <https://github.com/MicroCoreLabs/Projects/tree/59e8c7e7032b0a3c03972d855f60783dccb321f0/MCL68/MC68000_Test_Code>
(commit `59e8c7e7`, 2023-10-26), downloaded unmodified. SHA-256:

```
51a7d164b7ac8d6857582074b98bce44c261d35b4cee62e16da0c7cab57c4b24  MC68000_test_all_opcodes.X68
437e90a3507287834aa02384b603a421cc02ee94a0910da229aec543472d283e  MC68000_test_all_opcodes.S68
3b8ead4ba1c9fbd9117367cda9295a9b5a105a7519dfae513bc244244bc972a1  MC68000_test_all_opcodes.L68
```

The S-record is used as published rather than reassembled: vasm's Motorola syntax
differs from Easy68K's (spaces around commas, `*` comments after operands,
`SIMHALT`). Its bytes match the listing's, and the listing's text matches the
source line for line.

## How it runs

`run_regression.py` runs it as `mcl68`, after the directed and functional tests
(`--mcl68-only` runs just this).

The program:
- Vectors are at 0, the supervisor stack starts at `$3F0` and the tests at `$400`.
  Test data goes to low memory, `$10100` and `$F0100`.
- It passes by reaching `ALL_DONE: bra ALL_DONE` at `$F000`.
- A failed check branches to itself (`bne *` or `XXX_FAIL: bra XXX_FAIL`).
- CHK and TRAPV have handlers at `$F010`/`$F020`. Every other vector points at an
  unmapped or odd address, so an unexpected exception never returns and the run
  fails (a bus-error loop ending in a double bus fault, or the cycle budget).

The program bench (`hvl/mot_68000_program_tb.sv`) is set up for it with plusargs:
- `+RAM_TOP=1000000`: all 16 MB mapped; the bench holds 1 MB, mirrored.
- `+ROM_TOP=0`: no read-only window, since the stack is below `$400`.
- `+PASS_PC=F000`: pass on the fetch from `ALL_DONE`.
- `+MAX_CYCLES=100000000`: the run is about 50 million bus states.

The bench fails the run at once on a taken branch to itself. `run_regression.py`
then names the source line and label from the listing, for example
`$001896 (line 1757, after op_MOVEP): bne *`. For triage, `+STUCK_CONTINUE` turns
each such branch into NOPs, carries on, and fails at the end with the count, so
one run lists every failing check.

It runs on a Verilator build of the bench (about 25 s), like the rest of the
regression. When Icarus 11 still ran it, it passed too, with a bus-state count one
away from Verilator's (reset alignment), but took about half an hour, and two triage
runs with `+STUCK_CONTINUE`, which rewrites the bench's memory mid-run, crashed with
an internal `vvp` assertion.

## Errata

`errata.txt` lists 18 words of the image that `run_regression.py` changes after
loading it. Every entry is a check whose expected value encodes the EASy68K
simulator rather than the MC68000. The source and S-record stay unmodified, and a
word that doesn't hold the listed old value stops the run.

- **SR reserved bits (8 checks).** MOVE from SR expects reserved bits back; the
  68000 reads them as 0.
- **Invalid-BCD arithmetic (8 ABCD/SBCD checks, 8 words).** The loops run over
  bytes that aren't valid BCD, where results are undefined. `bcd_models.py` shows
  that EASy68K's arithmetic reproduces all 16 of MCL68's BCD constants. The
  replacement values come from its independent model of the 68000's datapath
  (binary add or subtract, corrected by 6 per digit that carried or borrowed), which
  the core follows and the SingleStepTests vectors confirm. With it the SBCD sums
  agree with MCL68; the ABCD sums and the four carry counts don't. (Until
  2026-12-10 the core and these values followed Musashi's algorithm: 12 checks.)
- **Divide overflow flags (2 checks).** The DIVU and DIVS loops sum N and Z over
  hundreds of overflowing divides, where both are undefined. EASy68K clears them;
  the 68000 sets N and clears Z (MAME's 68000 and the SingleStepTests vectors), as
  the core does.

## What it found

Two core bugs, both fixed, each with a directed test in `tests/`:
- **MOVE with a PC-relative source:** when the destination has extension words,
  the source's base was the instruction's last word instead of its own extension
  word (`move_mem.s`, `$0911`).
- **ROL/ROR by a register count of zero:** C should be cleared. With a nonzero
  multiple of the size, C came from the wrong end of the operand (`shift.s`,
  `$040c`).
