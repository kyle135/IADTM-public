/* Author: Kyle D. Gilsdorf */
/*
 * A-E4GX boot ROM firmware: DDR2 read calibration, DDR2 self-test, then a
 * loader driven by the host through the mailbox (the board has no UART). See
 * gx75.h for the layout.
 */
#include "gx75.h"

#define FW_VERSION 0x00010200u   /* 1.2: two cores (mips32_1x4, then mips32_1x2) */

/* Bytes of the calibration burst (gx75_ddr2_controller, row 0): beat b, lane L */
static const uint8_t cal_base[4] = { 0xA5u, 0x5Au, 0xF0u, 0x0Fu };

static int wait_phase(uint32_t p)
{
    for (uint32_t t = 0; t < 1000000u; t++) {
        uint32_t s = DCAL_STATE;
        if (((s >> 8) & 63u) == p && !(s & 4u))
            return 1;
    }
    return 0;
}

#define CAL_NONE 0xFFFFFFFFu            /* no slot vector (a lane's slot is at most 12) */

/* One calibration run at the current phase. Returns the read slot of every lane
 * packed 4 bits per lane, or CAL_NONE when some lane does not show the four
 * beats at exactly one slot. */
static uint32_t cal_run(void)
{
    uint32_t ev = DCAL_RUN & 0xFFu, hist[32], slots = 0;
    DCAL_RUN = 1u;
    for (uint32_t t = 0; (DCAL_RUN & 0xFFu) == ev; t++)
        if (t > 100000u)
            return CAL_NONE;
    for (uint32_t k = 0; k < 32u; k++)
        hist[k] = DCAL_HIST(k);
    for (uint32_t lane = 0; lane < 8u; lane++) {
        uint32_t found = 0, at = 0;
        for (uint32_t s = 0; s < 13u; s++) {
            uint32_t ok = 1;
            for (uint32_t b = 0; b < 4u && ok; b++) {
                uint32_t w = hist[2u * (s + b) + (lane >> 2)];
                ok = ((w >> (8u * (lane & 3u))) & 0xFFu) == (uint32_t)(cal_base[b] ^ lane);
            }
            if (ok) {
                found++;
                at = s;
            }
        }
        if (found != 1u)
            return CAL_NONE;
        slots |= at << (4u * lane);
    }
    return slots;
}

/* Sweep the 64 capture phases (104 ps each) and settle in the middle of the
 * longest run of phases where every lane reads at one slot and the slots stay
 * the same, as sw/host/gx75_ddr2.py sweep does. On failure the CPU gives
 * control back, so the built-in setting (phase 46, slot 6) applies. */
static void ddr2_calibrate(void)
{
    uint32_t key[64];
    uint32_t best_len = 0, best_start = 0, start = 0, in_run = 0;

    MBOX(MB_CAL) = 0;
    for (uint32_t t = 0; !(DCAL_STATE & 1u); t++)
        if (t > 10000000u)
            goto fail;
    DCAL_ADDR = 0;                      /* rank 0, bank 0, row 0 */
    DCAL_SLOTS = 0x66666666u;
    DCAL_OWN = 1u;
    for (uint32_t p = 0; p < 64u; p++) {
        DCAL_PHASE = p;
        key[p] = wait_phase(p) ? cal_run() : CAL_NONE;
    }
    /* Runs may wrap from phase 63 to 0, so walk twice round */
    for (uint32_t p = 0; p < 128u; p++) {
        uint32_t k = key[p & 63u];
        if (k != CAL_NONE && in_run && k == key[start & 63u] && p - start < 64u)
            ;
        else if (k != CAL_NONE) {
            start = p;
            in_run = 1;
        }
        else
            in_run = 0;
        if (in_run && p - start + 1u > best_len) {
            best_len = p - start + 1u;
            best_start = start;
        }
    }
    if (best_len == 0)
        goto fail;
    if (best_len > 64u)
        best_len = 64u;
    {
        uint32_t mid = (best_start + best_len / 2u) & 63u;
        uint32_t slots = key[mid];
        DCAL_PHASE = mid;
        if (!wait_phase(mid))
            goto fail;
        DCAL_SLOTS = slots;
        MBOX(MB_CAL_SLOTS) = slots;
        MBOX(MB_CAL_START) = best_start & 63u;
        MBOX(MB_CAL) = mid | (best_len << 8) | (1u << 16);
    }
    return;
fail:
    DCAL_OWN = 0;
    MBOX(MB_CAL) = (1u << 16) | (1u << 17);
}

