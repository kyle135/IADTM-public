/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
  File:   divu.S
  Saturn Gate 2: the SH7604 division unit (HM section 10).
    * 32/32 (a DVDNT write) and 64/32 (DVDNTH, then a DVDNTL write) with every sign
      combination: the quotient truncates toward 0, the remainder has the dividend's
      sign; DVDNT reads the quotient as DVDNTL does (VERIFY E).
    * Every result is read right after the division starts, so the read must wait
      for the unit's 39 clocks (HM 10.4.1).
    * Overflow: H'80000000 / -1, a zero divisor (both signs), a 64/32 quotient that
      does not fit, the edges -2^31 (fits) and 2^31 and -2^31 - 1 (do not). With
      OVFIE = 0 DVDNTL takes H'7FFFFFFF or H'80000000 by the quotient's sign; with
      OVFIE = 1 both halves keep the dividend (VERIFY D, F). OVF stays set until
      written 0, also across a division that does not overflow.
    * DVCR and VCRDIV by 16-bit access.
    * OVFI: IPRA's DIVU level 10, vector 70 (VCRDIV): masked at SR.I 15 and 10, taken
      at 9 with SR.I set to 10 in the handler, which clears OVF.
  Known answers were computed apart from both models (Python integer division).
---------------------------------------------------------------------------------------*/
/* timing: skip the DIVU's 39-clock wait is not in the pipeline model (Gate 13) */
#include "sh2_test.inc"

#define DIVU    0xFFFFFF00
#define IPRA    0xFFFFFEE2
#define DIVCNT  0x000E0500

/* r8 = DIVU base */
.macro DIV32 n, dv
        LI      \dv, r1
        mov.l   r1, @(0, r8)            /* DVSR */
        LI      \n, r1
        mov.l   r1, @(4, r8)            /* DVDNT: start */
.endm

.macro DIV64 hi, lo, dv
        LI      \dv, r1
        mov.l   r1, @(0, r8)            /* DVSR */
        LI      \hi, r1
        mov.l   r1, @(16, r8)           /* DVDNTH */
        LI      \lo, r1
        mov.l   r1, @(20, r8)           /* DVDNTL: start */
.endm

/* RES q, r, code: DVDNTL == q (code), DVDNTH == r (code + 1) */
.macro RES q, r, code
        mov.l   @(20, r8), r2
        CHECK   r2, \q, \code
        mov.l   @(16, r8), r2
        CHECK   r2, \r, \code + 1
.endm

.macro DVCR val, code
        mov.l   @(8, r8), r2
        CHECK   r2, \val, \code
.endm

.macro CLROVF
        mov     #0, r1
        mov.l   r1, @(8, r8)
.endm

