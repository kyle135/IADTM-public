/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
  File:   sleep_wake.S
  Saturn Gate 1: SLEEP waits for an interrupt (PM 6.59, HM 14.3.2). The program
  unmasks interrupts and sleeps long before the bench's IRL 9 is due (instruction
  1000); the bench gives it while the CPU sleeps. The handler (auto vector 68) sees
  the pushed PC of the instruction after the SLEEP, and returns there.
---------------------------------------------------------------------------------------*/
/* trace-args: +IRL_AT=1000 +IRL_LVL=9 */
#include "sh2_test.inc"

_start:
        mov     #0, r0
        ldc     r0, sr
        sleep
1:      CHECKM  CNT + 4 * 68, 1, 1
        CHECKM  LASTPC, 1b, 2
        CHECKMM LASTSR, 0xF0, 0x00, 3
        CHECKMM HSR, 0xF0, 0x90, 4
        DONE
