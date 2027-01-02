/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf
  File:   no_dshift.S
  hit_sh2 with DSHIFT = 0, as the SH7604 is: SHAD and SHLD are illegal instructions, slot
  illegal in a delay slot, and change nothing.
---------------------------------------------------------------------------------------*/
#include "sh2_test.inc"

_start:
        mov     #5, r1
        mov     #6, r2
        .word   0x421C                          /* SHAD r1,r2 */
        .word   0x421D                          /* SHLD r1,r2 */
        CHECKM  CNT + 4 * 4, 2, 1
        CHECK   r2, 6, 2
        bra     1f
        .word   0x421D
1:      CHECKM  CNT + 4 * 6, 1, 3
        CHECK   r2, 6, 4
        DONE
