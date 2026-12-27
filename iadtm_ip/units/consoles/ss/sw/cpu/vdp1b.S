/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf
  File:   vdp1b.S

  Saturn Gate 8 step 7 (doc/SS_GATE8.md): four more pictures shown by vdp1.S's program, for
  the gate's features that need VDP1 (make vdp1b_frames; on the board SS_TEST=vdp1b). Two
  use vdp1.S's drawings.

    1. Shadows on NBG0 and on sprites: by the normal shadow code, by the top bit alone, and
       by the top bit of a sprite's own dots
    2. The rotated framebuffer in 16 bits (TVM 2): vdp1.S's second drawing, turned
    3. The rotated framebuffer in 8 bits (TVM 3): its third drawing, turned and shrunk
    4. 704 dots, a framebuffer dot for each (TVM 1), over NBG0
---------------------------------------------------------------------------------------*/
#define MORE_PICTURES
#include "vdp1.S"

        .balign 4
pictures:
        .long   fill2, scopy1, sregs1, sv1regs1, 0x80000000
        .long   sfill2, copy2, sregs2, sv1regs2, 0x80000000
        .long   sfill3, copy3, sregs3, sv1regs3, 0x80000000
        .long   fill3, scopy4, sregs4, sv1regs4, 0x80030000
        .long   0

/*---- 1: shadows, sprite type 2 ----*/
scopy1: .long   V1RAM,          (stable1e - stable1) / 4, stable1
        .long   0
sregs1: .word   0x00E, 0x1000
        .word   0x010, 0x0FFF, 0x012, 0xFFFF
        .word   0x018, 0x44FF, 0x01A, 0xFFFF
        .word   0x020, 0x0001
        .word   0x040, 0x0101, 0x042, 0x0101
        .word   0x070, 0x0003, 0x074, 0x0005
        .word   0x078, 0x0001, 0x07C, 0x0001
        .word   0x0E0, 0x0002                   /* SPCTL: type 2, palette dots only */
        .word   0x0E2, 0x0121                   /* SDCTL: on NBG0 and the back, by the top bit */
        .word   0x0F0, 0x0503
        .word   0x0F8, 0x0002
        .word   0xFFFF
sv1regs1:
        .word   0x00, 0x0000, 0x02, 0x0000
        .word   0x06, 0x0000
        .word   0x08, 0x0000, 0x0A, (40 << 9) | 223
        .word   0x04, 0x0002
        .word   0xFFFF
        .balign 4
stable1: SYSCLIP 319, 223
        LOCAL   0, 0
        /* two polygons in palette colours, priorities 0 and 1 */
        CMD     0x0004, 0, 0x0000, 0x0130, 0, 0, 20, 20, 160, 30, 150, 110, 30, 100, 0
        CMD     0x0004, 0, 0x0000, 0x4245, 0, 0, 170, 20, 300, 20, 300, 100, 170, 100, 0
        /* a sprite whose dots have the top bit */
        CMD     0x0001, 0, 0x0028, 0, 0x2000, 0x0210, 30, 130, 0, 0, 110, 200, 0, 0, 0
        /* the shadow code (H'7FE), over the sprites and beside them */
        CMD     0x0004, 0, 0x0000, 0x07FE, 0, 0, 100, 60, 220, 60, 220, 170, 100, 170, 0
        /* the top bit on, likewise */
        CMD     0x0004, 0, 0x8000, 0x0000, 0, 0, 240, 60, 310, 80, 290, 210, 200, 180, 0
        ENDCMD
stable1e:

/* Parameter table A at VRAM H'70000: Xst, Yst, their steps a line, and dX and dY */
.macro TURN xst, yst, dxst, dyst, dx, dy
        .long   VRAM + 0x70000, 1, \xst, 0
        .long   VRAM + 0x70004, 1, \yst, 0
        .long   VRAM + 0x70008, 1, 0, 0
        .long   VRAM + 0x7000C, 1, \dxst, 0
        .long   VRAM + 0x70010, 1, \dyst, 0
        .long   VRAM + 0x70014, 1, \dx, 0
        .long   VRAM + 0x70018, 1, \dy, 0
.endm

/*---- 2: 16 bits, turned by 30 degrees about the middle; the cells are still there ----*/
sfill2: TURN    0xFFFDB700, 0x00BF0000 - 0x00B00000, 0xFFFF8000, 0x0000DD80, 0x0000DD80, 0x00008000
        .long   0
sregs2: .word   0x00E, 0x1000
        .word   0x010, 0x0FFF, 0x012, 0xFFFF
        .word   0x018, 0x44FF, 0x01A, 0xFFFF
        .word   0x020, 0x0001
        .word   0x040, 0x0101, 0x042, 0x0101
        .word   0x070, 0x0003, 0x074, 0x0005
        .word   0x078, 0x0001, 0x07C, 0x0001
        .word   0x0BC, 0x0003, 0x0BE, 0x8000    /* RPTA: H'70000 */
        .word   0x0E0, 0x0020
        .word   0x0F0, 0x0503, 0x0F2, 0x0601
        .word   0x0F8, 0x0002
        .word   0xFFFF
