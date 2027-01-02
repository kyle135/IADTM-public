// Copyright (c) 2026 It's All Digital to Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// See triangle_engine_model.h
//---------------------------------------------------------------------------------------
#include "triangle_engine_model.h"
#include <algorithm>
#include <deque>

namespace triangle_engine {

// The low n bits of a, as a signed number
static s64 cut(__int128 a, int n) { return s64(uint64_t(a) << (64 - n)) >> (64 - n); }
static s64 floor_div(s64 a, s64 b) { s64 q = a / b; return q * b > a ? q - 1 : q; }

s64 Plane::operator()(int x, int y) const { return cut(__int128(at) + __int128(dx) * x + __int128(dy) * y, n); }

static Plane plane(const Kept &s, s64 a0, s64 a1, s64 a2, int n, int point)
{
    const Corner &p = s.c[0], &q = s.c[1], &r = s.c[2]; Plane o; o.n = n;
    __int128 one = __int128(1) << (point + 4);              // The bits after the point, and the 16ths of a dot
    s64 dx = cut((__int128(a1 - a0) * (r.y - p.y) - __int128(a2 - a0) * (q.y - p.y)) * one / s.area, n + 4);      // Four bits more until "at" is done
    s64 dy = cut((__int128(a2 - a0) * (q.x - p.x) - __int128(a1 - a0) * (r.x - p.x)) * one / s.area, n + 4);
    o.at = cut((__int128(a0) << point) + (cut(__int128(dx) * (8 - p.x) + __int128(dy) * (8 - p.y), n + 4) >> 4), n);
    o.dx = cut(dx, n); o.dy = cut(dy, n);
    return o;
}

bool setup(Kept &s, Flags f, Texture t, const Corner &p, const Corner &q, const Corner &r, bool affine)
{
    s.f = f; s.t = t; s.c[0] = p; s.c[1] = q; s.c[2] = r;
    s.area = s64(q.x - p.x) * (r.y - p.y) - s64(r.x - p.x) * (q.y - p.y);
    if (s.area < 0 && f.both) { std::swap(s.c[1], s.c[2]); s.area = -s.area; }
    if (s.area <= 0) return false;
    s.y0 = std::max(0, std::min({p.y, q.y, r.y}) >> 4);
    s.y1 = std::min(LINES - 1, std::max({p.y, q.y, r.y}) >> 4);
    if (s.y0 > s.y1) return false;
    s.w = plane(s, s.c[0].w, s.c[1].w, s.c[2].w, W_BITS, W_POINT);
    for (int i = 0; i < 3; i++) s.k[i] = plane(s, s.c[0].c[i], s.c[1].c[i], s.c[2].c[i], K_BITS, K_POINT);
    if (f.texture) {                                        // In perspective u * w and v * w are even over the screen, not u and v
        auto a = [&](int i, int32_t Corner::*m) { return affine ? s64(s.c[i].*m) << 12 : s64(s.c[i].*m) * s.c[i].w; };
        s.u = plane(s, a(0, &Corner::u), a(1, &Corner::u), a(2, &Corner::u), T_BITS, T_POINT);
        s.v = plane(s, a(0, &Corner::v), a(1, &Corner::v), a(2, &Corner::v), T_BITS, T_POINT);
    }
    return true;
}

// Those whose middle is inside; on an edge, if it is a left or an upper one
bool span(const Kept &s, int y, int width, int &left, int &right)
{
    left = 0; right = width - 1;
    if (y < s.y0 || y > s.y1) return false;
    for (int i = 0; i < 3; i++) {
        const Corner &p = s.c[i], &q = s.c[(i + 1) % 3];
        s64 ex = p.y - q.y, ey = q.x - p.x;                 // The edge's value grows by these to the right and down
        s64 e = ex * (8 - p.x) + ey * (16 * y + 8 - p.y) - ((ex > 0 || (ex == 0 && ey > 0)) ? 0 : 1);
        if (ex == 0) { if (e < 0) return false; }
        else if (ex > 0) left = int(std::max<s64>(left, std::min<s64>(width, -floor_div(e, 16 * ex))));
        else right = int(std::min<s64>(right, std::max<s64>(-1, floor_div(e, -16 * ex))));
    }
    return left <= right;
}

int Fog::of(s64 w) const
{
    const s64 d = (s64(from) << 4) - w; if (d <= 0) return 0;
    const int f = int(std::min<s64>(most, d * step >> 20)); return f + (f >> 7);
}

std::vector<u32> Painter::line(const std::vector<Kept> &set, int y, int width, u32 back, Count &count, s64 limit, s64 budget)
{
    std::vector<u32> line(width, back & 0xFFFFFF); std::vector<s64> depth(width, 0);
    count = Count(); count.line = ahead ? FLAGS : width;
    struct Written { s64 when; int x; s64 w; }; std::deque<Written> coming; std::vector<s64> known(ahead ? width : 0, 0);      // Depths on their way, and those that the look ahead has
    s64 found = 0;                                          // When the next triangle's edges can begin
    for (const Kept &s : set) {
        int left, right; const Flags &f = s.f; const bool textured = f.texture && texel; const Texture &im = table ? table[s.t.adr & 63] : s.t;
        if (y >= s.y0 && y <= s.y1) found = std::max<s64>(found, &s - set.data()) + EDGES;
        if (!span(s, y, width, left, right)) continue;
        count.line = std::max(count.line, found + FOUND);
        count.clocks += SETUP + right - left + 1; count.triangles++;
        if (budget && count.clocks > budget) break;         // What is left of the list isn't drawn on this line
        s64 steps = 0, row = -1; int walked = -2;           // The dot walked last, and its row of texels, -1: none
        for (int x = left; x <= right; x++, steps++) {
            if (ahead && x % ahead == 0) {                  // A group all of whose dots are hidden takes one clock, but not one that the triangle begins in the middle of. What is still on its way isn't known yet, and only costs time
                while (!coming.empty() && coming.front().when <= count.line + steps) { known[coming.front().x] = coming.front().w; coming.pop_front(); }
                const int end = std::min(right, x + ahead - 1); bool all = true;
                for (int i = x; i <= end; i++) all = all && std::max<s64>(0, s.w(i, y)) >> (W_POINT - 4) <= known[i];
                if (all && limit < 0) { count.dots += end - x + 1; count.passed += end - x + 1; x = end; continue; }
            }
            if (count.dots == limit) return line;
            count.dots++;
            const bool second = pace.dots == 2 && (x & 1) && walked == x - 1; const s64 before = row; walked = x; row = -1; if (second) steps--;        // It goes with the one before
            s64 w = std::max<s64>(0, s.w(x, y)) >> (W_POINT - 4); int c[3], t[3] = {128, 128, 128};      // 4 bits after the point, 20 in all
            if (w <= depth[x]) continue;
            if (textured) {
                s64 d = affine ? 1 << 16 : std::max<s64>(1, w);
                s64 u = std::min<s64>(65535, std::max<s64>(0, s.u(x, y)) / d) >> 4, v = std::min<s64>(65535, std::max<s64>(0, s.v(x, y)) / d) >> 4;
                u32 place = im.adr + u32((v & ((1 << im.lh) - 1)) << im.lw) + u32(u & ((1 << im.lw) - 1)); uint8_t e = texel(place);
                row = place / 64; if (second && pace.one_row && before >= 0 && before != row) steps++;
                if (cache[place / 64 % CACHE] != place / 64) { cache[place / 64 % CACHE] = place / 64; count.misses++; }
                if (!e && f.holes) continue;
                for (int i = 0; i < 3; i++) t[i] = palette[e] >> (16 - 8 * i) & 255;
            }
            const int mist = f.through ? 0 : fog.of(w);
            for (int i = 0; i < 3; i++) {
                s64 k = std::max<s64>(0, std::min<s64>(255, s.k[i](x, y) >> K_POINT)); c[i] = int(std::min<s64>(255, textured ? (k * t[i]) >> 7 : k));
                c[i] = (c[i] * (256 - mist) + (f.add ? 0 : int(fog.color >> (16 - 8 * i) & 255) * mist) + 128) >> 8;      // Light only grows weaker in it
                c[i] = std::min(255, (c[i] * (8 - f.clear) + int(line[x] >> (16 - 8 * i) & 255) * (f.add ? 8 : f.clear) + 4) >> 3);
            }
            const bool stays = f.add || f.clear;            // Light and glass leave depth and PRI as they are
            line[x] = (stays ? line[x] & 0x7000000 : u32(f.pri) << 24) | u32(c[0]) << 16 | u32(c[1]) << 8 | u32(c[2]);
            if (!stays) { depth[x] = w; if (ahead) coming.push_back({count.line + steps + on_way, x, w}); }
        }
        count.line += std::max<s64>(steps, pace.least);
    }
    count.line = std::max<s64>(count.line, found + FOUND); count.line = std::max<s64>(count.line, s64(set.size()));
    return line;
}

// ---- As a program sees it ----
Corner Engine::corner(u32 n) const
{
    const u32 *d = corners[n];
    return {int16_t(d[0] >> 16), int16_t(d[0]), int32_t(d[1] >> 16), {int32_t(d[3] >> 16 & 255), int32_t(d[3] >> 8 & 255), int32_t(d[3] & 255)}, int32_t(d[2] >> 16), int32_t(d[2] & 0xFFFF)};
}

void Engine::write(u32 adr, u32 data)
{
    if (adr & 0x8000) { corners[adr >> 4 & 2047][adr >> 2 & 3] = data; return; }
    switch (adr) {
    case 0x20: ctrl = data; break;
    case 0x30: tri_a = data; break;
    case 0x34: {
        Kept s; Flags f = {bool(tri_a >> 31), bool(tri_a >> 30 & 1), bool(tri_a >> 29 & 1), bool(tri_a >> 28 & 1), int(tri_a >> 25 & 7), int(tri_a >> 22 & 7), bool(data >> 22 & 1)};
        handed++;
        if (!setup(s, f, {data >> 16 & 63, 0, 0}, corner(tri_a & 2047), corner(tri_a >> 11 & 2047), corner(data & 2047))) break;
        if (int(sets[1 - front].size()) == TRIANGLES) over++; else sets[1 - front].push_back(s);
        break;
    }
    case 0x94: fog.color = data & 0xFFFFFF; fog.most = int(data >> 24); break;
    case 0x98: fog.from = int(data & 0xFFFF); break;
    case 0x9C: fog.step = int(data & 0xFFFF); break;
    case 0x40: tex_num = data & 63; break;
    case 0x44: table[tex_num] = {data & ~63u, int(data >> 3 & 7) + 3, int(data & 7) + 3}; tex_num = (tex_num + 1) & 63; break;
    case 0x48: pal_adr = data & 255; break;
    case 0x4C: painter.palette[pal_adr] = data & 0xFFFFFF; pal_adr = (pal_adr + 1) & 255; break;
    case 0x50: back_adr = data & 511; break;
    case 0x54: back[back_adr] = data & 0xFFFFFF; back_adr = (back_adr + 1) & 511; break;
    }
}

void Engine::frame_go(bool ready)
{
    enabled = ctrl & 1; doubled = ctrl >> 1 & 1;
    if (ready) { painter.fog = fog; front = 1 - front; sets[1 - front].clear(); handed = over = 0; }
}

std::vector<u32> Engine::line(int y, s64 limit)
{
    static const std::vector<Kept> none;
    return painter.line(enabled ? sets[front] : none, y, width(), back[y], count, limit);
}
}
