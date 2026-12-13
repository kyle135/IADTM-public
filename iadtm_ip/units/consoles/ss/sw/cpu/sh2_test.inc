/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
  File:   sh2_test.inc

  Common part of the Saturn Gate 1 directed SH-2 programs (run_sh2_trace.py): the
  vector table at address 0, exception handlers that count what they see, and check
  macros. A program includes this file first, then defines _start.

  Handlers: each counts its vector in CNT + 4 * vector and records the vector, the
  pushed PC and SR (LASTVEC, LASTPC, LASTSR) and its own SR (HSR). Then it returns to
  the pushed PC plus an adjustment: +2 for a general illegal instruction (the PC
  pushed is the illegal instruction's), 0 otherwise (slot illegal pushes the branch's
  target, HM 4.5.3). If RESUME is non-zero the handler returns there instead
  and clears it (for a faulted fetch, whose pushed PC is the odd address).
  Any vector without a handler fails the program with status 0x7E.

  Status: DONE stores 0 to STATUS and sleeps; FAIL code stores the code (1-127).
---------------------------------------------------------------------------------------*/

#define STATUS  0x000FFFFC
#define STACK   0x000F0000
#define MSTACK  0x000EF000              /* SP after a manual reset */
#define CNT     0x000E0000
#define LASTVEC 0x000E0400
#define LASTPC  0x000E0404
#define LASTSR  0x000E0408
#define HSR     0x000E040C
#define RESUME  0x000E0410
#define DATA    0x00010000

/* LI value, reg: load a 32-bit constant (any expression) */
.macro LI val, reg
        mov.l   801f,\reg
        bra     802f
        nop
        .balign 4
801:    .long   \val
802:
.endm

.macro FAIL code
        LI      STATUS, r1
        mov     #\code, r0
        mov.l   r0, @r1
        sleep
        nop
.endm

/* CHECK reg, value, code: fail with code unless reg == value (uses r11) */
.macro CHECK reg, val, code
        LI      \val, r11
        cmp/eq  r11, \reg
        bt      803f
        FAIL    \code
803:
.endm

/* CHECKM addr, value, code: fail unless the longword at addr == value (r10, r11) */
.macro CHECKM addr, val, code
        LI      \addr, r10
        mov.l   @r10, r10
        CHECK   r10, \val, \code
.endm

/* CHECKMM addr, mask, value, code: fail unless (longword at addr & mask) == value */
.macro CHECKMM addr, mask, val, code
        LI      \addr, r10
        mov.l   @r10, r10
        LI      \mask, r11
        and     r11, r10
        CHECK   r10, \val, \code
.endm

/* CLEARM addr: zero a longword (r0, r1) */
.macro CLEARM addr
        LI      \addr, r1
        mov     #0, r0
        mov.l   r0, @r1
.endm

.macro DONE
        LI      STATUS, r1
        mov     #0, r0
        mov.l   r0, @r1
        sleep
        nop
.endm

.macro HANDLER vec, adj
h_\vec:
        mov.l   r0, @-r15
        mov.l   r1, @-r15
        LI      CNT + 4 * \vec, r1
        mov.l   @r1, r0
        add     #1, r0
        mov.l   r0, @r1
        LI      LASTVEC, r1
        mov     #\vec, r0
        mov.l   r0, @r1
        mov.l   @(12, r15), r0
        LI      LASTSR, r1
        mov.l   r0, @r1
        stc     sr, r0
        LI      HSR, r1
        mov.l   r0, @r1
        mov.l   @(8, r15), r0
        LI      LASTPC, r1
        mov.l   r0, @r1
        add     #\adj, r0
        mov.l   r0, @(8, r15)
        LI      RESUME, r1
        mov.l   @r1, r0
        tst     r0, r0
        bt      804f
        mov.l   r0, @(8, r15)
        mov     #0, r0
        mov.l   r0, @r1
804:    mov.l   @r15+, r1
        mov.l   @r15+, r0
        rte
        nop
.endm

        .text
        .global _start
vectors:
        .long   _start, STACK                   /* 0, 1: reset PC, SP */
        .long   _start, MSTACK                  /* 2, 3: manual reset PC, SP */
        .long   h_4, h_bad, h_6, h_bad          /* 4: illegal, 6: slot illegal */
        .long   h_bad, h_9, h_bad, h_11         /* 9: address error, 11: NMI */
        .rept   20
        .long   h_bad                           /* 12-31 */
        .endr
        .long   h_32, h_33, h_34, h_35          /* TRAPA #32-#35 */
        .rept   28
        .long   h_bad                           /* 36-63 */
        .endr
        .long   h_64, h_65, h_66, h_67, h_68, h_69, h_70, h_71  /* interrupts */
        .rept   184
        .long   h_bad                           /* 72-255 */
        .endr

        HANDLER 4, 2
        HANDLER 6, 0
        HANDLER 9, 0
        HANDLER 11, 0
        HANDLER 32, 0
        HANDLER 33, 0
        HANDLER 34, 0
        HANDLER 35, 0
        HANDLER 64, 0
        HANDLER 65, 0
        HANDLER 66, 0
        HANDLER 67, 0
        HANDLER 68, 0
        HANDLER 69, 0
        HANDLER 70, 0
        HANDLER 71, 0
h_bad:
        FAIL    0x7E
