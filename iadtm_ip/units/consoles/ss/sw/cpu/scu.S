/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf
  File:   scu.S

  Saturn Gate 4 step 4 (doc/SS_GATE4.md): the SCU's DMA from the master SH-2, run from
  the BIOS slot of the whole ss top (hvl/ss_scu_sys_tb.sv, make scu_dma). The bench
  gives VDP1's VRAM, sound RAM and a cartridge (CS0) real memory; the cartridge reads
  a pattern of its address. Every transfer ends with the level's end interrupt, which a
  handler counts and clears in IST; the program waits for the count, then checks memory
  and the registers with the CPU.

    1. A 1 KB pattern in WRAM-H (H'604_0000).
    2. Level 0, direct, started by D0GO: WRAM-H to VDP1 VRAM (H'5C0_0000), 1024 bytes;
       with D0RUP and D0WUP, D0R and D0W then hold the end addresses.
    3. Level 1, direct: VDP1 VRAM + 1 to WRAM-H H'605_0002, 1000 bytes (both ends
       unaligned); every byte compared with the pattern, and the bytes around the
       destination still 0.
    4. Level 2, direct, started by V-blank-in: the cartridge (H'200_0000) to sound
       RAM (H'5A0_0000), 256 bytes; compared with the CPU's own cartridge reads.
    5. Level 0, indirect: a table of three entries at H'607_0000 (WRAM-H to VDP1 VRAM
       H'5C1_0000, the cartridge + H'1000 to sound RAM H'5A1_0000, and VDP1 VRAM
       H'5C1_0000 back to WRAM-H H'606_0000: the third reads what the first wrote);
       one end interrupt; with D0WUP, D0W then points past the table.
    6. Level 1, WRAM-H to WRAM-H: DMA illegal (vector H'4C), no end interrupt, nothing
       written.
    7. DSTA reads 0; each end interrupt was taken exactly once.
  Then STAT_M = 1.

  Results: STAT_M = 1 when everything passed, else H'100 + the check's number; any
  other exception writes H'7E.
---------------------------------------------------------------------------------------*/

#define SHARED  0x26000100              /* WRAM-H offset H'100, cache-through */
#define STAT_M  (SHARED + 0x0C)
#define PHASE   (SHARED + 0x10)         /* for the bench: the step running */
#define CNT     (SHARED + 0x40)         /* counts of vectors H'49-H'4C, a longword each */

#define SCU     0x25FE0000
#define IMS     (SCU + 0xA0)
#define IST     (SCU + 0xA4)
#define DSTA    (SCU + 0x7C)

#define PAT     0x26040000              /* the pattern, cache-through */
#define PAT_P   0x06040000              /* the same, as the SCU addresses it */
#define VRAM    0x25C00000
#define SRAM    0x25A00000
#define CART    0x22000000
#define MSTACK  0x060F0000

.macro LI val, reg
        mov.l   801f,\reg
        bra     802f
        nop
        .balign 4
801:    .long   \val
802:
.endm

.macro FAIL code
        LI      STAT_M, r1
        LI      \code, r0
        mov.l   r0, @r1
        sleep
        nop
.endm

.macro STEP n
        LI      PHASE, r1
        LI      \n, r0
        mov.l   r0, @r1
.endm

.macro WL addr, val
        LI      \addr, r1
        LI      \val, r0
        mov.l   r0, @r1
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

/* CHECKZB addr, code: the byte at addr is 0 */
.macro CHECKZB addr, code
        LI      \addr, r1
        mov.b   @r1, r0
        tst     r0, r0
        bt      803f
        FAIL    \code
803:
.endm

/* WAITL addr, val: until the longword at addr == val (the bench times out) */
.macro WAITL addr, val
        LI      \addr, r1
        LI      \val, r2
805:    mov.l   @r1, r0
        cmp/eq  r2, r0
        bf      805b
.endm

/* CMPB a, b, n, code: n bytes at a and b equal */
.macro CMPB a, b, n, code
        LI      \a, r4
        LI      \b, r5
        LI      \n, r6
806:    mov.b   @r4+, r0
        mov.b   @r5+, r1
        cmp/eq  r0, r1
        bt      807f
        FAIL    \code
807:    dt      r6
        bf      806b
.endm

/* CMPL a, b, n, code: n longwords at a and b equal */
.macro CMPL a, b, n, code
        LI      \a, r4
        LI      \b, r5
        LI      \n, r6
808:    mov.l   @r4+, r0
        mov.l   @r5+, r1
        cmp/eq  r0, r1
        bt      809f
        FAIL    \code
809:    dt      r6
        bf      808b
.endm

/* DMA lvl, r, w, c, ad, md, en: one level's registers, DxEN last */
.macro DMA lvl, r, w, c, ad, md, en
        WL      SCU + 0x20 * \lvl + 0x00, \r
        WL      SCU + 0x20 * \lvl + 0x04, \w
        WL      SCU + 0x20 * \lvl + 0x08, \c
        WL      SCU + 0x20 * \lvl + 0x0C, \ad
        WL      SCU + 0x20 * \lvl + 0x14, \md
        WL      SCU + 0x20 * \lvl + 0x10, \en
.endm

/* An end-interrupt handler: count vector v, clear IST bit b */
.macro HANDLER v, b
        mov.l   r0, @-r15
        mov.l   r1, @-r15
        LI      CNT + 4 * (\v - 0x49), r1
        mov.l   @r1, r0
        add     #1, r0
        mov.l   r0, @r1
        LI      IST, r1
        LI      ~(1 << \b), r0
        mov.l   r0, @r1
        mov.l   @r1, r0                 /* the write done before the rte */
        mov.l   @r15+, r1
        mov.l   @r15+, r0
        rte
        nop
.endm

        .text
        .global _start
vectors:
        .long   _start, MSTACK          /* 0, 1: power-on PC, SP */
        .rept   0x47                    /* 2-H'48 */
        .long   fault
        .endr
        .long   h49, h4a, h4b, h4c      /* H'49-H'4C: DMA level 2, 1, 0 end; illegal */
        .rept   128 - 0x4D
        .long   fault
        .endr

_start:
/*----------------------------------------------------------------- 1. pattern ---*/
        STEP    1
        LI      PAT, r4
        LI      256, r6
        LI      0x12345678, r0
        LI      0x9E3779B9, r1
10:     mov.l   r0, @r4
        add     #4, r4
        add     r1, r0
        dt      r6
        bf      10b
        WL      CNT + 0, 0
        WL      CNT + 4, 0
        WL      CNT + 8, 0
        WL      CNT + 12, 0
        WL      IST, 0
        LI      0xFFFFFEE0, r1          /* ICR: VECMD, the SCU gives the vector */
        mov     #1, r0
        mov.w   r0, @r1
        WL      IMS, 0xA1FF             /* DMA ends and illegal (bits 9-12) on */
        mov     #0, r0
        ldc     r0, sr

/*------------------------------------------------------- 2. level 0, GO, C to B ---*/
        STEP    2
        DMA     0, PAT_P, 0x05C00000, 1024, 0x101, 0x00010107, 0x101
        WAITL   CNT + 8, 1
        CHECKL  SCU + 0x00, 0x06040400, 0x121           /* D0R, updated */
        CHECKL  SCU + 0x04, 0x05C00400, 0x122           /* D0W, updated */
        CMPL    PAT, VRAM, 256, 0x123

/*------------------------------------------------- 3. level 1, B to C, unaligned ---*/
        STEP    3
        DMA     1, 0x05C00001, 0x06050002, 1000, 0x101, 0x00000007, 0x101
        WAITL   CNT + 4, 1
        CHECKL  SCU + 0x20, 0x05C00001, 0x131           /* D1R, kept */
        CHECKL  SCU + 0x24, 0x06050002, 0x132           /* D1W, kept */
        CMPB    PAT + 1, 0x26050002, 1000, 0x133
        CHECKZB 0x26050000, 0x134                       /* the bytes around: still 0 */
        CHECKZB 0x26050001, 0x135
        CHECKZB 0x260503EA, 0x136

/*------------------------------------------- 4. level 2, V-blank-in, A to B ---*/
        STEP    4
        DMA     2, 0x02000000, 0x05A00000, 256, 0x101, 0x00000000, 0x100
        WAITL   CNT + 0, 1
        CMPL    CART, SRAM, 64, 0x141
        WL      SCU + 0x50, 0                           /* D2EN off */

/*----------------------------------------------------- 5. level 0, indirect ---*/
        STEP    5
        WL      0x26070000, 64
        WL      0x26070004, 0x05C10000
        WL      0x26070008, PAT_P
        WL      0x2607000C, 32
        WL      0x26070010, 0x05A10000
        WL      0x26070014, 0x02001000
        WL      0x26070018, 16
        WL      0x2607001C, 0x06060000
        WL      0x26070020, 0x85C10000                  /* the last */
        DMA     0, 0, 0x06070000, 0, 0x101, 0x01000107, 0x101
        WAITL   CNT + 8, 2
        CHECKL  SCU + 0x04, 0x06070024, 0x151           /* D0W past the table */
        CHECKL  SCU + 0x00, 0x00000000, 0x152           /* D0R kept */
        CMPL    PAT, 0x25C10000, 16, 0x153
        CMPL    0x22001000, 0x25A10000, 8, 0x154
        CMPL    PAT, 0x26060000, 4, 0x155
        CHECKL  0x26060010, 0, 0x156                    /* no more */

/*------------------------------------------------------------ 6. illegal ---*/
        STEP    6
        DMA     1, PAT_P, 0x06080000, 16, 0x101, 0x00000007, 0x101
        WAITL   CNT + 12, 1
        CHECKL  0x26080000, 0, 0x161
        CHECKL  CNT + 4, 1, 0x162                       /* no end interrupt */

/*------------------------------------------------------------- 7. the end ---*/
        STEP    7
        CHECKL  DSTA, 0, 0x171
        CHECKL  CNT + 0, 1, 0x172
        CHECKL  CNT + 4, 1, 0x173
        CHECKL  CNT + 8, 2, 0x174
        CHECKL  CNT + 12, 1, 0x175

        STEP    8
        WL      STAT_M, 1
        sleep
        nop

/*----------------------------------------------------------------- handlers ---*/
h49:    HANDLER 0x49, 9
h4a:    HANDLER 0x4A, 10
h4b:    HANDLER 0x4B, 11
h4c:    HANDLER 0x4C, 12

fault:
        FAIL    0x7E
