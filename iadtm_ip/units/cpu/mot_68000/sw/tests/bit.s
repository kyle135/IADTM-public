; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; bit: BTST/BSET/BCLR/BCHG on Dn with dynamic (Dn) and static (#n) bit numbers
; (modulo 32), Scc Dn, TAS Dn. Test ids $05xx. CCR values are X N Z V C.
;---------------------------------------------------------------------------------------
bit_tests:
        TEST    $0500                   ; BTST dynamic: only Z changes
        moveq   #5,d1
        moveq   #$20,d0
        SETCCR  $1f
        btst    d1,d0
        CHECK_CCR $1b
        moveq   #37,d1                  ; 37 mod 32 = 5
        SETCCR  $00
        btst    d1,d0
        CHECK_CCR $00
        moveq   #4,d1
        SETCCR  $00
        btst    d1,d0
        CHECK_CCR $04
        CHECK_L d0,$20

        TEST    $0501                   ; BSET / BCLR / BCHG dynamic
        moveq   #31,d1
        moveq   #0,d0
        SETCCR  $00
        bset    d1,d0
        CHECK_CCR $04
        CHECK_L d0,$80000000
        SETCCR  $00
        bclr    d1,d0
        CHECK_CCR $00
        CHECK_L d0,0
        moveq   #0,d1
        moveq   #1,d0
        SETCCR  $00
        bchg    d1,d0
        CHECK_CCR $00
        CHECK_L d0,0

        TEST    $0502                   ; static bit numbers
        moveq   #0,d0
        SETCCR  $00
        bset    #16,d0
        CHECK_CCR $04
        CHECK_L d0,$00010000
        SETCCR  $00
        btst    #16,d0
        CHECK_CCR $00
        SETCCR  $00
        bchg    #1,d0
        CHECK_CCR $04
        CHECK_L d0,$00010002
        SETCCR  $00
        bclr    #16,d0
        CHECK_CCR $00
        CHECK_L d0,$00000002

        TEST    $0503                   ; Scc Dn: low byte $ff/$00, flags untouched
        LDI     $12345600,d0
        SETCCR  $04
        seq     d0
        CHECK_CCR $04
        CHECK_L d0,$123456ff
        SETCCR  $04
        sne     d0
        CHECK_L d0,$12345600
        SETCCR  $00
        shi     d0
        CHECK_L d0,$123456ff
        SETCCR  $01
        shi     d0
        CHECK_L d0,$12345600
        st      d0
        CHECK_L d0,$123456ff
        sf      d0
        CHECK_L d0,$12345600

        TEST    $0504                   ; TAS Dn: flags from the byte read, then bit 7 set
        moveq   #0,d0
        SETCCR  $03
        tas     d0
        CHECK_CCR $04
        CHECK_L d0,$00000080
        SETCCR  $00
        tas     d0
        CHECK_CCR $08
        CHECK_L d0,$00000080
