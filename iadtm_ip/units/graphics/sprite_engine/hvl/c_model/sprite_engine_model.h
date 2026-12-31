// Copyright (c) 2026 It's All Digital to Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// Reference model of the sprite engine: registers and memory in, dots out.
//
// Written from doc/SPRITE_ENGINE_SPEC.md alone; the section numbers in the comments are
// that document's. It follows no RTL and takes no account of time: what the document
// leaves to time (a line or a list that isn't ready) is given to the model from outside,
// with cut() and with frame_go()'s limit.
//
// The model has two front ends, sprite_engine_main.cpp (a program that needs no simulator)
// and sprite_engine_dpi.cpp (for a SystemVerilog bench). Neither draws anything itself.
//---------------------------------------------------------------------------------------
#ifndef SPRITE_ENGINE_MODEL_H
#define SPRITE_ENGINE_MODEL_H

#include <cstdint>
#include <map>
#include <string>
#include <unordered_map>
#include <utility>
#include <vector>

namespace sprite_engine {

// Register addresses (8)
enum Reg : uint32_t {
    ID = 0x00, CAP = 0x04, IRQ_STATUS = 0x08, IRQ_ENABLE = 0x0C, IRQ_RAW = 0x10,
    CTRL = 0x20, LIST_ADR = 0x24, SCREEN = 0x28, BACKDROP = 0x2C, LINE_IRQ = 0x30,
    COLLISION = 0x34, FRAME = 0x38, WIN0_MIN = 0x40, WIN0_MAX = 0x44,
    STAT_LIST = 0x60, STAT_LINE = 0x64, STAT_LOST = 0x68, PAL_ADR = 0x6C, PAL_DAT = 0x70,
    WAVE_ADR = 0x74, WAVE_DAT = 0x78
};

// Interrupts (8)
enum Irq : uint32_t {
    IRQ_LIST = 1, IRQ_LINE = 2, IRQ_FRAME = 4, IRQ_OVER = 8,
    IRQ_LATE = 16, IRQ_COLL = 32, IRQ_LIST_ERR = 64, IRQ_BUS_ERR = 128
};

// A descriptor's words and the fields of its CTRL (5)
enum Word { W_CTRL, W_LINK, W_XY, W_BOX, W_TEX_ADR, W_TEX_SIZE, W_TEX_ROW, W_COLOR,
            W_A, W_B, W_C, W_D, W_U0, W_V0, W_ANIM_STEP, W_ANIM, WORDS };
enum : uint32_t {
    TYPE_SPRITE = 0, TYPE_ORIGIN = 1, TYPE_END = 2,
    SKIP = 1u << 2, JUMP_LINK = 1u << 3, JUMP_CALL = 2u << 3, JUMP_RETURN = 3u << 3,
    HFLIP = 1u << 5, VFLIP = 1u << 6, AFFINE = 1u << 7,
    IDX4 = 0u << 8, IDX8 = 1u << 8, ARGB1555 = 2u << 8, ARGB8888 = 3u << 8, SOLID = 4u << 8,
    BLOCK = 1u << 11, WRAP = 1u << 12, KEY_OFF = 1u << 13, ADD = 1u << 14, MESH = 1u << 15,
    PRI_SHIFT = 16, COLL_SHIFT = 19, WIN_SHIFT = 22,
    WIN_EN = 1u << 24, WIN_OUT = 1u << 25, SMOOTH = 1u << 26, EDGE = 1u << 27
};
enum : uint32_t { WAVE = 1u << 31 };            // in BOX: the line table moves it sideways
enum { MIX_SHIFT = 29 };                        // in COLOR

struct Params {                                 // the RTL's parameters (9)
    int max_sprites, line_sprites, line_width, cache_kb;
    bool bg_in;
    Params() : max_sprites(256), line_sprites(128), line_width(640), cache_kb(16), bg_in(false) {}
};

// A sprite of the table: the descriptor with everything the loader settles settled. XY has the
// origin added, TEX_ADR the animation, and words 8 to 13 count whether or not AFFINE is set.
struct Sprite {
    uint32_t w[WORDS];
    int x() const { return int16_t(w[W_XY]); }
    int y() const { return int16_t(w[W_XY] >> 16); }
    int width() const { return int(w[W_BOX] & 1023) + 1; }
    int height() const { return int(w[W_BOX] >> 16 & 1023) + 1; }
    int tex_width() const { return int(w[W_TEX_SIZE] & 1023) + 1; }
    int tex_height() const { return int(w[W_TEX_SIZE] >> 16 & 1023) + 1; }
    bool has(uint32_t bit) const { return (w[W_CTRL] & bit) != 0; }
};

struct Texel {                                  // (7) step 1: a colour and an alpha of 0 to 256
    int c[3], a;                                // c is R, G, B
    bool add;
};

struct Filtered {                               // (7) step 2: colour times alpha, and alpha
    int p[3], s, v;
};

struct Dot {                                    // a dot of the line buffer (12)
    int c[3], k, pri, flags;
    bool drawn;
};

// The arithmetic of section 7 by itself, for the checks
Filtered filter(const Texel four[4], int fx, int fy);
void compose(Dot& d, const Filtered& f, uint32_t color, int alpha, bool add);  // COLOR: MIX and TINT
uint32_t mix(const Dot& d, uint32_t back);

class Model {
public:
    explicit Model(const Params& p = Params());
    void reset();                               // i_rst_n: registers; memory and palette stay

