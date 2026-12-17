/* Author: Kyle D. Gilsdorf */
/*
 * cb_bit_ops.c
 *
 * Software-image workload for CB-prefix bit manipulation operations.
 *
 * Exercises:
 *   - BIT b, r (test bit - sets Z flag if bit is 0)
 *   - RES b, r (reset/clear bit to 0)
 *   - SET b, r (set bit to 1)
 *   - All register and (HL) memory variants
 */

int main(void)
{
    __asm
        ; Initialize test registers
        ld a, #0xAA          ; A = 1010_1010
        ld b, #0x55          ; B = 0101_0101
        ld c, #0x0F          ; C = 0000_1111
        ld d, #0xF0          ; D = 1111_0000
        ld e, #0x81          ; E = 1000_0001
        ld h, #0x00
        ld l, #0x10

        ; Initialize memory for (HL) operations
        ld hl, #0x3000
        ld (hl), #0xC3       ; (HL) = 1100_0011

        ; Test 1: BIT 0, A (test bit 0 of A)
        ; A = 1010_1010, bit 0 = 0, Z should be set
        ld a, #0xAA
        .byte 0xCB, 0x47     ; CB BIT 0, A (CB 47)
        ; Expected: Z flag set (bit is 0)

        ; Test 2: BIT 1, B (test bit 1 of B)
        ; B = 0101_0101, bit 1 = 0, Z should be set
        ld b, #0x55
        .byte 0xCB, 0x48     ; CB BIT 1, B (CB 48)
        ; Expected: Z flag set

        ; Test 3: BIT 4, C (test bit 4 of C)
        ; C = 0000_1111, bit 4 = 0, Z should be set
        ld c, #0x0F
        .byte 0xCB, 0x61     ; CB BIT 4, C (CB 61)
        ; Expected: Z flag set

        ; Test 4: BIT 7, D (test bit 7 of D)
        ; D = 1111_0000, bit 7 = 1, Z should be clear
        ld d, #0xF0
        .byte 0xCB, 0x7A     ; CB BIT 7, D (CB 7A)
        ; Expected: Z flag clear (bit is 1)

        ; Test 5: RES 0, A (reset bit 0 of A)
        ; A = 1010_1010, after RES 0: A = 1010_1010 (already 0)
        ld a, #0xAA
        .byte 0xCB, 0x87     ; CB RES 0, A (CB 87)
        ; Expected: A = 1010_1010 (no change)

        ; Test 6: RES 1, B (reset bit 1 of B)
        ; B = 0101_0101, after RES 1: B = 0101_0011
        ld b, #0x55
        .byte 0xCB, 0x88     ; CB RES 1, B (CB 88)
        ; Expected: B = 0101_0011

        ; Test 7: SET 0, C (set bit 0 of C)
        ; C = 0000_1111, after SET 0: C = 0000_1111 (no change, already 1)
        ld c, #0x0F
        .byte 0xCB, 0xC1     ; CB SET 0, C (CB C1)
        ; Expected: C = 0000_1111 (no change)

        ; Test 8: SET 4, D (set bit 4 of D)
        ; D = 1111_0000, after SET 4: D = 1111_0000 (already 1)
        ld d, #0xF0
        .byte 0xCB, 0xDA     ; CB SET 4, D (CB DA)
        ; Expected: D = 1111_0000 (no change)

        ; Test 9: SET 7, E (set bit 7 of E)
        ; E = 1000_0001, after SET 7: E = 1000_0001 (already 1)
        ld e, #0x81
        .byte 0xCB, 0xFB     ; CB SET 7, E (CB FB)
        ; Expected: E = 1000_0001 (no change)

        ; Test 10: BIT operations on memory (HL)
        ld hl, #0x3000
        ; (HL) = 1100_0011
        .byte 0xCB, 0x46     ; CB BIT 0, (HL) (CB 46)
        ; Expected: Z clear (bit 0 = 1)

        ; Test 11: RES on memory
        ld hl, #0x3000
        .byte 0xCB, 0x86     ; CB RES 0, (HL) (CB 86)
        ; Expected: (HL) = 1100_0010

        ; Test 12: SET on memory
        ld hl, #0x3000
        .byte 0xCB, 0xC6     ; CB SET 0, (HL) (CB C6)
        ; Expected: (HL) = 1100_0011 (already set)

        ; Test 13: Store results to memory for verification
        ld hl, #0x4000
        ld (hl), a           ; Store A
        inc l
        ld (hl), b           ; Store B
        inc l
        ld (hl), c           ; Store C
        inc l
        ld (hl), d           ; Store D
        inc l
        ld (hl), e           ; Store E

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
