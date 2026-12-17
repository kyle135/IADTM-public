// Author: Kyle D. Gilsdorf
// FEAT-015 board test: the mips32_1x4 D-caches (dcache_4kb) on the GX150.
//
// Runs from the boot ROM on core 0, then on all four cores (core 0 releases 1-3 through
// mips32_1x4_irq_ctrl START_PC / CORE_RUN). Every test passes with the D-caches off too:
// the program checks values, and only the timing section tells the two builds apart.
//
// Core 0 alone, on DATA_PHYS (kseg0 = cached, kseg1 = uncached alias of the same bytes):
//   T1 kseg0 reads return what kseg1 wrote, cold (after CACHE invalidate) and warm
//   T2 kseg0 word stores on cached lines reach memory (kseg1) and the cache (kseg0)
//   T3 byte and halfword stores and LB/LBU/LH/LHU on cached lines, against a shadow
//   T4 a kseg1 store to a cached line updates the cached copy
//   T5 two addresses 4 KB apart (same index): reads alternate, stores to one keep the other
// All four cores, on SHARED_PHYS through kseg0 (cached):
//   T6 message passing: core 0 writes 16 data words and then a flag; cores 1-3 poll the
//      flag and check the data; each acknowledges; ROUNDS rounds. A consumer holds the
//      previous round's lines, so a missing snoop shows as stale data or a hung poll
//   T7 an LL/SC counter, NINC increments per core
//   T8 a plain load/add/store counter under an LL/SC spinlock, NINC increments per core
// Timing (core 0, CP0 Count, one count per 25 MHz cycle): 64 lines of LW (four per line)
// from kseg0 cold, kseg0 warm and kseg1, 64 lines of SW to kseg0 and kseg1, and the same
// loop with NOPs in place of the loads or stores, reported as cycles per access with the
// loop overhead included (the code runs uncached from the ROM, so a warm cached LW loop
// can beat the NOP loop).
//
// The error total and DONE_MAGIC go to RESULT_ADDR before the UART report, so
// hvl/stage0_boot_tb.sv (+MODE=dcache) can stop without simulating 9600 baud; the
// timing words follow them. Build into the boot ROM with
//   make bit ROM_PROGRAM=dctest                    (D-caches on, the default)
//   make bit ROM_PROGRAM=dctest REV=fpga_top_nodc  (D-caches off, syn/fpga_top_nodc.qsf)
#include <stdint.h>

#define KSEG0(p)         (0x80000000u | (p))
#define KSEG1(p)         (0xA0000000u | (p))

#define DATA_PHYS        0x00200000u    // core 0's tests, 8 KB
#define SHARED_PHYS      0x00300000u    // T6-T8, read and written through kseg0
#define CTRL_PHYS        0x00310000u    // per-core handshake words, kseg1 only
#define RESULT_ADDR      ((uintptr_t)0xA1FE0000u)  // below the stage-0 RAM (linker.ld)
#define DONE_MAGIC       0x600DF00Du
// Secondary stacks: core k uses the 4 KB below 0x01FD_0000 + (k + 1) * 0x1000 (kseg1).

#define ROUNDS           32u
#define NINC             256u
#define SPIN_LIMIT       2000000u       // a poll that runs this long counts as a hang

// SHARED_PHYS word offsets; each group starts a 16-byte line
#define SH_FLAG          0u
#define SH_DATA          4u             // 16 words, four lines
#define SH_ACK(k)        (32u + 4u * (k))
#define SH_COUNT         64u
#define SH_LOCK          68u
#define SH_PLAIN         72u
// CTRL_PHYS word offsets
#define CT_ERR(k)        (0u + (k))
#define CT_DONE(k)       (4u + (k))

#define IRQC_START_PC(k) ((uintptr_t)0xBFFE0080u + 4u * (k))
#define IRQC_CORE_RUN    ((uintptr_t)0xBFFE00C0u)

// APB peripheral window through kseg1; UART is slot 2 (see main.c).
#define UART_BASE_ADDR   ((uintptr_t)0xB0000080u)
#define UART_TXDATA_OFF  ((uintptr_t)0x00u)
#define UART_BAUD_OFF    ((uintptr_t)0x04u)
#define UART_STATUS_OFF  ((uintptr_t)0x0Cu)
#define UART_TXRDY_MASK  (1u << 3)

typedef volatile uint32_t vu32;
typedef volatile uint16_t vu16;
typedef volatile uint8_t  vu8;
typedef volatile int16_t  vs16;
typedef volatile int8_t   vs8;

static inline uint32_t mmio_read32(uintptr_t a) { return *(vu32 *)a; }
static inline void mmio_write32(uintptr_t a, uint32_t v) { *(vu32 *)a = v; }

