/* Author: Kyle D. Gilsdorf
 *
 * A test PROM for the IP4 board (FEAT-088, Gate 6), our own code: `make top_check` runs it on
 * the RTL and on tools/ip4sim.py and compares what it prints on serial port 0. It touches
 * every block through the CPU, with the byte and halfword lanes that the block benches cannot
 * check against the core. It prints values, not verdicts: the model says what is right.
 * Nothing it prints may depend on time.
 */
typedef unsigned char u8; typedef unsigned short u16; typedef unsigned int u32;
#define R8(a)  (*(volatile u8  *)(a))
#define R16(a) (*(volatile u16 *)(a))
#define R32(a) (*(volatile u32 *)(a))
#define K1(pa) (0xA0000000u + (pa))

#define CPUCFG   0xBF880002
#define LIO_ISR  0xBF980003
#define ERRADR   0xBFA40000             /* reading it acknowledges interrupt 5 */
#define DUART(d, r) (0xBFB80000 + ((((r) << 2) | (d)) << 2))
#define PIT(r)   (0xBFB40000 + ((r) << 2))
#define NVRAM(n) (0xBFBC0000 + ((n) << 2))
#define SCSI_A   0xBFB00001
#define SCSI_D   0xBFB00101
#define BERRS    0xA0000300             /* start.S's handler: count, Cause, EPC, BadVAddr */
#define INTS     0xA0000310             /* ... and for interrupts: count, Cause, EPC */
#define REFILLS  0xA0000320             /* ... TLB refills, counted in BERRS too */

static void putch(int c)
{
    while (!(R8(DUART(1, 1)) & 4)) ;
    R8(DUART(1, 3)) = c;
}
static void puts_(const char *s) { while (*s) { if (*s == '\n') putch('\r'); putch(*s++); } }
static void hex(u32 v, int digits)
{
    putch(' ');
    while (digits--) putch("0123456789abcdef"[(v >> (4 * digits)) & 15]);
}
static u32 cause(void) { u32 c; __asm__ volatile("mfc0 %0,$13; nop" : "=r"(c)); return c; }

/* The bus error count and Cause's exception code since the last call */
static void berr(void)
{
    hex(R32(BERRS), 2); hex((R32(BERRS + 4) >> 2) & 31, 2);
    R32(BERRS) = 0; R32(BERRS + 4) = 0;
}

static u32 lwl_lwr(u32 a)
{
    u32 v = 0;
    __asm__ volatile("lwl %0,0(%1); lwr %0,3(%1); nop" : "+r"(v) : "r"(a));
    return v;
}
static void swl_swr(u32 a, u32 v) { __asm__ volatile("swl %0,0(%1); swr %0,3(%1)" : : "r"(v), "r"(a) : "memory"); }

/* Stores and loads of every size at every offset */
static void lanes(const char *name, u32 a)
{
    int k;
    puts_(name);
    R32(a) = 0x00112233; R32(a + 4) = 0x44556677;
    for (k = 0; k < 4; k++) hex(R8(a + k), 2);
    for (k = 0; k < 4; k += 2) hex(R16(a + k), 4);
    for (k = 0; k < 4; k++) R8(a + k) = 0xC0 + k;
    hex(R32(a), 8);
    R16(a + 2) = 0xBEEF; R16(a + 4) = 0xCAFE;
    hex(R32(a), 8); hex(R32(a + 4), 8);
    for (k = 1; k < 4; k++) hex(lwl_lwr(a + k), 8);
    for (k = 1; k < 4; k++) { swl_swr(a + k, 0x89ABCDEF + k); hex(R32(a), 8); hex(R32(a + 4), 8); }
    puts_("\n");
}

/* Bad parity in the bytes of `word` that `size` at `off` covers, found by a word load, then
 * by a byte load of each byte. All in registers: a spill would write bad parity too. */
#define PARITY_WRITE(st, val, adr) \
    __asm__ volatile("sh %0,0(%2); " st " %3,0(%4); sh %1,0(%2)" : : \
        "r"(0x2000), "r"(0), "r"(CPUCFG), "r"(val), "r"(adr) : "memory")
