/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
  File:   branch.S
  Saturn Gate 1: every branch and its delay slot. BT/BF (no slot), BT/S and BF/S taken
  and not taken (no slot when not taken), BRA, BSR, BRAF, BSRF, JMP, JSR, RTS, a DT
  loop, and PC-relative addressing (MOVA, MOV.L @(disp,PC)) in a delay slot, whose PC
  is the branch target + 2 (PM 6.33, 6.36).
---------------------------------------------------------------------------------------*/
#include "sh2_test.inc"

_start:
        /* BT / BF: no delay slot */
        clrt
        mov     #0, r2
        bt      1f
        add     #1, r2
1:      CHECK   r2, 1, 1
        sett
        mov     #0, r2
        bt      1f
        add     #1, r2
1:      CHECK   r2, 0, 2
        clrt
        mov     #0, r2
        bf      1f
        add     #1, r2
1:      CHECK   r2, 0, 3

        /* BT/S taken: the slot runs; BF/S not taken: no slot, the next runs normally */
        sett
        mov     #0, r2
        bt/s    1f
        add     #1, r2
        add     #4, r2
1:      CHECK   r2, 1, 4
        sett
        mov     #0, r2
        bf/s    1f
        add     #1, r2
        add     #4, r2
1:      CHECK   r2, 5, 5
        clrt
        mov     #0, r2
        bf/s    1f
        add     #2, r2
        add     #4, r2
1:      CHECK   r2, 2, 6

        /* BRA: the slot runs, the instruction after it does not */
        mov     #0, r2
        bra     1f
        add     #2, r2
        add     #8, r2
1:      CHECK   r2, 2, 7

        /* BSR / RTS: PR = the BSR's address + 4; RTS's slot runs */
        mov     #0, r2
2:      bsr     sub1
        add     #1, r2
        CHECK   r2, 0x11, 8
        sts     pr, r3
        CHECK   r3, 2b + 4, 9

        /* JSR @Rn */
        LI      sub1, r3
        mov     #0, r2
2:      jsr     @r3
        add     #1, r2
        CHECK   r2, 0x11, 10
        sts     pr, r3
        CHECK   r3, 2b + 4, 11

        /* JMP @Rn */
        LI      1f, r3
        mov     #0, r2
        jmp     @r3
        mov     #3, r2
        mov     #9, r2
1:      CHECK   r2, 3, 12

        /* BRAF Rn: target = the BRAF's address + 4 + Rn */
        LI      1f - 3f, r3
        mov     #0, r2
        braf    r3
        add     #6, r2
3:      add     #1, r2
1:      CHECK   r2, 6, 13

        /* BSRF Rn */
        LI      sub1 - 3f, r3
        mov     #0, r2
2:      bsrf    r3
        add     #2, r2
3:      CHECK   r2, 0x12, 14
        sts     pr, r3
        CHECK   r3, 2b + 4, 15

        /* DT loop */
        mov     #10, r2
        mov     #0, r3
1:      add     #1, r3
        dt      r2
        bf      1b
        CHECK   r3, 10, 16
        CHECK   r2, 0, 17

        /* PC-relative in a delay slot. The branch is at A (a multiple of 4) and its
           target is A + 6, so the slot's base is (A + 8) & ~3 = A + 8, where the
           assembler counted from the slot: (A + 2 + 4) & ~3 = A + 4. One longword on. */
        .balign 4
        bra     1f
        mova    lit1, r0
        nop
1:      CHECK   r0, lit1 + 4, 18
        .balign 4
        bra     1f
        mov.l   lit1, r5
        nop
1:      CHECK   r5, 0xC3C33C3C, 19

        /* Branch back over a long distance */
        bra     far
        nop
back:   DONE

sub1:   rts
        add     #0x10, r2

        .balign 4
lit1:   .long   0x5A5AA5A5
        .long   0xC3C33C3C
        .space  2048
far:    bra     back
        nop
