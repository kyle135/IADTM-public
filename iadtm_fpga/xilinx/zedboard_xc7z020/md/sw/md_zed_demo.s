; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; Mega Drive ZedBoard demo cartridge (self-written): eight colour bars on plane A in H40,
; scrolled one pixel a frame, and a PSG tone, to check the board's picture, sound and pad.
;
;   D-pad Left / Right: the bars scroll left / right (the default is left)
;   D-pad Up / Down:    the bars scroll up / down while held
;   A / B / C:          the tone is 440 / 554 / 659 Hz (A4, C#5, E5) while held
;   Start:              the tone is off while held
;
; No interrupts: the main loop waits for the start of vertical blanking by polling the
; VDP status, reads pad 1 (3-button), then writes the scroll and the PSG. The Z80 stays
; in reset. Assemble with vasm (mot syntax): vasmm68k_mot -Fbin -m68000 -no-opt.
;---------------------------------------------------------------------------------------

VDP_DATA        equ     $C00000
VDP_CTRL        equ     $C00004
PSG             equ     $C00011
PAD_DATA1       equ     $A10003
PAD_CTRL1       equ     $A10009
STACK_TOP       equ     $01000000

VRAM_TILE1      equ     $0020           ; Tile 1 (tiles 1-8: solid colours 1-8)
VRAM_PLANE_A    equ     $C000           ; 64 x 32 cells
VRAM_SPRITES    equ     $F800
VRAM_HSCROLL    equ     $FC00

; Command longwords: VRAM, CRAM and VSRAM writes at an address
VRAM_WR         macro   ; address
        move.l  #$40000000|(((\1)&$3FFF)<<16)|((\1)>>14),(VDP_CTRL).l
        endm

;--- vectors ----------------------------------------------------------------------------
        org     $000000
        dc.l    STACK_TOP               ; 0: reset SSP
        dc.l    start                   ; 1: reset PC
        rept    62
        dc.l    exception               ; 2-63
        endr

;--- header -----------------------------------------------------------------------------
        org     $000100
        dc.b    "SEGA MEGA DRIVE "
        dc.b    "IADTM 2026.DEC  "
        dc.b    "IADTM ZEDBOARD DEMO                             "
        dc.b    "IADTM ZEDBOARD DEMO                             "
        dc.b    "GM 00000000-00"
        dc.w    0                       ; Checksum (not checked)
        dc.b    "J               "
        dc.l    $000000, $001FFF        ; ROM
        dc.l    $FF0000, $FFFFFF        ; RAM
        dc.b    "            "          ; No battery RAM
        dc.b    "            "
        dc.b    "                                        "
        dc.b    "JUE             "

        org     $000200
start:  move.w  #$2700,sr
        lea     STACK_TOP,sp

        ; VDP registers
        lea     vdp_regs(pc),a0
        moveq   #(vdp_regs_end-vdp_regs)/2-1,d0
.reg:   move.w  (a0)+,(VDP_CTRL).l
        dbra    d0,.reg

        ; Palette 0: colours 0-8
        move.l  #$C0000000,(VDP_CTRL).l
        lea     palette(pc),a0
        moveq   #9-1,d0
.pal:   move.w  (a0)+,(VDP_DATA).l
        dbra    d0,.pal

        ; Tiles 1-8: rows 0-6 colour n (n x $11111111), row 7 colour 0, so the bars carry
        ; a dark line every 8 lines and a vertical scroll shows
        VRAM_WR VRAM_TILE1
        moveq   #1,d1
.tile:  move.l  d1,d2
        mulu    #$1111,d2
        move.l  d2,d3
        swap    d3
        or.l    d3,d2                   ; n x $11111111
        moveq   #7-1,d0
.trow:  move.l  d2,(VDP_DATA).l
        dbra    d0,.trow
        move.l  #0,(VDP_DATA).l
        addq.w  #1,d1
        cmp.w   #9,d1
        bne.s   .tile

        ; Plane A: 32 rows of 64 cells; the bar of a cell is column / 8 (8 bars over 64
        ; cells: the screen's 40 show five of them; scrolling brings the rest)
        VRAM_WR VRAM_PLANE_A
        moveq   #32-1,d2
.row:   moveq   #0,d1
.cell:  move.w  d1,d0
        lsr.w   #3,d0
        addq.w  #1,d0                   ; Tile 1-8
        move.w  d0,(VDP_DATA).l
        addq.w  #1,d1
        cmp.w   #64,d1
        bne.s   .cell
        dbra    d2,.row

        ; Sprite table: one sprite, off screen, linking nowhere
        VRAM_WR VRAM_SPRITES
        moveq   #0,d0
        move.l  d0,(VDP_DATA).l
        move.l  d0,(VDP_DATA).l

        ; Pad 1: TH is an output
        move.b  #$40,(PAD_CTRL1).l
        move.b  #$40,(PAD_DATA1).l

        ; PSG: channel 0 at 440 Hz, loudest; the others silent
        move.w  #254,d0
        bsr.w   psg_tone
        move.b  #$90,(PSG).l
        move.b  #$BF,(PSG).l
        move.b  #$DF,(PSG).l
        move.b  #$FF,(PSG).l

        moveq   #0,d5                   ; Horizontal scroll
        moveq   #0,d6                   ; Vertical scroll
        moveq   #-1,d7                  ; Horizontal step (-1: the bars move left)

;--- main loop --------------------------------------------------------------------------
frame:  ; Wait for vertical blanking to begin (status bit 3 low, then high)
.out:   move.w  (VDP_CTRL).l,d0
        btst    #3,d0
        bne.s   .out
.in:    move.w  (VDP_CTRL).l,d0
        btst    #3,d0
        beq.s   .in

        ; Pad: TH high gives C B R L D U in bits 5-0, TH low Start A in bits 5-4 (0 = pressed)
        move.b  #$40,(PAD_DATA1).l
        nop
        nop
        move.b  (PAD_DATA1).l,d1
        move.b  #$00,(PAD_DATA1).l
        nop
        nop
        move.b  (PAD_DATA1).l,d2
        move.b  #$40,(PAD_DATA1).l
        not.b   d1
        not.b   d2

        btst    #2,d1                   ; Left
        beq.s   .nl
        moveq   #-1,d7
.nl:    btst    #3,d1                   ; Right
        beq.s   .nr
        moveq   #1,d7
.nr:    add.w   d7,d5
        btst    #0,d1                   ; Up
        beq.s   .nu
        addq.w  #1,d6
.nu:    btst    #1,d1                   ; Down
        beq.s   .nd
        subq.w  #1,d6
.nd:
        ; Scroll: plane A's horizontal entry, then its VSRAM entry
        VRAM_WR VRAM_HSCROLL
        move.w  d5,(VDP_DATA).l
        move.l  #$40000010,(VDP_CTRL).l
        move.w  d6,(VDP_DATA).l

        ; Tone: A, B, C pick the pitch; Start mutes
        move.w  #254,d0                 ; 3,579,545 / 32 / 254 = 440 Hz
        btst    #4,d2                   ; A
        bne.s   .tone
        move.w  #202,d0                 ; 554 Hz
        btst    #4,d1                   ; B
        bne.s   .tone
        move.w  #170,d0                 ; 658 Hz
        btst    #5,d1                   ; C
        bne.s   .tone
        move.w  #254,d0
.tone:  bsr.w   psg_tone
        move.b  #$90,d0                 ; Channel 0 loudest
        btst    #5,d2                   ; Start
        beq.s   .vol
        move.b  #$9F,d0                 ; Off
.vol:   move.b  d0,(PSG).l
        bra.w   frame

; Channel 0's period: d0 (10 bits)
psg_tone:
        move.w  d0,d1
        and.b   #$0F,d1
        or.b    #$80,d1
        move.b  d1,(PSG).l
        move.w  d0,d1
        lsr.w   #4,d1
        and.b   #$3F,d1
        move.b  d1,(PSG).l
        rts

; Any exception: a red backdrop over a blank screen, then stop
exception:
        move.w  #$8100|$04,(VDP_CTRL).l  ; Display off: the backdrop fills the screen
        move.l  #$C0000000,(VDP_CTRL).l
        move.w  #$000E,(VDP_DATA).l
.hang:  bra.s   .hang

;--- data -------------------------------------------------------------------------------
vdp_regs:
        dc.w    $8004                   ; 0: no H-interrupt
        dc.w    $8144                   ; 1: display on, no V-interrupt, no DMA, V28, Mode 5
        dc.w    $8230                   ; 2: plane A at $C000
        dc.w    $8334                   ; 3: window at $D000
        dc.w    $8407                   ; 4: plane B at $E000
        dc.w    $857C                   ; 5: sprites at $F800
        dc.w    $8700                   ; 7: backdrop colour 0
        dc.w    $8A00                   ; 10: H-interrupt counter
        dc.w    $8B00                   ; 11: full-screen scrolling
        dc.w    $8C81                   ; 12: H40
        dc.w    $8D3F                   ; 13: horizontal scroll table at $FC00
        dc.w    $8F02                   ; 15: auto-increment 2
        dc.w    $9001                   ; 16: planes 64 x 32 cells
        dc.w    $9100                   ; 17: no window
        dc.w    $9200
vdp_regs_end:

palette:                                ; 0000 BBB0 GGG0 RRR0
        dc.w    $0000                   ; 0 black
        dc.w    $0EEE                   ; 1 white
        dc.w    $00EE                   ; 2 yellow
        dc.w    $0EE0                   ; 3 cyan
        dc.w    $00E0                   ; 4 green
        dc.w    $0E0E                   ; 5 magenta
        dc.w    $000E                   ; 6 red
        dc.w    $0E00                   ; 7 blue
        dc.w    $0888                   ; 8 grey

        org     $002000-2
        dc.w    $FFFF                   ; 8 KB image
