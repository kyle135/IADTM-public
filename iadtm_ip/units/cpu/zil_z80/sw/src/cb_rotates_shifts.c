/* Author: Kyle D. Gilsdorf */
/*
 * cb_rotates_shifts.c
 *
 * Software-image workload for CB-prefix rotate and shift operations.
 *
 * Exercises:
 *   - RLC r / RRC r (rotate left/right circular)
 *   - RL r / RR r (rotate left/right through carry)
 *   - SLA r / SRA r / SRL r (shift left/right arithmetic/logical)
 *   - All register variants and (HL) memory operations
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
        
        ; Initialize HL as base address for memory operations
        ld hl, #0x3000
        
        ; Test 1: RLC B (rotate left circular) — 0xAA -> 0x55, C=1
        ld b, #0xAA
        RLC_B$:
            .byte 0xCB, 0x00  ; CB RLC B (CB 00)
            ; Expected: B = 0x55 (1010_1010 rotated left = 0101_0101, with MSB to carry)

        ; Test 2: RRC C (rotate right circular) — 0x55 -> 0xAA, C=1
        ld c, #0x55
        RRC_C$:
            .byte 0xCB, 0x09  ; CB RRC C (CB 09)
            ; Expected: C = 0xAA (0101_0101 rotated right = 1010_1010, with LSB to carry)

        ; Test 3: RL D (rotate left through carry) — load D with carry, D result after shift
        scf                  ; Set carry
        ld d, #0x0F
        RL_D$:
            .byte 0xCB, 0x12  ; CB RL D (CB 12)
            ; Expected: D = 0x1F (0000_1111 << 1 with carry in = 0001_1111)

        ; Test 4: RR E (rotate right through carry) — E = 0xF0, rotate right through carry
        ccf                  ; Clear carry (complement)
        ld e, #0xF0
        RR_E$:
            .byte 0xCB, 0x1B  ; CB RR E (CB 1B)
            ; Expected: E = 0x78 (1111_0000 >> 1 with carry=0 = 0111_1000)

        ; Test 5: SLA H (shift left arithmetic) — H = 0x81, shift left, C=1
        ld h, #0x81
        SLA_H$:
            .byte 0xCB, 0x24  ; CB SLA H (CB 24)
            ; Expected: H = 0x02 (1000_0001 << 1 = 0000_0010, C=1 from MSB)

        ; Test 6: SRA L (shift right arithmetic) — L = 0xA0, preserve sign
        ld l, #0xA0          ; 1010_0000 (negative in twos complement)
        SRA_L$:
            .byte 0xCB, 0x2D  ; CB SRA L (CB 2D)
            ; Expected: L = 0xD0 (1010_0000 >> 1 preserving sign = 1101_0000, C=0)

        ; Test 7: SRL A (shift right logical) — A = 0xF0, shift right logical
        ld a, #0xF0
        SRL_A$:
            .byte 0xCB, 0x3F  ; CB SRL A (CB 3F)
            ; Expected: A = 0x78 (1111_0000 >> 1 = 0111_1000, C=0)

        ; Test 8: Multiple shifts on (HL) — load value at (HL) and rotate
        ld hl, #0x3000
        ld a, #0x42          ; 0100_0010
        ld (hl), a
        RLC_HL$:
            .byte 0xCB, 0x06  ; CB RLC (HL) (CB 06)
            ; Expected: (HL) = 0x84 (0100_0010 << 1 = 1000_0100, C=0)

        ; Test 9: Store results to memory for verification
        ld hl, #0x3010       ; Results base address
        ld (hl), a           ; Store A result
        inc l
        ld (hl), b           ; Store B result
        inc l
        ld (hl), c           ; Store C result
        inc l
        ld (hl), d           ; Store D result
        inc l
        ld (hl), e           ; Store E result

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