static void parity_reads(u32 word)
{
    int k;
    for (k = 0; k < 5; k++) {
        R16(CPUCFG) = 0x0400;
        if (k == 4) (void)R32(word); else (void)R8(word + k);
        R16(CPUCFG) = 0;
        hex(R8(0xBFAA0005), 2); hex(R32(0xBFA40000), 8); berr();
        R8(0xBFAA0002) = 0;                             /* clear the CPU's error */
    }
    puts_("\n");
}
static void parity(void)
{
    puts_("parity sb1"); R32(K1(0x40000)) = 0; PARITY_WRITE("sb", 0x5A, K1(0x40001)); parity_reads(K1(0x40000));
    puts_("parity sh2"); R32(K1(0x40010)) = 0; PARITY_WRITE("sh", 0x5A5A, K1(0x40012)); parity_reads(K1(0x40010));
    puts_("parity sb0"); R32(K1(0x40020)) = 0; PARITY_WRITE("sb", 0x77, K1(0x40020)); parity_reads(K1(0x40020));
    R32(K1(0x40000)) = 0; R32(K1(0x40010)) = 0; R32(K1(0x40020)) = 0;
}

static void local_io(void)
{
    int k;
    puts_("sysid");
    R8(0xBF800001) = 0;
    for (k = 0; k < 32; k++) { u32 b = 0, i; for (i = 0; i < 8; i++) b |= (R8(0xBF800001) & 1) << i; hex(b, 2); }
    puts_("\nidprom");
    for (k = 0; k < 32; k++) hex(R8(0xBFAE0000 + k), 2);
    hex(R32(0xBFAE0004), 8); hex(R16(0xBFAE000A), 4);
    puts_("\nregs");
    R8(0xBF840003) = 0x5A; R8(0xBF84000B) = 0xA5; hex(R8(0xBF840003), 2); hex(R8(0xBF84000B), 2);
    R16(CPUCFG) = 0x0015; hex(R16(CPUCFG), 4); hex(R8(CPUCFG + 1), 2); R16(CPUCFG) = 0;
    hex(R16(0xBF9A0002), 4);
    hex(R32(0xBF8C0000), 8); hex(R32(0xBF000000), 8); R32(0xBF000000) = 1;      /* nothing there */
    R8(0xBF600010) = 0x1C; R8(0xBF600000) = 0x01; hex(R8(0xBF600000), 2);       /* SAA1099 */
    berr();
    puts_("\nnvram");
    for (k = 0; k < 8; k++) R8(NVRAM(0x100 + k)) = 0x31 * k + 7;
    for (k = 0; k < 8; k++) hex(R8(NVRAM(0x100 + k)), 2);
    hex(R8(NVRAM(0x101) + 1), 2);
    puts_("\n");
}

/* TLB entry i: one uncached, writable page for every ASID */
static __attribute__((noinline)) void tlb_map(int i, u32 va, u32 pa)
{
    __asm__ volatile("mtc0 %0,$0; mtc0 %1,$10; mtc0 %2,$2; nop; nop; tlbwi; nop; nop" : :
        "r"(i << 8), "r"(va), "r"(pa | 0xF00));
}

static void vme(void)
{
    puts_("vme off");
    (void)R32(K1(0x1C100000)); berr(); (void)R16(K1(0x1D003006)); berr();
    puts_("\nwrite error"); hex(cause() & 0x8000, 4);  /* a write no one answers: interrupt 5 */
    R32(K1(0x1D101000)) = 1; (void)R32(K1(0x50000)); hex(cause() & 0x8000, 4); berr();
    hex(R32(ERRADR), 8); hex(cause() & 0x8000, 4);
    R8(K1(0x1EDE1003)) = 1; (void)R32(K1(0x50000)); hex(cause() & 0x8000, 4);
    hex(R32(ERRADR), 8); hex(cause() & 0x8000, 4); berr();
    puts_("\nvme on");
    R16(CPUCFG) = 0x0800;
    R32(K1(0x50000)) = 0x12345678;
    hex(R32(K1(0x1C050000)), 8); hex(R16(K1(0x1E050002)), 4);
    R8(K1(0x1E050001)) = 0xAB; hex(R32(K1(0x50000)), 8);
    __asm__ volatile("" : : : "memory"); berr();
    (void)R32(K1(0x1EDE1000)); berr();
    puts_("\nA32, mapped");                             /* above 512 MB: only through the TLB */
    tlb_map(0, 0x00400000, 0x20050000); tlb_map(1, 0x00401000, 0x20800000);
    hex(R32(0x00400000), 8); R16(0x00400002) = 0x9ABC; hex(R32(K1(0x50000)), 8); berr();
    (void)R32(0x00401000); berr();
    puts_("\nmailbox"); hex(R8(LIO_ISR) & 0x40, 2);
    R16(CPUCFG) = 0x0900; R8(K1(0x1D101000)) = 1; hex(R8(LIO_ISR) & 0x40, 2); hex(cause() & 0x0800, 4);
    R16(CPUCFG) = 0; hex(R8(LIO_ISR) & 0x40, 2); berr();
    puts_("\n");
}

