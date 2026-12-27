/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf
  File:   vdp1.S

  Saturn Gate 6 step 7 (doc/SS_GATE6.md): four pictures drawn by VDP1 and shown by VDP2's
  sprite layer, from the master SH-2 in the BIOS slot (hvl/ss_scu_sys_tb.sv, make
  vdp1_frames; on the ZedBoard, SS_TEST=vdp1). For each picture VDP1 stops drawing
  (PTMR = 0) and the display goes off; the CPU fills VDP2's VRAM, colour RAM and VDP1's
  VRAM with simple patterns, copies the command tables, gouraud tables and look-up tables
  from this program into VDP1's VRAM through WRAM-H with the SCU's DMA, and sets both chips' registers. VDP1 then draws at
  every frame change (PTMR = 10, FBCR = 0: the buffers change and are erased every field),
  and the V-blank-in interrupt switches the display on, as a game does.

    1. 16 bits a dot: polygons (one in gouraud shading, one half-transparent, one meshed
       and partly off the screen), a polyline and a line, on an RGB erase colour
    2. 16 bits a dot: normal, scaled and distorted sprites in RGB, colour bank and look-up
       table modes, user clipping, local coordinates and a zoom point; NBG0 in cells
       between the sprites' priorities
    3. 8 bits a dot (TVM 1): sprites in 16, 64, 128 and 256 colours, a polygon, a
       polyline and a line, sprite type A, with NBG0 between them and colour
       calculation by priority
    4. 16 bits a dot: MSB on, shadow and half luminance over a gouraud-shaded sprite,
       end codes, flipped sprites, a polygon with pre-clipping off, negative local
       coordinates

  They repeat for ever. H'600_0110 holds the number of the picture that is steady on the
  screen, 0 while one changes. Each stays for as many frames as H'600_0120 says, 2 to
  600; for any other value, which the board's DDR may start with, 120 (two seconds). After
  the fourth, H'600_010C (STAT_M) is 1; an exception writes H'7E.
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
#define V1RAM   0x25C00000
#define VDP1    0x25D00000
#define BUF     0x26040000              /* what the DMA copies */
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

/* wait until FRAMES has grown by n since now; uses r0, r4, r5 */
.macro WAITF n
        LI      FRAMES, r4
        mov.l   @r4, r5
        add     #\n, r5
803:    mov.l   @r4, r0
        cmp/hs  r5, r0
        bf      803b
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
1:      mov.l   @r8+, r12               /* its copies */
        mov.l   @r8+, r11               /* VDP2's registers */
        mov.l   @r8+, r14               /* VDP1's registers */
        mov.l   @r8+, r13               /* its TVMD, in the high half */

        /* VDP1 stops drawing and the display goes off; three V-blanks later any draw
           has been broken off by a frame change */
        WL      PHASE, 0
        WL      WANT, 0
        LI      VDP1 + 0x04, r1
        mov     #0, r0
        mov.w   r0, @r1
        LI      VDP2, r1
        mov.w   r0, @r1
        WAITF   3

        /* every VDP2 register 0 but RAMCTL: colour RAM mode 1 before the fills, as mode 0
           mirrors its halves */
        LI      VDP2 + 0x0E, r1
        LI      0x1000, r2
        mov.w   r2, @r1
        LI      VDP2 + 0x10, r1
        LI      (0x120 - 0x10) / 4, r2
        mov     #0, r0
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
        /* the copies: address, longwords, source. The CPU copies to BUF, then the SCU's
           level 0 DMA, direct, from BUF to the address */
        mov.l   @r12+, r6
        tst     r6, r6
        bt      7f
        mov.l   @r12+, r2
        mov.l   @r12+, r3
        mov     r2, r7
        shll2   r7                      /* bytes */
        LI      BUF, r1
6:      mov.l   @r3+, r0
        mov.l   r0, @r1
        dt      r2
        bf/s    6b
        add     #4, r1
        LI      ENDS, r4
        mov.l   @r4, r5
        LI      SCU, r1
        LI      BUF & 0x07FFFFFF, r0
        mov.l   r0, @(0x00, r1)
        LI      0x07FFFFFF, r0
        and     r6, r0
        mov.l   r0, @(0x04, r1)
        mov.l   r7, @(0x08, r1)
        LI      0x101, r0
        mov.l   r0, @(0x0C, r1)
        LI      0x00000007, r2
        mov.l   r2, @(0x14, r1)
        mov.l   r0, @(0x10, r1)
