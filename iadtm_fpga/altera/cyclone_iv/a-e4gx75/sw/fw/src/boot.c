/*
 * A-E4GX boot ROM firmware: DDR2 self-test, then a loader driven by the host
 * through the mailbox (the board has no UART). See gx75.h for the layout.
 */
#include "gx75.h"

#define FW_VERSION 0x00010000u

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
    MBOX(MB_STATE) = ST_RUN;
    ((void (*)(void))(uintptr_t)entry)();
    MBOX(MB_STATE) = ST_IDLE;           /* the program returned */
}

int main(void)
{
    uint32_t seq;

    MBOX(MB_STATE) = ST_BOOT;
    MBOX(MB_VERSION) = FW_VERSION;
    MBOX(MB_HEARTBEAT) = 0;
    MBOX(MB_TEST_WORDS) = 0;
    seq = MBOX(MB_CMD_SEQ);
    MBOX(MB_ACK) = seq;
    MBOX(MB_MAGIC) = GX75_MAGIC;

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
