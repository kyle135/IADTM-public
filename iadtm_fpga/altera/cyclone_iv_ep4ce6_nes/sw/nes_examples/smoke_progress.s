; smoke_progress.s  –  deterministic NES CPU progress smoke test ROM.
;
; Test intent:
;   1. Reset to a known entry point.
;   2. Perform deterministic RAM writes visible on CPU bus.
;   3. Loop forever with instruction fetch progress.
;
; Expected bus-visible write for TB gate:
;   STA $0002 with data $5A soon after reset.

.segment "HEADER"
    .byte $4E,$45,$53,$1A   ; "NES" + MS-DOS EOF
    .byte 2                 ; 2 × 16 KB PRG banks = 32 KB
    .byte 1                 ; 1 × 8 KB CHR bank
    .byte $00               ; mapper 0, horizontal mirror
    .byte $00

.segment "STARTUP"

.segment "CODE"

reset:
    sei
    cld
    ldx #$FF
    txs

    lda #$5A
    sta $0002

    lda #$A5
    sta $0003

main_loop:
    inc $0002
    jmp main_loop

nmi:
    rti

.segment "VECTORS"
    .word nmi
    .word reset
    .word reset
