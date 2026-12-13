# hit_sh2 — the pipeline (Saturn Gate 1)

This is the plan for replacing the Gate 1 core's one-instruction-at-a-time sequencer
with the SH-2's five-stage pipeline, so that instructions take the number of states the
manual gives. The instruction behaviour stays what the trace suite already checks;
what changes is *when* things happen.

Sources: PM = Hitachi SH-1/SH-2 Programming Manual, 3rd edition (1995), section 7
(printed pages 147-243) and appendix B (page 279). The manual is Hitachi's: a copy is
kept beside this file (SH-1_SH-2_Programming_Manual_3rd_Edition_1995.pdf, and an OCR
.txt) but is listed in .gitignore and never committed.

## 1. What the manual specifies

**Stages and slots (PM 7.1-7.2).** IF (fetch), ID (decode), EX (execute, address
calculation), MA (memory or multiplier access), WB (load data to a register). All five
advance together, one *slot* at a time. Every instruction has IF, ID and EX; loads
add MA and WB, stores MA. A slot holds at most one of each stage, and lasts as many
states (clocks of the CPU) as its slowest stage: ID, EX and WB take one state, IF and
MA the number of cycles of their memory access.

**Execution states (PM 7.3)** are counted between the starts of consecutive EX
stages. That is what the checks measure.

**IF and MA share one port (PM 7.4).** When an MA and an IF need memory in the same
slot, the slot *splits*: MA (and its WB) first, then EX, ID and IF together. It lasts
MA cycles + IF cycles. Fetches read 32 bits, so an instruction at a longword address
brings its neighbour with it: the neighbour's fetch (`if`, lower case) makes no bus
cycle, takes one state, and does not split a slot with an MA. A branch to an address
that is not a multiple of 4 fetches only that instruction.

**Loads (PM 7.5).** A load's register is written in WB, after the next instruction's
EX. If that next instruction uses the register (or, for a load into SR, reads T as
ADDC does), the slot holding the load's MA and its EX splits: MA cycles + IF cycles.
There is no split when the next instruction is itself a load to the same register, or
a MAC whose operand register it is.

**Per instruction (PM 7.7, appendix B table B.1):**

| Class | States | Stages | Notes |
| --- | --- | --- | --- |
| Register transfer and ALU, shifts, logic, system control ALU (CLRT, LDC Rm, LDS Rm,PR ...) | 1 | IF ID EX | |
| Load (all MOV loads, LDS.L @Rm+,PR) | 1 | IF ID EX MA WB | load-use split; MA/IF contention |
| Store (all MOV stores, STS.L PR) | 1 | IF ID EX MA | MA/IF contention |
| STC.L | 2 | IF ID EX MA | next ID stalls one slot |
| LDC.L | 3 | IF ID EX MA EX | next ID stalls two slots |
| AND.B, OR.B, XOR.B, TST.B #imm,@(R0,GBR) | 3 | IF ID EX MA EX MA | next ID stalls two slots |
| TAS.B | 4 | IF ID EX MA EX MA | next ID stalls three slots |
| BT, BF | 3 taken, 1 not | IF ID EX | the two instructions after a taken branch are fetched and discarded |
| BT/S, BF/S | 2 taken, 1 not | IF ID EX | the slot instruction runs |
| BRA, BSR, BRAF, BSRF, JMP, JSR, RTS | 2 | IF ID EX | delayed; the slot's ID stalls one cycle; the target is fetched after the slot's EX |
| RTE | 4 | 5 | |
| TRAPA | 8 | 9 | |
| SLEEP | 3 | IF ID EX | the next instruction is fetched in SLEEP's ID slot, then nothing more (figure 7.94) |
| LDS Rm,MACH/MACL; STS MACH/MACL,Rn; LDS.L/STS.L MAC | 1 + multiplier | 4-5 | MA is a multiplier access: waits for the multiplier |
| MULS.W, MULU.W | 1 to 3 | 6 (SH-1: 7) | MA, then 2 mm cycles (SH-1: 3) |
| MUL.L, DMULS.L, DMULU.L (SH-2) | 2 to 4 | up to 9 | |
| MAC.W | 3, or 2 in a sequence | 7 (SH-1: 8) | MA MA, then mm; next ID stalls one slot |
| MAC.L (SH-2) | 3, or 2 to 4 | 9 | MA MA, then 4 mm |
| Interrupt acceptance | | 10 | received in an instruction's ID, which is replaced by the exception sequence; an external vector fetch (ICR.VECMD = 1, HM figure 5.4) adds one bus cycle that figure 7.95 does not show |

