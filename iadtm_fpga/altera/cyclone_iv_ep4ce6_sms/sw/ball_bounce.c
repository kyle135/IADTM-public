#include <stdint.h>

#define SAT_BASE 0x0100u

#define BALL_MODE_BG 0
#define BALL_MODE_SPRITE 1

#ifndef BALL_MODE
#define BALL_MODE BALL_MODE_SPRITE
#endif

#ifndef SPRITE_SLOT_BASE
#define SPRITE_SLOT_BASE 0
#endif

#ifndef SPRITE_ACTIVE_COUNT
#define SPRITE_ACTIVE_COUNT 2
#endif

#ifndef SPRITE_OVERLAP_MODE
#define SPRITE_OVERLAP_MODE 0
#endif

#ifndef STATUS_READ_ONCE
#define STATUS_READ_ONCE 0
#endif

#ifndef STATUS_READ_DELAY_INIT
#define STATUS_READ_DELAY_INIT 1
#endif

#ifndef STATUS_READ_PRELOOP
#define STATUS_READ_PRELOOP 0
#endif

#ifndef STATUS_READ_PRELOOP_DELAY
#define STATUS_READ_PRELOOP_DELAY 50000u
#endif

#ifndef VBLANK_SYNC
#define VBLANK_SYNC 0
#endif

#ifndef FRAME_HOLD_TICKS
#define FRAME_HOLD_TICKS 5000u
#endif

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

static uint8_t g_x = 120u;  // Sprite X position in SAT coordinates.
static uint8_t g_y = 96u;   // Sprite Y position in SAT coordinates.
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

// Read and discard one byte from the SMS VDP control/status port (0xBF).
// Used by collision-status tests to trigger the hardware clear-on-read path.
static void vdp_ctrl_read_discard(void) __naked
{
    __asm
        ld c, #0xbf
        in a, (c)
        ret
    __endasm;
}

