/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
  File:   manual_reset.S
  Saturn Gate 1: a manual reset (HM 4.2, tables 4.2 and 4.5). The bench holds the NMI
  pin low from reset (+NMI_LOW), so the CPU takes PC and SP from vectors 2 and 3
  (H'08, H'0C): SP is MSTACK, not STACK. SR.I is 15 and VBR 0 as at power-on, ICR.NMIL
  reads the low pin, and the pin, never rising, requests no NMI. An exception then
  stacks on MSTACK.
---------------------------------------------------------------------------------------*/
/* trace-args: +NMI_LOW */
#include "sh2_test.inc"

_start:
        mov     r15, r2
        CHECK   r2, MSTACK, 1
        stc     sr, r2
        LI      0xF0, r3
        and     r3, r2
        CHECK   r2, 0xF0, 2
        stc     vbr, r2
        CHECK   r2, 0, 3
        /* ICR: NMIL = 0 (the pin is low) */
        LI      0xFFFFFEE0, r1
        mov.w   @r1, r2
        CHECK   r2, 0, 4
        /* TRAPA stacks SR and PC below MSTACK and returns */
        trapa   #32
        CHECKM  CNT + 4 * 32, 1, 5
        mov     r15, r2
        CHECK   r2, MSTACK, 6
        LI      MSTACK - 4, r1
        mov.l   @r1, r2
        LI      0xF0, r3
        and     r3, r2
        CHECK   r2, 0xF0, 7
        CHECKM  CNT + 4 * 11, 0, 8
        DONE
