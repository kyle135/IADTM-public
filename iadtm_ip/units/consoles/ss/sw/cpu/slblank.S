/*---------------------------------------------------------------------------------------
  Copyright (c) 2027 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf
  File:   slblank.S

  The slave SH-2's two interrupts from outside (Sega's developer note STN-28, 2.3): H-blank
  IN, level 2, vector H'41, and V-blank IN, level 6, vector H'43, each for as long as the
  blank lasts. The master turns the display on (224 lines), starts the slave and sleeps.
  The slave counts H-blanks between V-blanks; each handler waits for the blank's end at
  TVSTAT, so it runs once for each. Three V-blanks end two whole frames: 224 each.
  Results in WRAM-H: STAT_M (H'10C) = 1, or H'101 / H'102 when the first or second frame's
  count, in H'110 and H'114, is not 224; H'7E for an exception.
---------------------------------------------------------------------------------------*/
#define SHARED      0x26000100
#define BCR1        0xFFFFFFE0
#define SMPC_COMREG 0x2010001F
#define SMPC_SF     0x20100063
#define TVMD        0x25F80000
#define TVSTAT      0x25F80004

.macro LI val, reg
        mov.l   801f,\reg
        bra     802f
        nop
        .balign 4
801:    .long   \val
802:
.endm

        .text
        .global _start
vectors:
        .long   _start, 0x060C0000
        .rept   63
        .long   fault
        .endr
        .long   hblank                  /* H'41 */
        .long   fault
        .long   vblank                  /* H'43 */
        .rept   60
        .long   fault
        .endr

_start:
        LI      SHARED, r14
        LI      BCR1, r1
        mov.l   @r1, r0
        LI      0x8000, r2
        tst     r2, r0
        bf      slave

        mov     #0, r0
        mov.l   r0, @(0x0C, r14)
        LI      TVMD, r1
        LI      0x8000, r0
        mov.w   r0, @r1
        LI      SMPC_SF, r1             /* SSHON */
1:      mov.b   @r1, r0
        tst     #1, r0
        bf      1b
        mov     #1, r0
        mov.b   r0, @r1
        LI      SMPC_COMREG, r1
        mov     #2, r0
        mov.b   r0, @r1
2:      sleep
        bra     2b
        nop

slave:  LI      0x060B0000, r15
        mov     #0, r8                  /* H-blanks since the last V-blank */
        mov     #0, r9                  /* V-blanks */
        LI      TVSTAT, r13
        mov     #0, r0
        ldc     r0, sr                  /* all levels */
3:      mov     #3, r0
        cmp/eq  r0, r9
        bf      3b
        LI      0xF0, r0
        ldc     r0, sr
        LI      224, r1
        mov.l   @(0x10, r14), r0
        cmp/eq  r0, r1
        bf/s    done
        mov     #1, r2
        mov.l   @(0x14, r14), r0
        cmp/eq  r0, r1
        bf/s    done
        mov     #2, r2
        LI      1, r0
        bra     stop
        mov.l   r0, @(0x0C, r14)
done:   LI      0x100, r0
        or      r2, r0
        mov.l   r0, @(0x0C, r14)
stop:   sleep
        bra     stop
        nop

        .balign 4
hblank: mov.l   r0, @-r15
        add     #1, r8
4:      mov.w   @r13, r0
        tst     #4, r0
        bf      4b
        mov.l   @r15+, r0
        rte
        nop

        .balign 4
vblank: mov.l   r0, @-r15
        mov.l   r1, @-r15
        mov     r9, r0                  /* the count before V-blank n (1, 2) at H'110, H'114 */
        cmp/eq  #0, r0
        bt      5f
        shll2   r0
        add     #0x0C, r0
        mov.l   r8, @(r0, r14)
5:      mov     #0, r8
6:      mov.w   @r13, r0
        tst     #8, r0
        bf      6b
        add     #1, r9
        mov.l   @r15+, r1
        mov.l   @r15+, r0
        rte
        nop

        .balign 4
fault:  LI      SHARED, r14
        mov     #0x7E, r0
        bra     stop
        mov.l   r0, @(0x0C, r14)
