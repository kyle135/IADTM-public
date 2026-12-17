/* Author: Kyle D. Gilsdorf */
/* MIPS16e end-to-end check: GCC -mips16 code calling MIPS32 code and back. */
typedef unsigned int u32;
#ifdef HOST
#include <stdio.h>
static u32 out[16];
#define OUT out
#else
#define OUT ((volatile u32 *)0xA0000100)
#endif

static const unsigned short table[8] = { 3, 1, 4, 1, 5, 9, 2, 6 };

__attribute__((noinline)) static u32 fib(u32 n) { return n < 2 ? n : fib(n - 1) + fib(n - 2); }

__attribute__((noinline, nomips16)) u32 mix32(u32 a, u32 b) { return (a << 7) ^ (b >> 3) ^ (a * b); }

__attribute__((noinline)) static u32 sum_table(void)
{
    u32 s = 0;
    for (int i = 0; i < 8; i++) s = s * 10 + table[i];
    return s;
}

__attribute__((noinline)) static int classify(int x)
{
    switch (x & 7) {
    case 0: return 100;
    case 1: return x * 3;
    case 2: return -x;
    case 3: return x / 3;
    case 4: return x % 7;
    case 5: return x >> 2;
    default: return x ^ 0x5A;
    }
}

__attribute__((noinline)) static u32 many(u32 a, u32 b, u32 c, u32 d, u32 e, u32 f)
{
    return a + 2 * b + 3 * c + 4 * d + 5 * e + 6 * f;
}

int test_main(void)
{
    u32 buf[6];
    OUT[0] = fib(10);
    OUT[1] = mix32(0x1234, 0x89AB);
    OUT[2] = sum_table();
    for (int i = 0; i < 8; i++) buf[i % 6] = (u32)classify(i * 13 - 20);
    OUT[3] = buf[0]; OUT[4] = buf[1]; OUT[5] = buf[2];
    OUT[6] = buf[3]; OUT[7] = buf[4]; OUT[8] = buf[5];
    OUT[9] = many(1, 2, 3, 4, 5, 6);
    u32 x = 0xDEADBEEF;
    OUT[10] = (x >> 16) | (x << 16);
    OUT[11] = (u32)((int)x / -7);
    OUT[12] = (u32)(signed char)(x & 0xFF) + (u32)(short)(x >> 8);
    OUT[13] = 0x600D;
    return 0;
}
#ifdef HOST
int main(void) { test_main(); for (int i = 0; i < 14; i++) printf("%08x\n", out[i]); return 0; }
#endif
