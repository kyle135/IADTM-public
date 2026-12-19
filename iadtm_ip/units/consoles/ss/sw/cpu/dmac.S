/*---------------------------------------------------------------------------------------
  Copyright (c) 2026 It's All Digital to Me
  SPDX-License-Identifier: CERN-OHL-P-2.0
  Author: Kyle D. Gilsdorf
  File:   dmac.S
  Saturn Gate 2: the SH7604 direct memory access controller (HM section 9).
    * Registers: SAR, DAR, TCR (24 bits), CHCR (16 bits), DMAOR (PR, AE, NMIF, DME),
      DRCR0 by byte; VCRDMA0/1 in the INTC.
    * NMIF: an NMI (bench pin, early) sets it and no channel starts until it is read
      as 1 and written 0. The same read-1/write-0 rule clears TE and AE; a 0 written
      without that read leaves the flag.
    * Auto request, cycle steal and burst, byte, word, longword and 16-byte units,
      source and destination fixed, incrementing and decrementing; a 16-byte unit
      with a TCR that is not a multiple of 4; the fixed-destination 16-byte unit
      (VERIFY O).
    * Priority: round robin starts with channel 1 after reset (VERIFY N), fixed gives
      channel 0 the whole transfer first; both seen in the last value at a shared
      fixed destination.
    * DEI: TE with IE requests the DMAC's IPRA level at VCRDMA0/1's vector; the
      handler clears TE.
    * Address errors: a misaligned source reads 0 and the unit still writes; a
      longword destination in H'FFFFFE00-FFFFFEFF is skipped; either sets AE, stops
      the channels, and takes vector 10.
    * The DIVU as a destination and a source; a DMA write behind a cached line leaves
      it stale until the line is purged.
    * DREQ: channel 0 at a low level (cycle steal, the whole transfer while low),
      channel 1 on a falling edge (cycle steal: one unit per edge).
    * Cycle steal against a CPU that runs from the cache: neither takes the bus from
      the other's access.
  Every transfer is waited out (TE, or a counter its interrupt sets) before its
  destination is read: the reference model moves a whole transfer at once.
---------------------------------------------------------------------------------------*/
/* timing: skip DMA cycles steal the bus and are not in the pipeline model (Gate 13) */
/* trace-args: +NMI_AT=30 +DREQ0_FALL_AT=2300 +DREQ0_RISE_AT=2600 +DREQ1_FALL_AT=2900 */
#include "sh2_test.inc"

#define DMAC    0xFFFFFF80
#define DMAOR   48
#define VCRDMA0 32
#define VCRDMA1 40
#define DRCR0   0xFFFFFE71
#define IPRA    0xFFFFFEE2
#define DIVU    0xFFFFFF00
#define CCR     0xFFFFFE92
#define SRC     0x00020000
#define SRC2    0x00021000
#define DST     0x00030000
#define DEICNT0 0x000E0600
#define DEICNT1 0x000E0604
#define AECNT   (CNT + 4 * 10)
#define NMICNT  (CNT + 4 * 11)

/* SRC longword i = bytes 10+i 20+i 30+i 40+i */
#define S(i)    (0x10203040 + (i) * 0x01010101)

/* CHCR fields */
#define DM(x)   ((x) << 14)
#define SM(x)   ((x) << 12)
#define TS(x)   ((x) << 10)
#define AR      0x200
#define DS      0x40
#define TB      0x10
#define IE      0x04
#define DE      0x01
#define FIX     0
#define INC     1
#define DEC     2

/* r8 = DMAC base throughout */

/* SETCH ch, sar, dar, tcr, chcr (r1) */
.macro SETCH ch, sar, dar, tcr, chcr
        LI      \sar, r1
        mov.l   r1, @(16 * \ch, r8)
        LI      \dar, r1
        mov.l   r1, @(16 * \ch + 4, r8)
        LI      \tcr, r1
        mov.l   r1, @(16 * \ch + 8, r8)
        LI      \chcr, r1
        mov.l   r1, @(16 * \ch + 12, r8)
.endm

/* WAITTE ch: until CHCR.TE (r0); the read arms the write-0 clear */
.macro WAITTE ch
905:    mov.l   @(16 * \ch + 12, r8), r0
        tst     #2, r0
        bt      905b
.endm

