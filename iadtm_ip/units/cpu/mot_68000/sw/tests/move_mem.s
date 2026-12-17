; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; move_mem: MOVE/MOVEA with immediate and memory operands -- every source and
; destination mode, byte/word/long, byte lanes and long word order, (An)+/-(An)
; (including A7's two-byte byte step and MOVE (An)+,(An)+ ordering), 3-5 word
; instructions, memory-to-memory copies, flags, address/bus errors, illegal forms,
; and trace across a memory MOVE. Test ids $09xx. Uses SCRATCH ($8000-$8FFF).
;---------------------------------------------------------------------------------------
move_mem_tests:
        TEST    $0900                   ; MOVE #imm,Dn (B/W/L): only the operand size changes
        LDI     $11111111,d0
        SETCCR  $10
        move.b  #$80,d0
        CHECK_CCR $18
        CHECK_L d0,$11111180
        move.w  #$1234,d0
        CHECK_L d0,$11111234
        SETCCR  $03
        move.l  #0,d0
        CHECK_CCR $04
        CHECK_L d0,0

        TEST    $0901                   ; MOVEA #imm: .W sign-extends, flags untouched
        SETCCR  $1f
        movea.w #$8000,a0
        CHECK_CCR $1f
        CHECK_A a0,$ffff8000
        movea.l #$12345678,a1
        CHECK_A a1,$12345678

        TEST    $0902                   ; long written, read back as words and bytes: big-endian
        lea     (SCRATCH).l,a0
        LDI     $11223344,d0
        move.l  d0,(a0)
        move.w  (a0),d1
        CHECK_W d1,$1122
        move.w  (2,a0),d1
        CHECK_W d1,$3344
        moveq   #0,d1
        move.b  (a0),d1
        CHECK_L d1,$11
        move.b  (3,a0),d1
        CHECK_L d1,$44
        move.l  (a0),d2
        CHECK_L d2,$11223344

        TEST    $0903                   ; byte writes hit only their own lane
        LDI     $aaaabbbb,d0
        move.l  d0,(a0)
        moveq   #$11,d0
        move.b  d0,(1,a0)               ; odd byte: low lane of the first word
        moveq   #$22,d0
        move.b  d0,(2,a0)               ; even byte: high lane of the second word
        move.l  (a0),d1
        CHECK_L d1,$aa1122bb

        TEST    $0904                   ; (An)+ and -(An): step by 1/2/4
        lea     (SCRATCH+$10).l,a1
        move.l  #$01020304,(a1)+
        CHECK_A a1,SCRATCH+$14
        move.w  #$0506,(a1)+
        CHECK_A a1,SCRATCH+$16
        move.b  #$07,(a1)+
        CHECK_A a1,SCRATCH+$17
        move.b  -(a1),d0
        CHECK_A a1,SCRATCH+$16
        move.w  -(a1),d1
        CHECK_A a1,SCRATCH+$14
        move.l  -(a1),d2
        CHECK_A a1,SCRATCH+$10
        CHECK_L d2,$01020304
        CHECK_W d1,$0506
        moveq   #$7f,d3
        and.l   d3,d0
        CHECK_L d0,$07

        TEST    $0905                   ; byte (A7)+ / -(A7) step by 2
        move.l  a7,d3
        move.b  #$5a,-(a7)
        move.l  a7,d4
        addq.l  #2,d4
        cmp.l   d3,d4
        beq.s   .a7_dec
        TEST_FAIL
.a7_dec:
        moveq   #0,d0
        move.b  (a7)+,d0
        CHECK_L d0,$5a
        move.l  a7,d4
        cmp.l   d3,d4
        beq.s   .a7_inc
        TEST_FAIL
.a7_inc:

        TEST    $0906                   ; destinations: (d16,An), (d8,An,Xn), abs.W, abs.L
        lea     (SCRATCH).l,a0
        moveq   #8,d1
        move.w  #$1111,($20,a0)
        move.w  #$2222,($20,a0,d1.w)    ; SCRATCH+$28
        move.w  #$3333,($7f00).w        ; abs.W reaches only $0000-$7FFF (and the top 32 KB)
        move.w  #$4444,(SCRATCH+$2c).l
        move.w  ($20,a0),d0
        CHECK_W d0,$1111
        move.w  (SCRATCH+$28).l,d0
        CHECK_W d0,$2222
        move.w  ($00007f00).l,d0
        CHECK_W d0,$3333
        move.w  ($24,a0,d1.w),d0        ; SCRATCH+$2c
        CHECK_W d0,$4444

        TEST    $0907                   ; PC-relative sources
        move.w  (.pcdata,pc),d0
        CHECK_W d0,$5566
        moveq   #2,d1
        move.l  (.pcdata,pc,d1.w),d2
        CHECK_L d2,$778899aa
        bra.s   .pc_done
.pcdata:
        dc.w    $5566,$7788,$99aa
.pc_done:

        TEST    $0908                   ; 3-5 word instructions: #imm.L and abs.L on both sides
        move.l  #$deadbeef,(SCRATCH+$40).l
        move.l  (SCRATCH+$40).l,(SCRATCH+$44).l
        move.l  (SCRATCH+$44).l,d0
        CHECK_L d0,$deadbeef
        move.b  #$5a,($48,a0)
        move.b  ($48,a0),d0
        CHECK_L d0,$deadbe5a

        TEST    $0909                   ; memory-to-memory copy loop, (A0)+,(A1)+
        lea     (.src_block,pc),a0
        lea     (SCRATCH+$60).l,a1
        moveq   #3,d1
.copy:
        move.l  (a0)+,(a1)+
        dbf     d1,.copy
        lea     (SCRATCH+$60).l,a1
        move.l  (a1)+,d0
        CHECK_L d0,$10000001
        move.l  (a1)+,d0
        CHECK_L d0,$20000002
        move.l  (a1)+,d0
        CHECK_L d0,$30000003
        move.l  (a1)+,d0
        CHECK_L d0,$40000004
        bra.s   .copy_done
.src_block:
        dc.l    $10000001,$20000002,$30000003,$40000004
.copy_done:

        TEST    $090a                   ; MOVE (A0)+,(A0)+ / -(A0),-(A0): source step first
        lea     (SCRATCH+$80).l,a0
        move.w  #$1111,(a0)
        move.w  #$2222,(2,a0)
        move.w  (a0)+,(a0)+             ; reads $80, A0=$82, writes $82, A0=$84
        CHECK_A a0,SCRATCH+$84
        move.w  (SCRATCH+$82).l,d0
        CHECK_W d0,$1111
        move.w  -(a0),-(a0)             ; reads $82, A0=$82, writes $80, A0=$80
        CHECK_A a0,SCRATCH+$80
        move.w  (SCRATCH+$80).l,d0
        CHECK_W d0,$1111

        TEST    $090b                   ; flags from a memory MOVE; X kept, V/C cleared
        lea     (SCRATCH).l,a0
        SETCCR  $13
        move.w  #$8000,(a0)
        CHECK_CCR $18
        SETCCR  $0b
        move.l  #0,(a0)
        CHECK_CCR $04
        move.w  #$0080,(a0)
        SETCCR  $00
        move.b  (1,a0),d0               ; byte $80 read from memory: N
        CHECK_CCR $08

        TEST    $090c                   ; MOVEA from memory: .W sign-extends
        move.w  #$fffe,(a0)
        movea.w (a0),a1
        CHECK_A a1,$fffffffe
        move.l  #$00012345,(a0)
        movea.l (a0),a1
        CHECK_A a1,$00012345

        TEST    $090d                   ; address error: odd word source, odd long destination
        lea     (SCRATCH+1).l,a0
        EXPECT_EXC 3,.ae1
        move.w  (a0),d0
        TEST_FAIL
.ae1:
        CHECK_TAKEN
        EXPECT_EXC 3,.ae2
        move.l  d0,(a0)
        TEST_FAIL
.ae2:
        CHECK_TAKEN
        NO_EXC
        move.b  d0,(a0)                 ; a byte at an odd address is fine
        CHECK_NOT_TAKEN

        TEST    $090e                   ; bus error: read and write
        EXPECT_EXC 2,.be1
        move.w  (UNMAPPED).l,d0
        TEST_FAIL
.be1:
        CHECK_TAKEN
        EXPECT_EXC 2,.be2
        move.w  d0,(UNMAPPED).l
        TEST_FAIL
.be2:
        CHECK_TAKEN

        TEST    $090f                   ; illegal forms: MOVE.B An,Dn and a PC-relative destination
        EXPECT_EXC 4,.il1
        dc.w    $1008                   ; MOVE.B A0,D0
        TEST_FAIL
.il1:
        CHECK_TAKEN
        EXPECT_EXC 4,.il2
        dc.w    $35c0,$0000             ; MOVE.W D0,(0,PC)
        TEST_FAIL
.il2:
        CHECK_TAKEN

        TEST    $0910                   ; trace after a memory MOVE: taken once the write is done
        lea     (SCRATCH).l,a0
        move.l  #0,(a0)
        LDI     $0000a700,d1
        LDI     $cafef00d,d0
        EXPECT_EXC 9,.traced
        move.w  d1,sr
        move.l  d0,(a0)                 ; traced
        TEST_FAIL
.traced:
        CHECK_TAKEN
        move.l  (a0),d2
        CHECK_L d2,$cafef00d
        moveq   #-2,d5

        TEST    $0911                   ; PC-relative source, destination with extension words
        lea     (SCRATCH).l,a0          ; (the base is the source's own extension word)
        moveq   #0,d0
        move.l  d0,(a0)
        move.l  d0,(4,a0)
        moveq   #1,d1
        SETCCR  $00
        move.b  (.pcb,pc,d1.w),(SCRATCH).l      ; (d8,PC,Xn) -> (xxx).L
        CHECK_CCR $08                   ; $B9: N
        move.b  (a0),d0
        CHECK_L d0,$b9
        move.w  (.pcw,pc),(2,a0)        ; (d16,PC) -> (d16,An)
        move.w  (2,a0),d0
        CHECK_L d0,$a55a
        move.l  (.pcl,pc),(4,a0)
        move.l  (4,a0),d0
        CHECK_L d0,$0badf00d
        bra.s   .pcdone
.pcb:   dc.b    $12,$b9
.pcw:   dc.w    $a55a
.pcl:   dc.l    $0badf00d
.pcdone:
