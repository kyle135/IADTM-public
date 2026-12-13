/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
  File:   interrupts.S
  Saturn Gate 1: an IRL interrupt by level with the external vector fetch (ICR.VECMD
  = 1, as the Saturn runs). The bench raises IRL 9 after 40 instructions and answers
  the vector fetch with 70. It stays masked while SR.I is 15 and then 9, and is taken
  once SR.I drops to 8: the handler runs with SR.I = 9, and the SR pushed has I = 8.
  irl_auto.S is the same with VECMD = 0 (the auto vector).
---------------------------------------------------------------------------------------*/
/* trace-args: +IRL_AT=40 +IRL_LVL=9 +IRL_VEC=70 */
/* timing-args: --ext-vector */
#include "sh2_test.inc"

#ifndef VECMD
#define VECMD 1
#define IVEC  70
#endif

_start:
        /* ICR.VECMD (a 16-bit on-chip register: no bus store) */
        LI      0xFFFFFEE0, r1
        mov     #VECMD, r0
        mov.w   r0, @r1
        mov.w   @r1, r0
        extu.w  r0, r0
        CHECK   r0, 0x8000 + VECMD, 7

        /* SR.I = 15: spin well past instruction 40 */
        mov     #100, r2
1:      dt      r2
        bf      1b
        CHECKM  CNT + 4 * IVEC, 0, 1

        /* SR.I = 9: the level is not above the mask */
        LI      0x90, r3
        ldc     r3, sr
        mov     #50, r2
1:      dt      r2
        bf      1b
        CHECKM  CNT + 4 * IVEC, 0, 2

        /* SR.I = 8: taken */
        LI      0x80, r3
        ldc     r3, sr
        LI      CNT + 4 * IVEC, r1
        mov     #100, r2
1:      mov.l   @r1, r0
        tst     r0, r0
        bf      2f
        dt      r2
        bf      1b
        FAIL    3
2:      CHECKM  CNT + 4 * IVEC, 1, 4
        CHECKMM LASTSR, 0x3F2, 0x80, 5
        CHECKMM HSR, 0x3F2, 0x90, 6
        DONE
