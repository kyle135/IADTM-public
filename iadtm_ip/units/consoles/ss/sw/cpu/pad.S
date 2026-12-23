/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf
  File:   pad.S

  Saturn Gate 9 step 3 (doc/SS_GATE9.md): the two pads, read and shown. Run from the BIOS
  slot by the master SH-2 (on the ZedBoard, SS_TEST=pad; in simulation,
  hvl/ss_zed_core_tb.sv +TEST=pad).

  Every frame, after the V-blank-in interrupt, it sends INTBACK for the peripheral data
  alone (IREG0 = 00, IREG1 = 08: both ports in 15-byte mode, IREG2 = F0; the SMPC manual,
  3.1), waits for SF = 0 and reads OREG0-7. Each port is H'F1, the ID and the data, or
  H'F0 when empty (figure 3.14). It keeps, in WRAM-H (cache-through):
    H'0600_0150  PAD1    port 1: its status byte << 16 | the pad's two data bytes
    H'0600_0154  PAD2    port 2, the same (data H'FFFF when the port is empty)
    H'0600_0158  NREAD   INTBACKs read
    H'0600_0160  OREGS   OREG0-7 as read, OREG0 the highest byte of the first longword
    H'0600_010C  STAT_M  1 once a read has finished; H'7E after an exception

  On the screen (NBG0, a 512 x 256 bitmap of 32768 colours, 320 x 224 shown), a row of
  boxes for each port, 16 x 16 dots: one for each button in the data's order (Right,
  Left, Down, Up, Start, A, C, B, R, X, Y, Z, L), white while it is pressed, grey while
  not; then one more, green for a pad and red for none. Port 1's row is at line 64, port
  2's at line 128.
---------------------------------------------------------------------------------------*/

#define SHARED  0x26000100              /* WRAM-H offset H'100, cache-through */
#define STAT_M  (SHARED + 0x0C)
#define FRAMES  (SHARED + 0x40)         /* V-blanks so far */
#define WANT    (SHARED + 0x44)         /* what the V-blank handler writes to TVMD */
#define PAD1    (SHARED + 0x50)
#define PAD2    (SHARED + 0x54)
#define NREAD   (SHARED + 0x58)
#define OREGS   (SHARED + 0x60)
#define SCU     0x25FE0000
#define IMS     (SCU + 0xA0)
#define IST     (SCU + 0xA4)
#define VDP2    0x25F80000
#define VRAM    0x25E00000
#define SMPC    0x20100000
#define IREG0   (SMPC + 0x01)
#define IREG1   (SMPC + 0x03)
#define IREG2   (SMPC + 0x05)
#define COMREG  (SMPC + 0x1F)
#define OREG0   (SMPC + 0x21)
#define SF      (SMPC + 0x63)
#define MSTACK  0x060F0000

#define C_BACK  0x8000                  /* black */
#define C_OFF   0x9CE7                  /* grey: not pressed */
#define C_ON    0xFFFF                  /* white: pressed */
#define C_PAD   0x83E0                  /* green: a pad */
#define C_NONE  0x801F                  /* red: none */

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

.macro WB addr, val
        LI      \addr, r1
        mov     #\val, r0
        mov.b   r0, @r1
.endm

        .text
        .global _start
vectors:
        .long   _start, MSTACK          /* 0, 1: power-on PC, SP */
        .rept   0x40 - 2
        .long   fault
        .endr
        .long   vblank                  /* H'40: V-blank-in */
        .rept   128 - 0x41
        .long   fault
        .endr

_start:
        LI      0xFFFFFE92, r1          /* CCR: purge, then the cache on */
        mov     #0x10, r0
        mov.b   r0, @r1
        mov     #0x01, r0
        mov.b   r0, @r1
        WL      STAT_M, 0
        WL      FRAMES, 0
        WL      WANT, 0
        WL      NREAD, 0
        WL      PAD1, 0
        WL      PAD2, 0
        WL      IST, 0
        LI      0xFFFFFEE0, r1          /* ICR: VECMD, the SCU gives the vector */
        mov     #1, r0
        mov.w   r0, @r1
        WL      IMS, 0xBFFE             /* V-blank-in only */
        mov     #0, r0
        ldc     r0, sr

        /* the display off, VDP2's registers 0 but RAMCTL */
        LI      VDP2, r1
        mov     #0, r0
        mov.w   r0, @r1
        LI      VDP2 + 0x0E, r1
        LI      0x1000, r2
        mov.w   r2, @r1
        LI      VDP2 + 0x10, r1
        LI      (0x120 - 0x10) / 4, r2
1:      mov.l   r0, @r1
        add     #4, r1
        dt      r2
        bf      1b

        /* the bitmap black: 512 x 256 dots of 2 bytes */
        LI      VRAM, r1
        LI      65536, r2
        LI      (C_BACK << 16) | C_BACK, r0
2:      mov.l   r0, @r1
        add     #4, r1
        dt      r2
        bf      2b

        /* the registers: offset, value; H'FFFF ends them */
        LI      regs, r11
        LI      VDP2, r4
        LI      0xFFFF, r5
3:      mov.w   @r11+, r0
        extu.w  r0, r0
        cmp/eq  r5, r0
        bt      4f
        mov.w   @r11+, r1
        bra     3b
        mov.w   r1, @(r0, r4)
4:      WL      WANT, 0x80000000        /* the display on at the next V-blank */

        /*------------------------------------------------------------- each frame ---*/
frame:
        LI      FRAMES, r4
        mov.l   @r4, r5
5:      mov.l   @r4, r0
        cmp/eq  r5, r0
        bt      5b

        /* INTBACK, the peripheral data alone */
        LI      SF, r1
