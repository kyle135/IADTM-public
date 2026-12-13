/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
  File:   start.S
  Saturn Gate 1: the startup for C programs built against Yaul (libyaul) that run on
  hit_sh2 alone in the trace bench. The vector table, handlers and STATUS come from
  sh2_test.inc. Yaul's own startup (crt0, __sys_init) is not used: it needs the BIOS's
  function table and the on-chip modules and VDPs (Gates 2 and 6). This clears .bss,
  calls main, and stores main's return value as the status (0: every check passed).
---------------------------------------------------------------------------------------*/
#include "sh2_test.inc"

_start:
        LI      ___bss_start, r1
        LI      ___bss_end, r2
        mov     #0, r0
1:      cmp/hs  r2, r1
        bt      2f
        mov.l   r0, @r1
        bra     1b
        add     #4, r1
2:      LI      _main, r1
        jsr     @r1
        nop
        LI      STATUS, r1
        mov.l   r0, @r1
        sleep
        nop
