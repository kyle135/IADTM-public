;---------------------------------------------------------------------------------------
;  Copyright (c) 2026 It's All Digital to Me
;  SPDX-License-Identifier: CERN-OHL-P-2.0
;  Author: Kyle D. Gilsdorf
;  File:   snd_pcm.s
;
; Saturn Gate 7 step 3 (doc/SS_GATE7.md): the slots and the direct mix, played by the
; 68000 from sound RAM. Nothing is checked here: the bench logs every sample the SCSP
; outputs and every slot register write, and sw/tools/scsp_ref.py computes the same
; samples from the log (`make scsp_samples`). This program only makes them interesting:
;
;   1. One tone: slot 0, 16-bit sawtooth, normal loop, then a lower pitch, key off.
;   2. The loop modes: slot 1, 8-bit triangle, LPCTL 0-3 at 1.5x, then LPCTL 3 at 8x
;      on a loop shorter than one step.
;   3. The envelope: slot 2, each segment (AR, D1R to DL, D2R, RR); then EGHOLD with
;      LPSLNK (the attack held at its top until the loop start); then key rate scaling.
;   4. Levels: slot 3, DIPAN 00-1F, DISDL 6-0, TL bits, SDIR, SBCTL 1-3, SSCTL 2.
;   5. 32 slots at once (8- and 16-bit, OCT -2 to 2, pans 00-1F), MVOL F, 8, 1, 0, F.
;   6. The sound stack: slots 4-7 left playing, slot 5 with STWINH.
; Then RESULT = H'600D. Shared words as in snd_irq.s.
;---------------------------------------------------------------------------------------

SHARED          equ     $07FF00
RUNS            equ     SHARED+$00
RESULT          equ     SHARED+$02
STEP            equ     SHARED+$08
STACK_TOP       equ     $07F000

W16             equ     $010000         ; 256 samples, 16-bit sawtooth
W8              equ     $020000         ; 128 samples, 8-bit triangle

REGS            equ     $100000
COMMON          equ     REGS+$400       ; M4, DB, MVOL
SCIEB           equ     REGS+$41E
SCIPD           equ     REGS+$420
SCIRE           equ     REGS+$422

PASS            equ     $600D
EXC             equ     $BAE0

; WAITS n: n sample ticks (SCIPD bit 10, polled)
WAITS   macro
        move.w  #\1-1,d7
.l\@:   move.w  #$0400,SCIRE
.w\@:   move.w  SCIPD,d6
        btst    #10,d6
        beq.s   .w\@
        dbra    d7,.l\@
        endm

; SLOT n: a0 = slot n's registers
SLOT    macro
        lea     REGS+\1*$20,a0
        endm

; KEYON / KEYOFF: slot a0, through word +00 (KB, then KYONEX)
KEYON   macro
        move.w  (a0),d0
        or.w    #$1800,d0
        move.w  d0,(a0)
        endm
KEYOFF  macro
        move.w  (a0),d0
        and.w   #$07FF,d0
        or.w    #$1000,d0
        move.w  d0,(a0)
        endm

;--- vectors ---------------------------------------------------------------------------
        org     0
        dc.l    STACK_TOP
        dc.l    start
        rept    256-2
        dc.l    exc
        endr

;--- the program -----------------------------------------------------------------------
start:
        move.w  #$2700,sr
        addq.w  #1,RUNS
        move.w  #0,SCIEB                ; polled, no interrupts
        move.w  #$020F,COMMON           ; M4, MVOL F

        ; the waveforms
        lea     W16,a1                  ; v = 256 i - 32768
        move.w  #-32768,d0
        move.w  #255,d1
.saw:   move.w  d0,(a1)+
        add.w   #256,d0
        dbra    d1,.saw
        lea     W8,a1                   ; -128, -124, ... 124, then down again
        moveq   #-128,d0
        moveq   #63,d1
.up:    move.b  d0,(a1)+
        addq.b  #4,d0
        dbra    d1,.up
        moveq   #127,d0
        moveq   #63,d1
.dn:    move.b  d0,(a1)+
        subq.b  #4,d0
        dbra    d1,.dn

        ; all 32 slots quiet: H'000-H'3FF all 0 (DISDL 0, no KYONEX)
        lea     REGS,a0
        move.w  #512-1,d1
