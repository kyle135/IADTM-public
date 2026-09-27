;---------------------------------------------------------------------------------------
; exc: TRAP #2-#15, TRAPV, CHK (every source form, both bounds, N flag), ILLEGAL and
; Line A/F, address error (odd JMP target, odd CHK operand), bus error (data and
; fetch), and trace. TRAP #0/#1 are the harness's pass/fail. Test ids $08xx.
;---------------------------------------------------------------------------------------
NO_EXC  macro
        moveq   #-2,d5
        endm

CHECK_NOT_TAKEN macro
        moveq   #-2,d6
        cmp.l   d6,d5
        beq.s   .ok\@
        TEST_FAIL
.ok\@:
        endm

exc_tests:
        TEST    $0800                   ; TRAP #2-#15: vectors 34-47, RTE to the next instruction
        rept    14
        EXPECT_EXC REPTN+34,0
        trap    #REPTN+2
        CHECK_TAKEN
        endr

        TEST    $0801                   ; TRAPV: traps only with V set
        EXPECT_EXC 7,0                  ; (before SETCCR: EXPECT_EXC's MOVEQ changes flags)
        SETCCR  $02
        trapv
        CHECK_TAKEN
        NO_EXC
        SETCCR  $00
        trapv
        CHECK_NOT_TAKEN

        TEST    $0802                   ; CHK Dm,Dn: Dn < 0 traps with N=1, Dn > bound with N=0
        moveq   #10,d1
        moveq   #-1,d0
        EXPECT_EXC 6,0
        SETCCR  $00                     ; N=0 going in
        chk     d1,d0
        move.w  sr,d2                   ; the SR RTE restored: the one CHK stacked
        CHECK_TAKEN
        moveq   #8,d3
        and.l   d3,d2
        CHECK_L d2,8
        moveq   #11,d0
        EXPECT_EXC 6,0
        SETCCR  $08                     ; N=1 going in
        chk     d1,d0
        move.w  sr,d2
        CHECK_TAKEN
        moveq   #8,d3
        and.l   d3,d2
        CHECK_L d2,0
        NO_EXC                          ; bound and 0 are in bounds
        moveq   #10,d0
        chk     d1,d0
        moveq   #0,d0
        chk     d1,d0
        CHECK_NOT_TAKEN

        TEST    $0803                   ; CHK #imm
        moveq   #101,d0
        EXPECT_EXC 6,0
        chk     #100,d0
        CHECK_TAKEN
        NO_EXC
        moveq   #100,d0
        chk     #100,d0
        CHECK_NOT_TAKEN

        TEST    $0804                   ; CHK from memory: (An), (An)+, -(An), (d16,An), abs, PC-relative
        lea     (.chk_data,pc),a0
        moveq   #50,d0
        NO_EXC
        chk     (a0),d0                 ; 50 <= 100
        chk     (a0)+,d0                ; 50 <= 100, A0 -> +2
        CHECK_NOT_TAKEN
        EXPECT_EXC 6,0
        chk     (a0),d0                 ; 50 > 5
        CHECK_TAKEN
        NO_EXC
        chk     -(a0),d0                ; A0 back to .chk_data: reads 100, in bounds
        CHECK_NOT_TAKEN
        CHECK_A a0,.chk_data
        lea     (.chk_data,pc),a1
        EXPECT_EXC 6,0
        chk     (2,a1),d0               ; 50 > 5
        CHECK_TAKEN
        EXPECT_EXC 6,0
        chk     (.chk_data+2).l,d0      ; 50 > 5
        CHECK_TAKEN
        EXPECT_EXC 6,0
        chk     (.chk_data+2,pc),d0     ; 50 > 5
        CHECK_TAKEN
        NO_EXC
        chk     (.chk_data,pc),d0       ; 50 <= 100
        CHECK_NOT_TAKEN
        bra.s   .chk_done
.chk_data:
        dc.w    100,5
.chk_done:

        TEST    $0805                   ; ILLEGAL, Line A, Line F: continue past them
        EXPECT_EXC 4,.ill
        illegal
        TEST_FAIL
.ill:
        CHECK_TAKEN
        EXPECT_EXC 10,.linea
        dc.w    $a123
        TEST_FAIL
.linea:
        CHECK_TAKEN
        EXPECT_EXC 11,.linef
        dc.w    $f456
        TEST_FAIL
.linef:
        CHECK_TAKEN

        TEST    $0806                   ; address error: odd JMP target, odd CHK operand
        lea     ($00001001).l,a0
        EXPECT_EXC 3,.ae1
        jmp     (a0)
        TEST_FAIL
.ae1:
        CHECK_TAKEN
        moveq   #0,d0
        EXPECT_EXC 3,.ae2
        chk     (a0),d0
        TEST_FAIL
.ae2:
        CHECK_TAKEN

        TEST    $0807                   ; bus error: data read, then instruction fetch
        moveq   #0,d0
        EXPECT_EXC 2,.be1
        chk     (UNMAPPED).l,d0
        TEST_FAIL
.be1:
        CHECK_TAKEN
        EXPECT_EXC 2,.be2
        jmp     (UNMAPPED).l
        TEST_FAIL
.be2:
        CHECK_TAKEN

        TEST    $0808                   ; trace: the instruction after T is set is traced
        LDI     $0000a700,d0
        EXPECT_EXC 9,.traced
        move.w  d0,sr
        nop
        TEST_FAIL
.traced:
        CHECK_TAKEN
        move.w  sr,d0                   ; T cleared by the exception
        LDI     $0000ff00,d1
        and.l   d1,d0
        CHECK_L d0,$2700
        NO_EXC
