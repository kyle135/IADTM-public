; Author: Kyle D. Gilsdorf
; Deterministic MMC3 integration fixture for Gate R.
;
; The ROM runs entirely from MMC3's fixed $E000 bank. It verifies all four PRG
; windows in both PRG modes, reads all eight mapped 1 KB CHR windows through
; PPUDATA in both CHR modes, then enables rendering and handles a scanline IRQ.
; Milestones are reported as CPU writes to $0002-$0006 for the top-level BFM.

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

.macro check_prg address, expected
    lda address
    cmp #expected
    beq :+
    jmp fail
:
.endmacro

.macro check_chr address_hi, expected
    lda #address_hi
    sta $2006
    lda #$00
    sta $2006
    lda $2007             ; prime PPUDATA buffer
    lda $2007
    cmp #expected
    beq :+
    jmp fail
:
.endmacro

reset:
    sei
    cld
    ldx #$FF
    txs

    lda #$40
    sta $4017             ; inhibit APU frame IRQ
    lda #$00
    sta $2000
    sta $2001
    sta $E000             ; disable and acknowledge MMC3 IRQ
    lda #$40
    sta $0002             ; reset/boot progress

    ; PRG mode 0: R6=1, R7=0 -> banks 1,0,2,3.
    lda #$06
    sta $8000
    lda #$01
    sta $8001
    lda #$07
    sta $8000
    lda #$00
    sta $8001
    check_prg $8000, $B1
    check_prg $A000, $B0
    check_prg $C000, $B2
    check_prg $E000, $B3

    ; PRG mode 1: fixed-second-last,R7,R6,last -> banks 2,0,1,3.
    lda #$46
    sta $8000
    check_prg $8000, $B2
    check_prg $A000, $B0
    check_prg $C000, $B1
    check_prg $E000, $B3
    lda #$41
    sta $0003

    ; R0-R5 map logical CHR windows to physical 1 KB banks 0-7.
    lda #$00
    sta $8000
    lda #$00
    sta $8001
    lda #$01
    sta $8000
    lda #$02
    sta $8001
    lda #$02
    sta $8000
    lda #$04
    sta $8001
    lda #$03
    sta $8000
    lda #$05
    sta $8001
    lda #$04
    sta $8000
    lda #$06
    sta $8001
    lda #$05
    sta $8000
    lda #$07
    sta $8001
    lda #$01
    sta $A000             ; horizontal mirroring

    check_chr $00, $C0
    check_chr $04, $C1
    check_chr $08, $C2
    check_chr $0C, $C3
    check_chr $10, $C4
    check_chr $14, $C5
    check_chr $18, $C6
    check_chr $1C, $C7
    lda #$42
    sta $0004

    lda #$85              ; CHR mode 1, preserve R5 selection/data
    sta $8000
    check_chr $00, $C4
    check_chr $04, $C5
    check_chr $08, $C6
    check_chr $0C, $C7
    check_chr $10, $C0
    check_chr $14, $C1
    check_chr $18, $C2
    check_chr $1C, $C3
    lda #$43
    sta $0005

    ; Generate qualified A12 rises from background fetches. Latch 1 triggers
    ; after the reload edge and the following scanline edge.
    lda #$01
    sta $C000
    sta $C001
    lda #$10
    sta $2000             ; background pattern table at $1000 (A12 high)
    lda #$08
    sta $2001             ; enable background rendering
    sta $E001             ; enable MMC3 IRQ
    cli

wait_for_irq:
    jmp wait_for_irq

irq:
    lda #$00
    sta $E000             ; acknowledge before reporting success
    lda #$44
    sta $0006
irq_done:
    jmp irq_done

nmi:
    jmp nmi

fail:
    lda #$EE
    sta $000F
fail_loop:
    jmp fail_loop

.segment "VECTORS"
    .word nmi
    .word reset
    .word irq