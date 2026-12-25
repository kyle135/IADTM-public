# Coprocessor 1 (CP1) Design Guide for mips32_1

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

## 1. Purpose

CP1 is the floating-point coprocessor subsystem in MIPS32. In a full implementation it provides:

1. floating-point register state (FPR bank)
2. floating-point arithmetic/control behavior
3. floating-point exception and condition-code state
4. architectural interface for COP1 transfer and compute instructions

In this project CP1 holds the FPR file and FCSR and executes the single-precision
(`.S`) arithmetic, compare, conversion and move instructions, rounded per IEEE 754.
In the R3000A mode it also executes the R3010's double-precision (`.D`) operations on
even/odd FPR pairs (section 2, item 9); the MIPS32 mode has no `.D` formats yet (section 10).

## 2. Current RTL Status

Implemented in [`hdl/coprocessor_1.sv`](hdl/coprocessor_1.sv):

1. 32 FPRs, each with a low lane (MTC1/MFC1, arithmetic results) and a high lane;
   MFC1/MFHC1 reads are combinational. `cp1_fr` (CP0 Status.FR) selects where
   MTHC1/MFHC1 go: FR = 1, the high lane of FPR[fs]; FR = 0 (reset), FPR[fs | 1], the
   odd register of an even/odd pair, with the high lanes unused
2. FIR (control register 0, read-only `0x0051_0000`: F64, W, S) and FCSR (31) through
   CFC1/CTC1; other control registers read 0 and ignore writes
3. `ADD.S`, `SUB.S`, `MUL.S`, `DIV.S` (the `floating_point` unit), `SQRT.S`
   (`fp_sqrt`) and `CVT.W.S`/`CVT.S.W` (`fp_convert`), held in EX for `FPU_LATENCY` = 25
   cycles: `cp1_ready` drops and `cp1_hold` stalls the core, and the result and FCSR
   Cause/Flags are written once, in the last cycle
4. `ROUND.W.S`, `TRUNC.W.S`, `CEIL.W.S` and `FLOOR.W.S` (`FP_RND_WS`): `fp_convert`'s
   CVT.W.S path rounded in the mode funct[1:0] names (nearest, zero, +inf, -inf), not
   FCSR.RM; held in EX like CVT.W.S, with the same Invalid and Inexact
5. `ABS.S`, `NEG.S` and `MOV.S` in one cycle, and the conditional moves (`FP_MOVC`):
   `MOVF.S`/`MOVT.S` write when FCC[cc] = tf, `MOVZ.S`/`MOVN.S` when the forwarded
   GPR[rt] (on `cp1_wdata`) is zero / non-zero; they never change FCSR. `ABS.S` and
   `NEG.S` write Cause: V for a signalling NaN (see NaNs below), else 0
6. `C.cond.S` sets or clears `FCC[cc]` (all 16 conditions); `cp1_fcc` feeds `BC1T`/`BC1F`.
   A signalling NaN operand, or any NaN in a signalling compare (cond bit 3), raises
   Invalid: Cause = V and Flags.V, or with Enable.V a trap that leaves FCC and Flags alone.
   Any other compare clears Cause