// Wait for the next vblank edge.
// This aligns SAT writes to frame boundaries so motion updates are stable.
static void vdp_wait_vblank_start(void) __naked
{
    __asm
        ld c, #0xbf
    1$:
        in a, (c)
        bit 7, a
        jr nz, 1$
    2$:
        in a, (c)
        bit 7, a
        jr z, 2$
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

// Write one background palette entry 0..15 (CRAM 0..15).
static void vdp_set_bg_palette_rgb(uint8_t bg_index, uint8_t r, uint8_t g, uint8_t b)
{
    vdp_set_cram((uint8_t)(bg_index & 0x0Fu), sms_rgb2(r, g, b));
}

// Write one name-table entry (tile + attributes) at row/column.
static void vdp_write_name_entry(uint8_t row, uint8_t col, uint8_t tile)
{
    uint16_t addr = (uint16_t)(0x0800u + ((uint16_t)row * 64u) + ((uint16_t)col * 2u));

    vdp_ctrl_out((uint8_t)(addr & 0x00FFu));
    vdp_ctrl_out((uint8_t)(0x40u | ((addr >> 8) & 0x3Fu)));
    vdp_data_out(tile);
    vdp_data_out(0x00u);
}

void main(void)
{
    // Step 1: Declare loop/work counter used by multiple setup loops.
    uint16_t i;
#if (BALL_MODE == BALL_MODE_BG)
    uint8_t prev_col;
    uint8_t prev_row;
    uint8_t curr_col;
    uint8_t curr_row;
#endif
#if (BALL_MODE == BALL_MODE_SPRITE)
    uint8_t sprite_slot;
    uint8_t sprite_slot_base;
    uint8_t sprite_active_count;
    uint8_t status_read_done;
    uint16_t status_read_delay;
#endif

    // No CRT startup is used, so initialize globals explicitly.
    g_x  = 120u;
    g_y  = 96u;
    g_dx = 1u;
    g_dy = 1u;

#if (BALL_MODE == BALL_MODE_SPRITE)
    sprite_slot_base = (uint8_t)SPRITE_SLOT_BASE;
    sprite_active_count = (uint8_t)SPRITE_ACTIVE_COUNT;
    status_read_done = 0u;
    status_read_delay = (uint16_t)STATUS_READ_DELAY_INIT;
#endif

    // Programming model summary:
    // 1) Use vdp_ctrl_out() to set VDP register or target address.
    // 2) Use vdp_data_out() to stream data bytes to that target.

    // R0: basic mode control (pair 0x04,0x80 => R0=0x04)
    // Step 2.1: First control byte carries register value 0x04.
    vdp_ctrl_out(0x04u);    // First control byte: register value to store.
    // Step 2.2: Second control byte selects register-write target R0.
    vdp_ctrl_out(0x80u);    // Second control byte: register-write command for R0.
    // R1: display enable, IRQ disabled, 8x16 sprites (pair 0x42,0x81 => R1=0x42)
    // Step 3.1: First control byte carries register value 0x42.
    vdp_ctrl_out(0x42u);    // First control byte: register value to store.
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
#if (BALL_MODE == BALL_MODE_BG)
    vdp_set_bg_palette_rgb(1u, 0u, 0u, 1u);           // CRAM[1]  = dark blue (shadow).
    vdp_set_bg_palette_rgb(2u, 0u, 1u, 2u);           // CRAM[2]  = mid blue.
    vdp_set_bg_palette_rgb(3u, 1u, 3u, 3u);           // CRAM[3]  = bright cyan-blue (highlight).
#endif
#if (BALL_MODE == BALL_MODE_SPRITE)
    vdp_set_sprite_palette_rgb(1u, 0u, 0u, 1u);       // CRAM[17] = dark blue (shadow).
    vdp_set_sprite_palette_rgb(2u, 0u, 0u, 2u);       // CRAM[18] = medium blue (base fill).
    vdp_set_sprite_palette_rgb(3u, 1u, 2u, 3u);       // CRAM[19] = bright white-cyan highlight.
#endif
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

    // Sprite pattern in tile 1 (VRAM 0x0020): left half of a 16x8 ball.
    // Pair 0x20,0x40 => VRAM write address 0x0020.
    // Step 11.1: First control byte provides VRAM address low byte 0x20.
    vdp_ctrl_out(0x20u);   // First control byte: VRAM address low byte.
    // Step 11.2: Second control byte selects VRAM write mode.
    vdp_ctrl_out(0x40u);   // Second control byte: VRAM write command.
    // Step 11.3: Write 8 rows of tile pattern bytes (4 bitplanes per row).
    //
    // Each row is [plane0][plane1][plane2][plane3].
    // Use only plane1 so pixels map to color index 2 (mid blue).
    vdp_data_out(0x00u); vdp_data_out(0x07u); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0x00u); vdp_data_out(0x1Fu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0x00u); vdp_data_out(0x3Fu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0x00u); vdp_data_out(0x7Fu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0x00u); vdp_data_out(0x7Fu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0x00u); vdp_data_out(0x3Fu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0x00u); vdp_data_out(0x1Fu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0x00u); vdp_data_out(0x07u); vdp_data_out(0x00u); vdp_data_out(0x00u);

    // Sprite pattern in tile 2 (VRAM 0x0040): right half of the same 16x8 ball.
    vdp_ctrl_out(0x40u);   // First control byte: VRAM address low byte.
    vdp_ctrl_out(0x40u);   // Second control byte: VRAM write command.
    vdp_data_out(0x00u); vdp_data_out(0xF0u); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0x00u); vdp_data_out(0xFCu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0x00u); vdp_data_out(0xFEu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0x00u); vdp_data_out(0xFFu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0x00u); vdp_data_out(0xFFu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0x00u); vdp_data_out(0xFEu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0x00u); vdp_data_out(0xFCu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0x00u); vdp_data_out(0xF0u); vdp_data_out(0x00u); vdp_data_out(0x00u);

    // 16x16 composite ball (8x16 mode): two sprites wide, each uses two stacked tiles.
    // Left sprite uses tiles 2(top)/3(bottom), right sprite uses tiles 4(top)/5(bottom).
    // Use index 3 (highlight) on upper-left interior and index 2 (mid) elsewhere.
    // Top-left tile 2 at 0x0040.
    vdp_ctrl_out(0x40u); vdp_ctrl_out(0x40u);
    vdp_data_out(0x07u); vdp_data_out(0x07u); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0x1Fu); vdp_data_out(0x1Fu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0x1Fu); vdp_data_out(0x3Fu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0x3Fu); vdp_data_out(0x7Fu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0x3Fu); vdp_data_out(0x7Fu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0x1Fu); vdp_data_out(0xFFu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0x1Fu); vdp_data_out(0xFFu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0x1Fu); vdp_data_out(0xFFu); vdp_data_out(0x00u); vdp_data_out(0x00u);

    // Bottom-left tile 3 at 0x0060.
    vdp_ctrl_out(0x60u); vdp_ctrl_out(0x40u);
    vdp_data_out(0x0Fu); vdp_data_out(0xFFu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0x0Fu); vdp_data_out(0xFFu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0x07u); vdp_data_out(0xFFu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0x03u); vdp_data_out(0x7Fu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0x03u); vdp_data_out(0x7Fu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0x01u); vdp_data_out(0x3Fu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0x01u); vdp_data_out(0x1Fu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0x00u); vdp_data_out(0x07u); vdp_data_out(0x00u); vdp_data_out(0x00u);

    // Top-right tile 4 at 0x0080.
    vdp_ctrl_out(0x80u); vdp_ctrl_out(0x40u);
    vdp_data_out(0xF0u); vdp_data_out(0xF0u); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0xFCu); vdp_data_out(0xFCu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0xFEu); vdp_data_out(0xFEu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0xFFu); vdp_data_out(0xFFu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0xFFu); vdp_data_out(0xFFu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0xFFu); vdp_data_out(0xFFu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0xFFu); vdp_data_out(0xFFu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0xFFu); vdp_data_out(0xFFu); vdp_data_out(0x00u); vdp_data_out(0x00u);

    // Bottom-right tile 5 at 0x00A0.
    vdp_ctrl_out(0xA0u); vdp_ctrl_out(0x40u);
    vdp_data_out(0xFFu); vdp_data_out(0xFFu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0xFFu); vdp_data_out(0xFFu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0xFFu); vdp_data_out(0xFFu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0xFFu); vdp_data_out(0xFFu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0xFFu); vdp_data_out(0xFFu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0xFEu); vdp_data_out(0xFEu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0xFCu); vdp_data_out(0xFCu); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0xF0u); vdp_data_out(0xF0u); vdp_data_out(0x00u); vdp_data_out(0x00u);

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

