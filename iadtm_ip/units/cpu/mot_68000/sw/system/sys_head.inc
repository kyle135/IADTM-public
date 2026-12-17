; Author: Kyle D. Gilsdorf
;---------------------------------------------------------------------------------------
; mot_68000 Gate 12 system programs, shared header (see hdl/mot_68000_system.sv).
;
; Memory map: ROM $000000-$00FFFF (vectors at 0), RAM $100000-$10FFFF, I/O $F00000.
; A program defines `start` (reset PC), `bus_error` (vector 2) and `timer_isr` (vector 29,
; the level-5 autovector); every other vector lands on a stub that writes
; RESULT_FAIL+<vector> to the result register and stops.
;---------------------------------------------------------------------------------------

ROM_BASE        equ     $000000
RAM_BASE        equ     $100000
STACK_TOP       equ     $110000
IO_BASE         equ     $F00000
CONSOLE         equ     IO_BASE+$00     ; W: low byte is sent
CON_STATUS      equ     IO_BASE+$02     ; R: bit 0 = transmitter ready
GPIO_OUT        equ     IO_BASE+$04
GPIO_IN         equ     IO_BASE+$06
TIM_RELOAD      equ     IO_BASE+$10     ; CPU clocks - 1 between interrupts
TIM_CTRL        equ     IO_BASE+$12     ; bit 0 run, bit 1 interrupt enable
TIM_ACK         equ     IO_BASE+$14     ; any write clears the pending flag
TIM_COUNT       equ     IO_BASE+$16     ; expirations so far
RESULT          equ     IO_BASE+$FE
RESULT_PASS     equ     $600D
RESULT_FAIL     equ     $BAD0           ; + vector number, or + $FF from `test_failed`

;--- vector table ----------------------------------------------------------------------
        org     0
        dc.l    STACK_TOP               ; 0: reset SSP
        dc.l    start                   ; 1: reset PC
        rept    254
        if      REPTN+2==2
        dc.l    bus_error
        else
        if      REPTN+2==29
        dc.l    timer_isr
        else
        dc.l    exc_stubs+REPTN*10
        endif
        endif
        endr

;--- exception stubs --------------------------------------------------------------------
        org     $400
exc_stubs:
        rept    254
        move.w  #(RESULT_FAIL+REPTN+2),RESULT
        bra.s   *
        endr

; A failed check: RESULT_FAIL+$FF, then stop.
test_failed:
        move.w  #(RESULT_FAIL+$FF),RESULT
        bra.s   *
