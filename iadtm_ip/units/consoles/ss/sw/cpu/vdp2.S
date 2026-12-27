/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf
  File:   vdp2.S

  Saturn Gate 5 step 6 (doc/SS_GATE5.md): four VDP2 pictures from the master SH-2, run
  from the BIOS slot (hvl/ss_scu_sys_tb.sv, make vdp2_frames; on the ZedBoard,
  SS_TEST=vdp2). For each picture the display goes off, the CPU fills VRAM and colour RAM
  with simple patterns, the SCU's DMA loads one bitmap, the registers are set, and the
  V-blank-in interrupt switches the display on, as a game does.

    1. NBG0 in 16-colour cells under NBG1 in 256-colour cells, both scrolled
    2. NBG0 a 256-colour bitmap loaded by DMA, magnified, with line scroll, under NBG2 in
       cells, which is blended with it by a ratio
    3. 240 lines: NBG0 a 32768-colour bitmap, NBG1 in cells added to it
    4. NBG0-NBG3 in 16-colour cells with a colour offset

  They repeat for ever. H'600_0110 holds the number of the picture that is steady on the
  screen, 0 while one changes. Each stays for as many frames as H'600_0120 says, 2 to
  600; for any other value, which the board's DDR may start with, 120 (two seconds). After the fourth, H'600_010C (STAT_M) is 1; an exception writes H'7E.
---------------------------------------------------------------------------------------*/

#define SHARED  0x26000100              /* WRAM-H offset H'100, cache-through */
#define STAT_M  (SHARED + 0x0C)
#define PHASE   (SHARED + 0x10)
#define CFG     (SHARED + 0x20)
#define FRAMES  (SHARED + 0x40)         /* V-blanks so far */
#define WANT    (SHARED + 0x44)         /* what the V-blank handler writes to TVMD */
#define ENDS    (SHARED + 0x48)         /* level 0 DMA ends so far */
#define SCU     0x25FE0000
#define IMS     (SCU + 0xA0)
#define IST     (SCU + 0xA4)
#define VDP2    0x25F80000
#define VRAM    0x25E00000
#define CRAM    0x25F00000
#define BUF     0x26040000              /* the bitmap that the DMA copies */
#define MSTACK  0x060F0000

.macro LI val, reg
        mov.l   801f,\reg
        bra     802f
        nop
        .balign 4
801:    .long   \val
802:
.endm

.macro WL addr, val
        LI      \addr, r1
        LI      \val, r0
        mov.l   r0, @r1
.endm

/* count in addr, clear IST bit b; r0 and r1 are the caller's to save */
.macro COUNT addr, b
        LI      \addr, r1
        mov.l   @r1, r0
        add     #1, r0
        mov.l   r0, @r1
        LI      IST, r1
        LI      ~(1 << \b), r0
        mov.l   r0, @r1
        mov.l   @r1, r0                 /* the write done before the rte */
.endm

        .text
        .global _start
vectors:
        .long   _start, MSTACK          /* 0, 1: power-on PC, SP */
        .rept   0x40 - 2
        .long   fault
        .endr
        .long   vblank                  /* H'40: V-blank-in */
        .rept   0x4B - 0x41
        .long   fault
        .endr
        .long   dma_end                 /* H'4B: level 0 DMA end */
        .rept   128 - 0x4C
        .long   fault
        .endr

_start:
        LI      0xFFFFFE92, r1          /* CCR: purge, then the cache on */
        mov     #0x10, r0
        mov.b   r0, @r1
        mov     #0x01, r0
        mov.b   r0, @r1
        WL      PHASE, 0
        WL      STAT_M, 0
        WL      FRAMES, 0
        WL      WANT, 0
        WL      ENDS, 0
        WL      IST, 0
        LI      0xFFFFFEE0, r1          /* ICR: VECMD, the SCU gives the vector */
        mov     #1, r0
        mov.w   r0, @r1
        WL      IMS, 0xB7FE             /* V-blank-in and level 0 DMA end on */
        mov     #0, r0
        ldc     r0, sr

again:
        LI      pictures, r8
        mov     #1, r9                  /* the picture's number */
next:
        mov.l   @r8+, r10               /* its fills */
        tst     r10, r10
        bf      1f
        WL      STAT_M, 1
        bra     again
        nop
1:      mov.l   @r8+, r11               /* its registers */
        mov.l   @r8+, r12               /* the bytes to copy by DMA to VRAM, or 0 */
        mov.l   @r8+, r13               /* its TVMD, in the high half */

        /* the display off, every register 0 but RAMCTL: colour RAM mode 1 before the
           fills, as mode 0 mirrors its halves */
        WL      PHASE, 0
        WL      WANT, 0
        LI      VDP2, r1
        mov     #0, r0
        mov.w   r0, @r1
        LI      VDP2 + 0x0E, r1
        LI      0x1000, r2
        mov.w   r2, @r1
        LI      VDP2 + 0x10, r1
        LI      (0x120 - 0x10) / 4, r2