6:      mov.b   @r1, r0
        tst     #1, r0
        bf      6b
        mov     #1, r0
        mov.b   r0, @r1
        WB      IREG0, 0x00
        WB      IREG1, 0x08
        LI      IREG2, r1
        mov     #0xF0, r0
        mov.b   r0, @r1
        WB      COMREG, 0x10
        LI      SF, r1
7:      mov.b   @r1, r0
        tst     #1, r0
        bf      7b

        /* OREG0-7 into r8 (0-3) and r9 (4-7), and into OREGS */
        LI      OREG0, r1
        mov     #8, r2
        mov     #0, r8
        mov     #0, r9
8:      mov.b   @r1, r0
        extu.b  r0, r0
        shll8   r8
        mov     r9, r3
        shlr16  r3
        shlr8   r3
        or      r3, r8
        shll8   r9
        or      r0, r9
        add     #2, r1
        dt      r2
        bf      8b
        LI      OREGS, r1
        mov.l   r8, @r1
        mov.l   r9, @(4, r1)

        /* the ports: r10 walks the bytes (index 0-7), each port's word into PAD1/PAD2 */
        mov     #0, r10
        LI      PAD1, r12
        bsr     port
        nop
        LI      PAD2, r12
        bsr     port
        nop

        LI      NREAD, r1
        mov.l   @r1, r0
        add     #1, r0
        mov.l   r0, @r1
        WL      STAT_M, 1

        /* the boxes */
        LI      PAD1, r1
        mov.l   @r1, r6
        LI      VRAM + (64 * 512 + 16) * 2, r7
        bsr     row
        nop
        LI      PAD2, r1
        mov.l   @r1, r6
        LI      VRAM + (128 * 512 + 16) * 2, r7
        bsr     row
        nop
        bra     frame
        nop

/* byte r0 = OREG(r10), from the copy at OREGS (OREG0 first); uses r1 */
getb:
        LI      OREGS, r1
        mov     r10, r0
        mov.b   @(r0, r1), r0
        rts
        extu.b  r0, r0

/* one port at r10: its word to @r12, r10 past it. H'F1: status, ID, two data bytes */
port:
        sts.l   pr, @-r15
        mov     r10, r0
        mov     #8, r1
        cmp/hs  r1, r0
        bt      9f                      /* past OREG7: none */
        bsr     getb
        nop
        mov     r0, r13                 /* the status byte */
        add     #1, r10
        mov     #0xF1 - 256, r1
        extu.b  r1, r1
        cmp/eq  r1, r13
        bf      8f
        add     #1, r10                 /* the ID */
        bsr     getb
        nop
        mov     r0, r14
        shll8   r14
        add     #1, r10
        bsr     getb
        nop
        or      r0, r14
        add     #1, r10
        shll16  r13
        or      r14, r13
        bra     7f
        mov.l   r13, @r12
8:      shll16  r13
        LI      0xFFFF, r0
        or      r0, r13
        mov.l   r13, @r12
7:      lds.l   @r15+, pr
        rts
        nop
9:      LI      0x00F0FFFF, r0
        bra     7b
        mov.l   r0, @r12

/* a row of boxes: r6 = a port's word, r7 = its first box in VRAM */
row:
        sts.l   pr, @-r15
        mov     #13, r9                 /* the buttons, bit 15 of the data first */
        mov     r6, r11
1:      LI      C_OFF, r5
        mov     r11, r0
        LI      0x8000, r1
        tst     r1, r0
        bf      2f
        LI      C_ON, r5
2:      bsr     box
        nop
        LI      22 * 2, r0
        add     r0, r7
        dt      r9
        bf/s    1b
        shll    r11
        /* the port's status */
        LI      C_NONE, r5
        mov     r6, r0
        shlr16  r0
        extu.b  r0, r0
        mov     #0xF1 - 256, r1
        extu.b  r1, r1
        cmp/eq  r1, r0
        bf      3f
        LI      C_PAD, r5
3:      bsr     box
        nop
        lds.l   @r15+, pr
        rts
        nop

/* a 16 x 16 box of colour r5 at r7 (uses r0-r3) */
box:
        mov     r5, r0
        shll16  r0
        or      r5, r0
        mov     r7, r1
        mov     #16, r2
1:      mov     #8, r3
2:      mov.l   r0, @r1
        dt      r3
        bf/s    2b
        add     #4, r1
        LI      (512 - 16) * 2, r3
        add     r3, r1
        dt      r2
        bf      1b
        rts
        nop

vblank:
        mov.l   r0, @-r15
        mov.l   r1, @-r15
        LI      WANT, r1                /* TVMD is the high half of WANT */
        mov.w   @r1, r0
        LI      VDP2, r1
        mov.w   r0, @r1
        LI      FRAMES, r1
        mov.l   @r1, r0
        add     #1, r0
        mov.l   r0, @r1
        LI      IST, r1
        LI      ~1, r0
        mov.l   r0, @r1
        mov.l   @r1, r0                 /* the write done before the rte */
        mov.l   @r15+, r1
        mov.l   @r15+, r0
        rte
        nop

fault:
        WL      STAT_M, 0x7E
        sleep
        nop

        .balign 4
regs:   .word   0x00E, 0x1000                   /* RAMCTL: mode 1, halves not split */
        .word   0x010, 0x4444, 0x012, 0xFFFF    /* VRAM-A: the bitmap */
        .word   0x018, 0xFFFF, 0x01A, 0xFFFF
        .word   0x020, 0x0001                   /* BGON: NBG0 */
        .word   0x028, 0x0032                   /* NBG0: a 512 x 256 bitmap, 32768 colours */
        .word   0x078, 0x0001, 0x07C, 0x0001    /* scale 1 */
        .word   0x0F8, 0x0001                   /* priority 1 */
        .word   0xFFFF
        .balign 4