sv1regs2:
        .word   0x00, 0x0002, 0x02, 0x0000      /* TVMR: 16 bits, 512 x 256, rotated */
        .word   0x06, 0x0000
        .word   0x08, 0x0000, 0x0A, (64 << 9) | 255     /* all of it is erased */
        .word   0x04, 0x0002
        .word   0xFFFF
        .balign 4

/*---- 3: 8 bits, turned by a quarter and shrunk ----*/
sfill3: .long   CRAM,           1024, 0x00010022, 0x00430043
        .long   VRAM,           1,    0x10840000, 0
        .long   VRAM + 0x04000, 4096, 0x00002200, 0x00010001    /* NBG0's names */
        .long   VRAM + 0x44000, 34816, 0x00001111, 0x01010000   /* its cells */
        .long   V1RAM + 0x10000, 64,  0x00112233, 0x03050709
        .long   V1RAM + 0x10100, 64,  0x0123456F, 0x10101010
        .long   V1RAM + 0x10200, 128, 0x3F1E2D0C, 0x01020304
        TURN    0x01400000, 0xFFF80000, 0xFFFE9000, 0x00000480, 0xFFFFFB80, 0x00013000
        .long   0
sregs3: .word   0x00E, 0x1000
        .word   0x010, 0x0FFF, 0x012, 0xFFFF
        .word   0x018, 0x44FF, 0x01A, 0xFFFF
        .word   0x020, 0x0001
        .word   0x028, 0x0010
        .word   0x040, 0x0101, 0x042, 0x0101
        .word   0x070, 0x0011, 0x074, 0x0007
        .word   0x078, 0x0001, 0x07C, 0x0001
        .word   0x0BC, 0x0003, 0x0BE, 0x8000
        .word   0x0E0, 0x040A
        .word   0x0E6, 0x0030
        .word   0x0EC, 0x0040
        .word   0x0F0, 0x0602, 0x0F2, 0x0305
        .word   0x0F8, 0x0004
        .word   0x100, 0x000A
        .word   0xFFFF
sv1regs3:
        .word   0x00, 0x0003, 0x02, 0x0000      /* TVMR: 8 bits, 512 x 512, rotated */
        .word   0x06, 0x0000
        .word   0x08, 0x0000, 0x0A, (32 << 9) | 511
        .word   0x04, 0x0002
        .word   0xFFFF
        .balign 4

/*---- 4: 704 dots ----*/
scopy4: .long   V1RAM,          (stable4e - stable4) / 4, stable4
        .long   0
sregs4: .word   0x00E, 0x0000                   /* mode 0: the sprites can be blended */
        .word   0x010, 0x0FFF, 0x012, 0xFFFF
        .word   0x018, 0x44FF, 0x01A, 0xFFFF
        .word   0x020, 0x0001
        .word   0x028, 0x0010
        .word   0x040, 0x0101, 0x042, 0x0101
        .word   0x070, 0x0011, 0x074, 0x0007
        .word   0x078, 0x0001, 0x07C, 0x0001
        .word   0x0E0, 0x040A
        .word   0x0E6, 0x0030
        .word   0x0EC, 0x0040
        .word   0x0F0, 0x0602, 0x0F2, 0x0305
        .word   0x0F8, 0x0004
        .word   0x100, 0x000A
        .word   0xFFFF
sv1regs4:
        .word   0x00, 0x0001, 0x02, 0x0000
        .word   0x06, 0x0000
        .word   0x08, 0x0000, 0x0A, (44 << 9) | 223     /* 704 x 224 */
        .word   0x04, 0x0002
        .word   0xFFFF
        .balign 4
stable4: SYSCLIP 703, 223
        LOCAL   0, 0
        CMD     0x0004, 0, 0x0000, 0x00C5, 0, 0, 40, 20, 660, 30, 620, 200, 80, 190, 0
        CMD     0x0001, 0, 0x0020, 0x0000, 0x2000, 0x0210, 60, 30, 0, 0, 241, 100, 0, 0, 0
        CMD     0x0000, 0, 0x00C0, 0x0070, 0x2020, 0x0220, 303, 40, 0, 0, 0, 0, 0, 0, 0
        CMD     0x0002, 0, 0x0010, 0x0080, 0x2040, 0x0410, 380, 120, 640, 110, 660, 200, 350, 210, 0
        CMD     0x0005, 0, 0x0000, 0x0041, 0, 0, 2, 2, 701, 2, 701, 221, 2, 221, 0
        CMD     0x0006, 0, 0x0000, 0x00FF, 0, 0, 703, 0, 0, 223, 0, 0, 0, 0, 0
        ENDCMD
stable4e:
