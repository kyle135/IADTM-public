// Copyright (c) 2026 It's All Digital to Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// See triangle_engine_geometry.h
//---------------------------------------------------------------------------------------
#include "triangle_engine_geometry.h"
#include <algorithm>

namespace triangle_engine {

View turn(const Matrix &m, int x, int y, int z)
{
    s64 v[3];
    for (int i = 0; i < 3; i++) v[i] = int32_t(u32(((s64(m.m[i][0]) * x + s64(m.m[i][1]) * y + s64(m.m[i][2]) * z) >> 6) + m.t[i]));     // What doesn't fit into 32 bits is cut off
    return {v[0], v[1], v[2]};
}

Place project(const Lens &l, const View &v, bool limit)
{
    Place p; const s64 fx = v.x * l.fx, fy = v.y * l.fy;
    // Each is a half of space, so a triangle whose corners are all in the same one can't be seen, wherever they are
    p.flags = (v.z < l.near_ ? NEAR_ : 0) | (fx + l.mx * v.z < 0 ? LEFT : 0) | (fx + (l.mx - 16 * l.width) * v.z >= 0 ? RIGHT : 0)
            | (l.my * v.z - fy < 0 ? ABOVE : 0) | ((l.my - 16 * l.height) * v.z - fy >= 0 ? BELOW : 0);
    if (v.z < l.near_ || std::abs(v.x) >= 8 * v.z || std::abs(v.y) >= 8 * v.z) { p.flags |= CUT; return p; }
    int top = 0; while (v.z >> (top + 1)) top++;            // The highest bit of the depth
    const int s = top - 16; auto norm = [&](s64 a) { return s >= 0 ? a >> s : a << -s; };
    const s64 q = std::min<s64>((1 << 17) - 1, (s64(1) << 33) / norm(v.z));     // One over the depth, 17 bits: the only division
    const s64 rx = (norm(v.x) * q) >> 17, ry = (norm(v.y) * q) >> 17;           // Across and up at depth 1, 16 bits after the point
    const s64 x = l.mx + ((rx * l.fx + 32768) >> 16), y = l.my - ((ry * l.fy + 32768) >> 16);
    if (x != int16_t(x) || y != int16_t(y)) { p.flags |= CUT; return p; }
    p.x = int(x); p.y = int(y); p.w = int(std::max<s64>(1, std::min<s64>(limit ? 65535 : 1 << 30, (l.near_ * q) >> (17 + s))));
    return p;
}

Lens Geometry::lens() const
{
    const bool d = ctrl >> 1 & 1;
    return {int(focal >> 16), int(focal & 0xFFFF), int16_t(mid >> 16), int16_t(mid), int(near_), d ? 320 : 640, d ? 240 : 480};
}

void Geometry::write(u32 adr, u32 data)
{
    stat.words++; if (log) log->push_back({adr, data});
    if (adr & 0x8000) {                                     // A corner by its place on the screen, as before: nothing is known against it
        const u32 n = adr >> 4 & 2047, k = adr >> 2 & 3; if (k < 2) flag[n] = 0;
        shadow[n][k] = data; engine.write(adr, data); return;
    }
    if (adr & 0x4000) {                                     // A corner in space
        int16_t *p = place[adr >> 3 & 2047]; if (adr & 4) p[2] = int16_t(data >> 16); else { p[0] = int16_t(data >> 16); p[1] = int16_t(data); }
        return;
    }
    if (adr >= 0x1000 && adr < 0x1000 + 32 * MATRICES) {
        Matrix &m = matrix[adr >> 5 & 31]; const int k = adr >> 2 & 7;
        if (k >= 5) m.t[k - 5] = int32_t(data);
        else { m.m[2 * k / 3][2 * k % 3] = int16_t(data >> 16); if (k < 4) m.m[(2 * k + 1) / 3][(2 * k + 1) % 3] = int16_t(data); }
        return;
    }
    switch (adr) {
    case 0x70: focal = data; return;
    case 0x74: mid = data; return;
    case 0x78: near_ = std::max<u32>(1, data & 0xFFFF); return;
    case 0x7C: {                                            // Corners first to last with a matrix
        const u32 m = data >> 27, last = data >> 11 & 2047; const Lens l = lens();
        for (u32 n = data & 2047; n <= last; n++) {
            used[n] = uint8_t(m); const Place p = project(l, view(n)); flag[n] = uint8_t(p.flags); stat.corners++;
            if (p.flags & CUT) continue;
            shadow[n][0] = u32(p.x) << 16 | (u32(p.y) & 0xFFFF); shadow[n][1] = u32(p.w) << 16;
            for (u32 k = 0; k < 2; k++) engine.write(0x8000 | n << 4 | k << 2, shadow[n][k]);
        }
        return;
    }
    case 0x20: ctrl = data; break;
    case 0x30: tri_a = data; break;
    case 0x34: {
        const int f[3] = {flag[tri_a & 2047], flag[tri_a >> 11 & 2047], flag[data & 2047]}; stat.handed++;
        if (f[0] & f[1] & f[2] & 31) { stat.outside++; return; }
        if ((f[0] | f[1] | f[2]) & CUT) { if (int(cuts.size()) == CUT_LIST) stat.lost++; else { cuts.push_back({tri_a, data}); stat.cut++; } return; }
        break;
    }
    }
    engine.write(adr, data);
}

void Geometry::frame_go(bool ready) { engine.frame_go(ready); if (ready) { stat = Stat(); cuts.clear(); } }
}
