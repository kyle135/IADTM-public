; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; alu_mem: the ALU family with An, #<data> and memory operands -- <ea>,Dn and
; <ea>,An (ADDA/SUBA/CMPA) sources, Dn,<ea> read-modify-write, the immediates
; (ADDI/SUBI/ANDI/ORI/EORI/CMPI, including 5-word forms), ADDQ/SUBQ, NEG/NEGX/NOT/
; CLR/TST on memory, ANDI/ORI/EORI to CCR, (An)+/-(An) read-modify-write addressing,
; illegal EAs, address/bus errors, and trace. Test ids $0Axx. CCR values X N Z V C.
;---------------------------------------------------------------------------------------
alu_mem_tests:
        TEST    $0a00                   ; <ea>,Dn from memory
        lea     (SCRATCH).l,a0
        move.l  #$00010002,(a0)
        move.l  #$7fffffff,(4,a0)
        moveq   #5,d0
        SETCCR  $00
        add.l   (a0),d0
        CHECK_CCR $00
        CHECK_L d0,$00010007
        moveq   #1,d1
        SETCCR  $00
        add.l   (4,a0),d1
        CHECK_CCR $0a
        CHECK_L d1,$80000000
        LDI     $12340001,d2
        SETCCR  $00
        sub.w   (a0),d2
        CHECK_CCR $04
        CHECK_L d2,$12340000
        LDI     $000000ff,d3
        SETCCR  $10
        and.b   (3,a0),d3
        CHECK_CCR $10
        CHECK_L d3,$00000002
        or.l    (a0),d3
        CHECK_L d3,$00010002
        moveq   #2,d3
        SETCCR  $00
        cmp.w   (2,a0),d3
        CHECK_CCR $04
        move.w  (.pcword,pc),d1
        moveq   #3,d2
        add.w   (.pcword,pc),d2         ; PC-relative source
        CHECK_L d2,$00000103
        bra.s   .pc_done
.pcword:
        dc.w    $0100
.pc_done:

        TEST    $0a01                   ; <ea>,Dn from #<data> and from An
        moveq   #5,d0
        SETCCR  $00
        add.l   #$10,d0
        CHECK_CCR $00
        CHECK_L d0,$15
        lea     ($12345678).l,a1
        add.w   a1,d0
        CHECK_L d0,$0000568d
        SETCCR  $00
        sub.l   a1,d0
        CHECK_CCR $19
        CHECK_L d0,$edcc0015
        SETCCR  $00
        cmp.l   #$edcc0015,d0
        CHECK_CCR $04
        and.w   #$00f0,d0
        CHECK_L d0,$edcc0010
        or.b    #$0f,d0
        CHECK_L d0,$edcc001f

        TEST    $0a02                   ; ADDA/SUBA/CMPA from memory and #<data>
        lea     ($1000).l,a1
        move.w  #$ffff,(a0)
        SETCCR  $1f
        adda.w  (a0),a1                 ; .W sign-extends: -1
        CHECK_CCR $1f
        CHECK_A a1,$00000fff
        adda.l  #$10,a1
        CHECK_A a1,$0000100f
        suba.l  (4,a0),a1
        CHECK_A a1,$80001010
        lea     ($ffffffff).l,a2
        SETCCR  $10
        cmpa.w  (a0),a2
        CHECK_CCR $14

        TEST    $0a03                   ; Dn,<ea> read-modify-write
        lea     (SCRATCH).l,a0
        move.l  #$00000010,(a0)
        moveq   #5,d0
        SETCCR  $00
        add.l   d0,(a0)
        CHECK_CCR $00
        move.l  (a0),d1
        CHECK_L d1,$00000015
        SETCCR  $00
        sub.w   d0,(a0)+                ; $0000 - 5
        CHECK_CCR $19
        CHECK_A a0,SCRATCH+2
        SETCCR  $00
        and.w   d0,-(a0)                ; $fffb & 5
        CHECK_CCR $00
        CHECK_A a0,SCRATCH
        SETCCR  $00
        or.b    d0,(1,a0)
        CHECK_CCR $00
        SETCCR  $00
        eor.l   d0,(a0)
        CHECK_CCR $00
        move.l  (a0),d1
        CHECK_L d1,$00050010

        TEST    $0a04                   ; immediates on memory: EA words after the data
        move.l  #$10000000,($10,a0)
        SETCCR  $00
        addi.l  #$11111111,($10,a0)     ; 4 words
        CHECK_CCR $00
        move.l  ($10,a0),d1
        CHECK_L d1,$21111111
        addi.w  #1,(SCRATCH+$12).l      ; 4 words
        addi.l  #$0eeeeeee,(SCRATCH+$10).l ; 5 words
        move.l  ($10,a0),d1
        CHECK_L d1,$30000000
        SETCCR  $00
        subi.b  #1,($13,a0)
        CHECK_CCR $19
        SETCCR  $00
        andi.w  #$0f0f,($12,a0)
        CHECK_CCR $00
        ori.l   #$00f00000,($10,a0)
        SETCCR  $00
        eori.b  #$ff,($10,a0)
        CHECK_CCR $08
        move.l  ($10,a0),d1
        CHECK_L d1,$cff0000f
        SETCCR  $10
        cmpi.l  #$cff0000f,($10,a0)     ; compare only: X kept, memory unchanged
        CHECK_CCR $14
        move.l  ($10,a0),d1
        CHECK_L d1,$cff0000f

        TEST    $0a05                   ; immediates on Dn
        moveq   #1,d0
        SETCCR  $00
        addi.l  #$ffffffff,d0
        CHECK_CCR $15
        CHECK_L d0,0
        SETCCR  $00
        cmpi.w  #0,d0
        CHECK_CCR $04
        LDI     $12345678,d1
        subi.w  #$0678,d1
        CHECK_L d1,$12345000
        eori.l  #$ffffffff,d1
        CHECK_L d1,$edcbafff

        TEST    $0a06                   ; ADDQ/SUBQ on memory
        move.l  #$fffffff8,(a0)
        SETCCR  $00
        addq.l  #8,(a0)
        CHECK_CCR $15
        SETCCR  $00
        subq.b  #1,(3,a0)
        CHECK_CCR $19
        addq.w  #1,(a0)+
        CHECK_A a0,SCRATCH+2
        subq.l  #2,a0
        move.l  (a0),d1
        CHECK_L d1,$000100ff

        TEST    $0a07                   ; NEG/NEGX/NOT/CLR/TST on memory
        move.l  #1,(a0)
        SETCCR  $00
        neg.l   (a0)
        CHECK_CCR $19
        SETCCR  $10
        negx.w  (2,a0)                  ; 0 - $ffff - 1 = 0: Z stays as it was (clear)
        CHECK_CCR $11
        move.l  (a0),d1
        CHECK_L d1,$ffff0000
        SETCCR  $00
        not.b   (a0)
        CHECK_CCR $04
        move.l  (a0),d1
        CHECK_L d1,$00ff0000
        SETCCR  $0f
        clr.l   (a0)
        CHECK_CCR $04
        move.l  (a0),d1
        CHECK_L d1,0
        move.w  #$8000,(a0)
        SETCCR  $13
        tst.w   (a0)
        CHECK_CCR $18

        TEST    $0a08                   ; ANDI/ORI/EORI to CCR
        SETCCR  $1f
        andi.b  #$05,ccr
        CHECK_CCR $05
        SETCCR  $05
        ori.b   #$10,ccr
        CHECK_CCR $15
        SETCCR  $15
        eori.b  #$1f,ccr
        CHECK_CCR $0a

        TEST    $0a09                   ; (An)+/-(An) read-modify-write: written where it was read
        move.l  #1,(a0)
        move.l  #2,(4,a0)
        moveq   #1,d0
        add.l   d0,(a0)+
        CHECK_A a0,SCRATCH+4
        add.l   d0,-(a0)
        CHECK_A a0,SCRATCH
        move.l  (a0),d1
        CHECK_L d1,3
        move.l  (4,a0),d1
        CHECK_L d1,2

        TEST    $0a0a                   ; illegal EAs
        EXPECT_EXC 4,.i1
        dc.w    $4a48                   ; TST.W A0
        TEST_FAIL
