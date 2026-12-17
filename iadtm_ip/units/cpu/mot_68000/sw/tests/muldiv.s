; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; muldiv: MULU/MULS/DIVU/DIVS <ea>,Dn with Dn, #<data> and memory sources -- products,
; {remainder, quotient} packing, signed truncation and remainder sign, overflow
; (V set, Dn unchanged), divide by zero (vector 5, C cleared, next PC stacked), flags
; (X untouched), and illegal/address-error EAs. Expected values come from a Python
; model of the Programmer's Reference Manual rules. Test ids $0Exx. CCR = X N Z V C.
;---------------------------------------------------------------------------------------
muldiv_tests:
        TEST    $0e00                   ; MULU: 16 x 16 -> 32, Dn's high word ignored
        LDI     $0000ffff,d0
        LDI     $0000ffff,d1
        SETCCR  $13
        mulu    d1,d0
        CHECK_CCR $18                   ; X kept, N, V/C clear
        CHECK_L d0,$fffe0001
        LDI     $12340002,d0
        mulu    #3,d0
        CHECK_L d0,$00000006
        moveq   #5,d0
        moveq   #0,d1
        SETCCR  $00
        mulu    d1,d0
        CHECK_CCR $04

        TEST    $0e01                   ; MULS: signed
        LDI     $0000fffe,d0
        SETCCR  $00
        muls    #3,d0
        CHECK_CCR $08
        CHECK_L d0,$fffffffa
        lea     (SCRATCH).l,a0
        move.w  #$8000,(a0)
        LDI     $00008000,d0
        muls    (a0),d0                 ; memory source
        CHECK_L d0,$40000000

        TEST    $0e02                   ; DIVU: {remainder, quotient}
        moveq   #100,d0
        SETCCR  $10
        divu    #7,d0
        CHECK_CCR $10
        CHECK_L d0,$0002000e
        LDI     $0000ffff,d0
        move.w  #1,(a0)
        SETCCR  $00
        divu    (a0),d0                 ; memory source; quotient $ffff: N
        CHECK_CCR $08
        CHECK_L d0,$0000ffff

        TEST    $0e03                   ; DIVU overflow: N=1 Z=0 V=1 C=0, Dn unchanged
        moveq   #-1,d0                  ; (N and Z are undefined in the manual; this is
        LDI     $0000ffff,d1            ; MAME's 68000 and the SingleStepTests vectors)
        SETCCR  $0d                     ; N, Z, C set going in
        divu    d1,d0
        CHECK_CCR $0a
        CHECK_L d0,$ffffffff

        TEST    $0e04                   ; DIVS: truncation toward zero, remainder sign = dividend's
        LDI     $ffffff9c,d0            ; -100
        divs    #7,d0
        CHECK_L d0,$fffefff2            ; r -2, q -14
        moveq   #100,d0
        divs    #-7,d0
        CHECK_L d0,$0002fff2            ; r 2, q -14
        LDI     $ffffff9c,d0
        SETCCR  $00
        divs    #-7,d0
        CHECK_CCR $00
        CHECK_L d0,$fffe000e            ; r -2, q 14
        LDI     $ffff8000,d0            ; -32768 / 1 fits
        divs    #1,d0
        CHECK_L d0,$00008000

        TEST    $0e05                   ; DIVS overflow: 32768/1 and $80000000/-1
        LDI     $00008000,d0
        SETCCR  $00
        divs    #1,d0
        CHECK_CCR $0a                   ; N=1 Z=0 V=1 C=0, as for DIVU
        CHECK_L d0,$00008000
        LDI     $80000000,d0
        SETCCR  $04
        divs    #-1,d0
        CHECK_CCR $0a
        CHECK_L d0,$80000000

        TEST    $0e06                   ; divide by zero: vector 5, C cleared, next PC stacked
        moveq   #100,d0
        moveq   #0,d1
        EXPECT_EXC 5,0                  ; RTE returns to the next instruction
        SETCCR  $01
        divu    d1,d0
        move.w  sr,d2                   ; SR as RTE restored it: the one stacked
        CHECK_TAKEN
        moveq   #1,d3
        and.l   d3,d2
        CHECK_L d2,0                    ; C was cleared
        CHECK_L d0,100                  ; Dn unchanged
        EXPECT_EXC 5,0
        divs    #0,d0
        CHECK_TAKEN

        TEST    $0e07                   ; illegal and address-error EAs
        EXPECT_EXC 4,.i1
        dc.w    $80c8                   ; DIVU A0,D0
        TEST_FAIL
.i1:    CHECK_TAKEN
        lea     (SCRATCH+1).l,a1
        EXPECT_EXC 3,.ae
        mulu    (a1),d0
        TEST_FAIL
.ae:    CHECK_TAKEN
        NO_EXC
