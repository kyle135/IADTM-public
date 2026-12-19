; Author: Kyle D. Gilsdorf
; mmc2_latch.s  -  MMC2 (mapper 9, Punch-Out!!) fixture for the whole NES.
;
; The program checks the PRG banks itself: every bank through $8000, and the last three
; fixed at $A000, $C000 and $E000. It then shows one still picture that only comes out right
; if the CHR latches follow the PPU's fetches: tiles $FD and $FE are scattered over the
; background (pattern table $1000, switched by any row) and used by sprites (table $0000,
; switched only by a tile's top row), and each of the 32 CHR banks has its own patterns.
; The background is scrolled by 3 pixels, and the backdrop colour is blue.
;
; The picture is checked against MAME, which simplifies two of the MMC2's rules: it switches
; before it draws the switching tile itself (the chip switches after), and on any row of a
; sprite's tile (the chip: the top row only). So that both give the same picture, tiles $FD
; and $FE look the same in every bank, and the switching sprites share no scanline and are
; not upside down. nes_mapper9_chr_tb checks the chip's own rules.
;
; DONE reads $59 ("Y") once the checks pass and two frames have been shown, $EE if not.

DONE     = $1F
FRAME    = $10
EXPECT   = $11
OAM      = $0200

.segment "HEADER"
    .byte $4E,$45,$53,$1A
    .byte 8                 ; 128 KB PRG
    .byte 16                ; 128 KB CHR
    .byte $90               ; mapper 9
    .byte $00

; Each bank's first and last byte is its number
.segment "BANKS"
.repeat 13, B
    .byte B
    .res 8190, $EA
    .byte B
.endrepeat

.segment "BANK13"
    .byte 13
.segment "BANK14"
    .byte 14

; CHR bank B, tile T: low plane rows vary with both, the high plane marks the bank
.segment "CHR"
.repeat 32, B
  .repeat 256, T
    .repeat 8, R
      .byte (T * 5 + B * (T <> $FD) * (T <> $FE) * 37 + R * 17) & $FF
    .endrepeat
    .repeat 8, R
      .byte ((B * (T <> $FD) * (T <> $FE) * 73 + R * 3) ^ (T >> 2)) & $FF
    .endrepeat
  .endrepeat
.endrepeat

.segment "CODE"
    .byte 15

reset:
    sei
    cld
    ldx #$FF
    txs
    lda #$40
    sta $4017
    lda #$00
    sta $2000
    sta $2001
    sta $4010
    sta $4015
    ldx #$00
clear:
    sta $00,x
    sta OAM,x
    inx
    bne clear

    bit $2002
vblank1:
    bit $2002
    bpl vblank1
vblank2:
    bit $2002
    bpl vblank2

    ; PRG: banks 0-12 through $8000 by number, then 13-15 there and at their fixed places
    ldx #$00
prg_loop:
    stx $A000
    cpx $8000
    bne fail
    cpx #13
    bcs prg_next            ; only the switched banks have a number in their last byte
    cpx $9FFF
    bne fail
prg_next:
    inx
    cpx #16
    bne prg_loop
    lda $A000
    cmp #13
    bne fail
    lda $C000
    cmp #14
    bne fail
    lda $E000
    cmp #15
    bne fail
    jmp picture

fail:
    lda #$EE
    sta DONE
fail_loop:
    jmp fail_loop

picture:
    lda #$03                ; CHR: table $0000 from banks 3 and 10, $1000 from 21 and 30
    sta $B000
    lda #$0A
    sta $C000
    lda #$15
    sta $D000
    lda #$1E
    sta $E000
    lda #$00                ; vertical mirroring
    sta $F000

    lda #$3F
    sta $2006
    lda #$00
    sta $2006
    ldx #$00
palette_loop:
    lda palette,x
    sta $2007
    inx
    cpx #$20
    bne palette_loop

    ; Nametables 0 and 1, 2 KB: tile = low byte of a running sum, so $FD and $FE turn up;
    ; every 7th tile is forced to one of them. The attributes come from the same run.
    lda #$20
    sta $2006
    lda #$00
    sta $2006
    ldy #$08                ; 8 pages
    ldx #$00
    lda #$00
    sta EXPECT
nt_loop:
    lda EXPECT
    clc
    adc #$1D
    sta EXPECT
    txa
    and #$07
    cmp #$05
    bne nt_plain
    tya
    eor EXPECT
    and #$01
    clc
    adc #$FD
    bne nt_store            ; always
nt_plain:
    lda EXPECT
nt_store:
    sta $2007
    inx
    bne nt_loop
    dec EXPECT
    dey
    bne nt_loop

    ; 16 sprites on two slants, about every third one a switching tile
    ldx #$00
    ldy #$00
sprite_loop:
    tya
    asl a
    clc
    adc sprite_y,y
    sta OAM,x               ; Y
    inx
    lda sprite_tile,y
    sta OAM,x
    inx
    tya
    and #$03
    ora sprite_flip,y
    sta OAM,x
    inx
    tya
    asl a
    asl a
    asl a
    asl a
    adc #$08
    sta OAM,x
    inx
    iny
    cpy #16
    bne sprite_loop
hide_loop:
    lda #$F8
    sta OAM,x
    inx
    bne hide_loop

wait_vblank:
    bit $2002
    bpl wait_vblank
    lda #$02
    sta $4014
    bit $2002
    lda #$03                ; fine X 3
    sta $2005
    lda #$00
    sta $2005
    lda #$90                ; NMI, background $1000, sprites $0000
    sta $2000
    lda #$1E
    sta $2001

main:
    lda FRAME
    cmp #$02
    bcc main
    lda #$59
    sta DONE
stop:
    jmp stop

nmi:
    pha
    inc FRAME
    lda #$00
    sta $2003
    lda #$02
    sta $4014
    bit $2002
    lda #$03
    sta $2005
    lda #$00
    sta $2005
    lda #$90
    sta $2000
    pla
irq:
    rti

palette:
    .byte $21,$30,$16,$0A, $21,$27,$12,$19, $21,$36,$06,$1C, $21,$10,$28,$14
    .byte $21,$20,$15,$11, $21,$3C,$26,$02, $21,$38,$2A,$04, $21,$31,$17,$2B
sprite_y:                   ; Y less twice the sprite's number: 40, 44, 46, 50, ..., 120, 122, ...
    .byte 40,42,42,44,44,46,48,50, 104,104,106,108,109,110,112,112
sprite_tile:
    .byte $FD,$40,$41,$FE,$42,$43,$FD,$44, $FE,$45,$46,$FD,$47,$48,$FE,$49
sprite_flip:
    .byte $00,$00,$40,$40,$80,$80,$00,$C0, $00,$20,$00,$00,$80,$40,$40,$A0

.segment "VECTORS"
    .word nmi, reset, irq