/* OFF ch: CHCR = 0 (clears TE if it was read as 1) */
.macro OFF ch
        mov     #0, r0
        mov.l   r0, @(16 * \ch + 12, r8)
.endm

/* REG off, value, code: the longword register at DMAC + off */
.macro REG off, val, code
        mov.l   @(\off, r8), r2
        CHECK   r2, \val, \code
.endm

.macro SETOR val
        LI      \val, r0
        mov.l   r0, @(DMAOR, r8)
.endm

/* FILLDST n, value: DST longwords 0..n-1 = value (r0-r2) */
.macro FILLDST n, val
        LI      DST, r1
        LI      \val, r0
        mov     #\n, r2
906:    mov.l   r0, @r1
        dt      r2
        bf/s    906b
        add     #4, r1
.endm

/* PAUSE: 20 loops, time for a transfer that should not come to show (r2) */
.macro PAUSE
        mov     #20, r2
908:    dt      r2
        bf      908b
.endm

/* WAITM addr, value: until the longword at addr == value (r0, r1, r11) */
.macro WAITM addr, val
        LI      \addr, r1
        LI      \val, r11
907:    mov.l   @r1, r0
        cmp/eq  r11, r0
        bf      907b
.endm

_start:
        LI      vtab, r1
        ldc     r1, vbr
        LI      DMAC, r8

        /* the source pattern, 32 longwords (the NMI arrives during this) */
        LI      SRC, r1
        LI      S(0), r0
        LI      0x01010101, r3
        mov     #32, r2