2:      mov.l   r0, @r1
        add     #4, r1
        dt      r2
        bf      2b

        /* the fills: address, longwords, first value, step */
3:      mov.l   @r10+, r1
        tst     r1, r1
        bt      5f
        mov.l   @r10+, r2
        mov.l   @r10+, r0
        mov.l   @r10+, r3
4:      mov.l   r0, @r1
        add     #4, r1
        dt      r2
        bf/s    4b
        add     r3, r0
        bra     3b
        nop
5:
        /* the DMA: level 0, direct, from BUF to VRAM */
        tst     r12, r12
        bt      7f
        LI      ENDS, r4
        mov.l   @r4, r5
        LI      SCU, r1
        LI      BUF & 0x07FFFFFF, r0
        mov.l   r0, @(0x00, r1)
        LI      VRAM & 0x07FFFFFF, r0
        mov.l   r0, @(0x04, r1)
        mov.l   r12, @(0x08, r1)
        LI      0x101, r0
        mov.l   r0, @(0x0C, r1)
        LI      0x00000007, r2
        mov.l   r2, @(0x14, r1)
        mov.l   r0, @(0x10, r1)
6:      mov.l   @r4, r0
        cmp/eq  r5, r0
        bt      6b
7:
        /* the registers: offset, value; an offset of H'FFFF ends them */
        LI      VDP2, r4
        LI      0xFFFF, r5
8:      mov.w   @r11+, r0
        extu.w  r0, r0
        cmp/eq  r5, r0
        bt      9f
        mov.w   @r11+, r1
        bra     8b
        mov.w   r1, @(r0, r4)
9:
        /* the display on at the next V-blank; steady one V-blank after that */
        LI      WANT, r1
        mov.l   r13, @r1
        LI      FRAMES, r4
        mov.l   @r4, r5
        add     #2, r5
10:     mov.l   @r4, r0
        cmp/hs  r5, r0
        bf      10b
        LI      PHASE, r1
        mov.l   r9, @r1

        /* and it stays */
        LI      CFG, r1
        mov.l   @r1, r2
        mov     r2, r0
        add     #-2, r0
        LI      599, r1
        cmp/hs  r1, r0                  /* unsigned: below 2 is out of range too */
        bf      11f
        mov     #120, r2
11:     add     r2, r5
12:     mov.l   @r4, r0
        cmp/hs  r5, r0
        bf      12b
        bra     next
        add     #1, r9

vblank:
        mov.l   r0, @-r15
        mov.l   r1, @-r15
        LI      WANT, r1                /* TVMD is the high half of WANT */
        mov.w   @r1, r0
        LI      VDP2, r1
        mov.w   r0, @r1
        COUNT   FRAMES, 0
        mov.l   @r15+, r1
        mov.l   @r15+, r0
        rte
        nop

dma_end:
        mov.l   r0, @-r15
        mov.l   r1, @-r15
        COUNT   ENDS, 11
        mov.l   @r15+, r1
        mov.l   @r15+, r0
        rte
        nop

fault:
        WL      STAT_M, 0x7E
        sleep
        nop

/*------------------------------------------------------------------- the pictures ---*/
#ifndef MORE_PICTURES                   /* vdp2b.S has its own */
        .balign 4
pictures:
        .long   fill1, regs1, 0,       0x80000000
        .long   fill2, regs2, 0x20000, 0x80000000
        .long   fill3, regs3, 0,       0x80100000
        .long   fill4, regs4, 0,       0x80000000
        .long   0

/* Colour RAM mode 1, 2,048 colours: two entries a longword. A two-word pattern name is
   H'<palette><character>; characters are numbered by 32 bytes, so H'40000 is H'2000. */
fill1:  .long   CRAM,           1024, 0x00000421, 0x04430865
        .long   VRAM + 0x00000, 4096, 0x00002000, 0x00010001    /* NBG0's names */
        .long   VRAM + 0x04000, 2048, 0x00003000, 0x00000002    /* NBG1's, the same */
        .long   VRAM + 0x06000, 2048, 0x00003000, 0x00000002    /* in both halves */
        .long   VRAM + 0x40000, 65536, 0x01234567, 0x11111111   /* both planes' cells */
        .long   VRAM + 0x68000, 4096, 0, 0                      /* clear ones for NBG1 */
        .long   VRAM + 0x70000, 4096, 0, 0
        .long   0
regs1:  .word   0x00E, 0x1000                   /* RAMCTL: mode 1, halves not split */
        .word   0x010, 0x01FF, 0x012, 0xFFFF    /* VRAM-A: both planes' names */
        .word   0x018, 0xFFFF, 0x01A, 0x455F    /* VRAM-B: their characters */
        .word   0x020, 0x0003                   /* BGON: NBG0, NBG1 */
        .word   0x028, 0x1000                   /* CHCTLA: NBG1 in 256 colours */
        .word   0x040, 0x0000, 0x042, 0x0000    /* the maps, by H'4000 */
        .word   0x044, 0x0101, 0x046, 0x0101
        .word   0x070, 0x0005, 0x074, 0x0009    /* scroll */
        .word   0x078, 0x0001, 0x07C, 0x0001
        .word   0x080, 0x0123, 0x084, 0x0037
        .word   0x088, 0x0001, 0x08C, 0x0001
        .word   0x0F8, 0x0302                   /* priority: NBG1 3, NBG0 2 */
        .word   0xFFFF
        .balign 4

