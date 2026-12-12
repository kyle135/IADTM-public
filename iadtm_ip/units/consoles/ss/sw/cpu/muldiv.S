/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
  File:   muldiv.S
  Saturn Gate 1: multiply, multiply-accumulate and division steps against known
  answers. MUL.L, MULS.W, MULU.W, DMULS.L, DMULU.L; MAC.W and MAC.L with S = 0 and with
  S = 1 (saturation); DIV0U/DIV1 32/16 and 64/32 unsigned, DIV0S/DIV1 16/16 signed.
---------------------------------------------------------------------------------------*/
#include "sh2_test.inc"

.macro SETS on
        stc     sr, r0
        LI      ~2, r1
        and     r1, r0
        .if \on
        or      #2, r0
        .endif
        ldc     r0, sr
.endm

/* Signed 16/16 division (manual's sequence): r1 / r0 -> r1 (r2, r3 used) */
.macro SDIV16
        shll16  r0
        exts.w  r1, r1
        xor     r2, r2
        mov     r1, r3
        rotcl   r3
        subc    r2, r1
        div0s   r0, r1
        .rept   16
        div1    r0, r1
        .endr
        exts.w  r1, r1
        rotcl   r1
        addc    r2, r1
        exts.w  r1, r1
.endm

_start:
        /* Multiplies */
        LI      0x12345678, r1
        LI      0x9ABCDEF0, r2
        mul.l   r1, r2
        sts     macl, r3
        CHECK   r3, 0x242D2080, 1
        LI      0xFFFE, r1
        mov     #3, r2
        muls.w  r1, r2
        sts     macl, r3
        CHECK   r3, 0xFFFFFFFA, 2
        LI      0xFFFF, r1
        mulu.w  r1, r1
        sts     macl, r3
        CHECK   r3, 0xFFFE0001, 3
        mov     #-2, r1
        mov     #3, r2
        dmuls.l r1, r2
        sts     mach, r3
        sts     macl, r4
        CHECK   r3, 0xFFFFFFFF, 4
        CHECK   r4, 0xFFFFFFFA, 5
        mov     #-1, r1
        dmulu.l r1, r1
        sts     mach, r3
        sts     macl, r4
        CHECK   r3, 0xFFFFFFFE, 6
        CHECK   r4, 0x00000001, 7

        /* MAC.W, S = 0: 2*4 + -3*5 = -7 over 64 bits */
        SETS    0
        LI      wa, r4
        LI      wb, r5
        clrmac
        mac.w   @r4+, @r5+
        mac.w   @r4+, @r5+
        sts     mach, r3
        sts     macl, r6
        CHECK   r3, 0xFFFFFFFF, 8
        CHECK   r6, 0xFFFFFFF9, 9
        CHECK   r4, wa + 4, 10
        CHECK   r5, wb + 4, 11

        /* MAC.W, S = 1: MACL saturates at 0x7FFFFFFF; MACH is left alone */
        SETS    1
        LI      0x12345678, r1
        lds     r1, mach
        LI      0x7FFFFFF0, r1
        lds     r1, macl
        LI      wc, r4
        mac.w   @r4+, @r4+
        sts     mach, r3
        sts     macl, r6
        CHECK   r3, 0x12345678, 12
        CHECK   r6, 0x7FFFFFFF, 13
        /* and at 0x80000000 */
        LI      0x80000010, r1
        lds     r1, macl
        LI      wd, r4
        mac.w   @r4+, @r4+
        sts     macl, r6
        CHECK   r6, 0x80000000, 14

        /* MAC.L, S = 0: 0x10000 * 0x10000 = 2^32 */
        SETS    0
        clrmac
        LI      la, r4
        mac.l   @r4+, @r4+
        sts     mach, r3
        sts     macl, r6
        CHECK   r3, 1, 15
        CHECK   r6, 0, 16

        /* MAC.L, S = 1: clamped to 48 bits */
        SETS    1
        LI      0x00007FFF, r1
        lds     r1, mach
        LI      0xFFFFFFF0, r1
        lds     r1, macl
        LI      la, r4
        mac.l   @r4+, @r4+
        sts     mach, r3
        sts     macl, r6
        CHECK   r3, 0x00007FFF, 17
        CHECK   r6, 0xFFFFFFFF, 18
        SETS    0

        /* Unsigned 32/16: 100000 / 7 = 14285 */
        LI      100000, r1
        mov     #7, r0
        shll16  r0
        div0u
        .rept   16
        div1    r0, r1
        .endr
        rotcl   r1
        extu.w  r1, r1
        CHECK   r1, 14285, 19

        /* Unsigned 64/32: 0x1_00000000 / 3 = 0x55555555 */
        mov     #1, r1
        mov     #0, r2
        mov     #3, r0
        div0u
        .rept   32
        rotcl   r2
        div1    r0, r1
        .endr
        rotcl   r2
        CHECK   r2, 0x55555555, 20

        /* Signed 16/16 */
        LI      -1000, r1
        mov     #7, r0
        SDIV16
        CHECK   r1, -142, 21
        LI      1000, r1
        mov     #-7, r0
        SDIV16
        CHECK   r1, -142, 22
        LI      -1000, r1
        mov     #-7, r0
        SDIV16
        CHECK   r1, 142, 23
        LI      1000, r1
        mov     #7, r0
        SDIV16
        CHECK   r1, 142, 24
        DONE

        .balign 4
wa:     .word   2, -3
wb:     .word   4, 5
wc:     .word   0x4000, 0x4000
wd:     .word   0xC000, 0x4000
la:     .long   0x10000, 0x10000