//---------------------------------------------------------------------------------------
// Assembly: secondary entry, timing loops, cache and LL/SC helpers
//---------------------------------------------------------------------------------------
void worker(uint32_t core);
uint32_t time_lw(uintptr_t addr, uint32_t lines);
uint32_t time_sw(uintptr_t addr, uint32_t lines);
uint32_t time_nop(uintptr_t addr, uint32_t lines);

__asm__(
    ".set push\n"
    ".set noreorder\n"
    ".set noat\n"
    ".text\n"
    // A released secondary arrives here from crt0's START_PC jump: give it its own stack
    // and call worker(CPUNum), then park.
    ".globl sec_entry\n"
    "sec_entry:\n"
    "    mfc0  $8, $15, 1\n"
    "    nop\n    nop\n    nop\n    nop\n"   // no MFC0 interlock
    "    andi  $8, $8, 0x3ff\n"
    "    addiu $9, $8, 1\n"
    "    sll   $9, $9, 12\n"
    "    lui   $sp, 0xA1FD\n"
    "    addu  $sp, $sp, $9\n"
    "    addiu $sp, $sp, -16\n"
    "    jal   worker\n"
    "    move  $4, $8\n"
    "    j     park\n"
    "    nop\n"
    // Timing loops: a0 = address, a1 = 16-byte lines (>= 1); return CP0 Count cycles.
    // The three differ only in the four instructions per line.
    ".globl time_lw\n"
    "time_lw:\n"
    "    mfc0  $8, $9\n"
    "    nop\n    nop\n    nop\n    nop\n"
    "1:  lw    $10, 0($4)\n"
    "    lw    $11, 4($4)\n"
    "    lw    $12, 8($4)\n"
    "    lw    $13, 12($4)\n"
    "    addiu $5, $5, -1\n"
    "    bne   $5, $0, 1b\n"
    "    addiu $4, $4, 16\n"
    "    mfc0  $9, $9\n"
    "    nop\n    nop\n    nop\n    nop\n"
    "    jr    $31\n"
    "    subu  $2, $9, $8\n"
    ".globl time_sw\n"
    "time_sw:\n"
    "    mfc0  $8, $9\n"
    "    nop\n    nop\n    nop\n    nop\n"
    "1:  sw    $4, 0($4)\n"
    "    sw    $4, 4($4)\n"
    "    sw    $4, 8($4)\n"
    "    sw    $4, 12($4)\n"
    "    addiu $5, $5, -1\n"
    "    bne   $5, $0, 1b\n"
    "    addiu $4, $4, 16\n"
    "    mfc0  $9, $9\n"
    "    nop\n    nop\n    nop\n    nop\n"
    "    jr    $31\n"
    "    subu  $2, $9, $8\n"
    ".globl time_nop\n"
    "time_nop:\n"
    "    mfc0  $8, $9\n"
    "    nop\n    nop\n    nop\n    nop\n"
    "1:  nop\n"
    "    nop\n"
    "    nop\n"
    "    nop\n"
    "    addiu $5, $5, -1\n"
    "    bne   $5, $0, 1b\n"
    "    addiu $4, $4, 16\n"
    "    mfc0  $9, $9\n"
    "    nop\n    nop\n    nop\n    nop\n"
    "    jr    $31\n"
    "    subu  $2, $9, $8\n"
    ".set pop\n");

// Hit_Invalidate_D (op 0x11): mips32_1x4 clears the whole D-cache for any D-type CACHE op.
static inline void dcache_invalidate(void) {
    __asm__ volatile("cache 0x11, 0(%0)" : : "r"(KSEG0(DATA_PHYS)) : "memory");
}

static inline void llsc_inc(vu32 *p) {
    uint32_t t;
    __asm__ volatile(
        ".set push\n.set noreorder\n"
        "1:  ll    %0, 0(%1)\n"
        "    nop\n"
        "    addiu %0, %0, 1\n"
        "    sc    %0, 0(%1)\n"
        "    beqz  %0, 1b\n"
        "    nop\n"
        ".set pop\n" : "=&r"(t) : "r"(p) : "memory");
}

static inline void lock(vu32 *p) {
    uint32_t t;
    __asm__ volatile(
        ".set push\n.set noreorder\n"
        "1:  ll    %0, 0(%1)\n"
        "    nop\n"
        "    bnez  %0, 1b\n"
        "    li    %0, 1\n"
        "    sc    %0, 0(%1)\n"
        "    beqz  %0, 1b\n"
        "    nop\n"
        ".set pop\n" : "=&r"(t) : "r"(p) : "memory");
}

