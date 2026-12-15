/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
  File:   dual.S

  Saturn Gate 3 step 1 (doc/SS_GATE3.md): the master and slave SH-2 on the C-bus. The
  program sits in the BIOS slot; both CPUs start it from the power-on vector and tell
  themselves apart by BCR1.MASTER (1 on the slave). Shared words are in WRAM-H,
  reached through the cache-through area (H'26000000).

  Master:
    * clears the shared words, then for each of two rounds sets the round's count and
      first value and starts the slave with SSHON (SF set, COMREG, SF cleared by the
      SMPC, OREG31 = H'02), and waits for the slave's READY;
    * passes a value back and forth with the slave: it writes M2S, writes SINIT (the
      slave's FTI), waits for its own ICF (the slave's MINIT write), clears it, and
      checks that S2M is its value + 1;
    * stops the slave with SSHOFF (OREG31 = H'03) once the slave has gone to sleep;
    * round 2 starts the slave again, from its power-on vector.
  Slave: sets READY, then for the round's count waits for ICF, checks M2S, writes
  S2M = M2S + 1 and MINIT; then adds 1 to SDONE and sleeps.
  With CFG = 1 (set by the bench) both CPUs run with the cache on.

  Results: STAT_M = 1 when the master has passed both rounds, else H'100 + the check's
  number; STAT_S the same for the slave's checks (H'200 + number); SDONE counts the
  slave's finished rounds (2). Any exception writes H'7E to the CPU's status.
---------------------------------------------------------------------------------------*/

#define SHARED  0x26000100              /* WRAM-H offset H'100, cache-through */
#define M2S     (SHARED + 0x00)
#define S2M     (SHARED + 0x04)
#define READY   (SHARED + 0x08)
#define COUNT   (SHARED + 0x0C)         /* the round's number of exchanges */
#define FIRST   (SHARED + 0x10)         /* the round's first value */
#define SDONE   (SHARED + 0x14)
#define STAT_M  (SHARED + 0x18)
#define STAT_S  (SHARED + 0x1C)
#define CFG     (SHARED + 0x20)         /* bench: 1 = cache on */

#define SMPC_COMREG 0x2010001F
#define SMPC_OREG31 0x2010005F
#define SMPC_SF     0x20100063
#define MINIT       0x21000000
#define SINIT       0x21800000
#define FTCSR       0xFFFFFE11
#define CCR         0xFFFFFE92
#define BCR1        0xFFFFFFE0

#define MSTACK  0x060F0000
#define SSTACK  0x060E0000

.macro LI val, reg
        mov.l   801f,\reg
        bra     802f
        nop
        .balign 4
801:    .long   \val
802:
.endm

/* FAILTO stat, code: write code to the status word and sleep */
.macro FAILTO stat, code
        LI      \stat, r1
        LI      \code, r0
        mov.l   r0, @r1
        sleep
        nop
.endm

/* SMPC cmd: SF = 1, COMREG = cmd, wait for SF = 0, check OREG31 (fails with code) */
.macro SMPC cmd, code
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
        LI      SMPC_OREG31, r2
        mov.b   @r2, r0
        cmp/eq  #\cmd, r0
        bt      903f
        FAILTO  STAT_M, 0x100 + \code
903:
.endm

/* WAITICF: wait for FTCSR.ICF, then clear it (read as 1, write 0) */
.macro WAITICF
        LI      FTCSR, r1
904:    mov.b   @r1, r0
        tst     #0x80, r0
        bt      904b
        mov     #0, r0
        mov.b   r0, @r1
.endm

/* CACHEON: with CFG = 1, purge the cache and turn it on */
.macro CACHEON
        LI      CFG, r1
        mov.l   @r1, r0
        cmp/eq  #1, r0
        bf      905f
        LI      CCR, r1
        mov     #0x11, r0
        mov.b   r0, @r1
905:
.endm

        .text
        .global _start
vectors:
        .long   _start, MSTACK          /* 0, 1: power-on PC, SP */
        .rept   126
        .long   fault
        .endr

_start:
        LI      BCR1, r1
        mov.l   @r1, r0
        LI      0x8000, r2
        tst     r2, r0
        bt      master
        bra     slave
        nop

/*--------------------------------------------------------------------- master ---*/
master:
        CACHEON
        LI      SHARED, r1
        mov     #0, r0
        mov.l   r0, @(0x00, r1)         /* M2S */
        mov.l   r0, @(0x04, r1)         /* S2M */
        mov.l   r0, @(0x14, r1)         /* SDONE */
        mov.l   r0, @(0x18, r1)         /* STAT_M */
        mov.l   r0, @(0x1C, r1)         /* STAT_S */

        /* Round 1: 32 exchanges from 1; round 2: 4 from H'1001 */
        mov     #32, r12
        mov     #1, r13
        bsr     round
        nop
        mov     #4, r12
        LI      0x1001, r13
        bsr     round
        nop

        LI      SDONE, r1
        mov.l   @r1, r0
        cmp/eq  #2, r0
        bt      1f
        FAILTO  STAT_M, 0x104
1:      LI      STAT_M, r1
        mov     #1, r0
        mov.l   r0, @r1
        sleep
        nop

/* round: r12 exchanges starting at value r13 (uses r0-r2, r8, r9, r14) */
round:
        sts     pr, r14
        LI      SHARED, r1
        mov     #0, r0
        mov.l   r0, @(0x08, r1)         /* READY */
        mov.l   r12, @(0x0C, r1)        /* COUNT */
        mov.l   r13, @(0x10, r1)        /* FIRST */
        LI      SDONE, r1
        mov.l   @r1, r9                 /* SDONE before this round */
        SMPC    0x02, 1                 /* SSHON */
        LI      READY, r1
2:      mov.l   @r1, r0
        cmp/eq  #1, r0
        bf      2b
        mov     r13, r8
3:      LI      M2S, r1
        mov.l   r8, @r1
        LI      SINIT, r1
        mov.l   r0, @r1                 /* the slave's FTI */
        WAITICF
        LI      S2M, r1
        mov.l   @r1, r0
        mov     r8, r2
        add     #1, r2
        cmp/eq  r2, r0
        bt      4f
        FAILTO  STAT_M, 0x102
4:      add     #2, r8
        dt      r12
        bf      3b
        /* wait for the slave to count the round and go to sleep, then stop it */
        add     #1, r9
        LI      SDONE, r1
5:      mov.l   @r1, r0
        cmp/eq  r9, r0
        bf      5b
        mov     #100, r0
6:      dt      r0
        bf      6b
        SMPC    0x03, 3                 /* SSHOFF */
        lds     r14, pr
        rts
        nop

/*---------------------------------------------------------------------- slave ---*/
slave:
        LI      SSTACK, r15
        CACHEON
        LI      COUNT, r1
        mov.l   @r1, r12
        LI      FIRST, r1
        mov.l   @r1, r8
        LI      READY, r1
        mov     #1, r0
        mov.l   r0, @r1
7:      WAITICF
        LI      M2S, r1
        mov.l   @r1, r0
        cmp/eq  r8, r0
        bt      8f
        FAILTO  STAT_S, 0x201
8:      add     #1, r0
        LI      S2M, r1
        mov.l   r0, @r1
        LI      MINIT, r1
        mov.l   r0, @r1                 /* the master's FTI */
        add     #2, r8
        dt      r12
        bf      7b
        LI      SDONE, r1
        mov.l   @r1, r0
        add     #1, r0
        mov.l   r0, @r1
        sleep
        nop

/*---------------------------------------------------------------------- fault ---*/
fault:
        LI      BCR1, r1
        mov.l   @r1, r0
        LI      0x8000, r2
        tst     r2, r0
        bt      9f
        FAILTO  STAT_S, 0x7E
9:      FAILTO  STAT_M, 0x7E
