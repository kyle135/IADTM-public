; Copyright (c) 2026 It's All Digital to Me
; SPDX-License-Identifier: CERN-OHL-P-2.0
; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; Saturn Gate 7 step 2 (doc/SS_GATE7.md): the SCSP's timers, interrupts and DMA, from
; the sound CPU. The master SH-2 (sw/cpu/snd_irq.S) copies this program to sound RAM and
; starts it with SNDON. Sega's SCSP User's Manual 4.2.10-4.2.13, table 4.3.
;
; Levels (SCILV0-2, figure 4.58): CPU interrupt (bit 5) 2, timers B and C, MIDI out and
; the sample (bit 7 of SCILV) 3, DMA end (bit 4) 4, timer A (bit 6) 6. Each level's
; handler counts itself in CNT, keeps SCIPD AND SCIEB in LASTPD, counts a sample
; interrupt in SMPCNT, and writes what it took to SCIRE.
;
;   2. MIDI reads as empty: H'100404 = H'0800 (MOEMP); SCIPD has bit 9 (MIDI out empty),
;      not bit 3 (MIDI in)
;   3. A 1 written to SCIPD bit 5: one level-2 interrupt, LASTPD = H'0020
;      (Before each timer test the others are parked, TxCTL 7 and TIMx 0, and SCIPD
;      cleared: from reset the timers run and request every 256 samples.)
;   4. Timer A at level 6 with TACTL 0-7 and TIMA = H'FC, then TACTL 0, TIMA 0: one
;      interrupt each (the bench times each from its write: (255 - TIMA) x 2^TACTL
;      samples)
;   5. Timer B (TBCTL 1, TIMB H'F0) and timer C (TCCTL 3, TIMC H'FE) at level 3
;   6. The sample interrupt (level 3) with timer A (TIMA H'F6, 9 samples): 2-10 of them (fewer
;      when the handler outlasts a sample on a slow sound RAM) before timer A's
;   7. DMA, sound RAM H'030000 to the registers H'100700 (DSP coefficients), 16 words
;   8. DMA, the registers H'100700 to sound RAM H'030100, 16 words
;   9. DMA with GA: 8 words of zeros to sound RAM H'030100, 4 to H'100700; the word
;      after each is kept. Each DMA ends with DEXE = 0 and one level-4 interrupt
;  10. MCIEB bit 5 and a 1 to MCIPD bit 5: the SH-2 gets the SCU's sound request
;  11. RESULT = H'600D; then, interrupts on, wait (the SH-2 then interrupts us)
; A failed check sets RESULT = H'BA00 + its step; an exception without a handler H'BAE0.
;---------------------------------------------------------------------------------------

SHARED          equ     $07FF00
RUNS            equ     SHARED+$00
RESULT          equ     SHARED+$02
STEP            equ     SHARED+$08
CNT             equ     SHARED+$10      ; CNT+2n: level n's interrupts (n = 1-7)
LASTPD          equ     SHARED+$20
SMPCNT          equ     SHARED+$22
STACK_TOP       equ     $07F000

SRC             equ     $030000         ; the pattern
DST             equ     $030100

REGS            equ     $100000
MIDI            equ     REGS+$404
DMEA_L          equ     REGS+$412
DMA_A           equ     REGS+$414
DMA_C           equ     REGS+$416
TA              equ     REGS+$418
TB              equ     REGS+$41A
TC              equ     REGS+$41C
SCIEB           equ     REGS+$41E
SCIPD           equ     REGS+$420
SCIRE           equ     REGS+$422
SCILV0          equ     REGS+$424
SCILV1          equ     REGS+$426
SCILV2          equ     REGS+$428
MCIEB           equ     REGS+$42A
MCIPD           equ     REGS+$42C
COEF            equ     REGS+$700

PASS            equ     $600D
FAIL            equ     $BA00
EXC             equ     $BAE0

; WAITCNT level, count: CNT for the level reaches count, else fail
WAITCNT macro
        move.l  #400000,d7
