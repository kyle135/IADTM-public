// Copyright (c) 2026 It's All Digital to Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// Cases for the geometry unit's model: by hand from the specification's words, and random ones against the same sums in floating point.
//---------------------------------------------------------------------------------------
#include "triangle_engine_geometry.h"
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <random>

namespace triangle_engine {
static int done, bad;
static void is(s64 got, s64 want, const char *what) { done++; if (got != want && bad++ < 20) printf("case: %s: got %lld, want %lld\n", what, (long long)got, (long long)want); }
static void space(Geometry &g, u32 n, int x, int y, int z) { g.write(0x4000 | n << 3, u32(x) << 16 | (u32(y) & 0xFFFF)); g.write(0x4004 | n << 3, u32(z) << 16); }
static void matrix(Geometry &g, u32 k, const Matrix &m)
{
    const u32 at = 0x1000 | k << 5; auto two = [](int a, int b) { return u32(a) << 16 | (u32(b) & 0xFFFF); }; const auto &r = m.m;
    g.write(at, two(r[0][0], r[0][1])); g.write(at + 4, two(r[0][2], r[1][0])); g.write(at + 8, two(r[1][1], r[1][2])); g.write(at + 12, two(r[2][0], r[2][1])); g.write(at + 16, two(r[2][2], 0));
    for (int i = 0; i < 3; i++) g.write(at + 20 + 4 * u32(i), u32(m.t[i]));
}
static const Matrix ONE = {{{16384, 0, 0}, {0, 16384, 0}, {0, 0, 16384}}, {0, 0, 0}};
static void begin(Geometry &g) { g.write(0x20, 3); g.write(0x70, 4160u << 16 | 4160); g.write(0x74, 2560u << 16 | 1920); g.write(0x78, 128 << 8 >> 1); matrix(g, 0, ONE); }     // 260 dots, middle 160, 120, nearest 64 units

int geometry_cases(int &checks)
{
    done = bad = 0;
    {   // By hand: 256 units a metre; at 2 m, 1 m to the right is 130 dots; W is 65536 x .25 / 2 less one, since one over a power of two is kept to 17 bits
        Geometry g; begin(g); space(g, 5, 256, 0, 512); space(g, 6, 0, 256, 512); space(g, 7, 0, 0, 64); g.write(0x7C, 7 << 11 | 5);
        is(g.word(5, 0), (160 + 130) * 16 << 16 | 120 * 16, "right"); is(g.word(5, 1), 8191u << 16, "w"); is(g.word(6, 0), 160 * 16 << 16 | u32((120 - 130) * 16 & 0xFFFF), "up"); is(g.word(7, 1), 65535u << 16, "nearest"); is(g.flags(7), 0, "nearest");
        is(g.flags(6), ABOVE, "above"); is(g.stat.corners, 3, "corners");
        Matrix m = ONE; m.t[0] = 256 * 256; m.t[2] = 512 * 256; matrix(g, 31, m); space(g, 2047, 0, 0, 0); g.write(0x7C, 31u << 27 | 2047 << 11 | 2047); is(g.word(2047, 0), 290 * 16 << 16 | 1920, "moved, the last matrix and corner");
        Matrix r = {{{0, 0, 16384}, {0, 16384, 0}, {-16384, 0, 0}}, {0, 0, 0}}; matrix(g, 3, r); space(g, 9, -512, 0, 256); g.write(0x7C, 3u << 27 | 9 << 11 | 9); is(g.word(9, 0), 290 * 16 << 16 | 1920, "turned");
    }
    {   // What is outside, at its very edges: X = 0 is in, X = 320 is out; and behind the viewer
        Lens l = {4096, 4096, 2560, 1920, 256, 320, 240}; auto f = [&](s64 x, s64 y, s64 z) { return project(l, {x, y, z}).flags; };
        is(f(-640, 0, 1024), 0, "left edge"); is(f(-641, 0, 1024), LEFT, "left"); is(f(639, 0, 1024), 0, "right"); is(f(640, 0, 1024), RIGHT, "right edge"); is(f(0, 480, 1024), 0, "upper edge"); is(f(0, 481, 1024), ABOVE, "above"); is(f(0, -480, 1024), BELOW, "lower edge"); is(f(0, -479, 1024), 0, "below");
        is(f(0, 0, 255), NEAR_ | CUT, "near"); is(f(0, 0, 256), 0, "nearest"); is(f(0, 0, 0) & (NEAR_ | CUT), NEAR_ | CUT, "at the eye"); is(f(8192, 0, 1024), RIGHT | CUT, "8 across"); is(f(7000, 0, 1024) & CUT, 0, "just within");
        l.fx = 8192; is(f(7000, 0, 1024) & CUT, CUT, "too far for 16 bits");
        // At the nearest depth itself W is the most there is, and it fits into 16 bits by itself: the hardware has no limit there
        s64 most = 0; for (int n = 1; n < 65536; n++) { Lens k = l; k.near_ = n; const View v = {0, 0, n}; most = std::max<s64>(most, project(k, v, false).w); } is(most, 65535, "W at the nearest depth");
        l.fx = l.fy = 1600; is(f(8191, 0, 1024) & CUT, 0, "a small lens"); is(f(8192, 0, 1024) & CUT, CUT, "8 across, a small lens"); is(f(0, -8191, 1024) & CUT, 0, "down"); is(f(0, -8192, 1024) & CUT, CUT, "8 down, a small lens");
    }
    {   // The gate: outside, cut, through; the list's end; and a corner by its place on the screen is never held back
        Geometry g; begin(g); space(g, 0, -100, 100, 512); space(g, 1, 100, 100, 512); space(g, 2, 100, -100, 512); space(g, 3, 100, -100, -512); for (int i = 4; i < 7; i++) space(g, u32(i), 9000 + i * i, i, 1024 - 1000 * (i == 6));
        g.write(0x7C, 6 << 11); auto tri = [&](u32 a, u32 b, u32 c) { g.write(0x30, b << 11 | a); g.write(0x34, c); };
        tri(0, 1, 2); is(g.engine.handed, 1, "through"); tri(0, 1, 3); is(s64(g.cuts.size()), 1, "cut"); tri(4, 5, 6); is(g.stat.outside, 1, "outside though one is to be cut"); is(g.engine.handed, 1, "held back");
        for (int i = 0; i < 70; i++) tri(0, 1, 3);
        is(g.stat.cut, 64, "list"); is(g.stat.lost, 7, "list full"); g.write(0x8000 | 3 << 4, 0); tri(0, 1, 3); is(g.engine.handed, 2, "by its place");
        {   // All three have no place on the screen, and yet it fills it
            Geometry h; begin(h); space(h, 0, -9000, -9000, 512); space(h, 1, 0, 20000, 512); space(h, 2, 9000, -9000, 512); h.write(0x7C, 2 << 11); is(h.flags(0) & h.flags(1) & h.flags(2), CUT, "all to be cut"); h.write(0x30, 1 << 11); h.write(0x34, 2);
            is(s64(h.cuts.size()), 1, "all to be cut"); is(h.stat.outside, 0, "all to be cut"); u32 at = 3; int none = 0; is(cut_by_program(h, at, none) > 0, 1, "all to be cut"); h.write(0x50, 0); h.frame_go(true); h.engine.line(120, -1); is(h.engine.count.dots >= 320, 1, "fills the line");
        }
        u32 spare = 1000; int full = 0; is(cut_by_program(g, spare, full), 128, "each cut one becomes two"); is(spare, 1000 + 256, "of four corners"); is(g.engine.over + full, 0, "none lost"); is(s64(g.cuts.size()), 0, "all taken");
    }
    {   // Random: within what the widths allow of the same in floating point, and never nearer than it is in order
        std::mt19937 r(1); auto in = [&](int a, int b) { return std::uniform_int_distribution<int>(a, b)(r); }; const Lens l = {4160, 4160, 2560, 1920, 32768, 320, 240}; int seen = 0; double worst = 0, worst_w = 0;
        for (int i = 0; i < 200000; i++) {
            const double a = in(0, 62831) / 1e4, b = in(-15000, 15000) / 1e4; const double R[3][3] = {{cos(a), 0, -sin(a)}, {-sin(b) * sin(a), cos(b), -sin(b) * cos(a)}, {cos(b) * sin(a), sin(b), cos(b) * cos(a)}}; Matrix m;
            for (int j = 0; j < 3; j++) { for (int k = 0; k < 3; k++) m.m[j][k] = int(lrint(R[j][k] * 16384)); m.t[j] = in(-(20 << 16), 20 << 16); }
            const int q[3] = {in(-32768, 32767) >> in(0, 6), in(-32768, 32767) >> in(0, 6), in(-32768, 32767) >> in(0, 6)}; double e[3];
            for (int j = 0; j < 3; j++) { e[j] = m.t[j] / 256.0; for (int k = 0; k < 3; k++) e[j] += m.m[j][k] / 16384.0 * q[k]; }
            const View v = turn(m, q[0], q[1], q[2]); is(std::abs(v.x / 256.0 - e[0]) + std::abs(v.y / 256.0 - e[1]) + std::abs(v.z / 256.0 - e[2]) < 3.01 / 256, 1, "turned");
            const Place p = project(l, v); if (p.flags) continue;
            seen++; const double z = double(v.z), x = 2560 + 4160 * double(v.x) / z, y = 1920 - 4160 * double(v.y) / z; worst = std::max({worst, std::abs(p.x - x), std::abs(p.y - y)}); worst_w = std::max(worst_w, std::abs(p.w - std::max(1.0, std::min(65535.0, 65536.0 * 32768 / z))));
        }
        is(seen > 5000, 1, "enough of them are seen"); is(worst < 1.0, 1, "places on the screen, to 1/16 dot"); is(worst_w < 3.0, 1, "w"); printf("random corners: %d of 200000 on the screen; at most %.2f/16 dot and %.2f of W away from floating point\n", seen, worst, worst_w);
    }
    checks = done; return bad;
}
}
