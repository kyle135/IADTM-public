; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; 32X demo cartridge (self-written; Gates 6 and 7). Both SH-2s (sw/s32x_demo_sh2.c) turn and
; zoom a texture on the 32X's layer and play music on its PWM. The 68000 reads pad 1 and
; writes text on the Mega Drive's plane A, in front of the 32X's picture; the texture's
; rings are in front of the text (the through bit). Below the title it counts:
;   PICTURES  what the SH-2s have shown    A SECOND  of these, in the last 60 frames
;
;   D-pad  moves the texture     A      turns faster, then the other way
;   B      other colours         C      holds the scale
;   Start  everything as at first
;
; No interrupts: the main loop waits for V blank by polling the VDP. It runs from work RAM,
; so the cartridge is the SH-2s'.
;---------------------------------------------------------------------------------------

ADAPTER         equ     $A15100
COMM            equ     $A15120
VDP_DATA        equ     $C00000
VDP_CTRL        equ     $C00004
PSG             equ     $C00011
PAD_DATA1       equ     $A10003
PAD_CTRL1       equ     $A10009
STACK_TOP       equ     $01000000
RAM             equ     $00FF0000
FIXED           equ     $880000
PLANE           equ     $40000003       ; VRAM $C000

CELL    macro   ; column, row: the VRAM address of a cell of plane A
        move.l  #PLANE+((\2*128+\1*2)<<16),(VDP_CTRL).l
        endm

        org     $000000
rom:    dc.l    STACK_TOP
        dc.l    boot
        rept    62
        dc.l    exception
        endr

        org     $000100
        dc.b    "SEGA 32X        "
        dc.b    "IADTM 2026.DEC  "
        dc.b    "IADTM 32X DEMO                                  "
        dc.b    "IADTM 32X DEMO                                  "
        dc.b    "GM 00000000-00"
        dc.w    0
        dc.b    "J               "
        dc.l    0
        dc.l    rom_end-1
        dc.l    $FF0000,$FFFFFF
        dc.b    "                        "
        org     $0001F0
        dc.b    "JUE             "

;--- the jump table the vector ROM points at, vector 1 up -------------------------------
        org     $000200
        jmp     (FIXED+boot).l
        rept    46
        jmp     (FIXED+exception).l
        endr

;--- the 32X header ---------------------------------------------------------------------
        org     $0003C0
        dc.b    "IADTM 32X DEMO  "
        dc.l    0
        dc.l    sh2_image
        dc.l    0
        dc.l    sh2_image_end-sh2_image
        dc.l    $06000800               ; _m_start, _s_start
        dc.l    $06000808
        dc.l    $06000000               ; vector bases
        dc.l    $06000400

        org     $000400
exception:                              ; a red screen, then stop
        move.w  #$8104,(VDP_CTRL).l
        move.l  #$C0000000,(VDP_CTRL).l
        move.w  #$000E,(VDP_DATA).l
.hang:  bra.s   .hang

boot:   move.w  #$2700,sr
        lea     (STACK_TOP).l,sp
        move.b  ($A10001).l,d0          ; a console with a TMSS wants its word
        and.b   #$0F,d0
        beq.s   .old
        move.l  #"SEGA",($A14000).l
.old:   lea     rom(pc),a0              ; $000000, or $880000 after the reset button
        lea     (RAM).l,a1
        move.w  #(code_end+3)/4-1,d0
.copy:  move.l  (a0)+,(a1)+
        dbra    d0,.copy
        jmp     (RAM+start).l

start:  lea     vdp_regs(pc),a0
        moveq   #(vdp_regs_end-vdp_regs)/2-1,d0
.reg:   move.w  (a0)+,(VDP_CTRL).l
        dbra    d0,.reg
        move.b  #$9F,(PSG).l            ; the PSG is silent
        move.b  #$BF,(PSG).l
        move.b  #$DF,(PSG).l
        move.b  #$FF,(PSG).l
        move.b  #$40,(PAD_CTRL1).l
        move.b  #$40,(PAD_DATA1).l

        move.l  #$40000000,(VDP_CTRL).l ; all of VRAM is 0
        move.w  #$3FFF,d0
.vram:  move.l  #0,(VDP_DATA).l
        dbra    d0,.vram
        move.l  #$40000010,(VDP_CTRL).l
        move.l  #0,(VDP_DATA).l
        move.l  #$44000000,(VDP_CTRL).l ; tiles 32 to 95 at $0400: their ASCII codes
        lea     font(pc),a0
        move.w  #64*8-1,d0
