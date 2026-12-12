/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
  File:   irl_auto.S
  Saturn Gate 1: interrupts.S with ICR.VECMD = 0 (the reset value). IRL 9 takes the
  auto vector 64 + 9 / 2 = 68 (HM table 5.3) with no external vector fetch: the
  bench's vector (70) is not used.
---------------------------------------------------------------------------------------*/
/* trace-args: +IRL_AT=40 +IRL_LVL=9 +IRL_VEC=70 */
#define VECMD 0
#define IVEC  68
#include "interrupts.S"
