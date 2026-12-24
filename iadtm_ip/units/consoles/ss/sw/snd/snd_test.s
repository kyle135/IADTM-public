; Copyright (c) 2026 It's All Digital to Me
; SPDX-License-Identifier: CERN-OHL-P-2.0
; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; Saturn Gate 7 step 1 (doc/SS_GATE7.md): the sound CPU's own test. The master SH-2
; (sw/cpu/snd.S) copies this program to sound RAM at H'000000 and lets the 68000 go
; with SNDON. Manual 1.1, table 1.1: the 68000 sees sound RAM at H'000000-H'07FFFF and
; the SCSP's registers at H'100000-H'100EE3.
;
;   1. RUNS + 1 (the SH-2 checks that SNDOFF and SNDON start it again from reset)
;   2. sound RAM words: 16 words written, then read back
;   3. sound RAM bytes: two bytes written, read back as a word and as bytes
;   4. sound RAM longwords, read back as words, and a word near the top (H'07E000)
;   5. the registers: a DSP coefficient word (COEF 1, H'100702), its two bytes
;      (COEF 2, H'100704), a longword over MADRS 0-1 (H'100780); slot 0's SA (H'100002)
;   6. ECHO_OUT = ECHO_IN xor H'FFFF (a word the SH-2 wrote before SNDON)
;   7. RESULT = H'600D, then wait in a loop.
; A failed check sets RESULT = H'BAD0 + its number; any exception H'BAE0 + the vector
; (up to 15, else H'BAEF). Registers written only where they have no effect before a
; key-on: the DSP's coefficients and addresses, and a slot's start address.
;---------------------------------------------------------------------------------------

SHARED          equ     $07FF00         ; the words the SH-2 reads (H'05A7FF00 there)
RUNS            equ     SHARED+$00      ; W: starts from reset
RESULT          equ     SHARED+$02      ; W: 0 running, H'600D passed, H'BADx failed
ECHO_IN         equ     SHARED+$04      ; W: from the SH-2
ECHO_OUT        equ     SHARED+$06      ; W: ECHO_IN xor H'FFFF
STEP            equ     SHARED+$08      ; W: the check running
STACK_TOP       equ     $07F000

WORDS           equ     $010000         ; step 2
BYTES           equ     $010100         ; step 3
LONGS           equ     $010200         ; step 4
TOPWORD         equ     $07E000

REGS            equ     $100000
SLOT0_SA        equ     REGS+$002
COEF1           equ     REGS+$702
COEF2           equ     REGS+$704
MADRS0          equ     REGS+$780

PASS            equ     $600D
FAIL            equ     $BAD0
EXC             equ     $BAE0

;--- vectors ---------------------------------------------------------------------------
        org     0
        dc.l    STACK_TOP               ; 0: reset SSP
        dc.l    start                   ; 1: reset PC
        dc.l    exc2, exc3, exc4, exc5, exc6, exc7, exc8, exc9
        dc.l    exc10, exc11, exc12, exc13, exc14, exc15
        rept    256-16
        dc.l    exc_other
        endr

;--- the test --------------------------------------------------------------------------
start:
        move.w  #$2700,sr
        addq.w  #1,RUNS                         ; 1

        move.w  #2,STEP                         ; 2: words
        lea     WORDS,a0
        move.w  #$1234,d0
        moveq   #15,d1
.ww:    move.w  d0,(a0)+
        add.w   #$1111,d0
        dbra    d1,.ww
        lea     WORDS,a0
        move.w  #$1234,d0
        moveq   #15,d1
.rw:    cmp.w   (a0)+,d0
        bne     failed
        add.w   #$1111,d0
        dbra    d1,.rw

        move.w  #3,STEP                         ; 3: bytes
        move.w  #$0000,BYTES
        move.b  #$A5,BYTES
        move.b  #$5A,BYTES+1
        cmp.w   #$A55A,BYTES
        bne     failed
        move.b  #$C3,BYTES+1                    ; the even byte must stay
        cmp.w   #$A5C3,BYTES
        bne     failed
        cmp.b   #$A5,BYTES
        bne     failed
        cmp.b   #$C3,BYTES+1
        bne     failed

        move.w  #4,STEP                         ; 4: longwords, the top
        move.l  #$DEADBEEF,LONGS
        move.l  #$01234567,LONGS+4
        cmp.w   #$DEAD,LONGS
        bne     failed
        cmp.w   #$BEEF,LONGS+2
        bne     failed
        cmp.l   #$01234567,LONGS+4
        bne     failed
        move.w  #$7E7E,TOPWORD
        cmp.w   #$7E7E,TOPWORD
        bne     failed

        move.w  #5,STEP                         ; 5: the registers
        move.w  #$1230,COEF1
        move.w  #$0000,COEF2
        move.b  #$4C,COEF2
        move.b  #$D8,COEF2+1
        move.l  #$0ABC0DEF,MADRS0
        move.w  #$4321,SLOT0_SA
        cmp.w   #$1230,COEF1
        bne     failed
        cmp.w   #$4CD8,COEF2
        bne     failed
        cmp.b   #$D8,COEF2+1
        bne     failed
        cmp.l   #$0ABC0DEF,MADRS0
        bne     failed
        cmp.w   #$4321,SLOT0_SA
        bne     failed

        move.w  #6,STEP                         ; 6: the SH-2's word
        move.w  ECHO_IN,d0
        eor.w   #$FFFF,d0
        move.w  d0,ECHO_OUT

        move.w  #7,STEP                         ; 7: done
        move.w  #PASS,RESULT
idle:   addq.l  #1,d7                           ; the bench sees the PC here
        bra     idle

failed: move.w  STEP,d0
        add.w   #FAIL,d0
        move.w  d0,RESULT
        bra     *

exc2:   moveq   #2,d0
        bra     exc
exc3:   moveq   #3,d0
        bra     exc
exc4:   moveq   #4,d0
        bra     exc
exc5:   moveq   #5,d0
        bra     exc
exc6:   moveq   #6,d0
        bra     exc
exc7:   moveq   #7,d0
        bra     exc
exc8:   moveq   #8,d0
        bra     exc
exc9:   moveq   #9,d0
        bra     exc
exc10:  moveq   #10,d0
        bra     exc
exc11:  moveq   #11,d0
        bra     exc
exc12:  moveq   #12,d0
        bra     exc
exc13:  moveq   #13,d0
        bra     exc
exc14:  moveq   #14,d0
        bra     exc
exc15:  moveq   #15,d0
        bra     exc
exc_other:
        moveq   #15,d0
exc:    add.w   #EXC,d0
        move.w  d0,RESULT
        bra     *
