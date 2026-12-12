/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
  File:   exceptions.S
  Saturn Gate 1: general illegal, slot illegal (a branch, TRAPA and an undefined
  opcode in a delay slot; the branch's target is pushed, HM 4.5.3), TRAPA, RTE
  restoring SR, a moved VBR, and address errors: an odd word read, a misaligned
  longword write and pre-decrement, one in a delay slot, a fetch from an odd PC, and
  MAC.W's second operand. A data address error lets its instruction complete and is
  taken after it (HM 4.3.2): the faulting read gives 0 and the write does nothing
  (sh2_ref.py's choice for data the manual leaves undefined).
---------------------------------------------------------------------------------------*/
#include "sh2_test.inc"

_start:
        /* General illegal: PC pushed = the illegal instruction's; the handler skips it */
1:      .word   0xFFFF
        CHECKM  CNT + 4 * 4, 1, 1
        CHECKM  LASTPC, 1b, 2

        /* Slot illegal: a branch in a delay slot; PC pushed = the first branch's target */
        mov     #0, r2
        bra     2f
        bra     3f
        add     #1, r2
2:      add     #2, r2
3:      CHECKM  CNT + 4 * 6, 1, 3
        CHECKM  LASTPC, 2b, 4
        CHECK   r2, 2, 5

        /* An undefined opcode and TRAPA in a delay slot are slot illegal too */
        bra     2f
        .word   0xFFFF
2:      CHECKM  CNT + 4 * 6, 2, 6
        CHECKM  LASTPC, 2b, 7
        bra     2f
        trapa   #33
2:      CHECKM  CNT + 4 * 6, 3, 8
        CHECKM  CNT + 4 * 33, 0, 9

        /* TRAPA: PC pushed = the next instruction's; SR as it was */
        sett
        trapa   #33
1:      CHECKM  CNT + 4 * 33, 1, 10
        CHECKM  LASTPC, 1b, 11
        CHECKM  LASTVEC, 33, 12
        stc     sr, r3
        CHECKM  LASTSR, 0xF1, 13

        /* RTE restores SR: build a frame with T, S, Q, M set */
        LI      1f, r3
        LI      0x000003F3, r4
        mov.l   r4, @-r15
        mov.l   r3, @-r15
        rte
        nop
1:      stc     sr, r3
        CHECK   r3, 0x3F3, 14
        LI      0xF0, r3
        ldc     r3, sr

        /* A moved VBR */
        LI      vt2, r3
        ldc     r3, vbr
        trapa   #34
        mov     #0, r3
        ldc     r3, vbr
        CHECKM  CNT + 4 * 35, 1, 15
        CHECKM  CNT + 4 * 34, 0, 16

        /* Address errors: PC pushed = the next instruction's; the read gives 0 */
        LI      DATA + 1, r1
        mov     #7, r2
        mov.w   @r1, r2
1:      CHECKM  CNT + 4 * 9, 1, 17
        CHECKM  LASTPC, 1b, 18
        CHECK   r2, 0, 19
        LI      DATA + 2, r1
        mov.l   r2, @r1
        CHECKM  CNT + 4 * 9, 2, 20
        CHECKM  DATA, 0, 21
        LI      DATA + 6, r1
        mov.l   r2, @-r1
        CHECKM  CNT + 4 * 9, 3, 22
        CHECK   r1, DATA + 2, 23

        /* In a delay slot: PC pushed = the branch target */
        LI      2f, r3
        LI      DATA + 3, r1
        jmp     @r3
        mov.w   @r1, r2
        nop
2:      CHECKM  CNT + 4 * 9, 4, 24
        CHECKM  LASTPC, 2b, 25

        /* Fetch from an odd PC: PC pushed = the odd address */
        LI      2f, r0
        LI      RESUME, r1
        mov.l   r0, @r1
        LI      3f + 1, r3
        jmp     @r3
        nop
3:      nop
2:      CHECKM  CNT + 4 * 9, 5, 26
        CHECKM  LASTPC, 3b + 1, 27

        /* MAC.W: the second operand faults; both registers still advance */
        LI      DATA + 16, r4
        LI      DATA + 33, r5
        mac.w   @r5+, @r4+
        CHECKM  CNT + 4 * 9, 6, 28
        CHECK   r4, DATA + 18, 29
        CHECK   r5, DATA + 35, 30

        /* Exception counts at the end */
        CHECKM  CNT + 4 * 4, 1, 31
        CHECKM  CNT + 4 * 6, 3, 32
        DONE

        /* Second vector table: TRAPA #34 goes to the #35 handler */
        .balign 4
vt2:    .rept   34
        .long   h_bad
        .endr
        .long   h_35
