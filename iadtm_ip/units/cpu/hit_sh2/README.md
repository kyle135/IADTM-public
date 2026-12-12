# hit_sh2 — Hitachi SH-2 (SH7604)

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

The SH-2 is Hitachi's 32-bit RISC CPU with 16-bit instructions, delayed branches and a
32 × 32 → 64 multiply-accumulate unit. The SH7604 adds a 4 KB four-way cache (or 2 KB
cache and 2 KB RAM) and on-chip modules: DIVU, FRT, WDT, a two-channel DMAC, INTC, BSC,
SCI and UBC. The Sega Saturn has two, a master and a slave.

## Status

| | |
| --- | --- |
| **Maturity** | Saturn Gate 1 in progress (2026-12-12): the whole instruction set, delayed branches, exceptions, IRL and NMI interrupts; multi-cycle, no cache |
| **Verified** | `make sh2_trace` in [`consoles/ss`](../../consoles/ss/README.md): 257 of 257 programs match the reference interpreter `ss/sw/tools/sh2_ref.py`, trace for trace |
| **Used by** | [Sega Saturn](../../consoles/ss/README.md) (`FEAT-082`): the master boots on the `ss` top |
| **Next** | Gate 1: the five-stage pipeline and the manual's cycle counts; a Yaul program. Gate 2: the cache and the on-chip modules |

## Parameters

| Parameter | Meaning |
| --- | --- |
| `MASTER` | Reset as master (the MD5 pin). Not used yet |
| `SH1` | 1: the SH-1 instruction set. DMULS.L, DMULU.L, MUL.L, MAC.L, DT, BF/S, BT/S, BRAF and BSRF raise the illegal instruction exception (slot illegal in a delay slot), and MACH keeps 10 bits as the SH-1's does. For a low-level CD block later (Saturn decision D2) |

## How the Gate 1 core works

**One instruction at a time.** A sequencer (`r_state`) steps each instruction through
fetch, a one-clock execute, and then whatever bus cycles it needs:

```
 S_FETCH ──► S_EXEC ──┬──► next S_FETCH                    (ALU, branches, most)
                      ├──► S_RD ──► [S_POST] ──► S_FETCH   (loads; LDC.L; @Rm+)
                      ├──► S_WR ─────────────────► S_FETCH (stores; @-Rn)
                      ├──► S_RD ──► S_MAC2 ──► S_RD ──► S_FETCH          (MAC.W/L)
                      ├──► S_RD ──► S_RD ──► S_POST ──► S_FETCH          (RTE)
                      └──► S_EXC0 ──► S_EXC1 ──► S_EXC2 ──► S_EXC3 ──► S_FETCH
                           push SR    push PC    R15 -= 8   read vector
```

`S_EXEC` decodes and executes in one big `casez` over the opcode. Anything that needs
the bus sets up an access (address, size, data) and a *continuation* (`r_k`): what to
do when the data comes back. TAS.B and AND.B/OR.B/XOR.B `#imm,@(R0,GBR)` read and then
write; MAC reads both operands. `i_ce` paces the non-bus states. A bus state moves on at
`i_bus_ready`, whatever the clock enable.

**Fetch.** A fetch reads the whole longword at PC and keeps it (`r_fbuf`), so the
second instruction of each aligned pair needs no bus cycle. Any store empties the
buffer, so a program that writes its own next instruction still sees it. The real
SH7604 has a cache here; that arrives at Gate 2.

**Delayed branches.** A delayed branch (BRA, BSR, BRAF, BSRF, JMP, JSR, RTS, RTE, and
BT/S or BF/S when taken) retires with `r_slot` set and its target in `r_stgt`. The
next instruction is then executed as its slot, and retiring it jumps to the target.
In a slot:

- A branch, TRAPA or an undefined opcode raises slot illegal (vector 6). It pushes the
  branch's target (SH7604 HM 4.5.3).
- PC-relative addressing (MOV.W/MOV.L `@(disp,PC)`, MOVA) uses the target + 2 as its PC
  (PM 6.33, 6.36).

**Exceptions.**

- **Illegal instruction** (vector 4): pushes the instruction's own address.
- **TRAPA** pushes the next instruction's address.
- **Data address error** (a word access at an odd address, or a longword access not on
  a multiple of 4):
  - The access does not reach the bus. It reads 0, and a write does nothing.
  - The instruction still completes, register updates included, and the exception
    (vector 9) follows it. If the access was in a delayed branch or its slot, the
    exception follows the slot.
  - It pushes the next PC (the branch target after a slot). This is HM 4.3.2 and 4.6.1.
    The faulting data is undefined there, and the choice made here matches `sh2_ref.py`.
- **Fetch address error:** a fetch from an odd PC, or from the on-chip area, raises an
  address error that pushes that PC.
- **Stacking:** every exception pushes SR at R15-4, then PC at R15-8, then reads its
  vector from VBR + 4 × vector.

**Interrupts.** Interrupts are checked at instruction boundaries only. That is never
between a branch and its slot, and never right after LDC, LDS, STC or STS (or their
`.L` forms), as HM table 4.10 requires.

