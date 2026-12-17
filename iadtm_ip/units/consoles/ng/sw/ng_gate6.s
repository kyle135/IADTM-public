; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; Neo Geo Gate 6 system ROM test (self-written; see ../README.md): sprites over the
; backdrop and under the fix layer. Built with mot_68000's vasm into a 128 KiB system ROM
; image and run by hvl/ng_gate6_tb.sv, which draws every active pixel with its own
; reference and compares the palette index ng_vout picks. Every value comes from a
; 16-bit xorshift (shifts 7, 9, 8) seeded with $ACE1. The bench port sits in unmapped
; space:
;
;   BENCH_TEST  $FFFFF0  W  the test now running: 1 load, 2 frames with auto-animation
;                           running, 3 frames with it stopped, 4 done
;   BENCH_FAIL  $FFFFF4  W  a check failed: the test id ($EE: an unexpected exception)
;
; Test 1 loads SCB1 of sprites 0-127 (all 32 tiles), SCB2-SCB4 of sprites 0-127 (sizes
; 0-15 mostly, every 16th sprite 0-63; sticky at random), and a band of fix tiles in
; map rows 6-9, columns 5-30 (tiles $100 and up; the bench's S ROM is blank below
; $100). Sprites 128-380 stay at size 0. The palette is left as it is: the bench
; compares palette indices, not colors. Tests 2 and 3
; each wait for four frame starts without touching the video, so the bench sees at least
; one whole frame of each.
;
; Registers: D7 = current test id, D5 = xorshift state.
;---------------------------------------------------------------------------------------

SROM            equ     $C00000
PAL             equ     $400000
REG_DIPSW       equ     $300001
REG_VRAMADDR    equ     $3C0000
REG_VRAMRW      equ     $3C0002
REG_VRAMMOD     equ     $3C0004
REG_LSPCMODE    equ     $3C0006
REG_IRQACK      equ     $3C000C
BENCH_TEST      equ     $FFFFF0
BENCH_FAIL      equ     $FFFFF4
STACK_TOP       equ     $00110000
PASS_PC         equ     SROM+$100
FAIL_PC         equ     SROM+$180
SCB1            equ     $0000
SCB2            equ     $8000
SCB3            equ     $8200
SCB4            equ     $8400
FIX_MAP         equ     $7000
SPRITES         equ     128
LINE_FIRST      equ     $0F8
TIMEOUT         equ     200000

TEST    macro   ; id
        moveq   #\1,d7
        move.w  d7,(BENCH_TEST).l
        endm

;--- vectors (seen at $000000-$00007F while the BIOS vectors are mapped) -------------------
        org     SROM
        dc.l    STACK_TOP
        dc.l    start
        rept    30
        dc.l    exception
        endr

        org     PASS_PC
pass:   bra.s   pass

        org     FAIL_PC
failed: move.w  d7,(BENCH_FAIL).l
.hang:  bra.s   .hang
exception:
        move.w  #$EE,(BENCH_FAIL).l
.hang:  bra.s   .hang

; The next xorshift value in D5 (and D0), inline. Kicks the watchdog.
RAND    macro
        move.w  d5,d0
        lsl.w   #7,d0
        eor.w   d0,d5
        move.w  d5,d0
        lsr.w   #8,d0
        lsr.w   #1,d0
        eor.w   d0,d5
        move.w  d5,d0
        lsl.w   #8,d0
        eor.w   d0,d5
        move.w  d5,d0
        move.b  d0,(REG_DIPSW).l
        endm

rand:   move.w  d5,d0
        lsl.w   #7,d0
        eor.w   d0,d5
        move.w  d5,d0
        lsr.w   #8,d0
        lsr.w   #1,d0
        eor.w   d0,d5
        move.w  d5,d0
        lsl.w   #8,d0
        eor.w   d0,d5
        move.w  d5,d0
        move.b  d0,(REG_DIPSW).l
        rts

; Wait for two frame starts (line $F8 entered twice), kicking the watchdog.
two_frames:
        moveq   #1,d2
.frame: move.l  #TIMEOUT,d0
.out:   move.b  d0,(REG_DIPSW).l        ; leave line $F8 first
        move.w  (REG_LSPCMODE).l,d1
        lsr.w   #7,d1
        cmp.w   #LINE_FIRST,d1
        bne.s   .in
        subq.l  #1,d0
        bne.s   .out
        bra.w   failed
.in:    move.b  d0,(REG_DIPSW).l
        move.w  (REG_LSPCMODE).l,d1
        lsr.w   #7,d1
        cmp.w   #LINE_FIRST,d1
        beq.s   .next
        subq.l  #1,d0
        bne.s   .in
        bra.w   failed
.next:  dbra    d2,.frame
        rts

;--- tests ------------------------------------------------------------------------------
        org     SROM+$400
start:
        move.w  #$2700,sr
        move.w  #7,(REG_IRQACK).l
        move.w  #$ACE1,d5

;--- 1: palette, sprites and fix band ---------------------------------------------------
        TEST    1
        move.w  #1,(REG_VRAMMOD).l
        move.w  #SCB1,(REG_VRAMADDR).l  ; SCB1: 64 words a sprite
        move.w  #SPRITES*64-1,d3
.scb1:  RAND
        move.w  d0,(REG_VRAMRW).l
        dbra    d3,.scb1

        move.w  #SCB2,(REG_VRAMADDR).l  ; SCB2: any shrink
        move.w  #SPRITES-1,d3
.scb2:  bsr.w   rand
        move.w  d0,(REG_VRAMRW).l
        dbra    d3,.scb2

        move.w  #SCB3,(REG_VRAMADDR).l  ; SCB3: Y and sticky at random; size 0-15, or
        move.w  #SPRITES-1,d3           ; 0-63 for every 16th sprite
.scb3:  bsr.w   rand
        move.w  d3,d1
        and.w   #$0F,d1
        bne.s   .small
        and.w   #$FF7F,d0
        bra.s   .put3
.small: and.w   #$FF4F,d0
.put3:  move.w  d0,(REG_VRAMRW).l
        dbra    d3,.scb3

        move.w  #SCB4,(REG_VRAMADDR).l  ; SCB4: any X
        move.w  #SPRITES-1,d3
.scb4:  bsr.w   rand
        move.w  d0,(REG_VRAMRW).l
        dbra    d3,.scb4

        move.w  #FIX_MAP,(REG_VRAMADDR).l ; fix map by columns: the band, else tile 0
        moveq   #0,d4                   ; column
.col:   moveq   #0,d3                   ; row
.row:   moveq   #0,d0
        cmp.w   #5,d4
        blt.s   .putf
        cmp.w   #30,d4
        bgt.s   .putf
        cmp.w   #6,d3
        blt.s   .putf
        cmp.w   #9,d3
        bgt.s   .putf
        bsr.w   rand
        or.w    #$0100,d0
.putf:  move.w  d0,(REG_VRAMRW).l
        addq.w  #1,d3
        cmp.w   #32,d3
        bne.s   .row
        addq.w  #1,d4
        cmp.w   #40,d4
        bne.s   .col

;--- 2: frames with auto-animation running (speed 0: a step every frame) ----------------
        TEST    2
        bsr.w   two_frames
        bsr.w   two_frames

;--- 3: frames with auto-animation stopped -----------------------------------------------
        move.w  #$0008,(REG_LSPCMODE).l
        TEST    3
        bsr.w   two_frames
        bsr.w   two_frames

;--- done -------------------------------------------------------------------------------
        TEST    4
        jmp     (pass).l

        org     SROM+$1FFFC
        dc.w    $E0D1,$E0D2
