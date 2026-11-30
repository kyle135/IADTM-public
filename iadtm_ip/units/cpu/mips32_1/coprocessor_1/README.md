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
(`.S`) arithmetic, compare, conversion and move instructions. Double precision and full
IEEE 754 rounding are not implemented yet (section 10).

## 2. Current RTL Status

Implemented in [`hdl/coprocessor_1.sv`](hdl/coprocessor_1.sv):

1. 32 FPRs, each with a low lane (MTC1/MFC1, arithmetic results) and a high lane
   (MTHC1/MFHC1); MFC1/MFHC1 reads are combinational
2. FIR (control register 0, read-only `0x0000_2600`) and FCSR (31) through CFC1/CTC1;
   other control registers read 0 and ignore writes
3. `ADD.S`, `SUB.S`, `MUL.S`, `DIV.S` (the `floating_point` unit), `SQRT.S`
   (`fp_sqrt`) and `CVT.W.S`/`CVT.S.W` (`fp_convert`), held in EX for `FPU_LATENCY` = 25
   cycles: `cp1_ready` drops and `cp1_hold` stalls the core, and the result and FCSR
   Cause/Flags are written once, in the last cycle
4. `ABS.S`, `NEG.S` and `MOV.S` in one cycle
5. `C.cond.S` sets or clears `FCC[cc]` (all 16 conditions); `cp1_fcc` feeds `BC1T`/`BC1F`
6. `cp1_fp_except`: an exception whose FCSR Enable bit is set; the core raises it as FPE
7. `cp1_usable` is always 1 here: the core itself raises Coprocessor Unusable from
   Status.CU1 (`BUG-055`), and `FPU_ENABLE = 0` in `mips32_1` removes CP1 altogether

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
writes the whole register. An arithmetic instruction sets Cause to its V, Z, O and U
results and ORs them into Flags; E and I are never set. `C.cond.S` sets or clears its
FCC bit. RM selects the rounding of `ADD.S`, `SUB.S`, `MUL.S` and `DIV.S`, which are
correctly rounded with denormal operands and results; `SQRT.S`, `CVT.S.W` and
`CVT.W.S` still round toward zero whatever RM holds (`BUG-066`).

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
(`FPU_CVT`) checks results, rounding toward zero, saturation, FCSR and hold cycles.

### Stage D (expanded IEEE behavior)

1. DIV.S (done), SQRT.S (done)
2. guard/round/sticky rounding under FCSR.RM and denormals: done for ADD/SUB/MUL/DIV
   in `floating_point`; SQRT.S, CVT.S.W and CVT.W.S still round toward zero (`BUG-066`)
3. the E (unimplemented) and I (inexact) Cause bits
4. double precision (`.D` formats on even/odd FPR pairs)

## 6. CP1-CP0 Interaction Model

CP1 exports one signal, `cp1_fp_except`: the instruction's V, Z, O or U result with its
FCSR Enable bit set. `mips32_1` raises it as the FPE exception (`exc_fpe`), and CP0 sets
`Cause.ExcCode` and EPC as for any other exception. Coprocessor Unusable comes from the
core's own Status.CU1 check, not from CP1.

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
5. cp1_usable gating behavior once implemented

### 9.2 Randomized Tests

1. random MFC1/MTC1 sequences with scoreboard mirror model
2. constrained random addressing including boundary registers F0/F31
3. mixed integer and CP1 transfer instruction streams

### 9.3 FPU Math Tests Still to Add (`BUG-066`)

1. golden-model compare versus software IEEE reference
2. NaN/Inf/zero sign corner cases
3. exception flag transitions and sticky semantics

## 10. Known Gaps

1. `SQRT.S`, `CVT.S.W` and `CVT.W.S` round toward zero whatever FCSR.RM holds
   (`BUG-066`; `ADD.S`, `SUB.S`, `MUL.S` and `DIV.S` are correctly rounded in RM)
2. the E and I Cause/Flags bits are never set
3. no double precision: no `.D` formats; MTHC1/MFHC1 move the high lane only

## 11. Implementation Roadmap

1. FCSR.RM rounding for SQRT.S and the conversions (`BUG-066`; the arithmetic's
   reference model and vectors are in `math/floating_point/tools/`)
2. Inexact and unimplemented-operation flags
3. Double-precision register pair policy and `.D` operations, with tests

## 12. Mental Model

CP1 is not just a storage block; it is a three-layer subsystem:

1. state layer (FPR/FCSR)
2. arithmetic layer (FPU datapath)
3. architecture layer (instruction semantics, traps, exception contract)

The state and architecture layers are in place; the arithmetic layer needs IEEE rounding
and double precision (sections 10 and 11).
