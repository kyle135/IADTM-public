; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; Neo Geo ZedBoard demo (self-written), run as the system ROM (no BIOS needed): ten
; colour bars made of twenty chained sprites (tiles 1-8 of the demo's C ROM, solid
; colours 1-8 of palette 1), moved one pixel a frame, and a tone from the Z80 (see
; ng_zed_demo_z80.s).
;
;   Stick left / right: the bars move left / right (the default is left)
;   Stick up / down:    the bars move up / down while held
;   A / B / C:          the tone is 440 / 554 / 659 Hz
;   D:                  silence
;
; No interrupts: the main loop waits for the frame's first line by polling the LSPC
; line counter, kicks the watchdog, reads player 1, then writes sprite 1's position
; (the other nineteen are chained to it) and, when the choice changes, a sound command.
; Assembled with mot_68000's vasm into a 128 KiB system ROM image.
;
; With STRESS=1 (vasm -DSTRESS=1) it also shows sprites 21-116 at random X over the whole
; height, each of its 15 tiles a random one of the first 65,536 (the cartridge's C ROM
; mask wraps them), all starting on the same line: every 16 lines all 96 slots of the
; line move on to new tiles, which a 64 KB cache cannot hold. make stress_check runs it
; over a random 4 MB C ROM to measure late sprite rows.
;---------------------------------------------------------------------------------------

SROM            equ     $C00000
PAL             equ     $400000
REG_P1CNT       equ     $300000
REG_DIPSW       equ     $300001         ; write: kick the watchdog
REG_SOUND       equ     $320000
REG_VRAMADDR    equ     $3C0000
REG_VRAMRW      equ     $3C0002
REG_VRAMMOD     equ     $3C0004
REG_LSPCMODE    equ     $3C0006
REG_IRQACK      equ     $3C000C
STACK_TOP       equ     $0010F300
SCB2            equ     $8000
SCB3            equ     $8200
SCB4            equ     $8400
FIX_MAP         equ     $7000
LINE_FIRST      equ     $0F8
BARS            equ     20              ; sprites
BAR_Y           equ     $1F0            ; SCB3 Y field: $200 - 16
BAR_SIZE        equ     15              ; tiles (240 lines)
    ifnd STRESS
STRESS          equ     0
    endif

        org     SROM
        dc.l    STACK_TOP
        dc.l    start
        rept    62
        dc.l    exception
        endr

        org     SROM+$400
start:  move.w  #$2700,sr
        lea     STACK_TOP,sp
        move.w  #7,(REG_IRQACK).l
        move.w  #1,(REG_VRAMMOD).l

        ; Palette 1, colours 1-8; the backdrop (the last colour of palette 255)
        lea     palette(pc),a0
        lea     PAL+32,a1
        moveq   #16-1,d0
