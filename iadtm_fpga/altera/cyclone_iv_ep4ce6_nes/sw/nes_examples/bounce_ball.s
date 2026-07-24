; bounce_ball.s  –  NES mapper-0 bounce demo for staged VGA renderer.
;
; Uses nametable 0 tile writes as a lightweight moving "ball" block. The
; renderer maps tile index low 3 bits through palette entries.

PPU_CTRL   = $2000
PPU_MASK   = $2001
PPU_STATUS = $2002
PPU_ADDR   = $2006
PPU_DATA   = $2007

.segment "HEADER"
    .byte $4E,$45,$53,$1A
    .byte 2
    .byte 1
    .byte $00
    .byte $00

.segment "ZEROPAGE"
ball_x:      .res 1
ball_y:      .res 1
ball_dx:     .res 1
ball_dy:     .res 1
prev_x:      .res 1
prev_y:      .res 1
tile_val:    .res 1
col_tmp:     .res 1
addr_lo:     .res 1
addr_hi:     .res 1

.segment "STARTUP"

.segment "CODE"

ppu_wait_vblank:
@wait_clear:
    lda PPU_STATUS
    and #$80
    bne @wait_clear
@wait_set:
    lda PPU_STATUS
    and #$80
    beq @wait_set
    rts

; Input: A=tile id, X=tile column (0..31), Y=tile row (0..29)
ppu_write_tile_xy:
    sta tile_val
    stx col_tmp

    tya
    and #$07
    asl a
    asl a
    asl a
    asl a
    asl a
    clc
    adc col_tmp
    sta addr_lo

    tya
    lsr a
    lsr a
    lsr a
    clc
    adc #$20
    sta addr_hi

    lda addr_hi
    sta PPU_ADDR
    lda addr_lo
    sta PPU_ADDR
    lda tile_val
    sta PPU_DATA
    rts

reset:
    sei
    cld
    ldx #$FF
    txs

    lda #$00
    sta PPU_CTRL
    sta PPU_MASK

    jsr ppu_wait_vblank
    jsr ppu_wait_vblank

    ; Palette at $3F00 (entry0 black, entry1 red, entry2 green, entry3 yellow)
    lda #$3F
    sta PPU_ADDR
    lda #$00
    sta PPU_ADDR

    lda #$0F
    sta PPU_DATA
    lda #$16
    sta PPU_DATA
    lda #$2A
    sta PPU_DATA
    lda #$38
    sta PPU_DATA

    ldx #12
@pal_fill_zero:
    lda #$0F
    sta PPU_DATA
    dex
    bne @pal_fill_zero

    ; Clear nametable 0: $2000-$23BF (960 bytes)
    lda #$20
    sta PPU_ADDR
    lda #$00
    sta PPU_ADDR

    lda #$00
    ldx #3
@clr_block:
    ldy #0
@clr_256:
    sta PPU_DATA
    iny
    bne @clr_256
    dex
    bne @clr_block

    ldy #192
@clr_tail:
    sta PPU_DATA
    dey
    bne @clr_tail

    lda #$00
    sta PPU_ADDR
    sta PPU_ADDR

    lda #$08
    sta PPU_MASK

    lda #4
    sta ball_x
    sta prev_x
    lda #4
    sta ball_y
    sta prev_y
    lda #1
    sta ball_dx
    sta ball_dy

    ldx ball_x
    ldy ball_y
    lda #3
    jsr ppu_write_tile_xy

main_loop:
    jsr ppu_wait_vblank

    ; Erase previous position
    ldx prev_x
    ldy prev_y
    lda #0
    jsr ppu_write_tile_xy

    ; Update X with bounce at [0,31]
    lda ball_x
    clc
    adc ball_dx
    sta ball_x
    cmp #32
    bcc @x_check_left
    lda #30
    sta ball_x
    lda #$FF
    sta ball_dx
@x_check_left:
    lda ball_x
    cmp #$80
    bcc @update_y
    lda #1
    sta ball_x
    lda #1
    sta ball_dx

    ; Update Y with bounce at [0,29]
@update_y:
    lda ball_y
    clc
    adc ball_dy
    sta ball_y
    cmp #30
    bcc @y_check_top
    lda #28
    sta ball_y
    lda #$FF
    sta ball_dy
@y_check_top:
    lda ball_y
    cmp #$80
    bcc @draw_new
    lda #1
    sta ball_y
    lda #1
    sta ball_dy

@draw_new:
    ldx ball_x
    ldy ball_y
    lda #3
    jsr ppu_write_tile_xy

    lda ball_x
    sta prev_x
    lda ball_y
    sta prev_y

    jmp main_loop

nmi:
    rti

.segment "VECTORS"
    .word nmi
    .word reset
    .word reset