    // Registers (8). False: no such address (PSLVERR).
    bool write(uint32_t adr, uint32_t data, uint32_t strobes = 15);
    bool read(uint32_t adr, uint32_t& data) const;
    uint32_t reg(uint32_t adr) const { uint32_t d = 0; read(adr, d); return d; }
    bool irq() const { return (m_status & m_enable) != 0; }

    // External memory, little-endian; what was never written reads 0
    void poke8(uint32_t adr, uint8_t v);
    void poke32(uint32_t adr, uint32_t v) { for (int i = 0; i < 4; i++) poke8(adr + i, uint8_t(v >> 8 * i)); }
    uint8_t peek8(uint32_t adr) const;
    uint32_t peek32(uint32_t adr) const;
    void bad_memory(uint32_t adr, uint32_t bytes);  // reads of these 32-byte lines give an error
    void good_memory() { m_bad.clear(); }

    // The incoming background (9), with BG_IN
    void background(int x, int y, uint32_t rgb, int pri);
    void background_on(bool on) { m_back_on = on; }         // false: BACKDROP all the same
    uint32_t back(int x, int y) const;          // the same dot: priority in 26:24, colour below

    // The raster (9). frame_go: vertical blank begins, and the list is loaded; with a limit,
    // time ran out after so many descriptors. line_go: shows line n, draws n + 1, finds n + 2;
    // from -2 to height - 1.
    void frame_go(int descriptors = -1);
    void line_go(int n);
    void frame();                               // frame_go and every line_go
    // Line n isn't drawn in time: only its first `sprites` sprites, and `dots` dots of the next
    // one, counted from its first dot on the screen. Holds until the next frame_go has come and
    // that frame is over.
    void cut(int n, int sprites, int dots);

    int width() const { return m_width; }
    int height() const { return m_height; }
    int times() const { return m_double ? 2 : 1; }          // how often a line's dots are sent
    const std::vector<uint32_t>& shown() const { return m_shown; }      // the last line shown
    const std::vector<uint32_t>& picture() const { return m_picture; }  // the lines shown so far
    const std::vector<Dot>& drawn() const { return m_drawn; }           // the last line drawn
    uint32_t pairs() const { return m_line_pairs; }         // groups that met in it, COLLISION's bits
    uint32_t crc() const;                       // CRC-32 of the picture: R, G, B of every dot

    const std::vector<Sprite>& table() const { return m_table; }
    std::vector<int> find(int line) const;      // the sprites kept for a line, by table index
    uint32_t palette(int n) const { return m_palette[n & 1023]; }
    // The line table's shift for a line being drawn or found, as it was when its search began
    int shift(int line) const { return m_shift[line & 1]; }
    const std::unordered_map<uint32_t, std::vector<uint8_t> >& pages() const { return m_mem; }
    static const uint32_t PAGE = 4096;

private:
    Texel texel(const Sprite& s, int u, int v);
    bool dot(const Sprite& s, int dx, int dy, Filtered& f, bool& solid);
    bool bad(uint32_t adr) const;
    void load(int limit);
    void draw(int line);
    int left(const Sprite& s, int line) const { return s.x() + (s.w[W_BOX] & WAVE ? shift(line) : 0); }
    std::vector<int> find(int line, bool& over) const;

    Params m_par;
    std::unordered_map<uint32_t, std::vector<uint8_t> > m_mem;
    std::vector<std::pair<uint32_t, uint32_t> > m_bad;      // first and last 32-byte line
    uint32_t m_palette[1024], m_wave[1024];
    // registers
    uint32_t m_status, m_enable, m_ctrl, m_list, m_screen, m_backdrop, m_line_irq, m_win[8];
    uint32_t m_pal_adr, m_wave_adr, m_frame, m_collision, m_stat_list, m_stat_lost;
    // taken over at the start of vertical blank
    bool m_on, m_double;
    int m_width, m_height;
    // the frame under way
    uint32_t m_pairs, m_line_pairs;
    int m_most, m_over, m_late;
    std::vector<Sprite> m_table;
    std::vector<Dot> m_drawn;
    uint32_t m_drawn_backdrop;
    int m_shift[2];                             // of the last even and the last odd line searched for
    bool m_back_on = true;
    std::map<int, std::pair<int, int> > m_cuts;
    std::vector<uint32_t> m_shown, m_picture, m_back;       // m_back: PRI in 26:24, colour below
};

}  // namespace sprite_engine
#endif