61:     mov.l   @r4, r0
        cmp/eq  r5, r0
        bt      61b
        bra     5b
        nop
7:
        /* the registers: offset, value; an offset of H'FFFF ends them. VDP2's, then
           VDP1's, whose list sets PTMR last */
        LI      VDP2, r4
        LI      0xFFFF, r5
8:      mov.w   @r11+, r0
        extu.w  r0, r0
        cmp/eq  r5, r0
        bt      9f
        mov.w   @r11+, r1
        bra     8b
        mov.w   r1, @(r0, r4)
9:      LI      VDP1, r4
10:     mov.w   @r14+, r0
        extu.w  r0, r0
        cmp/eq  r5, r0
        bt      11f
        mov.w   @r14+, r1
        bra     10b
        mov.w   r1, @(r0, r4)
11:
        /* the display on at the next V-blank. The first draw starts at the next frame
           change and is shown from the one after; steady four V-blanks on */
        LI      WANT, r1
        mov.l   r13, @r1
        WAITF   4
        LI      PHASE, r1
        mov.l   r9, @r1

        /* and it stays */
        LI      CFG, r1
        mov.l   @r1, r2
        mov     r2, r0
        add     #-2, r0
        LI      599, r1
        cmp/hs  r1, r0                  /* unsigned: below 2 is out of range too */
        bf      12f
        mov     #120, r2
12:     add     r2, r5
13:     mov.l   @r4, r0
        cmp/hs  r5, r0
        bf      13b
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
/* A VDP1 command (VDP1 manual 6.1): control, link, mode, colour, source / 8, size,
   the points A to D, gouraud table / 8 */
.macro CMD ctrl, link, pmod, colr, srca, size, xa, ya, xb, yb, xc, yc, xd, yd, grda
        .word   \ctrl, \link, \pmod, \colr, \srca, \size
        .word   \xa, \ya, \xb, \yb, \xc, \yc, \xd, \yd, \grda, 0
.endm
.macro SYSCLIP x, y
        CMD     0x0009, 0, 0, 0, 0, 0, 0, 0, 0, 0, \x, \y, 0, 0, 0
.endm
.macro USERCLIP x1, y1, x2, y2
        CMD     0x0008, 0, 0, 0, 0, 0, \x1, \y1, 0, 0, \x2, \y2, 0, 0, 0
.endm
.macro LOCAL x, y
        CMD     0x000A, 0, 0, 0, 0, 0, \x, \y, 0, 0, 0, 0, 0, 0, 0
.endm
.macro ENDCMD
        CMD     0x8000, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
.endm

        .balign 4
#ifndef MORE_PICTURES                   /* vdp1b.S has its own */
pictures:
        .long   fill1, copy1, v2regs1, v1regs1, 0x80000000
        .long   fill2, copy2, v2regs2, v1regs2, 0x80000000
        .long   fill3, copy3, v2regs3, v1regs3, 0x80000000
        .long   fill4, copy4, v2regs4, v1regs4, 0x80000000
        .long   0
#endif

/* Colour RAM mode 1, 2,048 colours: two entries a longword. The back screen's colour is
   the word at VRAM H'0 (BKTA = 0). VDP1's VRAM: the table at 0, characters from H'10000,
   gouraud and look-up tables from H'20000. */

/*---- 1: polygons, a polyline and a line, 16 bits a dot ----*/
fill1:  .long   CRAM,           1024, 0x00000421, 0x04430865
        .long   VRAM,           1,    0x00000000, 0
        .long   0
copy1:  .long   V1RAM,          (table1e - table1) / 4, table1
        .long   V1RAM + 0x20000, 2, gour1
        .long   0
v2regs1:
        .word   0x00E, 0x1000                   /* RAMCTL: mode 1 */
        .word   0x0E0, 0x0020                   /* SPCTL: type 0, RGB dots too */
        .word   0x0F0, 0x0005                   /* PRISA: RGB dots (pr 0) priority 5 */
        .word   0xFFFF
