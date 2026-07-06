#include <stdint.h>

#define SAT_BASE 0x0100u

/*
 * SMS VDP command cheat sheet for this file:
 *
 * Control port 0xBF expects two bytes per command:
 *   1) first byte  = low address byte (A7..A0) or register value
 *   2) second byte = command/type + high address bits or register index
 *
 * Common second-byte forms used here:
 *   0x80..0x8F : write VDP register R0..R15 (first byte is register value)
 *   0x40..0x7F : set VRAM write address (first byte is A7..A0)
 *   0xC0..0xFF : set CRAM write index   (first byte is index)
 *
 * After address/command setup with two control writes, send payload bytes
 * through data port 0xBE via vdp_data_out().
 *
 * Pixel/tile format reference (SMS VDP):
 *   - One tile is 8x8 pixels.
 *   - Each tile row is 4 bytes: [plane0][plane1][plane2][plane3].
 *   - Bit 7 is leftmost pixel, bit 0 is rightmost pixel.
 *   - Per-pixel color index is built from plane bits:
 *       index = b0 + 2*b1 + 4*b2 + 8*b3   (range 0..15)
 *   - For sprites, index 0 is transparent; index 1..15 select sprite palette
 *     entries (CRAM 16..31).
 *
 *   Row/bit diagram (single 8-pixel row):
 *
 *     pixel:   [0] [1] [2] [3] [4] [5] [6] [7]
 *     bit:      7   6   5   4   3   2   1   0
 *     plane0:  b0  b0  b0  b0  b0  b0  b0  b0
 *     plane1:  b1  b1  b1  b1  b1  b1  b1  b1
 *     plane2:  b2  b2  b2  b2  b2  b2  b2  b2
 *     plane3:  b3  b3  b3  b3  b3  b3  b3  b3
 *
 *     color_index(pixel_n) = b0 + 2*b1 + 4*b2 + 8*b3
 *
 *   Worked example (matches one row used below):
 *     plane0 = 0x72 = 0b01110010
 *     plane1 = 0x7C = 0b01111100
 *     plane2 = 0x00 = 0b00000000
 *     plane3 = 0x00 = 0b00000000
 *
 *     resulting indexes (left->right): 0,1,3,3,2,2,1,0
 *     quick visualization:             . 1 3 3 2 2 1 .
 *
 *   Sprite index -> palette path (this file):
 *     index 0  -> transparent (no sprite pixel drawn)
 *     index 1  -> CRAM[17] -> sprite palette entry 1 (shadow)
 *     index 2  -> CRAM[18] -> sprite palette entry 2 (mid)
 *     index 3  -> CRAM[19] -> sprite palette entry 3 (highlight)
 *
 *   Data path diagram:
 *     tile bitplanes (index 0..15)
 *              |
 *              v
 *     sprite index n selects CRAM[16 + n]
 *              |
 *              v
 *     CRAM byte [..BBGGRR] -> final on-screen color
 *
 * CRAM color byte format:
 *   - Packed as [.. BB GG RR] in low 6 bits (2 bits per channel).
 *   - Each channel is 0..3.
 *
 *   CRAM channel diagram:
 *     bit:      7 6 5 4 3 2 1 0
 *     value:    x x B B G G R R
 *
 *   Example: sms_rgb2(1,3,3) => 0b00_11_11_01 (0x3D)
 */

static uint8_t g_x = 32u;   // Sprite X position in SAT coordinates.
static uint8_t g_y = 32u;   // Sprite Y position in SAT coordinates.
static uint8_t g_dx = 1u;   // Horizontal delta: +1 or 0xFF (-1 in uint8_t).
static uint8_t g_dy = 1u;   // Vertical delta: +1 or 0xFF (-1 in uint8_t).

void _start(void) __naked
{
    // Step 0: Bootstrap runtime state before entering C code.
    // Step 0.1: Set stack pointer, then jump to C entry point.
    __asm
        ld sp, #0xDFF0
        jp _main
    __endasm;
}

// Write one command/address byte to the SMS VDP control port (0xBF).
//
// Typical usage is to send two control bytes first, then stream payload
// bytes through vdp_data_out() to VRAM/CRAM or to complete a register write.
static void vdp_ctrl_out(uint8_t value) __naked
{
    // Step 1: Keep the parameter visible to the compiler for __naked ABI use.
    value;
    // Step 2: Output accumulator A to VDP control port 0xBF.
    __asm
        ld c, #0xbf
        out (c), a
        ret
    __endasm;
}

