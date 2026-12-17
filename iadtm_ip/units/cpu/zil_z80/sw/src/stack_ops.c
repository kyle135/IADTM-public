/* Author: Kyle D. Gilsdorf */
/*
 * stack_ops.c
 *
 * Software-image workload focused on stack operations.
 *
 * Exercises:
 *   - PUSH rr / POP rr (stack push/pop for register pairs)
 *   - PUSH/POP with data preservation and verification
 *   - Stack pointer management
 */

int main(void)
{
    __asm
        ; Initialize stack pointer
        ld sp, #0x0100

        ; Test 1: Simple PUSH and POP sequence
        ld a, #0x12
        ld b, #0x34
        ld c, #0x56
        ld d, #0x78
        ld e, #0x9A

        push af           ; Push A and flags
        push bc           ; Push B:C
        push de           ; Push D:E

        ; Mangle the registers
        ld a, #0xFF
        ld b, #0xFF
        ld c, #0xFF
        ld d, #0xFF
        ld e, #0xFF

        ; Restore via POP (verify LIFO order)
        pop de            ; Restore D:E
        pop bc            ; Restore B:C
        pop af            ; Restore A:F

        ; Test 2: PUSH/POP with 16-bit register pairs
        ld hl, #0x1234
        ld bc, #0x5678
        ld de, #0x9ABC

        push hl
        push bc
        push de

        ; Add operations to 16-bit pairs on stack
        ld hl, #0x0001
        add hl, bc        ; HL += BC (0x1235)

        ; Restore from stack
        pop de
        pop bc
        pop hl

        ; Test 3: Multiple PUSH/POP with alternation
        ld a, #0xAA
        ld hl, #0xBBCC
        ld bc, #0xDDEE

        push af
        push hl
        push bc

        ld a, #0x11
        ld hl, #0x2222
        push af
        push hl

        pop hl            ; HL = 0x2222
        pop af            ; AF = 0x11xx
        pop bc            ; BC = 0xDDEE
        pop hl            ; HL = 0xBBCC
        pop af            ; AF = 0xAAxx

        ; Test 4: PUSH/POP with memory store for verification
        ld hl, #0x4000
        ld bc, #0x5000
        ld de, #0x6000

        push hl
        push bc
        push de

        ; Store values from stack into memory
        pop de
        ld (#0x2000), de  ; Store final DE

        pop bc
        ld (#0x2002), bc  ; Store final BC

        pop hl
        ld (#0x2004), hl  ; Store final HL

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
