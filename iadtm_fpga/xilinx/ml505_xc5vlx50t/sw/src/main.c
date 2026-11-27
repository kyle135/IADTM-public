/*
 * ML505 bring-up firmware.
 *
 * Exercises the board's CPU-side peripherals and reports through the JTAG-visible
 * mailbox, so every result can be read with no serial cable:
 *
 *   MBOX(0)  0x600DC0DE once main starts
 *   MBOX(1)  stage reached: 1 started, 2 SRAM tested (the DDR2 test follows), 3 LCD initialized,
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
 * 115200 8N1 and UART0 echoes what it receives. The framebuffer shows a Mandelbrot
 * set, drawn in Q4.12 fixed point, whose palette then rotates in the main loop.
 *
 *   MBOX(15) Mandelbrot rows drawn (240 when done), then palette rotations
 *
 * DDR2 results go to the second mailbox (APB slot 6, also on the JTAG register):
 *
 *   MBOX2(0) 0xDD220001 test started, 0xDD220002 finished
 *   MBOX2(1) address-line test: bit k set if the word at byte offset 2^k (k 2-26)
 *            read back wrong; bit 0 if the word at offset 0 did (0 = pass)
 *   MBOX2(2) byte lanes: bytes 0x11-0x44 stored one at a time, read as a word
 *            (expect 0x44332211)
 *   MBOX2(3) then halfword 0xBEEF stored to the upper half (expect 0xBEEF2211)
 *   MBOX2(4) dense test errors over the first DDR2_TEST_WORDS words, two passes
 *   MBOX2(5) first failing byte offset, or 0xFFFFFFFF
 *   MBOX2(6) OR of (expected ^ read) over the failing words
 *   MBOX2(7) words tested per pass
 *   MBOX2(8-13) the first three address-line failures: offset, then word read
 */
#include <stdint.h>
#include "ml505.h"

/* At least `us` microseconds: each iteration takes one or more 40 ns clocks. */
#ifndef DELAY_LOOPS_PER_US
#define DELAY_LOOPS_PER_US 25u            /* 25 MHz CPU; simulation builds shorten it */
#endif

static void delay_us(uint32_t us)
{
    for (volatile uint32_t i = 0; i < us * DELAY_LOOPS_PER_US; i++)
        ;
}

/* ---------------------------------------------------------------- DDR2 */

#ifndef DDR2_TEST_WORDS
#define DDR2_TEST_WORDS (1024u * 1024u / 4u)   /* 1 MB: every bank, column and 32 rows */
#endif