v1regs1:
        .word   0x00, 0x0000                    /* TVMR: 16 bits, 512 x 256 */
        .word   0x02, 0x0000                    /* FBCR: change every field */
        .word   0x06, 0x8C63                    /* EWDR: grey */
        .word   0x08, 0x0000, 0x0A, (40 << 9) | 223     /* EWLR, EWRR: 320 x 224 */
        .word   0x04, 0x0002                    /* PTMR: draw at each change */
        .word   0xFFFF
        .balign 4
table1: SYSCLIP 319, 223
        LOCAL   0, 0
        CMD     0x0004, 0, 0x0000, 0x801F, 0, 0, 10, 10, 150, 20, 140, 120, 20, 100, 0
        CMD     0x0004, 0, 0x0004, 0xFC00, 0, 0, 170, 10, 310, 10, 310, 110, 170, 110, 0x4000
        CMD     0x0005, 0, 0x0000, 0x83FF, 0, 0, 5, 130, 100, 215, 200, 130, 300, 215, 0
        CMD     0x0006, 0, 0x0000, 0xFFFF, 0, 0, 0, 0, 319, 223, 0, 0, 0, 0, 0
        CMD     0x0004, 0, 0x0003, 0x83E0, 0, 0, 60, 60, 260, 70, 250, 180, 70, 170, 0
        CMD     0x0004, 0, 0x0100, 0xFC1F, 0, 0, -30, 150, 60, 150, 60, 240, -30, 240, 0
        ENDCMD
table1e:
gour1:  .word   0x0000, 0x7FFF, 0x4210, 0x0C63  /* A darkest, B brightest, C as is */

/*---- 2: sprites over and under NBG0, 16 bits a dot ----*/
fill2:  .long   CRAM,           1024, 0x7C1F03E0, 0x04210842
        .long   VRAM,           1,    0x14A50000, 0
        .long   VRAM + 0x04000, 4096, 0x00002000, 0x00010001    /* NBG0's names */
        .long   VRAM + 0x40000, 32768, 0x01234567, 0x10203041   /* its cells */
        .long   V1RAM + 0x10000, 128, 0x80018002, 0x00420042    /* 16 x 16 RGB */
        .long   V1RAM + 0x10200, 128, 0x01234567, 0x11111111    /* 32 x 32, 4 bits */
        .long   V1RAM + 0x10400, 64,  0x00102030, 0x04040404    /* 16 x 16, 8 bits */
        .long   V1RAM + 0x10500, 16,  0x0123F567, 0x13579BDF    /* 16 x 8, 4 bits */
        .long   0
copy2:  .long   V1RAM,          (table2e - table2) / 4, table2
        .long   V1RAM + 0x20000, 8, lut2
        .long   0
v2regs2:
        .word   0x00E, 0x1000
        .word   0x010, 0x0FFF, 0x012, 0xFFFF    /* VRAM-A: NBG0's names */
        .word   0x018, 0x44FF, 0x01A, 0xFFFF    /* VRAM-B: its cells */
        .word   0x020, 0x0001                   /* BGON: NBG0 */
        .word   0x040, 0x0101, 0x042, 0x0101    /* its map, by H'4000 */
        .word   0x070, 0x0003, 0x074, 0x0005
        .word   0x078, 0x0001, 0x07C, 0x0001
        .word   0x0E0, 0x0020                   /* SPCTL: type 0, RGB dots too */
        .word   0x0F0, 0x0503, 0x0F2, 0x0601    /* PRISA, PRISB: pr 0-3 = 3, 5, 1, 6 */
        .word   0x0F8, 0x0002                   /* NBG0 2 */
        .word   0xFFFF
v1regs2:
        .word   0x00, 0x0000, 0x02, 0x0000
        .word   0x06, 0x0000                    /* EWDR: transparent */
        .word   0x08, 0x0000, 0x0A, (40 << 9) | 223
        .word   0x04, 0x0002
        .word   0xFFFF
        .balign 4
