/* Author: Kyle D. Gilsdorf */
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
 *   MBOX2(0) 0xDD220001 quick test started, 0xDD220002 quick test finished
 *            (the soak test then runs in the main loop)
 *   MBOX2(1) address-line test: bit k set if the word at byte offset 2^k (k 2-27)
 *            read back wrong; bit 0 if the word at offset 0 did; bit 1 if the same
 *            word reached through kseg1 and through the TLB differed (0 = pass).
 *            Offsets up to 2^26 go through kseg1, 2^27 through the TLB.
 *   MBOX2(2) byte lanes: bytes 0x11-0x44 stored one at a time, read as a word
 *            (expect 0x44332211)
 *   MBOX2(3) then halfword 0xBEEF stored to the upper half (expect 0xBEEF2211)
 *   MBOX2(4) dense test errors over the first DDR2_TEST_WORDS words, two passes
 *   MBOX2(5) first failing byte offset, or 0xFFFFFFFF
 *   MBOX2(6) OR of (expected ^ read) over the failing words
 *   MBOX2(7) soak: full 256 MB passes completed (each writes every word, then
 *            reads every word back; the pattern changes every pass)
 *   MBOX2(8) soak: errors, all passes
 *   MBOX2(9) soak: progress, the byte offset being worked on; bit 31 set while reading
 *   MBOX2(10) soak: first failing byte offset, or 0xFFFFFFFF
 *   MBOX2(11) soak: OR of (expected ^ read) over the failing words
 *   MBOX2(12-15) written by an exception (crt0.S): vector 0x200 or 0x380, BadVAddr,
 *            Cause, EPC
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

/* ---------------------------------------------------------------- TLB */

/* Write TLB entry `index`: the 8 KB pair at virtual `va` (8 KB aligned) maps its even
   4 KB page to physical `pa_even` and its odd page to `pa_odd`, global, valid,
   writable and uncached. */
static void tlb_map(uint32_t index, uint32_t va, uint32_t pa_even, uint32_t pa_odd)
{
    const uint32_t flags = TLB_LO_C_UNCACHED | TLB_LO_D | TLB_LO_V | TLB_LO_G;
    const uint32_t hi  = va & ~(TLB_PAIR_BYTES - 1u);       /* ASID 0 */
    const uint32_t lo0 = TLB_LO_PFN(pa_even) | flags;
    const uint32_t lo1 = TLB_LO_PFN(pa_odd)  | flags;
    __asm__ volatile(
        ".set push\n\t.set noreorder\n\t"
        "mtc0  %0, $0\n\t"          /* Index    */
        "mtc0  %1, $10\n\t"         /* EntryHi  */
        "mtc0  %2, $2\n\t"          /* EntryLo0 */
        "mtc0  %3, $3\n\t"          /* EntryLo1 */
        "mtc0  $0, $5\n\t"          /* PageMask: 4 KB pages */
        "nop\n\tnop\n\t"
        "tlbwi\n\t"
        "nop\n\tnop\n\tnop\n\tnop\n\t"
        ".set pop"
        : : "r"(TLB_INDEX(index)), "r"(hi), "r"(lo0), "r"(lo1) : "memory");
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
    /* Offset 2^27, the upper 128 MB, only through the TLB: entry 0's even page maps
       it at kseg2, its odd page maps offset 0 there too. */
    volatile uint32_t *const hi  = (volatile uint32_t *)KSEG2;
    volatile uint32_t *const lo0 = (volatile uint32_t *)(KSEG2 + TLB_PAGE_BYTES);
    tlb_map(0, KSEG2, ML505_DDR2_PHYS_ALL + (1u << 27), ML505_DDR2_PHYS_ALL);
    hi[0] = 0x5A00001Bu;
    if (d[0] != 0xA5A5A5A5u)
        bad |= 1u;
    for (uint32_t k = 2; k < 27; k++)
        if (d[(1u << k) / 4u] != (0x5A000000u | k))
            bad |= 1u << k;
    if (hi[0] != 0x5A00001Bu)
        bad |= 1u << 27;
    /* The same word through kseg1 and through the TLB, both ways. */
    if (lo0[0] != 0xA5A5A5A5u)
        bad |= 2u;
    lo0[129] = 0xC3C3A55Au;
    if (d[129] != 0xC3C3A55Au)
        bad |= 2u;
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
    MBOX2(10) = 0xFFFFFFFFu;
    MBOX2(0) = 0xDD220002u;
}

