;---------------------------------------------------------------------------------------
;  Copyright (c) 2026 It's All Digital to Me
;  SPDX-License-Identifier: CERN-OHL-P-2.0
;  Author: Kyle D. Gilsdorf
;  File:   snd_pcm.s
;
; Saturn Gate 7 steps 3 and 4 (doc/SS_GATE7.md): the slots and the direct mix, played by the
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
;   6. The LFO: slot 8, ALFO's four waveforms at ALFOS 7, ALFOS 1-6, PLFO's four at
;      PLFOS 7, PLFOS 1-6, LFORE, both at once.
;   7. Noise: slot 9, SSCTL 1 alone and with SBCTL, SSCTL 2 with SBCTL 1, LFORE.
;   8. FM: slot 10 a modulator (no direct output); 11 its carrier at MDL 5-F, the latest
;      generation, the past one and both; 12 self-feedback; 13 and 14 carriers of 10 at
;      MDXSL 3D / 3C (the stack words not yet written); 13 in a reverse loop; 15 a
;      carrier of slot 20 (a later slot); 16 an 8-bit carrier of a noise modulator,
;      reading before SA.
;   9. The sound stack: slots 4-7 left playing with 10-16, slot 5 with STWINH.
;  10. The DSP (step 5; the bench's DSP on): every slot released, then slots 0-2 into
;      MIXS 0 and 1 (ISEL, IMXL 7, 5, 3), EFSDL / EFPAN for EFREG 0-5 and EXTS 0-1;
;      the programs of sw/tools/scsp_dsp_prog.py in our layout: the echo (RBL 3,
;      then 0), three random ones (RBL 1, 2, 3), then the zero program and TEMP, MEMS
;      and EFREG written by the 68000 and read back (RESULT = H'BAD5 if they differ).
; Then RESULT = H'600D. Shared words as in snd_irq.s.
;---------------------------------------------------------------------------------------

SHARED          equ     $07FF00
RUNS            equ     SHARED+$00
RESULT          equ     SHARED+$02
STEP            equ     SHARED+$08
STACK_TOP       equ     $07F000

W16             equ     $010000         ; 256 samples, 16-bit sawtooth
W8              equ     $020000         ; 128 samples, 8-bit triangle
W3              equ     $030000         ; 768 samples, three of W16 (FM carriers)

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

        lea     W3,a1                   ; W16 three times
        moveq   #2,d2
.w3o:   lea     W16,a2
        move.w  #255,d1
.w3:    move.w  (a2)+,(a1)+
        dbra    d1,.w3
        dbra    d2,.w3o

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

        ;--- 6. the LFO -----------------------------------------------------------------
        move.w  #6,STEP
        SLOT    8
        lea     tone,a1
        bsr     setslot
        KEYON
        moveq   #0,d2                   ; ALFOWS 0-3, ALFOS 7, LFOF 1C
.alw:   move.w  d2,d0
        lsl.w   #3,d0
        or.w    #$7007,d0
        move.w  d0,$12(a0)
        WAITS   300
        addq.w  #1,d2
        cmp.w   #4,d2
        bne     .alw
        moveq   #1,d2                   ; ALFOS 1-6, triangle, LFOF 1F
.als:   move.w  d2,d0
        or.w    #$7C10,d0
        move.w  d0,$12(a0)
        WAITS   64
        addq.w  #1,d2
        cmp.w   #7,d2
        bne     .als
        moveq   #0,d2                   ; PLFOWS 0-3, PLFOS 7, LFOF 1E
.plw:   move.w  d2,d0
        lsl.w   #8,d0
        or.w    #$78E0,d0
        move.w  d0,$12(a0)
        WAITS   300
        addq.w  #1,d2
        cmp.w   #4,d2
        bne     .plw
        moveq   #1,d2                   ; PLFOS 1-6, saw, LFOF 1D
.pls:   move.w  d2,d0
        lsl.w   #5,d0
        or.w    #$7400,d0
        move.w  d0,$12(a0)
        WAITS   64
        addq.w  #1,d2
        cmp.w   #7,d2
        bne     .pls
        move.w  #$F8EF,$12(a0)          ; LFORE with PLFOS 7, ALFOS 7
        WAITS   40
        move.w  #$6AF2,$12(a0)          ; LFOF 1A: PLFO triangle 7, ALFO triangle 2
        WAITS   300
        move.w  #$0000,$12(a0)
        KEYOFF
        WAITS   50

        ;--- 7. noise -------------------------------------------------------------------
        move.w  #7,STEP
        SLOT    9
        lea     tone,a1
        bsr     setslot
        move.w  #$00A1,(a0)             ; SSCTL 1
        KEYON
        WAITS   200
        move.w  #$04A1,(a0)             ; SBCTL 2
        WAITS   50
        move.w  #$02A1,(a0)             ; SBCTL 1
        WAITS   50
        move.w  #$8000,$12(a0)          ; LFORE: no effect on the noise
        WAITS   50
        move.w  #$0321,(a0)             ; SSCTL 2, SBCTL 1: a constant
        WAITS   50
        move.w  #$0021,(a0)             ; the tone again, ALFO and PLFO noise
        move.w  #$73FF,$12(a0)
        WAITS   100
        move.w  #$0000,$12(a0)
        KEYOFF
        WAITS   50

        ;--- 8. FM ----------------------------------------------------------------------
        move.w  #8,STEP
        SLOT    10                      ; the modulator: triangle, no direct output
        lea     loops,a1
        bsr     setslot
        move.w  #$0032,(a0)             ; normal loop
        move.w  #$0000,$16(a0)
        move.w  #$0400,$10(a0)          ; FNS H'400 (2x)
        SLOT    11                      ; its carrier: X and Y the latest (1F)
        lea     carr,a1
        bsr     setslot
        move.w  #$57DF,$0E(a0)          ; MDL 5
        SLOT    10
        KEYON
        WAITS   20
        SLOT    11
        KEYON
        moveq   #5,d2                   ; MDL 5-F
.mdl:   move.w  d2,d0
        moveq   #12,d1
        lsl.w   d1,d0
        or.w    #$07DF,d0
        move.w  d0,$0E(a0)
        WAITS   80
        addq.w  #1,d2
        cmp.w   #16,d2
        bne     .mdl
        move.w  #$9FFF,$0E(a0)          ; MDL 9, the past generation (3F) twice
        WAITS   80
        move.w  #$97FF,$0E(a0)          ; X latest, Y past
        WAITS   80
        move.w  #$47DF,$0E(a0)          ; MDL 4: none
        WAITS   40
        move.w  #$A7DF,$0E(a0)
        SLOT    12                      ; self-feedback: X latest (20), Y past (00)
        lea     carr,a1
        bsr     setslot
        move.w  #$8800,$0E(a0)
        move.w  #$EF00,$16(a0)          ; pan right
        KEYON
        WAITS   200
        SLOT    13                      ; carrier of 10, latest and past (1D, 3D)
        lea     carr,a1
        bsr     setslot
        move.w  #$A77D,$0E(a0)
        move.w  #$0043,(a0)             ; reverse loop
        move.w  #$E400,$16(a0)
        KEYON
        WAITS   200
        SLOT    14                      ; carrier of 10, the past only (3C, 3C)
        lea     carr,a1
        bsr     setslot
        move.w  #$BF3C,$0E(a0)
        move.w  #$0063,(a0)             ; alternating loop
        move.w  #$E800,$16(a0)
        KEYON
        WAITS   200
        SLOT    20                      ; a later modulator: the tone, no direct output
        lea     tone,a1
        bsr     setslot
        move.w  #$0000,$16(a0)
        move.w  #$1100,$10(a0)          ; OCT 2
        KEYON
        SLOT    15                      ; its carrier (J = 5: 25 latest, 05 past)
        lea     carr,a1
        bsr     setslot
        move.w  #$A945,$0E(a0)
        move.w  #$F400,$16(a0)
        KEYON
        WAITS   200
        SLOT    17                      ; a noise modulator, no direct output
        lea     tone,a1
        bsr     setslot
        move.w  #$00A1,(a0)
        move.w  #$0000,$16(a0)
        KEYON
        SLOT    16                      ; 8-bit carrier of 17 (J = 1: 21, 01), before SA
        lea     loops,a1
        bsr     setslot
        move.w  #$C861,$0E(a0)          ; MDL C: +-4096 samples
        move.w  #$0032,(a0)             ; normal loop
        move.w  #$0000,4(a0)            ; LSA 0
        move.w  #$E000,$16(a0)
        KEYON
        WAITS   200

        ;--- 9. the sound stack ---------------------------------------------------------
        move.w  #9,STEP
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

        ;--- 10. the DSP ----------------------------------------------------------------
        move.w  #10,STEP
        lea     REGS,a0                 ; every slot: KB 0, RR 1F, then KYONEX
        moveq   #31,d1
.rel:   clr.w   (a0)
        move.w  #$001F,$0A(a0)
        lea     $20(a0),a0
        dbra    d1,.rel
        move.w  #$1000,REGS
        WAITS   60
        lea     REGS,a0                 ; then all registers 0
        move.w  #512-1,d1
.clr2:  clr.w   (a0)+
        dbra    d1,.clr2
        move.w  #$01A0,REGS+$402        ; RBL 3 (64K words), RBP H'20 (H'40000)
        move.w  #$0098,REGS+3*$20+$16   ; EFREG 3: EFSDL 4, EFPAN 18
        move.w  #$0064,REGS+4*$20+$16   ; EFREG 4: EFSDL 3, EFPAN 04
        move.w  #$0050,REGS+5*$20+$16   ; EFREG 5: EFSDL 2, EFPAN 10
        move.w  #$0065,REGS+16*$20+$16  ; EXTS 0: EFSDL 3, EFPAN 05
        move.w  #$0058,REGS+17*$20+$16  ; EXTS 1: EFSDL 2, EFPAN 18
        SLOT    0                       ; the tone into MIXS 0 at 0 dB, quiet direct
        lea     tone,a1
        bsr     setslot
        move.w  #$0007,$14(a0)
        move.w  #$20E0,$16(a0)          ; DISDL 1; EFREG 0: EFSDL 7, EFPAN 00
        KEYON
        SLOT    1                       ; the triangle into MIXS 1 at -12 dB
        lea     loops,a1
        bsr     setslot
        move.w  #$000D,$14(a0)
        move.w  #$00D1,$16(a0)          ; EFREG 1: EFSDL 6, EFPAN 11
        KEYON
        SLOT    2                       ; the tone an octave down into MIXS 0, -24 dB
        lea     tone,a1
        bsr     setslot
        move.w  #$0100,$10(a0)          ; OCT 0, FNS H'100
        move.w  #$0003,$14(a0)
        move.w  #$00BF,$16(a0)          ; EFREG 2: EFSDL 5, EFPAN 1F
        KEYON
        lea     dsp_echo_mpro,a1        ; the echo
        bsr     dspload
        WAITS   700
        move.w  #$000F,REGS+1*$20+$14   ; slot 1 at 0 dB
        move.w  #$0020,REGS+$402        ; RBL 0 (8K words)
        WAITS   200
        lea     dsp_rnd1_mpro,a1        ; random programs
        bsr     dspload
        move.w  #$00A0,REGS+$402        ; RBL 1
        WAITS   200
        lea     dsp_rnd2_mpro,a1
        bsr     dspload
        move.w  #$0120,REGS+$402        ; RBL 2
        WAITS   200
        lea     dsp_rnd3_mpro,a1
        bsr     dspload
        move.w  #$01A0,REGS+$402        ; RBL 3
        WAITS   200
        lea     dsp_zero_mpro,a1        ; nothing runs; the 68000 writes the buffers
        bsr     dspload
        WAITS   2
        lea     REGS+$C00,a2            ; TEMP 0-127, MEMS 0-31: bits 7-0 = i, 23-8 =
        moveq   #0,d1                   ; i ^ H'5AA5
.tw:    move.w  d1,(a2)+
        move.w  d1,d0
        eor.w   #$5AA5,d0
        move.w  d0,(a2)+
        addq.w  #1,d1
        cmp.w   #128+32,d1
        bne.s   .tw
        lea     REGS+$EC0,a2            ; EFREG 0-15: H'1357 x (i + 1)
        moveq   #15,d1
        move.w  #$1357,d0
.ew:    move.w  d0,(a2)+
        add.w   #$1357,d0
        dbra    d1,.ew
        WAITS   2                       ; (they take effect at the next sample)
        lea     REGS+$C00,a2            ; read back
        moveq   #0,d1
.tr:    move.w  (a2)+,d0
        move.w  d1,d2
        and.w   #$00FF,d2
        cmp.w   d2,d0
        bne     dspbad
        move.w  (a2)+,d0
        move.w  d1,d2
        eor.w   #$5AA5,d2
        cmp.w   d2,d0
        bne     dspbad
        addq.w  #1,d1
        cmp.w   #128+32,d1
        bne.s   .tr
        lea     REGS+$EC0,a2
        moveq   #15,d1
        move.w  #$1357,d2
.er:    move.w  (a2)+,d0
        cmp.w   d2,d0
        bne     dspbad
        add.w   #$1357,d2
        dbra    d1,.er
        WAITS   10

        move.w  #PASS,RESULT
idle:   bra     idle
dspbad: move.w  #$BAD5,RESULT
        bra     *

; dspload: a1 = a program: 512 MPRO words (H'800-H'BFF), then 64 COEF and 32 MADRS
; words (H'700-H'7BF)
dspload:
        lea     REGS+$800,a2
        move.w  #512-1,d1
.p:     move.w  (a1)+,(a2)+
        dbra    d1,.p
        lea     REGS+$700,a2
        move.w  #64+32-1,d1
.c:     move.w  (a1)+,(a2)+
        dbra    d1,.c
        rts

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
; carr: FM carrier, the middle W16 of W3 (data either side), normal loop 0-255, OCT 1
carr:   dc.w    $0023,$0200,$0000,$00FF,$001F,$3C1F,$0000,$0000,$0800,$0000,$0000,$E000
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

;--- the DSP's programs (generated) ---------------------------------------------------
        include "snd_dsp.inc"
