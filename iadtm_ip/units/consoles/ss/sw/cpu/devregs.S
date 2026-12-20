/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf
  File:   devregs.S

  Saturn Gate 3 step 3 (doc/SS_GATE3.md): the device registers, run by the master SH-2
  from the BIOS slot of the whole ss top (hvl/ss_devregs_tb.sv). The bench builds the top
  with CD_PERIOD 2000 and CD_CMD_CLOCKS 200 (SMPC clocks), so the CD block reports and
  answers sooner than on the console. The slave stays off (no SSHON).

    1. CD block: CR1-CR4 read "CDBLOCK" (before the first status report), HIRQ and
       HMASK H'FFFF.
    2. SCU: IMS reads H'BFFF after reset, then what is written; after a write of 0,
       IST has no bit set but the live sources' (V-blank, H-blank, sound, SMPC, pad,
       draw end: decision N); VER reads 4; a DMA register (D0R, H'00) and a timer register (T0C, H'90)
       read back what was written; past the SCU's window (+H'100) reads 0 (no mirror).
    3. SCSP: H'0200 to H'400 (as the BIOS writes it), a slot word and a DSP longword read
       back; +H'1400, past the SCSP's window, reads 0.
    4. VDP1: TVMR and FBCR read back as written; MODR = VER 1 with FBCR's EOS, DIE, DIL,
       FCM and TVMR's VBE, TVM; EDSR 0; PTMR = 1 starts a draw of a table with
       END alone: EDSR CEF.
    5. VDP2: TVMD 0 after reset, then DISP with VRESO 240 lines read back; VRSIZE's
       VRAMSZ reads back, VER 0; TVSTAT's ODD 1, PAL 0; a BGON write reads back;
       +H'200 and +H'220, past the registers' window, read 0.
    6. VDP2 timing: TVSTAT VBLANK goes 0, and VDP1 draws; V-blank does not change the
       frame (EDSR CEF still 1), its end does: EDSR = BEF, CEF 0.
    7. HCNT/VCNT: an EXTEN read just after H-blank starts latches them (HCT0 0, HCNT
       = 2 x a dot of 320-426, the line under 263), and a later read latches new
       values; with EXLTEN set a read latches nothing.
    8. CD block: command 01 (hardware info): CMOK clears at the CR4 write, then sets,
       with CR1-CR4 = H'0700 H'0201 0 H'0400;
       after the CR4 read, the next status report: CR1 H'27FF, CR2-CR4 H'FFFF, SCDQ.
    9. VDP2's memories with the picture on and NBG0 holding every VRAM slot: longword,
       word and byte writes to VRAM-A and VRAM-B and to colour RAM read back, and colour
       RAM mode 0 copies its first half into the second.
  Then STAT_M = 1.

  Results: STAT_M = 1 when everything passed, else H'100 + the check's number; any
  exception writes H'7E.
---------------------------------------------------------------------------------------*/

#define SHARED  0x26000100              /* WRAM-H offset H'100, cache-through */
#define STAT_M  (SHARED + 0x0C)
#define PHASE   (SHARED + 0x10)         /* for the bench: the step running */

#define CDB     0x25890000
#define HIRQ    (CDB + 0x08)
#define HMASK   (CDB + 0x0C)
#define CR1     (CDB + 0x18)
#define CR2     (CDB + 0x1C)
#define CR3     (CDB + 0x20)
#define CR4     (CDB + 0x24)

#define SCU     0x25FE0000
#define VDP1    0x25D00000
#define VDP1V   0x25C00000
#define VDP2    0x25F80000
#define V2VRAM  0x25E00000
#define V2CRAM  0x25F00000
#define SCSP    0x25B00000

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

/* WW addr, val: one word.  WL addr, val: one longword. */
.macro WW addr, val
        LI      \addr, r1
        LI      \val, r0
        mov.w   r0, @r1
.endm

.macro WL addr, val
        LI      \addr, r1
        LI      \val, r0
        mov.l   r0, @r1
.endm

.macro WB addr, val
        LI      \addr, r1
        mov     #\val, r0
        mov.b   r0, @r1
.endm

/* CHECKW addr, mask, val, code: (word at addr & mask) == val, else FAIL code */
.macro CHECKW addr, mask, val, code
        LI      \addr, r1
        mov.w   @r1, r0
        extu.w  r0, r0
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

/* WAITW addr, mask, val: until (word at addr & mask) == val (the bench times out) */
.macro WAITW addr, mask, val
        LI      \addr, r1
        LI      \mask, r2
        LI      \val, r3
805:    mov.w   @r1, r0
        extu.w  r0, r0
        and     r2, r0
        cmp/eq  r3, r0
        bf      805b
.endm

        .text
        .global _start
vectors:
        .long   _start, MSTACK          /* 0, 1: power-on PC, SP */
        .rept   126                     /* 2-127 */
        .long   fault
        .endr

