// Copyright (c) 2026 It's All Digital to Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// First model of the triangle engine: lists in, pictures of 320 x 240 out, one line at a time.
//
//   triangle_engine_model <lists> <pictures> [affine]
//
// It is for judging the look and counting clocks (units/consoles/greek/doc/GREEK_3D_PLAN.md, step 1). What it does is what
// the hardware is to do: whole numbers only, a depth buffer of one line, triangles in the order of the list.
// The widths of its numbers are those of the specification, doc/TRIANGLE_ENGINE_SPEC.md: what does not fit is cut off, as there.
// The format of its lists is its own; the hardware's corners and triangles are packed closer.
//
// A list, in 32-bit words: "TRI3", corners, triangles, bytes of textures; 256 palette colours; the backdrop's colour for each
// line; each corner {x, y, w, r, g, b, u, v}; each triangle {corner 0, 1, 2, flags, texture's place, {log2 h, log2 w}};
// the textures, 8 bits a texel. x and y are in 1/16 of a dot, w is 65535 * nearest / depth, colours are 0 to 255
// (128 leaves a texture as it is), u and v are in 1/16 of a texel. Flags: 0 texture, 1 added as light, 2 seen from both
// sides, 3 in front of the sprites, 4 texel 0 is a hole.
// A picture: 320 x 240 words of {priority 24, colour 23:0}. "affine" bends textures as a PS1 does.
//---------------------------------------------------------------------------------------
#include <algorithm>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <vector>
using s64 = int64_t;
using u32 = uint32_t;

constexpr int W = 320, H = 240, LINE = 6400, SETUP = 12;    // Clocks a line, and what a triangle costs on it besides its dots
constexpr size_t CORNERS = 2048, TRIANGLES = 1024;          // The most of a picture
constexpr int CACHE = 128, MISS = 40;                       // Texture cache: rows of 64 texels, and clocks to fetch one (an estimate)
constexpr int W_BITS = 35, W_POINT = 18, K_BITS = 21, K_POINT = 12, T_BITS = 37, T_POINT = 4;   // Of w, a colour, u * w: all, and after the point
enum { TEXTURE = 1, ADD = 2, BOTH = 4, FRONT = 8, HOLES = 16 };
struct Corner { int32_t x, y, w, c[3], u, v; };
struct Triangle { u32 p[3], flags, tex, size; };

// The low n bits of a, as a signed number
static s64 cut(__int128 a, int n) { return s64(uint64_t(a) << (64 - n)) >> (64 - n); }

// A quantity over the screen: its value at the middle of dot (0, 0) and its steps, of n bits each. The value outside the
// triangle may not fit; inside it does, and so it is right there whatever was cut off on the way
struct Plane {
    s64 at, dx, dy; int n;
    s64 operator()(int x, int y) const { return cut(__int128(at) + __int128(dx) * x + __int128(dy) * y, n); }
};
struct Set { const Triangle *t; s64 area; const Corner *c[3]; Plane w, k[3], u, v; int y0, y1; };

static s64 floor_div(s64 a, s64 b) { s64 q = a / b; return q * b > a ? q - 1 : q; }

static Plane plane(const Set &s, s64 a0, s64 a1, s64 a2, int n, int point)
{
    const Corner &p = *s.c[0], &q = *s.c[1], &r = *s.c[2]; Plane o; o.n = n;
    __int128 one = __int128(1) << (point + 4);              // The bits after the point, and the 16ths of a dot
    s64 dx = cut((__int128(a1 - a0) * (r.y - p.y) - __int128(a2 - a0) * (q.y - p.y)) * one / s.area, n + 4);      // Four bits more until "at" is done
    s64 dy = cut((__int128(a2 - a0) * (q.x - p.x) - __int128(a1 - a0) * (r.x - p.x)) * one / s.area, n + 4);
    o.at = cut((__int128(a0) << point) + (cut(__int128(dx) * (8 - p.x) + __int128(dy) * (8 - p.y), n + 4) >> 4), n);
    o.dx = cut(dx, n); o.dy = cut(dy, n);
    return o;
}

