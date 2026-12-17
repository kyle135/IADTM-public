; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; smoke: the harness itself -- constants, the check macros, an expected trap
; returning with RTE, and one continuing at a label.
;---------------------------------------------------------------------------------------
smoke:
        TEST    $0100
        moveq   #42,d0
        CHECK_L d0,42
        LDI     $12345678,d1
        CHECK_L d1,$12345678
        CHECK_W d1,$5678
        lea     ($00ABCDEF).l,a0
        CHECK_A a0,$00ABCDEF

        TEST    $0101                   ; TRAP #2 (vector 34), handler returns with RTE
        EXPECT_EXC 34,0
        trap    #2
        CHECK_TAKEN

        TEST    $0102                   ; ILLEGAL (vector 4) continues at a label
        EXPECT_EXC 4,.after_illegal
        illegal
        TEST_FAIL
.after_illegal:
        CHECK_TAKEN