#if (BALL_MODE == BALL_MODE_BG)
    // Place tile 1 at initial position in the BG name table.
    prev_col = (uint8_t)(g_x >> 3);
    prev_row = (uint8_t)(g_y >> 3);
    vdp_write_name_entry(prev_row, prev_col, 0x01u);
#endif

#if (BALL_MODE == BALL_MODE_SPRITE)
    // SAT Y list at 0x0100: sprite0 Y, sprite1 Y, then terminator Y=0xD0.
    // Pair 0x00,0x41 => VRAM write address 0x0100.
    // Step 14.1: First control byte provides VRAM address low byte 0x00.
    vdp_ctrl_out(0x00u);   // First control byte: VRAM address low byte.
    // Step 14.2: Second control byte selects VRAM write mode at 0x0100.
    vdp_ctrl_out(0x41u);   // Second control byte: VRAM write command with high bits.
    // Step 14.3: Fill lower-priority slots before the active pair with off-screen sprites.
    for (sprite_slot = 0u; sprite_slot < sprite_slot_base; sprite_slot++) {
        vdp_data_out(0xF0u);
    }
    // Step 14.4: Write active sprite Y entries.
    for (sprite_slot = 0u; sprite_slot < sprite_active_count; sprite_slot++) {
        vdp_data_out((uint8_t)(g_y - 1u));
    }
    // Step 14.5: Write sprite-list terminator.
    vdp_data_out(0xD0u);                  // End-of-list marker for sprite Y table.

    // SAT X/N table at 0x0180: sprite0 (left) and sprite1 (right) X/tile pairs.
    // Pair 0x80,0x41 => VRAM write address 0x0180.
    // Step 15.1: First control byte provides VRAM address low byte 0x80.
    vdp_ctrl_out(0x80u);   // First control byte: VRAM address low byte.
    // Step 15.2: Second control byte selects VRAM write mode at 0x0180.
    vdp_ctrl_out(0x41u);   // Second control byte: VRAM write command with high bits.
    // Step 15.3: Fill lower-priority X/tile entries with off-screen dummies.
    for (sprite_slot = 0u; sprite_slot < sprite_slot_base; sprite_slot++) {
        vdp_data_out(0x00u);
        vdp_data_out(0x00u);
    }
    // Step 15.4: Write active sprite X/tile entries.
    for (sprite_slot = 0u; sprite_slot < sprite_active_count; sprite_slot++) {
        vdp_data_out((SPRITE_OVERLAP_MODE != 0) ? g_x : (uint8_t)(g_x + (uint8_t)(sprite_slot << 3)));
        vdp_data_out((sprite_slot & 1u) ? 0x04u : 0x02u);
    }