.clr:   clr.w   (a0)+
        dbra    d1,.clr

        ;--- 1. one tone ----------------------------------------------------------------
        move.w  #1,STEP
        SLOT    0
        lea     tone,a1
        bsr     setslot
        KEYON
        WAITS   400
        move.w  #$7955,$10(a0)          ; OCT -1, FNS H'155
        WAITS   300
        KEYOFF
        WAITS   100

        ;--- 2. the loop modes ----------------------------------------------------------
        move.w  #2,STEP
        SLOT    1
        lea     loops,a1
        bsr     setslot
        moveq   #0,d2                   ; LPCTL 0-3
.lp:    move.w  (a0),d0
        and.w   #$FF9F,d0
        move.w  d2,d1
        lsl.w   #5,d1
        or.w    d1,d0
        move.w  d0,(a0)
        KEYON
        WAITS   250
        KEYOFF
        WAITS   50
        addq.w  #1,d2
        cmp.w   #4,d2
        bne     .lp
        move.w  #$0072,(a0)             ; LPCTL 3, 8-bit, SA[19:16] 2
        move.w  #32,4(a0)               ; LSA
        move.w  #40,6(a0)               ; LEA: 8 samples
        move.w  #$1800,$10(a0)          ; OCT 3: 8 samples a step
        KEYON
        WAITS   200
        KEYOFF
        WAITS   50

        ;--- 3. the envelope ------------------------------------------------------------
        move.w  #3,STEP
        SLOT    2
        lea     env,a1
        bsr     setslot
        KEYON
        WAITS   2000
        KEYOFF
        WAITS   1200
        lea     hold,a1                 ; EGHOLD, LPSLNK at LSA 100
        bsr     setslot
        KEYON
        WAITS   700
        KEYOFF
        WAITS   200
        lea     krs,a1                  ; KRS 2 at OCT 2
        bsr     setslot
        KEYON
        WAITS   300
        KEYOFF
        WAITS   100

        ;--- 4. levels ------------------------------------------------------------------
        move.w  #4,STEP
        SLOT    3
        lea     tone,a1
        bsr     setslot
        KEYON
        moveq   #0,d2                   ; DIPAN 00-1F
.pan:   move.w  d2,d0
        lsl.w   #8,d0
        or.w    #$E000,d0               ; DISDL 7
        move.w  d0,$16(a0)
        WAITS   16
        addq.w  #1,d2
        cmp.w   #32,d2
        bne     .pan
        moveq   #6,d2                   ; DISDL 6-0, centre
.sdl:   move.w  d2,d0
        lsl.w   #8,d0
        lsl.w   #5,d0
        move.w  d0,$16(a0)
        WAITS   16
        dbra    d2,.sdl
        move.w  #$E000,$16(a0)
        lea     levels,a2               ; word +0C: TL bits, SDIR
.tl:    move.w  (a2)+,d0
        bmi.s   .tld
        move.w  d0,$0C(a0)
        WAITS   16
        bra.s   .tl
.tld:   move.w  #$0000,$0C(a0)
        move.w  #$0221,d0               ; SBCTL 1, normal loop, SA H'01xxxx
        move.w  d0,(a0)
        WAITS   16
        move.w  #$0421,(a0)             ; SBCTL 2
        WAITS   16
        move.w  #$0621,(a0)             ; SBCTL 3
        WAITS   16
        move.w  #$0121,(a0)             ; SSCTL 2: zero
        WAITS   16
        move.w  #$0021,(a0)
        KEYOFF
        WAITS   100

        ;--- 5. 32 slots ----------------------------------------------------------------
        move.w  #5,STEP
        lea     REGS,a0
        moveq   #0,d2
.all:   lea     tone,a1
        btst    #0,d2
        beq.s   .a16
        lea     loops,a1
