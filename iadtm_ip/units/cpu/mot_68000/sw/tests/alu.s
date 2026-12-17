; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; alu: register-direct ADD/SUB/CMP/AND/OR/EOR/NOT/NEG/CLR/TST, ADDQ/SUBQ on Dn and An,
; ADDA/SUBA/CMPA, ADDX/SUBX/NEGX. Test ids $03xx. CCR values are X N Z V C.
;---------------------------------------------------------------------------------------
alu_tests:
        TEST    $0300                   ; ADD.B signed overflow: $7f + 1
        moveq   #$7f,d0
        moveq   #1,d1
        SETCCR  $00
        add.b   d1,d0
        CHECK_CCR $0a
        CHECK_L d0,$00000080

        TEST    $0301                   ; ADD.W carry out: $ffff + 1, upper word kept
        LDI     $1234ffff,d0
        moveq   #1,d1
        SETCCR  $00
        add.w   d1,d0
        CHECK_CCR $15
        CHECK_L d0,$12340000

        TEST    $0302                   ; ADD.L overflow
        LDI     $7fffffff,d0
        moveq   #1,d1
        SETCCR  $00
        add.l   d1,d0
        CHECK_CCR $0a
        CHECK_L d0,$80000000

        TEST    $0303                   ; SUB.B borrow: 0 - 1
        moveq   #0,d0
        moveq   #1,d1
        SETCCR  $00
        sub.b   d1,d0
        CHECK_CCR $19
        CHECK_L d0,$000000ff

        TEST    $0304                   ; SUB.L overflow: $80000000 - 1
        LDI     $80000000,d0
        moveq   #1,d1
        SETCCR  $00
        sub.l   d1,d0
        CHECK_CCR $02
        CHECK_L d0,$7fffffff

        TEST    $0305                   ; CMP.L: 5 - 7, X untouched, operand kept
        moveq   #5,d0
        moveq   #7,d1
        SETCCR  $10
        cmp.l   d1,d0
        CHECK_CCR $19
        CHECK_L d0,5

        TEST    $0306                   ; CMP.W equal low words
        LDI     $12340005,d0
        LDI     $99990005,d1
        SETCCR  $00
        cmp.w   d1,d0
        CHECK_CCR $04

        TEST    $0307                   ; AND.L: V/C cleared, X kept
        LDI     $f0f0f0f0,d0
        LDI     $ff00ff00,d1
        SETCCR  $13
        and.l   d1,d0
        CHECK_CCR $18
        CHECK_L d0,$f000f000

        TEST    $0308                   ; OR.B zero result
        LDI     $12345600,d0
        moveq   #0,d1
        SETCCR  $0b
        or.b    d1,d0
        CHECK_CCR $04
        CHECK_L d0,$12345600

        TEST    $0309                   ; EOR.W Dn,Dn
        LDI     $0000ffff,d0
        LDI     $00005555,d1
        SETCCR  $00
        eor.w   d1,d0
        CHECK_CCR $08
        CHECK_L d0,$0000aaaa

        TEST    $030a                   ; NOT.B
        LDI     $123456f0,d0
        SETCCR  $00
        not.b   d0
        CHECK_CCR $00
        CHECK_L d0,$1234560f

        TEST    $030b                   ; NEG.L: 1 -> -1 (borrow), 0 -> 0, $80 byte overflow
        moveq   #1,d0
        SETCCR  $00
        neg.l   d0
        CHECK_CCR $19
        CHECK_L d0,$ffffffff
        moveq   #0,d0
        SETCCR  $1f
        neg.l   d0
        CHECK_CCR $04
        moveq   #-128,d0
        SETCCR  $00
        neg.b   d0
        CHECK_CCR $1b
        CHECK_L d0,$ffffff80

        TEST    $030c                   ; CLR.W: upper word kept, X kept
        LDI     $12345678,d0
        SETCCR  $1f
        clr.w   d0
        CHECK_CCR $14
        CHECK_L d0,$12340000

        TEST    $030d                   ; TST.L negative
        LDI     $80000000,d0
        SETCCR  $13
        tst.l   d0
        CHECK_CCR $18

        TEST    $030e                   ; ADDQ.L #8 carry to zero, SUBQ.W #1 borrow
        moveq   #-8,d0
        SETCCR  $00
        addq.l  #8,d0
        CHECK_CCR $15
        CHECK_L d0,0
        moveq   #0,d0
        SETCCR  $00
        subq.w  #1,d0
        CHECK_CCR $19
        CHECK_L d0,$0000ffff

        TEST    $030f                   ; ADDQ/SUBQ on An: whole register, flags untouched
        lea     ($0000fffe).l,a0
        SETCCR  $1f
        addq.w  #4,a0
        CHECK_CCR $1f
        CHECK_A a0,$00010002
        subq.l  #1,a0
        CHECK_A a0,$00010001

        TEST    $0310                   ; ADDA.W sign-extends, SUBA.L; flags untouched
        LDI     $0000ffff,d0
        lea     ($1000).l,a0
        SETCCR  $1f
        adda.w  d0,a0
        CHECK_CCR $1f
        CHECK_A a0,$00000fff
        LDI     $00000100,d1
        suba.l  d1,a0
        CHECK_A a0,$00000eff

        TEST    $0311                   ; CMPA.W: -1 (sign-extended) vs $ffffffff, X kept
        lea     ($ffffffff).l,a0
        LDI     $0000ffff,d0
        SETCCR  $10
        cmpa.w  d0,a0
        CHECK_CCR $14

        TEST    $0312                   ; ADDX.L with X in
        moveq   #1,d0
        moveq   #2,d1
        SETCCR  $10
        addx.l  d1,d0
        CHECK_CCR $00
        CHECK_L d0,4

        TEST    $0313                   ; ADDX: a zero result leaves Z as it was
        moveq   #0,d0
        moveq   #0,d1
        SETCCR  $04
        addx.l  d1,d0
        CHECK_CCR $04
        SETCCR  $00
        addx.l  d1,d0
        CHECK_CCR $00

        TEST    $0314                   ; ADDX.B carry out
        moveq   #-1,d0
        moveq   #0,d1
        SETCCR  $10
        addx.b  d1,d0
        CHECK_CCR $11
        CHECK_L d0,$ffffff00

        TEST    $0315                   ; SUBX.L with X in
        moveq   #5,d0
        moveq   #2,d1
        SETCCR  $10
        subx.l  d1,d0
        CHECK_CCR $00
        CHECK_L d0,2

        TEST    $0316                   ; NEGX.B: 0 - 0 - X
        moveq   #0,d0
        SETCCR  $10
        negx.b  d0
        CHECK_CCR $19
        CHECK_L d0,$000000ff