.i1:    CHECK_TAKEN
        EXPECT_EXC 4,.i2
        dc.w    $c048                   ; AND.W A0,D0
        TEST_FAIL
.i2:    CHECK_TAKEN
        EXPECT_EXC 4,.i3
        dc.w    $5208                   ; ADDQ.B #1,A0
        TEST_FAIL
.i3:    CHECK_TAKEN
        EXPECT_EXC 4,.i4
        dc.w    $d008                   ; ADD.B A0,D0
        TEST_FAIL
.i4:    CHECK_TAKEN
        EXPECT_EXC 4,.i5
        dc.w    $0648,$0001             ; ADDI.W #1,A0
        TEST_FAIL
.i5:    CHECK_TAKEN
        EXPECT_EXC 4,.i6
        dc.w    $0c7a,$0001,$0000       ; CMPI.W #1,(0,PC)
        TEST_FAIL
.i6:    CHECK_TAKEN
        EXPECT_EXC 4,.i7
        dc.w    $447c,$0001             ; NEG.W #1
        TEST_FAIL
.i7:    CHECK_TAKEN

        TEST    $0a0b                   ; address error (odd word), bus error (read-modify-write)
        lea     (SCRATCH+1).l,a1
        EXPECT_EXC 3,.ae1
        add.w   (a1),d0
        TEST_FAIL
.ae1:   CHECK_TAKEN
        EXPECT_EXC 3,.ae2
        add.l   d0,(a1)
        TEST_FAIL
.ae2:   CHECK_TAKEN
        EXPECT_EXC 2,.be1
        add.l   d0,(UNMAPPED).l
        TEST_FAIL
.be1:   CHECK_TAKEN

        TEST    $0a0c                   ; trace after a read-modify-write
        lea     (SCRATCH).l,a0
        move.l  #3,(a0)
        moveq   #1,d0
        LDI     $0000a700,d1
        EXPECT_EXC 9,.traced
        move.w  d1,sr
        add.l   d0,(a0)                 ; traced
        TEST_FAIL
.traced:
        CHECK_TAKEN
        move.l  (a0),d2
        CHECK_L d2,4
        NO_EXC
