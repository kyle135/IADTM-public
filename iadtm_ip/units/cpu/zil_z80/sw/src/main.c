// Author: Kyle D. Gilsdorf
/*
 * Bare-metal Z80 software harness for instruction-exercise regression.
 *
 * Note: pure C will not emit every opcode. Add inline asm helpers for
 * specific instruction families when needed.
 */

volatile unsigned char g_acc;
volatile unsigned char g_sum;
volatile unsigned char g_mem_sink;

// Forward declaration
static unsigned char accumulate(unsigned char n);

int main(void)
{
    unsigned char a = 0x12;
    unsigned char b = 0x34;
    unsigned char c = 0x56;
    unsigned char d = 0x78;

    g_sum = (unsigned char)(a + b);
    g_acc = (unsigned char)(g_sum ^ c);

    if (g_acc & 0x01) {
        g_acc = (unsigned char)(g_acc + d);
    } else {
        g_acc = (unsigned char)(g_acc - d);
    }

    g_mem_sink = accumulate(10u);

    for (;;) {
        __asm
            halt
        __endasm;
    }

    return 0;
}

static unsigned char accumulate(unsigned char n)
{
    unsigned char i;
    unsigned char acc = 0;

    for (i = 0; i < n; i++) {
        acc += i;
    }

    return acc;
}