7. `cp1_fp_except`: an exception whose FCSR Enable bit is set (taken on the
   instruction's last EX cycle), or an FP operation this unit does not implement
   (Cause.E); the core raises it as FPE
8. `cp1_usable` is always 1 here: the core itself raises Coprocessor Unusable from
   Status.CU1 (`BUG-055`), and `FPU_ENABLE = 0` in `mips32_1` removes CP1 altogether

9. `R3000A = 1` (the core's R3000A mode with `FPU_ENABLE = 1`): the **R3010 FPA**.
   FCR0 reads `0x0000_0300` and CTC1 writes FCSR through the mask `0x0083_FFFF` (C,
   Cause, Enables, Flags, RM). What IEEE leaves to a default result the R3010 hands to
   software as E: a denormal operand (`fp_dnorm_a`/`_b`, for the operands an op reads as
   singles), a tiny result (`r3k_tiny`: the unit's underflow, which needs inexact, or a
   denormal result, which is an exact tiny one; U is never set), and an invalid operation
   with Enable.V clear. With Enable.V set an invalid operation traps V as before. ABS.S and
   NEG.S write Cause (E for a denormal, E or V for a signalling NaN, else 0) and keep
   FPR[fd] when they trap; MOV.S changes nothing. A compare the R3010 leaves to software
   (`r3k_cmp_e`) writes Cause = E and keeps C. `cp1_fpa_int` is the FPA's interrupt line,
   Cause.E or an enabled Cause bit, which the core puts on Int(3) = Cause.IP5. The core
   decodes only the R3010's encodings (MIPS II forms, MFHC1/MTHC1, BC1 with rt >= 2, and
   any functions the R3010 lacks, SQRT included, reach CP1 as `FP_UNIMP`). Checked by the PS1's `fpa`
   program on `make cpu_trace_fpa`, against `consoles/ps1/sw/tools/r3010_ref.py`.

   **Double precision** (2026-12-12): ADD, SUB, MUL, DIV, ABS, MOV, NEG, C.cond and
   CVT.W.D in D format, plus CVT.S.D, CVT.D.S and CVT.D.W. A double is the pair FPR[n]
   (low word) and FPR[n | 1] (high word: sign, exponent and the fraction's top 20 bits);
   an odd register number in a D operand or result is not an R3010 encoding and traps E.
   The decoder passes `cp1_fp_fmt_d` (the operands are doubles) and `cp1_fp_res_d` (the
   result is one). CP1 reads `{FPR[fs | 1], FPR[fs]}` and writes FPR[fd] and FPR[fd | 1]
   in the same cycle. The arithmetic is a second `floating_point`, built at `D = 64`
   (binary64), and `fp_convert_d` does the four cross-format conversions; both exist only
   when `R3000A = 1`, so the MIPS32 build is unchanged. The E rules are those of the
   single ops. For the conversions: CVT.D.S and CVT.D.W are exact, CVT.S.D rounds in
   FCSR.RM and can overflow or produce a tiny single (E), and a quiet NaN operand to
   CVT.S.D or CVT.D.S is E, since the R3010 converts no NaN between formats. Doubles move
   to and from memory as two LWC1/SWC1 words, because the R3010 is MIPS I and has no
   LDC1/SDC1. Checked by the PS1's `fpa_double` program, against the same reference
   model; the binary64 units are checked against the host's double arithmetic by
   `make host_check` in `math/floating_point`.
10. `R2010 = 1` (with `R3000A = 1`; the core's `FPA_R2010`): the **R2010 FPA** of the SGI
   4D/70. FCR0 reads `0x200`. The FPA remembers the pair and format of its latest
   arithmetic or conversion result, trapped or not, and a CVT.S.D or CVT.D.S that reads
   that pair in the other format is E. MOV, ABS, NEG and a trapped compare leave this latch;
   a completed compare clears it; it lapses while the pair holds another value. The rule is
   inferred from the 4D/70 PROM's FPU test
   ([analysis](../../../computer/sgi_iris_4d70/doc/prom_analysis.md#fpu-test)), not from a
   data sheet. A quiet NaN operand is E too, unless the operation is invalid (CVT.W, a
   signalling compare, a signalling NaN beside it) and Enable.V is set, which traps V; and
   MOV clears Cause. Documents lean this way without settling it
   ([table](../../../computer/sgi_iris_4d70/doc/prom_analysis.md#where-core-and-model-differed)).
   Checked by the core's `make verilator_r2010_check`.
11. `CMP_STAGE = 1` (either mode; the core's `FP_CMP_STAGE`): the operand classes, the
   compare results and the R2010 latch's match are registered, so C.cond, ABS and NEG are
   held in EX for a second clock. Results, FCSR and traps are the same.
12. `READ_STAGE = 1` (the core's `FP_CMP_STAGE` with `ADDRESS_PIPE`): MFC1, MFHC1 and SWC1
   read their FPR as they leave RD, into a register. If the instruction ahead of them writes
   the same pair on that edge, or if it writes CP0 Status and an MFHC1 follows, `cp1_rd_wait`
   asks for one clock more and the FPR is read again. ROUND, TRUNC, CEIL and FLOOR.W.S take their rounding mode
   from a register, inside their 25 clocks.

LWC1/SWC1 go through `data_memory`.

## 3. Architectural Context in mips32_1

```mermaid
flowchart LR
    RD[Decode/RD stage] -->|MTC1| CP1W[CP1 Write Path]
    CP1R[CP1 Read Path] -->|MFC1| WB[Writeback Mux]
    FPUOPS[Floating Op Decode] --> FPUEX[FPU Execute, held in EX]
    FPUEX --> FCSR[FCSR Cause/Flags/FCC update]
    FCSR --> EXC[cp1_fp_except to CP0 as FPE]
```

Interpretation:

1. MTC1 writes GPR data into CP1 register state
2. MFC1 reads CP1 register state back to GPR writeback
3. FP arithmetic runs in EX for `FPU_LATENCY` cycles, updates FCSR in its last cycle,
   and an enabled exception reaches CP0 as FPE

## 4. CP1 Register Model

### 4.1 FPR Bank

CP1 contains 32 architectural floating-point registers:

$$
\text{FPR}[0..31], \quad \text{width}=32
$$

For double-precision support, logical 64-bit values are represented as paired registers (implementation policy required):

1. even/odd pair policy (strict)
2. unrestricted pair policy (loose)

Recommendation: enforce even-indexed base register for 64-bit operations to match common MIPS toolchain assumptions.

### 4.2 FCSR

FCSR (control register 31) holds, from bit 31 down: FCC[7:1] (31-25), FS (24),
FCC[0] (23), Cause (17-12), Enable (11-7), Flags (6-2) and RM (1-0); the field
constants are in [`hdl/coprocessor_1_hdl_pkg.sv`](hdl/coprocessor_1_hdl_pkg.sv). CTC1
writes the whole register. An arithmetic instruction (`ADD.S` to `DIV.S`, `SQRT.S` and
the conversions) sets Cause to its V, Z, O, U and I results and ORs them into Flags.
`C.cond.S` sets or clears its FCC bit. RM selects the rounding of every arithmetic
instruction (`BUG-066`): `ADD.S`, `SUB.S`, `MUL.S` and `DIV.S` are correctly rounded with
denormal operands and results, `SQRT.S` is correctly rounded (a denormal operand
included), `CVT.W.S` rounds to an integer in RM and `CVT.S.W` rounds a word that needs
more than 24 bits. I (inexact) is set when the delivered result differs from the exact
one, overflow included, and never together with V.

NaNs are legacy MIPS, as FIR says (Has2008 = 0): fraction bit 22 set marks a signalling
NaN. `ADD.S` to `DIV.S` and `SQRT.S` give the default NaN `0x7FBFFFFF` and V for a
signalling NaN operand or an invalid operation (inf - inf, 0 * inf, 0/0, inf/inf, the root
of a negative number), and pass a quiet NaN operand through unchanged with no V (fs's
if both are quiet). The conversions to a word give V for any NaN. `ABS.S` and `NEG.S`
change only the sign of anything but a signalling NaN, quiet NaNs included, with no V;
a signalling NaN gives the default NaN and V (with Enable.V a trap, FPR[fd] and Flags
unchanged). This is the IEEE 754 rule and the R3010's (IDT 79R3081 manual, table 6.9).
`MOV.S` copies the bits and never signals. Until 2026-12-12 the arithmetic gave
`0xFFC00000` and V for every NaN operand, `SQRT.S` gave `0x7FC00000` and took bit 22
clear as signalling, compares never raised V, and `ABS.S`/`NEG.S` copied a signalling
NaN with its sign changed and left FCSR alone. `mips32_1_exception_tb` tests 30
(`FPU_CMP_NAN`) and 31 (`FPU_SIGN_NAN`) check the compares and `ABS.S`/`NEG.S`.

An S- or W-format funct this unit does not implement (CVT.D.S, RECIP, RSQRT, and every
W-format funct but CVT.S.W) is decoded as `FP_UNIMP`: Cause is set to E only, nothing else changes, and the instruction
traps (E has no Enable bit). Before `BUG-066` these executed as `ADD.S`.

When an instruction's Cause bit is enabled (Enable[4:0] = V, Z, O, U, I), it traps on its
last EX cycle: Cause is written, but Flags and FPR[fd] keep their values.

## 5. Instruction Taxonomy and Staged Enablement

### Stage A (done)

1. MFC1 (CP1 -> GPR)
2. MTC1 (GPR -> CP1)

### Stage B (done)

1. ADD.S
2. SUB.S
3. MUL.S
4. MOV.S
5. C.EQ.S / C.LT.S (sets FCC)

### Stage C (done)

1. CVT.S.W
2. CVT.W.S
3. CFC1 / CTC1 (FCSR transfer)

The conversions live in [`hdl/fp_convert.sv`](hdl/fp_convert.sv) (`u_fp_convert`)
and, like ADD/SUB/MUL/DIV/SQRT, are held in EX for `FPU_LATENCY` cycles (`BUG-060`,
2026-11-29): as one-cycle ops their path (negate, leading-one search, shift; about
58.6 ns on an EP4CGX75 -7) limited the GX75 CPU to 12.5 MHz. Board constraints give
paths through `u_fp_convert` the same multicycle allowance as `u_floating_point` and
`u_fp_sqrt`. MOV.S/NEG.S/ABS.S stay single-cycle. `mips32_1_exception_tb` test 24
(`FPU_CVT`) checks results in RM nearest and toward +inf, ties to even, saturation,
FCSR (Cause and Flags, I included) and hold cycles, and `SQRT.S` in both modes; test 25
(`FPU_UNIMP`) checks that `ROUND.W.S` traps with Cause.E, and test 26 (`FPU_TRAP`) that
an enabled Invalid traps after the latency with Flags and FPR[fd] unchanged.

### Stage D (expanded IEEE behavior)

1. DIV.S (done), SQRT.S (done)
2. guard/round/sticky rounding under FCSR.RM and denormals (done, `BUG-066`): ADD/SUB/
   MUL/DIV in `floating_point`, SQRT.S in `fp_sqrt`, CVT.S.W and CVT.W.S in `fp_convert`
3. the E (unimplemented) and I (inexact) Cause bits (done, `BUG-066`)
4. double precision (`.D` formats on even/odd FPR pairs): done in the R3000A mode

## 6. CP1-CP0 Interaction Model

CP1 exports one signal, `cp1_fp_except`: on an arithmetic instruction's last EX cycle,
a V, Z, O, U or I result whose FCSR Enable bit is set; or, on its only EX cycle, an
unimplemented operation (Cause.E, always enabled). `mips32_1` raises it as the FPE
exception (`exc_fpe`, ExcCode 15), and CP0 sets `Cause.ExcCode` and EPC (the FP
instruction) as for any other exception; the handler reads FCSR.Cause to see why.
Before `BUG-066` the check compared Cause[V:U] with the five Enable bits one place
apart (V met the Z enable, and so on) and fired on the first EX cycle, before the
multicycle result had settled. Coprocessor Unusable comes from the core's own
Status.CU1 check, not from CP1.

### 6.1 Multicore Topology and FP Context Switching (`cpu/fpu_integration`)

Decided 2026-12-05: **every core has its own CP1**. CP1 is never shared between
cores, so there is no FPU arbitration. `mips32_1x2` and `mips32_1x4` take a per-core
`FPU_ENABLE` mask (default all ones). A 0 bit builds that core with `FPU_ENABLE = 0`, so
its Config1.FP reads 0 and every CP1 encoding raises Coprocessor Unusable (CE = 1) for
software emulation.

FP context belongs to the thread, not the core. The hardware supports lazy switching:
the kernel clears Status.CU1 when it switches threads instead of saving the FPU; the
next thread's first CP1 instruction takes Coprocessor Unusable with Cause.CE = 1 and
EPC pointing at it. The handler then:

1. sets Status.CU1 (keeping EXL)
2. saves the previous owner's `$f0`-`$f31` with SWC1 and FCSR with CFC1 + SW
3. loads the new thread's FPRs with LWC1 and FCSR with LW + CTC1
4. returns with ERET, and the trapping instruction runs again on the restored state

The save set depends on Status.FR. With FR = 0 it is the 32 low lanes (SWC1/LWC1).
With FR = 1 the high lanes are architectural too, so a handler for FR = 1 threads also
saves them with MFHC1 + SW and restores them with LW + MTHC1. Status.FR is part of each
thread's CP0 state and must be restored before its FPRs. Verified by `mips32_1_exception_tb` test 27
(`FPU_CTXSW`) and `mips32_1x4`'s `make fpu_check` (four concurrent cores, each rounding
in its own FCSR.RM; a core built without CP1 traps).

## 7. Microarchitecture Blueprint

```mermaid
flowchart TB
    DEC[COP1 Decode] --> XBAR[CP1 Control Xbar]
    XBAR --> RF[FPR Register File]
    XBAR --> FCSR[FCSR Register]
    XBAR --> EXEC[FPU Execution Pipe]
    EXEC --> WBSEL[CP1 WB Select]
    FCSR --> EXOUTHK[Exception Output Hook]
    EXOUTHK --> CP0[CP0 Exception Unit]
```

Partitioning recommendation:

1. state storage plane: FPR + FCSR
2. operation plane: execution datapath
3. architectural plane: decode, hazard, exception contract

This keeps verification modular and easier to debug.

## 8. Completion Requirements (Academic Checklist)

### 8.1 Functional

1. deterministic read-after-write behavior for FPR accesses
2. FCSR reads/writes (if CFC1/CTC1 enabled)
3. floating compare updates FCC bits
4. exception flag/cause update policy is deterministic

### 8.2 Timing/Interface

1. define whether CP1 reads are 0-cycle or 1-cycle visible
2. define whether CP1 compute ops are single-cycle or pipelined
3. provide stall/ready signaling to integer pipeline when FP op latency > 1

### 8.3 Privilege/Traps

1. CP1 usable gating from Status.CU1 (via CP0 integration)
2. trap generation when COP1 instruction executes while unusable

## 9. Verification Plan

### 9.1 Directed Tests

1. MTC1 -> MFC1 same register equivalence
2. back-to-back writes, last write wins
3. cross-register isolation (write F2 does not affect F3)
4. reset clears FPR state (or matches documented reset policy)
5. Coprocessor Unusable without Status.CU1 or with `FPU_ENABLE = 0` (done: `mips32_1_exception_tb` T13-T23, `BUG-055`)

### 9.2 Randomized Tests

1. random MFC1/MTC1 sequences with scoreboard mirror model
2. constrained random addressing including boundary registers F0/F31
3. mixed integer and CP1 transfer instruction streams

### 9.3 FPU Math Checks (`BUG-066`)

1. The arithmetic units' benches compare reference vectors from
   `math/floating_point/tools/gen_fp_vectors.py` exactly: result and flags, inexact
   included, in all four rounding modes.
2. [`tools/fp_unary_model.py`](tools/fp_unary_model.py) models `fp_sqrt` and
   `fp_convert` bit for bit and checks them against exact references (rational
   arithmetic and integer square roots) in all four modes, and against numpy float32 in
   round to nearest: 200,000 cases per operation and 1,000,000 against numpy, no
   mismatches; seeded faults in the model (sticky, tie rule, range check, exponent
   parity) are caught.
3. Still to add: a unit bench for `coprocessor_1`'s FP path with vectors from that
   model (the UVM bench ties `cp1_fp_en` low); the core-level checks are in
   `mips32_1_exception_tb` tests 24-29.

## 10. Known Gaps

1. no double precision in the MIPS32 mode: no `.D` formats and no LDC1/SDC1; FIR.D reads
   0 (the R3000A mode has the R3010's `.D` operations, section 2, item 9)
2. the unimplemented S-format operations (RECIP, RSQRT, CVT.D.S) trap with Cause.E for
   software emulation
3. no FP unit bench drives `coprocessor_1`'s FP path directly (section 9.3)

## 11. Implementation Roadmap

1. A unit bench for the FP path with vectors from `tools/fp_unary_model.py` and
   `math/floating_point/tools/fp_model.py`
2. Double-precision register pair policy and `.D` operations, with tests. **Done
   2026-12-12 in the R3000A mode** (strict even/odd pairs, section 2, item 9); the
   MIPS32 mode's `.D`, LDC1/SDC1 and the FR = 1 register model remain
3. Keep CP1 through the 4KEc map: an extension of the 4KEc baseline, and the R3010 FPA's
   coprocessor 1 in the R3000A mode, where MFC1/CFC1 get a load delay slot and the MIPS32-only
   forms are turned off ([`../doc/MIPS32_1_4KEC_R3000A_MAP.md`](../doc/MIPS32_1_4KEC_R3000A_MAP.md) §2.5, §3.6).
   **Done 2026-12-12**, single and double precision (section 2, item 9)

## 12. Mental Model

CP1 is not just a storage block; it is a three-layer subsystem:

1. state layer (FPR/FCSR)
2. arithmetic layer (FPU datapath)
3. architecture layer (instruction semantics, traps, exception contract)

The state and architecture layers are in place; the arithmetic layer is IEEE 754 with
all four rounding modes, single precision in both modes and double precision in the
R3000A mode (sections 10 and 11).