fill2:  .long   CRAM,           1024, 0x00010022, 0x00430043
        .long   BUF,            32768, 0x00010203, 0x01010101   /* for the DMA */
        .long   VRAM + 0x44000, 4096, 0x00002400, 0x00010001    /* NBG2's names */
        .long   VRAM + 0x48000, 24576, 0x00112233, 0x00100110   /* its cells */
        .long   VRAM + 0x60000, 256, 0x00000000, 0x00008000     /* X, half a dot a line */
        .long   0
regs2:  .word   0x00E, 0x1000
        .word   0x010, 0x44FF, 0x012, 0xFFFF    /* VRAM-A: the bitmap */
        .word   0x018, 0x26FF, 0x01A, 0xFFFF    /* VRAM-B: NBG2's names and cells */
        .word   0x020, 0x0005                   /* NBG0, NBG2 */
        .word   0x028, 0x0012                   /* NBG0: a bitmap in 256 colours */
        .word   0x02C, 0x0001                   /* its palette */
        .word   0x048, 0x1111, 0x04A, 0x1111
        .word   0x070, 0x0010, 0x074, 0x0020
        .word   0x078, 0x0000, 0x07A, 0xA000    /* X step 0.625 */
        .word   0x07C, 0x0000, 0x07E, 0xC000    /* Y step 0.75 */
        .word   0x090, 0x0003, 0x092, 0x0005
        .word   0x09A, 0x0002                   /* SCRCTL: NBG0 line scroll, X */
        .word   0x0A0, 0x0003, 0x0A2, 0x0000    /* its table: H'60000 */
        .word   0x0EC, 0x0004                   /* CCCTL: NBG2 by ratio */
        .word   0x10A, 0x000C                   /* CCRNB */
        .word   0x0F8, 0x0002, 0x0FA, 0x0003
        .word   0xFFFF
        .balign 4

fill3:  .long   CRAM,           1024, 0x00000001, 0x00020002
        .long   VRAM + 0x00000, 65536, 0x80008001, 0x00420042   /* the bitmap */
        .long   VRAM + 0x40000, 4096, 0x00002200, 0x00010001    /* NBG1's names */
        .long   VRAM + 0x44000, 28672, 0x00001111, 0x01010000   /* its cells */
        .long   0
regs3:  .word   0x00E, 0x1000
        .word   0x010, 0x4444, 0x012, 0xFFFF
        .word   0x018, 0x1FF5, 0x01A, 0xFFFF
        .word   0x020, 0x0003
        .word   0x028, 0x0032                   /* NBG0: a bitmap in 32768 colours */
        .word   0x044, 0x1010, 0x046, 0x1010
        .word   0x078, 0x0001, 0x07C, 0x0001
        .word   0x088, 0x0001, 0x08C, 0x0001
        .word   0x0EC, 0x0102                   /* CCCTL: NBG1, added */
        .word   0x0F8, 0x0201
        .word   0xFFFF
        .balign 4

fill4:  .long   CRAM,           1024, 0x7C1F03E0, 0x04210842
        .long   VRAM + 0x00000, 4096, 0x00002000, 0x00010001
        .long   VRAM + 0x04000, 4096, 0x00102000, 0x00010001
        .long   VRAM + 0x08000, 4096, 0x00202000, 0x00010001
        .long   VRAM + 0x0C000, 4096, 0x00302000, 0x00010001
        .long   VRAM + 0x40000, 32768, 0x00000001, 0x10203000
        .long   0
regs4:  .word   0x00E, 0x1000
        .word   0x010, 0x0123, 0x012, 0xFFFF
        .word   0x018, 0x4567, 0x01A, 0xFFFF
        .word   0x020, 0x000F
        .word   0x040, 0x0000, 0x042, 0x0000
        .word   0x044, 0x0101, 0x046, 0x0101
        .word   0x048, 0x0202, 0x04A, 0x0202
        .word   0x04C, 0x0303, 0x04E, 0x0303
        .word   0x070, 0x0001, 0x074, 0x0002
        .word   0x078, 0x0001, 0x07C, 0x0001
        .word   0x080, 0x0011, 0x084, 0x0022
        .word   0x088, 0x0001, 0x08C, 0x0001
        .word   0x090, 0x0101, 0x092, 0x00F2
        .word   0x094, 0x0207, 0x096, 0x0303
        .word   0x0F8, 0x0203, 0x0FA, 0x0102
        .word   0x110, 0x002F                   /* CLOFEN: every plane and the back */
        .word   0x114, 0x0030, 0x116, 0x01E0, 0x118, 0x0010     /* +48, -32, +16 */
        .word   0xFFFF
        .balign 4
#endif
