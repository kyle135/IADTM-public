/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf
  File:   vdp2b.S

  Saturn Gate 8 step 7 (doc/SS_GATE8.md): six more pictures shown by vdp2.S's program, one
  or more for each of the gate's features that needs no VDP1 (make vdp2b_frames; on the
  board SS_TEST=vdp2b).

    1. Windows: NBG0 cut by a rectangle, NBG1 with mosaic inside a line window's diamond,
       and colour calculation in one half of the screen only
    2. NBG0 with priority by dot over NBG1 with vertical cell scroll; the line colour screen
       under NBG0, and extended colour calculation
    3. RBG0 turned by 30 degrees, a coefficient a line, which also gives the line colour
    4. RBG1 over RBG0, each with its own parameters, a coefficient a dot for RBG0
    5. 640 dots, double density interlace, NBG0 blended with NBG1
    6. 704 dots by 240 lines, single density, a 256-colour bitmap, loaded by DMA,
       under NBG1
---------------------------------------------------------------------------------------*/
#define MORE_PICTURES
#include "vdp2.S"

.macro PUT addr, val                    /* one longword */
        .long   \addr, 1, \val, 0
.endm

.macro NAMES at                         /* a page of 4,096 names, the 1,024 cells over and over */
        .long   \at + 0x0000, 1024, 0, 2
        .long   \at + 0x1000, 1024, 0, 2
        .long   \at + 0x2000, 1024, 0, 2
        .long   \at + 0x3000, 1024, 0, 2
.endm

        .balign 4
pictures:
        .long   bfill1, bregs1, 0, 0x80000000
        .long   bfill2, bregs2, 0, 0x80000000
        .long   bfill3, bregs3, 0, 0x80000000
        .long   bfill4, bregs4, 0, 0x80000000
        .long   bfill5, bregs5, 0, 0x80C20000
        .long   bfill6, bregs6, 0x20000, 0x80930000
        .long   0

bfill1: .long   CRAM,           1024, 0x00000421, 0x04430865
        .long   VRAM + 0x00000, 4096, 0x00002000, 0x00010001    /* NBG0's names */
        .long   VRAM + 0x04000, 2048, 0x00003000, 0x00000002    /* NBG1's, the same */
        .long   VRAM + 0x06000, 2048, 0x00003000, 0x00000002    /* in both halves */
        .long   VRAM + 0x08000, 112, 0x0130014E, 0xFFFE0002     /* W1's sides by line */
        .long   VRAM + 0x081C0, 112, 0x0050022E, 0x0001FFFE
        .long   VRAM + 0x40000, 65536, 0x01234567, 0x11111111
        .long   0
bregs1: .word   0x00E, 0x1000
        .word   0x010, 0x01FF, 0x012, 0xFFFF
        .word   0x018, 0xFFFF, 0x01A, 0x455F
        .word   0x020, 0x0003
        .word   0x022, 0x5702                   /* MZCTL: NBG1, 8 dots by 6 */
        .word   0x028, 0x1000
        .word   0x040, 0x0000, 0x042, 0x0000
        .word   0x044, 0x0101, 0x046, 0x0101
        .word   0x070, 0x0005, 0x074, 0x0009
        .word   0x078, 0x0001, 0x07C, 0x0001
        .word   0x080, 0x0023, 0x084, 0x0037
        .word   0x088, 0x0001, 0x08C, 0x0001
        .word   0x0C0, 0x0050, 0x0C2, 0x0018    /* W0: 40-119 by 24-199 */
        .word   0x0C4, 0x00EE, 0x0C6, 0x00C7
        .word   0x0C8, 0x0000, 0x0CA, 0x0004    /* W1: lines 4-219 */
        .word   0x0CC, 0x027E, 0x0CE, 0x00DB
        .word   0x0D0, 0x0C02                   /* NBG0 not in W0, NBG1 only in W1 */
        .word   0x0D6, 0x0800                   /* no colour calculation in W1 */
        .word   0x0DC, 0x8000, 0x0DE, 0x4000    /* W1's table */
        .word   0x0EC, 0x0002                   /* CCCTL: NBG1 */
        .word   0x108, 0x0C00
        .word   0x0F8, 0x0302
        .word   0xFFFF
        .balign 4

bfill2: .long   CRAM,           512, 0x00000421, 0x04430865
        .long   VRAM + 0x00000, 4096, 0x20002000, 0x00010001    /* the priority bit set */
        .long   VRAM + 0x04000, 4096, 0x10002800, 0x00010001    /* the calculation bit set */
        .long   VRAM + 0x08000, 112, 0x00000001, 0x00020002     /* a line colour a line */
        .long   VRAM + 0x40000, 65536, 0x01234567, 0x11111111
        .long   VRAM + 0x20000, 64, 0x00000000, 0x00038000      /* 3.5 lines more a cell */
        .long   0
