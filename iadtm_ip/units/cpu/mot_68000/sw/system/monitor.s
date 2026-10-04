;---------------------------------------------------------------------------------------
; Gate 12 system bring-up monitor. Unlike sw/tests/*.s, this program is not run through
; the directed-test harness (harness_head.inc/harness_tail.inc, TRAP #0/#1): it is a
; standalone image that boots from its own reset vectors, prints a banner over a
; memory-mapped UART, then halts, on the real ROM/RAM/peripheral memory map implemented
; by hvl/mot_68000_system_tb.sv (see that file and README.md's Gate 12 section).
;---------------------------------------------------------------------------------------
RAM_TOP         equ     $00020000       ; top of RAM; also the boot SSP
UART_STATUS     equ     $00F00000       ; R: bit0 = TX ready
UART_TXDATA     equ     $00F00002       ; W: low byte transmitted
ETX             equ     3               ; banner terminator the bench watches for

;--- vector table ------------------------------------------------------------------------
        org     0
        dc.l    RAM_TOP                 ; 0: reset SSP
        dc.l    start                   ; 1: reset PC
        rept    254                     ; 2-255: any other exception halts here
        dc.l    fault
        endr

;--- fault stub: an exception the monitor didn't expect ----------------------------------
        org     $400
fault:
        stop    #$2700
        bra.s   fault

;--- entry: print the banner one character at a time, then halt -------------------------
        org     $1000
start:
        lea     (banner).l,a0
.next:
        move.b  (a0)+,d0
        beq.s   .done
.wait:
        move.w  (UART_STATUS).l,d1
        btst    #0,d1
        beq.s   .wait
        move.b  d0,(UART_TXDATA).l
        bra.s   .next
.done:
        move.b  #ETX,(UART_TXDATA).l
        stop    #$2700                  ; bring-up complete

banner:
        dc.b    'IADTM MOT_68000 Gate 12 bring-up OK',0
        even

        end
