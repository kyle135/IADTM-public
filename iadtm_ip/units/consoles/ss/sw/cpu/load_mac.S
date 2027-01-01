/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf
  File:   load_mac.S
  A MAC right after the load of one of its pointers, the one use of a loaded register
  that doesn't split the slot (PM 7.5); with hit_sh2's FAST = 1 it does. Also the other
  values that EX takes from the MA in the same slot: a post-increment, STS MACL's and
  the pointers of a MAC. Each pair stands at 4n and at 4n + 2, so with a fetch in the
  slot and without.
---------------------------------------------------------------------------------------*/
#include "sh2_test.inc"

        .macro PAIRS at, code
        .balign 4
        .if \at
        nop
        .endif
        clrmac
        nop
        mov.l   @r8, r1                         /* Rm, then MAC.L */
        mac.l   @r1+, @r2+                      /* 3 * 5 */
        mov.l   @r9, r2                         /* Rn */
        mac.l   @r1+, @r2+                      /* 7 * 5 */
        mov.l   @r8, r1
        mac.w   @r1+, @r3+                      /* 0 * 2 */
        mov.l   @r10, r3
        mac.w   @r1+, @r3+                      /* 3 * 2 */
        sts     macl, r4
        add     r4, r5                          /* STS's value */
        mov.l   @r8+, r6                        /* a post-increment, used at once */
        mov.l   @r8, r7
        add     #-4, r8
        mov     r1, r0                          /* a MAC's pointer, two slots on */
        CHECK   r4, 3*5 + 7*5 + 0*2 + 3*2, \code
        CHECK   r6, X, \code + 1
        CHECK   r7, Y, \code + 2
        CHECK   r0, X + 4, \code + 3
        CHECK   r2, Y + 4, \code + 4
        LI      Y, r2
        LI      Z, r3
        .endm

_start:
        LI      PX, r8
        LI      PY, r9
        LI      PZ, r10
        LI      Y, r2
        LI      Z, r3
        mov     #0, r5
        bra     go
        nop
        .balign 4
PX:     .long   X
PY:     .long   Y
PZ:     .long   Z
X:      .long   3, 7
Y:      .long   5, 11
Z:      .word   2, 13
        .balign 4
go:
        PAIRS   0, 1
        LI      PZ, r10
        PAIRS   1, 11
        CHECK   r5, 2 * (3*5 + 7*5 + 3*2), 21
        DONE
