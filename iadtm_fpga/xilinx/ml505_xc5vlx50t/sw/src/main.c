/*
 * ML505 bring-up firmware.
 *
 * Exercises the board's CPU-side peripherals and reports through the JTAG-visible
 * mailbox, so every result can be read with no serial cable:
 *
 *   MBOX(0)  0x600DC0DE once main starts
 *   MBOX(1)  stage reached: 1 started, 2 SRAM tested, 3 LCD initialized,
 *            4 UART banners sent, 5 main loop
 *   MBOX(2)  SRAM word-test errors (0 = pass)
 *   MBOX(3)  first failing SRAM byte address, or 0xFFFFFFFF
 *   MBOX(4)  main-loop count
 *   MBOX(5)  PS/2 bytes received
 *   MBOX(6)  last PS/2 byte
 *   MBOX(7)  PS/2 receive errors
 *   MBOX(8)  UART0 bytes received (each is echoed)
 *   MBOX(9)  SRAM byte-lane check: bytes 0x11, 0x22, 0x33, 0x44 stored one at a time
 *            to byte addresses 0-3, read back as a word (expect 0x44332211)
 *   MBOX(10) OR of (expected ^ read) over every failing word: which data bits fail
 *   MBOX(11) first failure: expected word
 *   MBOX(12) first failure: word read
 *   MBOX(13) first failure: the same word read again straight after
 *   MBOX(14) errors in pass 0 (pass 1 writes the complement)
 *
 * The LCD shows a banner, then the last PS/2 byte; UART0 and UART1 send a banner at
 * 115200 8N1 and UART0 echoes what it receives.
 */
#include <stdint.h>
#include "ml505.h"

/* At least `us` microseconds: each iteration takes one or more 100 ns clocks. */
#ifndef DELAY_LOOPS_PER_US
#define DELAY_LOOPS_PER_US 10u            /* 10 MHz CPU; simulation builds shorten it */
#endif

static void delay_us(uint32_t us)
{
    for (volatile uint32_t i = 0; i < us * DELAY_LOOPS_PER_US; i++)
        ;
}

/* ---------------------------------------------------------------- SRAM */

static void sram_test(void)
{
    volatile uint32_t *const w = (volatile uint32_t *)ML505_SRAM;
#ifdef SRAM_TEST_WORDS
    const uint32_t words = SRAM_TEST_WORDS;  /* shortened for simulation */
#else
    const uint32_t words = ML505_SRAM_FREE / 4u;
#endif
    uint32_t errors = 0;
    uint32_t first = 0xFFFFFFFFu;

    for (uint32_t pass = 0; pass < 2; pass++) {
        const uint32_t flip = pass ? 0xFFFFFFFFu : 0u;
        for (uint32_t i = 0; i < words; i++)
            w[i] = (i * 0x9E3779B9u) ^ flip;
        for (uint32_t i = 0; i < words; i++) {
            const uint32_t want = (i * 0x9E3779B9u) ^ flip;
            const uint32_t got = w[i];
            if (got != want) {
                if (first == 0xFFFFFFFFu) {
                    first = i * 4u;
                    MBOX(11) = want;
                    MBOX(12) = got;
                    MBOX(13) = w[i];
                }
                MBOX(10) = MBOX(10) | (got ^ want);
                errors++;
            }
        }
        if (pass == 0)
            MBOX(14) = errors;
    }
    MBOX(2) = errors;
    MBOX(3) = first;

    volatile uint8_t *const b = (volatile uint8_t *)ML505_SRAM;
    w[0] = 0;
    b[0] = 0x11;
    b[1] = 0x22;
    b[2] = 0x33;
    b[3] = 0x44;
    MBOX(9) = w[0];
}

/* ---------------------------------------------------------------- LCD */

static void lcd_put(uint32_t v)
{
    while (LCD_STATUS & LCD_BUSY)
        ;
    LCD_DATA = v;
}

static void lcd_cmd(uint8_t c)  { lcd_put(c); }
static void lcd_char(char c)    { lcd_put(LCD_RS | (uint8_t)c); }