.pal:   move.w  (a0)+,(a1)+
        dbra    d0,.pal
        move.w  #$0003,PAL+$1FFE

        ; Fix map: tile 0 everywhere (blank in the demo's S ROM)
        move.w  #FIX_MAP,(REG_VRAMADDR).l
        move.w  #40*32-1,d0
.fix:   move.w  #$0000,(REG_VRAMRW).l
        move.b  d0,(REG_DIPSW).l
        dbra    d0,.fix

        ; SCB1 of sprites 1-20: 32 entries of tile 1 + ((s - 1) / 2) mod 8, palette 1
        move.w  #64,(REG_VRAMADDR).l    ; sprite 1
        moveq   #0,d1                   ; s - 1
.spr:   move.w  d1,d2
        lsr.w   #1,d2
        and.w   #7,d2
        addq.w  #1,d2
        moveq   #32-1,d0
.ent:   move.w  d2,(REG_VRAMRW).l
        move.w  #$0100,(REG_VRAMRW).l
        dbra    d0,.ent
        move.b  d0,(REG_DIPSW).l
        addq.w  #1,d1
        cmp.w   #BARS,d1
        bne.s   .spr

        ; SCB2: full size; SCB3: sprite 1 at BAR_Y, the rest chained; sprites 21-380 off
        move.w  #SCB2+1,(REG_VRAMADDR).l
        moveq   #BARS-1,d0
.s2:    move.w  #$0FFF,(REG_VRAMRW).l
        dbra    d0,.s2
        move.w  #SCB3,(REG_VRAMADDR).l
        move.w  #0,(REG_VRAMRW).l       ; sprite 0 off
        move.w  #(BAR_Y<<7)|BAR_SIZE,(REG_VRAMRW).l
        moveq   #BARS-2,d0
.s3:    move.w  #$0040,(REG_VRAMRW).l   ; sticky
        dbra    d0,.s3
        move.w  #380-BARS-1,d0
.s3off: move.w  #0,(REG_VRAMRW).l
        dbra    d0,.s3off

    ifne STRESS
        ; Sprites 21-116: random tiles and X, the bars' Y and size
        move.w  #$ACE1,d3               ; xorshift state
        move.w  #21*64,(REG_VRAMADDR).l
        move.w  #96*32-1,d2
.st1:   bsr.w   rand
        move.w  d0,(REG_VRAMRW).l       ; tile
        move.w  #$0100,(REG_VRAMRW).l   ; palette 1
        dbra    d2,.st1
        move.w  #SCB2+21,(REG_VRAMADDR).l
        moveq   #96-1,d2
.st2:   move.w  #$0FFF,(REG_VRAMRW).l
        dbra    d2,.st2
        move.w  #SCB3+21,(REG_VRAMADDR).l
        moveq   #96-1,d2
.st3:   move.w  #(BAR_Y<<7)|BAR_SIZE,(REG_VRAMRW).l
        dbra    d2,.st3
        move.w  #SCB4+21,(REG_VRAMADDR).l
        moveq   #96-1,d2
.st4:   bsr.w   rand
        move.w  d0,(REG_VRAMRW).l       ; X: bits 15-7
        dbra    d2,.st4
    endif

        moveq   #0,d5                   ; X
        move.w  #BAR_Y,d6               ; Y field
        moveq   #-1,d7                  ; X step
        moveq   #0,d4                   ; Last sound command

;--- main loop --------------------------------------------------------------------------
frame:  ; Wait for the frame's first line: leave it, then reach it
.out:   move.b  d0,(REG_DIPSW).l
        move.w  (REG_LSPCMODE).l,d1
        lsr.w   #7,d1
        cmp.w   #LINE_FIRST,d1
        beq.s   .out
.in:    move.b  d0,(REG_DIPSW).l
        move.w  (REG_LSPCMODE).l,d1
        lsr.w   #7,d1
        cmp.w   #LINE_FIRST,d1
        bne.s   .in

        move.b  (REG_P1CNT).l,d1        ; 0 = pressed: D C B A right left down up
        not.b   d1
        btst    #2,d1
        beq.s   .nl
        moveq   #-1,d7
.nl:    btst    #3,d1
        beq.s   .nr
        moveq   #1,d7
.nr:    add.w   d7,d5
        btst    #0,d1
        beq.s   .nu
        addq.w  #1,d6                   ; A larger Y field is higher on the screen
.nu:    btst    #1,d1
        beq.s   .nd
        subq.w  #1,d6
.nd:
        move.w  #SCB4+1,(REG_VRAMADDR).l
        move.w  d5,d0
        lsl.w   #7,d0
        move.w  d0,(REG_VRAMRW).l
        move.w  #SCB3+1,(REG_VRAMADDR).l
        move.w  d6,d0
        lsl.w   #7,d0
        or.w    #BAR_SIZE,d0
        move.w  d0,(REG_VRAMRW).l

        ; Sound: A 1, B 2, C 3, D 4; nothing held keeps the last
        moveq   #1,d0
        btst    #4,d1
        bne.s   .snd
        moveq   #2,d0
        btst    #5,d1
        bne.s   .snd
        moveq   #3,d0
        btst    #6,d1
        bne.s   .snd
        moveq   #4,d0
        btst    #7,d1
        bne.s   .snd
        bra.w   frame
.snd:   cmp.b   d0,d4
        beq.w   frame
        move.b  d0,d4
        move.b  d0,(REG_SOUND).l
        bra.w   frame

; A 16-bit xorshift (7, 9, 8) of d3 into d0; kicks the watchdog
rand:   move.w  d3,d0
        lsl.w   #7,d0
        eor.w   d0,d3
        move.w  d3,d0
        lsr.w   #8,d0
        lsr.w   #1,d0
        eor.w   d0,d3
        move.w  d3,d0
        lsl.w   #8,d0
        eor.w   d0,d3
        move.w  d3,d0
        move.b  d0,(REG_DIPSW).l
        rts

exception:
        move.w  #$0F00,PAL+$1FFE        ; Red backdrop
.hang:  move.b  d0,(REG_DIPSW).l
        bra.s   .hang

; Palette 1: D R0 G0 B0 R4-1 G4-1 B4-1 per colour
palette:
        dc.w    $0000                   ; 0 transparent
        dc.w    $7FFF                   ; 1 white
        dc.w    $6FF0                   ; 2 yellow
        dc.w    $30FF                   ; 3 cyan
        dc.w    $20F0                   ; 4 green
        dc.w    $5F0F                   ; 5 magenta
        dc.w    $4F00                   ; 6 red
        dc.w    $100F                   ; 7 blue
        dc.w    $0888                   ; 8 grey
        dcb.w   7,$0000

        org     SROM+$20000-2
        dc.w    $FFFF