static inline void unlock(vu32 *p) { *p = 0u; }

//---------------------------------------------------------------------------------------
// Secondary cores: T6 consumer, then T7 and T8
//---------------------------------------------------------------------------------------
static inline uint32_t msg_word(uint32_t r, uint32_t i) { return (r << 16) ^ (i << 8) ^ 0x5A00005Au ^ i; }

void worker(uint32_t core) {
    vu32 *sh = (vu32 *)KSEG0(SHARED_PHYS);
    vu32 *ct = (vu32 *)KSEG1(CTRL_PHYS);
    uint32_t e = 0;

    for (uint32_t r = 1; r <= ROUNDS; r++) {
        uint32_t spin = 0;
        while (sh[SH_FLAG] != r) {
            if (++spin == SPIN_LIMIT) { e += 1000u; goto counters; }
        }
        for (uint32_t i = 0; i < 16; i++)
            if (sh[SH_DATA + i] != msg_word(r, i)) e++;
        sh[SH_ACK(core)] = r;
    }
counters:
    for (uint32_t n = 0; n < NINC; n++) llsc_inc(&sh[SH_COUNT]);
    for (uint32_t n = 0; n < NINC; n++) {
        lock(&sh[SH_LOCK]);
        sh[SH_PLAIN] = sh[SH_PLAIN] + 1u;
        unlock(&sh[SH_LOCK]);
    }
    ct[CT_ERR(core)]  = e;
    ct[CT_DONE(core)] = 1u;
}

//---------------------------------------------------------------------------------------
// Core 0
//---------------------------------------------------------------------------------------
static uint32_t pat(uint32_t i, uint32_t seed) { return seed ^ (i << 20) ^ (i << 9) ^ i ^ 0xA5A50000u; }

static uint32_t t1_reads(void) {
    vu32 *c0 = (vu32 *)KSEG0(DATA_PHYS), *c1 = (vu32 *)KSEG1(DATA_PHYS);
    uint32_t e = 0;
    for (uint32_t i = 0; i < 1024; i++) c1[i] = pat(i, 0x11110000u);
    dcache_invalidate();
    for (int pass = 0; pass < 2; pass++)
        for (uint32_t i = 0; i < 1024; i++)
            if (c0[i] != pat(i, 0x11110000u)) e++;
    return e;
}

static uint32_t t2_write_through(void) {
    vu32 *c0 = (vu32 *)KSEG0(DATA_PHYS), *c1 = (vu32 *)KSEG1(DATA_PHYS);
    uint32_t e = 0, s = 0;
    for (uint32_t i = 0; i < 1024; i++) s += c0[i];          // every line cached
    (void)s;
    for (uint32_t i = 0; i < 1024; i++) c0[i] = pat(i, 0x22220000u);
    for (uint32_t i = 0; i < 1024; i++) {
        if (c1[i] != pat(i, 0x22220000u)) e++;               // memory
        if (c0[i] != pat(i, 0x22220000u)) e++;               // cache
    }
    return e;
}

static uint32_t shadow[64];

static uint32_t t3_subword(void) {
    vu32 *c0 = (vu32 *)KSEG0(DATA_PHYS), *c1 = (vu32 *)KSEG1(DATA_PHYS);
    vu8  *b0 = (vu8 *)c0;
    vu16 *h0 = (vu16 *)c0;
    uint32_t e = 0;
    for (uint32_t i = 0; i < 64; i++) { shadow[i] = pat(i, 0x33330000u); c1[i] = shadow[i]; }
    for (uint32_t i = 0; i < 64; i++) (void)c0[i];           // cache the 16 lines
    for (uint32_t i = 0; i < 256; i += 3) {                  // bytes
        uint32_t v = (i * 37u + 11u) & 0xFFu, sh = 8u * (i & 3u);
        b0[i] = (uint8_t)v;
        shadow[i >> 2] = (shadow[i >> 2] & ~(0xFFu << sh)) | (v << sh);
    }
    for (uint32_t i = 0; i < 128; i += 5) {                  // halfwords
        uint32_t v = (i * 0x1235u + 0x8001u) & 0xFFFFu, sh = 16u * (i & 1u);
        h0[i] = (uint16_t)v;
        shadow[i >> 1] = (shadow[i >> 1] & ~(0xFFFFu << sh)) | (v << sh);
    }
    for (uint32_t i = 0; i < 64; i++) {
        if (c0[i] != shadow[i]) e++;
        if (c1[i] != shadow[i]) e++;
    }
    for (uint32_t i = 0; i < 256; i++) {                     // LBU and LB
        uint32_t v = (shadow[i >> 2] >> (8u * (i & 3u))) & 0xFFu;
        if (b0[i] != v) e++;
        if ((int32_t)((vs8 *)c0)[i] != (int32_t)(int8_t)v) e++;
    }
    for (uint32_t i = 0; i < 128; i++) {                     // LHU and LH
        uint32_t v = (shadow[i >> 1] >> (16u * (i & 1u))) & 0xFFFFu;
        if (h0[i] != v) e++;
        if ((int32_t)((vs16 *)c0)[i] != (int32_t)(int16_t)v) e++;
    }
    return e;
}

