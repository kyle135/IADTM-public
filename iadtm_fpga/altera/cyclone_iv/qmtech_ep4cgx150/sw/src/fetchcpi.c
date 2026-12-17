// Author: Kyle D. Gilsdorf
// FEAT-039 board test: instruction-fetch cycles per instruction on the GX150.
//
// The kernels of iadtm_ip/units/cpu/mips32_1x4/hvl/fetch_cpi_tb.sv (make fetch_cpi), built at
// run time as machine code in SDRAM and timed with CP0 Count (one count per 25 MHz cycle):
//   K1 straight line: 128 addiu per pass, 8 passes            (kseg0, cached)
//   K2 loop inside one line: addiu, addiu, bne, nop, 1000x     (kseg0, cached)
//   K3 loop across two lines: six instructions from word 2     (kseg0, cached)
//   K4 branch chain: 16 lines, a taken branch to the next, 64x (kseg0, cached)
//   K5 straight line: 256 addiu once                          (kseg1, uncached)
//   K6 K3's loop, 100x                                        (kseg1, uncached)
// The code is written through kseg1 (uncached, no D-cache) at physical CODE_PHYS, below the
// stage-0 .data/stack window at the top of SDRAM #1. Each kernel runs twice: the first run
// fills the I-cache (cold), the second hits it (warm). The cost of calling an empty kernel is
// subtracted. Kernels use only t0-t2, which the caller may clobber.
//
// The call overhead and each kernel's cold and warm cycles go to RESULT_ADDR + 8 onwards,
// then 0 and DONE_MAGIC to RESULT_ADDR, before the UART report, so hvl/stage0_boot_tb.sv
// (+MODE=fetchcpi, make fetchcpi_board_check) can compare the board with fpga_top in
// simulation without simulating 9600 baud.
//
// Build into the boot ROM with: make bit ROM_PROGRAM=fetchcpi (from the board directory).
// HOST_TEST builds a host program that writes the generated code to a file for objdump.
#include <stdint.h>

#define CODE_PHYS        0x00100000u
#define KSEG0(p)         (0x80000000u | (p))
#define KSEG1(p)         (0xA0000000u | (p))

// MIPS32 encodings for the few instructions the kernels use.
#define R_ZERO 0u
#define R_T0   8u
#define R_T1   9u
#define R_T2   10u
#define R_RA   31u
#define I_ADDIU(rt, rs, imm) (0x24000000u | ((rs) << 21) | ((rt) << 16) | ((uint32_t)(imm) & 0xFFFFu))
#define I_ORI(rt, rs, imm)   (0x34000000u | ((rs) << 21) | ((rt) << 16) | ((uint32_t)(imm) & 0xFFFFu))
#define I_NOP                0x00000000u
#define I_JR_RA              (0x00000008u | (R_RA << 21))

typedef struct {
    const char *name;
    uint32_t    offset;     // entry, bytes from CODE_PHYS
    uint32_t    instrs;     // instructions executed per call, the jr ra and its slot included
    int         uncached;   // call through kseg1
} kernel_t;

#ifdef HOST_TEST
#include <stdio.h>
static uint32_t host_mem[0x4000];
static void put(uint32_t off, uint32_t w) { host_mem[off >> 2] = w; }
#else
static void put(uint32_t off, uint32_t w) { *(volatile uint32_t *)KSEG1(CODE_PHYS + off) = w; }
#endif

// Branch from the word at byte offset 'at' to byte offset 'to'.
static uint32_t branch(uint32_t op, uint32_t rs, uint32_t rt, uint32_t at, uint32_t to) {
    int32_t words = ((int32_t)to - (int32_t)(at + 4u)) / 4;
    return (op << 26) | (rs << 21) | (rt << 16) | ((uint32_t)words & 0xFFFFu);
}
#define I_BNE(rs, rt, at, to) branch(5u, rs, rt, at, to)
#define I_BEQ(rs, rt, at, to) branch(4u, rs, rt, at, to)

// Each kernel gets its own 4 KB region, so no two share an I-cache line or index set.
#define REGION(n)  ((uint32_t)(n) * 0x1000u)

static kernel_t kernels[7];

