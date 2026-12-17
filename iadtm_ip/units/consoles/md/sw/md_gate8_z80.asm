; Author: Kyle D. Gilsdorf
; --------------------------------------------------------------------------------------
; Mega Drive Gate 8 Z80 program (self-written; assembled with sw/z80asm.py): a small sound
; driver for sw/md_gate8.s. It waits for the YM2612's busy bit before every register
; write, and paces DAC samples with timer A. Mailbox at the top of Z80 RAM:
;
;   $1F00  CMD    the 68000 writes a command; the Z80 clears it as it starts
;                   1  64 DAC samples, 8 FM samples each, on both sides
;                   2  channel 1 plays a sine on the left: 128 samples a period
;                   3  as 1, on the right only
;   $1F01  DONE   the command, once finished
; --------------------------------------------------------------------------------------

CMD      equ $1F00
DONE     equ $1F01
YM_A0    equ $4000
YM_D0    equ $4001
YM_A1    equ $4002
YM_D1    equ $4003

        org $0000
        di
        ld sp,$1F00
        xor a
        ld (CMD),a
        ld (DONE),a
main:   ld a,(CMD)
        or a
        jr z,main
        ld c,a
        xor a
        ld (CMD),a
        ld a,c
        cp 2
        jr z,.tone
        ld d,$C0                ; command 1: both sides
        cp 1
        jr z,.dac
        ld d,$40                ; command 3: right
.dac:   push bc
        call dac
        pop bc
        jr .done
.tone:  push bc
        ld hl,tone_regs
        call regs
        pop bc
.done:  ld a,c
        ld (DONE),a
        jr main

; Wait until the YM2612 is not busy.
wait:   ld a,(YM_A0)
        rlca
        jr c,wait
        ret

; Part I register D = E.
reg:    call wait
        ld a,d
        ld (YM_A0),a
        ld a,e
        ld (YM_D0),a
        ret

; Part I registers from the pairs at HL, up to a register of $FF.
regs:   ld a,(hl)
        cp $FF
        ret z
        ld d,a
        inc hl
        ld e,(hl)
        inc hl
        call reg
        jr regs

; 64 DAC samples at timer A's pace, channel 6 panned by D.
dac:    call wait
        ld a,$B6
        ld (YM_A1),a
        ld a,d
        ld (YM_D1),a
        ld hl,dac_regs
        call regs
        ld hl,samples
        ld b,64
.next:  ld a,(YM_A0)            ; timer A's flag
        rrca
        jr nc,.next
        ld d,$2A
        ld e,(hl)
        inc hl
        call reg
        ld d,$27                ; clear the flag, keep running
        ld e,$15
        call reg
        djnz .next
.last:  ld a,(YM_A0)            ; the last sample's 8
        rrca
        jr nc,.last
        ld d,$27
        ld e,$10
        call reg
        ld d,$2B
        ld e,$00
        call reg
        ret

dac_regs:
        db $2A,$80              ; zero
        db $2B,$80              ; DAC on
        db $24,$FE              ; timer A N = 1016: 8 samples
        db $25,$00
        db $27,$15
        db $FF

tone_regs:
        db $22,$00              ; LFO off
        db $27,$00
        db $28,$00              ; key off
        db $B0,$07              ; algorithm 7, no feedback
        db $B4,$80              ; left
        db $30,$01              ; operator 1 alone: multiple 1, level 0, instant attack
        db $40,$00
        db $50,$1F
        db $60,$00
        db $70,$00
        db $80,$0F
        db $90,$00
        db $A4,$24              ; block 4, FNUM $400: a phase step of 8,192
        db $A0,$00
        db $28,$10              ; key on operator 1
        db $FF

samples:                        ; (37 i + 11) mod 256, i = 0-63
        db $0B,$30,$55,$7A,$9F,$C4,$E9,$0E
        db $33,$58,$7D,$A2,$C7,$EC,$11,$36
        db $5B,$80,$A5,$CA,$EF,$14,$39,$5E
        db $83,$A8,$CD,$F2,$17,$3C,$61,$86
        db $AB,$D0,$F5,$1A,$3F,$64,$89,$AE
        db $D3,$F8,$1D,$42,$67,$8C,$B1,$D6
        db $FB,$20,$45,$6A,$8F,$B4,$D9,$FE
        db $23,$48,$6D,$92,$B7,$DC,$01,$26
