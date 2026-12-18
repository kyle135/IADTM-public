/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf
  File:   wramh_boot.S

  A stand-in for a loader, in the BIOS slot of a bench: masks the interrupts and jumps
  to a program already in WRAM-H at H'0600_4000 (the SCU and CD block probes, which a
  loader on the Saturn puts there). Used by the ZedBoard bench's SS_TEST=scu_probe
  (iadtm_fpga/xilinx/zedboard_xc7z020/ss).
---------------------------------------------------------------------------------------*/
        .text
        .global _start
vectors:
        .long   _start, 0x060C0000      /* 0, 1: power-on PC, SP */
        .long   _start, 0x060C0000      /* 2, 3: manual reset PC, SP */

_start:
        mov.l   sr_mask, r0
        ldc     r0, sr
        mov.l   entry, r0
        jmp     @r0
        nop

        .balign 4
sr_mask: .long  0x000000F0
entry:   .long  0x06004000
