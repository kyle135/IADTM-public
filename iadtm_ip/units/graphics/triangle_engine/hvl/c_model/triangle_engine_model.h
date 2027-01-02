// Copyright (c) 2026 It's All Digital to Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// The triangle engine's reference model: the rules of doc/TRIANGLE_ENGINE_SPEC.md, sections 3 to 6, in whole numbers of the
// widths given there. What does not fit is cut off, as there. It knows no clocks; it counts those that the budget allows.
//---------------------------------------------------------------------------------------
#pragma once
#include <cstddef>
#include <cstdint>
#include <functional>
#include <vector>

namespace triangle_engine {
using s64 = int64_t;
using u32 = uint32_t;

constexpr int LINES = 480;                                  // Of the larger mode: setup leaves out what is above or below these
constexpr int CORNERS = 2048, TRIANGLES = 1024;             // The most of a picture
constexpr int SETUP = 12;                                   // What a triangle may cost on a line besides its dots, in clocks
constexpr int LEAST = 6;                                    // A triangle with a texture takes its dots, and at least so many clocks (11 before doc/TWO_DOTS_SPEC.md's P1)
constexpr int EDGES = 3, FOUND = 32;                        // The set is gone through a triangle a clock, those on the line's height take EDGES more, and FOUND later their dots can begin
constexpr int AHEAD = 4, FLAGS = 40, ON_WAY = 72;           // doc/HIDDEN_DOTS_SPEC.md: dots looked at at once, clocks to clear a line's flags, and from a dot being walked to its depth being seen
constexpr int CACHE = 128, MISS = 40;                       // Texture cache: rows of 64 texels, and clocks to fetch one (an estimate)
constexpr int W_BITS = 35, W_POINT = 18, K_BITS = 21, K_POINT = 12, T_BITS = 37, T_POINT = 4;   // Of w, a colour, u * w: all, and after the point

struct Corner { int32_t x, y, w, c[3], u, v; };             // x, y in 1/16 dot, u, v in 1/16 texel, c red first
struct Texture { u32 adr; int lw, lh; };                    // Where, and the logarithms of its size
struct Flags { bool texture, add, both, holes; int pri; int clear = 0; bool through = false; };     // clear: eighths of what is behind that are seen; through: fog doesn't cover it

// A quantity over the screen: its value at the middle of dot (0, 0) and its steps, of n bits each. The value outside the
// triangle may not fit; inside it does, and so it is right there whatever was cut off on the way
struct Plane {
    s64 at, dx, dy; int n;
    s64 operator()(int x, int y) const;
};
struct Kept { Flags f; Texture t; s64 area; Corner c[3]; Plane w, k[3], u, v; int y0, y1; };

// Section 4: false when the triangle is left out. With affine u and v are even over the screen, as on a PS1
bool setup(Kept &s, Flags f, Texture t, const Corner &p, const Corner &q, const Corner &r, bool affine = false);
// Section 5: the dots of a triangle on line y, from left to right
bool span(const Kept &s, int y, int width, int &left, int &right);

// What a line took. line: with its wiping and all, but for waiting for texels; passed: hidden dots that were passed over, several in a clock
struct Count { s64 clocks = 0, dots = 0, triangles = 0, misses = 0, line = 0, passed = 0; };

// doc/FOG_SPEC.md. It begins where W falls below from, 0: nowhere; grows by step / 65536 of 256 for each 1 of W; and stays at most at most of 255
struct Fog {
    u32 color = 0; int from = 0, step = 0, most = 255;
    int of(s64 w) const;                                    // How much of a dot is fog, 0 to 256, from its 20 bits of W
};

// Section 6. Each word is {PRI 26:24, RGB 23:0}. Drawing stops after so many dots if limit isn't negative, hidden ones
// counted, or when a triangle would begin that no longer fits into so many clocks if budget isn't 0
struct Painter {
    std::function<uint8_t(u32)> texel;                      // Texture memory; without it nothing has a texture
    const Texture *table = nullptr;                         // If it is there, a triangle's Texture::adr is a number in it
    u32 palette[256] = {};
    std::vector<s64> cache = std::vector<s64>(CACHE, -1);
    bool affine = false;
    Fog fog;
    int ahead = 0, on_way = ON_WAY;                         // So many dots are looked at ahead, 0: as the RTL is today. It changes no dot, only Count
    // doc/TWO_DOTS_SPEC.md, a proposal: dots of columns 2n and 2n + 1 are walked in one clock if they are of one triangle. Changes no dot, only Count
    struct Pace { int dots = 1, least = LEAST; bool one_row = false; } pace;      // one_row: not if their texels are in two rows of 64
    std::vector<u32> line(const std::vector<Kept> &set, int y, int width, u32 back, Count &count, s64 limit = -1, s64 budget = 0);
};

// The engine as a program sees it, for whole-word writes to the registers of section 7
class Engine {
public:
    void write(u32 adr, u32 data);
    void frame_go(bool ready);                              // ready: a set is to be shown from here on
    int width() const { return doubled ? 320 : 640; }
    int height() const { return doubled ? 240 : 480; }
    bool on() const { return enabled; }
    std::vector<u32> line(int y, s64 limit);
    const std::vector<Kept> &back_set() const { return sets[1 - front]; }
    int handed = 0;                                         // Triangles of the set being written
    int over = 0;                                           // Of those, how many were too many
    Count count;                                            // Of the last line
    Engine() { painter.table = table; }
    void ahead(int n, int way = ON_WAY) { painter.ahead = n; painter.on_way = way; }
    void pace(int dots, int least = LEAST, bool one_row = false) { painter.pace = {dots, least, one_row}; }
    void memory(std::function<uint8_t(u32)> f) { painter.texel = f; }     // What a read of a texel gives
private:
    Corner corner(u32 n) const;
    u32 corners[CORNERS][4] = {}, tri_a = 0, ctrl = 0, back_adr = 0, back[512] = {};
    std::vector<Kept> sets[2]; int front = 0; bool enabled = false, doubled = false;
    Fog fog;                                                // As written; shown with the set that is complete next
    Painter painter; Texture table[64] = {}; u32 tex_num = 0, pal_adr = 0;
};

int cases(int &checks);                                     // The hand cases: how many failed
}