**The multiplier (PM 7.7.2).** After its MA, a multiply or MAC keeps the multiplier
busy for its mm cycles "regardless of slot". A later instruction that needs the
multiplier (MAC, MUL, LDS/STS MACH/MACL, ...) has its MA extended until the mm ends.
The manual works through each pair (MAC after MAC, STS after MULS.W, ...); those
figures become the multiplier's checks.

## 2. Design

**Slot-synchronous.** One `slot_end` strobe advances every stage register together,
as the manual's slots do. Within a slot, the memory port serves the MA (if any) then
the IF (if it needs the bus); the slot ends when both are done, the multiplier allows
it, and at least one state has passed. A split slot is then MA cycles + IF cycles with
no special case, and so is a load-use split (EX waits for the MA's data within the
slot).

**Stage registers.** IF/ID: the 16-bit instruction and its PC, with the 32-bit fetch
buffer deciding IF vs `if`. ID/EX: decoded control. EX/MA: address, data, size,
destination. MA/WB: load data. The register file has write ports for EX results and
WB.

**Multi-slot instructions as micro-operations.** ID issues an instruction as one or
more micro-operations, one per slot, and holds the next instruction while it does
("the ID of the next instruction stalls N slots"). For example TAS.B is EX+MA (read),
then EX+MA (write); MAC.W is EX+MA (first operand), then MA (second operand, multiplier
access); RTE and TRAPA are their exception sequences. The micro-operation tables are
read from PM 7.7's figures.

**Branches.** The target is computed in EX. A delayed branch lets its slot
instruction through ID (stalled one cycle) and redirects the fetch after the slot's
EX; BT/BF taken discard the two instructions fetched behind them.

**Multiplier.** A unit with a busy counter (the mm cycles). Its MA holds the slot
while the counter runs.

**Interrupts** are accepted in ID, as PM 7.7.7 describes: the instruction in ID is
replaced by the exception sequence.

**Bus.** The pipeline's port is the CPU side of the SH7604's cache (Gate 2). Until the
cache exists it goes straight to `o_bus_*`, so each access takes as long as the
system's `ready`; with a one-cycle memory the counts are the manual's.

### As built (step 3)

The plan above kept a sequencer for multi-slot instructions until steps 4-6. Step 3
built them all into one slot engine instead: every instruction kind, branches,
exceptions, interrupts and the multiplier issue from ID as micro-operations, so the
old sequencer is gone. The slot engine below is what `hdl/hit_sh2.sv` implements.

### The slot engine (decided while writing the model)

Every slot runs up to three phases, then ends:

1. **MA**: the MA stage's memory access, or its multiplier access, which waits until
   the multiplier is free (both, for MAC's second MA). Absent if no MA is in the slot.
2. **IF**: the bus fetch, when the slot's fetch is an IF (an instruction at 4n or a
   branch target; a 4n+2 that follows its 4n comes from the fetch buffer). When there is
   no bus fetch but a load-use split, one extra state instead.
3. **End** (the clock the last phase finishes): EX executes, ID decodes or issues its
   next micro-operation, and the stage registers advance.

So a slot is MA states + IF states, as PM 7.4 says, with no special case.

* **Forwarding.** EX reads registers through a forward of the register writes the MA
  stage makes in the same clock. The load-use split is then only timing, inserted
  because the manual has it. That also gives the manual's exception: MAC after a load
  to its address register does not split.
* **Fetch buffer.** One fetched instruction waits between IF and ID. A fetch happens in
  a slot when that buffer is empty at the slot's start: instruction i is fetched while
  i-1 is in its first ID slot, as the figures show. BT/S taken, TRAPA and the illegal
  sequences also fetch and discard the instruction after next (the "overrun" IFs of
  figures 7.80 and 7.93).
* **Register writes and the trace.** sh2_ref.py writes registers in instruction order,
  and within an instruction in its own order (MOV @Rm+,Rn: Rn, then Rm; LDC.L and LDS.L
  @Rm+: the control register, then Rm; RTE: SR, then R15; MAC: Rn, Rm, MACH, MACL).
  The MA stage has two GPR write ports and one for control registers; EX has one of
  each. The monitor prints, within a clock, MA's writes first (GPR 1, control, GPR 2),
  then EX's (GPR, control). Instruction i's MA is never later than i+1's EX, so the
  R stream stays in order. Post-increments are written in MA on the second port.
  The SH-1's MAC.W with S = 1 sets MACH bit 0 after MACL, so it needs a flag that tells
  the monitor to print MACL first.
* **Exceptions, interrupts, address errors** replace the instruction in ID with a
  micro-operation sequence of the manual's stages. A data address error is known at
  the faulting instruction's EX (its address), and replaces the next instruction to
  reach ID.