static void build(void) {
    uint32_t o, l;
    int k = 0;

    // K0: empty call, for the call overhead
    o = REGION(0);
    put(o, I_JR_RA); put(o + 4, I_NOP);
    kernels[k++] = (kernel_t){ "K0 empty call", REGION(0), 2, 0 };

    // K1: ori at word 3, loop from the next line
    o = REGION(1) + 12; put(o, I_ORI(R_T2, R_ZERO, 8)); o += 4; l = o;
    for (int i = 0; i < 128; i++, o += 4) put(o, I_ADDIU(R_T1, R_T1, 1));
    put(o, I_ADDIU(R_T2, R_T2, -1)); o += 4;
    put(o, I_BNE(R_T2, R_ZERO, o, l)); o += 4;
    put(o, I_NOP); o += 4;
    put(o, I_JR_RA); put(o + 4, I_NOP);
    kernels[k++] = (kernel_t){ "K1 straight line, cached", REGION(1) + 12, 1 + 8 * (128 + 3) + 2, 0 };

    // K2: the four-instruction loop fills one line
    o = REGION(2) + 12; put(o, I_ORI(R_T2, R_ZERO, 1000)); o += 4; l = o;
    put(o, I_ADDIU(R_T1, R_T1, 1)); o += 4;
    put(o, I_ADDIU(R_T2, R_T2, -1)); o += 4;
    put(o, I_BNE(R_T2, R_ZERO, o, l)); o += 4;
    put(o, I_NOP); o += 4;
    put(o, I_JR_RA); put(o + 4, I_NOP);
    kernels[k++] = (kernel_t){ "K2 loop in one line, cached", REGION(2) + 12, 1 + 1000 * 4 + 2, 0 };

    // K3 (and K6 with 100 iterations): six instructions from word 2, across two lines
    for (int pass = 0; pass < 2; pass++) {
        uint32_t base = REGION(3 + pass), n = pass ? 100u : 1000u;
        o = base + 20; put(o, I_ORI(R_T2, R_ZERO, n)); o += 4; l = o;
        put(o, I_ADDIU(R_T1, R_T1, 1)); o += 4;
        put(o, I_ADDIU(R_T1, R_T1, 1)); o += 4;
        put(o, I_ADDIU(R_T1, R_T1, 1)); o += 4;
        put(o, I_ADDIU(R_T2, R_T2, -1)); o += 4;
        put(o, I_BNE(R_T2, R_ZERO, o, l)); o += 4;
        put(o, I_NOP); o += 4;
        put(o, I_JR_RA); put(o + 4, I_NOP);
        kernels[k++] = (kernel_t){ pass ? "K6 loop over two lines, uncached" : "K3 loop over two lines, cached",
                                   base + 20, 1 + n * 6 + 2, pass };
    }

    // K4: sixteen links, one per line; each but the last branches to the next line
    o = REGION(5) + 12; put(o, I_ORI(R_T2, R_ZERO, 64)); l = REGION(5) + 16;
    for (int i = 0; i < 16; i++) {
        o = l + 16u * (uint32_t)i;
        if (i < 15) {
            put(o, I_BEQ(R_ZERO, R_ZERO, o, o + 16)); put(o + 4, I_NOP);
        } else {
            put(o, I_ADDIU(R_T2, R_T2, -1));
            put(o + 4, I_BNE(R_T2, R_ZERO, o + 4, l)); put(o + 8, I_NOP);
            put(o + 12, I_JR_RA); put(o + 16, I_NOP);
        }
    }
    kernels[k++] = (kernel_t){ "K4 branch chain, cached", REGION(5) + 12, 1 + 64 * (15 * 2 + 3) + 2, 0 };

    // K5: 256 straight-line instructions, run once uncached
    o = REGION(6);
    for (int i = 0; i < 256; i++, o += 4) put(o, I_ADDIU(R_T1, R_T1, 1));
    put(o, I_JR_RA); put(o + 4, I_NOP);
    kernels[k++] = (kernel_t){ "K5 straight line, uncached", REGION(6), 256 + 2, 1 };
}

#ifdef HOST_TEST
int main(int argc, char **argv) {
    build();
    FILE *f = fopen(argc > 1 ? argv[1] : "fetchcpi_code.bin", "wb");
    fwrite(host_mem, 1, REGION(7), f);
    fclose(f);
    for (int k = 0; k < 7; k++)
        printf("%-34s entry 0x%05x  %u instructions\n", kernels[k].name, kernels[k].offset, kernels[k].instrs);
    return 0;
}
#else

// APB peripheral window through kseg1; UART is slot 2 (see main.c).
#define RESULT_ADDR      ((uintptr_t)0xA1FE0000u)  // below the stage-0 RAM (linker.ld)
#define DONE_MAGIC       0x600DF00Du
#define UART_BASE_ADDR   ((uintptr_t)0xB0000080u)
#define UART_TXDATA_OFF  ((uintptr_t)0x00u)
#define UART_BAUD_OFF    ((uintptr_t)0x04u)
#define UART_STATUS_OFF  ((uintptr_t)0x0Cu)
#define UART_TXRDY_MASK  (1u << 3)