static uint32_t pattern(uint32_t a) { return (a * 0x9E3779B1u) ^ 0x5A5A0F0Fu; }

/* Write then read back a pattern over [off, off + bytes) of the low DDR2 window. */
static void ddr2_test(uint32_t off, uint32_t bytes)
{
    uint32_t errors = 0, words = bytes / 4u;
    MBOX(MB_STATE) = ST_TEST;
    MBOX(MB_TEST_ERRORS) = 0;
    MBOX(MB_TEST_ADDR) = 0;
    MBOX(MB_TEST_GOT) = 0;
    for (uint32_t i = 0; i < words; i++) {
        uint32_t a = DDR2_BASE + off + 4u * i;
        REG32(a) = pattern(a);
    }
    for (uint32_t i = 0; i < words; i++) {
        uint32_t a = DDR2_BASE + off + 4u * i;
        uint32_t v = REG32(a);
        if (v != pattern(a)) {
            if (errors == 0) {
                MBOX(MB_TEST_ADDR) = a;
                MBOX(MB_TEST_GOT) = v;
            }
            errors++;
        }
    }
    MBOX(MB_TEST_WORDS) = words;
    MBOX(MB_TEST_ERRORS) = errors;
}

static void load_and_go(uint32_t off, uint32_t bytes, uint32_t entry)
{
    MBOX(MB_STATE) = ST_LOAD;
    if (bytes > PROG_RAM_SIZE)
        bytes = PROG_RAM_SIZE;
    for (uint32_t i = 0; i < bytes; i += 4u)
        REG32(PROG_RAM_BASE + i) = REG32(DDR2_BASE + off + i);
    ICACHE_INVALIDATE();                /* the copy went around the caches */
    DCACHE_INVALIDATE();
    MBOX(MB_STATE) = ST_RUN;
    ((void (*)(void))(uintptr_t)entry)();
    MBOX(MB_STATE) = ST_IDLE;           /* the program returned */
}

/* Core 1 (crt0_boot.S sends it here): wait for a function in MB_C1_ENTRY, call it. */
void core1_main(void)
{
    for (;;) {
        uint32_t entry;
        MBOX(MB_C1_STATE) = C1_IDLE;
        while ((entry = MBOX(MB_C1_ENTRY)) == 0u)
            MBOX(MB_C1_HEARTBEAT) = MBOX(MB_C1_HEARTBEAT) + 1u;
        MBOX(MB_C1_ENTRY) = 0u;
        MBOX(MB_C1_STATE) = C1_RUN;
        ICACHE_INVALIDATE();
        DCACHE_INVALIDATE();
        ((void (*)(uint32_t))(uintptr_t)entry)(MBOX(MB_C1_ARG));
    }
}

int main(void)
{
    uint32_t seq;

    MBOX(MB_STATE) = ST_BOOT;
    MBOX(MB_VERSION) = FW_VERSION;
    MBOX(MB_HEARTBEAT) = 0;
    MBOX(MB_TEST_WORDS) = 0;
    MBOX(MB_C1_ENTRY) = 0;                      /* before core 1 can run */
    MBOX(MB_C1_STATE) = 0;
    MBOX(MB_C1_HEARTBEAT) = 0;
    seq = MBOX(MB_CMD_SEQ);
    MBOX(MB_ACK) = seq;
    MBOX(MB_MAGIC) = GX75_MAGIC;

    ddr2_calibrate();                           /* writes DDR2 bytes 0-31 */
    ddr2_test(0x00100000u, 0x00010000u);        /* 64 KiB at 1 MiB */

    for (;;) {
        MBOX(MB_STATE) = ST_IDLE;
        while (MBOX(MB_CMD_SEQ) == seq)
            MBOX(MB_HEARTBEAT) = MBOX(MB_HEARTBEAT) + 1u;
        seq = MBOX(MB_CMD_SEQ);
        switch (MBOX(MB_CMD)) {
        case CMD_TEST:
            ddr2_test(MBOX(MB_ARG0) & (DDR2_LO_SIZE - 1u), MBOX(MB_ARG1));
            break;
        case CMD_CORE_RUN:
            CORE_RUN = MBOX(MB_ARG0) | 1u;
            break;
        case CMD_LOAD_GO:
            MBOX(MB_ACK) = seq;
            load_and_go(MBOX(MB_ARG0) & (DDR2_LO_SIZE - 1u), MBOX(MB_ARG1), MBOX(MB_ARG2));
            break;
        default:
            break;
        }
        MBOX(MB_ACK) = seq;
    }
}
