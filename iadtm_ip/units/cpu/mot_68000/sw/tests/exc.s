; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; exc: TRAP #2-#15, TRAPV, CHK (every source form, both bounds, N flag), ILLEGAL and
; Line A/F, address error (odd JMP target, odd CHK operand, odd branch target, odd
; return address), CHK with an illegal source, bus error (data and fetch), trace,
; and traced traps. TRAP #0/#1 are the harness's pass/fail. Test ids $08xx.
;
; An address error's long frame, once the handler has dropped it, sits at -14(A7):
; status word -14, access address -12, IR -8, SR -6, PC -4. A short frame's SR and
; PC are at -6 and -4.
;---------------------------------------------------------------------------------------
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

        TEST    $0809                   ; address error: an odd branch target faults when
        EXPECT_EXC 3,.ob1               ; fetched -- BRA.S, taken Bcc.W, DBcc, BSR
.ob1a:  dc.w    $6001                   ; BRA.S *+3
        TEST_FAIL
.ob1:   CHECK_TAKEN
        move.l  (-12,a7),d0             ; access address: the odd target
        CHECK_L d0,.ob1a+3
        move.l  (-4,a7),d0              ; stacked PC: the branch's address + 2
        CHECK_L d0,.ob1a+2
        move.w  (-14,a7),d0             ; status: read, instruction, supervisor program,
        CHECK_W d0,$6016                ; bits 15-5 from the IR
        move.w  (-8,a7),d0              ; IR: the branch
        CHECK_W d0,$6001
        NO_EXC
        SETCCR  $00
        dc.w    $6700,$0003             ; BEQ.W *+5, not taken: no fault
        CHECK_NOT_TAKEN
        EXPECT_EXC 3,.ob2
        SETCCR  $04
.ob2a:  dc.w    $6700,$0003             ; BEQ.W *+5, taken
        TEST_FAIL
.ob2:   CHECK_TAKEN
        move.l  (-12,a7),d0
        CHECK_L d0,.ob2a+5
        moveq   #1,d0
        EXPECT_EXC 3,.ob3
.ob3a:  dc.w    $51c8,$0003             ; DBF D0,*+5: D0 1 -> 0, taken
        TEST_FAIL
.ob3:   CHECK_TAKEN
        move.l  (-12,a7),d0
        CHECK_L d0,.ob3a+5
        EXPECT_EXC 3,.ob4
.ob4a:  dc.w    $6101                   ; BSR.S *+3: the return address is pushed first
        TEST_FAIL
.ob4:   CHECK_TAKEN
        move.l  (-12,a7),d0
        CHECK_L d0,.ob4a+3
        move.l  (a7)+,d0                ; the pushed return address
        CHECK_L d0,.ob4a+2
        CHECK_A a7,STACK_TOP

        TEST    $080a                   ; address error: an odd return address (RTS, RTR, RTE)
        pea     ($00001235).l
        EXPECT_EXC 3,.or1
.or1a:  rts
        TEST_FAIL
.or1:   CHECK_TAKEN
        move.l  (-12,a7),d0             ; access address: the pulled PC
        CHECK_L d0,$00001235
        move.l  (-4,a7),d0              ; stacked PC: the RTS's address + 2
        CHECK_L d0,.or1a+2
        CHECK_A a7,STACK_TOP            ; RTS had popped it
        pea     ($00001237).l
        move.w  #$0015,-(a7)            ; RTR: CCR $15, then the odd PC
        EXPECT_EXC 3,.or2
        rtr
        TEST_FAIL
.or2:   CHECK_TAKEN
        move.w  (-6,a7),d0              ; stacked SR: the CCR RTR restored
        moveq   #$1f,d1
        and.l   d1,d0
        CHECK_L d0,$15
        CHECK_A a7,STACK_TOP
        pea     ($00001239).l
        move.w  #$0000,-(a7)            ; RTE to user mode, odd PC
        EXPECT_EXC 3,.or3
        rte
        TEST_FAIL
