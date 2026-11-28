; gate_w_system.s  -  Gate W system fixture: CPU, PPU, OAM DMA, joypad, APU
; and MMC3 running together from one deterministic ROM.
;
; Gate W's other fixtures each exercise one subsystem: smoke_progress.s only
; writes work RAM, mmc3_gate_r.s checks the mapper with NMI off, and the
; Gate U audio window drives the APU from a bench. This ROM keeps all of them
; busy at once so the event trace in nes_fpga_rom_tb (CPU-cycle-stamped
; register writes, changed register reads, mapper state, NMI/IRQ edges)
; compares their interaction:
;
;   reset   palette, nametable and OAM set up with rendering off; APU pulse 1,
;           triangle and noise started; MMC3 CHR banks, mirroring and a
;           scanline IRQ programmed; NMI, background and sprites enabled.
;   NMI     every frame: OAM DMA, scroll, joypad strobe and eight reads,
;           pulse 1 period step, $4015 read, sprite move, CHR bank 0 back to
;           0, MMC3 IRQ counter reload.
;   IRQ     MMC3 scanline IRQ: acknowledge, switch CHR bank 0 to 2 mid-frame.
;
; After FRAMES NMIs the main loop writes DONE_VALUE to DONE once (the bench's
; +expected_write_addr/+expected_write_data check); NMIs and IRQs keep running
; until the simulation ends. A failed self-check writes $EE to $000F.
; Built with the mmc3_gate_r.cfg memory map (mapper 4, 32 KB PRG, 8 KB CHR).

FRAMES      = 2           ; a frame is ~416,000 CPU cycles here (BUG-063)
DONE_VALUE  = $57           ; "W"
IRQ_LINE    = $20           ; MMC3 latch: IRQ about 32 scanlines into the frame

FRAME       = $10
IRQS        = $11
PAD         = $12
PERIOD      = $13
SCROLL      = $14
DONE        = $1F
OAM         = $0200

.segment "HEADER"
    .byte $4E,$45,$53,$1A
    .byte 2                 ; 32 KB PRG, four 8 KB MMC3 banks
    .byte 1                 ; 8 KB CHR, eight 1 KB signatures
    .byte $40               ; mapper 4, horizontal mirroring
    .byte $00

.segment "BANK0"
    .byte $B0

.segment "BANK1"
    .byte $B1

.segment "BANK2"
    .byte $B2

.segment "BANK3M"
    .byte $B3

.segment "CODE"

reset:
    sei
    cld
    ldx #$FF
    txs

    lda #$40
    sta $4017               ; inhibit the APU frame IRQ
    lda #$00
    sta $2000
    sta $2001
    sta $4010               ; DMC IRQ off
    sta $E000               ; MMC3 IRQ disabled and acknowledged

    ldx #$00
    lda #$00
clear:
    sta $00,x               ; all of zero page and the OAM page
    sta OAM,x
    inx
    bne clear

    ; Wait for two vblanks so the PPU has warmed up.
    bit $2002
vblank1:
    bit $2002
    bpl vblank1
vblank2:
    bit $2002
    bpl vblank2

    ; Palette: 32 entries.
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

    ; Nametable 0: the first 256 tiles are tile numbers 0-255.
    lda #$20
    sta $2006
    lda #$00
    sta $2006
    ldx #$00
nametable_loop:
    txa
    sta $2007
    inx
    bne nametable_loop

    ; Four sprites in the OAM page.
    ldx #$00
sprite_loop:
    lda sprites,x
    sta OAM,x
    inx
    cpx #$10
    bne sprite_loop

    ; APU: pulse 1, triangle and noise.
    lda #$0D
    sta $4015
    lda #$BF                ; pulse 1: duty 2, constant volume 15
    sta $4000
    lda #$08                ; sweep off
    sta $4001
    lda #$40
    sta PERIOD
    sta $4002
    lda #$00
    sta $4003
    lda #$81                ; triangle: linear counter
    sta $4008
    lda #$20
    sta $400A
    lda #$00
    sta $400B
    lda #$3A                ; noise: constant volume 10
    sta $400C
    lda #$04
    sta $400E
    lda #$00
    sta $400F

    ; MMC3: PRG mode 0 (R6=0, R7=1), CHR mode 0 with R0-R5 = 0,2,4,5,6,7.
    ldx #$00
mmc3_loop:
    stx $8000
    lda mmc3_banks,x
    sta $8001
    inx
    cpx #$08
    bne mmc3_loop
    lda #$01
    sta $A000               ; horizontal mirroring

    ; Self-check: PRG mode 0 maps bank 0 at $8000 and bank 1 at $A000.
    lda $8000
    cmp #$B0
    bne fail
    lda $A000
    cmp #$B1
    bne fail

    ; MMC3 scanline IRQ.
    lda #IRQ_LINE
    sta $C000
    sta $C001
    sta $E001

    bit $2002
    lda #$00
    sta $2005
    sta $2005
    lda #$90                ; NMI on, background at $1000, sprites at $0000
    sta $2000
    lda #$1E                ; background and sprites, left column shown
    sta $2001
    cli

main:
    lda FRAME
    cmp #FRAMES
    bcc main
    lda #DONE_VALUE
    sta DONE
main_done:
    jmp main_done

fail:
    lda #$EE
    sta $000F
fail_loop:
    jmp fail_loop

nmi:
    pha
    txa
    pha

    lda #$00
    sta $2003
    lda #>OAM
    sta $4014               ; OAM DMA

    bit $2002
    inc SCROLL
    lda SCROLL
    sta $2005
    lda #$00
    sta $2005
    lda #$90
    sta $2000

    lda #$01                ; joypad 1: strobe, then eight reads
    sta $4016
    lda #$00
    sta $4016
    ldx #$08
joypad_loop:
    lda $4016
    lsr a
    rol PAD
    dex
    bne joypad_loop

    lda PERIOD              ; pulse 1 period steps every frame
    clc
    adc #$11
    sta PERIOD
    sta $4002
    lda $4015

    inc OAM+3               ; sprite 0 moves right

    lda #$00                ; CHR R0 back to bank 0 for the top of the frame
    sta $8000
    sta $8001
    lda #IRQ_LINE           ; reload and re-enable the scanline IRQ
    sta $C000
    sta $C001
    sta $E000
    sta $E001

    inc FRAME

    pla
    tax
    pla
    rti

irq:
    pha
    sta $E000               ; acknowledge (and disable until the next NMI)
    lda #$00                ; CHR R0 to bank 2 below the IRQ line
    sta $8000
    lda #$02
    sta $8001
    inc IRQS
    pla
    rti

palette:
    .byte $0F,$01,$11,$21, $0F,$06,$16,$26, $0F,$09,$19,$29, $0F,$02,$12,$22
    .byte $0F,$14,$24,$34, $0F,$07,$17,$27, $0F,$0A,$1A,$2A, $0F,$03,$13,$23

sprites:                    ; y, tile, attributes, x
    .byte $30,$01,$00,$20
    .byte $40,$02,$01,$40
    .byte $50,$03,$02,$60
    .byte $60,$04,$03,$80

mmc3_banks:                 ; R0-R7
    .byte $00,$02,$04,$05,$06,$07,$00,$01

.segment "VECTORS"
    .word nmi
    .word reset
    .word irq