static void serial(void)
{
    int k;
    puts_("duart0 loop");
    R8(DUART(0, 2)) = 0x10; R8(DUART(0, 0)) = 0x13; R8(DUART(0, 0)) = 0x87;      /* local loopback */
    R8(DUART(0, 1)) = 0xCC; R8(DUART(0, 2)) = 0x05;
    for (k = 0; k < 3; k++) {
        R8(DUART(0, 3)) = 0x5A + k;
        while (!(R8(DUART(0, 1)) & 1)) ;
        hex(R8(DUART(0, 3)), 2);
    }
    puts_("\nduart irq");
    hex(R8(LIO_ISR) & 7, 1); hex(cause() & 0x0800, 4);
    R8(DUART(0, 5)) = 0x02;                             /* mask: receiver A */
    hex(R8(LIO_ISR) & 7, 1);
    R8(DUART(0, 3)) = 0xC3;
    while (!(R8(DUART(0, 1)) & 1)) ;
    hex(R8(LIO_ISR) & 7, 1); hex(cause() & 0x0800, 4);
    hex(R8(DUART(0, 3)), 2);
    hex(R8(LIO_ISR) & 7, 1); hex(cause() & 0x0800, 4);
    R8(DUART(0, 5)) = 0x00;
    for (k = 1; k < 3; k++) {                           /* transmitter B of the other two */
        R8(DUART(k, 10)) = 0x05;
        R8(DUART(k, 5)) = 0x10; hex(R8(LIO_ISR) & 7, 1);
        R8(DUART(k, 5)) = 0x00; hex(R8(LIO_ISR) & 7, 1);
    }
    puts_("\nop3");                                     /* DUARTs 1, 2: OP3 feeds IP5 and IP6 */
    for (k = 0; k < 3; k++) {
        R8(DUART(k, 14)) = 0x08; hex(R8(DUART(k, 13)) & 0x60, 2);
        R8(DUART(k, 15)) = 0x08; hex(R8(DUART(k, 13)) & 0x60, 2);
    }
    puts_("\n");
}

static void timer(void)
{
    int k;
    puts_("timer");
    R8(PIT(3)) = 0xB4; R8(PIT(2)) = 4; R8(PIT(2)) = 0;                           /* counter 2: mode 2, 4 */
    for (k = 0; k < 2; k++) {
        u32 ack = k ? 0xBFA00000 : 0xBFA20000, bit = k ? 0x4000 : 0x1000;
        (void)R32(0xBFA00000); (void)R32(0xBFA20000);
        R8(PIT(3)) = k ? 0x74 : 0x34; R8(PIT(k)) = 0xE8; R8(PIT(k)) = 0x03;       /* mode 2, 1000 */
        while (!(cause() & bit)) ;
        (void)R32(ack);
        hex(cause() & bit, 4);
        while (!(cause() & bit)) ;                                               /* and again */
        hex(cause() & bit, 4);
        (void)R32(ack);
    }
    puts_("\n");
}

