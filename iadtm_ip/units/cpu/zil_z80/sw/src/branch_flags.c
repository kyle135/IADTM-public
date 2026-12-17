/* Author: Kyle D. Gilsdorf */
/*
 * branch_flags.c
 *
 * Software-image workload focused on flag-setting ALU ops and conditional
 * control flow with implemented branch instructions.
 */

int main(void)
{
    __asm
        ld b, #0x10
        ld c, #0x00
        ld d, #0x00
        ld e, #0x00

bfl_loop$:
        ld a, b
        and #0x03
        jr z, bfl_case_c$
        cp #0x01
        jr z, bfl_case_d$
        inc e
        jr bfl_next$
bfl_case_c$:
        inc c
        jr bfl_next$
bfl_case_d$:
        inc d
bfl_next$:
        djnz bfl_loop$

        ; Verify bucket totals: C=4, D=4, E=8.
        ld a, c
        cp #0x04
        jr nz, bfl_fail$
        ld a, d
        cp #0x04
        jr nz, bfl_fail$
        ld a, e
        cp #0x08
        jr nz, bfl_fail$

        halt
bfl_fail$:
        jr bfl_fail$
    __endasm;

    for (;;) {
        __asm
            halt
        __endasm;
    }

    return 0;
}