.w\@:   cmp.w   #\2,CNT+2*\1
        beq     .ok\@
        subq.l  #1,d7
        bne     .w\@
        bra     failed
.ok\@:
        endm

;--- vectors ---------------------------------------------------------------------------
        org     0
        dc.l    STACK_TOP               ; 0: reset SSP
        dc.l    start                   ; 1: reset PC
        rept    23                      ; 2-24
        dc.l    exc
        endr
        dc.l    lv1, lv2, lv3, lv4, lv5, lv6, lv7       ; 25-31: the autovectors
        rept    256-32
        dc.l    exc
        endr

;--- the test --------------------------------------------------------------------------
start:
        move.w  #$2700,sr
        addq.w  #1,RUNS
        lea     CNT,a0                  ; CNT, LASTPD, SMPCNT
        moveq   #9,d0
.clr:   clr.w   (a0)+
        dbra    d0,.clr
        move.w  #0,SCIEB
        move.w  #$07FF,SCIRE
        move.w  #$0080,SCILV0           ; bit 7: 3 = 011
        move.w  #$00E0,SCILV1           ; bits 5, 6, 7: 2 = 010, 6 = 110, 3 = 011
        move.w  #$0050,SCILV2           ; bits 4, 6: 4 = 100, 6 = 110
        move.w  #$2000,sr

        move.w  #2,STEP                 ; 2: MIDI
        cmp.w   #$0800,MIDI
        bne     failed
        move.w  SCIPD,d0
        and.w   #$0208,d0
        cmp.w   #$0200,d0
        bne     failed

        move.w  #3,STEP                 ; 3: the CPU interrupt
        move.w  #$0020,SCIEB
        move.w  #$0020,SCIPD
        WAITCNT 2,1
        cmp.w   #$0020,LASTPD
        bne     failed

        move.w  #4,STEP                 ; 4: timer A, TACTL 0-7
        move.w  #0,SCIEB
        move.w  #$0700,TA               ; park it (32,640 samples), then clear
        move.w  #$07FF,SCIRE            ; what the free-running timers set
        move.w  #$0040,SCIEB
        moveq   #0,d3                   ; TACTL
        moveq   #0,d4                   ; interrupts so far
.ta:    move.w  d3,d0
        lsl.w   #8,d0
        or.w    #$00FC,d0
        move.w  d0,TA
        addq.w  #1,d4
        move.l  #400000,d7
.taw:   cmp.w   CNT+12,d4
        beq     .tan
        subq.l  #1,d7
        bne     .taw
        bra     failed
.tan:   cmp.w   #$0040,LASTPD
        bne     failed
        addq.w  #1,d3
        cmp.w   #8,d3
        bne     .ta
        move.w  #$0000,TA               ; TACTL 0, TIMA 0: 255 samples
        WAITCNT 6,9

        move.w  #5,STEP                 ; 5: timers B and C
        move.w  #0,SCIEB
        move.w  #$0700,TC               ; park C while B runs
        move.w  #$01F0,TB
        move.w  #$07FF,SCIRE
        move.w  #$0180,SCIEB
        WAITCNT 3,1
        cmp.w   #$0080,LASTPD
        bne     failed
        move.w  #$03FE,TC
        WAITCNT 3,2
        cmp.w   #$0100,LASTPD
        bne     failed

        move.w  #6,STEP                 ; 6: the sample interrupt
        move.w  #0,SCIEB
        move.w  #$07FF,SCIRE
        clr.w   SMPCNT
        move.w  #$0440,SCIEB
        move.w  #$00F6,TA
        WAITCNT 6,10
        move.w  #0,SCIEB
        move.w  SMPCNT,d0
        cmp.w   #2,d0                   ; at least 2: with a slow sound RAM the handler
        blo     failed                  ; outlasts a sample and requests merge
        cmp.w   #10,d0
        bhi     failed

        move.w  #7,STEP                 ; 7: DMA, sound RAM to the registers
        lea     SRC,a0
        move.w  #$A000,d0
        moveq   #15,d1
