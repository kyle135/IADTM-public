/* Author: Kyle D. Gilsdorf */
/*
 * branch_corner_cases.c
 *
 * Corner-case branch displacement and direction coverage using explicit
 * assembly loops and taken/not-taken paths.
 */

int main(void)
{
    __asm
        ; Backward tiny loop with negative displacement.
        ld b, #0x05
bcc_tiny_loop$:
        dec b
        jr nz, bcc_tiny_loop$

        ; Forward taken and not-taken paths.
        xor a, a
        cp #0x00
        jr z, bcc_forward_taken$
        jr bcc_forward_join$
bcc_forward_taken$:
        ld a, #0x33
bcc_forward_join$:
        cp #0x33
        jr nz, bcc_fail$

        ; Mixed JR/DJNZ path with two exits.
        ld c, #0x03
        ld b, #0x06
bcc_mix_loop$:
        dec c
        jr nz, bcc_mix_next$
        ld c, #0x03
bcc_mix_next$:
        djnz bcc_mix_loop$

        halt
bcc_fail$:
        jr bcc_fail$
    __endasm;

    for (;;) {
        __asm
            halt
        __endasm;
    }

    return 0;
}
