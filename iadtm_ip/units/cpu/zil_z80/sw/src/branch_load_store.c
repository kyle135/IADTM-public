/* Author: Kyle D. Gilsdorf */
/*
 * branch_load_store.c
 *
 * Software-image workload focused on load/store and loop branches using
 * opcodes currently implemented in the RTL core.
 */

int main(void)
{
    __asm
        ; Write 8 bytes to 0x2000..0x2007 using DJNZ and LD (HL),A.
        ld hl, #0x2000
        ld b, #0x08
        ld a, #0x10
bls_fill_loop$:
        ld (hl), a
        inc hl
        add a, #0x03
        djnz bls_fill_loop$

        ; Fold a small checksum from memory with a C-controlled loop.
        ld hl, #0x2000
        ld c, #0x08
        xor a, a
bls_fold_loop$:
        add a, (hl)
        inc hl
        dec c
        jr nz, bls_fold_loop$

        ; End after loops complete.
        halt
    __endasm;

    for (;;) {
        __asm
            halt
        __endasm;
    }

    return 0;
}