/* Soak: all 256 MB through the TLB, one 4 KB page per call so the main loop keeps
   running (a page takes about 0.6 ms, less than vertical blank). Each pass writes
   every word, then reads every word back, so each word waits a full half pass
   (about 40 s) on refresh alone. The pattern depends on the word's address and the
   pass, and odd passes use the complement, so every bit is written as 0 and 1. */
#define DDR2_SOAK_PAGES (ML505_DDR2_ALL_BYTES / TLB_PAGE_BYTES)

static uint32_t soak_pass, soak_page, soak_reading, soak_errors, soak_first, soak_diff;

static uint32_t soak_pattern(uint32_t word, uint32_t pass)
{
    const uint32_t seed = (pass >> 1) * 0x6D2B79F5u;
    return ((word * 0x9E3779B1u) ^ seed) ^ ((pass & 1u) ? 0xFFFFFFFFu : 0u);
}

/* Returns 1 when a pass finishes. */
static uint32_t ddr2_soak_step(void)
{
    const uint32_t slot = soak_page % (2u * TLB_ENTRIES);
    if (slot == 0)                        /* map the next 128 KB window, all 16 pairs */
        for (uint32_t n = 0; n < TLB_ENTRIES; n++) {
            const uint32_t pa = ML505_DDR2_PHYS_ALL + (soak_page + 2u * n) * TLB_PAGE_BYTES;
            tlb_map(n, KSEG2 + n * TLB_PAIR_BYTES, pa, pa + TLB_PAGE_BYTES);
        }

    volatile uint32_t *const p = (volatile uint32_t *)(KSEG2 + slot * TLB_PAGE_BYTES);
    const uint32_t base = soak_page * (TLB_PAGE_BYTES / 4u);
    MBOX2(9) = (soak_reading << 31) | (soak_page * TLB_PAGE_BYTES);
    if (!soak_reading) {
        for (uint32_t j = 0; j < TLB_PAGE_BYTES / 4u; j++)
            p[j] = soak_pattern(base + j, soak_pass);
    } else {
        for (uint32_t j = 0; j < TLB_PAGE_BYTES / 4u; j++) {
            const uint32_t want = soak_pattern(base + j, soak_pass);
            const uint32_t got  = p[j];
            if (got != want) {
                if (soak_errors == 0)
                    soak_first = 4u * (base + j);
                soak_errors++;
                soak_diff |= got ^ want;
            }
        }
        MBOX2(8) = soak_errors;
        MBOX2(10) = soak_errors ? soak_first : 0xFFFFFFFFu;
        MBOX2(11) = soak_diff;
    }

    if (++soak_page < DDR2_SOAK_PAGES)
        return 0;
    soak_page = 0;
    if (!soak_reading) {
        soak_reading = 1;
        return 0;
    }
    soak_reading = 0;
    MBOX2(7) = ++soak_pass;
    return 1;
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

static void lcd_dec(uint32_t v)
{
    char buf[10];
    uint32_t n = 0;
    do {
        buf[n++] = (char)('0' + v % 10u);
        v /= 10u;
    } while (v && n < sizeof buf);
    while (n)
        lcd_char(buf[--n]);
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

        if (ddr2_soak_step()) {             /* a full 256 MB pass finished */
            lcd_goto(0, 0);
            lcd_puts((soak_errors | MBOX2(1) | MBOX2(4)) ? "DDR2 FAIL pass " : "DDR2 ok pass ");
            lcd_dec(soak_pass);
            lcd_puts("  ");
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