.font:  move.l  (a0)+,(VDP_DATA).l
        dbra    d0,.font
        move.l  #$C0000000,(VDP_CTRL).l
        move.l  #$00000EEE,(VDP_DATA).l ; black, white, shadow
        move.w  #$0222,(VDP_DATA).l
        lea     texts(pc),a0
.text:  move.l  (a0)+,d0                ; where, then the letters
        beq.s   .wait
        move.l  d0,(VDP_CTRL).l
        bsr.w   print
        bra.s   .text

.wait:  cmp.l   #"M_OK",(COMM).l        ; the adapter starts the SH-2s
        beq.s   .mok
        btst    #0,(ADAPTER+1).l
        bne.s   .wait
        move.b  #1,(ADAPTER+1).l        ; ADEN, then RES
        move.w  #100,d0
.res:   dbra    d0,.res
        move.b  #3,(ADAPTER+1).l
        bra.s   .wait
.mok:   cmp.l   #"S_OK",(COMM+4).l
        bne.s   .mok
        moveq   #0,d0
        move.l  d0,(COMM+8).l
        move.l  d0,(COMM+12).l
        move.l  d0,(COMM+4).l
        move.l  d0,(COMM).l
        move.w  #$8144,(VDP_CTRL).l     ; display on
        moveq   #0,d6                   ; frames of this second
        moveq   #0,d7                   ; pictures at its start

;--- main loop --------------------------------------------------------------------------
frame:
.out:   move.w  (VDP_CTRL).l,d0
        btst    #3,d0
        bne.s   .out
.in:    move.w  (VDP_CTRL).l,d0
        btst    #3,d0
        beq.s   .in
        move.b  #$40,(PAD_DATA1).l      ; C B R L D U
        nop
        nop
        move.b  (PAD_DATA1).l,d1
        move.b  #$00,(PAD_DATA1).l      ; Start A
        nop
        nop
        move.b  (PAD_DATA1).l,d2
        move.b  #$40,(PAD_DATA1).l
        not.b   d1
        not.b   d2
        and.w   #$3F,d1
        and.w   #$30,d2
        lsl.w   #2,d2
        or.w    d2,d1
        move.w  d1,(COMM+8).l

        move.w  (COMM+10).l,d4          ; twice the same: not caught in mid-change
        cmp.w   (COMM+10).l,d4
        bne.s   .skip
        CELL    12,3
        move.w  d4,d0
        bsr.s   number
        addq.w  #1,d6
        cmp.w   #60,d6
        bne.s   .skip
        moveq   #0,d6
        move.w  d4,d0
        sub.w   d7,d0
        move.w  d4,d7
        CELL    12,4
        bsr.s   number
.skip:  bra.w   frame

; D0 as five digits. Uses D0, D1, D2.
number: and.l   #$FFFF,d0
        move.l  #10000,d1
.digit: divu    d1,d0
        move.w  d0,d2
        add.w   #"0",d2
        move.w  d2,(VDP_DATA).l
        clr.w   d0
        swap    d0
        divu    #10,d1
        and.l   #$FFFF,d1
        bne.s   .digit
        rts

; The letters at (A0) up to a 0, then A0 to an even address
print:  moveq   #0,d0
.next:  move.b  (a0)+,d0
        beq.s   .end
        move.w  d0,(VDP_DATA).l
        bra.s   .next
.end:   move.l  a0,d0
        addq.l  #1,d0
        and.b   #$FE,d0
        move.l  d0,a0
        rts

vdp_regs:
        dc.w    $8004,$8104,$8230,$8334,$8407,$857C,$8700,$8A00,$8B00
        dc.w    $8C81,$8D3F,$8F02,$9001,$9100,$9200
vdp_regs_end:

WORDS   macro   ; column, row, letters
        dc.l    PLANE+((\2*128+\1*2)<<16)
        dc.b    \3,0
        even
        endm
texts:
        WORDS   2,1,"IADTM 32X"
        WORDS   2,3,"PICTURES"
        WORDS   2,4,"A SECOND"
        WORDS   2,23,"D-PAD MOVE    A TURN    B COLOURS"
        WORDS   2,25,"C HOLD SCALE  START RESET"
        dc.l    0
font:   incbin  "sw/out/s32x_demo_font.bin"
        even
code_end:

;--- the SH-2s' program -----------------------------------------------------------------
        org     $002000
sh2_image:
        incbin  "sw/out/s32x_demo_sh2.bin"
sh2_image_end:
rom_end:
