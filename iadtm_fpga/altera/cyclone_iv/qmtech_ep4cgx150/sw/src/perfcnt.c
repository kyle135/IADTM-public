// FEAT-026 board test: the mips32_1 CP0 performance counters on the GX150.
//
// PerfCtl0/PerfCnt0 are CP0 {25,0}/{25,1} and PerfCtl1/PerfCnt1 {25,2}/{25,3}. PerfCtl is
// Event[10:5], IE[4], U[3], S[2], K[1], EXL[0]; events: 0 cycles, 1 instructions completed,
// 2 EX stall cycles, 3 cycles with no instruction in EX, and from mips32_1x4: 4 I-cache line
// fills, 5 D-cache load misses, 6 D-cache load hits, 7 other cores' stores on the data bus.
//
//   P1 nothing counts while Status.ERL = 1 (the reset state); the program then clears ERL
//   P2 event 0 tracks CP0 Count (within 64 cycles: Count also spans the reads around it);
//      PerfCtl0.M reads 1 and PerfCtl1.M reads 0
//   P3 event 1: 64 more NOPs between zeroing and reading the counter count exactly 64 more
//   P4 K/U mode gating: a counter with only U set does not count in kernel mode, nor does
//      an unimplemented event (9)
//   P5 events 1-3 account for every cycle: cycles = instructions + stalls + empty EX (+-1%)
//   P6 events 5 and 6 over 64 kseg0 lines after a D-cache invalidate: 64 misses and 192
//      hits, then 0 and 256 (reported as off if the D-caches are built as wires)
//   P7 event 4: code generated over 32 new kseg0 lines takes 32 I-cache fills, then 0
//   P8 event 7: core 1 makes N + 1 stores; core 0 counts exactly N + 1
//   P9 the overflow interrupt: a counter near 2^31 with IE set takes an interrupt (IP7)
//      into a handler generated at EBase + 0x180 in SDRAM, which sees Cause.PCI and IP7
//
// The error total and DONE_MAGIC go to RESULT_ADDR before the UART report, so
// hvl/stage0_boot_tb.sv (+MODE=perfcnt, make perfcnt_board_check) can stop without
// simulating 9600 baud; the measured values follow them.
// Build into the boot ROM with: make bit ROM_PROGRAM=perfcnt
#include <stdint.h>

#define KSEG0(p)         (0x80000000u | (p))
#define KSEG1(p)         (0xA0000000u | (p))

#define DATA_PHYS        0x00200000u    // P6: 64 lines
#define CODE_PHYS        0x00210000u    // P7: 32 lines of generated code (4 KB aligned)
#define EBASE_PHYS       0x00220000u    // P9: exception base; handler at +0x180
#define FLAG_PHYS        0x00221000u    // P9: the handler stores Cause here
#define STORE_PHYS       0x00300000u    // P8: core 1's stores (the bench's shared window)
#define DONE_PHYS        0x00310000u    // P8: core 1's done flag
#define RESULT_ADDR      ((uintptr_t)0xA1FE0000u)
#define DONE_MAGIC       0x600DF00Du
#define N_STORES         40             // no suffix: also pasted into core 1's assembly
#define STR_(x)          #x
#define STR(x)           STR_(x)

#define IRQC_START_PC(k) ((uintptr_t)0xBFFE0080u + 4u * (k))
#define IRQC_CORE_RUN    ((uintptr_t)0xBFFE00C0u)

#define UART_BASE_ADDR   ((uintptr_t)0xB0000080u)
#define UART_TXDATA_OFF  ((uintptr_t)0x00u)
#define UART_BAUD_OFF    ((uintptr_t)0x04u)
#define UART_STATUS_OFF  ((uintptr_t)0x0Cu)
#define UART_TXRDY_MASK  (1u << 3)

// PerfCtl fields
#define PC_EXL           (1u << 0)
#define PC_K             (1u << 1)
#define PC_S             (1u << 2)
#define PC_U             (1u << 3)
#define PC_IE            (1u << 4)
#define PC_EV(e)         ((uint32_t)(e) << 5)

// Status / Cause bits
#define ST_IE            (1u << 0)
#define ST_ERL           (1u << 2)
#define ST_IM7           (1u << 15)
#define ST_BEV           (1u << 22)
#define CAUSE_PCI        (1u << 26)
#define CAUSE_IP7        (1u << 15)

typedef volatile uint32_t vu32;

static inline uint32_t mmio_read32(uintptr_t a) { return *(vu32 *)a; }
static inline void mmio_write32(uintptr_t a, uint32_t v) { *(vu32 *)a = v; }

// CP0 access. mips32_1 has no MFC0 interlock, so pad before the result is used.
#define MFC0(reg, sel) ({ uint32_t _v; __asm__ volatile("mfc0 %0, $" #reg ", " #sel \
                          "\n\tnop\n\tnop\n\tnop\n\tnop" : "=r"(_v) : : "memory"); _v; })
#define MTC0(reg, sel, v) __asm__ volatile("mtc0 %0, $" #reg ", " #sel "\n\tnop\n\tnop" \
                                           : : "r"((uint32_t)(v)) : "memory")

static inline void ctl0(uint32_t v) { MTC0(25, 0, v); }
static inline void ctl1(uint32_t v) { MTC0(25, 2, v); }
static inline void cnt0(uint32_t v) { MTC0(25, 1, v); }
static inline void cnt1(uint32_t v) { MTC0(25, 3, v); }
static inline uint32_t rd_cnt0(void) { return MFC0(25, 1); }
static inline uint32_t rd_cnt1(void) { return MFC0(25, 3); }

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

// Unsigned decimal; no divide (no libgcc)
static void uart_putu(uint32_t v) {
    static const uint32_t pow10[] = { 1000000000u, 100000000u, 10000000u, 1000000u, 100000u,
                                      10000u, 1000u, 100u, 10u, 1u };
    int started = 0;
    for (int i = 0; i < 10; i++) {
        char d = '0';
        while (v >= pow10[i]) { v -= pow10[i]; d++; }
        if (d != '0' || started || i == 9) { uart_putc(d); started = 1; }
    }
}

static void spin(uint32_t n) { for (vu32 i = 0; i < n; i++) { } }

//---------------------------------------------------------------------------------------
// Core 1 (P8): N_STORES stores to STORE_PHYS, then one to DONE_PHYS, all uncached
//---------------------------------------------------------------------------------------
__asm__(
    ".set push\n.set noreorder\n.set noat\n.text\n"
    ".globl perf_sec\n"
    "perf_sec:\n"
    "    lui   $8, 0xA030\n"
    "    li    $9, " STR(N_STORES) "\n"
    "1:  sw    $9, 0($8)\n"
    "    addiu $9, $9, -1\n"
    "    bnez  $9, 1b\n"
    "    addiu $8, $8, 4\n"
    "    lui   $10, 0xA031\n"
    "    li    $11, 1\n"
    "    sw    $11, 0($10)\n"
    "    j     park\n"
    "    nop\n"
    ".set pop\n");

//---------------------------------------------------------------------------------------
// P3: instructions between zeroing PerfCnt1 and reading it, with M extra NOPs
//---------------------------------------------------------------------------------------
#define NOPS_0   ""
#define NOPS_64  ".rept 64\n\tnop\n\t.endr\n\t"
#define INSN_RUN(name, nops) \
    static uint32_t name(void) { uint32_t v; __asm__ volatile( \
        ".set push\n\t.set noreorder\n\tmtc0 $0, $25, 3\n\tnop\n\tnop\n\t" nops \
        "mfc0 %0, $25, 3\n\tnop\n\tnop\n\tnop\n\tnop\n\t.set pop" : "=r"(v) : : "memory"); return v; }
INSN_RUN(insn_run0, NOPS_0)
INSN_RUN(insn_run64, NOPS_64)

//---------------------------------------------------------------------------------------
// MIPS32 encodings for generated code (P7, P9)
//---------------------------------------------------------------------------------------
#define I_NOP            0x00000000u
#define I_JR_RA          0x03E00008u
#define I_ERET           0x42000018u
#define I_LUI(rt, imm)   (0x3C000000u | ((rt) << 16) | ((imm) & 0xFFFFu))
#define I_SW(rt, base, off) (0xAC000000u | ((base) << 21) | ((rt) << 16) | ((off) & 0xFFFFu))
#define I_MFC0(rt, rd, sel) (0x40000000u | ((rt) << 16) | ((rd) << 11) | (sel))
#define I_MTC0(rt, rd, sel) (0x40800000u | ((rt) << 16) | ((rd) << 11) | (sel))
#define R_ZERO 0u
#define R_K0   26u
#define R_K1   27u

static uint32_t err_total = 0;
static uint32_t res[24];                // measured values, copied after DONE_MAGIC
static int      nres = 0;
static void keep(uint32_t v) { if (nres < 24) res[nres++] = v; }
static uint32_t check(int ok) { if (!ok) err_total++; return ok ? 0u : 1u; }

int main(void) {
    vu32 *result = (vu32 *)RESULT_ADDR;
    uint32_t e[10] = { 0 };
    uint32_t v0, v1, v2, v3, c0, c1, dc_off = 0;

    // P1: ERL is set from reset: nothing counts, whatever the mode bits
    ctl0(PC_EV(0) | PC_EXL | PC_K | PC_S | PC_U); cnt0(0);
    ctl1(PC_EV(1) | PC_EXL | PC_K | PC_S | PC_U); cnt1(0);
    spin(50);
    v0 = rd_cnt0(); v1 = rd_cnt1();
    keep(v0); keep(v1);
    e[1] += check(v0 == 0 && v1 == 0);
    e[1] += check((MFC0(12, 0) & ST_ERL) != 0);
    MTC0(12, 0, MFC0(12, 0) & ~(ST_ERL | ST_IE));     // kernel mode, EXL = ERL = 0

    // P2: event 0 against Count; the M bits
    ctl0(PC_EV(0) | PC_K); ctl1(0);
    c0 = MFC0(9, 0); cnt0(0);
    spin(200);
    v0 = rd_cnt0(); c1 = MFC0(9, 0);
    keep(v0); keep(c1 - c0);
    e[2] += check(v0 > 1000 && (c1 - c0) - v0 < 64);    // Count also spans the reads around it (uncached ROM code)
    e[2] += check((MFC0(25, 0) >> 31) == 1 && (MFC0(25, 2) >> 31) == 0);

    // P3: 64 more NOPs count exactly 64 more instructions
    ctl1(PC_EV(1) | PC_K);
    v0 = insn_run0(); v1 = insn_run64();
    keep(v0); keep(v1);
    e[3] += check(v1 - v0 == 64);

    // P4: U only, or an unimplemented event, counts nothing in kernel mode
    ctl0(PC_EV(0) | PC_U | PC_S | PC_EXL); cnt0(0);
    ctl1(PC_EV(9) | PC_K); cnt1(0);
    spin(50);
    v0 = rd_cnt0(); v1 = rd_cnt1();
    e[4] += check(v0 == 0 && v1 == 0);

    // P5: cycles = instructions + stall cycles + empty-EX cycles, over the same loop
    ctl0(PC_EV(0) | PC_K); ctl1(PC_EV(1) | PC_K);
    cnt0(0); cnt1(0);
    for (vu32 i = 0; i < 100; i++) (void)*(vu32 *)KSEG1(DATA_PHYS + 4u * i);
    v0 = rd_cnt0(); v1 = rd_cnt1();
    ctl0(PC_EV(2) | PC_K); ctl1(PC_EV(3) | PC_K);
    cnt0(0); cnt1(0);
    for (vu32 i = 0; i < 100; i++) (void)*(vu32 *)KSEG1(DATA_PHYS + 4u * i);
    v2 = rd_cnt0(); v3 = rd_cnt1();
    keep(v0); keep(v1); keep(v2); keep(v3);
    {
        uint32_t sum = v1 + v2 + v3, d = (sum > v0) ? sum - v0 : v0 - sum;
        e[5] += check(v1 > 0 && v2 > 0 && v3 > 0 && d * 100u <= v0);
    }

    // P6: D-cache load misses and hits over 64 lines (4 loads each)
    ctl0(PC_EV(5) | PC_K); ctl1(PC_EV(6) | PC_K);
    __asm__ volatile("cache 0x11, 0(%0)" : : "r"(KSEG0(DATA_PHYS)) : "memory");
    cnt0(0); cnt1(0);
    for (uint32_t i = 0; i < 256; i++) (void)*(vu32 *)KSEG0(DATA_PHYS + 4u * i);
    v0 = rd_cnt0(); v1 = rd_cnt1();
    cnt0(0); cnt1(0);
    for (uint32_t i = 0; i < 256; i++) (void)*(vu32 *)KSEG0(DATA_PHYS + 4u * i);
    v2 = rd_cnt0(); v3 = rd_cnt1();
    keep(v0); keep(v1); keep(v2); keep(v3);
    if (v0 == 0 && v1 == 0 && v2 == 0 && v3 == 0) dc_off = 1;   // D-caches built as wires
    else e[6] += check(v0 == 64 && v1 == 192 && v2 == 0 && v3 == 256);

    // P7: I-cache fills: 32 lines of NOPs (the last ends with jr ra), written through
    // kseg1 (each store's snoop clears its index in every I-cache), run twice from kseg0
    for (uint32_t w = 0; w < 128; w++) *(vu32 *)KSEG1(CODE_PHYS + 4u * w) = I_NOP;
    *(vu32 *)KSEG1(CODE_PHYS + 4u * 126) = I_JR_RA;
    {
        void (*fn)(void) = (void (*)(void))(uintptr_t)KSEG0(CODE_PHYS);
        ctl0(PC_EV(4) | PC_K); ctl1(0);
        cnt0(0); fn(); v0 = rd_cnt0();
        cnt0(0); fn(); v1 = rd_cnt0();
    }
    keep(v0); keep(v1);
    e[7] += check(v0 == 32 && v1 == 0);

    // P8: other cores' stores: core 1 makes N_STORES + 1 uncached stores
    {
        extern char perf_sec[];
        vu32 *done = (vu32 *)KSEG1(DONE_PHYS);
        uint32_t t = 0;
        *done = 0;
        ctl0(PC_EV(7) | PC_K); cnt0(0);
        mmio_write32(IRQC_START_PC(1), (uint32_t)(uintptr_t)perf_sec);
        mmio_write32(IRQC_CORE_RUN, 0x3u);
        while (*done == 0 && t < 1000000u) t++;
        spin(20);
        v0 = rd_cnt0();
        keep(v0);
        e[8] += check(*done == 1 && v0 == (uint32_t)N_STORES + 1u);
    }

    // P9: the overflow interrupt, through a handler generated at EBase + 0x180:
    //   lui k1, hi(FLAG); mfc0 k0, Cause; 4 nops; sw k0, lo(FLAG)(k1); mtc0 zero, PerfCtl0; 2 nops; eret
    {
        vu32 *flag = (vu32 *)KSEG1(FLAG_PHYS);
        uint32_t h = KSEG1(EBASE_PHYS + 0x180u), t = 0, st;
        const uint32_t code[] = {
            I_LUI(R_K1, KSEG1(FLAG_PHYS) >> 16), I_MFC0(R_K0, 13, 0), I_NOP, I_NOP, I_NOP, I_NOP,
            I_SW(R_K0, R_K1, KSEG1(FLAG_PHYS) & 0xFFFFu), I_MTC0(R_ZERO, 25, 0), I_NOP, I_NOP, I_ERET, I_NOP };
        for (uint32_t w = 0; w < sizeof code / sizeof code[0]; w++) *(vu32 *)(h + 4u * w) = code[w];
        *flag = 0;
        MTC0(15, 1, KSEG0(EBASE_PHYS));                    // EBase (bits 29:12)
        MTC0(11, 0, MFC0(9, 0) - 1u);                      // Compare far ahead: clears Cause.TI (set from reset)
        st = MFC0(12, 0);
        ctl1(0);
        cnt0(0x7FFFFF00u);
        ctl0(PC_EV(0) | PC_K | PC_IE);
        MTC0(12, 0, (st & ~ST_BEV) | ST_IM7 | ST_IE);      // BEV = 0, IM7, IE
        while (*flag == 0 && t < 100000u) t++;
        MTC0(12, 0, st);                                   // BEV = 1, interrupts off
        v0 = *flag;
        keep(v0);
        e[9] += check(v0 != 0 && (v0 & CAUSE_PCI) && (v0 & CAUSE_IP7) && ((v0 >> 2) & 0x1Fu) == 0);
        e[9] += check((MFC0(13, 0) & CAUSE_PCI) == 0);     // the handler cleared IE
    }
    ctl0(0); ctl1(0);

    for (int i = 0; i < nres; i++) result[2 + i] = res[i];
    result[0] = err_total;
    result[1] = DONE_MAGIC;

    // UART report
    mmio_write32(UART_BASE_ADDR + UART_BAUD_OFF, 9600u);
    {
        static const char *const name[10] = { "", "P1 nothing counts while ERL = 1      ",
            "P2 event 0 tracks Count; M bits      ", "P3 64 NOPs count 64 instructions     ",
            "P4 U-only and event 9 count nothing  ", "P5 cycles = instr + stall + empty EX  ",
            "P6 D-cache load misses and hits      ", "P7 I-cache line fills                ",
            "P8 other cores' stores               ", "P9 overflow interrupt (PCI, IP7)      " };
        uart_puts("\nIADTM FEAT-026 performance counters (GX150, 25 MHz)\n");
        for (int k = 1; k <= 9; k++) {
            uart_puts(name[k]);
            uart_puts((k == 6 && dc_off) ? "  D-caches off\n" : (e[k] == 0 ? "  pass\n" : "  FAIL\n"));
        }
        uart_puts("values:");
        for (int i = 0; i < nres; i++) { uart_putc(' '); uart_putu(res[i]); }
        uart_puts(err_total == 0 ? "\nRESULT: PASS\n" : "\nRESULT: FAIL\n");
    }
    while (1) { }
    return 0;
}