table2: SYSCLIP 319, 223
        LOCAL   8, 4
        USERCLIP 40, 30, 279, 199
        /* normal, RGB */
        CMD     0x0000, 0, 0x0028, 0, 0x2000, 0x0210, 10, 10, 0, 0, 0, 0, 0, 0, 0
        /* scaled from A to C, colour bank, inside the user clipping */
        CMD     0x0001, 0, 0x0400, 0x0130, 0x2040, 0x0420, 30, 40, 0, 0, 130, 150, 0, 0, 0
        /* distorted, 256 colours by bank */
        CMD     0x0002, 0, 0x0020, 0x0200, 0x2080, 0x0210, 150, 30, 250, 50, 270, 160, 140, 140, 0
        /* normal, look-up table, drawn outside the user clipping, across its corner */
        CMD     0x0000, 0, 0x0608, 0x4000, 0x20A0, 0x0208, 260, 190, 0, 0, 0, 0, 0, 0, 0
        /* scaled about its centre (zoom point H'A), half-transparent RGB */
        CMD     0x0A01, 0, 0x002B, 0, 0x2000, 0x0210, 60, 190, 40, 24, 0, 0, 0, 0, 0
        /* the same flipped both ways, shrunk */
        CMD     0x0031, 0, 0x0028, 0, 0x2000, 0x0210, 280, 10, 0, 0, 300, 22, 0, 0, 0
        ENDCMD
table2e:
lut2:   .word   0x0000, 0x0041, 0x8421, 0x4082, 0xFFFF, 0x0123, 0x7C00, 0x83E0
        .word   0x0456, 0x8C63, 0x0789, 0xC210, 0x0ABC, 0x801F, 0x07FF, 0xFFE0

/*---- 3: 8 bits a dot (TVM 1), sprite type A ----*/
fill3:  .long   CRAM,           1024, 0x00010022, 0x00430043
        .long   VRAM,           1,    0x10840000, 0
        .long   VRAM + 0x04000, 4096, 0x00002200, 0x00010001    /* NBG0's names */
        .long   VRAM + 0x44000, 34816, 0x00001111, 0x01010000   /* its cells */
        .long   V1RAM + 0x10000, 64,  0x00112233, 0x03050709    /* 16 x 16, 8 bits */
        .long   V1RAM + 0x10100, 64,  0x0123456F, 0x10101010    /* 16 x 32, 4 bits */
        .long   V1RAM + 0x10200, 128, 0x3F1E2D0C, 0x01020304    /* 32 x 16, 8 bits */
        .long   0
copy3:  .long   V1RAM,          (table3e - table3) / 4, table3
        .long   0
v2regs3:
        .word   0x00E, 0x1000
        .word   0x010, 0x0FFF, 0x012, 0xFFFF    /* VRAM-A: NBG0's names */
        .word   0x018, 0x44FF, 0x01A, 0xFFFF    /* VRAM-B: its cells, 256 colours */
        .word   0x020, 0x0001
        .word   0x028, 0x0010                   /* CHCTLA: NBG0 in 256 colours */
        .word   0x040, 0x0101, 0x042, 0x0101
        .word   0x070, 0x0011, 0x074, 0x0007
        .word   0x078, 0x0001, 0x07C, 0x0001
        .word   0x0E0, 0x040A                   /* SPCTL: type A, ratio where pr <= 4 */
        .word   0x0E6, 0x0030                   /* CRAOFB: sprites from colour 768 */
        .word   0x0EC, 0x0040                   /* CCCTL: the sprite layer */
        .word   0x0F0, 0x0602, 0x0F2, 0x0305    /* pr 0-3 = 2, 6, 5, 3 */
        .word   0x0F8, 0x0004
        .word   0x100, 0x000A                   /* CCRSA: ratio 10 for cc 0 */
        .word   0xFFFF
v1regs3:
        .word   0x00, 0x0001                    /* TVMR: 8 bits, 1024 x 256 */
        .word   0x02, 0x0000
        .word   0x06, 0x0000
        .word   0x08, 0x0000, 0x0A, (20 << 9) | 223     /* 320 x 224 */
        .word   0x04, 0x0002
        .word   0xFFFF
        .balign 4
