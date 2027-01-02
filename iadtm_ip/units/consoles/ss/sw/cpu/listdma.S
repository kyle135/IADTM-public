/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf
  File:   listdma.S

  Two transfers of the SCU's DMA, level 0, one started right after the other, as a program
  hands VDP1 its command table: the second's registers are written while the first would
  still run. Sega forbids to write them then (ST-210, No. 23), so the SH-2 has to be held
  until the first has ended, and its first access to the B-bus until the second has (No. 12).
    1. WRAM-H H'0601_0000, 32 KB, to VDP1's VRAM H'05C0_0000; H'0602_0000, H'A98 bytes, to
       H'05C1_0000; both read back and compared
    2. The same with a source and a destination that are only even, H'1FFE bytes
  Results in WRAM-H: STAT_M (H'10C) = 1 at the end, H'100 + step when a longword is wrong,
  with its address in H'114, H'7E for an exception; H'110 = the step.
---------------------------------------------------------------------------------------*/
#define SHARED  0x26000100
#define SCU     0x25FE0000

.macro LI val, reg
        mov.l   801f,\reg
        bra     802f
        nop
        .balign 4
801:    .long   \val
802:
.endm
.macro STEP n
        mov     #\n, r0
        mov.l   r0, @(0x10, r14)
.endm
/* r3 longwords at r1: r0, r0 + r6, ... */
.macro FILL to, longs, first
        LI      \to, r1
        LI      \longs, r3
        LI      \first, r0
805:    mov.l   r0, @r1
        add     r6, r0
        dt      r3
        bf/s    805b
        add     #4, r1
.endm
/* Level 0, started at once; the order of the writes is the BIOS's */
.macro DMA from, to, bytes
        LI      \from, r0
        mov.l   r0, @(0, r13)
        LI      \to, r0
        mov.l   r0, @(4, r13)
        LI      \bytes, r0
        mov.l   r0, @(8, r13)
        LI      0x101, r0
        mov.l   r0, @(0x0C, r13)
        mov     #7, r1
        mov.l   r1, @(0x14, r13)
        mov.l   r0, @(0x10, r13)
.endm
.macro SAME from, to, halves
        LI      \from, r1
        LI      \to, r2
        LI      \halves, r3
        bsr     same
        nop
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
        LI      SCU, r13
        mov     #0, r0
        mov.l   r0, @(0x0C, r14)
        LI      0x9E3779B9, r6
        FILL    0x26010000, 0x2000, 0x01234567
        FILL    0x26020000, 0x0400, 0x89ABCDEF

        STEP    1
        DMA     0x26010000, 0x25C00000, 0x8000
        DMA     0x26020000, 0x25C10000, 0x0A98
        SAME    0x26010000, 0x25C00000, 0x4000
        SAME    0x26020000, 0x25C10000, 0x054C

        STEP    2
        DMA     0x26010002, 0x25C20000, 0x1FFE
        DMA     0x26020000, 0x25C30002, 0x0A96
        SAME    0x26010002, 0x25C20000, 0x0FFF
        SAME    0x26020000, 0x25C30002, 0x054B

        mov     #1, r0
        mov.l   r0, @(0x0C, r14)
stop:   sleep
        bra     stop
        nop

/* r3 halfwords at r1 and r2 */
same:   mov.w   @r1+, r0
        mov.w   @r2+, r4
        cmp/eq  r0, r4
        bf      bad
        dt      r3
        bf      same
        rts
        nop

bad:    mov.l   r2, @(0x14, r14)
        mov.l   @(0x10, r14), r0
        LI      0x100, r1
        or      r1, r0
        bra     stop
        mov.l   r0, @(0x0C, r14)

fault:  LI      SHARED, r14
        mov     #0x7E, r0
        bra     stop
        mov.l   r0, @(0x0C, r14)
