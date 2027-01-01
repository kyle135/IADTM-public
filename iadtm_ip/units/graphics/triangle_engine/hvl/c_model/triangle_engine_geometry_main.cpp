// Copyright (c) 2026 It's All Digital to Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// The geometry unit with the triangle engine behind it, as a program: register writes in, pictures of 320 x 240 out, and what they cost.
//
//   triangle_engine_geometry <writes> <pictures> [<figures>]
//   triangle_engine_geometry lines <writes>                what the lines take, as the engine is and with doc/HIDDEN_DOTS_SPEC.md
//   triangle_engine_geometry test                          the cases
//
// In 32-bit words: "GEO1", pictures, bytes of textures (a multiple of 4); the textures; then for each picture the number of its writes and {address, data} of
// each. Three addresses aren't registers: FFFFFFFC, the first corner that the program may use for what it cuts, FFFFFFFD, it takes the list of
// triangles to be cut now, and 28, COMMIT, which ends the set. Figures: a line of text for each picture.
//---------------------------------------------------------------------------------------
#include "triangle_engine_geometry.h"
#include <algorithm>
#include <cstdio>
#include <cstring>
using namespace triangle_engine;
constexpr int W = 320, H = 240, LINE = 6400;

// Each picture's lines, as they are and with the look ahead
static int lines(const char *name)
{
    FILE *in = fopen(name, "rb"); u32 head[3]; if (!in || fread(head, 4, 3, in) != 3 || head[0] != 0x314F4547) { fprintf(stderr, "not a list of writes\n"); return 1; }
    std::vector<uint8_t> tex(head[2]); if (fread(tex.data(), 1, tex.size(), in) != tex.size()) return 1;
    static Geometry g; g.engine.memory([&](u32 a) { return tex.at(a); }); const int way[4] = {0, 2, AHEAD, 8}; s64 most[4] = {}, all[4] = {}, n = 0, dots = 0, passed = 0;
    for (u32 i = 0; i < head[1]; i++) {
        u32 m, spare = CORNERS; int full = 0; if (fread(&m, 4, 1, in) != 1) return 1;
        std::vector<u32> w(2 * m); if (fread(w.data(), 8, m, in) != m) return 1;
        for (u32 k = 0; k < m; k++) { const u32 a = w[2 * k], d = w[2 * k + 1]; if (a == 0xFFFFFFFC) spare = d; else if (a == 0xFFFFFFFD) cut_by_program(g, spare, full); else g.write(a, d); }
        g.frame_go(true);
        for (int y = 0; y < g.engine.height(); y++, n++) for (int k = 0; k < 4; k++) {
            g.engine.ahead(way[k]); g.engine.line(y, -1); const Count &c = g.engine.count; most[k] = std::max(most[k], c.line); all[k] += c.line; if (way[k] == AHEAD) { dots += c.dots; passed += c.passed; }
        }
    }
    printf("%u pictures, %lld lines of %d clocks; %.0f%% of the dots are passed over\n", head[1], (long long)n, g.engine.width() == 320 ? 6400 : 3200, 100. * passed / dots);
    for (int k = 0; k < 4; k++) printf("  %d dots ahead: busiest line %lld, average %lld%s\n", way[k], (long long)most[k], (long long)(all[k] / n), k ? "" : "   (as it is)");
    return 0;
}

int main(int argc, char **argv)
{
    if (argc == 3 && !strcmp(argv[1], "lines")) return lines(argv[2]);
    if (argc == 2 && !strcmp(argv[1], "test")) { int checks = 0, failed = geometry_cases(checks); printf("%s: %d checks, %d failed\n", failed ? "FAIL" : "PASS", checks, failed); return failed != 0; }
    if (argc < 3) { fprintf(stderr, "triangle_engine_geometry <writes> <pictures> [<figures>] | test\n"); return 1; }
    FILE *in = fopen(argv[1], "rb"), *out = fopen(argv[2], "wb"), *text = argc > 3 ? fopen(argv[3], "w") : nullptr; u32 head[3];
    if (!in || !out) { perror("file"); return 1; }
    if (fread(head, 4, 3, in) != 3 || head[0] != 0x314F4547) { fprintf(stderr, "not a list of writes\n"); return 1; }
    std::vector<uint8_t> tex(head[2]); if (fread(tex.data(), 1, tex.size(), in) != tex.size()) return 1;
    static Geometry g; g.engine.memory([&](u32 a) { return tex.at(a); }); int late = 0, most[9] = {};
    if (text) fprintf(text, "picture words corners handed outside cut pieces kept busiest rows\n");
    for (u32 i = 0; i < head[1]; i++) {
        u32 n, spare = CORNERS; int pieces = 0, full = 0; if (fread(&n, 4, 1, in) != 1) return 1;
        std::vector<u32> w(2 * n); if (fread(w.data(), 8, n, in) != n) { fprintf(stderr, "the writes end early\n"); return 1; }
        g.stat = Geometry::Stat();
        for (u32 k = 0; k < n; k++) { const u32 a = w[2 * k], d = w[2 * k + 1]; if (a == 0xFFFFFFFC) spare = d; else if (a == 0xFFFFFFFD) pieces += cut_by_program(g, spare, full); else g.write(a, d); }
        const auto s = g.stat; const int kept = int(g.engine.back_set().size());
        if (s.lost || full || g.engine.over || !g.cuts.empty()) { fprintf(stderr, "picture %u: %d lost from the list, %d without corners, %d over 1,024, %zu never taken\n", i, s.lost, full, g.engine.over, g.cuts.size()); return 1; }
        g.frame_go(true); s64 busy = 0, rows = 0;
        for (int y = 0; y < H; y++) { const auto line = g.engine.line(y, -1); fwrite(line.data(), 4, W, out); busy = std::max(busy, g.engine.count.clocks); rows += g.engine.count.misses; late += g.engine.count.clocks > LINE; }
        const int v[9] = {s.words, s.corners, s.handed, s.outside, s.cut, pieces, kept, int(busy), int(rows)};
        if (text) { fprintf(text, "%u", i); for (int q : v) fprintf(text, " %d", q); fprintf(text, "\n"); }
        for (int k = 0; k < 9; k++) if (i || k) most[k] = std::max(most[k], v[k]);      // The first picture's writes fill the memories
    }
    printf("%u pictures; at most %d words written, %d corners turned (%d clocks), %d triangles handed over, %d outside, %d to be cut into %d, %d kept; busiest line %d of %d clocks, %d lines late; textures %.1f MB/s\n",
           head[1], most[0], most[1], most[1] * RUN_CLOCKS, most[2], most[3], most[4], most[5], most[6], most[7], LINE, late, most[8] * 64 * 59.52 / 1e6);
    return fclose(out) != 0;
}
