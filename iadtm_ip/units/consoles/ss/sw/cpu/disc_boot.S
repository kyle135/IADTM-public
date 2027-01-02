/*---------------------------------------------------------------------------------------
  Copyright (c) 2027 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf
  File:   disc_boot.S

  The program of our own bootable test disc (Saturn Gate 10 step 7, doc/SS_GATE10.md;
  the disc is made by sw/tools/ss_test_disc.py --boot). Two sections, each linked and
  written to the disc by itself:

  .aip    the application initial program: the BIOS runs it after the area code, inside
          the initial program at H'0600_2000. Position independent. It notes its stack
          pointer and VBR and jumps to the first file.
  .first  the first file (1ST.BIN), which the BIOS puts at H'0601_0000. Its last longword
          makes the sum of its longwords 0.

  The first file checks its own sum, starts the slave with SSHON, puts a handler in the
  slave's vector H'64 (the System Program User's Manual: the slave's vectors are at
  H'0600_0400 and its FRT input capture is for messages from the master), and waits for
  the handler's answer to MINIT. Then the back screen turns green (red after a failure).

  RESULT (H'060C_0000): STATUS = 1 passed, else H'100 + the check's number; then the
  stack pointer, the master's VBR, the slave's VBR and the number of messages answered.
---------------------------------------------------------------------------------------*/
#define RESULT  0x260C0000
#define FIRST   0x26010000              /* cache-through */
#define SVEC64  0x26000590              /* H'0600_0400 + 4 * H'64 */
#define SMPC_COMREG 0x2010001F
#define SMPC_SF     0x20100063
#define MINIT       0x21000000              /* the slave's FRT input capture (ST-202) */
#define FTCSR       0xFFFFFE11
#define VDP2_VRAM   0x25E00000
#define VDP2_REGS   0x25F80000

.macro LI val, reg
        mov.l   801f,\reg
        bra     802f
        nop
        .balign 4
801:    .long   \val
802:
.endm

/* SMPC cmd: wait for SF = 0, SF = 1, COMREG = cmd, wait for SF = 0 */
.macro SMPC cmd
        LI      SMPC_SF, r1
901:    mov.b   @r1, r0
        tst     #1, r0
        bf      901b
        mov     #1, r0
        mov.b   r0, @r1
        LI      SMPC_COMREG, r2
        mov     #\cmd, r0
        mov.b   r0, @r2
902:    mov.b   @r1, r0
        tst     #1, r0
        bf      902b
.endm

/* REG16 offset, value: a VDP2 register (r8 = VDP2_REGS) */
.macro REG16 off, val
        LI      \off, r0
        LI      \val, r1
        mov.w   r1, @(r0, r8)
.endm

        .section .aip, "ax"
        .balign 4
        LI      RESULT, r1
        mov     #0, r0
        mov.l   r0, @r1
        mov.l   r15, @(4, r1)
        stc     vbr, r0
        mov.l   r0, @(8, r1)
        LI      0x06010000, r0
        jmp     @r0
        nop

        .section .first, "ax"
        .balign 4
        mov.l   sr_mask, r0
        ldc     r0, sr

        /* 1: the file arrived whole */
        LI      FIRST, r1
        LI      first_longs, r2
        mov     #0, r0
1:      mov.l   @r1+, r3
        dt      r2
        bf/s    1b
        add     r3, r0
        tst     r0, r0
        bf/s    fail
        mov     #1, r7

        /* 2: the slave, started by the BIOS, answers 16 messages */
        LI      RESULT, r9
        mov     #0, r0
        mov.l   r0, @(12, r9)
        mov.l   r0, @(16, r9)
        SMPC    3                       /* SSHOFF */
        SMPC    2                       /* SSHON */
        LI      600000, r2              /* about 0.1 s for the BIOS's start of the slave */
1:      dt      r2
        bf      1b
        LI      slave_msg, r0
        LI      SVEC64, r1
        mov.l   r0, @r1
        mov     #0, r10                 /* messages sent */
next:   LI      MINIT, r1
        mov     #-1, r0
        mov.w   r0, @r1
        add     #1, r10
        LI      100000, r2
1:      mov.l   @(16, r9), r0
        cmp/eq  r10, r0
        bt      2f
        dt      r2
        bf      1b
        bra     fail
        mov     #2, r7
2:      mov     #16, r0
        cmp/eq  r0, r10
        bf      next

        mov     #1, r7
        LI      0x8200, r6              /* green */
        bra     show
        nop

fail:   LI      0x100, r0
        add     r0, r7
        LI      0x8010, r6              /* red */

        /* The back screen alone, in one colour; then the status */
show:   LI      VDP2_VRAM, r1
        mov.w   r6, @r1
        LI      VDP2_REGS, r8
        REG16   0x20, 0                 /* BGON: no screens */
        REG16   0xF0, 0                 /* PRISA-PRISD: no sprites */
        REG16   0xF2, 0
        REG16   0xF4, 0
        REG16   0xF6, 0
        REG16   0xAC, 0                 /* BKTAU, BKTAL: one colour at VRAM 0 */
        REG16   0xAE, 0
        REG16   0x110, 0                /* CLOFEN */
        REG16   0xEC, 0                 /* CCCTL */
        REG16   0x00, 0x8000            /* TVMD: display on, 320 x 224 */
        LI      RESULT, r9
        mov.l   r7, @r9
1:      bra     1b
        nop

/* The slave's handler for its FRT input capture */
        .balign 4
slave_msg:
        mov.l   r0, @-r15
        mov.l   r1, @-r15
        LI      FTCSR, r1
        mov.b   @r1, r0
        mov     #0, r0
        mov.b   r0, @r1
        LI      RESULT, r1
        stc     vbr, r0
        mov.l   r0, @(12, r1)
        mov.l   @(16, r1), r0
        add     #1, r0
        mov.l   r0, @(16, r1)
        mov.l   @r15+, r1
        mov.l   @r15+, r0               /* not in the slot: rte has taken PC and SR by then */
        rte
        nop

        .balign 4
sr_mask: .long  0x000000F0
