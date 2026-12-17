/* Author: Kyle D. Gilsdorf */
/*
 * ld_nn_hl_roundtrip.c
 *
 * Verifies both 16-bit absolute memory transfer forms:
 *   - LD (nn),HL  (0x22)
 *   - LD HL,(nn)  (0x2A)
 *
 * Success criterion: A=0x5A before HALT.
 */

int main(void)
{
    __asm
        ld hl, #0x1234
        ld (#0x2000), hl

        ld hl, #0x0000
        ld hl, (#0x2000)

        ld a, h
        cp #0x12
        jr nz, fail_h

        ld a, l
        cp #0x34
        jr nz, fail_l

        ld a, #0x5A
        halt

    fail_h:
        ld a, h
        halt

    fail_l:
        ld a, l
        halt
    __endasm;

    for (;;) {
        __asm
            halt
        __endasm;
    }

    return 0;
}