static bool setup(Set &s, const Triangle &t, const std::vector<Corner> &corners)
{
    s.t = &t;
    for (int i = 0; i < 3; i++) s.c[i] = &corners[t.p[i]];
    s.area = s64(s.c[1]->x - s.c[0]->x) * (s.c[2]->y - s.c[0]->y) - s64(s.c[2]->x - s.c[0]->x) * (s.c[1]->y - s.c[0]->y);
    if (s.area < 0 && (t.flags & BOTH)) { std::swap(s.c[1], s.c[2]); s.area = -s.area; }
    if (s.area <= 0) return false;
    s.y0 = std::max(0, std::min({s.c[0]->y, s.c[1]->y, s.c[2]->y}) >> 4);
    s.y1 = std::min(H - 1, std::max({s.c[0]->y, s.c[1]->y, s.c[2]->y}) >> 4);
    if (s.y0 > s.y1) return false;
    s.w = plane(s, s.c[0]->w, s.c[1]->w, s.c[2]->w, W_BITS, W_POINT);
    for (int i = 0; i < 3; i++) s.k[i] = plane(s, s.c[0]->c[i], s.c[1]->c[i], s.c[2]->c[i], K_BITS, K_POINT);
    return true;
}

// The dots of a triangle on line y: those whose middle is inside; on an edge, if it is a left or an upper one
static bool span(const Set &s, int y, int &left, int &right)
{
    left = 0; right = W - 1;
    for (int i = 0; i < 3; i++) {
        const Corner &p = *s.c[i], &q = *s.c[(i + 1) % 3];
        s64 ex = p.y - q.y, ey = q.x - p.x;                 // The edge's value grows by these to the right and down
        s64 e = ex * (8 - p.x) + ey * (16 * y + 8 - p.y) - ((ex > 0 || (ex == 0 && ey > 0)) ? 0 : 1);
        if (ex == 0) { if (e < 0) return false; }
        else if (ex > 0) left = int(std::max<s64>(left, -floor_div(e, 16 * ex)));
        else right = int(std::min<s64>(right, floor_div(e, -16 * ex)));
    }
    return left <= right;
}

