/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
  File:   stubs.S
  Saturn Gate 2: the SH7604 registers kept without their function (hit_sh2_stubs).
    * SCI (HM 13.2): reset values SMR 0, BRR H'FF, SCR 0, TDR H'FF, SSR H'84, RDR 0;
      SMR, BRR, SCR and TDR read back what is written; SSR stays H'84 (the
      transmitter always empty) and RDR 0.
    * SBYCR (H'FFFFFE91): 0 at reset (VERIFY G), bit 5 reads 0.
    * UBC (HM table 6.1): 0 at reset; 32-bit and 16-bit access to the register pairs;
      BBRA, BBRB and BRCR by 32-bit access read their halfword and 0 after it.
---------------------------------------------------------------------------------------*/
#include "sh2_test.inc"

.macro RB addr, val, code
        LI      \addr, r1
        mov.b   @r1, r0
        extu.b  r0, r0
        CHECK   r0, \val, \code
.endm

.macro WB addr, val
        LI      \addr, r1
        LI      \val, r0
        mov.b   r0, @r1
.endm

.macro RW addr, val, code
        LI      \addr, r1
        mov.w   @r1, r0
        extu.w  r0, r0
        CHECK   r0, \val, \code
.endm

.macro RL addr, val, code
        LI      \addr, r1
        mov.l   @r1, r2
        CHECK   r2, \val, \code
.endm

.macro WL addr, val
        LI      \addr, r1
        LI      \val, r2
        mov.l   r2, @r1
.endm

_start:
        /* SCI */
        RB      0xFFFFFE00, 0x00, 1
        RB      0xFFFFFE01, 0xFF, 2
        RB      0xFFFFFE02, 0x00, 3
        RB      0xFFFFFE03, 0xFF, 4
        RB      0xFFFFFE04, 0x84, 5
        RB      0xFFFFFE05, 0x00, 6
        WB      0xFFFFFE00, 0x12
        WB      0xFFFFFE01, 0x34
        WB      0xFFFFFE02, 0x56
        WB      0xFFFFFE03, 0x78
        WB      0xFFFFFE04, 0x00
        RB      0xFFFFFE00, 0x12, 7
        RB      0xFFFFFE01, 0x34, 8
        RB      0xFFFFFE02, 0x56, 9
        RB      0xFFFFFE03, 0x78, 10
        RB      0xFFFFFE04, 0x84, 11

        /* SBYCR */
        RB      0xFFFFFE91, 0x00, 12
        WB      0xFFFFFE91, 0xFF
        RB      0xFFFFFE91, 0xDF, 13
        WB      0xFFFFFE91, 0x00

        /* UBC */
        RL      0xFFFFFF40, 0, 14
        WL      0xFFFFFF40, 0x12345678  /* BARAH, BARAL */
        RL      0xFFFFFF40, 0x12345678, 15
        RW      0xFFFFFF42, 0x5678, 16
        LI      0xFFFFFF46, r1
        LI      0xBEEF, r0
        mov.w   r0, @r1                 /* BAMRAL by 16 bits */
        RL      0xFFFFFF44, 0x0000BEEF, 17
        WL      0xFFFFFF48, 0xFFFFFFFF  /* BBRA: its halfword, then 0 */
        RL      0xFFFFFF48, 0xFFFF0000, 18
        WL      0xFFFFFF70, 0xCAFEF00D  /* BDRBH, BDRBL */
        RL      0xFFFFFF70, 0xCAFEF00D, 19
        LI      0xFFFFFF78, r1
        LI      0x1357, r0
        mov.w   r0, @r1                 /* BRCR */
        RW      0xFFFFFF78, 0x1357, 20
        RL      0xFFFFFF60, 0, 21       /* untouched */
        DONE
