// Copyright (c) 2026 It's All Digital to Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// The model as a program: lists in, pictures of 320 x 240 out, and what they cost. For judging scenes.
//
//   triangle_engine_model <lists> <pictures> [affine]
//   triangle_engine_model test                             the hand cases
//
// A list, in 32-bit words: "TRI3", corners, triangles, bytes of textures; 256 palette colours; the backdrop's colour for each
// line; each corner {x, y, w, r, g, b, u, v}; each triangle {corner 0, 1, 2, flags, texture's place, {log2 h, log2 w}};
// the textures, 8 bits a texel. Flags: 0 texture, 1 added as light, 2 seen from both sides, 3 in front of the sprites,
// 4 texel 0 is a hole. The format is this program's own. A picture: 320 x 240 words of {in front 24, colour 23:0}.
//---------------------------------------------------------------------------------------
#include "triangle_engine_model.h"
#include <algorithm>
#include <cstdio>
#include <cstring>
using namespace triangle_engine;

constexpr int W = 320, H = 240, LINE = 6400;                // Clocks a line

int main(int argc, char **argv)
{
    if (argc == 2 && !strcmp(argv[1], "test")) { int checks = 0, failed = cases(checks); printf("%s: %d checks, %d failed\n", failed ? "FAIL" : "PASS", checks, failed); return failed != 0; }
    if (argc < 3) { fprintf(stderr, "triangle_engine_model <lists> <pictures> [affine] | test\n"); return 1; }
    bool affine = argc > 3 && !strcmp(argv[3], "affine");
    FILE *in = fopen(argv[1], "rb"), *out = fopen(argv[2], "wb");
    if (!in || !out) { perror("file"); return 1; }
    u32 head[4]; int picture = 0, late = 0; s64 most = 0, dots_most = 0, wait_most = 0, miss_most = 0; size_t kept_most = 0, corners_most = 0; s64 on_line = 0;
    while (fread(head, 4, 4, in) == 4) {
        if (head[0] != 0x33495254) { fprintf(stderr, "not a list\n"); return 1; }
        Painter p; std::vector<u32> back(H), words(head[2] * 6); std::vector<Corner> corners(head[1]); std::vector<uint8_t> tex(head[3]);
        if (fread(p.palette, 4, 256, in) != 256 || fread(back.data(), 4, H, in) != size_t(H) || fread(corners.data(), sizeof(Corner), head[1], in) != head[1] ||
            fread(words.data(), 24, head[2], in) != head[2] || fread(tex.data(), 1, head[3], in) != head[3]) { fprintf(stderr, "a list ends early\n"); return 1; }
        p.affine = affine; p.texel = [&](u32 a) { return tex.at(a); };
        for (const Corner &c : corners) if (c.x != int16_t(c.x) || c.y != int16_t(c.y) || c.w != uint16_t(c.w) || c.u != uint16_t(c.u) || c.v != uint16_t(c.v)) { fprintf(stderr, "a corner is out of range\n"); return 1; }
        std::vector<Kept> set;
        for (size_t i = 0; i < words.size(); i += 6) {
            const u32 *t = &words[i]; Kept s;
            if (t[0] >= head[1] || t[1] >= head[1] || t[2] >= head[1]) { fprintf(stderr, "no such corner\n"); return 1; }
            if (setup(s, {bool(t[3] & 1), bool(t[3] & 2), bool(t[3] & 4), bool(t[3] & 16), int(t[3] >> 3 & 1)}, {t[4], int(t[5] & 15), int(t[5] >> 4 & 15)}, corners[t[0]], corners[t[1]], corners[t[2]], affine)) set.push_back(s);
        }
        if (corners.size() > size_t(CORNERS) || set.size() > size_t(TRIANGLES)) { fprintf(stderr, "too many corners or triangles\n"); return 1; }
        kept_most = std::max(kept_most, set.size()); corners_most = std::max(corners_most, corners.size()); s64 dots = 0, misses = 0;
        for (int y = 0; y < H; y++) {
            Count n; std::vector<u32> line = p.line(set, y, W, back[y], n, -1, LINE);
            late += n.clocks > LINE; most = std::max(most, n.clocks); on_line = std::max(on_line, n.triangles); dots += n.dots; misses += n.misses;
            wait_most = std::max(wait_most, n.clocks + MISS * n.misses);
            fwrite(line.data(), 4, W, out);
        }
        dots_most = std::max(dots_most, dots); miss_most = std::max(miss_most, misses); picture++;
    }
    printf("%d pictures; at most %zu corners, %zu triangles that face us, %lld on a line; busiest line %lld of %d clocks, %d lines late; at most %.1f layers of dots; with textures to wait for %lld clocks, %.1f MB/s\n",
           picture, corners_most, kept_most, (long long)on_line, (long long)most, LINE, late, double(dots_most) / (W * H), (long long)wait_most, miss_most * 64 * 59.52 / 1e6);
    return fclose(out) != 0;
}