static void lcd_puts(const char *s)
{
    while (*s)
        lcd_char(*s++);
}

static void lcd_goto(uint32_t line, uint32_t col)
{
    lcd_cmd((uint8_t)(0x80u | ((line ? 0x40u : 0x00u) + col)));
}

/* HD44780 4-bit initialization by instruction (the ST7066U follows it). */
static void lcd_init(void)
{
    delay_us(50000);                      /* > 40 ms after power-on                 */
    lcd_put(LCD_NIBBLE | 0x30);           /* function set, 8-bit                    */
    delay_us(5000);                       /* > 4.1 ms                               */
    lcd_put(LCD_NIBBLE | 0x30);
    delay_us(200);                        /* > 100 us                               */
    lcd_put(LCD_NIBBLE | 0x30);
    lcd_put(LCD_NIBBLE | 0x20);           /* function set, 4-bit                    */
    lcd_cmd(0x28);                        /* 4-bit, 2 lines, 5 x 8 dots             */
    lcd_cmd(0x08);                        /* display off                            */
    lcd_cmd(0x01);                        /* clear                                  */
    lcd_cmd(0x06);                        /* entry mode: increment, no shift        */
    lcd_cmd(0x0C);                        /* display on, cursor off                 */
}

/* ---------------------------------------------------------------- UART */

static void uart_init(uint32_t base)
{
    UART_BAUD(base) = 115200u;
    UART_CTRL(base) = (3u << 2);          /* 16x oversampling, 1 stop bit, 8 data   */
}

static void uart_putc(uint32_t base, char c)
{
    while (!(UART_STATUS(base) & UART_STATUS_TX_READY))
        ;
    UART_TXDATA(base) = (uint8_t)c;
}

static void uart_puts(uint32_t base, const char *s)
{
    while (*s) {
        if (*s == '\n')
            uart_putc(base, '\r');
        uart_putc(base, *s++);
    }
}

/* ---------------------------------------------------------------- main */

static char hex_digit(uint32_t v)
{
    v &= 0xFu;
    return (char)(v < 10u ? '0' + v : 'A' + v - 10u);
}

int main(void)
{
    /* A JTAG rerun restarts the CPU but not the mailbox: clear old results. */
    for (uint32_t i = 1; i < 16; i++)
        MBOX(i) = 0;
    MBOX(0) = 0x600DC0DEu;
    MBOX(1) = 1;

    sram_test();
    MBOX(1) = 2;

    lcd_init();
    lcd_goto(0, 0);
    lcd_puts("IADTM ML505");
    lcd_goto(1, 0);
    lcd_puts(MBOX(2) ? "SRAM FAIL" : "mips32_1 alive");
    MBOX(1) = 3;

    uart_init(UART0_BASE);
    uart_init(UART1_BASE);
    uart_puts(UART0_BASE, "\nIADTM ML505: mips32_1 on UART0, echoing\n");
    uart_puts(UART1_BASE, "\nIADTM ML505: mips32_1 on UART1\n");
    MBOX(1) = 4;

    MBOX(1) = 5;
    for (uint32_t n = 0;; n++) {
        MBOX(4) = n;

        uint32_t st = PS2_STATUS;
        if (st & PS2_STATUS_ERRORS) {
            MBOX(7) = MBOX(7) + 1u;
            PS2_CONTROL = PS2_CONTROL_CLEAR_ERR;
        }
        if (st & PS2_STATUS_RX_VALID) {
            uint32_t key = PS2_DATA & 0xFFu;
            MBOX(5) = MBOX(5) + 1u;
            MBOX(6) = key;
            lcd_goto(1, 0);
            lcd_puts("PS/2 key: ");
            lcd_char(hex_digit(key >> 4));
            lcd_char(hex_digit(key));
            lcd_puts("    ");
        }

        if (UART_STATUS(UART0_BASE) & UART_STATUS_RX_VALID) {
            char c = (char)UART_RXDATA(UART0_BASE);
            MBOX(8) = MBOX(8) + 1u;
            uart_putc(UART0_BASE, c);
        }
    }
}
