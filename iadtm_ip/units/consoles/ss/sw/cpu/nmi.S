/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
  File:   nmi.S
  Saturn Gate 1: the NMI is taken with SR.I = 15 (vector 11); the handler runs with
  SR.I = 15. The bench gives the falling edge after 30 instructions.
---------------------------------------------------------------------------------------*/
/* trace-args: +NMI_AT=30 */
#include "sh2_test.inc"

_start:
        LI      CNT + 4 * 11, r1
        mov     #100, r2
1:      mov.l   @r1, r0
        tst     r0, r0
        bf      2f
        dt      r2
        bf      1b
        FAIL    1
2:      CHECKM  CNT + 4 * 11, 1, 2
        CHECKMM LASTSR, 0x3F2, 0xF0, 3
        CHECKMM HSR, 0x3F2, 0xF0, 4
        DONE
