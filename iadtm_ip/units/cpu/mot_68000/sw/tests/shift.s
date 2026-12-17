; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; shift: register-form ASL/ASR/LSL/LSR/ROL/ROR/ROXL/ROXR with immediate and Dn counts,
; including zero and modulo-64 counts. Test ids $04xx. CCR values are X N Z V C.
;---------------------------------------------------------------------------------------
shift_tests:
        TEST    $0400                   ; ASL.B #1: sign change sets V
        moveq   #$40,d0
        SETCCR  $00
        asl.b   #1,d0
        CHECK_CCR $0a
        CHECK_L d0,$00000080

        TEST    $0401                   ; ASL.L #2: ones out (C/X), sign changed (V), zero
        LDI     $c0000000,d0
        SETCCR  $00
        asl.l   #2,d0
        CHECK_CCR $17
        CHECK_L d0,0

        TEST    $0402                   ; ASR.W #3: sign fills, V always clear
        LDI     $00008008,d0
        SETCCR  $00
        asr.w   #3,d0
        CHECK_CCR $08
        CHECK_L d0,$0000f001

        TEST    $0403                   ; LSR.L #1 of 1
        moveq   #1,d0
        SETCCR  $00
        lsr.l   #1,d0
        CHECK_CCR $15
        CHECK_L d0,0

        TEST    $0404                   ; LSL.W by 17 (Dn): everything shifted out
        moveq   #17,d1
        moveq   #1,d0
        SETCCR  $00
        lsl.w   d1,d0
        CHECK_CCR $04
        CHECK_L d0,0

        TEST    $0405                   ; zero count (0 and 64): C cleared, X kept, value kept
        moveq   #0,d1
        LDI     $80000000,d0
        SETCCR  $11
        lsl.l   d1,d0
        CHECK_CCR $18
        CHECK_L d0,$80000000
        moveq   #64,d1
        SETCCR  $11
        asr.l   d1,d0
        CHECK_CCR $18
        CHECK_L d0,$80000000

        TEST    $0406                   ; ASL.L by 31 (Dn): V from the sign change
        moveq   #1,d0
        moveq   #31,d1
        SETCCR  $00
        asl.l   d1,d0
        CHECK_CCR $0a
        CHECK_L d0,$80000000

        TEST    $0407                   ; ROL.B #1: X untouched, C = bit rotated out
        moveq   #-127,d0                ; $ffffff81
        SETCCR  $10
        rol.b   #1,d0
        CHECK_CCR $11
        CHECK_L d0,$ffffff03

        TEST    $0408                   ; ROR.L #4
        LDI     $12345678,d0
        SETCCR  $00
        ror.l   #4,d0
        CHECK_CCR $09
        CHECK_L d0,$81234567

        TEST    $0409                   ; ROXL.W #1: X rotates in, the bit out goes to X and C
        LDI     $00008000,d0
        SETCCR  $10
        roxl.w  #1,d0
        CHECK_CCR $11
        CHECK_L d0,$00000001

        TEST    $040a                   ; ROXR by zero (Dn): C = X, value kept
        moveq   #0,d1
        moveq   #0,d0
        SETCCR  $10
        roxr.b  d1,d0
        CHECK_CCR $15
        CHECK_L d0,0

        TEST    $040b                   ; ROXR.L #1: X into bit 31
        moveq   #2,d0
        SETCCR  $10
        roxr.l  #1,d0
        CHECK_CCR $08
        CHECK_L d0,$80000001

        TEST    $040c                   ; ROL/ROR by Dn: a zero count clears C (X kept); a
        moveq   #0,d1                   ; multiple of the size keeps the data, and C is the
        LDI     $00000081,d0            ; last bit out (bit 0 for ROL, the MSB for ROR)
        SETCCR  $1f
        rol.b   d1,d0                   ; count 0
        CHECK_CCR $18
        CHECK_L d0,$81
        moveq   #8,d1
        LDI     $00000080,d0
        SETCCR  $00
        rol.b   d1,d0                   ; by 8: C = bit 0
        CHECK_CCR $08
        CHECK_L d0,$80
        moveq   #1,d0
        SETCCR  $00
        ror.b   d1,d0                   ; by 8: C = bit 7
        CHECK_CCR $00
        CHECK_L d0,1
        moveq   #16,d1
        LDI     $00008000,d0
        SETCCR  $00
        ror.w   d1,d0                   ; by 16: C = bit 15
        CHECK_CCR $09
        moveq   #32,d1
        moveq   #1,d0
        SETCCR  $00
        rol.l   d1,d0                   ; by 32: C = bit 0
        CHECK_CCR $01
        CHECK_L d0,1
        moveq   #64,d1
        moveq   #1,d0
        SETCCR  $1f
        ror.l   d1,d0                   ; by 64: the count is taken modulo 64, so zero
        CHECK_CCR $10
