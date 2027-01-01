// Copyright (c) 2026 It's All Digital to Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// Hand cases for the model: what they expect was worked out from the specification's words, not from the model.
//---------------------------------------------------------------------------------------
#include "triangle_engine_model.h"
#include <cstdio>

namespace triangle_engine {
static int done, bad;
static void is(s64 got, s64 want, const char *what) { done++; if (got != want) { bad++; printf("case: %s: got %lld, want %lld\n", what, (long long)got, (long long)want); } }
static Corner at(double x, double y, int w = 1000, u32 rgb = 0x102030, int u = 0, int v = 0) { return {int32_t(x * 16), int32_t(y * 16), w, {int(rgb >> 16 & 255), int(rgb >> 8 & 255), int(rgb & 255)}, u, v}; }
static const Flags PLAIN = {false, false, false, false, 3};
static bool put(std::vector<Kept> &set, Flags f, Corner a, Corner b, Corner c, Texture t = {}) { Kept s; bool ok = setup(s, f, t, a, b, c); if (ok) set.push_back(s); return ok; }

int cases(int &checks)
{
    done = bad = 0; Painter p; Count n;
    {   // A square of two triangles: its dots once each, left and upper edges in, right and lower ones out
        std::vector<Kept> s; Flags f = PLAIN; f.add = true;                // Added, so a dot drawn twice would show
        put(s, f, at(10.5, 20.5), at(14.5, 20.5), at(10.5, 24.5)); put(s, f, at(14.5, 20.5), at(14.5, 24.5), at(10.5, 24.5));
        for (int y = 18; y < 27; y++) { auto l = p.line(s, y, 320, 0, n); for (int x = 8; x < 17; x++) is(l[x], x >= 10 && x < 14 && y >= 20 && y < 24 ? 0x102030 : 0, "square"); }
    }
    {   // One dot; and one that lies between the middles of dots
        std::vector<Kept> s; is(put(s, PLAIN, at(5.25, 7.25), at(5.9375, 7.25), at(5.25, 7.9375)), 1, "one dot"); auto l = p.line(s, 7, 320, 0, n);
        is(n.dots, 1, "one dot"); is(l[5], 0x3102030, "one dot"); s.clear(); put(s, PLAIN, at(5.5625, 7.0), at(6.4375, 7.0), at(6.0, 7.9375)); p.line(s, 7, 320, 0, n); is(n.dots, 0, "between");
    }
    {   // Turned away: left out, unless both sides are seen. No area: always
        std::vector<Kept> s; Flags f = PLAIN; is(put(s, f, at(0, 0), at(0, 9), at(9, 0)), 0, "away"); f.both = true; is(put(s, f, at(0, 0), at(0, 9), at(9, 0)), 1, "both sides");
        is(put(s, f, at(0, 0), at(4, 4), at(8, 8)), 0, "no area"); is(put(s, f, at(0, -9), at(9, -9), at(0, -1)), 0, "above"); is(put(s, f, at(0, 480), at(9, 480), at(0, 490)), 0, "below");
        is(put(s, f, at(0, 479), at(9, 479), at(0, 490)), 1, "last line");
    }
    {   // Nearer wins, in either order; of equals the first; light needs to be nearer, and leaves depth and PRI
        for (int o = 0; o < 2; o++) {
            std::vector<Kept> s; auto big = [&](int w, u32 c, Flags f = PLAIN) { put(s, f, at(0, 0, w, c), at(99, 0, w, c), at(0, 99, w, c)); };
            if (o) { big(500, 0x111111); big(600, 0x222222); } else { big(600, 0x222222); big(500, 0x111111); }
            is(p.line(s, 5, 320, 0, n)[5], 0x3222222, "nearer"); big(600, 0x333333); is(p.line(s, 5, 320, 0, n)[5], 0x3222222, "equal");
            Flags f = PLAIN; f.add = true; f.pri = 6; big(700, 0x010203, f); is(p.line(s, 5, 320, 0, n)[5], 0x3232425, "light"); big(650, 0xFF0000, f); is(p.line(s, 5, 320, 0, n)[5], 0x3FF2425, "light leaves depth, and ends at 255");
            big(550, 0xFFFFFF, f); is(p.line(s, 5, 320, 0, n)[5], 0x3FF2425, "light behind");
        }
        {   // Glass: 3/8 of what is behind it are seen, rounded; it leaves depth and PRI. Light can be weaker too. What is behind a solid one isn't seen through it
            std::vector<Kept> s; auto big = [&](int w, u32 c, bool add, int clear) { Flags f = PLAIN; f.add = add; f.clear = clear; f.pri = clear ? 6 : 3; put(s, f, at(0, 0, w, c), at(99, 0, w, c), at(0, 99, w, c)); return p.line(s, 5, 320, 0x0000FF, n)[5]; };
            is(big(500, 0x6480C8, false, 3), 0x3F50DD, "glass over the backdrop"); is(big(500, 0x204060, false, 0), 0x3204060, "glass leaves depth");
            is(big(400, 0xFFFFFF, false, 7), 0x3204060, "glass behind"); is(big(600, 0xFFFFFF, false, 7), 0x33C5874, "clear glass"); is(big(550, 0x100000, true, 4), 0x3445874, "half of a light");
            is(big(560, 0xFFFFFF, true, 1), 0x3FFFFFF, "ends at 255");
        }
        std::vector<Kept> s; put(s, PLAIN, at(0, 0, 0), at(99, 0, 0), at(0, 99, 0)); is(p.line(s, 5, 320, 7, n)[5], 7, "w = 0");
    }
    {   // Shade: from 0 to 160 over 160 dots, so at the middle of dot x it is x + 0.5; and down
        std::vector<Kept> s; put(s, PLAIN, at(0, 0, 9, 0), at(160, 0, 9, 0xA00000), at(0, 160, 9, 0x0000A0)); auto l = p.line(s, 20, 320, 0, n);
        for (int x : {0, 1, 50, 138}) is(l[x] & 0xFFFFFF, u32(x) << 16 | 20, "shade");
        is(n.dots, 139, "slanted edge");                                  // x + 0.5 + 20.5 < 160
    }
    {   // The whole range of places, both modes' lines
        std::vector<Kept> s; put(s, PLAIN, at(-2048, -2048), at(2047.9375, -2048), at(0, 2047.9375)); is(s.size(), 1, "huge"); p.line(s, 0, 640, 0, n); is(n.dots, 640, "huge"); p.line(s, 479, 640, 0, n); is(n.dots, 640, "huge");
    }
    {   // A texture of 8 x 8, one texel a dot: it repeats, 0 is a hole, and 128 leaves it as it is
        std::vector<Kept> s; Flags f = PLAIN; f.texture = f.holes = true; for (int i = 0; i < 256; i++) p.palette[i] = u32(i) * 0x010101; p.texel = [](u32 a) { return uint8_t(a - 1000); };
        put(s, f, at(0, 0, 60000, 0x8080FF, 0, 0), at(64, 0, 60000, 0x8080FF, 1024, 0), at(0, 64, 60000, 0x8080FF, 0, 1024), {1000, 3, 3});
        auto l = p.line(s, 10, 320, 0x777777, n); for (int x = 0; x < 16; x++) { u32 e = 16 + x % 8; is(l[x], 0x3000000 | e * 0x010100 | (e * 255 >> 7), "texture"); }
        is(p.line(s, 8, 320, 0x777777, n)[8], 0x777777, "hole");
    }
    {   // In perspective: at half way over the screen from w = 3 to w = 1 a quarter of the texture has gone by
        std::vector<Kept> s; Flags f = PLAIN; f.texture = true; p.texel = [](u32 a) { return uint8_t(a); };
        put(s, f, at(0, 0, 60000, 0x808080, 0), at(200, 0, 20000, 0x808080, 4096), at(0, 200, 60000, 0x808080, 0), {0, 8, 0}); auto l = p.line(s, 0, 320, 0, n); s64 e = l[100] & 255; is(e >= 63 && e <= 66, 1, "perspective");
    }
    {   // Fog, by hand: nowhere before it begins, at most so much of it, none with THROUGH, light grows weaker, glass is fogged before it lets through what is behind
        auto see = [&](int w, bool add, int clear, bool through) { std::vector<Kept> s; Flags f = PLAIN; f.add = add; f.clear = clear; f.through = through; put(s, f, at(0, 0, w), at(99, 0, w), at(0, 99, w)); return p.line(s, 5, 320, 0, n)[5] & 0xFFFFFF; };
        p.fog = {0xFF0080, 1000, 65535, 128}; is(see(1000, false, 0, false), 0x102030, "fog begins"); is(see(65535, false, 0, false), 0x102030, "before the fog"); is(see(1, false, 0, false), 0x881058, "129 of 256");
        is(see(1, false, 0, true), 0x102030, "shines through"); is(see(1, true, 0, false), 0x081018, "light in fog"); is(see(1, false, 4, false), 0x44082C, "glass in fog");
        p.fog.most = 255; is(see(1, false, 0, false), 0xFF0080, "nothing but fog"); p.fog.most = 0; is(see(1, false, 0, false), 0x102030, "at most none"); p.fog = {0xFF0080, 0, 65535, 255}; is(see(1, false, 0, false), 0x102030, "no fog");
        p.fog = {0xFFFFFF, 1000, 4096, 255}; is(p.fog.of(16000 - 255), 0, "one step short"); is(p.fog.of(16000 - 256), 1, "the first step"); is(p.fog.of(0), 62, "at W = 0"); p.fog = {};
    }
    {   // The look ahead: two walls, one behind the other. 200 dots; the second is passed over, 50 groups, once the first one's depth is known
        std::vector<Kept> s; auto wall = [&](int w, u32 c) { put(s, PLAIN, at(0, 0, w, c), at(200, 0, w, c), at(0, 2000, w, c)); }; wall(700, 0x111111); wall(600, 0x222222);
        p.line(s, 0, 320, 0, n); is(n.line, 320 + 400, "as built"); is(n.passed, 0, "as built"); p.ahead = AHEAD; p.on_way = 0;
        p.line(s, 0, 320, 0, n); is(n.passed, 200, "passed over"); is(n.dots, 400, "passed over"); is(n.line, FLAGS + 200 + 50, "passed over");
        p.on_way = ON_WAY; p.line(s, 0, 320, 0, n); is(n.passed, 168, "it runs four times as fast and catches up with what is on its way, where x + 72 = 200 + x / 4"); p.on_way = 5000; p.line(s, 0, 320, 0, n); is(n.passed, 0, "not known yet"); is(n.line, FLAGS + 400, "not known yet");
        s.clear(); wall(600, 0x222222); wall(700, 0x111111); p.on_way = 0; p.line(s, 0, 320, 0, n); is(n.passed, 0, "far ones first: nothing to pass over");
    }
    {   // and it changes no dot, whatever comes in whichever order: solid, light, glass, holes; both modes
        u32 r = 1; auto random = [&](int m) { r = r * 1664525u + 1013904223u; return int((r >> 8) % u32(m)); }; s64 passed = 0, differ = 0, slower = 0; p.texel = [](u32 a) { return uint8_t(a * 37 >> 2 & 3 ? a * 5 : 0); };
        for (int i = 0; i < 400; i++) {
            std::vector<Kept> s; const int width = i % 2 ? 640 : 320;
            for (int k = 0; k < 24; k++) {
                Flags f = PLAIN; f.both = true; f.texture = random(2); f.holes = random(3) == 0; f.add = k > 18 && random(2); f.clear = k > 18 ? random(8) : 0; auto c = [&] { return at(random(800) - 80, random(160) - 40, 1 + random(65000), u32(random(0xFFFFFF)), random(4096), random(4096)); };
                put(s, f, c(), c(), c(), {64, 5, 5});
            }
            for (int y = 0; y < 80; y += 7) { p.ahead = 0; auto want = p.line(s, y, width, 0x334455, n); const s64 before = n.line; p.ahead = i % 3 ? AHEAD : 8; p.on_way = i % 5 * 40; auto got = p.line(s, y, width, 0x334455, n); differ += got != want; passed += n.passed; slower += n.line > before; }
        }
        is(differ, 0, "lines that the look ahead changes"); is(slower, 0, "lines that it slows"); is(passed > 100000, 1, "dots passed over"); p.ahead = 0;
    }
    {   // The program's view: two sets, the limit, what is shown before the first one, and off
        Engine e; e.write(0x20, 3); e.write(0x50, 5); e.write(0x54, 0xABCDEF); auto corner = [&](int i, int x, int y) { u32 a = 0x8000 + 16 * i; e.write(a, u32(x * 16) << 16 | u32(y * 16)); e.write(a + 4, 1000 << 16); e.write(a + 12, 0x445566); };
        corner(0, 0, 0); corner(1, 50, 0); corner(2047, 0, 50); e.write(0x30, 5u << 25 | 1 << 11); for (int i = 0; i < 1030; i++) e.write(0x34, 2047);
        is(e.handed, 1030, "handed"); is(e.over, 6, "over"); is(e.back_set().size(), 1024, "kept"); e.frame_go(false); is(e.line(5, -1)[3], 0xABCDEF, "nothing yet"); e.frame_go(true); is(e.line(5, -1)[3], 0x5445566, "shown"); is(e.line(5, 3)[3], 0xABCDEF, "stopped"); is(e.line(5, 4)[3], 0x5445566, "stopped");
        e.write(0x20, 0); e.frame_go(false); is(e.line(5, -1)[3], 0xABCDEF, "off"); is(e.line(5, -1).size(), 640, "off");
    }
    checks = done; return bad;
}
}