.pat:   move.w  d0,(a0)+
        add.w   #$0101,d0
        dbra    d1,.pat
        move.w  #$0010,SCIEB
        move.w  #$0000,DMEA_L           ; DMEA H'30000
        move.w  #$3700,DMA_A            ; DMEA[19:16] 3, DRGA H'700
        move.w  #$1020,DMA_C            ; EX, DI 0, 32 bytes
        WAITCNT 4,1
        bsr     dma_idle
        lea     SRC,a0
        lea     COEF,a1
        moveq   #15,d1
.c7:    cmp.w   (a0)+,(a1)+
        bne     failed
        dbra    d1,.c7

        move.w  #8,STEP                 ; 8: DMA, the registers to sound RAM
        move.w  #$0100,DMEA_L           ; DMEA H'30100
        move.w  #$3700,DMA_A
        move.w  #$3020,DMA_C            ; EX, DI 1, 32 bytes
        WAITCNT 4,2
        bsr     dma_idle
        lea     SRC,a0
        lea     DST,a1
        moveq   #15,d1
.c8:    cmp.w   (a0)+,(a1)+
        bne     failed
        dbra    d1,.c8

        move.w  #9,STEP                 ; 9: DMA with GA
        move.w  #$0100,DMEA_L
        move.w  #$3700,DMA_A
        move.w  #$7010,DMA_C            ; GA, DI 1, EX, 16 bytes
        WAITCNT 4,3
        bsr     dma_idle
        lea     DST,a1
        moveq   #7,d1
.c9:    tst.w   (a1)+
        bne     failed
        dbra    d1,.c9
        cmp.w   #$A808,(a1)             ; the 9th word is kept
        bne     failed
        move.w  #$0000,DMEA_L
        move.w  #$3700,DMA_A
        move.w  #$5008,DMA_C            ; GA, DI 0, EX, 8 bytes
        WAITCNT 4,4
        bsr     dma_idle
        lea     COEF,a1
        moveq   #3,d1
.c9r:   tst.w   (a1)+
        bne     failed
        dbra    d1,.c9r
        cmp.w   #$A404,(a1)
        bne     failed

        move.w  #10,STEP                ; 10: the main side
        move.w  #$0020,MCIEB
        move.w  #$0020,MCIPD

        move.w  #11,STEP                ; 11: done
        move.w  #$0020,SCIEB            ; the SH-2's interrupt comes at level 2
        move.w  #PASS,RESULT
idle:   addq.l  #1,d6
        bra     idle

; dma_idle: DEXE reads 0 after a DMA's end
dma_idle:
        move.w  DMA_C,d0
        and.w   #$1000,d0
        bne     failed
        rts

failed: move.w  STEP,d0
        add.w   #FAIL,d0
        move.w  d0,RESULT
        move.w  #$2700,sr
        bra     *

exc:    move.w  #EXC,RESULT
        bra     *

;--- the interrupt handlers -----------------------------------------------------------
lv1:    movem.l d0-d1/a0,-(sp)
        moveq   #1,d0
        bra.s   irq
lv2:    movem.l d0-d1/a0,-(sp)
        moveq   #2,d0
        bra.s   irq
lv3:    movem.l d0-d1/a0,-(sp)
        moveq   #3,d0
        bra.s   irq
lv4:    movem.l d0-d1/a0,-(sp)
        moveq   #4,d0
        bra.s   irq
lv5:    movem.l d0-d1/a0,-(sp)
        moveq   #5,d0
        bra.s   irq
lv6:    movem.l d0-d1/a0,-(sp)
        moveq   #6,d0
        bra.s   irq
lv7:    movem.l d0-d1/a0,-(sp)
        moveq   #7,d0
irq:    lea     CNT,a0
        add.w   d0,d0
        addq.w  #1,0(a0,d0.w)
        move.w  SCIPD,d1
        and.w   SCIEB,d1
        move.w  d1,LASTPD
        btst    #10,d1
        beq.s   .ns
        addq.w  #1,SMPCNT
.ns:    move.w  d1,SCIRE
        movem.l (sp)+,d0-d1/a0
        rte
