/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
  File:   onchip_access.S
  Saturn Gate 1: on-chip accesses that HM table 4.6 makes address errors (vector 9):
  a longword in H'FFFFFE00-FFFFFEFF, a byte in H'FFFFFF00-FFFFFFFF, and TAS.B on chip.
  As for a misaligned access, the instruction completes and the error is taken after
  it (HM 4.3.2): the PC pushed is the next instruction's, the faulting read gives 0
  and the write does nothing (sh2_ref.py's choice for data the manual leaves
  undefined). Word and byte accesses in FE00-FEFF and word and longword accesses in
  FF00-FFFF are normal. Only ICR's data is checked: the other INTC registers come
  with Gate 2. The bench holds NMI high, so ICR reads H'8000 (NMIL).
---------------------------------------------------------------------------------------*/
#include "sh2_test.inc"

#define ICR     0xFFFFFEE0
#define VCRDIV  0xFFFFFF0C
#define VCRDMA0 0xFFFFFFA0

_start:
        /* Normal: word and byte reads of ICR, a longword read of VCRDIV */
        LI      ICR, r1
        mov.w   @r1, r2
        CHECK   r2, 0xFFFF8000, 1
        mov.b   @r1, r2
        CHECK   r2, 0xFFFFFF80, 2
        LI      VCRDIV, r1
        mov.l   @r1, r2
        CHECKM  CNT + 4 * 9, 0, 3

        /* A longword read in FE00-FEFF: r2 gets 0 */
        LI      ICR, r1
        mov     #7, r2
        mov.l   @r1, r2
1:      CHECKM  CNT + 4 * 9, 1, 4
        CHECKM  LASTPC, 1b, 5
        CHECK   r2, 0, 6

        /* A longword write in FE00-FEFF: dropped, so ICR.VECMD stays 0 */
        LI      ICR, r1
        LI      0x00010000, r2
        mov.l   r2, @r1
1:      CHECKM  CNT + 4 * 9, 2, 7
        CHECKM  LASTPC, 1b, 8
        LI      ICR, r1
        mov.w   @r1, r2
        CHECK   r2, 0xFFFF8000, 9

        /* A byte read and a byte write in FF00-FFFF */
        LI      VCRDMA0, r1
        mov     #7, r2
        mov.b   @r1, r2
1:      CHECKM  CNT + 4 * 9, 3, 10
        CHECKM  LASTPC, 1b, 11
        CHECK   r2, 0, 12
        LI      VCRDIV + 1, r1
        mov.b   r2, @r1
1:      CHECKM  CNT + 4 * 9, 4, 13
        CHECKM  LASTPC, 1b, 14

        /* TAS.B on chip: one error for the read-modify-write; ICR is unchanged */
        LI      ICR + 1, r1
        tas.b   @r1
1:      CHECKM  CNT + 4 * 9, 5, 15
        CHECKM  LASTPC, 1b, 16
        LI      ICR, r1
        mov.w   @r1, r2
        CHECK   r2, 0xFFFF8000, 17

        /* In a delay slot: the PC pushed is the branch target */
        LI      2f, r3
        LI      ICR, r1
        jmp     @r3
        mov.l   @r1, r2
        nop
2:      CHECKM  CNT + 4 * 9, 6, 18
        CHECKM  LASTPC, 2b, 19
        DONE