// Write one payload byte to the SMS VDP data port (0xBE).
//
// This is used after the destination is selected via vdp_ctrl_out(), e.g.
// writing tile bytes to VRAM, palette entries to CRAM, or sprite attributes.
static void vdp_data_out(uint8_t value) __naked
{
    // Step 1: Keep the parameter visible to the compiler for __naked ABI use.
    value;
    // Step 2: Output accumulator A to VDP data port 0xBE.
    __asm
        ld c, #0xbe
        out (c), a
        ret
    __endasm;
}

// Pack 2-bit-per-channel RGB into SMS CRAM format: [.. BB GG RR].
static uint8_t sms_rgb2(uint8_t r, uint8_t g, uint8_t b)
{
    return (uint8_t)(((b & 0x03u) << 4) | ((g & 0x03u) << 2) | (r & 0x03u));
}

// Write one CRAM entry at raw index 0..31.
static void vdp_set_cram(uint8_t cram_index, uint8_t color)
{
    vdp_ctrl_out(cram_index);   // First control byte: CRAM index low byte.
    vdp_ctrl_out(0xC0u);        // Second control byte: CRAM write command.
    vdp_data_out(color);        // Payload: packed SMS color.
}

// Write one sprite palette entry 0..15 (maps to CRAM 16..31).
static void vdp_set_sprite_palette_rgb(uint8_t sprite_index, uint8_t r, uint8_t g, uint8_t b)
{
    vdp_set_cram((uint8_t)(0x10u + (sprite_index & 0x0Fu)), sms_rgb2(r, g, b));
}