static void ddr2_test(void)
{
    volatile uint32_t *const d = (volatile uint32_t *)ML505_DDR2;
    volatile uint8_t  *const b = (volatile uint8_t *)ML505_DDR2;
    volatile uint16_t *const h = (volatile uint16_t *)ML505_DDR2;
    uint32_t bad = 0;

    for (uint32_t i = 1; i < 16; i++)
        MBOX2(i) = 0;
    MBOX2(0) = 0xDD220001u;

    /* Address lines: write every location first, then check them all, so two
       addresses that land on the same cell show up. */
    d[0] = 0xA5A5A5A5u;
    for (uint32_t k = 2; k < 27; k++)
        d[(1u << k) / 4u] = 0x5A000000u | k;
    uint32_t nfail = 0;
    uint32_t got = d[0];
    if (got != 0xA5A5A5A5u) {
        bad |= 1u;
        MBOX2(8) = 0; MBOX2(9) = got; nfail = 1;
    }
    for (uint32_t k = 2; k < 27; k++) {
        got = d[(1u << k) / 4u];
        if (got != (0x5A000000u | k)) {
            bad |= 1u << k;
            if (nfail < 3) {
                MBOX2(8 + 2u * nfail) = 1u << k;
                MBOX2(9 + 2u * nfail) = got;
                nfail++;
            }
        }
    }
    MBOX2(1) = bad;

    /* Byte and halfword lanes, at byte offset 64. */
    b[64] = 0x11; b[65] = 0x22; b[66] = 0x33; b[67] = 0x44;
    MBOX2(2) = d[16];
    h[33] = 0xBEEF;
    MBOX2(3) = d[16];

    /* Dense: a different word at every address, then the complement. */
    uint32_t errors = 0, first = 0xFFFFFFFFu, diff = 0;
    for (uint32_t pass = 0; pass < 2; pass++) {
        const uint32_t flip = pass ? 0xFFFFFFFFu : 0u;
        for (uint32_t i = 0; i < DDR2_TEST_WORDS; i++)
            d[i] = (i * 0x9E3779B1u) ^ flip;
        for (uint32_t i = 0; i < DDR2_TEST_WORDS; i++) {
            const uint32_t want = (i * 0x9E3779B1u) ^ flip;
            const uint32_t got  = d[i];
            if (got != want) {
                if (errors == 0)
                    first = 4u * i;
                errors++;
                diff |= got ^ want;
            }
        }
    }
    MBOX2(4) = errors;
    MBOX2(5) = first;
    MBOX2(6) = diff;
    MBOX2(7) = DDR2_TEST_WORDS;
    MBOX2(0) = 0xDD220002u;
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

/* ---------------------------------------------------------------- graphics */

#define MANDEL_ITER 64u

/* Index 0 is black (inside the set); 1-255 a repeating rainbow. */
static uint32_t rainbow(uint32_t i)
{
    const uint32_t seg = (i % 192u) / 32u, t = (i % 32u) * 2u;   /* 6 segments of 32 */
    switch (seg) {
    case 0:  return FB_RGB(63, t, 0);
    case 1:  return FB_RGB(63 - t, 63, 0);
    case 2:  return FB_RGB(0, 63, t);
    case 3:  return FB_RGB(0, 63 - t, 63);
    case 4:  return FB_RGB(t, 0, 63);
    default: return FB_RGB(63, 0, 63 - t);
    }
}

static void palette_set(uint32_t phase)
{
    FB_PALETTE(0) = 0;
    for (uint32_t n = 1; n < 256; n++)
        FB_PALETTE(n) = rainbow(n * 3u + phase);
}

/* Q4.12 fixed point: 1.0 = 4096. The view is x -2.5..1.0, y -1.2..1.2. */
static void mandelbrot(void)
{
    const int32_t x0 = -10240, dx = 45;      /* 3.5 / 320 = 0.0109 = 44.8 / 4096 */
    const int32_t y0 = -4915,  dy = 41;      /* 2.4 / 240 = 0.0100 = 41.0 / 4096 */
    volatile uint8_t *const fb = FB_PIXELS;

    for (uint32_t py = 0; py < FB_HEIGHT; py++) {
        const int32_t cy = y0 + (int32_t)py * dy;
        for (uint32_t px = 0; px < FB_WIDTH; px++) {
            const int32_t cx = x0 + (int32_t)px * dx;
            int32_t zx = 0, zy = 0;
            uint32_t it = 0;
            while (it < MANDEL_ITER) {
                const int32_t xx = (zx * zx) >> 12, yy = (zy * zy) >> 12;
                if (xx + yy > (4 << 12))
                    break;
                zy = ((zx * zy) >> 11) + cy;       /* 2 * zx * zy */
                zx = xx - yy + cx;
                it++;
            }
            fb[py * FB_WIDTH + px] = (it == MANDEL_ITER) ? 0u : (uint8_t)(1u + it * 4u);
        }
        MBOX(15) = py + 1u;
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
    ddr2_test();

    lcd_init();
    lcd_goto(0, 0);
    lcd_puts((MBOX2(1) | MBOX2(4)) ? "ML505 DDR2 FAIL" : "ML505 DDR2 ok");
    lcd_goto(1, 0);
    lcd_puts(MBOX(2) ? "SRAM FAIL" : "mips32_1 alive");
    MBOX(1) = 3;

    uart_init(UART0_BASE);
    uart_init(UART1_BASE);
    uart_puts(UART0_BASE, "\nIADTM ML505: mips32_1 on UART0, echoing\n");
    uart_puts(UART1_BASE, "\nIADTM ML505: mips32_1 on UART1\n");
    MBOX(1) = 4;

    palette_set(0);
    FB_CONTROL = 1;                       /* show the framebuffer while it is drawn */
    mandelbrot();
    MBOX(1) = 5;
    uint32_t phase = 0;
    for (uint32_t n = 0;; n++) {
        MBOX(4) = n;
        if (FB_CONTROL & FB_STATUS_VBLANK) {   /* once per frame, during blanking */
            palette_set(++phase);
            MBOX(15) = 240u + phase;
            while (FB_CONTROL & FB_STATUS_VBLANK)
                ;
        }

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