table3: SYSCLIP 319, 223
        LOCAL   0, 0
        CMD     0x0004, 0, 0x0000, 0x00C5, 0, 0, 20, 20, 300, 30, 280, 200, 40, 190, 0
        /* 256 colours */
        CMD     0x0001, 0, 0x0020, 0x0000, 0x2000, 0x0210, 30, 30, 0, 0, 120, 100, 0, 0, 0
        /* 16 colours by bank, end codes off and transparent dots drawn */
        CMD     0x0000, 0, 0x00C0, 0x0070, 0x2020, 0x0220, 150, 40, 0, 0, 0, 0, 0, 0, 0
        /* 64 and 128 colours */
        CMD     0x0002, 0, 0x0010, 0x0080, 0x2040, 0x0410, 180, 120, 290, 110, 300, 200, 170, 210, 0
        CMD     0x0000, 0, 0x0018, 0x0000, 0x2040, 0x0410, 40, 150, 0, 0, 0, 0, 0, 0, 0
        CMD     0x0005, 0, 0x0000, 0x0041, 0, 0, 2, 2, 317, 2, 317, 221, 2, 221, 0
        CMD     0x0006, 0, 0x0000, 0x00FF, 0, 0, 319, 0, 0, 223, 0, 0, 0, 0, 0
        ENDCMD
table3e:

/*---- 4: MSB on, shadow, half luminance, gouraud, end codes, 16 bits a dot ----*/
fill4:  .long   CRAM,           1024, 0x00000001, 0x00020002
        .long   VRAM,           1,    0x7FFF0000, 0
        .long   V1RAM + 0x10000, 512, 0x80008421, 0x00210421    /* 32 x 32 RGB */
        .long   V1RAM + 0x10800, 32,  0x123456F7, 0x11111111    /* 16 x 16, 4 bits */
        .long   0
copy4:  .long   V1RAM,          (table4e - table4) / 4, table4
        .long   V1RAM + 0x20000, 2, gour4
        .long   V1RAM + 0x20100, 8, lut4
        .long   0
v2regs4:
        .word   0x00E, 0x1000
        .word   0x0E0, 0x0020
        .word   0x0F0, 0x0707, 0x0F2, 0x0707
        .word   0xFFFF
v1regs4:
        .word   0x00, 0x0000, 0x02, 0x0000
        .word   0x06, 0x0C63                    /* EWDR: a colour RAM dot */
        .word   0x08, 0x0000, 0x0A, (40 << 9) | 223
        .word   0x04, 0x0002
        .word   0xFFFF
        .balign 4
table4: SYSCLIP 319, 223
        LOCAL   -16, -8
        /* gouraud sprite, enlarged */
        CMD     0x0001, 0, 0x002C, 0, 0x2000, 0x0420, 26, 18, 0, 0, 186, 168, 0, 0, 0x4000
        /* end codes on, look-up table, flipped */
        CMD     0x0010, 0, 0x0008, 0x4020, 0x2100, 0x0210, 200, 30, 0, 0, 0, 0, 0, 0, 0
        CMD     0x0020, 0, 0x0008, 0x4020, 0x2100, 0x0210, 230, 30, 0, 0, 0, 0, 0, 0, 0
        /* end codes off */
        CMD     0x0000, 0, 0x0088, 0x4020, 0x2100, 0x0210, 260, 30, 0, 0, 0, 0, 0, 0, 0
        /* shadow and half luminance over the sprite */
        CMD     0x0004, 0, 0x0001, 0x8000, 0, 0, 40, 40, 120, 40, 120, 120, 40, 120, 0
        CMD     0x0004, 0, 0x0002, 0xFFFF, 0, 0, 100, 100, 190, 110, 180, 190, 90, 180, 0
        /* MSB on over the erase colour and the sprite */
        CMD     0x0004, 0, 0x8000, 0x0000, 0, 0, 150, 150, 330, 150, 330, 240, 150, 240, 0
        /* pre-clipping off, a polygon partly outside */
        CMD     0x0004, 0, 0x0800, 0x83E0, 0, 0, 290, -20, 360, 60, 290, 120, 250, 60, 0
        ENDCMD
table4e:
gour4:  .word   0x7C00, 0x03E0, 0x001F, 0x4210
lut4:   .word   0x0000, 0x8001, 0x8402, 0x8803, 0x8C04, 0x9005, 0x9406, 0x9807
        .word   0x9C08, 0xA009, 0xA40A, 0xA80B, 0xAC0C, 0xB00D, 0xB40E, 0xFFFF
