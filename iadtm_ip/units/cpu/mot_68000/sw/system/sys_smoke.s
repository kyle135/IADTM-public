; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; mot_68000 Gate 12 system smoke program: boot from ROM through the reset vectors, then
; exercise each part of the system map and finish with the result register.
;
;   1. RAM:     copy an 8-word ROM table to RAM and sum it back (checksum $FFFC)
;   2. console: print "MOT68K" (JSR/RTS on the RAM stack, polling the status register)
;   3. GPIO:    a word write, then a byte write to the low lane, read back ($A55A)
;   4. /BERR:   a write to ROM and a read of unmapped space each end in a bus error that
;               the handler counts, drops the frame of, and resumes from
;   5. timer:   three level-5 autovectored interrupts counted in RAM
;   6. finish:  print "OK" and write RESULT_PASS to the result register
; The testbench (hvl/mot_68000_system_tb.sv) checks the bus-side effects of every step.
;---------------------------------------------------------------------------------------
        include "sys_head.inc"

INIT_SUM        equ     $FFFC
GPIO_PINS       equ     $1234           ; what the testbench ties i_gpio_in to
CHECKSUM        equ     RAM_BASE+$20
BERR_COUNT      equ     RAM_BASE+$30
TICKS           equ     RAM_BASE+$32
RESUME          equ     RAM_BASE+$34

        org     $1000
start:
        move.w  #$2700,sr
;--- 1. RAM ---------------------------------------------------------------------------
        lea     init_data(pc),a0
        lea     RAM_BASE,a1
        moveq   #7,d0
.copy:  move.w  (a0)+,(a1)+
        dbra    d0,.copy
        lea     RAM_BASE,a1
        moveq   #7,d0
        moveq   #0,d1
.sum:   add.w   (a1)+,d1
        dbra    d0,.sum
        move.w  d1,CHECKSUM
        cmp.w   #INIT_SUM,d1
        bne     test_failed
;--- 2. console -----------------------------------------------------------------------
        lea     banner(pc),a0
        bsr     puts
;--- 3. GPIO --------------------------------------------------------------------------
        move.w  #$A5C3,GPIO_OUT
        move.b  #$5A,GPIO_OUT+1
        cmp.w   #$A55A,GPIO_OUT
        bne     test_failed
        cmp.w   #GPIO_PINS,GPIO_IN
        bne     test_failed
;--- 4. bus errors --------------------------------------------------------------------
        clr.w   BERR_COUNT
        move.l  #.rom_write_done,RESUME
        move.w  #$1234,$000100          ; ROM is read-only: no /DTACK, the watchdog answers
        bra     test_failed
.rom_write_done:
        move.l  #.unmapped_done,RESUME
        move.w  $800000,d2              ; nothing lives here
        bra     test_failed
.unmapped_done:
        cmp.w   #2,BERR_COUNT
        bne     test_failed
;--- 5. timer interrupts --------------------------------------------------------------
        clr.w   TICKS
        move.w  #1999,TIM_RELOAD        ; an interrupt every 2000 CPU clocks (the handler needs ~300)
        move.w  #3,TIM_CTRL             ; run, interrupt enable
        move.w  #$2000,sr               ; unmask
.wait:  cmp.w   #3,TICKS
        blt.s   .wait
        move.w  #$2700,sr
        clr.w   TIM_CTRL
        cmp.w   #3,TIM_COUNT
        blt     test_failed
;--- 6. finish ------------------------------------------------------------------------
        lea     done_msg(pc),a0
        bsr     puts
        move.w  #RESULT_PASS,RESULT
.halt:  stop    #$2700
        bra.s   .halt

;--- handlers and subroutines -----------------------------------------------------------
bus_error:
        addq.w  #1,BERR_COUNT
        lea     14(a7),a7               ; drop the 14-byte bus error frame
        movea.l RESUME,a0
        jmp     (a0)

timer_isr:
        move.l  d0,-(a7)
        addq.w  #1,TICKS
        move.w  d0,TIM_ACK              ; any write acknowledges
        move.l  (a7)+,d0
        rte

; D0.B = character
putc:
.wait:  btst    #0,CON_STATUS+1         ; transmitter ready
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

banner:         dc.b    "MOT68K",10,0
done_msg:       dc.b    "OK",10,0
                even
init_data:      dc.w    $0123,$4567,$89AB,$CDEF,$FEDC,$BA98,$7654,$3210