static void wd(int r, int v) { R8(SCSI_A) = r; R8(SCSI_D) = v; }
static int wdr(int r) { R8(SCSI_A) = r; return R8(SCSI_D); }
static void scsi_go(int op, u32 lba, u32 pa, int id)
{
    int n = 512;
    R16(0xBF900002) = (op == 0x08 ? 0x8000 : 0) | (pa & 0xFFF);
    R16(0xBF920002) = pa >> 12; R16(0xBF920006) = (pa >> 12) + 1;
    wd(1, 0x80); wd(2, 0x80);
    wd(3, op); wd(4, 0); wd(5, lba >> 8); wd(6, lba); wd(7, 1); wd(8, 0);
    wd(0x0F, 0); wd(0x12, 0); wd(0x13, n >> 8); wd(0x14, n); wd(0x15, id);
    wd(0x18, 0x08);
    while (!(R8(SCSI_A) & 0x80)) ;
    hex(R8(LIO_ISR) & 0x10, 2); hex(wdr(0x17), 2); hex(wdr(0x0F), 2); hex(R8(LIO_ISR) & 0x10, 2);
}
static void scsi(void)
{
    int k; u32 sum = 0;
    puts_("scsi reset");
    hex(wdr(0x17), 2); hex(R8(LIO_ISR) & 0x10, 2);      /* take the power-on interrupt first */
    (void)R32(0xBFA80004); (void)R32(0xBFA80000);
    for (k = 0; k < 1000 && !(R8(SCSI_A) & 0x80); k++) ;
    hex(R8(LIO_ISR) & 0x10, 2); hex(wdr(0x17), 2);
    puts_("\nread");
    scsi_go(0x08, 3, 0x60F00, 1);                       /* crosses a page: dma_hi[1] */
    for (k = 0; k < 512; k += 4) sum = sum * 31 + R32(K1(0x60F00 + k));
    hex(R32(K1(0x60F00)), 8); hex(R32(K1(0x610FC)), 8); hex(sum, 8);
    puts_("\nwrite, read back");
    for (k = 0; k < 512; k += 4) R32(K1(0x70000 + k)) = 0x01020304u * (k + 1u);
    scsi_go(0x0A, 5, 0x70000, 1);
    scsi_go(0x08, 5, 0x72000, 1);
    for (k = 0, sum = 0; k < 512; k += 4) sum += R32(K1(0x72000 + k)) != R32(K1(0x70000 + k));
    hex(sum, 8);
    puts_("\nno target"); scsi_go(0x08, 0, 0x74000, 6);
    puts_("\n");
}

static void cpu(void)
{
    u32 prid, fcr0;
    __asm__ volatile("mfc0 %0,$15; nop" : "=r"(prid));
    __asm__ volatile("cfc1 %0,$0; nop; nop" : "=r"(fcr0));
    puts_("prid"); hex(prid, 8); puts_(" fcr0"); hex(fcr0, 8); puts_("\n");
}

/* Let the interrupts in `mask` (Cause bits) in and wait for one: how many were taken, which
 * of them were pending, and whether the EPC was in this function's loop */
static void take(u32 mask)
{
    int k;
    R32(INTS) = 0; R32(INTS + 4) = 0;
    __asm__ volatile("mtc0 %0,$12; nop; nop" : : "r"(0x20400001 | mask));
    for (k = 0; k < 100000 && !R32(INTS); k++) ;
    __asm__ volatile("mtc0 %0,$12; nop; nop" : : "r"(0x20400000));
    hex(R32(INTS), 2); hex(R32(INTS + 4) & mask, 4); hex((R32(INTS + 8) >> 24) == 0x9F, 1);
}
static void interrupts(void)
{
    puts_("interrupts: software");
    __asm__ volatile("mtc0 %0,$13; nop" : : "r"(0x100)); take(0x0100);
    __asm__ volatile("mtc0 %0,$13; nop" : : "r"(0x200)); take(0x0300);
    __asm__ volatile("mtc0 $0,$13; nop");
    puts_("\ntimers");
    R8(PIT(3)) = 0xB4; R8(PIT(2)) = 4; R8(PIT(2)) = 0;
    R8(PIT(3)) = 0x34; R8(PIT(0)) = 0xE8; R8(PIT(0)) = 0x03;
    (void)R32(0xBFA20000); take(0x1000);
    R8(PIT(3)) = 0x74; R8(PIT(1)) = 0xE8; R8(PIT(1)) = 0x03;
    (void)R32(0xBFA00000); take(0x4000);
    puts_("\nmailbox");
    R16(CPUCFG) = 0x0900; R8(K1(0x1D101000)) = 1; take(0x0800);
    R16(CPUCFG) = 0;
    puts_("\nSCSI");
    (void)R32(0xBFA80004); take(0x0800); hex(wdr(0x17), 2);
    puts_("\nTLB refill, invalid, modified");
    R32(REFILLS) = 0;
    (void)R32(0x00700000); hex(R32(BERRS + 12), 8); berr(); hex(R32(REFILLS), 2);
    tlb_map(2, 0x00702000, 0x30000); (void)R32(0x00702000); berr();
    __asm__ volatile("mtc0 %0,$0; mtc0 %1,$10; mtc0 %2,$2; nop; nop; tlbwi; nop; nop" : :
        "r"(3 << 8), "r"(0x00704000), "r"(0x30000 | 0xB00));        /* no D: read only */
    (void)R32(0x00704000); berr(); R32(0x00704000) = 1; berr();
    __asm__ volatile("mtc0 %0,$0; mtc0 %1,$10; mtc0 %2,$2; nop; nop; tlbwi; nop; nop" : :
        "r"(4 << 8), "r"(0x00706000), "r"(0x30000 | 0x900));        /* no V */
    (void)R32(0x00706000); berr(); hex(R32(REFILLS), 2);
    puts_("\n");
}