int main(int argc, char **argv)
{
    if (argc < 3) { fprintf(stderr, "triangle_engine_model <lists> <pictures> [affine]\n"); return 1; }
    bool affine = argc > 3 && !strcmp(argv[3], "affine");
    FILE *in = fopen(argv[1], "rb"), *out = fopen(argv[2], "wb");
    if (!in || !out) { perror("file"); return 1; }
    u32 head[4]; int picture = 0, late = 0; s64 most = 0, dots_most = 0, wait_most = 0, miss_most = 0; size_t tris_most = 0, corners_most = 0, on_line = 0;
    while (fread(head, 4, 4, in) == 4) {
        if (head[0] != 0x33495254) { fprintf(stderr, "not a list\n"); return 1; }
        std::vector<u32> pal(256), back(H); std::vector<Corner> corners(head[1]); std::vector<Triangle> tris(head[2]); std::vector<uint8_t> tex(head[3]);
        if (fread(pal.data(), 4, 256, in) != 256 || fread(back.data(), 4, H, in) != size_t(H) || fread(corners.data(), sizeof(Corner), head[1], in) != head[1] ||
            fread(tris.data(), sizeof(Triangle), head[2], in) != head[2] || fread(tex.data(), 1, head[3], in) != head[3]) { fprintf(stderr, "a list ends early\n"); return 1; }
        for (const Corner &c : corners) if (c.x != int16_t(c.x) || c.y != int16_t(c.y) || c.w != uint16_t(c.w) || c.u != uint16_t(c.u) || c.v != uint16_t(c.v)) { fprintf(stderr, "a corner is out of range\n"); return 1; }
        std::vector<Set> sets; std::vector<s64> cache(CACHE, -1); s64 misses_all = 0;
        for (const Triangle &t : tris) {
            Set s;
            if (t.p[0] >= head[1] || t.p[1] >= head[1] || t.p[2] >= head[1]) { fprintf(stderr, "no such corner\n"); return 1; }
            if (!setup(s, t, corners)) continue;
            if (t.flags & TEXTURE) {                        // In perspective u * w and v * w are even over the screen, not u and v
                auto a = [&](int i, int32_t Corner::*m) { return affine ? s64(s.c[i]->*m) << 12 : s64(s.c[i]->*m) * s.c[i]->w; };
                s.u = plane(s, a(0, &Corner::u), a(1, &Corner::u), a(2, &Corner::u), T_BITS, T_POINT); s.v = plane(s, a(0, &Corner::v), a(1, &Corner::v), a(2, &Corner::v), T_BITS, T_POINT);
            }
            sets.push_back(s);
        }
        if (corners.size() > CORNERS || sets.size() > TRIANGLES) { fprintf(stderr, "too many corners or triangles\n"); return 1; }
        tris_most = std::max(tris_most, sets.size()); corners_most = std::max(corners_most, corners.size()); s64 dots = 0;
        for (int y = 0; y < H; y++) {
            u32 line[W]; s64 depth[W] = {0}; s64 clocks = 0, misses = 0; size_t n = 0;
            for (u32 &d : line) d = back[y];
            for (const Set &s : sets) {
                int left, right; u32 f = s.t->flags;
                if (y < s.y0 || y > s.y1 || !span(s, y, left, right)) continue;
                clocks += SETUP + right - left + 1; n++; dots += right - left + 1;
                if (clocks > LINE) { late++; break; }       // What is left of the list isn't drawn on this line
                for (int x = left; x <= right; x++) {
                    s64 w = std::max<s64>(0, s.w(x, y)) >> (W_POINT - 4); int c[3], texel[3] = {128, 128, 128};      // 4 bits after the point, 20 in all
                    if (w <= depth[x]) continue;
                    if (f & TEXTURE) {
                        int lw = s.t->size & 15, lh = s.t->size >> 4 & 15; s64 d = affine ? 1 << 16 : std::max<s64>(1, w);
                        s64 u = std::min<s64>(65535, std::max<s64>(0, s.u(x, y)) / d) >> 4, v = std::min<s64>(65535, std::max<s64>(0, s.v(x, y)) / d) >> 4;
                        s64 place = s.t->tex + ((v & ((1 << lh) - 1)) << lw) + (u & ((1 << lw) - 1)); uint8_t e = tex[place];
                        if (cache[place / 64 % CACHE] != place / 64) { cache[place / 64 % CACHE] = place / 64; misses++; }
                        if (!e && (f & HOLES)) continue;
                        for (int i = 0; i < 3; i++) texel[i] = pal[e] >> (16 - 8 * i) & 255;
                    }
                    for (int i = 0; i < 3; i++) {
                        s64 k = std::clamp<s64>(s.k[i](x, y) >> K_POINT, 0, 255); c[i] = int(std::min<s64>(255, f & TEXTURE ? (k * texel[i]) >> 7 : k));
                        if (f & ADD) c[i] = std::min(255, c[i] + int(line[x] >> (16 - 8 * i) & 255));
                    }
                    line[x] = (f & ADD ? line[x] & 0xFF000000 : u32(f & FRONT ? 1 : 0) << 24) | u32(c[0]) << 16 | u32(c[1]) << 8 | u32(c[2]);
                    if (!(f & ADD)) depth[x] = w;
                }
            }
            most = std::max(most, clocks); wait_most = std::max(wait_most, clocks + MISS * misses); misses_all += misses; on_line = std::max(on_line, n);
            fwrite(line, 4, W, out);
        }
        dots_most = std::max(dots_most, dots); miss_most = std::max(miss_most, misses_all); picture++;
    }
    printf("%d pictures; at most %zu corners, %zu triangles that face us, %zu on a line; busiest line %lld of %d clocks, %d lines late; at most %.1f layers of dots; with textures to wait for %lld clocks, %.1f MB/s\n", picture, corners_most, tris_most, on_line, (long long)most, LINE, late, double(dots_most) / (W * H), (long long)wait_most, miss_most * 64 * 59.52 / 1e6);
    return fclose(out) != 0;
}
