/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf
  File:   snd_pcm.S

  Saturn Gate 7 step 3 (doc/SS_GATE7.md): starts the 68000's sw/snd/snd_pcm.s (attached
  at H'4000 of the BIOS slot by mk_ss_rom.py --attach) and waits for it. The checks are
  the bench's: it logs the SCSP's samples for sw/tools/scsp_ref.py (make scsp_samples).

    1. Copy the 68000's program to sound RAM.
    2. SNDON; wait for its RESULT = H'600D.
  Results: STAT_M = 1, else H'100 + the check's number; an exception writes H'7E.
---------------------------------------------------------------------------------------*/

#define SHARED  0x26000100              /* WRAM-H offset H'100, cache-through */
#define STAT_M  (SHARED + 0x0C)
#define PHASE   (SHARED + 0x10)

#define SMPC    0x20100000
#define OREG(n) (SMPC + 0x21 + 2 * (n))
#define COMREG  (SMPC + 0x1F)
#define SF      (SMPC + 0x63)

#define SCU     0x25FE0000
#define IMS     (SCU + 0xA0)
#define IST     (SCU + 0xA4)

#define ATTACH  0x20004000
#define SRAM    0x25A00000
#define SREGS   0x25B00000
#define RUNS    (SRAM + 0x7FF00)        /* RUNS.w RESULT.w */

#define MSTACK  0x060F0000

.macro LI val, reg
        mov.l   801f,\reg
        bra     802f
        nop
        .balign 4
801:    .long   \val
802:
.endm

/* FAIL code: STAT_M = code, then sleep */
.macro FAIL code
        LI      STAT_M, r1
        LI      \code, r0
        mov.l   r0, @r1
        sleep
        nop
.endm

/* STEP n: PHASE = n (for the bench's log) */
.macro STEP n
        LI      PHASE, r1
        LI      \n, r0
        mov.l   r0, @r1
.endm

/* WB addr, val: one byte */
.macro WB addr, val
        LI      \addr, r1
        LI      \val, r0
        mov.b   r0, @r1
.endm

/* CHECKB addr, mask, val, code: (byte at addr & mask) == val, else FAIL code */
.macro CHECKB addr, mask, val, code
        LI      \addr, r1
        mov.b   @r1, r0
        LI      \mask, r2
        and     r2, r0
        LI      \val, r2
        cmp/eq  r2, r0
        bt      803f
        FAIL    \code
803:
.endm

/* CHECKL addr, val, code: the longword at addr == val */
.macro CHECKL addr, val, code
        LI      \addr, r1
        mov.l   @r1, r0
        LI      \val, r2
        cmp/eq  r2, r0
        bt      804f
        FAIL    \code
804:
.endm

/* CHECKW addr, val, code: the word at addr == val (zero-extended) */
.macro CHECKW addr, val, code
        LI      \addr, r1
        mov.w   @r1, r0
        extu.w  r0, r0
        LI      \val, r2
        cmp/eq  r2, r0
        bt      807f
        FAIL    \code
807:
.endm

/* CMD cmd, code: wait for SF = 0, set SF, write COMREG, wait for SF = 0, OREG31 = cmd */
.macro CMD cmd, code
        LI      SF, r1
805:    mov.b   @r1, r0
        tst     #1, r0
        bf      805b
        mov     #1, r0
        mov.b   r0, @r1
        WB      COMREG, \cmd
        LI      SF, r1
806:    mov.b   @r1, r0
        tst     #1, r0
        bf      806b
        CHECKB  OREG(31), 0xFF, \cmd, \code
.endm


/* WAIT addr, mask, val, code: (the word at addr & mask) == val within 8,000,000 rounds */
.macro WAITW addr, mask, val, code
        LI      8000000, r9
        LI      \addr, r1
        LI      \mask, r2
        LI      \val, r3
809:    mov.w   @r1, r0
        and     r2, r0
        cmp/eq  r3, r0
        bt      810f
        dt      r9
        bf      809b
        FAIL    \code
810:
.endm

        .text
        .global _start
vectors:
        .long   _start, MSTACK          /* 0, 1: power-on PC, SP */
        .rept   0x44                    /* 2-H'45 */
        .long   fault
        .endr
        .long   fault
        .rept   128 - 0x47
        .long   fault
        .endr

_start:
        LI      MSTACK, r15
        STEP    1                       /* 1: the 68000's program to sound RAM */
        LI      ATTACH, r1
        mov.l   @r1+, r3
        add     #3, r3
        shlr2   r3
        tst     r3, r3
        bf      1f
        FAIL    0x101
1:      LI      SRAM, r2
2:      mov.l   @r1+, r0
        mov.l   r0, @r2
        dt      r3
        bf/s    2b
        add     #4, r2
        LI      RUNS, r1                /* RUNS = 0, RESULT = 0 */
        mov     #0, r0
        mov.l   r0, @r1

        STEP    2                       /* 2: SNDON; the 68000 plays */
        CMD     0x06, 0x102
        WAITW   RUNS + 2, 0xFFFF, 0x600D, 0x103

        LI      STAT_M, r1
        mov     #1, r0
        mov.l   r0, @r1
4:      bra     4b
        nop

fault:
        LI      STAT_M, r1
        mov     #0x7E, r0
        mov.l   r0, @r1
        sleep
        nop
