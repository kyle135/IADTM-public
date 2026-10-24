; ---------------------------------------------------------------------------
;  IADTM EP4CE6 platform monitor for EhBASIC V2.22
;  Replaces min_mon.asm with IADTM-specific I/O.
;
;  Memory map:
;    $0000-$00FF  zero page (EhBASIC ZP variables)
;    $0100-$01FF  stack
;    $0200-$02FF  EhBASIC page-2 vectors (VEC_IN, VEC_OUT, etc.)
;    $0300-$BFFF  user BASIC RAM  (Ram_base=$0300, Ram_top=$C000)
;    $C000-$FEFF  EhBASIC ROM
;    $FF00-$FFFF  this platform monitor code + 6502 vectors
;
;  MMIO:
;    $1040  APB PS/2 DATA   (read clears rx_valid)
;    $1044  APB PS/2 STATUS (bit0 = rx_valid)
;    $1048  APB PS/2 CTRL   (bit0 = irq_enable)
;    $1080  APB UART TXDATA (write to transmit byte)
;    $108C  APB UART STATUS (bit0 = rx_valid)
;    $1090  APB UART RXDATA (read clears rx_valid)
; ---------------------------------------------------------------------------

        .include "basic_ca65.asm"

; IRQ/NMI RAM vectors (same as min_mon.asm)
IRQ_vec = VEC_SV+2      ; IRQ code vector (in page 2 RAM)
NMI_vec = IRQ_vec+$0A   ; NMI code vector

        .segment "MONITOR"
        .org    $FF00

; MMIO addresses
PS2_DATA        = $1040
PS2_STATUS      = $1044
PS2_CTRL        = $1048
UART_TXDATA     = $1080
UART_STATUS     = $108C
UART_RXDATA     = $1090

        ; Keep the .org above: basic_ca65.asm leaves ca65 in absolute mode
        ; (.org $C000), so without it this code would be assembled for the
        ; address after EhBASIC while ld65 places it at the MONITOR start.
        ; The monitor is $8E bytes, so MONITOR in iadtm.cfg starts at $FF00
        ; ($FF80 leaves only $7A bytes below the vectors).

; ---------------------------------------------------------------------------
;  RESET entry point
; ---------------------------------------------------------------------------
RES_vec:
        CLD
        LDX     #$FF
        TXS

        ; enable PS/2 receive
        LDA     #$01
        STA     PS2_CTRL

        ; copy I/O vector table and IRQ/NMI code into page 2 RAM
        LDY     #END_CODE-LAB_vec
LAB_stlp:
        LDA     LAB_vec-1,Y
        STA     VEC_IN-1,Y
        DEY
        BNE     LAB_stlp

        ; print signon (Y=0 here)
LAB_signon:
        LDA     LAB_mess,Y
        BEQ     LAB_nokey
        JSR     V_OUTP
        INY
        BNE     LAB_signon

        ; wait for C or W keypress
LAB_nokey:
        JSR     V_INPT
        BCC     LAB_nokey

        AND     #$DF            ; force upper case
        CMP     #'W'
        BEQ     LAB_dowarm
        CMP     #'C'
        BNE     RES_vec
        JMP     LAB_COLD

LAB_dowarm:
        JMP     LAB_WARM

; ---------------------------------------------------------------------------
;  Character output – write A to UART TXDATA
; ---------------------------------------------------------------------------
ACIAout:
        STA     UART_TXDATA
        RTS

; ---------------------------------------------------------------------------
;  Character input – try PS/2 first, then UART RX
;  Returns: C=1 + char in A = byte received
;           C=0            = no byte yet
; ---------------------------------------------------------------------------
ACIAin:
        LDA     PS2_STATUS
        AND     #$01
        BEQ     CI_try_uart
        LDA     PS2_DATA        ; clears rx_valid in RTL
        SEC
        RTS
CI_try_uart:
        LDA     UART_STATUS
        AND     #$01
        BEQ     CI_none
        LDA     UART_RXDATA     ; clears rx_valid in RTL
        SEC
        RTS
CI_none:
no_load:
no_save:
        CLC
        RTS

; ---------------------------------------------------------------------------
;  Vector table copied into page-2 RAM at startup
; ---------------------------------------------------------------------------
LAB_vec:
        .word   ACIAin          ; VEC_IN  – char in
        .word   ACIAout         ; VEC_OUT – char out
        .word   no_load         ; VEC_LD  – load (not implemented)
        .word   no_save         ; VEC_SV  – save (not implemented)

; ---------------------------------------------------------------------------
;  IRQ handler (copied to RAM at IRQ_vec)
; ---------------------------------------------------------------------------
IRQ_CODE:
        PHA
        LDA     IrqBase
        LSR
        ORA     IrqBase
        STA     IrqBase
        PLA
        RTI

; ---------------------------------------------------------------------------
;  NMI handler (copied to RAM at NMI_vec)
; ---------------------------------------------------------------------------
NMI_CODE:
        PHA
        LDA     NmiBase
        LSR
        ORA     NmiBase
        STA     NmiBase
        PLA
        RTI

END_CODE:

LAB_mess:
        .byte   $0D,$0A,"IADTM EhBASIC [C]old/[W]arm ?",$00

; ---------------------------------------------------------------------------
;  6502 hardware vectors
; ---------------------------------------------------------------------------
        .segment "VECTORS"
        .org    $FFFA
        .word   NMI_vec
        .word   RES_vec
        .word   IRQ_vec
