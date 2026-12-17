; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; move: MOVEQ, register-direct MOVE/MOVEA (B/W/L), SWAP, EXG, EXT, and LEA in every
; control addressing mode. Test ids $02xx. CCR values are X N Z V C.
;---------------------------------------------------------------------------------------
move_tests:
        TEST    $0200                   ; MOVEQ: sign-extends; N/Z set, V/C clear, X kept
        SETCCR  $1f
        moveq   #-1,d0
        CHECK_CCR $18
        CHECK_L d0,$ffffffff
        SETCCR  $00
        moveq   #0,d0
        CHECK_CCR $04
        moveq   #$7f,d1
        CHECK_L d1,$0000007f

        TEST    $0201                   ; MOVE.B: low byte only
        LDI     $11223344,d0
        LDI     $aabbccdd,d1
        SETCCR  $10
        move.b  d0,d1
        CHECK_CCR $10
        CHECK_L d1,$aabbcc44

        TEST    $0202                   ; MOVE.W: low word, N from bit 15
        LDI     $1234ff80,d0
        LDI     $aabbccdd,d1
        SETCCR  $00
        move.w  d0,d1
        CHECK_CCR $08
        CHECK_L d1,$aabbff80

        TEST    $0203                   ; MOVE.L zero: Z set, V/C cleared
        moveq   #0,d0
        LDI     $55555555,d1
        SETCCR  $03
        move.l  d0,d1
        CHECK_CCR $04
        CHECK_L d1,0

        TEST    $0204                   ; MOVEA.W sign-extends; flags untouched
        LDI     $0000fffe,d0
        SETCCR  $1f
        movea.w d0,a0
        CHECK_CCR $1f
        CHECK_A a0,$fffffffe

        TEST    $0205                   ; MOVEA.L, MOVE An->Dn (W and L), MOVEA An->An
        LDI     $80001234,d1
        movea.l d1,a1
        CHECK_A a1,$80001234
        move.l  a1,d2
        CHECK_L d2,$80001234
        LDI     $11111111,d3
        move.w  a1,d3
        CHECK_L d3,$11111234
        movea.l a1,a2
        CHECK_A a2,$80001234

        TEST    $0206                   ; SWAP: halves exchanged, N from bit 31
        LDI     $12345678,d0
        SETCCR  $13
        swap    d0
        CHECK_CCR $10
        CHECK_L d0,$56781234
        LDI     $0000ffff,d0
        SETCCR  $00
        swap    d0
        CHECK_CCR $08
        CHECK_L d0,$ffff0000

        TEST    $0207                   ; EXG: all three forms, flags untouched
        moveq   #1,d0
        moveq   #2,d1
        lea     ($11111111).l,a0
        lea     ($22222222).l,a1
        SETCCR  $1f
        exg     d0,d1
        exg     a0,a1
        CHECK_CCR $1f
        CHECK_L d0,2
        CHECK_L d1,1
        CHECK_A a0,$22222222
        CHECK_A a1,$11111111
        exg     d0,a0
        CHECK_L d0,$22222222
        CHECK_A a0,2

        TEST    $0208                   ; EXT.W / EXT.L
        LDI     $123456f0,d0
        SETCCR  $10
        ext.w   d0
        CHECK_CCR $18
        CHECK_L d0,$1234fff0
        LDI     $12347ff0,d1
        SETCCR  $00
        ext.l   d1
        CHECK_CCR $00
        CHECK_L d1,$00007ff0
        LDI     $1234fff0,d1
        SETCCR  $00
        ext.l   d1
        CHECK_CCR $08
        CHECK_L d1,$fffffff0

        TEST    $0209                   ; LEA (d16,An)
        lea     ($1000).l,a0
        lea     ($10,a0),a1
        CHECK_A a1,$1010
        lea     (-$10,a0),a1
        CHECK_A a1,$0ff0

        TEST    $020a                   ; LEA (d8,An,Xn): word/long, data/address index
        moveq   #-4,d0
        lea     (8,a0,d0.w),a2
        CHECK_A a2,$1004
        LDI     $00010000,d1
        lea     (-2,a0,d1.l),a3
        CHECK_A a3,$00010ffe
        lea     (0,a0,d1.w),a3          ; D1.W = 0
        CHECK_A a3,$1000
        lea     (4,a0,a0.l),a4
        CHECK_A a4,$2004

        TEST    $020b                   ; LEA absolute: .W sign-extends, .L
        lea     ($ffff8000).w,a0         ; encodes $8000
        CHECK_A a0,$ffff8000
        lea     ($00018000).l,a0
        CHECK_A a0,$00018000

        TEST    $020c                   ; LEA (d16,PC): base is the extension word
.pc_here:
        lea     (.pc_here,pc),a0
        CHECK_A a0,.pc_here
        lea     (move_tests,pc),a1
        CHECK_A a1,move_tests

        TEST    $020d                   ; LEA (d8,PC,Xn)
        moveq   #4,d0
        lea     (.pc_tgt-4,pc,d0.w),a1
.pc_tgt:
        CHECK_A a1,.pc_tgt
