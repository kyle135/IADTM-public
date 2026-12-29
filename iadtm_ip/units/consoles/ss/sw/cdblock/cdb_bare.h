/* Author: Kyle D. Gilsdorf
 * Copyright (c) 2026 It's All Digital to Me
 * SPDX-License-Identifier: CERN-OHL-P-2.0
 *
 * stdin and stdout on ss_qk7_cdcpu's test port, for the tests on mips32_1. A byte 4 ends the input.
 */
#define T_ST   (*(volatile u32 *)0xBF800000)
#define T_BYTE (*(volatile u32 *)0xBF80001C)
static char *t_gets(char *s, int n)
{
    int i = 0;
    while (i < n - 1) {
        while (!(T_ST & 32)) ;
        int c = T_BYTE & 255;
        if (c == 4) break;
        s[i++] = c;
        if (c == '\n') break;
    }
    s[i] = 0;
    return i ? s : 0;
}
static void t_puts(const char *s) { for (; *s; s++) { while (!(T_ST & 64)) ; T_BYTE = (u8)*s; } }
#define fgets(s, n, f) t_gets(s, n)
#define fputs(s, f)    t_puts(s)
__attribute__((externally_visible)) void *sbrk(int n);
void *sbrk(int n) { (void)n; return (void *)-1; }
