; ---------------------------------------------------------------------------
;  EhBASIC platform glue for IADTM EP4CE6 board
;  Memory map:
;    $0000-$00FF  zero page (EhBASIC ZP variables)
;    $0100-$01FF  stack
;    $0200-$02FF  EhBASIC page-2 vectors (VEC_IN, VEC_OUT, etc.)
;    $0300-$BFFF  user BASIC RAM
;    $C000-$EFFF  EhBASIC ROM (assembled basic.asm)
;    $F000-$FFFF  boot ROM (this file: I/O stubs + vectors)
;
;  MMIO (from fpga_top.sv):
;    $1040  APB PS/2 DATA   (read clears rx_valid)
;    $1044  APB PS/2 STATUS (bit 0 = rx_valid)
;    $1048  APB PS/2 CTRL   (bit 0 = irq_enable)
;    $1080  APB UART TXDATA (write to transmit)
;    $108C  APB UART STATUS (bit 0 = rx_valid)
;    $1090  APB UART RXDATA (read clears rx_valid)
; ---------------------------------------------------------------------------

PS2_DATA        = $1040
PS2_STATUS      = $1044
PS2_CTRL        = $1048
UART_TXDATA     = $1080
UART_STATUS     = $108C
UART_RXDATA     = $1090

; EhBASIC vector table (page 2)
VEC_IN          = $0204
VEC_OUT         = $0206

; EhBASIC cold-start entry
LAB_COLD        = $C000

; ---------------------------------------------------------------------------
;  Boot ROM starts at $F000
; ---------------------------------------------------------------------------
        *=      $F000

; ---------------------------------------------------------------------------
;  Character input routine
;  Returns character in A (Z=0 = valid char, Z=1 = no char yet).
;  EhBASIC calls this via JMP (VEC_IN) and loops until Z=0.
;  We give PS/2 priority; fall back to UART RX.
; ---------------------------------------------------------------------------
CHAR_IN:
        LDA     PS2_STATUS      ; check PS/2 rx_valid
        AND     #$01
        BEQ     CI_TRY_UART
        LDA     PS2_DATA        ; read and clear PS/2 latch
        RTS
CI_TRY_UART:
        LDA     UART_STATUS     ; check UART rx_valid
        AND     #$01
        BEQ     CI_NONE
        LDA     UART_RXDATA     ; read and clear UART latch
        RTS
CI_NONE:
        LDA     #$00            ; Z=1 means no character (EhBASIC will retry)
        RTS

; ---------------------------------------------------------------------------
;  Character output routine
;  Character to output is in A.
;  Writes to UART TXDATA.
; ---------------------------------------------------------------------------
CHAR_OUT:
        STA     UART_TXDATA
        RTS

; ---------------------------------------------------------------------------
;  Cold start: set up page-2 vectors and jump into EhBASIC
; ---------------------------------------------------------------------------
RESET:
        ; disable interrupts during init
        SEI

        ; init stack
        LDX     #$FF
        TXS

        ; enable PS/2 IRQ receive
        LDA     #$01
        STA     PS2_CTRL

        ; install I/O vectors into EhBASIC page-2 table
        LDA     #<CHAR_IN
        STA     VEC_IN
        LDA     #>CHAR_IN
        STA     VEC_IN+1
        LDA     #<CHAR_OUT
        STA     VEC_OUT
        LDA     #>CHAR_OUT
        STA     VEC_OUT+1

        ; jump to EhBASIC cold start
        JMP     LAB_COLD

; ---------------------------------------------------------------------------
;  IRQ handler: required by EhBASIC but we have no hardware IRQ sources yet
; ---------------------------------------------------------------------------
IRQ_HANDLER:
        RTI

; ---------------------------------------------------------------------------
;  NMI handler
; ---------------------------------------------------------------------------
NMI_HANDLER:
        RTI

; ---------------------------------------------------------------------------
;  6502 hardware vectors at $FFFA-$FFFF
; ---------------------------------------------------------------------------
        *=      $FFFA
        .word   NMI_HANDLER     ; NMI vector
        .word   RESET           ; RESET vector
        .word   IRQ_HANDLER     ; IRQ/BRK vector
