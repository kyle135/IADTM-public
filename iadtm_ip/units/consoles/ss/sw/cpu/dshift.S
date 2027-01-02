/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf
  File:   dshift.S
  hit_sh2 with DSHIFT = 1: SHAD and SHLD, the SH-3's shifts by a register. Each of 8 values
  by each of 90 amounts, held against shifts by one place; T stays; in a delay slot, and
  right after the load of either register. Only for that build (make sh2_trace_greek).
  As numbers, since the assembler takes the SH-2's instructions alone.
---------------------------------------------------------------------------------------*/
#include "sh2_test.inc"
#define SHAD(m, n)      .word 0x400C | (n) << 8 | (m) << 4
#define SHLD(m, n)      .word 0x400D | (n) << 8 | (m) << 4

_start:
        LI      VALUES, r9
next_value:
        mov.l   @r9+, r2
        mov     #-41, r1                        /* -41 to 41, then those of ODD */
        LI      ODD, r10
        mov     #0, r14                         /* 1: in ODD */
next_amount:
        mov     r2, r3
        mov     r2, r4
        sett
        SHAD(1, 3)
        SHLD(1, 4)
        movt    r7                              /* must still be 1 */
        clrt
        mov     r2, r12
        SHAD(1, 12)
        movt    r13                             /* and 0 */
        mov     r2, r5                          /* the same by ones */
        mov     r2, r6
        mov     r1, r0
        and     #31, r0
        cmp/pz  r1
        bf      right
        tst     r0, r0
        bt      compare
1:      shll    r5
        shll    r6
        dt      r0
        bf      1b
        bra     compare
        nop
right:  mov     #32, r8
        sub     r0, r8
1:      shar    r5
        shlr    r6
        dt      r8
        bf      1b
compare:
        cmp/eq  r3, r5
        bf      bad1
        cmp/eq  r4, r6
        bf      bad2
        cmp/eq  r12, r5
        bf      bad1
        mov     r7, r0
        cmp/eq  #1, r0
        bf      bad3
        tst     r13, r13
        bf      bad3
        tst     r14, r14
        bf      odd
        mov     #41, r0
        cmp/ge  r0, r1                          /* past 41: from ODD */
        bt      odd
        bra     next_amount
        add     #1, r1
odd:    mov     #1, r14
        mov.l   @r10+, r1
        tst     r1, r1                          /* 0 ends them */
        bt      1f
        bra     go_on
        nop
1:      LI      VALUES_END, r0
        cmp/hs  r0, r9
        bt      rest
        bra     next_value
        nop
go_on:  bra     next_amount
        nop
bad1:   FAIL    1
bad2:   FAIL    2
bad3:   FAIL    3
        .balign 4
VALUES: .long   0x80000001, 0x7FFFFFFF, 0xFFFFFFFF, 0, 1, 0x12345678, 0xDEADBEEF, 0x80000000
VALUES_END:
ODD:    .long   0x80000000, 0x7FFFFFE1, 0xFFFFFF05, 0x40000000, 0x80000010, 0x0000FF1F, 0xA5A5A5A5, 0
ONE:    .long   -4, 0xF0000000
        .balign 4
rest:
        LI      ONE, r8
        mov.l   @r8, r1                         /* the amount, used at once */
        mov.l   @(4, r8), r2
        mov.l   @r8, r3
        SHAD(3, 2)
        CHECK   r2, 0xFF000000, 4
        mov     #-4, r1
        mov.l   @(4, r8), r2                    /* the value, used at once */
        SHLD(1, 2)
        CHECK   r2, 0x0F000000, 5
        mov     #8, r1
        mov     #3, r2
        bra     1f
        SHLD(1, 2)                              /* in a delay slot */
        mov     #0, r2
1:      CHECK   r2, 0x300, 6
        mov     #5, r1                          /* by itself */
        SHAD(1, 1)
        CHECK   r1, 5 << 5, 7
        CHECKM  CNT + 4 * 4, 0, 8
        DONE