- **NMI** is an edge on `i_nmi`, falling or rising as ICR.NMIE selects. It always wins
  and sets SR.I to 15.
- **IRL** is taken when `i_irl` is above SR.I, and sets SR.I to that level.
  - With ICR.VECMD = 0 (the reset value) the vector is the auto vector, 64 + level / 2.
  - With VECMD = 1, as the Saturn runs, the core raises `o_iack` and waits for the
    system's `i_ivec` (the external vector fetch).
- `o_iack_lvl` gives the level being acknowledged.
- SLEEP waits for an interrupt.

**On-chip registers** (H'FFFFFE00 and up) answer inside the CPU, with no bus cycle.
Gate 1 has only ICR (H'FFFFFEE0: NMIL reads the NMI pin, plus NMIE and VECMD). The
rest of the interrupt controller and the other modules read 0 and ignore writes until
Gate 2.

**Multiplier.** One signed 33 × 33 multiplier serves MUL.L, MULS.W, MULU.W, DMULS.L,
DMULU.L and both MAC forms; its operands are sign- or zero-extended to suit each one.

- **MAC.W with S = 1** saturates MACL to 32 bits and leaves MACH alone. On the SH-1, an
  overflow also sets MACH bit 0, which takes one more clock (`S_MACH1`) so it is
  written after MACL, as the reference writes it.
- **MAC.L with S = 1** adds the product to MAC's low 48 bits, taken as a signed value,
  and saturates the result to 48 bits.

**Register writes and the trace.** The core has one general-register write port
(`w_gpr_*`) and a write strobe for each control register (`w_sr_we`, `w_gbr_we`, ...).
When an instruction writes several registers, it writes them in the order
`sh2_ref.py` does: for example MAC writes Rn, Rm, MACH, MACL, and LDC.L writes SR,
then Rm. The Saturn's trace monitor can then print them as they happen, and a trace
from the RTL lines up with the reference's.

### Not yet

- The **five-stage pipeline**: fetch, decode, execute, memory access and write-back,
  overlapped, with load-use and MAC-busy interlocks. A typical instruction takes two or
  three clocks here, where the SH-2 takes one. The manual's cycle counts come with the
  pipeline, as does the SH-1's slower multiplier.
- **Gate 2:** the cache (`o_bus_burst` stays 0), the cache areas (purge, address and
  data arrays), the other on-chip modules and their interrupts.
- `MASTER`, and `i_fti` (FRT input capture, Gate 2).

## Verification

The core is checked by trace comparison, as `mips32_1` is for the PS1.
`ss/hvl/ss_sh2_trace_tb.sv` runs a program on `hit_sh2` alone, with 1 MB of memory
and 0-3 random wait states on every bus cycle. `ss/hvl/ss_sh2_trace_monitor.sv` writes
one record for each executed instruction (`I`), register write (`R`), bus store (`S`)
and exception (`X`). `ss/sw/tools/run_sh2_trace.py` then:

1. runs the program on the RTL;
2. runs it on the reference interpreter `sh2_ref.py`, replaying any interrupts the RTL
   took and checking that each was allowed where it happened;
3. compares the two traces stream by stream.

| Programs | What they cover |
| --- | --- |
| `branch.S` | BT/BF, BT/S and BF/S taken and not, BRA, BSR, BRAF, BSRF, JMP, JSR, RTS, a DT loop, PC-relative addressing in a slot |
| `exceptions.S` | Illegal and slot illegal (a branch, TRAPA, an undefined opcode in a slot), TRAPA, RTE restoring SR, a moved VBR, address errors (odd word read, misaligned longword write and pre-decrement, in a delay slot, odd fetch, MAC.W's second operand) |
| `muldiv.S` | Every multiply, MAC.W/MAC.L with S = 0 and 1 (saturation both ways), 32/16 and 64/32 unsigned and 16/16 signed division by DIV1 |
| `interrupts.S`, `irl_auto.S`, `nmi.S` | IRL 9 masked at SR.I 15 and 9 and taken at 8, with the external vector (VECMD = 1) and the auto vector (VECMD = 0); NMI at SR.I 15 |
| `sh1_illegal.S` (SH1 = 1) | The nine SH-2-only instructions trap; one in a slot is slot illegal; MULS.W and MAC.W still work |
| 200 random (SH-2) and 50 random (SH-1) | `sh2_random.py`: 2,000 instructions each from every non-branch instruction, every addressing mode, and forward BT, BF, BT/S, BF/S, BRA and BSR with random slot instructions |

The directed programs also check known answers themselves and store a status word,
which must be 0. Both models could share the same misreading of the manual; the known
answers catch that, and the trace comparison cannot. Directed programs build with the
`sh-elf` GCC in `/NAS/tools/sh-elf` (build script `/NAS/tools/src/sh-elf/build.sh`).

## References

- Hitachi SH-1/SH-2 Programming Manual, 3rd edition (1995) (PM)
- Hitachi SH7604 Hardware Manual, ADE-602-085C Rev. 4.0 (HM)