/* The DS1215 behind NVRAM byte 0x7FF. The seconds' tens are printed, not the units */
static void clock_open(void)
{
    static const u8 pat[4] = {0xC5, 0x3A, 0xA3, 0x5C};
    int k;
    (void)R8(NVRAM(0x7FF));
    for (k = 0; k < 64; k++) R8(NVRAM(0x7FF)) = pat[(k >> 3) & 3] >> (k & 7);
}
static void clock_set(const u8 *t)
{
    int k;
    clock_open();
    for (k = 0; k < 64; k++) R8(NVRAM(0x7FF)) = t[k >> 3] >> (k & 7);
}
static void clock_show(void)
{
    u8 t[8]; int k;
    clock_open();
    for (k = 0; k < 8; k++) t[k] = 0;
    for (k = 0; k < 64; k++) t[k >> 3] |= (R8(NVRAM(0x7FF)) & 1) << (k & 7);
    for (k = 7; k > 1; k--) hex(t[k], 2);
    hex(t[1] >> 4, 1);
}
static void clock(void)
{
    static const u8 a[8] = {0, 0x10, 0x34, 0x12, 1, 0x29, 0x02, 0x88}, b[8] = {0, 0x20, 0x59, 0x23, 1, 0x31, 0x12, 0x99};
    puts_("clock"); clock_set(a); clock_show();
    puts_(","); clock_set(b); clock_show();
    puts_("\n");
}

/* Arithmetic whose results are bit patterns: operands through volatile memory */
union d { double d; u32 w[2]; }; union f { float f; u32 w; };
static void show_d(double x) { union d u; u.d = x; hex(u.w[0], 8); hex(u.w[1], 8); }
static void show_f(float x) { union f u; u.f = x; hex(u.w, 8); }
static void fpu(void)
{
    volatile double a = 3.141592653589793, b = -2.718281828459045, *u = (volatile double *)0x80032000;
    volatile float  c = 1.1f, d = 3.0f; volatile int i = -123456789;
    puts_("fpu double"); show_d(a + b); show_d(a - b); show_d(a * b); show_d(a / b);
    puts_("\nfpu single"); show_f(c + d); show_f(c - d); show_f(c * d); show_f(c / d);
    puts_("\nfpu convert, compare"); show_d((double)c); show_f((float)a); show_d((double)i); hex((int)b, 8); hex((int)(a * 1000.0), 8);
    hex((a > b) | (a < b) << 1 | (c == d) << 2 | (c <= d) << 3, 1);
    u[0] = a; u[1] = u[0] * u[0]; show_d(u[1]);         /* through the data cache */
    berr();
    puts_("\n");
}

void board_test(void)
{
    R32(BERRS) = 0; R32(BERRS + 4) = 0;
    R8(DUART(1, 2)) = 0x20; R8(DUART(1, 2)) = 0x30; R8(DUART(1, 2)) = 0x10;
    R8(DUART(1, 0)) = 0x13; R8(DUART(1, 0)) = 0x07;
    R8(DUART(1, 1)) = 0xCC; R8(DUART(1, 2)) = 0x05;     /* 38400 baud, 8N1 */
    if (R8(NVRAM(46)) != 0xA7) {                        /* the board reset, once, as the PROM does */
        puts_("first boot\n");
        while (!(R8(DUART(1, 1)) & 8)) ;
        R8(NVRAM(46)) = 0xA7;
        R16(CPUCFG) = 0x0235;
        for (;;) ;
    }
    puts_("second boot"); hex(R16(CPUCFG), 4); puts_("\n");
    cpu();
    lanes("uncached", K1(0x30000));
    lanes("cached", 0x80030100);
    puts_("memory behind it"); hex(R32(K1(0x30100)), 8); hex(R32(K1(0x30104)), 8);
    puts_("\npast RAM"); hex(R32(K1(0x00800000)), 8); berr(); puts_("\n");
    parity();
    local_io();
    vme();
    serial();
    timer();
    scsi();
    interrupts();
    clock();
    fpu();
    puts_("END OF TEST\n");
    for (;;) ;
}