static uint32_t t4_uncached_store(void) {
    vu32 *c0 = (vu32 *)KSEG0(DATA_PHYS), *c1 = (vu32 *)KSEG1(DATA_PHYS);
    uint32_t e = 0;
    for (uint32_t i = 0; i < 1024; i++) (void)c0[i];
    for (uint32_t i = 0; i < 1024; i++) {
        c1[i] = pat(i, 0x44440000u);
        if (c0[i] != pat(i, 0x44440000u)) e++;
    }
    return e;
}

static uint32_t t5_conflict(void) {
    vu32 *c0 = (vu32 *)KSEG0(DATA_PHYS), *c1 = (vu32 *)KSEG1(DATA_PHYS);
    uint32_t e = 0;
    for (uint32_t i = 0; i < 2048; i++) c1[i] = pat(i, 0x55550000u);
    for (int pass = 0; pass < 3; pass++)
        for (uint32_t i = 0; i < 1024; i++) {
            if (c0[i] != pat(i, 0x55550000u)) e++;
            if (c0[i + 1024] != pat(i + 1024, 0x55550000u)) e++;
        }
    for (uint32_t i = 0; i < 1024; i++) {
        (void)c0[i + 1024];                                  // B cached, A evicted
        c0[i] = pat(i, 0x66660000u);                         // store to A misses (no allocate)
        if (c0[i + 1024] != pat(i + 1024, 0x55550000u)) e++;
        if (c0[i] != pat(i, 0x66660000u)) e++;
        if (c1[i] != pat(i, 0x66660000u)) e++;
    }
    return e;
}

typedef struct { uint32_t t6, t7, t8, sec, count, plain; } mc_result_t;

static mc_result_t multicore(void) {
    vu32 *sh  = (vu32 *)KSEG0(SHARED_PHYS);
    vu32 *sh1 = (vu32 *)KSEG1(SHARED_PHYS);
    vu32 *ct  = (vu32 *)KSEG1(CTRL_PHYS);
    extern char sec_entry[];
    mc_result_t m = { 0, 0, 0, 0, 0, 0 };

    for (uint32_t i = 0; i < 80; i++) sh1[i] = 0u;
    for (uint32_t k = 0; k < 4; k++) { ct[CT_ERR(k)] = 0xFFFFFFFFu; ct[CT_DONE(k)] = 0u; }
    dcache_invalidate();
    for (uint32_t k = 1; k < 4; k++) mmio_write32(IRQC_START_PC(k), (uint32_t)(uintptr_t)sec_entry);
    mmio_write32(IRQC_CORE_RUN, 0xFu);

    // T6: producer
    for (uint32_t r = 1; r <= ROUNDS; r++) {
        for (uint32_t i = 0; i < 16; i++) sh[SH_DATA + i] = msg_word(r, i);
        sh[SH_FLAG] = r;
        for (uint32_t k = 1; k < 4; k++) {
            uint32_t spin = 0;
            while (sh[SH_ACK(k)] != r) {
                if (++spin == SPIN_LIMIT) { m.t6 += 1000u; goto counters; }
            }
        }
    }
counters:
    for (uint32_t n = 0; n < NINC; n++) llsc_inc(&sh[SH_COUNT]);
    for (uint32_t n = 0; n < NINC; n++) {
        lock(&sh[SH_LOCK]);
        sh[SH_PLAIN] = sh[SH_PLAIN] + 1u;
        unlock(&sh[SH_LOCK]);
    }
    for (uint32_t k = 1; k < 4; k++) {
        uint32_t spin = 0;
        while (ct[CT_DONE(k)] == 0u) {
            if (++spin == SPIN_LIMIT) { m.sec += 1000u; break; }
        }
        if (ct[CT_DONE(k)] != 0u) m.sec += ct[CT_ERR(k)];
    }
    m.count = sh[SH_COUNT];
    m.plain = sh[SH_PLAIN];
    if (m.count != 4u * NINC || sh1[SH_COUNT] != 4u * NINC) m.t7 = 1u;
    if (m.plain != 4u * NINC || sh1[SH_PLAIN] != 4u * NINC) m.t8 = 1u;
    m.t6 += m.sec;
    return m;
}

