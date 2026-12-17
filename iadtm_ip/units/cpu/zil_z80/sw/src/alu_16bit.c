/* Author: Kyle D. Gilsdorf */
/*
 * alu_16bit.c
 *
 * Software-image workload focused on 16-bit arithmetic operations.
 *
 * Exercises:
 *   - ADD HL, rr (16-bit register pair addition)
 *   - INC rr / DEC rr (16-bit register pair increment/decrement)
 *   - Combinations with 8-bit ALU operations for result verification
 */

int main(void)
{
    __asm
        ; Test 1: ADD HL, BC with multiple values
        ld hl, #0x1234
        ld bc, #0x5678
        add hl, bc        ; HL = 0x68AC

        ld b, h           ; Preserve result in B:C for later check
        ld c, l

        ; Test 2: INC BC then ADD HL, BC
        inc bc            ; BC = 0x5679
        add hl, bc        ; HL = 0xBF25

        ; Test 3: INC HL multiple times
        inc hl            ; HL = 0xBF26
        inc hl            ; HL = 0xBF27
        inc hl            ; HL = 0xBF28

        ; Test 4: DEC DE and use in ADD HL, DE
        ld de, #0x2000
        dec de            ; DE = 0x1FFF
        add hl, de        ; HL = 0xDF27

        ; Test 5: ADD HL, HL (double)
        add hl, hl        ; HL = 0xBE4E

        ; Test 6: Complex sequence: INC/DEC and ADD
        ld bc, #0x0001
        ld de, #0x0002
        ld hl, #0x1000

        inc bc            ; BC = 0x0002
        inc de            ; DE = 0x0003
        add hl, bc        ; HL = 0x1002
        add hl, de        ; HL = 0x1005
        inc hl            ; HL = 0x1006
        dec hl            ; HL = 0x1005

        ; Test 7: ADD HL, SP (stack pointer)
        ld sp, #0x0100
        add hl, sp        ; HL = 0x1105

        ; Test 8: Final verification loop
        ; Write combined 16-bit result to memory
        ld (#0x2000), hl  ; Store HL at 0x2000-0x2001
        ld a, b           ; Retrieve first result from B:C
        ld (#0x2002), a   ; Store high byte
        ld a, c
        ld (#0x2003), a   ; Store low byte

        ; End
        halt
    __endasm;

    for (;;) {
        __asm
            halt
        __endasm;
    }

    return 0;
}
