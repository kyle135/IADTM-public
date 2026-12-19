/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf
  File:   s32x_boot_s.S

  Our slave SH-2 boot ROM (1 KB at most). See s32x_boot.inc. It waits for ADEN, turns the
  cache on, waits for the master's "M_OK" in comm 0, writes "S_OK" to comm 4 and starts the
  slave's program. The stack is 2 KB below the master's.
---------------------------------------------------------------------------------------*/
#include "s32x_boot.inc"

        .text
        .global _start
        VECTORS 0x0603F800

_start:
        FIRST
        mov.l   k_m_ok, r2
1:      mov     #32, r1                 /* leave the bus to the master meanwhile */
2:      dt      r1
        bf      2b
        mov.l   @(COMM0, gbr), r0
        cmp/eq  r2, r0
        bf      1b

        mov.l   k_h_svbr, r1
        mov.l   @r1, r0
        ldc     r0, vbr
        mov.l   k_h_spc, r1
        mov.l   @r1, r5
        mov.l   k_stack, r15
        mov.l   k_s_ok, r0
        mov.l   r0, @(COMM4, gbr)
        jmp     @r5
        nop

stop:   bra     stop
        nop

        .balign 4
k_h_spc:    .long   CART + H_SPC
k_h_svbr:   .long   CART + H_SVBR
k_stack:    .long   0x0603F800
k_m_ok:     .ascii  "M_OK"
k_s_ok:     .ascii  "S_OK"
