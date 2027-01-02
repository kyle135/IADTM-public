/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf
  File:   cd.S

  Saturn Gate 10 step 5 (doc/SS_GATE10.md): the CD block asked by the master SH-2, with our
  test disc (sw/tools/ss_test_disc.py) on the card. The program sits in the BIOS slot. A command
  is given as doc/SS_CD_COMMANDS.md has it.
    1. Status, until the disc has been looked at: PAUSE
    2. The TOC, read from the data port by the CPU, to H'0600_1000
    3. The CD device to filter 0; play 4 sectors from FAD 200; wait for PEND
    4. The 4 sectors by the SCU's DMA, level 0, to H'0601_0000
    5. A sector put by the CPU into partition 1, got back by DMA to H'0602_0000 and compared
    6. Step 6: the root directory; the information of its seventh file (SIZE2049.BIN) to
       H'0603_0000; the file read through filter 2, and fetched to H'0603_1000
    7. Six sectors of track 2, audio, played through the SCSP at full volume
  Results in WRAM-H: STAT_M (H'10C) = 1 at the end, H'100 + step when a response or the data
  are wrong, H'7E for an exception; H'110 = the step; H'114, H'118 the last response, H'11C
  what CR1 and CR2 should have been.
---------------------------------------------------------------------------------------*/
#define SHARED  0x26000100
#define CDB     0x25890000
#define PORT    0x25898000
#define PORT2   0x25818000                      /* The same port, where the BIOS reads it */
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
.macro WL a, v
        LI      \a, r1
        LI      \v, r0
        mov.l   r0, @r1
.endm
/* A command; its CR1 and CR2 must be want */
.macro CMD c12, c34, want
        LI      \c12, r4
        LI      \c34, r5
        bsr     command
        nop
        LI      \want, r0
        mov.l   r0, @(0x1C, r14)
        cmp/eq  r0, r7
        bt      803f
        bra     bad
        nop
803:
.endm
/* Until this HIRQ bit is set */
.macro UNTIL bits
804:    mov.w   @(8, r13), r0
        tst     #\bits, r0
        bt      804b
.endm
/* Until EFLS, bit 9: a file command has ended */
.macro FILED
        LI      0x200, r1
806:    mov.w   @(8, r13), r0
        tst     r1, r0
        bt      806b
.endm
/* bytes from the data port to WRAM-H, level 0 of the SCU's DMA */
.macro DMA to, bytes
        WL      SCU + 0xA4, 0xFFFFF7FF
        WL      SCU + 0x00, PORT
        WL      SCU + 0x04, \to
        WL      SCU + 0x08, \bytes
        WL      SCU + 0x0C, 0x002               /* The read address stays, the write address goes on */
        WL      SCU + 0x14, 0x00000007
        WL      SCU + 0x10, 0x101
        LI      SCU + 0xA4, r1
        LI      0x800, r2
805:    mov.l   @r1, r0                         /* Level 0's end, IST bit 11 */
        tst     r2, r0
        bt      805b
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
        LI      CDB, r13
        LI      CDB + 0x18, r12
        mov     #0, r0
        mov.l   r0, @(0x0C, r14)

        STEP    1
1:      LI      0, r4
        mov     #0, r5
        bsr     command
        nop
        mov     r7, r0
        shlr16  r0
        shlr8   r0
        cmp/eq  #1, r0
        bf      1b

        STEP    2
        CMD     0x02000000, 0, 0x410000CC
        UNTIL   2
        LI      PORT2, r1
        LI      0x26001000, r2
        mov     #102, r3
2:      mov.l   @r1, r0
        mov.l   r0, @r2
        dt      r3
        bf/s    2b
        add     #4, r2
        CMD     0x06000000, 0, 0x010000CC

        STEP    3
        CMD     0x30000000, 0, 0x01804101
        CMD     0x108000C8, 0x00800004, 0x00804101
        UNTIL   0x10

        STEP    4
        CMD     0x61000000, 0x00000004, 0x41804101
        UNTIL   2
        DMA     0x06010000, 8192
        CMD     0x06000000, 0, 0x01001000

        STEP    5
        CMD     0x64000000, 0x01000001, 0x41804101
        UNTIL   2
        LI      PORT, r1
        LI      512, r3
        LI      0x9E3779B9, r6
        mov     r6, r0
3:      mov.l   r0, @r1
        dt      r3
        bf/s    3b
        add     r6, r0
        CMD     0x06000000, 0, 0x01000400
        CMD     0x63000000, 0x01000001, 0x41804101
        UNTIL   2
        DMA     0x06020000, 2048
        CMD     0x06000000, 0, 0x01000400
        LI      0x26020000, r1
        LI      512, r3
        LI      0x9E3779B9, r6
        mov     r6, r2
4:      mov.l   @r1+, r0
        cmp/eq  r0, r2
        bf      bad
        dt      r3
        bf/s    4b
        add     r6, r2

        STEP    6
        CMD     0x70000000, 0x02FFFFFF, 0x00804101
        FILED
        CMD     0x72000000, 0, 0x01000007
        CMD     0x73000000, 0x00000008, 0x41000006
        UNTIL   2
        LI      PORT2, r1
        LI      0x26030000, r2
        mov     #3, r3
5:      mov.l   @r1, r0
        mov.l   r0, @r2
        dt      r3
        bf/s    5b
        add     #4, r2
        CMD     0x06000000, 0, 0x01000006
        CMD     0x74000000, 0x02000008, 0x00804101
        FILED
        CMD     0x63000000, 0x02000002, 0x41804101
        UNTIL   2
        DMA     0x06031000, 4096
        CMD     0x06000000, 0, 0x01000800

        STEP    7
        LI      0x25B00400, r1                  /* MVOL 15 */
        LI      0x020F, r0
        mov.w   r0, @r1
        LI      0x25B00216, r1                  /* The CD's left: EFSDL 7, EFPAN left */
        LI      0x00FF, r0
        mov.w   r0, @r1
        LI      0x25B00236, r1                  /* Its right */
        LI      0x00EF, r0
        mov.w   r0, @r1
        LI      0x26001004, r1                  /* Track 2's start, from the TOC */
        mov.l   @r1, r4
        LI      0x00FFFFFF, r0
        and     r0, r4
        LI      0x10800000, r0
        or      r0, r4
        LI      0x00800006, r5
        bsr     command
        nop
        UNTIL   0x10

        mov     #1, r0
        mov.l   r0, @(0x0C, r14)
stop:   sleep
        bra     stop
        nop

bad:    mov.l   @(0x10, r14), r0
        LI      0x100, r1
        or      r1, r0
        bra     stop
        mov.l   r0, @(0x0C, r14)

fault:  LI      SHARED, r14
        mov     #0x7E, r0
        bra     stop
        mov.l   r0, @(0x0C, r14)

/* CR1-CR4 = r4, r5; the response in r7, r8 and at H'114, H'118. All causes cleared before */
command:
1:      mov.w   @(8, r13), r0
        tst     #1, r0
        bt      1b
        mov     #0, r0
        mov.w   r0, @(8, r13)
        mov     r4, r0
        shlr16  r0
        mov.w   r0, @(0, r12)
        mov     r4, r0
        mov.w   r0, @(4, r12)
        mov     r5, r0
        shlr16  r0
        mov.w   r0, @(8, r12)
        mov     r5, r0
        mov.w   r0, @(12, r12)
2:      mov.w   @(8, r13), r0
        tst     #1, r0
        bt      2b
        mov.w   @(0, r12), r0
        shll16  r0
        mov     r0, r7
        mov.w   @(4, r12), r0
        extu.w  r0, r0
        or      r0, r7
        mov.w   @(8, r12), r0
        shll16  r0
        mov     r0, r8
        mov.w   @(12, r12), r0
        extu.w  r0, r0
        or      r0, r8
        mov.l   r7, @(0x14, r14)
        rts
        mov.l   r8, @(0x18, r14)
