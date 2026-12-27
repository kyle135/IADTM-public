/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf
  File:   backup.S

  Saturn Gate 9 (doc/SS_GATE9.md): backup RAM kept over a power cycle. The program sits in
  the BIOS slot, with the cache on for it. The 32 KB are the odd bytes from H'0018_0000, here through H'2018_0000;
  "word w" is the two odd bytes of the longword at 4w.
    * Word 0 = H'4B47 means that an earlier start filled the memory: word 1 is then that
      start's number n and its complement, and every word from 2 must be w x H'1235 +
      n x H'0101. Without the mark this is start 1.
    * The memory is filled again for this start's number, with longwords, words and bytes
      in turn, H'5A written to the even bytes on the way; then the mark.
    * Everything is read back, H'FF at the even bytes.
  Results in WRAM-H: STAT_M (H'10C) = 1 at the end, H'101 when what an earlier start left is
  wrong, H'102 when the read-back is, H'7E for an exception; H'110 = the start's number;
  H'114, H'118, H'11C = the wrong longword's address, the data read and the data due.
---------------------------------------------------------------------------------------*/
#define SHARED  0x26000100
#define BACKUP  0x20180000

.macro LI val, reg
        mov.l   801f,\reg
        bra     802f
        nop
        .balign 4
801:    .long   \val
802:
.endm

        .text
        .global _start
vectors:
        .long   _start, 0x060C0000
        .rept   126
        .long   fault
        .endr

_start:
        LI      0xF0, r0
        ldc     r0, sr
        LI      0xFFFFFE92, r1          /* CCR: purge the cache, turn it on */
        mov     #0x11, r0
        mov.b   r0, @r1
        LI      SHARED, r14
        LI      BACKUP, r8
        mov     #0, r0
        mov.l   r0, @(0x0C, r14)
        mov.l   @(0, r8), r0
        LI      0xFF4BFF47, r1
        mov     #0, r4                  /* the last start's number */
        cmp/eq  r1, r0
        bf      first
        mov.l   @(4, r8), r4
        mov     r4, r0
        shlr16  r0
        extu.b  r0, r0
        extu.b  r4, r4
        not     r4, r1
        extu.b  r1, r1
        mov     r8, r1                  /* for the report */
        not     r4, r2
        extu.b  r2, r2
        cmp/eq  r2, r0
        bt      1f
        LI      0x101, r0
        bra     stop
        mov.l   r0, @(0x0C, r14)
1:      LI      0x101, r11
        bsr     verify
        nop
first:
        add     #1, r4
        extu.b  r4, r4
        bsr     fill
        nop
        /* the mark: words 1 and 0 */
        not     r4, r0
        extu.b  r0, r0
        shll16  r0
        or      r4, r0
        mov.l   r0, @(4, r8)
        LI      0x004B0047, r0
        mov.l   r0, @(0, r8)
        LI      0x102, r11
        bsr     verify
        nop
        mov.l   @(0, r8), r0
        LI      0xFF4BFF47, r1
        cmp/eq  r1, r0
        bt      1f
        bra     stop
        mov.l   r11, @(0x0C, r14)
1:      mov.l   r4, @(0x10, r14)
        mov     #1, r0
        mov.l   r0, @(0x0C, r14)
stop:   sleep
        bra     stop
        nop

fault:  LI      SHARED, r14
        mov     #0x7E, r0
        bra     stop
        mov.l   r0, @(0x0C, r14)

/* r2 = word 2's value for number r4, r1 = its address, r3 = the words left, r6 = the step */
.macro FIRSTWORD
        LI      0x1235, r6
        mov     r4, r2
        shll8   r2
        or      r4, r2
        add     r6, r2
        add     r6, r2
        mov     r8, r1
        add     #8, r1
        LI      16382, r3
.endm
/* r7 = word r2 on the odd bytes */
.macro SPREAD
        mov     r2, r7
        shlr8   r7
        extu.b  r7, r7
        shll16  r7
        extu.b  r2, r0
        or      r0, r7
.endm

/* Every word from 2 against number r4; code r11 */
verify:
        FIRSTWORD
        LI      0xFF00FF00, r5
1:      SPREAD
        or      r5, r7
        mov.l   @r1+, r0
        cmp/eq  r7, r0
        bf      2f
        dt      r3
        bf/s    1b
        add     r6, r2
        rts
        nop
2:      add     #-4, r1
        mov.l   r1, @(0x14, r14)
        mov.l   r0, @(0x18, r14)
        mov.l   r7, @(0x1C, r14)
        bra     stop
        mov.l   r11, @(0x0C, r14)

fill:
        FIRSTWORD
        LI      0x5A005A00, r5
1:      SPREAD
        mov     r3, r0
        tst     #2, r0
        bf      3f
        or      r5, r7
        mov.l   r7, @r1                 /* a longword */
        bra     5f
        nop
3:      tst     #1, r0
        bf      4f
        or      r5, r7
        mov     r7, r0                  /* two words */
        mov.w   r0, @(2, r1)
        shlr16  r0
        mov.w   r0, @r1
        bra     5f
        nop
4:      mov     #0x5A, r0               /* four bytes */
        mov.b   r0, @r1
        mov.b   r0, @(2, r1)
        mov     r7, r0
        mov.b   r0, @(3, r1)
        shlr16  r0
        mov.b   r0, @(1, r1)
5:      add     #4, r1
        dt      r3
        bf/s    1b
        add     r6, r2
        rts
        nop
        .balign 4