.or3:   CHECK_TAKEN
        move.w  (-6,a7),d0              ; stacked SR: the restored user-mode SR
        CHECK_W d0,$0000
        move.w  (-14,a7),d0             ; status: user program (FC 010) read, IR bits
        CHECK_W d0,$4e72                ; 15-5 (RTE)
        CHECK_SYS $00002000             ; entry: supervisor again, mask 0 from the RTE
        CHECK_A a7,STACK_TOP
        move.w  #$2700,sr

        TEST    $080b                   ; CHK with an An or reserved-mode source: illegal
        EXPECT_EXC 4,.ci1
.ci1a:  dc.w    $4189                   ; CHK.W A1,D0
        TEST_FAIL
.ci1:   CHECK_TAKEN
        move.l  (-4,a7),d0              ; stacked PC: the CHK itself
        CHECK_L d0,.ci1a
        EXPECT_EXC 4,.ci2
.ci2a:  dc.w    $41bd                   ; CHK.W (mode 7, register 5),D0
        TEST_FAIL
.ci2:   CHECK_TAKEN
        move.l  (-4,a7),d0
        CHECK_L d0,.ci2a

; A traced trap: the trap is taken, then the trace, before the trap handler's first
; instruction. The trace reaches the handler (vector 9); its frame's PC is the trap's
; handler stub and its SR the trap's entry SR. The trap's own frame is left below it.
TRACED_TRAP macro ; trap vector, instruction, the label after it
        EXPECT_EXC 9,.tt\@
        LDI     $0000a700,d2
        move.w  d2,sr                   ; T set: the next instruction is traced
        \2
\3:     TEST_FAIL
.tt\@:  CHECK_TAKEN
        move.l  (-4,a7),d2              ; trace frame PC: the trap's handler stub
        CHECK_L d2,exc_stubs+(\1-2)*6
        move.w  (-6,a7),d2              ; trace frame SR: S set, T clear
        LDI     $0000ff00,d3
        and.l   d3,d2
        CHECK_L d2,$2700
        move.l  (2,a7),d2               ; the trap's frame: the PC after the instruction
        CHECK_L d2,\3
        move.w  (a7),d2                 ; ...and T set in its SR
        LDI     $0000ff00,d3
        and.l   d3,d2
        CHECK_L d2,$a700
        addq.l  #6,a7                   ; drop the trap's frame
        move.w  #$2700,sr
        CHECK_A a7,STACK_TOP
        endm

        TEST    $080c                   ; traced TRAP, TRAPV, CHK (register and memory), DIVU #0
        TRACED_TRAP 37,<trap #5>,.tr1
        LDI     $0000a702,d2            ; TRAPV needs V: set it with T
        EXPECT_EXC 9,.tv
        move.w  d2,sr
        trapv
.tv1:   TEST_FAIL
.tv:    CHECK_TAKEN
        move.l  (-4,a7),d2
        CHECK_L d2,exc_stubs+(7-2)*6
        move.l  (2,a7),d2
        CHECK_L d2,.tv1
        addq.l  #6,a7
        move.w  #$2700,sr
        moveq   #-1,d0
        moveq   #5,d1
        TRACED_TRAP 6,<chk d1,d0>,.tr2
        lea     (SCRATCH).l,a0
        move.w  #5,(a0)
        moveq   #9,d0
        TRACED_TRAP 6,<chk (a0),d0>,.tr3
        moveq   #7,d0
        TRACED_TRAP 5,<divu #0,d0>,.tr4

; Gate 15. The long frame after its handler dropped it: status word, access
; address, IR, stacked PC.
CHECK_LONG macro ; status, access, ir, pc
        move.w  (-14,a7),d0
        CHECK_W d0,\1
        move.l  (-12,a7),d0
        CHECK_L d0,\2
        move.w  (-8,a7),d0
        CHECK_W d0,\3
        move.l  (-4,a7),d0
        CHECK_L d0,\4
        endm
