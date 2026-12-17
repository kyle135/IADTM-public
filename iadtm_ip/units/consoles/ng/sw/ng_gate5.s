; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; Neo Geo Gate 5 system ROM test (self-written; see ../README.md): a text screen on the
; fix layer. Built with mot_68000's vasm into a 128 KiB system ROM image and run by
; hvl/ng_gate5_tb.sv. The palette, backdrop and fix map come from
; sw/out/ng_gate5_data.inc, which sw/ng_gate5_gen.py generates together with the S ROM
; image and the two pictures the bench expects. The bench port sits in unmapped space:
;
;   BENCH_TEST  $FFFFF0  W  the test now running: 1 load, 2 capture the next frame,
;                           3 capture the next frame with REG_SHADOW set, 4 done
;   BENCH_FAIL  $FFFFF4  W  a check failed: the test id ($EE: an unexpected exception)
;
; In tests 2 and 3 the program waits for two frame starts without touching the video, so
; the frame the bench captures (the first to start after the test begins) is whole.
;
; Registers: D7 = current test id.
;---------------------------------------------------------------------------------------

SROM            equ     $C00000
PAL             equ     $400000
REG_DIPSW       equ     $300001
REG_NOSHADOW    equ     $3A0001
REG_SHADOW      equ     $3A0011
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
FIX_MAP         equ     $7000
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

;--- 1: palette, backdrop and fix map ---------------------------------------------------
        TEST    1
        lea     (pal_table).l,a0        ; palettes 0-15 of bank 1 (the reset bank)
        lea     (PAL).l,a1
        move.w  #255,d0
.pal:   move.w  (a0)+,(a1)+
        dbra    d0,.pal
        move.w  #BACKDROP,(PAL+$1FFE).l
        move.w  #1,(REG_VRAMMOD).l
        move.w  #FIX_MAP,(REG_VRAMADDR).l
        lea     (map_table).l,a0
        move.w  #40*32-1,d0
.map:   move.w  (a0)+,(REG_VRAMRW).l
        dbra    d0,.map
        lea     (map_table).l,a0        ; read the map back
        move.w  #FIX_MAP,d3
        move.w  #40*32-1,d0
.chk:   move.w  d3,(REG_VRAMADDR).l
        move.w  (a0)+,d1
        cmp.w   (REG_VRAMRW).l,d1
        bne.w   failed
        addq.w  #1,d3
        dbra    d0,.chk
        move.w  #$7500,(REG_VRAMADDR).l ; words just past the map are not drawn
        move.w  #$0FFF,(REG_VRAMRW).l
        move.w  #$6FFF,(REG_VRAMADDR).l
        move.w  #$0FFF,(REG_VRAMRW).l

;--- 2: the bench captures a frame ------------------------------------------------------
        TEST    2
        bsr.w   two_frames

;--- 3: the same with REG_SHADOW --------------------------------------------------------
        move.b  #0,(REG_SHADOW).l
        TEST    3
        bsr.w   two_frames
        move.b  #0,(REG_NOSHADOW).l

;--- done -------------------------------------------------------------------------------
        TEST    4
        jmp     (pass).l

        even
        include "sw/out/ng_gate5_data.inc"

        org     SROM+$1FFFC
        dc.w    $E0D1,$E0D2
