#include <stdint.h>

#define SAT_BASE 0x0100u

static uint8_t g_x = 32u;
static uint8_t g_y = 32u;
static uint8_t g_dx = 1u;
static uint8_t g_dy = 1u;

void _start(void) __naked
{
    __asm
        ld sp, #0xDFF0
        jp _main
    __endasm;
}

static void vdp_ctrl_out(uint8_t value) __naked
{
    value;
    __asm
        ld c, #0xbf
        out (c), a
        ret
    __endasm;
}

static void vdp_data_out(uint8_t value) __naked
{
    value;
    __asm
        ld c, #0xbe
        out (c), a
        ret
    __endasm;
}

void main(void)
{
    uint16_t i;

    // R0: basic mode control
    vdp_ctrl_out(0x04u);
    vdp_ctrl_out(0x80u);
    // R1: display enable, IRQ disabled, 8x8 sprites
    vdp_ctrl_out(0x40u);
    vdp_ctrl_out(0x81u);

    // R2: name table base = 0x0800
    vdp_ctrl_out(0x02u);
    vdp_ctrl_out(0x82u);

    vdp_ctrl_out(0x02u);
    vdp_ctrl_out(0x85u);
    vdp_ctrl_out(0x00u);
    vdp_ctrl_out(0x86u);
    vdp_ctrl_out(0x00u);
    vdp_ctrl_out(0x87u);

    // CRAM[0] = black background, CRAM[17] = bright sprite color.
    vdp_ctrl_out(0x00u);
    vdp_ctrl_out(0xC0u);
    vdp_data_out(0x00u);
    vdp_ctrl_out(0x11u);
    vdp_ctrl_out(0xC0u);
    vdp_data_out(0x30u);

    // Keep tile 0 empty so cleared name table renders black background.
    vdp_ctrl_out(0x00u);
    vdp_ctrl_out(0x40u);
    for (i = 0u; i < 32u; i++) {
        vdp_data_out(0x00u);
    }

    // Sprite pattern in tile 1 (VRAM 0x0020).
    vdp_ctrl_out(0x20u);
    vdp_ctrl_out(0x40u);
    vdp_data_out(0x3Cu); vdp_data_out(0x00u); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0x7Eu); vdp_data_out(0x00u); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0xFFu); vdp_data_out(0x00u); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0xFFu); vdp_data_out(0x00u); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0xFFu); vdp_data_out(0x00u); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0xFFu); vdp_data_out(0x00u); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0x7Eu); vdp_data_out(0x00u); vdp_data_out(0x00u); vdp_data_out(0x00u);
    vdp_data_out(0x3Cu); vdp_data_out(0x00u); vdp_data_out(0x00u); vdp_data_out(0x00u);

    // Clear name table (0x0800..0x0EFF) so background is fully black.
    vdp_ctrl_out(0x00u);
    vdp_ctrl_out(0x48u);
    for (i = 0u; i < 0x0700u; i++) {
        vdp_data_out(0x00u);
    }

    // Place tile 1 at approximately screen center in the BG name table.
    // Name entry address = 0x0800 + row*64 + col*2, row=12, col=16 => 0x0B20.
    vdp_ctrl_out(0x20u);
    vdp_ctrl_out(0x4Bu);
    vdp_data_out(0x01u);
    vdp_data_out(0x00u);

    // SAT Y list at 0x0100: sprite0 Y then terminator Y=0xD0.
    vdp_ctrl_out(0x00u);
    vdp_ctrl_out(0x41u);
    vdp_data_out((uint8_t)(g_y - 1u));
    vdp_data_out(0xD0u);

    // SAT X/N table at 0x0180: sprite0 X and tile index.
    vdp_ctrl_out(0x80u);
    vdp_ctrl_out(0x41u);
    vdp_data_out(g_x);
    vdp_data_out(0x01u);

    for (;;) {
        // Simple frame delay without relying on VDP status polling.
        for (i = 0u; i < 5000u; i++) {
            __asm
                nop
            __endasm;
        }

        if (g_dx == 1u) {
            if (g_x == 248u) {
                g_dx = 0xFFu;
            } else {
                g_x++;
            }
        } else {
            if (g_x == 0u) {
                g_dx = 1u;
            } else {
                g_x--;
            }
        }

        if (g_dy == 1u) {
            if (g_y == 184u) {
                g_dy = 0xFFu;
            } else {
                g_y++;
            }
        } else {
            if (g_y == 1u) {
                g_dy = 1u;
            } else {
                g_y--;
            }
        }

        vdp_ctrl_out(0x00u);
        vdp_ctrl_out(0x41u);
        vdp_data_out((uint8_t)(g_y - 1u));

        vdp_ctrl_out(0x80u);
        vdp_ctrl_out(0x41u);
        vdp_data_out(g_x);
    }
}