static inline uint32_t mmio_read32(uintptr_t a) { return *(volatile uint32_t *)a; }
static inline void mmio_write32(uintptr_t a, uint32_t v) { *(volatile uint32_t *)a = v; }

static void uart_putc(char c) {
    while ((mmio_read32(UART_BASE_ADDR + UART_STATUS_OFF) & UART_TXRDY_MASK) == 0u) { }
    mmio_write32(UART_BASE_ADDR + UART_TXDATA_OFF, (uint32_t)(uint8_t)c);
}

static void uart_puts(const char *s) {
    while (*s != '\0') {
        if (*s == '\n') uart_putc('\r');
        uart_putc(*s++);
    }
}

// Unsigned decimal, right-aligned in 'width' columns. No divide: mips32_1's DIVU is 34
// cycles and the compiler's call into libgcc is not linked, so subtract powers of ten.
static void uart_putu(uint32_t v, int width) {
    static const uint32_t pow10[] = { 1000000000u, 100000000u, 10000000u, 1000000u, 100000u,
                                      10000u, 1000u, 100u, 10u, 1u };
    char buf[11];
    int n = 0, started = 0;
    for (int i = 0; i < 10; i++) {
        char d = '0';
        while (v >= pow10[i]) { v -= pow10[i]; d++; }
        if (d != '0' || started || i == 9) { buf[n++] = d; started = 1; }
    }
    for (int i = n; i < width; i++) uart_putc(' ');
    for (int i = 0; i < n; i++) uart_putc(buf[i]);
}

// CPI x 100 by repeated subtraction (no divide), printed as d.dd.
static void uart_put_cpi(uint32_t cycles, uint32_t instrs) {
    uint32_t q = 0, r = cycles * 100u;
    while (r >= instrs) { r -= instrs; q++; }
    uint32_t whole = 0;
    while (q >= 100u) { q -= 100u; whole++; }
    uart_putu(whole, 3);
    uart_putc('.');
    char tens = '0';
    while (q >= 10u) { q -= 10u; tens++; }
    uart_putc(tens);
    uart_putc((char)('0' + q));
}

// CP0 Count. mips32_1 has no MFC0 interlock, so pad before the result is used.
static inline uint32_t cp0_count(void) {
    uint32_t c;
    __asm__ volatile("mfc0 %0, $9\n\tnop\n\tnop\n\tnop\n\tnop" : "=r"(c) : : "memory");
    return c;
}

static uint32_t time_call(const kernel_t *k) {
    void (*fn)(void) = (void (*)(void))(uintptr_t)
        (k->uncached ? KSEG1(CODE_PHYS + k->offset) : KSEG0(CODE_PHYS + k->offset));
    uint32_t t0 = cp0_count();
    fn();
    uint32_t t1 = cp0_count();
    return t1 - t0;
}

int main(void) {
    volatile uint32_t *result = (volatile uint32_t *)RESULT_ADDR;
    uint32_t cold[7], warm[7];
    build();

    // Call overhead: the empty kernel, warm, called through kseg0
    (void)time_call(&kernels[0]);
    uint32_t overhead = time_call(&kernels[0]);
    for (int k = 1; k < 7; k++) {
        cold[k] = time_call(&kernels[k]) - overhead;
        warm[k] = time_call(&kernels[k]) - overhead;
    }
    result[2] = overhead;
    for (int k = 1; k < 7; k++) { result[1 + 2 * k] = cold[k]; result[2 + 2 * k] = warm[k]; }
    result[0] = 0u;
    result[1] = DONE_MAGIC;

    mmio_write32(UART_BASE_ADDR + UART_BAUD_OFF, 9600u);
    uart_puts("\nIADTM FEAT-039 fetch CPI (GX150, 25 MHz)\n");
    uart_puts("call overhead (cycles): ");
    uart_putu(overhead, 1);
    uart_puts("\n\nkernel                              instrs   cold cyc  cold CPI   warm cyc  warm CPI\n");

    for (int k = 1; k < 7; k++) {
        uart_puts(kernels[k].name);
        int len = 0;
        while (kernels[k].name[len] != '\0') len++;
        for (int i = len; i < 34; i++) uart_putc(' ');
        uart_putu(kernels[k].instrs, 8);
        uart_putu(cold[k], 11);
        uart_put_cpi(cold[k], kernels[k].instrs);
        uart_putc(' '); uart_putc(' '); uart_putc(' ');
        uart_putu(warm[k], 10);
        uart_put_cpi(warm[k], kernels[k].instrs);
        uart_puts("\n");
    }
    uart_puts("\ndone\n");
    while (1) { }
    return 0;
}
#endif