; A call or return in user mode with USP odd: address error at its first stack access,
; nothing pushed or popped.
ODD_USP macro ; <instruction>, status, access, ir, stacked PC - the instruction's address
        EXPECT_EXC 3,.ou\@
        lea     (SCRATCH+$101).l,a0
        move.l  a0,usp
        andi.w  #$dfff,sr
.oi\@:  \1
        TEST_FAIL
.ou\@:  CHECK_TAKEN
        CHECK_LONG \2,\3,\4,.oi\@+\5
        move.l  usp,a0
        CHECK_A a0,SCRATCH+$101
        CHECK_SYS $00002700
        endm

        TEST    $080d                   ; address error: calls and returns on an odd stack
        ODD_USP <rts>,$4e71,SCRATCH+$101,$4e75,2
        ODD_USP <rtr>,$4e71,SCRATCH+$101,$4e77,2
        ODD_USP <bsr.w exc_tests>,$6101,SCRATCH+$fd,$6100,2 ; as golden.trc's ae_usp_bsr
        ODD_USP <jsr (exc_tests).l>,$4ea1,SCRATCH+$fd,$4eb9,6
        lea     (USER_SP).l,a0
        move.l  a0,usp

        TEST    $080e                   ; bus error frames: a data cycle's stacked PC is
        lea     (UNMAPPED).l,a1         ; where an address error on the same access has it
        EXPECT_EXC 2,.bf1
.bf1a:  move.w  (a1),d1                 ; a read
        TEST_FAIL
.bf1:   CHECK_TAKEN
        CHECK_LONG $3215,UNMAPPED,$3211,.bf1a+2
        EXPECT_EXC 2,.bf2
.bf2a:  move.w  (UNMAPPED).l,d1         ; (xxx).L has counted its words
        TEST_FAIL
.bf2:   CHECK_TAKEN
        CHECK_LONG $3235,UNMAPPED,$3239,.bf2a+6
        EXPECT_EXC 2,.bf3
.bf3a:  move.w  d1,(a1)                 ; MOVE's write
        TEST_FAIL
.bf3:   CHECK_TAKEN
        CHECK_LONG $3285,UNMAPPED,$3281,.bf3a+4
        lea     (exc_tests).l,a2        ; read-only: the read answers, the write does not
        EXPECT_EXC 2,.bf4
.bf4a:  add.w   d1,(a2)                 ; a read-modify-write's write
        TEST_FAIL
.bf4:   CHECK_TAKEN
        CHECK_LONG $d345,exc_tests,$d352,.bf4a+4
        EXPECT_EXC 2,.bf5
.bf5a:  chk     (a1),d0
        TEST_FAIL
.bf5:   CHECK_TAKEN
        CHECK_LONG $4195,UNMAPPED,$4191,.bf5a+2

        TEST    $080f                   ; an address error drops the trace its instruction owed
        LDI     $0000a700,d2
        EXPECT_EXC 3,.dt
        move.w  d2,sr
.dta:   dc.w    $6001                   ; BRA.S *+3, traced
        TEST_FAIL
.dt:    CHECK_TAKEN
        move.w  (-6,a7),d0              ; T is in the frame's SR, and no trace came
        LDI     $0000ff00,d1
        and.l   d1,d0
        CHECK_L d0,$a700
        CHECK_A a7,STACK_TOP

        TEST    $0810                   ; an address error goes before a pending interrupt,
        move.w  #0,(IRQ0_DELAY).l       ; which is taken before its handler's first instruction
        move.w  #4,(IRQ0_LEVEL).l       ; raised now, masked by I = 7
        pea     (.pi+1).l
        move.w  #$2000,-(a7)
        EXPECT_EXC 28,.pi
        rte                             ; mask 0 and an odd PC
        TEST_FAIL
.pi:    CHECK_TAKEN
        move.l  (-4,a7),d0              ; the interrupt's frame PC: the address error's stub
        CHECK_L d0,exc_stubs+(3-2)*6
        move.l  (10,a7),d0              ; the address error's frame above it, stacked PC RTE + 2
        CHECK_L d0,.pi-2
        lea     (14,a7),a7
        CHECK_A a7,STACK_TOP
        move.w  #$2700,sr