bregs2: .word   0x00E, 0x0100                   /* mode 0, VRAM-A split */
        .word   0x010, 0x01FF, 0x012, 0xFFFF    /* A0: names; A1: the cell scroll table */
        .word   0x014, 0xFFDF, 0x016, 0xFFFF
        .word   0x018, 0xFFFF, 0x01A, 0x45FF
        .word   0x020, 0x0003
        .word   0x026, 0x000F                   /* SFCODE: colours 0-7 */
        .word   0x040, 0x0000, 0x042, 0x0000
        .word   0x044, 0x0101, 0x046, 0x0101
        .word   0x070, 0x0005, 0x074, 0x0009
        .word   0x078, 0x0001, 0x07C, 0x0001
        .word   0x080, 0x0003, 0x084, 0x0007
        .word   0x088, 0x0001, 0x08C, 0x0001
        .word   0x09A, 0x0100                   /* SCRCTL: NBG1's cells */
        .word   0x09C, 0x0001, 0x09E, 0x0000
        .word   0x0A8, 0x8000, 0x0AA, 0x4000    /* LCTA: a colour a line */
        .word   0x0E8, 0x0001                   /* LNCLEN: NBG0 */
        .word   0x0EA, 0x0002                   /* SFPRMD: NBG0 by dot */
        .word   0x0EC, 0x0423                   /* CCCTL: NBG0, NBG1, line colour, extended */
        .word   0x108, 0x080C, 0x10C, 0x000F
        .word   0x0F8, 0x0302
        .word   0xFFFF
        .balign 4

/* The rotation parameters: 16 bits of whole numbers, 16 of fraction */
.macro TABLE at, xst, yst, a, b, d, e, m, ka, dkal, dkad
        PUT     \at + 0x00, \xst
        PUT     \at + 0x04, \yst
        PUT     \at + 0x08, 0
        PUT     \at + 0x0C, 0
        PUT     \at + 0x10, 0x00010000
        PUT     \at + 0x14, 0x00010000
        PUT     \at + 0x18, 0
        PUT     \at + 0x1C, \a
        PUT     \at + 0x20, \b
        PUT     \at + 0x24, 0
        PUT     \at + 0x28, \d
        PUT     \at + 0x2C, \e
        PUT     \at + 0x30, 0
        PUT     \at + 0x34, 0x00A00070         /* the viewpoint: 160, 112 */
        PUT     \at + 0x38, 0
        PUT     \at + 0x3C, 0x00A00070         /* and the centre */
        PUT     \at + 0x40, 0
        PUT     \at + 0x44, \m
        PUT     \at + 0x48, \m
        PUT     \at + 0x4C, 0x00010000
        PUT     \at + 0x50, 0x00010000
        PUT     \at + 0x54, \ka
        PUT     \at + 0x58, \dkal
        PUT     \at + 0x5C, \dkad
.endm

bfill3: .long   CRAM,           1024, 0x00000421, 0x04430865
        .long   VRAM + 0x00000, 16384, 0x00010203, 0x04040404   /* cells in 256 colours */
        NAMES   VRAM + 0x20000
        .long   VRAM + 0x40000, 224, 0x01004000, 0x00800180     /* k from 0.25, a line */
        .long   VRAM + 0x50000, 1, 0x02000200, 0                /* the line colour: H'200 */
        TABLE   VRAM + 0x60000, 0, 0, 0xDDC0, 0xFFFF8000, 0x8000, 0xDDC0, 0x00200000, 0, 0x10000, 0
        TABLE   VRAM + 0x60080, 0, 0, 0x10000, 0, 0, 0x10000, 0, 0, 0, 0
        .long   0
bregs3: .word   0x00E, 0x131B                   /* A0 cells, A1 names, B0 coefficients */
        .word   0x010, 0xFFFF, 0x012, 0xFFFF, 0x014, 0xFFFF, 0x016, 0xFFFF
        .word   0x018, 0xFFFF, 0x01A, 0xFFFF, 0x01C, 0xFFFF, 0x01E, 0xFFFF
        .word   0x020, 0x0010
        .word   0x02A, 0x1000                   /* CHCTLB: RBG0 in 256 colours */
        .word   0x050, 0x0808, 0x052, 0x0808, 0x054, 0x0808, 0x056, 0x0808
        .word   0x058, 0x0808, 0x05A, 0x0808, 0x05C, 0x0808, 0x05E, 0x0808
        .word   0x0A8, 0x0002, 0x0AA, 0x8000    /* LCTA: one line colour */
        .word   0x0B4, 0x0011                   /* KTCTL: A's table, with line colours */
        .word   0x0B6, 0x0001                   /* KTAOF: H'40000 */
        .word   0x0BC, 0x0003, 0x0BE, 0x0000    /* RPTA: H'60000 */
        .word   0x0E8, 0x0010                   /* LNCLEN: RBG0 */
        .word   0x0EC, 0x0010                   /* CCCTL: RBG0 */
        .word   0x10C, 0x000A
        .word   0x0FC, 0x0003
        .word   0xFFFF
        .balign 4