void main(void)
{
    // Step 1: Declare loop/work counter used by multiple setup loops.
    uint16_t i;

    // Programming model summary:
    // 1) Use vdp_ctrl_out() to set VDP register or target address.
    // 2) Use vdp_data_out() to stream data bytes to that target.

    // R0: basic mode control (pair 0x04,0x80 => R0=0x04)
    // Step 2.1: First control byte carries register value 0x04.
    vdp_ctrl_out(0x04u);    // First control byte: register value to store.
    // Step 2.2: Second control byte selects register-write target R0.
    vdp_ctrl_out(0x80u);    // Second control byte: register-write command for R0.
    // R1: display enable, IRQ disabled, 8x8 sprites (pair 0x40,0x81 => R1=0x40)
    // Step 3.1: First control byte carries register value 0x40.
    vdp_ctrl_out(0x40u);    // First control byte: register value to store.
    // Step 3.2: Second control byte selects register-write target R1.
    vdp_ctrl_out(0x81u);    // Second control byte: register-write command for R1.

    // R2: name table base = 0x0800 (pair 0x02,0x82 => R2=0x02)
    // Step 4.1: First control byte carries register value 0x02.
    vdp_ctrl_out(0x02u);    // First control byte: register value to store.
    // Step 4.2: Second control byte selects register-write target R2.
    vdp_ctrl_out(0x82u);    // Second control byte: register-write command for R2.
    
    // R5: sprite attribute table base (pair 0x02,0x85 => R5=0x02)
    // Step 5.1: First control byte carries register value 0x02.
    vdp_ctrl_out(0x02u);    // First control byte: register value to store.
    // Step 5.2: Second control byte selects register-write target R5.
    vdp_ctrl_out(0x85u);    // Second control byte: register-write command for R5.
    // R6: sprite pattern base select (pair 0x00,0x86 => R6=0x00)
    // Step 6.1: First control byte carries register value 0x00.
    vdp_ctrl_out(0x00u);    // First control byte: register value to store.
    // Step 6.2: Second control byte selects register-write target R6.
    vdp_ctrl_out(0x86u);    // Second control byte: register-write command for R6.
    // R7: backdrop/color register (pair 0x00,0x87 => R7=0x00)
    // Step 7.1: First control byte carries register value 0x00.
    vdp_ctrl_out(0x00u);    // First control byte: register value to store.
    // Step 7.2: Second control byte selects register-write target R7.
    vdp_ctrl_out(0x87u);    // Second control byte: register-write command for R7.
    // Step 8: Program palette colors.
    vdp_set_cram(0x00u, sms_rgb2(0u, 0u, 0u));        // CRAM[0]  = black background.
    vdp_set_sprite_palette_rgb(1u, 0u, 0u, 1u);       // CRAM[17] = dark blue (shadow).
    vdp_set_sprite_palette_rgb(2u, 0u, 1u, 2u);       // CRAM[18] = mid blue.
    vdp_set_sprite_palette_rgb(3u, 1u, 3u, 3u);       // CRAM[19] = bright cyan-blue (highlight).
    // Keep tile 0 empty so cleared name table renders black background.
    // Pair 0x00,0x40 => VRAM write address 0x0000.
    // Step 10.1: First control byte provides VRAM address low byte 0x00.
    vdp_ctrl_out(0x00u);    // First control byte: VRAM address low byte.
    // Step 10.2: Second control byte selects VRAM write mode at address 0x0000.
    vdp_ctrl_out(0x40u);    // Second control byte: VRAM write command + high bits.
    // Step 10.3: Loop over first 32 bytes of VRAM.
    for (i = 0u; i < 32u; i++) {
        // Step 10.4: Write 0 to each byte so tile 0 stays empty.
        vdp_data_out(0x00u);   // Fill first 32 bytes of VRAM with zero.
    }

    // Sprite pattern in tile 1 (VRAM 0x0020).
    // Pair 0x20,0x40 => VRAM write address 0x0020.
    // Step 11.1: First control byte provides VRAM address low byte 0x20.
    vdp_ctrl_out(0x20u);   // First control byte: VRAM address low byte.
    // Step 11.2: Second control byte selects VRAM write mode.
    vdp_ctrl_out(0x40u);   // Second control byte: VRAM write command.
    // Step 11.3: Write 8 rows of tile pattern bytes (4 bitplanes per row).
    //
    // Tile 1 data layout per row: [plane0][plane1][plane2][plane3]
    // This tile uses color indexes 0..3 across all rows for a shaded ball.
    // Index 0 is transparent; indexes 1/2/3 are shadow/mid/highlight.
    //
    // Row map (index values, not raw bits):
    //   Row0: ..3311..
    //   Row1: .333221.
    //   Row2: 33322211
    //   Row3: 33222211
    //   Row4: 12222111
    //   Row5: 11221111
    //   Row6: .111111.
    //   Row7: ..1111..
    //
    // Visualized 8x8 sprite:
    //   ..3311..
    //   .333221.
    //   33322211
    //   33222211
    //   12222111
    //   11221111
    //   .111111.
    //   ..1111..
    vdp_data_out(0x3Cu); vdp_data_out(0x30u); vdp_data_out(0x00u); vdp_data_out(0x00u);   // Row 0 planes: p0=0x3C, p1=0x30.
    vdp_data_out(0x72u); vdp_data_out(0x7Cu); vdp_data_out(0x00u); vdp_data_out(0x00u);   // Row 1 planes: p0=0x72, p1=0x7C.
    vdp_data_out(0xE3u); vdp_data_out(0xFCu); vdp_data_out(0x00u); vdp_data_out(0x00u);   // Row 2 planes: p0=0xE3, p1=0xFC.
    vdp_data_out(0xC3u); vdp_data_out(0xFCu); vdp_data_out(0x00u); vdp_data_out(0x00u);   // Row 3 planes: p0=0xC3, p1=0xFC.
    vdp_data_out(0x87u); vdp_data_out(0x78u); vdp_data_out(0x00u); vdp_data_out(0x00u);   // Row 4 planes: p0=0x87, p1=0x78.
    vdp_data_out(0xCFu); vdp_data_out(0x30u); vdp_data_out(0x00u); vdp_data_out(0x00u);   // Row 5 planes: p0=0xCF, p1=0x30.
    vdp_data_out(0x7Eu); vdp_data_out(0x00u); vdp_data_out(0x00u); vdp_data_out(0x00u);   // Row 6 planes: p0=0x7E, p1=0x00.
    vdp_data_out(0x3Cu); vdp_data_out(0x00u); vdp_data_out(0x00u); vdp_data_out(0x00u);   // Row 7 planes: p0=0x3C, p1=0x00.

    // Clear name table (0x0800..0x0EFF) so background is fully black.
    // Pair 0x00,0x48 => VRAM write address 0x0800.
    // Step 12.1: First control byte provides VRAM address low byte 0x00.
    vdp_ctrl_out(0x00u);   // First control byte: VRAM address low byte.
    // Step 12.2: Second control byte selects VRAM write mode at address 0x0800.
    vdp_ctrl_out(0x48u);   // Second control byte: VRAM write command with A10..A8.
    // Step 12.3: Loop over entire name table region.
    for (i = 0u; i < 0x0700u; i++) {
        // Step 12.4: Write 0 to clear each name table byte.
        vdp_data_out(0x00u);   // Zero out each name-table byte.
    }

    // Place tile 1 at approximately screen center in the BG name table.
    // Name entry address = 0x0800 + row*64 + col*2, row=12, col=16 => 0x0B20.
    // Pair 0x20,0x4B => VRAM write address 0x0B20.
    // Step 13.1: First control byte provides VRAM address low byte 0x20.
    vdp_ctrl_out(0x20u);   // First control byte: VRAM address low byte.
    // Step 13.2: Second control byte selects VRAM write mode at 0x0B20.
    vdp_ctrl_out(0x4Bu);   // Second control byte: VRAM write command with high bits.
    // Step 13.3: Write low byte of name entry (tile index).
    vdp_data_out(0x01u);   // Name-table low byte: tile index = 1.
    // Step 13.4: Write high byte of name entry (attributes).
    vdp_data_out(0x00u);   // Name-table high byte: attributes/palette bits = 0.

    // SAT Y list at 0x0100: sprite0 Y then terminator Y=0xD0.
    // Pair 0x00,0x41 => VRAM write address 0x0100.
    // Step 14.1: First control byte provides VRAM address low byte 0x00.
    vdp_ctrl_out(0x00u);   // First control byte: VRAM address low byte.
    // Step 14.2: Second control byte selects VRAM write mode at 0x0100.
    vdp_ctrl_out(0x41u);   // Second control byte: VRAM write command with high bits.
    // Step 14.3: Write sprite 0 Y entry.
    vdp_data_out((uint8_t)(g_y - 1u));   // Sprite 0 Y coordinate (hardware uses Y+1 convention).
    // Step 14.4: Write sprite-list terminator so only one sprite is active.
    vdp_data_out(0xD0u);                  // End-of-list marker for sprite Y table.

    // SAT X/N table at 0x0180: sprite0 X and tile index.
    // Pair 0x80,0x41 => VRAM write address 0x0180.
    // Step 15.1: First control byte provides VRAM address low byte 0x80.
    vdp_ctrl_out(0x80u);   // First control byte: VRAM address low byte.
    // Step 15.2: Second control byte selects VRAM write mode at 0x0180.
    vdp_ctrl_out(0x41u);   // Second control byte: VRAM write command with high bits.
    // Step 15.3: Write sprite 0 X entry.
    vdp_data_out(g_x);     // Sprite 0 X coordinate.
    // Step 15.4: Write sprite 0 tile index entry.
    vdp_data_out(0x01u);   // Sprite 0 tile index = pattern 1.

    // Step 16: Enter infinite animation loop.
    for (;;) {
        // Simple frame delay without relying on VDP status polling.
        // Step 16.1: Busy-wait loop to slow visible motion.
        for (i = 0u; i < 5000u; i++) {
            __asm
                nop
            __endasm;
        }

        // Step 16.2: Horizontal motion update and edge bounce.
        if (g_dx == 1u) {
            // Step 16.2.1: Moving right; check right boundary.
            if (g_x == 248u) {
                g_dx = 0xFFu;   // Bounce: switch from +1 to -1 at right edge.
            } else {
                g_x++;   // Move one pixel right.
            }
        } else {
            // Step 16.2.2: Moving left; check left boundary.
            if (g_x == 0u) {
                g_dx = 1u;   // Bounce: switch from -1 to +1 at left edge.
            } else {
                g_x--;   // Move one pixel left.
            }
        }

        // Step 16.3: Vertical motion update and edge bounce.
        if (g_dy == 1u) {
            // Step 16.3.1: Moving down; check bottom boundary.
            if (g_y == 184u) {
                g_dy = 0xFFu;   // Bounce: switch from +1 to -1 at bottom edge.
            } else {
                g_y++;   // Move one pixel down.
            }
        } else {
            // Step 16.3.2: Moving up; check top boundary.
            if (g_y == 1u) {
                g_dy = 1u;   // Bounce: switch from -1 to +1 at top edge.
            } else {
                g_y--;   // Move one pixel up.
            }
        }

        // Pair 0x00,0x41 => update sprite Y at VRAM 0x0100.
        // Step 16.4.1: Point VRAM writer to sprite Y entry.
        vdp_ctrl_out(0x00u);   // First control byte: VRAM address low byte.
        // Step 16.4.2: Confirm VRAM write mode and upper address bits.
        vdp_ctrl_out(0x41u);   // Second control byte: VRAM write command.
        // Step 16.4.3: Commit current Y position to SAT.
        vdp_data_out((uint8_t)(g_y - 1u));   // Write new Y for sprite 0.

        // Pair 0x80,0x41 => update sprite X at VRAM 0x0180.
        // Step 16.5.1: Point VRAM writer to sprite X entry.
        vdp_ctrl_out(0x80u);   // First control byte: VRAM address low byte.
        // Step 16.5.2: Confirm VRAM write mode and upper address bits.
        vdp_ctrl_out(0x41u);   // Second control byte: VRAM write command.
        // Step 16.5.3: Commit current X position to SAT.
        vdp_data_out(g_x);     // Write new X for sprite 0.
    }
}