_start:
/*--------------------------------------------------------- 1. CD block at reset ---*/
        STEP    1
        CHECKW  CR1, 0xFFFF, 0x0043, 0x101
        CHECKW  CR2, 0xFFFF, 0x4442, 0x102
        CHECKW  CR3, 0xFFFF, 0x4C4F, 0x103
        CHECKW  CR4, 0xFFFF, 0x434B, 0x104
        CHECKW  HIRQ, 0xFFFF, 0xFFFF, 0x105
        CHECKW  HMASK, 0xFFFF, 0xFFFF, 0x106

/*---------------------------------------------------------------------- 2. SCU ---*/
        STEP    2
        CHECKL  SCU + 0xA0, 0x0000BFFF, 0x111
        WL      SCU + 0xA0, 0x00001234
        CHECKL  SCU + 0xA0, 0x00001234, 0x112
        WL      SCU + 0xA4, 0x00000000
        CHECKW  SCU + 0xA6, 0xDE38, 0x0000, 0x113    /* only live sources' bits */
        CHECKL  SCU + 0xC8, 0x00000004, 0x114
        WL      SCU + 0x00, 0x06012344
        CHECKL  SCU + 0x00, 0x06012344, 0x115
        WL      SCU + 0x90, 0x000003FF
        CHECKL  SCU + 0x90, 0x000003FF, 0x116
        CHECKL  SCU + 0x100, 0x00000000, 0x117    /* no mirror (ss_map, Gate 0) */
        CHECKL  SCU + 0x1A0, 0x00000000, 0x118

/*--------------------------------------------------------------------- 3. SCSP ---*/
        STEP    3
        WW      SCSP + 0x400, 0x0200
        CHECKW  SCSP + 0x400, 0xFFFF, 0x0200, 0x121
        WW      SCSP + 0x002, 0xA5C3
        CHECKW  SCSP + 0x002, 0xFFFF, 0xA5C3, 0x122
        WL      SCSP + 0xEE0, 0x12345678
        CHECKL  SCSP + 0xEE0, 0x12345678, 0x123
        CHECKW  SCSP + 0x1400, 0xFFFF, 0x0000, 0x124 /* no mirror */
        CHECKW  SCSP + 0x000, 0xFFFF, 0x0000, 0x125 /* the word beside 0x002 */

/*--------------------------------------------------------------------- 4. VDP1 ---*/
        STEP    4
        CHECKW  VDP1 + 0x10, 0xFFFF, 0x0000, 0x131  /* EDSR */
        CHECKW  VDP1 + 0x16, 0xFFFF, 0x1000, 0x132  /* MODR: VER 1 */
        WW      VDP1 + 0x00, 0x0009                 /* TVMR: VBE, TVM 1 */
        WW      VDP1 + 0x02, 0x0017                 /* FBCR: EOS DIL FCM FCT */
        CHECKW  VDP1 + 0x00, 0xFFFF, 0x0009, 0x133
        CHECKW  VDP1 + 0x02, 0xFFFF, 0x0017, 0x134
        CHECKW  VDP1 + 0x16, 0xFFFF, 0x10B9, 0x135
        WW      VDP1V + 0x00, 0x8000                /* a command table of END alone */
        WW      VDP1 + 0x04, 0x0001                 /* PTMR: draw now */
        WAITW   VDP1 + 0x10, 0x0002, 0x0002         /* CEF: END was read */
        CHECKW  VDP1 + 0x04, 0xFFFF, 0x0001, 0x137
        WW      VDP1 + 0x04, 0x0000
        CHECKW  VDP1 + 0x16, 0xFFFF, 0x10B9, 0x138  /* PTM1 0 */

/*--------------------------------------------------------------------- 5. VDP2 ---*/
        STEP    5
        CHECKW  VDP2 + 0x000, 0xFFFF, 0x0000, 0x141 /* TVMD */
        CHECKW  VDP2 + 0x004, 0x000B, 0x000A, 0x142 /* TVSTAT: VBLANK (DISP 0), ODD */
        WW      VDP2 + 0x000, 0x8010                /* DISP, VRESO 240 */
        CHECKW  VDP2 + 0x000, 0xFFFF, 0x8010, 0x143
        WW      VDP2 + 0x006, 0x8000                /* VRSIZE: VRAMSZ */
        CHECKW  VDP2 + 0x006, 0xFFFF, 0x8000, 0x144
        CHECKW  VDP2 + 0x004, 0x0003, 0x0002, 0x145 /* ODD 1, PAL 0 */
        WL      VDP2 + 0x020, 0x0000013F            /* BGON, MZCTL */
        CHECKL  VDP2 + 0x020, 0x0000013F, 0x146
        CHECKL  VDP2 + 0x220, 0x00000000, 0x147     /* no mirror */
        CHECKW  VDP2 + 0x200, 0xFFFF, 0x0000, 0x148

