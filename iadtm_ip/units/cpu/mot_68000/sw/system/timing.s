;---------------------------------------------------------------------------------------
; Gate 13 cycle-accurate-timing probe. Unlike sw/tests/*.s this program is not run
; through the directed-test harness: it is a standalone image, assembled the same way
; as sw/system/monitor.s, whose only job is to retire a fixed, known sequence of
; instructions in a fixed order so that hvl/mot_68000_timing_tb.sv can measure the real
; bus-state count between each pair of retires and compare it against the datasheet
; values recorded in doc/mc68000_timing_tables.md and in that testbench's expected[]
; array. The two files must be kept in lock-step: every instruction retired here needs
; exactly one corresponding entry in the bench's expected[] array, in the same order,
; including "setup" instructions (e.g. the MOVEQs used only to force CCR state ahead of
; a Bcc/DBcc check) -- those are real retires too and are already in the reference
; table, so they are listed here rather than hidden.
;---------------------------------------------------------------------------------------
RAM_TOP         equ     $00020000       ; top of RAM; also the boot SSP

;--- vector table ------------------------------------------------------------------------
        org     0
        dc.l    RAM_TOP                 ; 0: reset SSP
        dc.l    start                   ; 1: reset PC
        rept    254                     ; 2-255: any other exception halts here
        dc.l    fault
        endr

;--- fault stub: an exception the probe didn't expect -------------------------------------
        org     $400
fault:
        stop    #$2700
        bra.s   fault

;--- entry: retire the fixed instruction sequence described in doc/mc68000_timing_tables.md
        org     $1000
start:
        ; Block A: register-direct / immediate forms with no data-dependent cycle count.
        nop                             ; 4
        move.w  d0,d1                   ; 4
        move.l  d0,d1                   ; 4
        exg     d0,d1                   ; 6
        swap    d0                      ; 4
        ext.w   d0                      ; 4
        ext.l   d0                      ; 4
        clr.w   d0                      ; 4
        clr.l   d0                      ; 6
        neg.w   d0                      ; 4
        not.w   d0                      ; 4
        tst.w   d0                      ; 4
        tst.l   d0                      ; 4
        nbcd    d0                      ; 6
        moveq   #5,d0                   ; 4
        addq.w  #1,d0                   ; 4
        addq.l  #1,d0                   ; 8
        subq.w  #1,d0                   ; 4
        addi.w  #10,d0                  ; 8
        addi.l  #10,d0                  ; 16
        add.w   d1,d0                   ; 4
        add.l   d1,d0                   ; 8
        and.w   d1,d0                   ; 4
        or.w    d1,d0                   ; 4
        sub.w   d1,d0                   ; 4
        cmp.w   d1,d0                   ; 4
        cmp.l   d1,d0                   ; 6
        asl.w   #3,d0                   ; 12
        abcd    d0,d1                   ; 6
        sbcd    d0,d1                   ; 6
        trapv                           ; 4 (V is guaranteed clear: every value above
                                         ;    stayed well within +/-100, no overflow)

        ; Block B: Bcc not taken (forced Z=0 via two deterministic MOVEQs + a CMP).
        moveq   #0,d2                   ; 4
        moveq   #1,d3                   ; 4
        cmp.w   d3,d2                   ; 4  (0 != 1 -> Z=0)
        beq.s   .skip1                  ; 8  (not taken -> falls through to the nop)
        nop                             ; 4  (only reached because the branch above didn't)
.skip1:
        ; Block C: Bcc taken (comparing a register with itself is always Z=1). The nop
        ; below is never retired here -- the branch jumps straight over it.
        moveq   #7,d2                   ; 4
        cmp.w   d2,d2                   ; 4  (always equal -> Z=1)
        beq.s   .skip2                  ; 10 (taken)
        nop
.skip2:
        ; Block D: unconditional branch (always taken; the nop is never retired).
        bra.s   .skip3                  ; 10
        nop
.skip3:
        ; Block E/F: DBcc. The same static DBF retires twice: first with the counter
        ; not yet expired (branch taken, loop back), then with it expired (falls
        ; through) -- two dynamic retires of one instruction, which is fine since the
        ; comparison is per-retire-event, not per-address.
        moveq   #1,d4                   ; 4
.dbloop:
        dbf     d4,.dbloop              ; 10 then 14

        stop    #$2700                  ; probe complete; the bench stops counting once
                                         ; it has consumed every expected[] entry above.

        end
