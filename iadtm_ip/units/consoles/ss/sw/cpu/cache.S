/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
  File:   cache.S
  Saturn Gate 2: the SH7604 cache (HM section 8).
    * The program runs in the cache-through area (0x2xxxxxxx), with VBR on a vector
      table there, so the only instructions the cache sees are the routine CODE's.
      Data accesses happen in program order on the RTL as in sh2_ref.py, so the two
      caches stay equal; the expected values below come from HM tables 8.3 and 8.4
      by hand.
    * Lines X(k) = H'30200 + k x H'400 all use entry H'20; X(k) word w holds
      H'C0DE0000 + k x H'100 + w.
    * CCR: 0 at reset; CP purges and reads 0; bit 5 reads 0.
    * Fills, hits and the pseudo-LRU: after a purge the fills take ways 3, 2, 1, 0; a
      read hit and a write hit move their way to the front; a purged (invalid) way is
      not preferred, the LRU alone picks (table 8.4).
    * Write-through: a cached write reaches memory and the line; a cache-through write
      reaches memory only, and the line goes stale; the LRU stays (VERIFY K).
    * Associative purge (area 2) of one line; a purge-area read gives 0 (VERIFY L).
    * OD and ID: a miss of that kind reads without filling; hits still hit.
    * TAS.B reads memory past the cache, and its write updates a line that hits.
    * Instruction fetch: CODE (entry H'30) is fetched into the cache; changed behind
      the cache, the cached copy still runs; with ID = 1 a fetch miss does not fill.
    * Data array (area 6): each fill's data at way x H'400 + entry x 16 (ways 0-3);
      byte, word and longword access; with an address array write (area 3) making a line valid,
      a cached read returns the data array's contents.
    * Two-way mode: fills use ways 2 and 3 only, by LRU bit 0 (VERIFY I); the 2 KB
      RAM of ways 0 and 1 keeps its data.
    * Address errors: TAS.B to the purge, address array and data array areas
      (table 4.6), with no write.
---------------------------------------------------------------------------------------*/
/* timing: skip cache misses (line fills) are Saturn Gate 13's */
#include "sh2_test.inc"

#define CCR     0xFFFFFE92
#define CT      0x20000000              /* cache-through */
#define PURGE   0x40000000
#define AARR    0x60000000
#define DARR    0xC0000000
#define ENT     0x20
#define X(k)    (0x00030200 + (k) * 0x400)
#define VAL(k, w) (0xC0DE0000 + (k) * 0x100 + (w))
/* an address array entry: tag A28-A10, LRU bits 9-4, V bit 2 */
#define AAV(a, lru, v) (((a) & 0x1FFFFC00) | ((lru) << 4) | ((v) << 2))
#define VMASK   0x00000004

/* r8 = CCR */
.macro SETCCR val
        LI      \val, r0
        mov.b   r0, @r8
.endm

.macro RCCR val, code
        mov.b   @r8, r0
        extu.b  r0, r0
        CHECK   r0, \val, \code
.endm

/* AA ccr, entry, value, code: set CCR (its W picks the way), read the address array */
.macro AA ccr, ent, val, code
        SETCCR  \ccr
        LI      AARR | ((\ent) << 4), r1
        mov.l   @r1, r2
        CHECK   r2, \val, \code
.endm

/* AAM ccr, entry, mask, value, code: the same, masked */
.macro AAM ccr, ent, mask, val, code
        SETCCR  \ccr
        LI      AARR | ((\ent) << 4), r1
        mov.l   @r1, r2
        LI      \mask, r3
        and     r3, r2
        CHECK   r2, \val, \code
.endm

.macro RDL addr, val, code
        LI      \addr, r1
        mov.l   @r1, r2
        CHECK   r2, \val, \code
.endm

.macro WRL addr, val
        LI      \addr, r1
        LI      \val, r2
        mov.l   r2, @r1
.endm

.macro CALL addr
        LI      \addr, r1
        jsr     @r1
        nop
.endm

_start:
        LI      in_ct + CT, r0
        jmp     @r0
        nop
        .balign 4
in_ct:
        LI      vtab + CT, r0
        ldc     r0, vbr
        LI      CCR, r8
        RCCR    0, 1                    /* reset value */

        /* Lines X(0)-X(7), written past the cache */
        LI      VAL(0, 0), r4
        mov     #8, r5
        LI      X(0) + CT, r1
        LI      0x100, r6
        LI      0x400, r7
1:      mov     r4, r2
        mov.l   r2, @r1
        add     #1, r2
        mov.l   r2, @(4, r1)
        add     #1, r2
        mov.l   r2, @(8, r1)
        add     #1, r2
        mov.l   r2, @(12, r1)
        add     r6, r4
        add     r7, r1
        dt      r5
        bf      1b

        /* Purge: every way invalid, LRU 0 */
        SETCCR  0x10
        RCCR    0, 2                    /* CP reads 0 */
        AAM     0x00, ENT, 0x3F4, 0, 3
        AAM     0x40, ENT, 0x3F4, 0, 4
        AAM     0x80, ENT, 0x3F4, 0, 5
        AAM     0xC0, ENT, 0x3F4, 0, 6

        /* A fill (way 3 after a purge), hits of each size */
        SETCCR  0x01
        RDL     X(0), VAL(0, 0), 7
        RDL     X(0) + 8, VAL(0, 2), 8
        LI      X(0), r1
        mov.w   @(10, r1), r0
        extu.w  r0, r0
        CHECK   r0, 0x0002, 9
        mov.b   @(9, r1), r0
        extu.b  r0, r0
        CHECK   r0, 0xDE, 10
        AA      0xC1, ENT, AAV(X(0), 0x0B, 1), 11

        /* Write-through, and stale data */
        WRL     X(0) + CT + 4, 0x12345678       /* memory only */
        RDL     X(0) + 4, VAL(0, 1), 12         /* the line: stale */
        RDL     X(0) + CT + 4, 0x12345678, 13
        WRL     X(0) + 4, 0x87654321            /* memory and the line */
        RDL     X(0) + 4, 0x87654321, 14
        RDL     X(0) + CT + 4, 0x87654321, 15

        /* LRU: fills take ways 2, 1, 0 */
        RDL     X(1), VAL(1, 0), 16
        RDL     X(2), VAL(2, 0), 17
        RDL     X(3), VAL(3, 0), 18
        AA      0x01, ENT, AAV(X(3), 0x00, 1), 19
        AA      0x41, ENT, AAV(X(2), 0x00, 1), 20
        AA      0x81, ENT, AAV(X(1), 0x00, 1), 21
        AA      0xC1, ENT, AAV(X(0), 0x00, 1), 22
        RDL     DARR + 0x400 + ENT * 16 + 8, VAL(2, 2), 85  /* way 1's data: X(2) */
        RDL     DARR + 0x800 + ENT * 16 + 4, VAL(1, 1), 86  /* way 2's data: X(1) */
        RDL     X(2) + 12, VAL(2, 3), 23        /* hit way 1: LRU H'20 */
        RDL     X(4), VAL(4, 0), 24             /* way 3 (X0): H'2B */
        RDL     X(5), VAL(5, 0), 25             /* way 2 (X1): H'3E */
        AA      0x01, ENT, AAV(X(3), 0x3E, 1), 26
        AA      0x41, ENT, AAV(X(2), 0x3E, 1), 27
        AA      0x81, ENT, AAV(X(5), 0x3E, 1), 28
        AA      0xC1, ENT, AAV(X(4), 0x3E, 1), 29

        /* A write hit moves its way to the front; a cache-through write does not */
        WRL     X(3) + 4, 0x0BADF00D            /* hit way 0: H'06 */
        AA      0x01, ENT, AAV(X(3), 0x06, 1), 30
        RDL     X(3) + 4, 0x0BADF00D, 31
        WRL     X(2) + CT, 0x22222222
        AA      0x01, ENT, AAV(X(3), 0x06, 1), 32
        RDL     X(2), VAL(2, 0), 33             /* stale hit, way 1: H'20 */

        /* Associative purge */
        WRL     X(5) + PURGE, 0                 /* way 2 */
        AA      0x81, ENT, AAV(X(5), 0x20, 0), 34
        WRL     X(6) + PURGE, 0                 /* not cached: nothing */
        AA      0x01, ENT, AAV(X(3), 0x20, 1), 35
        AA      0x41, ENT, AAV(X(2), 0x20, 1), 36
        AA      0xC1, ENT, AAV(X(4), 0x20, 1), 37
        RDL     X(4) + PURGE, 0, 38             /* reads 0, purges nothing */
        AA      0xC1, ENT, AAV(X(4), 0x20, 1), 39
        RDL     X(5), VAL(5, 0), 40             /* the LRU picks way 3, not invalid 2 */
        AA      0xC1, ENT, AAV(X(5), 0x2B, 1), 41
        AA      0x81, ENT, AAV(X(5), 0x2B, 0), 42

        /* OD: a data miss does not fill; a hit still hits */
        SETCCR  0x05
        RDL     X(6), VAL(6, 0), 43
        AA      0x05, ENT, AAV(X(3), 0x2B, 1), 44
        AA      0x45, ENT, AAV(X(2), 0x2B, 1), 45
        AA      0x85, ENT, AAV(X(5), 0x2B, 0), 46
        AA      0xC5, ENT, AAV(X(5), 0x2B, 1), 47
        RDL     X(2), VAL(2, 0), 48             /* stale hit, way 1: H'29 */
        AA      0x05, ENT, AAV(X(3), 0x29, 1), 49

        /* ID alone: a data miss fills */
        SETCCR  0x03
        RDL     X(6), VAL(6, 0), 50             /* way 2: H'3C */
        AA      0x83, ENT, AAV(X(6), 0x3C, 1), 51

        /* TAS.B: reads memory past the line, its write hits the line */
        LI      X(2) + CT, r1
        mov     #0, r0
        mov.b   r0, @r1                         /* memory H'00222222, line H'C0DE0200 */
        LI      X(2), r1
        tas.b   @r1
        movt    r2
        CHECK   r2, 1, 52                       /* it read memory's 0 */
        RDL     X(2), 0x80DE0200, 53
        RDL     X(2) + CT, 0x80222222, 54
        AA      0x43, ENT, AAV(X(2), 0x38, 1), 55   /* the write hit way 1 */

        /* Instruction fetch */
        SETCCR  0x10
        AAM     0x40, ENT, 0x3F4, 0, 87         /* CP: LRU H'38 and V to 0 */
        SETCCR  0x01
        CALL    code
        CHECK   r0, 0x11, 56
        AA      0xC1, 0x30, code - 0x300 + (0x0B << 4) + 4, 57   /* tag: code is at 1 KB x n + H'300 */
        LI      code + CT + 1, r1               /* MOV #H'22,R0, behind the cache */
        mov     #0x22, r0
        mov.b   r0, @r1
        CALL    code
        CHECK   r0, 0x11, 58                    /* the cached copy */
        CALL    code + CT
        CHECK   r0, 0x22, 59
        SETCCR  0x10
        SETCCR  0x03                            /* ID: no fill */
        CALL    code
        CHECK   r0, 0x22, 60
        AAM     0x03, 0x30, VMASK, 0, 61
        AAM     0x43, 0x30, VMASK, 0, 62
        AAM     0x83, 0x30, VMASK, 0, 63
        AAM     0xC3, 0x30, VMASK, 0, 64

        /* Data array */
        SETCCR  0x00
        RDL     DARR + 0xC00 + 0x30 * 16, 0xE011000B, 65    /* the fill of code */
        RDL     DARR + 0x200 + 4, 0x0BADF00D, 66            /* way 0 entry H'20: X(3) */
        WRL     DARR + 0x200, 0x01020304
        LI      DARR + 0x200, r1
        mov.b   @(1, r1), r0
        extu.b  r0, r0
        CHECK   r0, 0x02, 67
        mov.w   @(2, r1), r0
        extu.w  r0, r0
        CHECK   r0, 0x0304, 68
        mov     #-1, r0
        mov.b   r0, @(3, r1)
        RDL     DARR + 0x200, 0x010203FF, 69
        /* an address array write: way 0 entry H'20 becomes X(7), valid */
        WRL     AARR | (X(7) & 0x1FFFFC00) | (ENT << 4) | 4, 0
        AA      0x00, ENT, AAV(X(7), 0x00, 1), 70
        SETCCR  0x01
        RDL     X(7), 0x010203FF, 71            /* the data array's, not memory's */
        RDL     X(7) + 4, 0x0BADF00D, 72

        /* Two-way mode */
        SETCCR  0x10
        SETCCR  0x09
        WRL     DARR + 0x200, 0x55AA55AA        /* RAM: way 0 */
        RDL     X(0), VAL(0, 0), 73             /* way 3 */
        RDL     X(1), VAL(1, 0), 74             /* way 2 */
        RDL     X(2), 0x80222222, 75            /* way 3 again */
        AA      0xC9, ENT, AAV(X(2), 0x1F, 1), 76
        AA      0x89, ENT, AAV(X(1), 0x1F, 1), 77
        AAM     0x09, ENT, VMASK, 0, 78
        AAM     0x49, ENT, VMASK, 0, 79
        RDL     DARR + 0x200, 0x55AA55AA, 80

        /* CCR's bits */
        SETCCR  0xFF
        RCCR    0xCF, 81
        SETCCR  0x00
        RCCR    0x00, 82

        /* TAS.B to the cache's areas: address errors, nothing written */
        CLEARM  CNT + 4 * 9
        LI      PURGE + X(2), r1
        tas.b   @r1
        LI      AARR + (ENT << 4), r1
        tas.b   @r1
        LI      DARR + 0x200, r1
        tas.b   @r1
        CHECKM  CNT + 4 * 9, 3, 83
        RDL     DARR + 0x200, 0x55AA55AA, 84

        DONE

        .balign 4
vtab:
        .rept   9
        .long   h_bad + CT                      /* 0-8 */
        .endr
        .long   h_9 + CT                        /* 9: address error */

        /* CODE: one line at entry H'30, padded so that nothing past it is fetched */
        .balign 1024
        .skip   0x300
code:
        mov     #0x11, r0
        rts
        nop
        .rept   5
        nop
        .endr