_start:
        LI      DIVU, r8

        /* 32/32, the four sign combinations */
        DIV32   100, 7
        RES     14, 2, 1
        DIV32   -100, 7
        RES     -14, -2, 3
        mov.l   @(4, r8), r2            /* DVDNT reads the quotient too */
        CHECK   r2, -14, 5
        DIV32   100, -7
        RES     -14, 2, 6
        DIV32   -100, -7
        RES     14, -2, 8
        DIV32   0x7FFFFFFF, 1
        RES     0x7FFFFFFF, 0, 10
        DVCR    0, 12

        /* 64/32 */
        DIV64   0x00000001, 0x00000000, 3
        RES     0x55555555, 1, 13
        DIV64   0xFFFFFFFF, 0x00000000, 3
        RES     0xAAAAAAAB, 0xFFFFFFFF, 15
        DIV64   0x12345678, 0x9ABCDEF0, 0x7FFFFFFF
        RES     0x2468ACF1, 0x3F258BE1, 17
        DIV64   0xEDCBA987, 0x65432110, 0x7FFFFFFF     /* -0x123456789ABCDEF0 */
        RES     0xDB97530F, 0xC0DA741F, 19
        DIV64   0xFFFF8000, 0x0000FFFB, 0x10000        /* -0x7FFFFFFF0005 */
        RES     0x80000001, 0xFFFFFFFB, 21
        DIV64   0xFFFFFFFF, 0x80000000, 1              /* -2^31: fits */
        RES     0x80000000, 0, 23
        DIV64   0xFFFFFFFF, 0x00000000, 2              /* -2^32 / 2 = -2^31: fits */
        RES     0x80000000, 0, 25
        DVCR    0, 27

        /* Overflow with OVFIE = 0: DVDNTL saturates, DVDNTH keeps the dividend */
        DIV32   0x80000000, -1
        RES     0x7FFFFFFF, 0xFFFFFFFF, 28
        DVCR    1, 30
        DIV32   100, 7                  /* OVF stays set */
        RES     14, 2, 31
        DVCR    1, 33
        CLROVF
        DVCR    0, 34
        DIV32   5, 0
        RES     0x7FFFFFFF, 0, 35
        DVCR    1, 37
        CLROVF
        DIV32   -5, 0
        RES     0x80000000, 0xFFFFFFFF, 38
        DIV64   0x00000001, 0x00000000, 2              /* 2^31: does not fit */
        RES     0x7FFFFFFF, 1, 40
        CLROVF
        DIV64   0xFFFFFFFE, 0xFFFFFFFE, 2              /* -2^31 - 1: does not fit */
        RES     0x80000000, 0xFFFFFFFE, 42
        DVCR    1, 44

        /* Overflow with OVFIE = 1 (the DIVU's IPRA level is 0: no interrupt): both
           halves keep the dividend */
        mov     #2, r1
        mov.l   r1, @(8, r8)            /* OVFIE = 1, OVF = 0 */
        DIV64   0x00000001, 0x00000000, 1
        RES     0, 1, 45
        DVCR    3, 47
        DIV32   -7, 0
        RES     -7, -1, 48
        CLROVF

        /* 16-bit access to DVCR (bits 15-0 at H'FF0A) and VCRDIV (H'FF0E) */
        mov     #1, r0
        mov.w   r0, @(10, r8)           /* OVF = 1 */
        DVCR    1, 50
        mov.w   @(10, r8), r0
        CHECK   r0, 1, 51
        mov.w   @(8, r8), r0            /* bits 31-16 */
        CHECK   r0, 0, 52
        mov     #-1, r0
        mov.w   r0, @(14, r8)           /* VCRDIV = H'FFFF */
        mov.l   @(12, r8), r2
        CHECK   r2, 0x0000FFFF, 53
        CLROVF

        /* OVFI: vector 70, level 10 */
        LI      vtab, r1
        ldc     r1, vbr
        mov     #70, r1
        mov.l   r1, @(12, r8)           /* VCRDIV */
        LI      IPRA, r1
        LI      0xA000, r0
        mov.w   r0, @r1                 /* DIVU level 10 */
        mov     #2, r1
        mov.l   r1, @(8, r8)            /* OVFIE */
        DIV32   1, 0                    /* overflow at SR.I = 15 */
        DVCR    3, 54                   /* waits for the end: OVF is set */
        LI      0xA0, r0
        ldc     r0, sr                  /* SR.I = 10: still masked */
        nop
        nop
        nop
        CHECKM  DIVCNT, 0, 55
        LI      0x90, r0
        ldc     r0, sr                  /* SR.I = 9: taken */
        nop
        nop
        nop
        CHECKM  DIVCNT, 1, 56
        CHECKMM HSR, 0xF0, 0xA0, 57     /* the handler runs at level 10 */
        DVCR    2, 58                   /* the handler cleared OVF */
        DONE

h_div:
        mov.l   r0, @-r15
        mov.l   r1, @-r15
        LI      DIVCNT, r1
        mov.l   @r1, r0
        add     #1, r0
        mov.l   r0, @r1
        stc     sr, r0
        LI      HSR, r1
        mov.l   r0, @r1
        LI      DIVU, r1
        mov     #2, r0
        mov.l   r0, @(8, r1)            /* OVF = 0, OVFIE = 1 */
        mov.l   @r15+, r1
        mov.l   @r15+, r0
        rte
        nop

        .balign 4
vtab:
        .rept   9
        .long   h_bad                   /* 0-8 */
        .endr
        .long   h_9                     /* 9: address error */
        .rept   60
        .long   h_bad                   /* 10-69 */
        .endr
        .long   h_div                   /* 70: DIVU OVFI */
        .rept   57
        .long   h_bad                   /* 71-127 */
        .endr