#if (STATUS_READ_PRELOOP != 0)
    for (i = 0u; i < (uint16_t)STATUS_READ_PRELOOP_DELAY; i++) {
        __asm
            nop
        __endasm;
    }
    vdp_ctrl_read_discard();
    status_read_done = 1u;
#endif
#endif

    // Step 16: Enter infinite animation loop.
    for (;;) {
        // Step 16.1: Pace updates.
#if (VBLANK_SYNC != 0)
        // Sync motion updates to vblank to avoid mid-frame SAT blips.
        vdp_wait_vblank_start();
#else
        // Fallback: simple busy-wait delay.
        for (i = 0u; i < (uint16_t)FRAME_HOLD_TICKS; i++) {
            __asm
                nop
            __endasm;
        }
#endif

        // Step 16.2: Horizontal motion update and edge bounce.
        if (g_dx == 1u) {
            // Step 16.2.1: Moving right; check right boundary.
            if (g_x == 240u) {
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
            if (g_y == 176u) {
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

    #if (BALL_MODE == BALL_MODE_BG)
        curr_col = (uint8_t)(g_x >> 3);
        curr_row = (uint8_t)(g_y >> 3);
        if ((curr_col != prev_col) || (curr_row != prev_row)) {
            // Erase previous tile position and draw at the new tile cell.
            vdp_write_name_entry(prev_row, prev_col, 0x00u);
            vdp_write_name_entry(curr_row, curr_col, 0x01u);
            prev_col = curr_col;
            prev_row = curr_row;
        }
#endif

#if (BALL_MODE == BALL_MODE_SPRITE)
        // Pair 0x00,0x41 => update sprite Y list at VRAM 0x0100.
        // Step 16.4.1: Point VRAM writer to sprite Y entry.
        vdp_ctrl_out(0x00u);   // First control byte: VRAM address low byte.
        // Step 16.4.2: Confirm VRAM write mode and upper address bits.
        vdp_ctrl_out(0x41u);   // Second control byte: VRAM write command.
        // Step 16.4.3: Commit current Y position to SAT at the selected slot base.
        for (sprite_slot = 0u; sprite_slot < sprite_slot_base; sprite_slot++) {
            vdp_data_out(0xF0u);
        }
        for (sprite_slot = 0u; sprite_slot < sprite_active_count; sprite_slot++) {
            vdp_data_out((uint8_t)(g_y - 1u));
        }

        // Pair 0x80,0x41 => update sprite X/N entries at VRAM 0x0180.
        // Step 16.5.1: Point VRAM writer to sprite X entry.
        vdp_ctrl_out(0x80u);   // First control byte: VRAM address low byte.
        // Step 16.5.2: Confirm VRAM write mode and upper address bits.
        vdp_ctrl_out(0x41u);   // Second control byte: VRAM write command.
        // Step 16.5.3: Commit current X position to SAT for the selected slots.
        for (sprite_slot = 0u; sprite_slot < sprite_slot_base; sprite_slot++) {
            vdp_data_out(0x00u);
            vdp_data_out(0x00u);
        }
        for (sprite_slot = 0u; sprite_slot < sprite_active_count; sprite_slot++) {
            vdp_data_out((SPRITE_OVERLAP_MODE != 0) ? g_x : (uint8_t)(g_x + (uint8_t)(sprite_slot << 3)));
            vdp_data_out((sprite_slot & 1u) ? 0x04u : 0x02u);
        }

#if (STATUS_READ_ONCE != 0)
        if (status_read_done == 0u) {
            if (status_read_delay != 0u) {
                status_read_delay--;
            } else {
                vdp_ctrl_read_discard();
                status_read_done = 1u;
            }
        }
#endif
#endif
    }
}