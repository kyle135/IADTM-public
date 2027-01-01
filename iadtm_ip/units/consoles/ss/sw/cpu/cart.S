/*---------------------------------------------------------------------------------------
  Copyright (c) 2027 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf
  File:   cart.S

  Saturn Gate 12 (doc/SS_GATE12.md): the expansion RAM cartridge, used as Sega's bulletin
  STN-47 says. The program sits in the BIOS slot. K is H'5A17_C3E8; "the walk" is the
  offsets 0, 4, 8, H'10 ... H'20_0000 and the last longwords of both DRAMs, without the
  8 Mbit cartridge's gaps; the walk's value at offset o is o + K.

    1. The ID at H'24FF_FFFF, read as a byte and in its longword: H'5A, H'5C, or H'FF (no
       cartridge). Before the start-up write the RAM reads H'FF.
    2. The word 1 to H'257E_FFFE, then the A-bus set and refresh registers. Without a
       cartridge the RAM still reads H'FF: the test ends here, passed.
    3. The walk written, then read back.
    4. Bytes and words written into one line; the line read as bytes, words, longwords and
       through the cache (a line fill).
    5. 8 Mbit: a write in a gap is lost, the gap reads H'FF, and DRAM0 and DRAM1 keep theirs.
    6. The SCU's DMA reads 256 bytes into WRAM-H.
    7. The SH-2's DMAC writes 64 longwords.
    8. The word 0 to the start-up address closes the RAM; the word 1 opens it, its contents kept.

  Results in WRAM-H: H'10C = 1 passed, else H'100 + the part's number, H'7E an exception;
  H'110 the ID; H'114, H'118, H'11C the address, the data read and the data due.
---------------------------------------------------------------------------------------*/
#define SHARED  0x26000100
#define RAM     0x22400000
#define RAM_C   0x02400000
#define INIT    0x257EFFFE
#define CART_ID 0x24FFFFFF
#define SCU     0x25FE0000
#define BUF     0x26020000
#define K       0x5A17C3E8

.macro LI val, reg
        mov.l   801f,\reg
        bra     802f
        nop
        .balign 4
801:    .long   \val
802:
.endm

/* WL adr, val: write a longword */
.macro WL adr, val
        LI      \adr, r1
        LI      \val, r0
        mov.l   r0, @r1
.endm

/* IS part, adr, val: the longword at adr must be val */
.macro IS part, adr, val
        LI      \adr, r4
        LI      \val, r5
        mov     #\part, r6
        bsr     compare
        mov.l   @r4, r0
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
        LI      SHARED, r14
        mov     #0, r0
        mov.l   r0, @(0x0C, r14)

        /* 1 */
        LI      CART_ID, r1
        mov.b   @r1, r0
        extu.b  r0, r13                 /* r13 = the ID */
        mov.l   r13, @(0x10, r14)
        LI      CART_ID - 3, r4
        mov     r13, r5
        LI      0xFFFFFF00, r0
        or      r0, r5
        mov     #1, r6
        bsr     compare
        mov.l   @r4, r0
        WL      RAM, 0x12345678
        IS      1, RAM, 0xFFFFFFFF

        /* 2 */
        LI      INIT, r1
        mov     #1, r0
        mov.w   r0, @r1
        WL      SCU + 0xB0, 0x23301FF0
        WL      SCU + 0xB8, 0x00000013
        mov     r13, r0
        extu.b  r0, r0
        LI      0xFF, r1
        cmp/eq  r1, r0
        bf      3f
        WL      RAM, 0x12345678
        IS      2, RAM, 0xFFFFFFFF
        bra     passed
        nop

        /* 3 */
3:      mov     #0, r12                 /* 0 write, 1 read */
walk:   mov     #0, r11
        bsr     one
        nop
        mov     #4, r11
1:      bsr     one
        nop
        shll    r11
        LI      0x400000, r0
        cmp/hs  r0, r11
        bf      1b
        LI      0x07FFFC, r11
        bsr     one
        nop
        LI      0x1FFFFC, r11
        bsr     one
        nop
        LI      0x27FFFC, r11
        bsr     one
        nop
        LI      0x3FFFFC, r11
        bsr     one
        nop
        add     #1, r12
        mov     #2, r0
        cmp/eq  r0, r12
        bf      walk

        /* 4 */
        LI      RAM + 0x120, r8
        WL      RAM + 0x120, 0
        WL      RAM + 0x124, 0xFFFFFFFF
        WL      RAM + 0x128, 0x89ABCDEF
        WL      RAM + 0x12C, 0x01234567
        mov     #0x11, r0
        mov.b   r0, @(1, r8)
        mov     #0x22, r0
        mov.b   r0, @(2, r8)
        mov     #0x33, r0
        mov.b   r0, @(7, r8)
        LI      0x4455, r0
        mov.w   r0, @(4, r8)
        LI      0x6677, r0
        mov.w   r0, @(10, r8)
        IS      4, RAM + 0x120, 0x00112200
        IS      4, RAM + 0x124, 0x4455FF33
        IS      4, RAM + 0x128, 0x89AB6677
        mov     r8, r4
        LI      0x4455, r5
        mov     #4, r6
        bsr     compare
        mov.w   @(4, r4), r0
        LI      0x33, r5
        bsr     compare
        mov.b   @(7, r4), r0
        LI      0xFFFFFE92, r1          /* CCR: purge the cache, turn it on */
        mov     #0x11, r0
        mov.b   r0, @r1
        IS      4, RAM_C + 0x128, 0x89AB6677
        IS      4, RAM_C + 0x120, 0x00112200
        IS      4, RAM_C + 0x12C, 0x01234567
        IS      4, RAM_C + 0x124, 0x4455FF33
        LI      0xFFFFFE92, r1
        mov     #0x10, r0
        mov.b   r0, @r1

        /* 5 */
        mov     r13, r0
        cmp/eq  #0x5A, r0
        bf      6f
        WL      RAM + 0x080000, 0x11111111
        WL      RAM + 0x100000, 0x22222222
        WL      RAM + 0x280000, 0x33333333
        WL      RAM + 0x3FFFFC, 0x44444444
        IS      5, RAM + 0x080000, 0xFFFFFFFF
        IS      5, RAM + 0x100000, 0xFFFFFFFF
        IS      5, RAM + 0x280000, 0xFFFFFFFF
        IS      5, RAM + 0x3FFFFC, 0xFFFFFFFF
        IS      5, RAM, K
        IS      5, RAM + 0x200000, K + 0x200000
        IS      5, RAM + 0x27FFFC, K + 0x27FFFC

        /* 6: level 0, from RAM + H'200 on, started by DxGO; D0EN's end is seen in D0C's
           place, the last longword */
