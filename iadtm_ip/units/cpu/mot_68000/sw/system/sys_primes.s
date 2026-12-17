; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; mot_68000 Gate 12 system program: a real computation on the system map. A sieve of
; Eratosthenes in RAM finds the primes below 100 (MULU, indexed addressing, byte
; operations), 7! comes from MULU in a loop, and DIVU turns the numbers into decimal for
; the console (MOVEM, the RAM stack). The program checks the prime sum itself; the
; testbench compares the console text with sys_primes.expect.
;---------------------------------------------------------------------------------------
        include "sys_head.inc"

N               equ     100
SIEVE           equ     RAM_BASE+$100   ; N+1 flag bytes

        org     $1000
start:
        move.w  #$2700,sr
;--- sieve ----------------------------------------------------------------------------
        lea     SIEVE,a0
        move.w  #N,d0
.clear: clr.b   (a0)+
        dbra    d0,.clear
        moveq   #2,d1                   ; i
.outer: move.w  d1,d2
        mulu    d1,d2                   ; i*i
        cmp.w   #N,d2
        bgt.s   .scan
        lea     SIEVE,a0
        tst.b   0(a0,d1.w)
        bne.s   .next_i
.mark:  move.b  #1,0(a0,d2.w)
        add.w   d1,d2
        cmp.w   #N,d2
        ble.s   .mark
.next_i:
        addq.w  #1,d1
        bra.s   .outer
;--- print the primes and sum them --------------------------------------------------------
.scan:  moveq   #2,d3
        moveq   #0,d4
        lea     SIEVE,a0
.each:  tst.b   0(a0,d3.w)
        bne.s   .skip
        add.l   d3,d4
        moveq   #0,d0
        move.w  d3,d0
        bsr     putdec
        moveq   #' ',d0
        bsr     putc
.skip:  addq.w  #1,d3
        cmp.w   #N,d3
        ble.s   .each
        moveq   #10,d0
        bsr     putc
        lea     sum_msg(pc),a0
        bsr     puts
        move.l  d4,d0
        bsr     putdec
        moveq   #10,d0
        bsr     putc
;--- 7! ---------------------------------------------------------------------------------
        moveq   #1,d5
        moveq   #2,d1
.fact:  mulu    d1,d5
        addq.w  #1,d1
        cmp.w   #8,d1
        blt.s   .fact
        lea     fact_msg(pc),a0
        bsr     puts
        move.l  d5,d0
        bsr     putdec
        moveq   #10,d0
        bsr     putc
;--- verdict ----------------------------------------------------------------------------
        cmp.l   #1060,d4
        bne     test_failed
        cmp.l   #5040,d5
        bne     test_failed
        move.w  #RESULT_PASS,RESULT
.halt:  stop    #$2700
        bra.s   .halt

bus_error:
        move.w  #(RESULT_FAIL+2),RESULT
        bra.s   *
timer_isr:
        move.w  #(RESULT_FAIL+29),RESULT
        bra.s   *

; D0.B = character
putc:
.wait:  btst    #0,CON_STATUS+1
        beq.s   .wait
        move.b  d0,CONSOLE+1
        rts

; A0 = NUL-terminated string
puts:
.next:  move.b  (a0)+,d0
        beq.s   .done
        bsr     putc
        bra.s   .next
.done:  rts

; D0.L = unsigned value below 655360, printed in decimal
putdec:
        movem.l d1-d2,-(a7)
        moveq   #0,d2                   ; digits pushed
.div:   divu    #10,d0                  ; remainder:quotient
        move.l  d0,d1
        swap    d1
        move.w  d1,-(a7)                ; push a digit
        addq.w  #1,d2
        andi.l  #$FFFF,d0
        bne.s   .div
.emit:  move.w  (a7)+,d0
        add.b   #'0',d0
        bsr     putc
        subq.w  #1,d2
        bne.s   .emit
        movem.l (a7)+,d1-d2
        rts

sum_msg:        dc.b    "SUM ",0
fact_msg:       dc.b    "FACT ",0