1:      mov.l   r0, @r1
        add     r3, r0
        dt      r2
        bf/s    1b
        add     #4, r1
        LI      SRC2, r1
        mov     #7, r0
        mov.l   r0, @r1                 /* DIVU divisor */
        mov     #100, r0
        mov.l   r0, @(4, r1)            /* dividend */

        /* ---- NMIF ---- */
        CHECKM  NMICNT, 1, 1
        REG     DMAOR, 2, 2             /* NMIF set, DME 0 (read: arms the clear) */
        SETCH   0, SRC, DST, 2, DM(INC) | SM(INC) | TS(2) | AR | DE
        SETOR   3                       /* DME 1, NMIF written 1: stays */
        nop
        nop
        nop
        nop
        REG     8, 2, 3                 /* no transfer */
        SETOR   1                       /* NMIF written 0, no read since: stays */
        REG     DMAOR, 3, 4
        SETOR   0                       /* read 1, written 0: cleared */
        REG     DMAOR, 0, 5
        OFF     0
        REG     12, 0, 6

        /* ---- registers ---- */
        LI      0x12345678, r0
        mov.l   r0, @(0, r8)
        REG     0, 0x12345678, 7
        mov     #-1, r0
        mov.l   r0, @(20, r8)           /* DAR1 */
        REG     20, 0xFFFFFFFF, 8
        mov.l   r0, @(8, r8)            /* TCR0: 24 bits */
        REG     8, 0x00FFFFFF, 9
        mov.l   r0, @(28, r8)           /* CHCR1, DME 0: TE not set by a write */
        REG     28, 0x0000FFFD, 10
        OFF     1
        REG     28, 0, 11
        mov     #-1, r0
        mov.l   r0, @(DMAOR, r8)        /* AE, NMIF clear: written 1, not set */
        REG     DMAOR, 9, 12
        SETOR   0
        LI      DRCR0, r1
        mov     #3, r0
        mov.b   r0, @r1
        mov.b   @r1, r2
        CHECK   r2, 3, 13
        mov     #0, r0
        mov.b   r0, @r1
        mov.b   @r1, r2
        CHECK   r2, 0, 14

        /* ---- round robin from reset: 1, 0, 1, 0 (VERIFY N) ---- */
        FILLDST 4, 0
        SETCH   0, SRC, DST, 2, SM(INC) | TS(2) | AR | DE
        SETCH   1, SRC + 0x40, DST, 2, SM(INC) | TS(2) | AR | DE
        SETOR   9                       /* PR, DME: both start together */
        WAITTE  0
        WAITTE  1
        CHECKM  DST, S(1), 15           /* channel 0 wrote last */
        REG     0, SRC + 8, 16
        REG     16, SRC + 0x48, 17
        REG     4, DST, 18              /* DM fixed */
        OFF     0
        OFF     1

        /* ---- fixed priority: 0, 0, 1, 1 ---- */
        SETOR   0
        SETCH   0, SRC, DST, 2, SM(INC) | TS(2) | AR | DE
        SETCH   1, SRC + 0x40, DST, 2, SM(INC) | TS(2) | AR | DE
        SETOR   1
        WAITTE  0
        WAITTE  1
        CHECKM  DST, S(17), 19          /* channel 1 wrote last */
        OFF     0
        OFF     1

        /* ---- TE: written 0 without a read of 1 stays ---- */
        SETCH   0, SRC, DST, 1, DM(INC) | SM(INC) | TS(2) | AR | DE
        WAITTE  0                       /* read as 1 */
        mov     #2, r0
        mov.l   r0, @(12, r8)           /* written 1: stays; the read is used up */
        mov     #0, r0
        mov.l   r0, @(12, r8)           /* written 0 without a new read: stays */
        REG     12, 2, 20               /* read as 1 again */
        mov     #0, r0
        mov.l   r0, @(12, r8)           /* now it clears */
        REG     12, 0, 21

        /* ---- longword, cycle steal, inc/inc ---- */
        FILLDST 8, 0
        SETCH   0, SRC, DST, 4, DM(INC) | SM(INC) | TS(2) | AR | DE
        WAITTE  0
        CHECKM  DST, S(0), 22
        CHECKM  DST + 4, S(1), 23
        CHECKM  DST + 12, S(3), 24
        CHECKM  DST + 16, 0, 25
        REG     0, SRC + 16, 26
        REG     4, DST + 16, 27
        REG     8, 0, 28
        REG     12, DM(INC) | SM(INC) | TS(2) | AR | DE | 2, 29
        OFF     0

        /* ---- byte, burst, inc/inc ---- */
        FILLDST 4, 0
        SETCH   0, SRC, DST, 5, DM(INC) | SM(INC) | TS(0) | AR | TB | DE
        WAITTE  0
        CHECKM  DST, 0x10203040, 30
        CHECKM  DST + 4, 0x11000000, 31
        REG     0, SRC + 5, 32
        REG     4, DST + 5, 33
        OFF     0

        /* ---- byte, dec/dec from odd addresses ---- */
        FILLDST 4, 0
        SETCH   0, SRC + 6, DST + 7, 3, DM(DEC) | SM(DEC) | TS(0) | AR | DE
        WAITTE  0
        CHECKM  DST + 4, 0x00112131, 34 /* bytes 31, 21, 11 written to 7, 6, 5 */
        REG     0, SRC + 3, 35
        REG     4, DST + 4, 36
        OFF     0

        /* ---- word, source decrementing ---- */
        FILLDST 4, 0
        SETCH   0, SRC + 8, DST, 3, DM(INC) | SM(DEC) | TS(1) | AR | DE
        WAITTE  0
        CHECKM  DST, 0x12223141, 37
        CHECKM  DST + 4, 0x11210000, 38
        REG     0, SRC + 2, 39
        REG     4, DST + 6, 40
        OFF     0

        /* ---- longword, destination fixed ---- */
        FILLDST 4, 0
        SETCH   0, SRC, DST, 3, DM(FIX) | SM(INC) | TS(2) | AR | DE
        WAITTE  0
        CHECKM  DST, S(2), 41
        CHECKM  DST + 4, 0, 42
        REG     0, SRC + 12, 43
        REG     4, DST, 44
        OFF     0

        /* ---- longword, source fixed, destination decrementing ---- */
        FILLDST 4, 0
        SETCH   0, SRC + 20, DST + 8, 3, DM(DEC) | SM(FIX) | TS(2) | AR | DE
        WAITTE  0
        CHECKM  DST, S(5), 45
        CHECKM  DST + 8, S(5), 46
        REG     0, SRC + 20, 47
        REG     4, DST - 4, 48
        OFF     0

        /* ---- 16-byte units, channel 1: TCR 8 (two units) ---- */
        FILLDST 12, 0
        SETCH   1, SRC + 0x20, DST, 8, DM(INC) | SM(INC) | TS(3) | AR | DE
        WAITTE  1
        CHECKM  DST, S(8), 49
        CHECKM  DST + 12, S(11), 50
        CHECKM  DST + 28, S(15), 51
        CHECKM  DST + 32, 0, 52
        REG     16, SRC + 0x40, 53
        REG     20, DST + 32, 54
        REG     24, 0, 55
        OFF     1

        /* ---- 16-byte units, TCR 6: 4 writes, then 2 ---- */
        FILLDST 12, 0
        SETCH   0, SRC, DST, 6, DM(INC) | SM(INC) | TS(3) | AR | TB | DE
        WAITTE  0
        CHECKM  DST + 16, S(4), 56
        CHECKM  DST + 20, S(5), 57
        CHECKM  DST + 24, 0, 58
        REG     0, SRC + 32, 59
        REG     4, DST + 32, 60
        OFF     0

        /* ---- 16-byte unit, destination fixed (VERIFY O) ---- */
        FILLDST 4, 0
        SETCH   0, SRC, DST, 4, DM(FIX) | SM(INC) | TS(3) | AR | DE
        WAITTE  0
        CHECKM  DST, S(3), 61
        CHECKM  DST + 4, 0, 62
        REG     4, DST, 63
        OFF     0

        /* ---- DEI: vector 72 for channel 0, 73 for channel 1, level 5 ---- */
        LI      IPRA, r1
        LI      0x0500, r0
        mov.w   r0, @r1
        mov     #72, r0
        mov.l   r0, @(VCRDMA0, r8)
        mov     #73, r0
        mov.l   r0, @(VCRDMA1, r8)
        REG     VCRDMA0, 72, 64
        mov     #0x40, r0
        ldc     r0, sr                  /* SR.I = 4 */
        SETCH   0, SRC, DST, 2, DM(INC) | SM(INC) | TS(2) | AR | IE | DE
        WAITM   DEICNT0, 1
        REG     12, 0, 65               /* the handler cleared TE and DE */
        SETCH   1, SRC, DST, 1, DM(INC) | SM(INC) | TS(1) | AR | IE | DE
        WAITM   DEICNT1, 1
        REG     28, 0, 66
        CHECKM  DEICNT0, 1, 67
        mov     #-16, r0                /* SR.I = 15 */
        extu.b  r0, r0
        ldc     r0, sr

        /* ---- address error: a misaligned source ---- */
        FILLDST 4, 0xFFFFFFFF
        SETCH   0, SRC + 2, DST, 2, DM(INC) | SM(INC) | TS(2) | AR | DE
        WAITM   AECNT, 1                /* vector 10 */
        CHECKM  DST, 0, 68              /* the read gave 0; the write happened */
        CHECKM  DST + 4, 0xFFFFFFFF, 69 /* AE stopped the channel */
        REG     8, 1, 70
        REG     0, SRC + 6, 71
        REG     12, DM(INC) | SM(INC) | TS(2) | AR | DE, 72
        OFF     0
        SETOR   1                       /* AE written 0, never read: stays */
        REG     DMAOR, 5, 73            /* AE: read, arms the clear */
        SETOR   1
        REG     DMAOR, 1, 74

        /* ---- address error: a longword to H'FFFFFE10 ---- */
        SETCH   1, SRC, 0xFFFFFE10, 1, DM(FIX) | SM(INC) | TS(2) | AR | DE
        WAITM   AECNT, 2
        REG     28, DM(FIX) | SM(INC) | TS(2) | AR | DE | 2, 75 /* TE too */
        REG     DMAOR, 5, 76
        OFF     1
        SETOR   1
        REG     DMAOR, 1, 77

        /* ---- the DIVU as destination, then as source ---- */
        SETCH   0, SRC2, DIVU, 2, DM(INC) | SM(INC) | TS(2) | AR | DE
        WAITTE  0
        LI      DIVU, r1
        mov.l   @(20, r1), r2           /* DVDNTL */
        CHECK   r2, 14, 78
        mov.l   @(16, r1), r2           /* DVDNTH */
        CHECK   r2, 2, 79
        OFF     0
        FILLDST 2, 0
        SETCH   0, DIVU + 20, DST, 1, DM(FIX) | SM(FIX) | TS(2) | AR | DE
        WAITTE  0
        CHECKM  DST, 14, 80
        OFF     0

        /* ---- a DMA write behind a cached line ---- */
        LI      CCR, r1
        mov     #0x10, r0
        mov.b   r0, @r1                 /* purge */
        mov     #0x01, r0
        mov.b   r0, @r1                 /* enable */
        FILLDST 4, 0
        CHECKM  DST, 0, 81              /* the line is now cached */
        SETCH   0, SRC, DST, 1, DM(INC) | SM(INC) | TS(2) | AR | DE
        WAITTE  0
        CHECKM  DST, 0, 82              /* stale */
        CHECKM  0x20000000 | DST, S(0), 83      /* cache-through */
        LI      0x40000000 | DST, r1
        mov     #0, r0
        mov.l   r0, @r1                 /* purge the line */
        CHECKM  DST, S(0), 84
        OFF     0
        LI      CCR, r1
        mov     #0, r0
        mov.b   r0, @r1                 /* cache off */

        /* ---- DREQ0 low level: the whole transfer while low ---- */
        FILLDST 4, 0
        SETCH   0, SRC, DST, 3, DM(INC) | SM(INC) | TS(2) | DE
        PAUSE
        REG     8, 3, 85                /* the pin is still high */
        WAITTE  0
        CHECKM  DST + 8, S(2), 86
        OFF     0

        /* ---- DREQ1 falling edge, cycle steal: one unit ---- */
        FILLDST 4, 0
        SETCH   1, SRC, DST, 2, DM(INC) | SM(INC) | TS(2) | DS | DE
        PAUSE
        REG     24, 2, 87               /* no edge yet */
        WAITM   DST, S(0)
        PAUSE                           /* time for a second unit, if one came */
        REG     24, 1, 88
        REG     28, DM(INC) | SM(INC) | TS(2) | DS | DE, 89
        CHECKM  DST + 4, 0, 90
        OFF     1

        /* ---- cycle steal while the CPU runs from the cache: it asks for the bus now and
           then, also in the middle of a DMAC's access, which must end first ---- */
        FILLDST 33, 0
        LI      CCR, r1
        mov     #0x11, r0
        mov.b   r0, @r1                 /* purge, enable */
        LI      0x20000000 | SRC2, r3   /* past the cache */
        mov.l   @r3, r4
        mov     #60, r2
        mov     #0, r5
        SETCH   0, SRC, DST, 32, DM(INC) | SM(INC) | TS(2) | AR | DE
        .balign 16
