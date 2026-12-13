/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
  File:   bsc.S
  Saturn Gate 2: the SH7604 bus state controller's registers (HM section 7.2).
    * Reset values by longword read (upper half 0): BCR1 H'03F0 (MASTER 0: master),
      BCR2 H'00FC, WCR H'AAFF, MCR 0, RTCSR 0, RTCNT 0, RTCOR 0; a 16-bit read at the
      address + 2 gives the register, at the address 0.
    * Only a longword write with H'A55A in the upper half writes (HM 7.1.4): without
      the key, or as a 16-bit write, nothing changes. Writable bits: BCR1 H'1FF7,
      BCR2 H'00FC, WCR H'FFFF, MCR H'FEFC, RTCOR H'FF.
    * Refresh timer: RTCOR H'10 at CLK/4: CMF sets, RTCNT stays below RTCOR; CMF
      clears when read as 1, then written 0; CMI (IPRA's level 4, VCRWDT bits 6-0
      vector 70) with CMIE.
---------------------------------------------------------------------------------------*/
#include "sh2_test.inc"

#define BSC     0xFFFFFFE0
#define CNTCMI  0x000E0500

/* r8 = BSC base; longword registers 0 BCR1 4 BCR2 8 WCR 12 MCR 16 RTCSR 20 RTCNT
   24 RTCOR */
.macro RL off, val, code
        mov.l   @(\off, r8), r2
        CHECK   r2, \val, \code
.endm

.macro WL off, val
        LI      \val, r2
        mov.l   r2, @(\off, r8)
.endm

_start:
        LI      BSC, r8
        RL      0, 0x03F0, 1
        RL      4, 0x00FC, 2
        RL      8, 0xAAFF, 3
        RL      12, 0x0000, 4
        RL      16, 0x0000, 5
        RL      20, 0x0000, 6
        RL      24, 0x0000, 7
        mov.w   @(2, r8), r0            /* BCR1 by 16-bit read */
        extu.w  r0, r0
        CHECK   r0, 0x03F0, 8
        mov.w   @(0, r8), r0
        CHECK   r0, 0, 9

        /* The key */
        WL      8, 0x0000FFFF           /* no key */
        RL      8, 0xAAFF, 10
        LI      0x1234, r0
        mov.w   r0, @(10, r8)           /* a 16-bit write */
        RL      8, 0xAAFF, 11
        WL      0, 0xA55AFFFF
        RL      0, 0x1FF7, 12
        WL      4, 0xA55AFFFF
        RL      4, 0x00FC, 13
        WL      8, 0xA55AFFFF
        RL      8, 0xFFFF, 14
        WL      12, 0xA55AFFFF
        RL      12, 0xFEFC, 15
        WL      24, 0xA55AFFFF
        RL      24, 0x00FF, 16
        WL      0, 0xA55A03F0           /* back to the reset values */
        WL      8, 0xA55AAAFF
        WL      12, 0xA55A0000

        /* Refresh timer: RTCOR H'10, CLK/4 */
        WL      24, 0xA55A0010
        WL      20, 0xA55A0000
        WL      16, 0xA55A0008          /* CKS = 1 */
817:    mov.l   @(16, r8), r0           /* CMF (read as 1) */
        tst     #0x80, r0
        bt      817b
        mov     #8, r4
818:    mov.l   @(20, r8), r2
        mov     #0x10, r1
        cmp/hs  r1, r2
        bf      819f
        FAIL    17                      /* RTCNT reached RTCOR */
819:    dt      r4
        bf      818b
        WL      16, 0xA55A0008          /* CMF = 0: clears it */
        mov.l   @(16, r8), r2
        LI      0xFF, r1                /* RTCSR's low byte; CMF may set again later */
        and     r1, r2
        mov     #0x08, r1
        cmp/eq  r1, r2
        bt      820f
        mov     #0x88, r1               /* or it already counted to RTCOR again */
        cmp/eq  r1, r2
        bt      820f
        FAIL    18
820:
        /* CMI */
        LI      vtab, r1
        ldc     r1, vbr
        LI      0xFFFFFEE2, r1          /* IPRA: WDT/BSC level 4 */
        LI      0x0040, r0
        mov.w   r0, @r1
        LI      0xFFFFFEE4, r1          /* VCRWDT: CMI 70 */
        mov     #70, r0
        mov.w   r0, @r1
        mov.l   @(16, r8), r0           /* read CMF */
        WL      16, 0xA55A0048          /* clear CMF, CMIE, CLK/4 */
        mov     #0, r0
        ldc     r0, sr
821:    LI      CNTCMI, r1
        mov.l   @r1, r0
        tst     r0, r0
        bt      821b
        RL      16, 0x0000, 19          /* the handler stopped it and cleared CMF */
        DONE

h_cmi:
        mov.l   r0, @-r15
        mov.l   r1, @-r15
        LI      CNTCMI, r1
        mov.l   @r1, r0
        add     #1, r0
        mov.l   r0, @r1
        LI      BSC, r1
        mov.l   @(16, r1), r0           /* CMF read as 1 */
        LI      0xA55A0000, r0          /* CMF = 0, CMIE = 0, stopped */
        mov.l   r0, @(16, r1)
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
        .long   h_cmi                   /* 70: BSC CMI */
        .rept   57
        .long   h_bad                   /* 71-127 */
        .endr
