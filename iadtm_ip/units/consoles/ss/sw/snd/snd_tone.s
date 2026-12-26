;---------------------------------------------------------------------------------------
;  Copyright (c) 2026 It's All Digital to Me
;  SPDX-License-Identifier: CERN-OHL-P-2.0
;  Author: Kyle D. Gilsdorf
;  File:   snd_tone.s
;
; Saturn Gate 7 step 6 (doc/SS_GATE7.md): test tones to listen to on the ZedBoard, played
; by the 68000 from sound RAM (sw/cpu/snd_pcm.S starts it; the board's `make program
; SS_TEST=tone`). RESULT = H'600D at once (so the SH-2 reports success), then forever:
;
;   1. A C major scale, C4 to C5, on slot 0 in the middle: each note 0.34 s, then 0.07 s
;      of silence.
;   2. A4 (440 Hz) for a second each: in the middle, then DIPAN H'0F (by our reading of
;      the manual: the left side muted, so the right only), then DIPAN H'1F (the left
;      only).
;   3. The chord C4 E4 G4 C5 on slots 0-3, 2 s, a step quieter (DISDL 5).
;   4. A second of silence; STEP counts the rounds.
;
; The sound: a 16-bit triangle of 64 samples (a soft tone, few overtones) at W, a normal
; loop over all of it; the pitch is 44100 / 64 x 2^OCT x (1 + FNS / 1024) Hz (the notes
; below within 0.1 Hz of equal temperament from A4 = 440 Hz). The envelope starts at
; once (AR H'1F), holds (D1R 0, D2R 0) and fades on key off (RR H'14).
;---------------------------------------------------------------------------------------

SHARED          equ     $07FF00
RUNS            equ     SHARED+$00
RESULT          equ     SHARED+$02
STEP            equ     SHARED+$08
STACK_TOP       equ     $07F000

W               equ     $010000         ; 64 samples, 16-bit triangle

REGS            equ     $100000
COMMON          equ     REGS+$400       ; M4, DB, MVOL
SCIEB           equ     REGS+$41E
SCIPD           equ     REGS+$420
SCIRE           equ     REGS+$422

PASS            equ     $600D
EXC             equ     $BAE0

; OCT / FNS words (+10)
C4              equ     $7213
D4              equ     $72D2
E4              equ     $73A7
F4              equ     $780E
G4              equ     $788D
A4              equ     $791C
B4              equ     $79BC
C5              equ     $7A13

; WAITS n: n sample ticks (SCIPD bit 10, polled), n up to 65536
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
        move.w  #PASS,RESULT

        ; the triangle: -24576 up to 24576 in 32 steps of 1536, then down again
        lea     W,a1
        move.w  #-24576,d0
        moveq   #31,d1
.up:    move.w  d0,(a1)+
        add.w   #1536,d0
        dbra    d1,.up
        moveq   #31,d1
.dn:    move.w  d0,(a1)+
        sub.w   #1536,d0
        dbra    d1,.dn

        ; all 32 slots quiet: H'000-H'3FF all 0 (DISDL 0, no KYONEX)
        lea     REGS,a0
        move.w  #512-1,d1
.clr:   clr.w   (a0)+
        dbra    d1,.clr

        ; slots 0-3: the tone
        moveq   #3,d2
        lea     REGS,a0
.set:   lea     tone,a1
        bsr     setslot
        lea     $20(a0),a0
        dbra    d2,.set

round:
        addq.w  #1,STEP

        ;--- 1. the scale ---------------------------------------------------------------
        SLOT    0
        lea     scale,a3
.note:  move.w  (a3)+,d1
        beq.s   .pan
        move.w  d1,$10(a0)
        KEYON
        WAITS   15000
        KEYOFF
        WAITS   3000
        bra.s   .note

        ;--- 2. A4: middle, right, left -------------------------------------------------
.pan:   move.w  #A4,$10(a0)
        lea     pans,a3
.p:     move.w  (a3)+,d1
        bmi.s   .chord
        move.w  d1,$16(a0)
        KEYON
        WAITS   44100
        KEYOFF
        WAITS   4410
        bra.s   .p

        ;--- 3. the chord ---------------------------------------------------------------
.chord: move.w  #$C000,$16(a0)          ; slot 0 back in the middle
        lea     chord,a3
        moveq   #3,d2
.c:     move.w  (a3)+,$10(a0)
        move.w  #$A000,$16(a0)          ; DISDL 5, the middle
        KEYON
        lea     $20(a0),a0
        dbra    d2,.c
        WAITS   44100
        WAITS   44100
        SLOT    0
        moveq   #3,d2
.off:   KEYOFF
        move.w  #$C000,$16(a0)
        lea     $20(a0),a0
        dbra    d2,.off

        ;--- 4. silence -----------------------------------------------------------------
        WAITS   44100
        bra     round

setslot:
        move.l  a0,a2
        moveq   #11,d1
.s:     move.w  (a1)+,(a2)+
        dbra    d1,.s
        rts

exc:    move.w  #EXC,RESULT
        bra     *

;--- tables ----------------------------------------------------------------------------
scale:  dc.w    C4,D4,E4,F4,G4,A4,B4,C5,0
chord:  dc.w    C4,E4,G4,C5
; word +16: DISDL 6 with DIPAN 00 (the middle), 0F, 1F; -1 ends
pans:   dc.w    $C000,$CF00,$DF00,$FFFF
; slot settings +00 ... +16: 16-bit at W, normal loop 0-64, AR 1F, D1R 0, D2R 0, KRS off,
; RR 14, A4, DISDL 6 in the middle
tone:   dc.w    $0021,$0000,$0000,$0040,$001F,$3C14,$0000,$0000,A4,$0000,$0000,$C000
