; color_tiles.s  –  NES mapper-0 demo ROM for simulation video capture.
;
; What it does:
;   1. Writes a 4-entry palette so tiles produce 3-bit RGB colours on the
;      nes_vga_bg_test renderer (palette byte low 3 bits → R/G/B).
;   2. Writes a checkerboard tile-ID pattern across the whole nametable so
;      every 8×8 cell is a distinct colour.
;   3. Enables background rendering and loops waiting for NMI (vblank).
;
; Tile-ID encoding used by nes_vga_bg_test:
;   bit 0 → palette entry bit 0 (→ R channel)
;   bit 1 → palette entry bit 1 (→ G channel)
;   bit 2 → palette entry bit 2 (→ B channel)
; All 8 colours cycle across the 30 rows × 32 columns nametable.

; cc65 nes.inc uses PPU_CTRL1/PPU_CTRL2/PPU_VRAM_ADDR2/PPU_VRAM_IO
PPU_CTRL   = $2000
PPU_MASK   = $2001
PPU_STATUS = $2002
PPU_ADDR   = $2006
PPU_DATA   = $2007

.segment "HEADER"
    .byte $4E,$45,$53,$1A   ; "NES" + MS-DOS EOF
    .byte 2                 ; 2 × 16 KB PRG banks = 32 KB
    .byte 1                 ; 1 × 8 KB CHR bank
    .byte $00               ; mapper 0, horizontal mirror
    .byte $00

.segment "STARTUP"

.segment "CODE"

;-----------------------------------------------------------------------
; Helpers
;-----------------------------------------------------------------------
ppu_wait_vblank:
    ; Wait for vblank by polling PPU_STATUS bit 7 (rising edge).
    ; Strategy: first spin until bit 7 is CLEAR, then spin until it SETS.
@wait_clear:
    lda PPU_STATUS
    and #$80
    bne @wait_clear
@wait_set:
    lda PPU_STATUS
    and #$80
    beq @wait_set
    rts

ppu_set_addr:               ; High byte in A, low byte on stack (cc65 ABI not used – inline only)
    rts                     ; not used directly; inline only

;-----------------------------------------------------------------------
; main / reset handler
;-----------------------------------------------------------------------
reset:
    sei
    cld
    ldx #$FF
    txs

    ; disable NMI + rendering
    lda #$00
    sta PPU_CTRL
    sta PPU_MASK

    ; wait for PPU warm-up (two vblanks)
    jsr ppu_wait_vblank
    jsr ppu_wait_vblank

    ;-------------------------------------------------------------------
    ; Write palette $3F00-$3F0F
    ;   entry 0 (universal BG): 0x0F (black)
    ;   entries 1-3 carry bit patterns 001 010 011 → R G B
    ;-------------------------------------------------------------------
    lda #$3F
    sta PPU_ADDR
    lda #$00
    sta PPU_ADDR

    lda #$0F            ; BG = black
    sta PPU_DATA
    lda #$01            ; colour 1 → bit0 = R
    sta PPU_DATA
    lda #$02            ; colour 2 → bit1 = G
    sta PPU_DATA
    lda #$03            ; colour 3 → bit1|bit0 = yellow
    sta PPU_DATA

    ; palette 2 (blue tones)
    lda #$0F
    sta PPU_DATA
    lda #$04            ; B
    sta PPU_DATA
    lda #$05            ; B+R = magenta
    sta PPU_DATA
    lda #$06            ; B+G = cyan
    sta PPU_DATA

    ; palette 3 (white + grey stubs)
    lda #$0F
    sta PPU_DATA
    lda #$07            ; white
    sta PPU_DATA
    lda #$07
    sta PPU_DATA
    lda #$07
    sta PPU_DATA

    ;-------------------------------------------------------------------
    ; Fill nametable 0 ($2000-$23BF) with cycling tile IDs 0-7
    ;   each tile ID maps to a different palette colour in nes_vga_bg_test
    ;-------------------------------------------------------------------
    lda #$20
    sta PPU_ADDR
    lda #$00
    sta PPU_ADDR

    ; 30 rows × 32 cols = 960 bytes
    ; X = column counter (0..31), Y = row counter (0..29)
    ldy #$00            ; row
@row_loop:
    ldx #$00            ; column
@col_loop:
    ; tile id = (row XOR col) & 7  → gives a checkerboard of 8 colours
    tya
    eor tile_id_table, x
    and #$07
    sta PPU_DATA
    inx
    cpx #32
    bne @col_loop
    iny
    cpy #30
    bne @row_loop

    ;-------------------------------------------------------------------
    ; Attribute table ($23C0): all 0 → palette 0 for all tiles
    ;-------------------------------------------------------------------
    lda #$23
    sta PPU_ADDR
    lda #$C0
    sta PPU_ADDR
    lda #$00
    ldx #$40            ; 64 attribute bytes
@attr_loop:
    sta PPU_DATA
    dex
    bne @attr_loop

    ;-------------------------------------------------------------------
    ; Reset scroll and enable background
    ;-------------------------------------------------------------------
    lda PPU_STATUS      ; clear address latch
    lda #$00
    sta PPU_ADDR
    sta PPU_ADDR

    lda #$80            ; enable NMI
    sta PPU_CTRL
    lda #$08            ; show background
    sta PPU_MASK

    ;-------------------------------------------------------------------
    ; Idle loop – NMI wakes us each frame
    ;-------------------------------------------------------------------
forever:
    jmp forever

;-----------------------------------------------------------------------
; NMI handler
;-----------------------------------------------------------------------
nmi:
    rti

;-----------------------------------------------------------------------
; Tile-ID XOR table for column index 0-31 (stays in zp-addressable ROM)
;-----------------------------------------------------------------------
tile_id_table:
    .byte 0,1,2,3,4,5,6,7
    .byte 0,1,2,3,4,5,6,7
    .byte 0,1,2,3,4,5,6,7
    .byte 0,1,2,3,4,5,6,7

;-----------------------------------------------------------------------
; Interrupt vectors
;-----------------------------------------------------------------------
.segment "VECTORS"
    .word nmi
    .word reset
    .word reset         ; IRQ – just reuse reset for now
