;---------------------------------------------------------------------------------------
; sr: MOVE to CCR/SR, MOVE from SR, ANDI/ORI/EORI to SR, MOVE USP, dropping to user
; mode, and the privilege violation (vector 8) every privileged form raises there.
; Test ids $07xx. Runs in supervisor mode with SR = $27xx on entry and exit.
;---------------------------------------------------------------------------------------
; Drop to user mode (SR $0700), USP = USER_SP.
TO_USER macro
        lea     (USER_SP).l,a0
        move.l  a0,usp
        andi    #$dfff,sr               ; clear S only
        endm

; Check the upper byte of SR (T, S, I2-I0) -- the CCR is clobbered by the handler.
CHECK_SYS macro ; value of SR & $ff00
        move.w  sr,d0
        LDI     $0000ff00,d1
        and.l   d1,d0
        CHECK_L d0,\1
        endm

sr_tests:
        TEST    $0700                   ; MOVE Dn,CCR: low five bits only
        LDI     $0000ff15,d0
        move.w  d0,ccr
        CHECK_SR $2715                  ; (every check macro changes the CCR itself)

        TEST    $0701                   ; MOVE Dn,SR and MOVE SR,Dn (reserved bits read 0)
        LDI     $000027ff,d0            ; reserved bits set in the source
        move.w  d0,sr
        CHECK_SR $271f
        LDI     $00002300,d0
        move.w  d0,sr
        CHECK_SR $2300

        TEST    $0702                   ; ORI / ANDI / EORI to SR
        LDI     $00002301,d0
        move.w  d0,sr
        ori     #$0405,sr               ; $2301 -> $2705
        CHECK_SR $2705
        LDI     $00002705,d0
        move.w  d0,sr
        andi    #$fafe,sr               ; $2705 -> $2204
        CHECK_SR $2204
        LDI     $00002204,d0
        move.w  d0,sr
        eori    #$0504,sr               ; $2204 -> $2700
        CHECK_SR $2700

        TEST    $0703                   ; MOVE An,USP / MOVE USP,An
        lea     ($00012344).l,a0
        move.l  a0,usp
        move.l  usp,a1
        CHECK_A a1,$00012344

        TEST    $0704                   ; ANDI to SR clears S: user mode, A7 is now USP
        move.l  a7,d3                   ; SSP
        TO_USER
        CHECK_SYS $0700
        CHECK_A a7,USER_SP
        move.w  sr,d0                   ; MOVE from SR is not privileged on the 68000

        TEST    $0705                   ; privileged in user mode: MOVE to SR
        EXPECT_EXC 8,.p1
        move.w  d0,sr
        TEST_FAIL
.p1:
        CHECK_TAKEN
        CHECK_SYS $2700                 ; entry: S set, mask kept
        move.l  a7,d4                   ; frame dropped: SSP back where it was
        cmp.l   d3,d4
        beq.s   .p1_sp
        TEST_FAIL
.p1_sp:

        TEST    $0706                   ; ANDI to SR
        TO_USER
        EXPECT_EXC 8,.p2
        andi    #$ffff,sr
        TEST_FAIL
.p2:
        CHECK_TAKEN

        TEST    $0707                   ; ORI to SR
        TO_USER
        EXPECT_EXC 8,.p3
        ori     #$2000,sr
        TEST_FAIL
.p3:
        CHECK_TAKEN
        CHECK_SYS $2700

        TEST    $0708                   ; EORI to SR
        TO_USER
        EXPECT_EXC 8,.p4
        eori    #$2000,sr
        TEST_FAIL
.p4:
        CHECK_TAKEN

        TEST    $0709                   ; MOVE An,USP
        TO_USER
        EXPECT_EXC 8,.p5
        move.l  a0,usp
        TEST_FAIL
.p5:
        CHECK_TAKEN

        TEST    $070a                   ; RTE
        TO_USER
        EXPECT_EXC 8,.p6
        rte
        TEST_FAIL
.p6:
        CHECK_TAKEN
        CHECK_SYS $2700
        moveq   #-2,d5                  ; no exception expected from here on
