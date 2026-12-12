/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
  File:   sh1_illegal.S
  Saturn Gate 1, SH1 = 1 build: the nine SH-2-only instructions (DMULS.L, DMULU.L,
  MUL.L, MAC.L, DT, BF/S, BT/S, BRAF, BSRF) raise the general illegal instruction
  exception, and slot illegal in a delay slot. The SH-1 instructions still run.
---------------------------------------------------------------------------------------*/
#include "sh2_test.inc"

_start:
        mov     #5, r1
        mov     #6, r2
        dmuls.l r1, r2
        dmulu.l r1, r2
        mul.l   r1, r2
        LI      DATA, r4
        mac.l   @r4+, @r4+
        dt      r1
        bf/s    1f
        nop
1:      bt/s    1f
        nop
1:      mov     #0, r3
        braf    r3
        nop
        bsrf    r3
        nop
        CHECKM  CNT + 4 * 4, 9, 1
        CHECK   r1, 5, 2
        CHECK   r4, DATA, 3

        /* In a delay slot */
        bra     1f
        dt      r1
1:      CHECKM  CNT + 4 * 6, 1, 4
        CHECK   r1, 5, 5

        /* SH-1 instructions */
        muls.w  r1, r2
        sts     macl, r3
        CHECK   r3, 30, 6
        LI      DATA, r4
        LI      0x00030004, r0
        mov.l   r0, @r4
        clrmac
        mac.w   @r4+, @r4+
        sts     macl, r3
        CHECK   r3, 12, 7
        DONE
