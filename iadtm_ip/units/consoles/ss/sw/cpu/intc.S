/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
  File:   intc.S
  Saturn Gate 2: the SH7604 interrupt controller's registers and arbitration (HM
  section 5).
    * Every INTC register by 16-bit access: all ones written, the writable bits read
      back (HM 5.3; IPRA H'FFF0, IPRB H'FF00, VCRA-VCRC and VCRWDT H'7F7F, VCRD H'7F00,
      ICR's NMIE and VECMD, with NMIL reading the pin, high here); distinct values in
      all of them at once (no aliasing); byte access to IPRA's two halves; VCRDMA0/1
      by 32-bit access (bits 7-0).
    * A tie between IRL 10 (the bench raises it early, masked at SR.I 15) and the
      DIVU at IPRA level 10 (OVFI, vector 70): IRL wins (HM 5.4: IRL before a module on
      the same level) and takes the auto vector 69; when it returns, the DIVU's
      request is taken. The handlers log the order.
---------------------------------------------------------------------------------------*/
/* trace-args: +IRL_AT=20 +IRL_LVL=10 */
/* timing: skip the DIVU's 39-clock wait is not in the pipeline model (Gate 13) */
#include "sh2_test.inc"

#define DIVU    0xFFFFFF00
#define LOGP    0x000E0500
#define LOG     0x000E0504

/* R16 addr, write, expect, code: 16-bit write, then the 16-bit read must give expect */
.macro R16 addr, wval, expect, code
        LI      \addr, r1
        LI      \wval, r0
        mov.w   r0, @r1
        mov.w   @r1, r0
        extu.w  r0, r0
        CHECK   r0, \expect, \code
.endm

/* RD16 addr, expect, code */
.macro RD16 addr, expect, code
        LI      \addr, r1
        mov.w   @r1, r0
        extu.w  r0, r0
        CHECK   r0, \expect, \code
.endm

.macro WR16 addr, wval
        LI      \addr, r1
        LI      \wval, r0
        mov.w   r0, @r1
.endm

_start:
        /* Writable bits */
        R16     0xFFFFFEE2, 0xFFFF, 0xFFF0, 1      /* IPRA */
        R16     0xFFFFFE60, 0xFFFF, 0xFF00, 2      /* IPRB */
        R16     0xFFFFFE62, 0xFFFF, 0x7F7F, 3      /* VCRA */
        R16     0xFFFFFE64, 0xFFFF, 0x7F7F, 4      /* VCRB */
        R16     0xFFFFFE66, 0xFFFF, 0x7F7F, 5      /* VCRC */
        R16     0xFFFFFE68, 0xFFFF, 0x7F00, 6      /* VCRD */
        R16     0xFFFFFEE4, 0xFFFF, 0x7F7F, 7      /* VCRWDT */
        R16     0xFFFFFEE0, 0xFFFF, 0x8101, 8      /* ICR: NMIL (pin), NMIE, VECMD */
        R16     0xFFFFFEE0, 0x0000, 0x8000, 9

        /* Distinct values everywhere, then read them all */
        WR16    0xFFFFFEE2, 0x3450
        WR16    0xFFFFFE60, 0x1200
        WR16    0xFFFFFE62, 0x0102
        WR16    0xFFFFFE64, 0x0304
        WR16    0xFFFFFE66, 0x0506
        WR16    0xFFFFFE68, 0x0700
        WR16    0xFFFFFEE4, 0x0809
        RD16    0xFFFFFEE2, 0x3450, 10
        RD16    0xFFFFFE60, 0x1200, 11
        RD16    0xFFFFFE62, 0x0102, 12
        RD16    0xFFFFFE64, 0x0304, 13
        RD16    0xFFFFFE66, 0x0506, 14
        RD16    0xFFFFFE68, 0x0700, 15
        RD16    0xFFFFFEE4, 0x0809, 16
        RD16    0xFFFFFEE0, 0x8000, 17

        /* Bytes: IPRA's high byte (H'FEE2) and low byte (H'FEE3, bits 3-0 read 0) */
        LI      0xFFFFFEE2, r1
        mov     #0x5A, r0
        mov.b   r0, @r1
        mov     #-1, r0
        mov.b   r0, @(1, r1)
        mov.b   @r1, r0
        extu.b  r0, r0
        CHECK   r0, 0x5A, 18
        mov.b   @(1, r1), r0
        extu.b  r0, r0
        CHECK   r0, 0xF0, 19
        RD16    0xFFFFFEE2, 0x5AF0, 20

        /* VCRDMA0/1: 32-bit, bits 7-0 */
        LI      0xFFFFFFA0, r1
        mov     #-1, r0
        mov.l   r0, @r1
        mov.l   r0, @(8, r1)
        mov.l   @r1, r2
        CHECK   r2, 0xFF, 21
        mov.l   @(8, r1), r2
        CHECK   r2, 0xFF, 22

        /* Clear the IPRs, then the tie: IRL 10 (pending since instruction 20, masked
           at SR.I 15) and the DIVU at level 10 */
        WR16    0xFFFFFEE2, 0
        WR16    0xFFFFFE60, 0
        LI      LOG, r0
        LI      LOGP, r1
        mov.l   r0, @r1
        LI      vtab, r1
        ldc     r1, vbr
        LI      DIVU, r8
        mov     #70, r1
        mov.l   r1, @(12, r8)           /* VCRDIV */
        mov     #2, r1
        mov.l   r1, @(8, r8)            /* OVFIE */
        WR16    0xFFFFFEE2, 0xA000      /* DIVU level 10 */
        mov     #0, r1
        mov.l   r1, @(0, r8)
        mov     #1, r1
        mov.l   r1, @(4, r8)            /* 1 / 0: overflow */
        mov.l   @(8, r8), r2            /* waits for the end */
        CHECK   r2, 3, 23
        LI      0x90, r0
        ldc     r0, sr                  /* SR.I = 9: both are above it */
        nop
        nop
        nop
        nop
        CHECKM  LOGP, LOG + 8, 24       /* two interrupts */
        CHECKM  LOG, 69, 25             /* IRL 10's auto vector first */
        CHECKM  LOG + 4, 70, 26         /* then the DIVU */
        DONE

/* LOGV vec: append vec to the log; for 70 also clear DVCR.OVF */
.macro LOGV vec
h_log\vec:
        mov.l   r0, @-r15
        mov.l   r1, @-r15
        LI      LOGP, r1
        mov.l   @r1, r0
        mov.l   r2, @-r15
        mov     #\vec, r2
        mov.l   r2, @r0
        add     #4, r0
        mov.l   r0, @r1
        .if \vec == 70
        LI      DIVU, r1
        mov     #2, r0
        mov.l   r0, @(8, r1)            /* OVF = 0 */
        .endif
        mov.l   @r15+, r2
        mov.l   @r15+, r1
        mov.l   @r15+, r0
        rte
        nop
.endm

        LOGV    69
        LOGV    70

        .balign 4
vtab:
        .rept   9
        .long   h_bad                   /* 0-8 */
        .endr
        .long   h_9                     /* 9: address error */
        .rept   59
        .long   h_bad                   /* 10-68 */
        .endr
        .long   h_log69                 /* 69: IRL 10 and 11 auto vector */
        .long   h_log70                 /* 70: DIVU OVFI */
        .rept   57
        .long   h_bad                   /* 71-127 */
        .endr