bfill4: .long   CRAM,           512, 0x00000421, 0x04430865
        .long   CRAM + 0x800,   512, 0x00008000, 0x00000100     /* k by dot and line */
        .long   VRAM + 0x00000, 16384, 0x00010203, 0x04040404
        NAMES   VRAM + 0x20000
        .long   VRAM + 0x40000, 16384, 0x00000001, 0x10203040   /* RBG1's cells */
        .long   VRAM + 0x60000, 4096, 0x00002000, 0x00010001    /* and names */
        TABLE   VRAM + 0x70000, 0, 0, 0xB500, 0xFFFF4B00, 0xB500, 0xB500, 0, 0, 0x8000, 0x10000
        TABLE   VRAM + 0x70080, 0x00100000, 0, 0x18000, 0x4000, 0xFFFFC000, 0x18000, 0x00400000, 0, 0, 0
        .long   0
bregs4: .word   0x00E, 0x930B                   /* RBG0's cells and names; k in colour RAM */
        .word   0x020, 0x0030                   /* RBG0 and RBG1 */
        .word   0x028, 0x0000, 0x02A, 0x1000
        .word   0x050, 0x0808, 0x052, 0x0808, 0x054, 0x0808, 0x056, 0x0808
        .word   0x058, 0x0808, 0x05A, 0x0808, 0x05C, 0x0808, 0x05E, 0x0808
        .word   0x060, 0x1818, 0x062, 0x1818, 0x064, 0x1818, 0x066, 0x1818
        .word   0x068, 0x1818, 0x06A, 0x1818, 0x06C, 0x1818, 0x06E, 0x1818
        .word   0x0B4, 0x0001
        .word   0x0BC, 0x0003, 0x0BE, 0x8000    /* RPTA: H'70000 */
        .word   0x0EC, 0x0001                   /* CCCTL: RBG1 (NBG0's bit) */
        .word   0x108, 0x0010
        .word   0x0F8, 0x0005, 0x0FC, 0x0003
        .word   0xFFFF
        .balign 4

bfill5: .long   CRAM,           512, 0x00000421, 0x04430865
        .long   VRAM + 0x00000, 4096, 0x00002000, 0x00010001
        .long   VRAM + 0x04000, 4096, 0x00102000, 0x00010001
        .long   VRAM + 0x40000, 32768, 0x00000001, 0x10203000
        .long   0
bregs5: .word   0x00E, 0x0000                   /* mode 0: palette dots can be blended */
        .word   0x010, 0x01FF, 0x012, 0xFFFF
        .word   0x018, 0x45FF, 0x01A, 0xFFFF
        .word   0x020, 0x0003
        .word   0x040, 0x0000, 0x042, 0x0000
        .word   0x044, 0x0101, 0x046, 0x0101
        .word   0x070, 0x0003, 0x074, 0x0001
        .word   0x078, 0x0001, 0x07C, 0x0001
        .word   0x080, 0x0013, 0x084, 0x0022
        .word   0x088, 0x0000, 0x08A, 0x8000, 0x08C, 0x0001
        .word   0x0EC, 0x0002
        .word   0x108, 0x1000
        .word   0x0F8, 0x0302
        .word   0xFFFF
        .balign 4

bfill6: .long   CRAM,           1024, 0x00010022, 0x00430043
        .long   BUF,            32768, 0x00010203, 0x01010101   /* for the DMA */
        .long   VRAM + 0x40000, 4096, 0x00102300, 0x00010001
        .long   VRAM + 0x46000, 24576, 0x00000011, 0x10010000
        .long   0
bregs6: .word   0x00E, 0x1000
        .word   0x010, 0x44FF, 0x012, 0xFFFF
        .word   0x018, 0x15FF, 0x01A, 0xFFFF
        .word   0x020, 0x0003
        .word   0x028, 0x0012                   /* NBG0: a bitmap in 256 colours */
        .word   0x044, 0x1010, 0x046, 0x1010
        .word   0x070, 0x0000, 0x074, 0x0000
        .word   0x078, 0x0001, 0x07C, 0x0001
        .word   0x080, 0x0004, 0x084, 0x0002
        .word   0x088, 0x0001, 0x08C, 0x0001
        .word   0x0F8, 0x0302
        .word   0xFFFF
        .balign 4