1:      mov.l   @r3, r0
        cmp/eq  r0, r4
        bf      2f
        add     #1, r5
        dt      r2
        bf      1b
2:      WAITTE  0
        CHECK   r5, 60, 91
        REG     0, SRC + 4 * 32, 92
        REG     4, DST + 4 * 32, 93
        CHECKM  0x20000000 | DST, S(0), 94
        CHECKM  0x20000000 | (DST + 4 * 13), S(13), 95
        CHECKM  0x20000000 | (DST + 4 * 31), S(31), 96
        CHECKM  0x20000000 | (DST + 4 * 32), 0, 97
        OFF     0
        LI      CCR, r1
        mov     #0, r0
        mov.b   r0, @r1                 /* cache off */

        DONE

h_dei0:
        mov.l   r0, @-r15
        mov.l   r1, @-r15
        LI      DEICNT0, r1
        mov.l   @r1, r0
        add     #1, r0
        mov.l   r0, @r1
        LI      DMAC, r1
        mov.l   @(12, r1), r0           /* TE read as 1 */
        mov     #0, r0
        mov.l   r0, @(12, r1)           /* TE and DE cleared */
        mov.l   @r15+, r1
        mov.l   @r15+, r0
        rte
        nop

h_dei1:
        mov.l   r0, @-r15
        mov.l   r1, @-r15
        LI      DEICNT1, r1
        mov.l   @r1, r0
        add     #1, r0
        mov.l   r0, @r1
        LI      DMAC, r1
        mov.l   @(28, r1), r0
        mov     #0, r0
        mov.l   r0, @(28, r1)
        mov.l   @r15+, r1
        mov.l   @r15+, r0
        rte
        nop

        HANDLER 10, 0

        .balign 4
vtab:
        .rept   9
        .long   h_bad                   /* 0-8 */
        .endr
        .long   h_9, h_10, h_11         /* address error, DMA address error, NMI */
        .rept   60
        .long   h_bad                   /* 12-71 */
        .endr
        .long   h_dei0, h_dei1          /* 72, 73 */
        .rept   182
        .long   h_bad                   /* 74-255 */
        .endr
