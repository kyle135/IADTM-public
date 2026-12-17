/* Author: Kyle D. Gilsdorf */
/*
 * Demo program for the program RAM, loaded by the host (sw/host/gx75_cpu.py
 * load). Writes a signature, then the first Fibonacci numbers and a running
 * count into mailbox words 16-31, and returns to the boot-ROM loader after
 * MBOX(31) reaches 1000000 counts.
 */
#include "gx75.h"

int main(void)
{
    uint32_t a = 0, b = 1;
    MBOX(MB_APP + 0) = 0x48454C4Fu;            /* "HELO" */
    for (int i = 1; i < 14; i++) {
        MBOX(MB_APP + i) = a;
        uint32_t t = a + b;
        a = b;
        b = t;
    }
    for (uint32_t n = 0; n <= 1000000u; n++)
        MBOX(MB_APP + 15) = n;
    return 0;
}