6:      LI      RAM + 0x200, r8
        LI      0x0F1E2D3C, r9
        mov     #64, r10
1:      mov.l   r9, @r8
        add     #4, r8
        add     #0x35, r9
        dt      r10
        bf      1b
        LI      BUF, r8
        mov     #0, r0
        mov.l   r0, @r8
        LI      BUF + 252, r8
        mov.l   r0, @r8
        WL      RAM + 0x200, K + 0x200  /* the walk's own, again */
        WL      SCU + 0x00, RAM_C + 0x200
        WL      SCU + 0x04, 0x06020000
        WL      SCU + 0x08, 256
        WL      SCU + 0x0C, 0x101
        WL      SCU + 0x14, 7
        WL      SCU + 0x10, 0x101
        LI      0x0F1E2D3C + 63 * 0x35, r5
        LI      200000, r2
        LI      BUF + 252, r4
1:      mov.l   @r4, r0
        cmp/eq  r5, r0
        bt      2f
        dt      r2
        bf      1b
2:      mov     #6, r6
        bsr     compare
        mov.l   @r4, r0
        IS      6, BUF, K + 0x200
        LI      BUF + 4, r4
        LI      0x0F1E2D3C + 0x35, r5
        mov     #62, r10
1:      bsr     compare
        mov.l   @r4, r0
        add     #4, r4
        add     #0x35, r5
        dt      r10
        bf      1b

        /* 7: channel 0, auto request, longwords, both addresses rising */
        LI      0xFFFFFF80, r1
        LI      0x06020000, r0
        mov.l   r0, @r1                 /* SAR0 */
        LI      RAM_C + 0x1000, r0
        mov.l   r0, @(4, r1)            /* DAR0 */
        mov     #64, r0
        mov.l   r0, @(8, r1)            /* TCR0 */
        mov     #0, r0
        mov.l   r0, @(0x0C, r1)
        LI      0xFFFFFFB0, r2
        mov     #1, r0
        mov.l   r0, @r2                 /* DMAOR: DME */
        mov.l   @(0x0C, r1), r0
        LI      0x5A01, r0              /* DM 1, SM 1, TS 2, AR, DE */
        mov.l   r0, @(0x0C, r1)
1:      mov.l   @(0x0C, r1), r0         /* until TE */
        tst     #2, r0
        bt      1b
        mov     #0, r0
        mov.l   r0, @(0x0C, r1)
        IS      7, RAM + 0x10FC, 0x0F1E2D3C + 63 * 0x35
        LI      RAM + 0x1008, r4
        LI      0x0F1E2D3C + 2 * 0x35, r5
        mov     #61, r10
1:      bsr     compare
        mov.l   @r4, r0
        add     #4, r4
        add     #0x35, r5
        dt      r10
        bf      1b

        /* 8 */
        LI      INIT, r1
        mov     #0, r0
        mov.w   r0, @r1
        WL      RAM, 0x77777777
        IS      8, RAM, 0xFFFFFFFF
        LI      INIT, r1
        mov     #1, r0
        mov.w   r0, @r1
        IS      8, RAM, K
passed: mov     #1, r0
        mov.l   r0, @(0x0C, r14)
1:      bra     1b
        nop

/* r11 = offset: write (r12 = 0) or check o + K, unless it is in the 8 Mbit cartridge's gaps */
one:    mov     r13, r0
        cmp/eq  #0x5A, r0
        bf      1f
        LI      0x180000, r0
        tst     r0, r11
        bt      1f
        rts
        nop
1:      LI      RAM, r4
        add     r11, r4
        LI      K, r5
        add     r11, r5
        tst     r12, r12
        bf      2f
        rts
        mov.l   r5, @r4
2:      mov     #3, r6
        mov.l   @r4, r0
/* r0 must be r5; r4 its address, r6 the part */
compare:
        cmp/eq  r5, r0
        bf      1f
        rts
        nop
1:      mov.l   r4, @(0x14, r14)
        mov.l   r0, @(0x18, r14)
        mov.l   r5, @(0x1C, r14)
        LI      0x100, r0
        add     r6, r0
        mov.l   r0, @(0x0C, r14)
1:      bra     1b
        nop

fault:  LI      SHARED, r14
        mov     #0x7E, r0
        mov.l   r0, @(0x0C, r14)
1:      bra     1b
        nop
