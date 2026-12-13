/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
  File:   wdt.S
  Saturn Gate 2: the SH7604 watchdog timer (HM section 12).
    * Reset values: WTCSR H'18, WTCNT 0, RSTCSR H'1F (byte reads at H'FE80, FE81,
      FE83).
    * Keyed word writes (HM 12.2.4): H'5Axx to H'FE80 writes WTCNT, H'A5xx WTCSR; any
      other key does nothing. TME = 0 clears WTCNT.
    * Interval mode: from H'F0 at phi/2 WTCNT overflows and sets OVF. OVF written 0
      without being read as 1 stays set; read as 1, then written 0, it clears.
    * ITI: IPRA's WDT level 3, VCRWDT vector 69; the handler clears OVF and stops
      the timer.
    * Watchdog mode (WT/IT = 1): the overflow sets RSTCSR.WOVF, not OVF, and requests
      nothing; H'A500 to H'FE82 clears WOVF after it is read; H'5Axx sets RSTE and
      RSTS from bits 6-5. (The internal reset is not modelled; RSTE stays 0 while the
      timer runs.)
---------------------------------------------------------------------------------------*/
#include "sh2_test.inc"

#define WDT     0xFFFFFE80
#define CNTITI  0x000E0500

/* r8 = WDT base */
.macro RB off, val, code
        mov.b   @(\off, r8), r0
        extu.b  r0, r0
        CHECK   r0, \val, \code
.endm

/* WW off, word: a word write (r0) */
.macro WW off, val
        LI      \val, r0
        mov.w   r0, @(\off, r8)
.endm

.macro WAITOVF
813:    mov.b   @(0, r8), r0
        tst     #0x80, r0
        bt      813b
.endm

_start:
        LI      WDT, r8
        RB      0, 0x18, 1              /* WTCSR */
        RB      1, 0x00, 2              /* WTCNT */
        RB      3, 0x1F, 3              /* RSTCSR */

        /* Keys */
        WW      0, 0x5A55
        RB      1, 0x55, 4
        WW      0, 0x1266               /* no key: nothing */
        RB      1, 0x55, 5
        RB      0, 0x18, 6
        WW      0, 0xA527               /* TME, CKS = 7 */
        RB      0, 0x3F, 7
        WW      0, 0xA507               /* TME = 0: WTCNT cleared */
        RB      0, 0x1F, 8
        RB      1, 0x00, 9

        /* Interval mode overflow at phi/2 from H'F0 */
        WW      0, 0x5AF0
        WW      0, 0xA520               /* TME, interval, phi/2 */
        WAITOVF                         /* OVF read as 1 */
        WW      0, 0xA500               /* OVF = 0, TME = 0: clears and stops */
        RB      0, 0x18, 10
        WW      0, 0x5AF0
        WW      0, 0xA520
        mov     #100, r4                /* overflow without reading WTCSR */
814:    dt      r4
        bf      814b
        WW      0, 0xA520               /* OVF = 0, but it was not read as 1 */
        RB      0, 0xB8, 11             /* still set (and read as 1 now) */
        WW      0, 0xA500
        RB      0, 0x18, 12

        /* ITI */
        LI      vtab, r1
        ldc     r1, vbr
        LI      0xFFFFFEE2, r1          /* IPRA: WDT level 3 */
        LI      0x0030, r0
        mov.w   r0, @r1
        LI      0xFFFFFEE4, r1          /* VCRWDT: ITI 69 */
        LI      0x4500, r0
        mov.w   r0, @r1
        mov     #0, r0
        ldc     r0, sr
        WW      0, 0x5AF0
        WW      0, 0xA520
815:    LI      CNTITI, r1
        mov.l   @r1, r0
        tst     r0, r0
        bt      815b
        RB      0, 0x18, 13             /* the handler cleared OVF and stopped it */
        LI      0xF0, r0
        ldc     r0, sr

        /* Watchdog mode */
        WW      0, 0x5AF0
        WW      0, 0xA560               /* WT/IT = 1, TME, phi/2 */
816:    mov.b   @(3, r8), r0            /* RSTCSR.WOVF */
        tst     #0x80, r0
        bt      816b
        WW      0, 0xA540               /* stop, keep WT/IT */
        RB      0, 0x58, 14             /* OVF not set in watchdog mode */
        RB      3, 0x9F, 15
        WW      2, 0xA500               /* clear WOVF (read as 1) */
        RB      3, 0x1F, 16
        WW      2, 0x5A60               /* RSTE, RSTS */
        RB      3, 0x7F, 17
        WW      2, 0x5A00
        RB      3, 0x1F, 18
        CHECKM  CNTITI, 1, 19
        DONE

h_iti:
        mov.l   r0, @-r15
        mov.l   r1, @-r15
        LI      CNTITI, r1
        mov.l   @r1, r0
        add     #1, r0
        mov.l   r0, @r1
        LI      WDT, r1
        mov.b   @(0, r1), r0            /* OVF read as 1 */
        LI      0xA500, r0              /* OVF = 0, TME = 0 */
        mov.w   r0, @(0, r1)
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
        .rept   59
        .long   h_bad                   /* 10-68 */
        .endr
        .long   h_iti                   /* 69: WDT ITI */
        .rept   58
        .long   h_bad                   /* 70-127 */
        .endr
