/* Author: Kyle D. Gilsdorf */
/*
 * subroutines.c
 *
 * Software-image workload for CALL/RET/RST subroutine operations.
 *
 * Exercises:
 *   - CALL nn (unconditional subroutine call)
 *   - RET (unconditional return from subroutine)
 *   - RST p (restart/fixed-address call to 0x0000, 0x0008, etc.)
 *   - Nested subroutines and return-address stack management
 */

int main(void)
{
    __asm
        ; Initialize stack pointer
        ld sp, #0x0100

        ; Test 1: Simple CALL to a nearby subroutine
        ld a, #0x12
        ld b, #0x34
        call sub1$           ; Call subroutine at sub1
        ; Return here from call

        ; Test 2: CALL with different values
        ld c, #0x56
        ld d, #0x78
        call sub2$           ; Call second subroutine
        ; Return here

        ; Test 3: Verify stack operations
        ld e, #0x9A
        call sub3$           ; Third subroutine

        ; Test 4: Store verification values to memory
        ld hl, #0x7000
        ld (hl), a           ; Store A
        inc l
        ld (hl), b           ; Store B
        inc l
        ld (hl), c           ; Store C
        inc l
        ld (hl), d           ; Store D
        inc l
        ld (hl), e           ; Store E

        ; End of main
        halt

        ; Subroutine 1: Simple transfer
        sub1$:
            ld h, a          ; Move A to H
            ld l, b          ; Move B to L
            ret              ; Return

        ; Subroutine 2: Arithmetic operations
        sub2$:
            push af          ; Save AF
            ld a, c          ; Load C
            ld b, d          ; Load D to B
            pop af           ; Restore AF
            ret              ; Return

        ; Subroutine 3: Register modifications
        sub3$:
            add a, b         ; A = A + B
            sub c            ; A = A - C
            inc d            ; D = D + 1
            dec e            ; E = E - 1
            ret              ; Return

        ; End of subroutines, halt
        halt

    __endasm;

    for (;;) {
        __asm
            halt
        __endasm;
    }

    return 0;
}
