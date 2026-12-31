// Copyright (c) 2026 It's All Digital to Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// What the program on the SH-2 has to do with the triangles that the geometry unit hands back: cut them at the nearest depth and far out
// at the sides, and write what is left as corners on the screen. In whole numbers, as it would be there. Not part of the hardware.
//---------------------------------------------------------------------------------------
#include "triangle_engine_geometry.h"
#include <algorithm>

namespace triangle_engine {
namespace {
struct Point { s64 v[3]; int a[5]; };                       // As the camera sees it; u, v, red, green, blue
s64 inside(const Lens &l, const Point &p, int side)         // Not below 0: inside. The sides are at 4 across for 1 of depth
{
    return side == 0 ? p.v[2] - l.near_ : 4 * p.v[2] + (side & 1 ? 1 : -1) * p.v[side < 3 ? 0 : 1];
}
}

int cut_by_program(Geometry &g, u32 &spare, int &full)
{
    int wrote = 0; const Lens l = g.lens(); const auto list = std::move(g.cuts); g.cuts.clear();
    for (const Geometry::Cut &c : list) {
        std::vector<Point> p;
        for (u32 n : {c.a & 2047, c.a >> 11 & 2047, c.b & 2047}) {
            const View v = g.view(n); const u32 uv = g.word(n, 2), k = g.word(n, 3);
            p.push_back({{v.x, v.y, v.z}, {int(uv >> 16), int(uv & 0xFFFF), int(k >> 16 & 255), int(k >> 8 & 255), int(k & 255)}});
        }
        for (int side = 0; side < 5 && p.size() > 2; side++) {
            std::vector<Point> o;
            for (size_t i = 0; i < p.size(); i++) {
                const Point *a = &p[i], *b = &p[(i + 1) % p.size()]; const bool in = inside(l, *a, side) >= 0;
                if (in) o.push_back(*a);
                if (in == (inside(l, *b, side) >= 0)) continue;
                if (!in) std::swap(a, b);                   // Always from the inside, so that two triangles with a common edge cut it at the same place
                const s64 e = inside(l, *a, side), f = (e << 16) / (e - inside(l, *b, side)); Point m;
                for (int k = 0; k < 3; k++) m.v[k] = a->v[k] + (((b->v[k] - a->v[k]) * f) >> 16);
                for (int k = 0; k < 5; k++) m.a[k] = a->a[k] + int(((b->a[k] - a->a[k]) * f) >> 16);
                if (side == 0) m.v[2] = l.near_;
                o.push_back(m);
            }
            p = o;
        }
        if (p.size() < 3) continue;
        if (spare + p.size() > size_t(CORNERS)) { full++; continue; }
        for (size_t i = 0; i < p.size(); i++) {
            const Place q = project(l, {p[i].v[0], p[i].v[1], p[i].v[2]}); const int *a = p[i].a; const u32 at = 0x8000 | (spare + u32(i)) << 4;
            g.write(at, u32(q.x) << 16 | (u32(q.y) & 0xFFFF)); g.write(at + 4, u32(q.w) << 16);
            g.write(at + 8, u32(a[0]) << 16 | u32(a[1])); g.write(at + 12, u32(a[2]) << 16 | u32(a[3]) << 8 | u32(a[4]));
        }
        for (size_t i = 1; i + 1 < p.size(); i++, wrote++) { g.write(0x30, (c.a & 0xFFC00000) | (spare + u32(i)) << 11 | spare); g.write(0x34, (c.b & ~2047u) | (spare + u32(i) + 1)); }
        spare += u32(p.size());
    }
    return wrote;
}
}
