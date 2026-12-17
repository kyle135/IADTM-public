/* Author: Kyle D. Gilsdorf */
/*
 * Minimal NES hello-world for cc65.
 * Writes a short message to the first nametable and uses a simple palette.
 */

#define PPU_CTRL   (*(volatile unsigned char*)0x2000)
#define PPU_MASK   (*(volatile unsigned char*)0x2001)
#define PPU_STATUS (*(volatile unsigned char*)0x2002)
#define PPU_ADDR   (*(volatile unsigned char*)0x2006)
#define PPU_DATA   (*(volatile unsigned char*)0x2007)

static void wait_vblank(void)
{
    /* Sync on the next vblank edge before touching VRAM. */
    while (PPU_STATUS & 0x80) {
    }
    while (!(PPU_STATUS & 0x80)) {
    }
}

static void ppu_set_addr(unsigned int addr)
{
    PPU_ADDR = (unsigned char)(addr >> 8);
    PPU_ADDR = (unsigned char)(addr & 0xFF);
}

static void write_palette(void)
{
    ppu_set_addr(0x3F00);

    /* Universal BG color + 3 background palettes. */
    PPU_DATA = 0x0F;
    PPU_DATA = 0x21;
    PPU_DATA = 0x11;
    PPU_DATA = 0x01;

    PPU_DATA = 0x0F;
    PPU_DATA = 0x16;
    PPU_DATA = 0x27;
    PPU_DATA = 0x38;

    PPU_DATA = 0x0F;
    PPU_DATA = 0x06;
    PPU_DATA = 0x17;
    PPU_DATA = 0x28;

    PPU_DATA = 0x0F;
    PPU_DATA = 0x09;
    PPU_DATA = 0x19;
    PPU_DATA = 0x29;
}

static void write_message(void)
{
    const char text[] = "HELLO WORLD";
    unsigned int i;

    /* Center-ish position on nametable 0 (row 12, col 10). */
    ppu_set_addr(0x2000 + (12u * 32u) + 10u);

    for (i = 0; i < sizeof(text) - 1u; ++i) {
        /* cc65 NES startup CHR maps uppercase letters starting at tile 1. */
        if (text[i] == ' ') {
            PPU_DATA = 0x00;
        } else {
            PPU_DATA = (unsigned char)(text[i] - 'A' + 1);
        }
    }
}

void main(void)
{
    /* Disable rendering while writing VRAM. */
    PPU_CTRL = 0x00;
    PPU_MASK = 0x00;

    wait_vblank();
    write_palette();
    write_message();

    /* Enable background rendering. */
    PPU_MASK = 0x08;

    for (;;) {
    }
}