.a16:   move.l  a0,-(sp)
        bsr     setslot
        move.l  (sp)+,a0
        move.w  d2,d0                   ; OCT = (n mod 5) - 2, FNS = 24 n
        ext.l   d0
        divu    #5,d0
        swap    d0
        subq.w  #2,d0
        and.w   #$000F,d0
        moveq   #11,d1
        lsl.w   d1,d0
        move.w  d2,d1
        mulu    #24,d1
        or.w    d1,d0
        move.w  d0,$10(a0)
        move.w  #$0020,$0C(a0)          ; TL H'20: -12 dB
        move.w  d2,d0                   ; DISDL 3, DIPAN n
        lsl.w   #8,d0
        or.w    #$6000,d0
        move.w  d0,$16(a0)
        move.w  (a0),d0                 ; KB, not yet KYONEX
        or.w    #$0800,d0
        move.w  d0,(a0)
        add.w   #$20,a0
        addq.w  #1,d2
        cmp.w   #32,d2
        bne     .all
        lea     REGS,a0
        KEYON                           ; one KYONEX: all 32
        WAITS   400
        move.w  #$0208,COMMON           ; MVOL 8
        WAITS   50
        move.w  #$0201,COMMON           ; MVOL 1
        WAITS   50
        move.w  #$0200,COMMON           ; MVOL 0
        WAITS   50
        move.w  #$020F,COMMON
        WAITS   50
        lea     REGS,a0                 ; all KB 0, one KYONEX
        moveq   #31,d2
.koff:  and.w   #$07FF,(a0)
        add.w   #$20,a0
        dbra    d2,.koff
        lea     REGS,a0
        KEYOFF
        WAITS   100

        ;--- 6. the sound stack ---------------------------------------------------------
        move.w  #6,STEP
        SLOT    4
        lea     tone,a1
        bsr     setslot
        SLOT    5
        lea     loops,a1
        bsr     setslot
        move.w  #$0200,$0C(a0)          ; STWINH
        move.w  (a0),d0
        or.w    #$0800,d0
        move.w  d0,(a0)
        SLOT    6
        lea     loops,a1
        bsr     setslot
        move.w  (a0),d0
        or.w    #$0800,d0
        move.w  d0,(a0)
        SLOT    7
        lea     tone,a1
        bsr     setslot
        move.w  #$7A00,$10(a0)          ; OCT -1, FNS H'200
        move.w  (a0),d0
        or.w    #$0800,d0
        move.w  d0,(a0)
        SLOT    4
        KEYON
        WAITS   150

        move.w  #PASS,RESULT
idle:   bra     idle

; setslot: a0 = the slot, a1 = 12 words for +00 to +16 (KB, KYONEX 0)
setslot:
        move.l  a0,a2
        moveq   #11,d1
.s:     move.w  (a1)+,(a2)+
        dbra    d1,.s
        rts

exc:    move.w  #EXC,RESULT
        bra     *

;--- slot settings: +00 +02 +04 +06 +08 +0A +0C +0E +10 +12 +14 +16 --------------------
; tone: 16-bit sawtooth at W16, normal loop 0-255, OCT 1, AR 1F, RR 1F, DISDL 7
tone:   dc.w    $0021,$0000,$0000,$00FF,$001F,$3C1F,$0000,$0000,$0800,$0000,$0000,$E000
; loops: 8-bit triangle at W8, LSA 32, LEA 96, 1.5x (FNS H'200), AR 1F, RR 1C, pan 04
loops:  dc.w    $0012,$0000,$0020,$0060,$001F,$3C1C,$0000,$0000,$0200,$0000,$0000,$E400
; env: W16 loop, AR 16, D1R 14, DL 08, D2R 10, RR 14, KRS off
env:    dc.w    $0021,$0000,$0000,$00FF,$8516,$3D14,$0000,$0000,$0000,$0000,$0000,$E000
; hold: EGHOLD, AR 18, LPSLNK, LSA 100, D1R 12, DL 04, RR 16
hold:   dc.w    $0021,$0000,$0064,$00FF,$04B8,$7C96,$0000,$0000,$0000,$0000,$0000,$E000
; krs: KRS 2, OCT 2, AR 10, D1R 10, DL 10, RR 12
krs:    dc.w    $0021,$0000,$0000,$00FF,$0410,$0A12,$0000,$0000,$1000,$0000,$0000,$E000
; word +0C for step 4: TL bits 0-7, then H'FF, then SDIR with TL H'80; -1 ends
levels: dc.w    $0001,$0002,$0004,$0008,$0010,$0020,$0040,$0080,$00FF,$0180,$FFFF