* **The multiplier** computes in the MA that starts it, and writes MACH/MACL there (so
  the trace is in order). A busy counter, loaded with the mm count, holds back the
  next multiplier MA. A single-clock 32x32 multiply-add is a timing-closure risk on
  the FPGA; the Gate 2 fit checkpoint decides whether it moves into the mm cycles.

## 3. Verification

1. **Results:** the trace suite (`make sh2_trace`, 257 programs) must still pass, at
   every step. A pipeline writes registers in a different order from the reference
   (a post-increment's address register in EX before the loaded register in WB), so
   the trace monitor will collect each instruction's writes and print them, when the
   instruction retires, in the order `sh2_ref.py` uses.
2. **Timing:** a slot-level timing model, `ss/sw/tools/sh2_timing.py`, built from the
   rules in section 1. It reads the executed instruction stream (the reference trace)
   and gives each instruction's EX start time with one-cycle memory. The trace bench
   gets a mode with one-cycle memory and writes each EX start; the runner compares
   the two. The model is checked first against the manual's own worked figures (7.4-7.9
   and the multiplier figures in 7.7.2), which are concrete examples with known slot
   counts, so it does not just agree with the RTL by construction.

## 4. Steps

1. **Done.** The timing model (`ss/sw/tools/sh2_timing.py`, `selftest` checks it against
   table B.1 and figures 7.6, 7.8, 7.9, 7.24, 7.27-7.29, 7.64 and 7.68), the bench's
   +ZERO_WAIT and +TIMING, `run_sh2_trace.py --timing` and `make sh2_timing`. The
   multi-cycle core takes about 1.7 times the model's states: that is the baseline.
2. **Done.** The monitor's stage-ordered write ports (section 2): the core drives
   `w_tri`, `w_trm_*`, `w_tre_*`, `w_trs` and `w_trx`; the multi-cycle core reports all
   its writes as EX's. 257 of 257.
3. **Done**, together with what were steps 4-6 (see "As built"): the pipeline core,
   with single-slot instructions, IF/MA contention, the fetch buffer, load-use splits,
   branches and slot rules, multi-slot instructions, exceptions, interrupts and the
   multiplier (the SH-1's longer mm too). `make sh2_trace` 257 of 257 with wait
   states, and `make sh2_timing` 257 of 257: every instruction's states equal the
   model's. Bringing it up also corrected the model (BT/S taken; the fetch in SLEEP's
   ID slot; the external vector fetch, `--ext-vector`, passed by a program's
   `timing-args:` comment line).
4. **Done.** The reference model's newer rules in the RTL: a manual reset when the NMI
   pin is low as reset ends (PC and SP from vectors 2 and 3, HM 4.2; bench
   `+NMI_LOW`); the on-chip address errors of HM table 4.6; and the bench giving a
   pending +IRL_AT/+NMI_AT event while the CPU sleeps, ending the run only when it
   sleeps with none left. New programs `onchip_access.S` (written with the reference's
   rules), `manual_reset.S` and `sleep_wake.S`; the timing model does not check the
   states from a SLEEP to the instruction after the wake-up (a "W" record), which
   are the bench's. 260 of 260 in both suites.
5. **Done.** Fit and timing estimate: `make sh2_fit` in `consoles/ss` places and routes
   `hit_sh2` alone, out of context, on the XC7Z020 (`syn/sh2_fit.xdc`: 57.27 MHz, twice
   the Saturn's 28.6364 MHz SH-2 clock). Vivado 2024.2, 2026-12-12:

   | | |
   | --- | --- |
   | LUTs | 5,392 (10.1%) |
   | Flip-flops | 1,396 |
   | DSP48E1 | 4 |
   | Block RAM | 0 |
   | Fmax | 53.0 MHz (setup WNS -1.42 ns at 57.27 MHz) |

   * The worst paths all end at MACH/MACL: MAC's second operand read, the 33 x 33
     multiply (two cascaded DSPs) and the 64-bit accumulate with saturation, in one
     clock (18.8 ns, 29 levels). This is the risk section 2 names.
   * With those paths excluded (an experiment, not a constraint kept), Fmax is 57.7
     MHz. The next limit is the slot engine's control: from the MA stage through the
     slot-end decision to the fetch buffer's enable (21 levels).
   * Out of context, paths from the input ports (bus read data, ready) to registers are
     not timed, so the core in a system will be slower than these figures.
   * So one core meets the Saturn's own clock with 85% margin, but not a fabric clock of
     twice it with single-cycle paths. Moving the multiply-accumulate into the mm
     states would only just reach 2x. The way the core is clocked in the system
     (its own 28.64 MHz clock, or `i_ce` on a faster fabric clock with multicycle
     constraints) is decided at Gate 2, with the cache.