//---------------------------------------------------------------------------------------
// UART report
//---------------------------------------------------------------------------------------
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

// Unsigned decimal, right-aligned in 'width' columns; no divide (no libgcc).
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

// cycles / n to two decimals, by repeated subtraction (no divide).
static void uart_put_per(uint32_t cycles, uint32_t n) {
    uint32_t q = 0, r = cycles * 100u;
    while (r >= n) { r -= n; q++; }
    uint32_t whole = 0;
    while (q >= 100u) { q -= 100u; whole++; }
    uart_putu(whole, 4);
    uart_putc('.');
    char tens = '0';
    while (q >= 10u) { q -= 10u; tens++; }
    uart_putc(tens);
    uart_putc((char)('0' + q));
}

static void report(const char *name, uint32_t e) {
    uart_puts(name);
    uart_puts(e == 0u ? "  pass\n" : "  FAIL, errors ");
    if (e != 0u) { uart_putu(e, 1); uart_puts("\n"); }
}

#define LINES 64u

int main(void) {
    vu32 *result = (vu32 *)RESULT_ADDR;
    uint32_t e1 = t1_reads();
    uint32_t e2 = t2_write_through();
    uint32_t e3 = t3_subword();
    uint32_t e4 = t4_uncached_store();
    uint32_t e5 = t5_conflict();
    mc_result_t m = multicore();

    // Timing, on DATA_PHYS's first 1 KB (filled by T5)
    uintptr_t a0 = KSEG0(DATA_PHYS), a1 = KSEG1(DATA_PHYS);
    (void)time_nop(a0, LINES);
    uint32_t t_nop = time_nop(a0, LINES);
    dcache_invalidate();
    uint32_t t_cold = time_lw(a0, LINES);
    uint32_t t_warm = time_lw(a0, LINES);
    uint32_t t_unc  = time_lw(a1, LINES);
    uint32_t t_sw0  = time_sw(a0 + 0x1000u, LINES);       // second 4 KB: T5's B lines
    uint32_t t_sw1  = time_sw(a1 + 0x1000u, LINES);

    uint32_t total = e1 + e2 + e3 + e4 + e5 + m.t6 + m.t7 + m.t8;
    result[2] = t_nop;  result[3] = t_cold; result[4] = t_warm;
    result[5] = t_unc;  result[6] = t_sw0;  result[7] = t_sw1;
    result[8] = m.count; result[9] = m.plain;
    result[0] = total;
    result[1] = DONE_MAGIC;

    mmio_write32(UART_BASE_ADDR + UART_BAUD_OFF, 9600u);
    uart_puts("\nIADTM FEAT-015 D-cache test (GX150, 25 MHz, 4 cores)\n");
    report("T1 kseg0 reads, cold and warm        ", e1);
    report("T2 kseg0 stores reach memory         ", e2);
    report("T3 byte and halfword on cached lines ", e3);
    report("T4 kseg1 store updates cached line   ", e4);
    report("T5 same-index conflicts              ", e5);
    report("T6 message passing, 3 consumers      ", m.t6);
    report("T7 LL/SC counter                     ", m.t7);
    report("T8 locked plain counter              ", m.t8);
    uart_puts("   counters (expect "); uart_putu(4u * NINC, 1); uart_puts("): ");
    uart_putu(m.count, 1); uart_puts(", "); uart_putu(m.plain, 1); uart_puts("\n");

    uint32_t n = 4u * LINES;
    uart_puts("\ncycles per access, loop included (64 lines, 4 per line)   loop cycles\n");
    uart_puts("NOP            "); uart_put_per(t_nop,  n); uart_putu(t_nop,  12); uart_puts("\n");
    uart_puts("LW kseg0 cold  "); uart_put_per(t_cold, n); uart_putu(t_cold, 12); uart_puts("\n");
    uart_puts("LW kseg0 warm  "); uart_put_per(t_warm, n); uart_putu(t_warm, 12); uart_puts("\n");
    uart_puts("LW kseg1       "); uart_put_per(t_unc,  n); uart_putu(t_unc,  12); uart_puts("\n");
    uart_puts("SW kseg0       "); uart_put_per(t_sw0,  n); uart_putu(t_sw0,  12); uart_puts("\n");
    uart_puts("SW kseg1       "); uart_put_per(t_sw1,  n); uart_putu(t_sw1,  12); uart_puts("\n");
    uart_puts(total == 0u ? "\nRESULT: PASS\n" : "\nRESULT: FAIL\n");
    while (1) { }
    return 0;
}
