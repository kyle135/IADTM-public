/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf
  File:   no_dmac.S
  hit_sh2 with DMAC = 0: the DMA controller's registers read 0, whatever was written to
  them; a transfer that would start at once with a DMA controller moves nothing, and
  the program goes on. Only for that build (make sh2_trace_greek).
  trace-args: +NO_DMAC */
#include "sh2_test.inc"

#define DMAC    0xFFFFFF80
#define DMAOR   48
#define SRC     0x00020000
#define DST     0x00021000

_start:
        LI      SRC, r1
        LI      0x12345678, r2
        mov.l   r2, @r1
        LI      DST, r3
        LI      0x0BADF00D, r4
        mov.l   r4, @r3
        LI      DMAC, r8
        mov.l   r1, @(0, r8)                    /* SAR0, DAR0, TCR0 */
        mov.l   r3, @(4, r8)
        mov     #1, r0
        mov.l   r0, @(8, r8)
        LI      0xFFFFFE71, r5                  /* DRCR0 */
        mov     #3, r0
        mov.b   r0, @r5
        LI      0x5A15, r2                      /* CHCR0: longword, both up, auto request, burst, IE, DE */
        mov.l   r2, @(12, r8)
        mov     #1, r0
        mov.l   r0, @(DMAOR, r8)                /* DME: now it would start */
        mov     #50, r6
1:      dt      r6
        bf      1b
        mov.l   @r3, r7
        CHECK   r7, 0x0BADF00D, 1
        mov.l   @(0, r8), r7
        CHECK   r7, 0, 2
        mov.l   @(4, r8), r7
        CHECK   r7, 0, 3
        mov.l   @(8, r8), r7
        CHECK   r7, 0, 4
        mov.l   @(12, r8), r7
        CHECK   r7, 0, 5
        mov.l   @(DMAOR, r8), r7
        CHECK   r7, 0, 6
        LI      0xFFFFFE71, r5
        mov.b   @r5, r7
        CHECK   r7, 0, 7
        DONE
