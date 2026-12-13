/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
  File:   frt.S
  Saturn Gate 2: the SH7604 free-running timer (HM section 11).
    * Reset values: TIER H'01, OCRA H'FFFF, TCR 0, TOCR H'E0, ICR 0; writable bits of
      TIER (H'8F read back), TCR (H'83), TOCR (H'F3).
    * TEMP (HM 11.3), with FRC stopped (TCR.CKS = 3: the external clock, not
      connected): H'AA55 written high byte first reads back H'AA, H'55; reading the
      high byte puts the low byte in TEMP, so a low-byte write right after it gives
      H'5577 (TEMP is one register for reads and writes); OCRA and OCRB share an
      address, picked by TOCR.OCRS.
    * Input capture on FTI: with FRC stopped at H'1234 a falling edge (the bench's
      +FTI_FALL_AT) copies it to ICR and sets ICF; with IEDG = 1 and FRC at H'4321 the
      rising edge (+FTI_RISE_AT) does, and requests ICI (IPRB level 5, VCRC vector 68).
    * ICF clears only when read as 1 and then written 0.
    * Counting at phi/8: FRC grows; from H'FFF0 it overflows and sets OVF, which
      requests OVI (VCRD vector 66) with TIER.OVIE.
    * Compare match: OCRA H'40 with CCLRA, OCRB H'20: OCFA and OCFB set, FRC never
      passes H'40, OCI (VCRC vector 67) requested with OCIAE.
---------------------------------------------------------------------------------------*/
/* trace-args: +FTI_FALL_AT=200 +FTI_RISE_AT=800 */
#include "sh2_test.inc"

#define FRT     0xFFFFFE10
#define CNTOVI  0x000E0500
#define CNTOCI  0x000E0504
#define CNTICI  0x000E0508

/* r8 = FRT base; register offsets: 0 TIER 1 FTCSR 2 FRCH 3 FRCL 4 OCRH 5 OCRL 6 TCR
   7 TOCR 8 ICRH 9 ICRL */
.macro RB off, val, code
        mov.b   @(\off, r8), r0
        extu.b  r0, r0
        CHECK   r0, \val, \code
.endm

.macro WB off, val
        mov     #\val, r0
        mov.b   r0, @(\off, r8)
.endm

/* RD16 hi: read a 16-bit register high byte first, into r2 */
.macro RD16 hi
        mov.b   @(\hi, r8), r0
        extu.b  r0, r2
        shll8   r2
        mov.b   @(\hi + 1, r8), r0
        extu.b  r0, r0
        or      r0, r2
.endm

.macro R16 hi, val, code
        RD16    \hi
        CHECK   r2, \val, \code
.endm

.macro W16 hi, val
        LI      \val, r2
        mov     r2, r0
        shlr8   r0
        mov.b   r0, @(\hi, r8)
        mov     r2, r0
        mov.b   r0, @(\hi + 1, r8)
.endm

/* WAITF mask: loop until FTCSR & mask is non-zero (FTCSR in r0) */
.macro WAITF mask
805:    mov.b   @(1, r8), r0
        tst     #\mask, r0
        bt      805b
.endm

_start:
        LI      FRT, r8
        WB      6, 3                    /* TCR: CKS = 3, FRC stopped */
        W16     2, 0x1234               /* FRC = H'1234 for the first capture */

        /* Reset values (FRC has counted a little before it stopped) */
        RB      0, 0x01, 1              /* TIER */
        RB      7, 0xE0, 2              /* TOCR */
        R16     4, 0xFFFF, 3            /* OCRA */
        R16     8, 0x0000, 4            /* ICR */
        RB      6, 0x03, 5              /* TCR */
        R16     2, 0x1234, 6            /* FRC, stopped */

        /* Input capture, falling edge (IEDG = 0) at instruction 200 */
        WAITF   0x80
        R16     8, 0x1234, 7            /* ICR = FRC at the edge */
        RB      1, 0x80, 8              /* ICF (read as 1) */
        WB      1, 0x7E                 /* ICF = 0 (read as 1): clears it; CCLRA 0 */
        RB      1, 0x00, 9

        /* Writable bits */
        WB      0, 0xFF
        RB      0, 0x8F, 10
        WB      0, 0x00
        RB      0, 0x01, 11
        WB      6, 0xFF
        RB      6, 0x83, 12
        WB      7, 0xFF
        RB      7, 0xF3, 13             /* OCRS = 1 now */
        WB      7, 0x00
        RB      7, 0xE0, 14

        /* TEMP, FRC stopped */
        WB      6, 3
        W16     2, 0xAA55
        R16     2, 0xAA55, 15
        mov.b   @(2, r8), r0            /* FRC high: TEMP = H'55 */
        mov     #0x77, r0
        mov.b   r0, @(3, r8)            /* FRC low: FRC = TEMP:H'77 */
        R16     2, 0x5577, 16
        W16     4, 0x1357               /* OCRA */
        WB      7, 0x10                 /* OCRS = 1 */
        W16     4, 0x2468               /* OCRB */
        R16     4, 0x2468, 17
        WB      7, 0x00
        R16     4, 0x1357, 18

        /* Input capture, rising edge, by interrupt (bench: instruction 500) */
        LI      vtab, r1
        ldc     r1, vbr
        LI      0xFFFFFE60, r1          /* IPRB: FRT level 5 */
        LI      0x0500, r0
        mov.w   r0, @r1
        LI      0xFFFFFE66, r1          /* VCRC: ICI 68, OCI 67 */
        LI      0x4443, r0
        mov.w   r0, @r1
        LI      0xFFFFFE68, r1          /* VCRD: OVI 66 */
        LI      0x4200, r0
        mov.w   r0, @r1
        W16     2, 0x4321
        WB      6, 0x83                 /* IEDG = 1, FRC stopped */
        WB      0, 0x81                 /* ICIE */
        mov     #0, r0
        ldc     r0, sr
