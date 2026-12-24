/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf
  File:   snd.S

  Saturn Gate 7 step 1 (doc/SS_GATE7.md): the sound CPU, run by the master SH-2 from the
  BIOS slot of the whole ss top (hvl/ss_scu_sys_tb.sv, make snd_cpu). The 68000's own
  program (sw/snd/snd_test.s) is attached to this one by mk_ss_rom.py --attach at
  H'4000 of the slot: its length in bytes, then the program.

    1. Copy the 68000's program to sound RAM at H'000000, in longwords (the SH-2 must
       not use byte accesses: manual 1.1). Clear its shared words; ECHO_IN = H'C35A.
    2. SNDON. While the 68000 runs, write and read back 256 longwords at sound RAM
       H'020000 (both masters on sound RAM), until RESULT is not 0.
    3. RESULT = H'600D, RUNS = 1, ECHO_OUT = H'3CA5; what the 68000 wrote is there for the
       SH-2 too: the first two of its words (H'010000), its COEF 1 word (H'05B00702) and
       its longword over MADRS 0-1 (H'05B00780).
    4. SNDOFF, then clear RESULT (a word write) and wait: the 68000, held in reset,
       writes nothing.
    5. SNDON again: RESULT = H'600D and RUNS = 2 (it began again from its reset vector).
  Results: STAT_M = 1 when everything passed, else H'100 + the check's number; any
  exception writes H'7E. The bench logs the 68000's RESULT and STEP on failure.
---------------------------------------------------------------------------------------*/

#define SHARED  0x26000100              /* WRAM-H offset H'100, cache-through */
#define STAT_M  (SHARED + 0x0C)
#define PHASE   (SHARED + 0x10)         /* for the bench: the step running */

#define SMPC    0x20100000
#define OREG(n) (SMPC + 0x21 + 2 * (n))
#define COMREG  (SMPC + 0x1F)
#define SF      (SMPC + 0x63)

#define ATTACH  0x20004000              /* the 68000's program: length, then bytes */
#define SRAM    0x25A00000              /* sound RAM, cache-through */
#define SREGS   0x25B00000              /* the SCSP's registers */
#define RUNS    (SRAM + 0x7FF00)        /* RUNS.w RESULT.w: one longword */
#define ECHO    (SRAM + 0x7FF04)        /* ECHO_IN.w ECHO_OUT.w */
#define SPARE   (SRAM + 0x20000)        /* the SH-2's own block */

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

/* WAIT_RESULT code: run the SH-2's own sound RAM block until RESULT (the low word of
   the RUNS longword) is not 0; FAIL code after 2000 rounds */
.macro WAIT_RESULT code
        LI      2000, r9
808:    bsr     spare
        nop
        LI      RUNS, r1
        mov.l   @r1, r0
        extu.w  r0, r0
        tst     r0, r0
        bf      809f
        dt      r9
        bf      808b
        FAIL    \code
809:
.endm

        .text
        .global _start
vectors:
        .long   _start, MSTACK          /* 0, 1: power-on PC, SP */
        .rept   126                     /* 2-127 */
        .long   fault
        .endr

_start:
        LI      MSTACK, r15
        STEP    1                       /* 1: the 68000's program to sound RAM */
        LI      ATTACH, r1
        mov.l   @r1+, r3                /* length in bytes */
        add     #3, r3
        shlr2   r3                      /* longwords */
        tst     r3, r3
        bf      1f
        FAIL    0x101                   /* nothing attached */
1:      LI      SRAM, r2
2:      mov.l   @r1+, r0
        mov.l   r0, @r2
        dt      r3
        bf/s    2b
        add     #4, r2
        LI      RUNS, r1                /* RUNS = 0, RESULT = 0 */
        mov     #0, r0
        mov.l   r0, @r1
        LI      ECHO, r1
        LI      0xC35A0000, r0
        mov.l   r0, @r1
        CHECKL  SRAM + 0x404, 0x52790007, 0x102 /* the program's 2nd instruction */

        STEP    2                       /* 2: SNDON */
        CMD     0x06, 0x103
        WAIT_RESULT 0x104

        STEP    3                       /* 3: what the 68000 did */
        CHECKL  RUNS, 0x0001600D, 0x105
        CHECKL  ECHO, 0xC35A3CA5, 0x106
        CHECKL  SRAM + 0x10000, 0x12342345, 0x107
        CHECKW  SREGS + 0x702, 0x1230, 0x108
        CHECKL  SREGS + 0x780, 0x0ABC0DEF, 0x109

        STEP    4                       /* 4: SNDOFF holds it */
        CMD     0x07, 0x10A
        LI      RUNS + 2, r1            /* RESULT = 0 */
        mov     #0, r0
        mov.w   r0, @r1
        LI      200, r9
3:      bsr     spare
        nop
        dt      r9
        bf      3b
        CHECKL  RUNS, 0x00010000, 0x10B

        STEP    5                       /* 5: SNDON again, from reset */
        CMD     0x06, 0x10C
        WAIT_RESULT 0x10D
        CHECKL  RUNS, 0x0002600D, 0x10E /* a second start */

        LI      STAT_M, r1
        mov     #1, r0
        mov.l   r0, @r1
4:      bra     4b
        nop

/* spare: write 16 longwords at SPARE (a pattern of r9), read them back; FAIL H'1F0 */
spare:
        LI      SPARE, r4
        mov     r9, r5
        mov     #16, r6
5:      mov.l   r5, @r4
        add     #4, r4
        dt      r6
        bf/s    5b
        add     #0x55, r5
        LI      SPARE, r4
        mov     r9, r5
        mov     #16, r6
6:      mov.l   @r4+, r0
        cmp/eq  r5, r0
        bf      7f
        dt      r6
        bf/s    6b
        add     #0x55, r5
        rts
        nop
7:      FAIL    0x1F0

fault:
        LI      STAT_M, r1
        mov     #0x7E, r0
        mov.l   r0, @r1
        sleep
        nop
