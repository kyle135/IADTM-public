/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
  File:   smpc.S

  Saturn Gate 3 step 2 (doc/SS_GATE3.md): the SMPC's commands, run by the master SH-2
  from the BIOS slot of the whole ss top (hvl/ss_smpc_sys_tb.sv). Shared words are in
  WRAM-H through the cache-through area. Each command goes the manual's way (section
  2.2): wait for SF = 0, set SF, write the IREGs and COMREG, wait for SF = 0, then check
  OREG31 = the command's code.

  Master, from power-on (INTBACK's SMEM1 is 0):
    1. MSHON, SNDON, SNDOFF, CDOFF, CDON, RESENAB, RESDISA: OREG31 and SF.
    2. SETTIME 2026-12-16 (Wednesday) 12:34:56, then INTBACK: STE, the time (the bench's
       RTC second is longer than the run), OREG9-11, SR = H'40.
    3. SETSMEM H'11 H'22 H'33 H'44, INTBACK: OREG12-15.
    4. The slave: SSHON, wait for it to count HELLO, SSHOFF; twice.
    5. NMIREQ: the master waits in a loop for its NMI handler to count; the PC the NMI
       stacked must be in that loop, and SF = 0, OREG31 = H'18.
    6. With the slave on, CKCHG352 and then CKCHG320, each the same way as NMIREQ, and
       INTBACK's DOTSEL (OREG10 bit 6) after each. The slave must not count HELLO again
       (CKCHG turns it off).
    7. SETSMEM H'5A ..., then SYSRES, and loop.
  Master, after SYSRES (SMEM1 = H'5A): SF = 0 and OREG31 = H'0D as it restarts (read
  before its INTBACK), STE still set, SMEM kept; the bench's WRAM-H keeps the NMI count
  (3) and HELLO (3); then STAT_M = 1.
  Slave: adds 1 to HELLO, then sleeps.

  Results: STAT_M = 1 when everything passed, else H'100 + the check's number; any
  exception but NMI writes H'7E.
---------------------------------------------------------------------------------------*/

#define SHARED  0x26000100              /* WRAM-H offset H'100, cache-through */
#define HELLO   (SHARED + 0x00)         /* the slave's starts */
#define NMIS    (SHARED + 0x04)         /* the master's NMIs */
#define NMI_PC  (SHARED + 0x08)         /* the PC the last NMI stacked */
#define STAT_M  (SHARED + 0x0C)
#define PHASE   (SHARED + 0x10)         /* for the bench: the step running */

#define SMPC    0x20100000
#define IREG(n)  (SMPC + 0x01 + 2 * (n))
#define OREG(n)  (SMPC + 0x21 + 2 * (n))
#define COMREG  (SMPC + 0x1F)
#define SR      (SMPC + 0x61)
#define SF      (SMPC + 0x63)
#define BCR1    0xFFFFFFE0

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

/* WB addr, val: one byte */
.macro WB addr, val
        LI      \addr, r1
        LI      \val, r0
        mov.b   r0, @r1
.endm

/* CHECKB addr, mask, val, code: (byte at addr & mask) == val, else FAIL code */
.macro CHECKB addr, mask, val, code
        LI      \addr, r1
        mov.b   @r1, r0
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

/* ISSUE cmd: wait for SF = 0, set SF, write COMREG */
.macro ISSUE cmd
        LI      SF, r1
805:    mov.b   @r1, r0
        tst     #1, r0
        bf      805b
        mov     #1, r0
        mov.b   r0, @r1
        WB      COMREG, \cmd
.endm

/* DONE cmd, code: wait for SF = 0, then OREG31 = cmd */
.macro DONE cmd, code
        LI      SF, r1
806:    mov.b   @r1, r0
        tst     #1, r0
        bf      806b
        CHECKB  OREG(31), 0xFF, \cmd, \code
.endm

/* CMD cmd, code: a whole command */
.macro CMD cmd, code
        ISSUE   \cmd
        DONE    \cmd, \code
.endm

/* CMDNMI cmd, code: a command that ends in an NMI. The master waits in a loop for the
   NMI count to move; the PC the NMI stacked must be in the loop. */
.macro CMDNMI cmd, code
        LI      NMIS, r3
        mov.l   @r3, r4
        ISSUE   \cmd
807:    mov.l   @r3, r0
        cmp/eq  r4, r0
        bt      807b
808:
        LI      NMI_PC, r1
        mov.l   @r1, r0
        LI      807b, r2
        cmp/hs  r2, r0                  /* NMI_PC >= the loop's start */
        bt      809f
        FAIL    \code + 0x10
809:    LI      808b, r2
        cmp/hi  r0, r2                  /* the loop's end > NMI_PC */
        bt      810f
        FAIL    \code + 0x20
810:    DONE    \cmd, \code
.endm

/* INTBACK_STATUS code */
.macro INTBACK_STATUS code
        WB      IREG(0), 0x01
        WB      IREG(1), 0x00
        WB      IREG(2), 0xF0
        CMD     0x10, \code
.endm

        .text
        .global _start
vectors:
        .long   _start, MSTACK          /* 0, 1: power-on PC, SP */
        .rept   9                       /* 2-10 */
        .long   fault
        .endr
        .long   nmi                     /* 11 */
        .rept   116                     /* 12-127 */
        .long   fault
        .endr

_start:
        LI      BCR1, r1
        mov.l   @r1, r0
        LI      0x8000, r2
        tst     r2, r0
        bt      master
        LI      slave, r0               /* beyond bra's reach */
        jmp     @r0
        nop

/*--------------------------------------------------------------------- master ---*/
master:
        STEP    0
        LI      OREG(31), r1            /* the last command's code, before INTBACK */
        mov.b   @r1, r10
        LI      SF, r1
        mov.b   @r1, r11
        INTBACK_STATUS 0x101
        LI      OREG(12), r1
        mov.b   @r1, r0
        extu.b  r0, r0
        cmp/eq  #0x5A, r0
        bf      cold
        LI      after_sysres, r0
        jmp     @r0
        nop

cold:
        LI      SHARED, r1
        mov     #0, r0
        mov.l   r0, @(0x00, r1)         /* HELLO */
        mov.l   r0, @(0x04, r1)         /* NMIS */
        mov.l   r0, @(0x08, r1)         /* NMI_PC */
        mov.l   r0, @(0x0C, r1)         /* STAT_M */
        /* after power-on: STE 0, RESD 1, SR = H'40 */
        CHECKB  OREG(0), 0xC0, 0x40, 0x102
        CHECKB  SR, 0xFF, 0x40, 0x103

        /* 1. the commands without a result */
        STEP    1
        CMD     0x00, 0x110             /* MSHON */
        CMD     0x06, 0x111             /* SNDON */
        CMD     0x07, 0x112             /* SNDOFF */
        CMD     0x09, 0x113             /* CDOFF */
        CMD     0x08, 0x114             /* CDON */
        CMD     0x19, 0x115             /* RESENAB */
        CMD     0x1A, 0x116             /* RESDISA */

        /* 2. SETTIME, INTBACK */
        STEP    2
        WB      IREG(0), 0x20
        WB      IREG(1), 0x26
        WB      IREG(2), 0x3C           /* Wednesday, December */
        WB      IREG(3), 0x16
        WB      IREG(4), 0x12
        WB      IREG(5), 0x34
        WB      IREG(6), 0x56
        CMD     0x16, 0x120             /* SETTIME */
        INTBACK_STATUS 0x121
        CHECKB  OREG(0), 0xC0, 0xC0, 0x122      /* STE, RESD */
        CHECKB  OREG(1), 0xFF, 0x20, 0x123
        CHECKB  OREG(2), 0xFF, 0x26, 0x124
        CHECKB  OREG(3), 0xFF, 0x3C, 0x125
        CHECKB  OREG(4), 0xFF, 0x16, 0x126
        CHECKB  OREG(5), 0xFF, 0x12, 0x127
        CHECKB  OREG(6), 0xFF, 0x34, 0x128
        CHECKB  OREG(7), 0xFF, 0x56, 0x129
        CHECKB  OREG(8), 0xFF, 0x00, 0x12A
        CHECKB  OREG(9), 0xFF, 0x04, 0x12B      /* North America */
        CHECKB  OREG(10), 0xFF, 0x34, 0x12C     /* 320, the 68000 off */
        CHECKB  OREG(11), 0xFF, 0x40, 0x12D     /* the CD on */
        CHECKB  SR, 0xFF, 0x40, 0x12E

        /* 3. SETSMEM */
        STEP    3
        WB      IREG(0), 0x11
        WB      IREG(1), 0x22
        WB      IREG(2), 0x33
        WB      IREG(3), 0x44
        CMD     0x17, 0x130
        INTBACK_STATUS 0x131
        CHECKB  OREG(12), 0xFF, 0x11, 0x132
        CHECKB  OREG(13), 0xFF, 0x22, 0x133
        CHECKB  OREG(14), 0xFF, 0x33, 0x134
        CHECKB  OREG(15), 0xFF, 0x44, 0x135

        /* 4. the slave, started and stopped twice */
        STEP    4
        mov     #1, r8
        bsr     slave_round
        nop
        mov     #2, r8
        bsr     slave_round
        nop

        /* 5. NMIREQ */
        STEP    5
        CMDNMI  0x18, 0x150
        CHECKL  NMIS, 1, 0x158

        /* 6. CKCHG352 and CKCHG320, with the slave on */
        STEP    6
        CMD     0x02, 0x160             /* SSHON */
        LI      HELLO, r1
1:      mov.l   @r1, r0
        cmp/eq  #3, r0
        bf      1b
        CMDNMI  0x0E, 0x161             /* CKCHG352 */
        CHECKL  NMIS, 2, 0x162
        INTBACK_STATUS 0x163
        CHECKB  OREG(10), 0x40, 0x40, 0x164     /* DOTSEL 352 */
        CMDNMI  0x0F, 0x165             /* CKCHG320 */
        CHECKL  NMIS, 3, 0x166
        INTBACK_STATUS 0x167
        CHECKB  OREG(10), 0x40, 0x00, 0x168     /* DOTSEL 320 */
        CHECKL  HELLO, 3, 0x169         /* the slave stayed off */

        /* 7. SYSRES, with SMEM1 = H'5A to tell the restart from power-on */
        STEP    7
        WB      IREG(0), 0x5A
        WB      IREG(1), 0x22
        WB      IREG(2), 0x33
        WB      IREG(3), 0x44
        CMD     0x17, 0x170
        ISSUE   0x0D
2:      bra     2b
        nop

after_sysres:
        STEP    8
        mov     r11, r0                 /* SF at the restart */
        tst     #1, r0
        bt      5f
        FAIL    0x180
5:      extu.b  r10, r0                 /* OREG31 at the restart: SYSRES's code */
        cmp/eq  #0x0D, r0
        bt      6f
        FAIL    0x181
6:
        CHECKB  OREG(0), 0x80, 0x80, 0x182      /* STE kept */
        CHECKB  OREG(13), 0xFF, 0x22, 0x183
        CHECKB  OREG(15), 0xFF, 0x44, 0x184
        CHECKL  NMIS, 3, 0x185
        CHECKL  HELLO, 3, 0x186
        LI      STAT_M, r1
        mov     #1, r0
        mov.l   r0, @r1
        sleep
        nop

/* slave_round: SSHON, wait for HELLO = r8, SSHOFF */
slave_round:
        sts     pr, r14
        CMD     0x02, 0x140             /* SSHON */
        LI      HELLO, r1
3:      mov.l   @r1, r0
        cmp/eq  r8, r0
        bf      3b
        mov     #100, r0
4:      dt      r0
        bf      4b
        CMD     0x03, 0x141             /* SSHOFF */
        lds     r14, pr
        rts
        nop

/*---------------------------------------------------------------------- slave ---*/
slave:
        LI      HELLO, r1
        mov.l   @r1, r0
        add     #1, r0
        mov.l   r0, @r1
        sleep
        nop

/*------------------------------------------------------------------------ NMI ---*/
nmi:
        mov.l   r0, @-r15
        mov.l   r1, @-r15
        mov.l   @(8, r15), r0           /* the stacked PC (under r1, r0) */
        LI      NMI_PC, r1
        mov.l   r0, @r1
        LI      NMIS, r1
        mov.l   @r1, r0
        add     #1, r0
        mov.l   r0, @r1
        mov.l   @r15+, r1
        mov.l   @r15+, r0
        rte
        nop

/*---------------------------------------------------------------------- fault ---*/
fault:
        FAIL    0x7E