/*-------------------------------------------------------------- 6. VDP2 timing ---*/
        STEP    6
        WAITW   VDP2 + 0x004, 0x0008, 0x0000        /* out of V-blank */
        WW      VDP1 + 0x04, 0x0001                 /* a draw in this field */
        WAITW   VDP1 + 0x10, 0x0002, 0x0002         /* CEF */
        WAITW   VDP2 + 0x004, 0x0008, 0x0008        /* V-blank */
        CHECKW  VDP1 + 0x10, 0x0002, 0x0002, 0x150  /* no change yet: CEF still */
        WAITW   VDP2 + 0x004, 0x0008, 0x0000        /* and out: the frame changed */
        CHECKW  VDP1 + 0x10, 0xFFFF, 0x0001, 0x151  /* EDSR: BEF, CEF 0 */

/*---------------------------------------------------------------- 7. HCNT/VCNT ---*/
        STEP    7
        WAITW   VDP2 + 0x004, 0x0004, 0x0000        /* out of H-blank */
        WAITW   VDP2 + 0x004, 0x0004, 0x0004        /* H-blank: the dot is 320-426 */
        LI      VDP2 + 0x002, r1
        mov.w   @r1, r0                             /* latch */
        LI      VDP2 + 0x008, r1
        mov.l   @r1, r8                             /* HCNT, VCNT */
        mov     r8, r0
        tst     #1, r0
        bt      71f
        FAIL    0x161                               /* HCT0 set: the 352 form? */
71:     extu.w  r8, r0                              /* VCNT */
        LI      263, r2
        cmp/hs  r2, r0
        bf      72f
        FAIL    0x162
72:     mov     r8, r0
        shlr16  r0                                  /* HCNT = 2 x the dot: 640-852 */
        LI      854, r2
        cmp/hs  r2, r0
        bt      721f
        LI      640, r2
        cmp/hs  r2, r0
        bt      73f
721:    FAIL    0x163
73:     mov     #100, r3                            /* a little time */
74:     dt      r3
        bf      74b
        LI      VDP2 + 0x002, r1
        mov.w   @r1, r0                             /* latch again */
        LI      VDP2 + 0x008, r1
        mov.l   @r1, r9
        cmp/eq  r8, r9
        bf      75f
        FAIL    0x164                               /* the second latch didn't move */
75:     WW      VDP2 + 0x002, 0x0200                /* EXLTEN: reads no longer latch */
        mov     #100, r3
76:     dt      r3
        bf      76b
        LI      VDP2 + 0x002, r1
        mov.w   @r1, r0
        LI      VDP2 + 0x008, r1
        mov.l   @r1, r0
        cmp/eq  r9, r0
        bt      77f
        FAIL    0x165
77:     CHECKW  VDP2 + 0x002, 0xFFFF, 0x0200, 0x166

/*-------------------------------------------------------- 8. CD block command ---*/
        STEP    8
        WW      HIRQ, 0x0001                            /* all but CMOK cleared */
        CHECKW  HIRQ, 0xFFFF, 0x0001, 0x171
        WW      CR1, 0x0100
        WW      CR2, 0x0000
        WW      CR3, 0x0000
        WW      CR4, 0x0000
        CHECKW  HIRQ, 0x0001, 0x0000, 0x172             /* not yet */
        WAITW   HIRQ, 0x0001, 0x0001
        CHECKW  CR1, 0xFFFF, 0x0700, 0x173
        CHECKW  CR2, 0xFFFF, 0x0201, 0x174
        CHECKW  CR3, 0xFFFF, 0x0000, 0x175
        CHECKW  CR4, 0xFFFF, 0x0400, 0x176
        WW      HIRQ, 0x0000
        WAITW   HIRQ, 0x0400, 0x0400                    /* SCDQ */
        CHECKW  CR1, 0xFFFF, 0x27FF, 0x177
        CHECKW  CR2, 0xFFFF, 0xFFFF, 0x178
        CHECKW  CR3, 0xFFFF, 0xFFFF, 0x179
        CHECKW  CR4, 0xFFFF, 0xFFFF, 0x17A

/*------------------------------------------------------------- 9. VDP2 memory ---*/
        STEP    9
        WL      V2VRAM + 0x00000, 0x01234567
        WL      V2VRAM + 0x7FFFC, 0x89ABCDEF
        WW      V2VRAM + 0x00002, 0xBEEF
        WB      V2VRAM + 0x7FFFD, 0x5A
        CHECKL  V2VRAM + 0x00000, 0x0123BEEF, 0x181
        CHECKL  V2VRAM + 0x7FFFC, 0x895ACDEF, 0x182
        WL      V2CRAM + 0x010, 0x11223344              /* RAMCTL 0: mode 0 */
        WW      V2CRAM + 0x812, 0x5566                  /* the second half alone */
        CHECKL  V2CRAM + 0x010, 0x11223344, 0x183
        CHECKL  V2CRAM + 0x810, 0x11225566, 0x184

        STEP    10
        WL      STAT_M, 1
        sleep
        nop

/*---------------------------------------------------------------------- fault ---*/
fault:
        FAIL    0x7E