806:    LI      CNTICI, r1
        mov.l   @r1, r0
        tst     r0, r0
        bt      806b
        R16     8, 0x4321, 19
        RB      1, 0x00, 20             /* the handler cleared ICF */

        /* Counting at phi/8 */
        WB      0, 0x01
        W16     2, 0
        WB      6, 0                    /* phi/8 */
        mov.b   @(2, r8), r0            /* FRC, high then low */
        extu.b  r0, r3
        shll8   r3
        mov.b   @(3, r8), r0
        extu.b  r0, r0
        or      r0, r3
        mov     #40, r4
807:    dt      r4
        bf      807b
        mov.b   @(2, r8), r0
        extu.b  r0, r5
        shll8   r5
        mov.b   @(3, r8), r0
        extu.b  r0, r0
        or      r0, r5
        cmp/hi  r3, r5
        bt      808f
        FAIL    21                      /* FRC did not grow */
808:
        /* Overflow from H'FFF0: OVF, then OVI */
        W16     2, 0xFFF0
        WAITF   0x02
        mov.b   @(2, r8), r0
        extu.b  r0, r0
        CHECK   r0, 0, 22               /* FRC wrapped to H'00xx */
        WB      1, 0x00                 /* clears OVF (it was read as 1) */
        RB      1, 0x00, 23
        WB      0, 0x03                 /* OVIE */
        W16     2, 0xFFF0
809:    LI      CNTOVI, r1
        mov.l   @r1, r0
        tst     r0, r0
        bt      809b
        WB      0, 0x01

        /* Compare match: OCRA H'40 with CCLRA, OCRB H'20 */
        W16     4, 0x0040
        WB      7, 0x10
        W16     4, 0x0020
        WB      7, 0x00
        W16     2, 0
        WB      1, 0x01                 /* CCLRA */
        WAITF   0x08
        WAITF   0x04
        mov     #16, r4
810:    RD16    2                       /* FRC */
        mov     #0x41, r1
        cmp/hs  r1, r2
        bf      811f
        FAIL    24                      /* FRC passed OCRA */
811:    dt      r4
        bf      810b
        mov.b   @(1, r8), r0            /* read the flags as 1 */
        WB      1, 0x01                 /* clear OCFA, OCFB; keep CCLRA */
        WB      0, 0x09                 /* OCIAE */
812:    LI      CNTOCI, r1
        mov.l   @r1, r0
        mov     #2, r1
        cmp/hs  r1, r0
        bf      812b                    /* two compare-match interrupts */
        WB      0, 0x01
        WB      6, 3                    /* stop */
        DONE

/* FHND vec, cnt, mask: count, then clear the FTCSR flags not in mask */
.macro FHND vec, cnt, mask
h_frt\vec:
        mov.l   r0, @-r15
        mov.l   r1, @-r15
        LI      \cnt, r1
        mov.l   @r1, r0
        add     #1, r0
        mov.l   r0, @r1
        LI      FRT, r1
        mov.b   @(1, r1), r0
        and     #\mask, r0
        mov.b   r0, @(1, r1)
        mov.l   @r15+, r1
        mov.l   @r15+, r0
        rte
        nop
.endm

        FHND    66, CNTOVI, 0xFD
        FHND    67, CNTOCI, 0xF3
        FHND    68, CNTICI, 0x7F

        .balign 4
vtab:
        .rept   9
        .long   h_bad                   /* 0-8 */
        .endr
        .long   h_9                     /* 9: address error */
        .rept   56
        .long   h_bad                   /* 10-65 */
        .endr
        .long   h_frt66, h_frt67, h_frt68   /* OVI, OCI, ICI */
        .rept   59
        .long   h_bad                   /* 69-127 */
        .endr
