// Copyright (c) 2026 It's All Digital to Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// The model for the benches; triangle_engine_model_pkg.sv imports it. There is one engine. Only integers and strings cross
// over, so no simulator's own header is needed.
//---------------------------------------------------------------------------------------
#include "triangle_engine_model.h"
#include <cstdio>
#include <map>
#include <memory>
#include <tuple>
using namespace triangle_engine;

static std::unique_ptr<Engine> engine(new Engine);
static std::vector<u32> shown;
static std::vector<std::pair<u32, u32>> writes;

// 4 MB of memory behind the 4 GB that textures may be in: the upper bits of an address are folded into it. In the upper 2 GB some reads give an error
constexpr u32 WORDS = 1u << 19;
static std::vector<uint64_t> memory(WORDS);
static u32 fold(u32 adr) { return (adr >> 3 ^ (adr >> 22) * 0x1357u) & (WORDS - 1); }
static bool bad(u32 adr) { return adr >> 31 && (adr >> 3) * 0x9E3779B1u >> 26 == 0; }
static uint8_t texel(u32 adr) { return bad(adr) ? 0 : uint8_t(memory[fold(adr)] >> 8 * (adr & 7)); }

// A picture of one of the program's lists as register writes, and its textures in the memory
static bool scene(const char *path, int picture)
{
    FILE *in = fopen(path, "rb"); u32 head[4]; writes.clear();
    if (!in) return false;
    while (fread(head, 4, 4, in) == 4 && head[0] == 0x33495254) {
        std::vector<u32> pal(256), back(240), t(head[2] * 6), q(head[1] * 8); std::vector<uint8_t> tex(head[3]);
        if (fread(pal.data(), 4, 256, in) != 256 || fread(back.data(), 4, 240, in) != 240 || fread(q.data(), 32, head[1], in) != head[1] || fread(t.data(), 24, head[2], in) != head[2] ||
            fread(tex.data(), 1, head[3], in) != head[3]) break;
        if (picture--) continue;
        fclose(in);
        std::fill(memory.begin(), memory.end(), 0); for (size_t i = 0; i < tex.size(); i++) memory[i / 8 % WORDS] |= uint64_t(tex[i]) << 8 * (i % 8);
        writes.push_back({0x20, 3}); writes.push_back({0x50, 0}); for (u32 b : back) writes.push_back({0x54, b});
        writes.push_back({0x48, 0}); for (u32 c : pal) writes.push_back({0x4C, c});
        for (u32 i = 0; i < head[1]; i++) {
            const u32 *c = &q[8 * i], at = 0x8000 + 16 * i; writes.push_back({at, c[0] << 16 | (c[1] & 0xFFFF)}); writes.push_back({at + 4, c[2] << 16});
            writes.push_back({at + 8, c[6] << 16 | (c[7] & 0xFFFF)}); writes.push_back({at + 12, c[3] << 16 | c[4] << 8 | c[5]});
        }
        std::map<std::pair<u32, u32>, u32> known; std::vector<std::pair<u32, u32>> tris; bool fits = head[1] <= u32(CORNERS) && tex.size() <= 8 * size_t(WORDS);
        for (size_t i = 0; i < t.size(); i += 6) {
            const u32 *a = &t[i]; u32 n = 0;
            if (a[3] & 1) {
                auto it = known.find({a[4], a[5]});
                if (it == known.end()) {
                    it = known.insert({{a[4], a[5]}, u32(known.size())}).first; fits = fits && a[4] % 64 == 0;
                    writes.push_back({0x40, it->second}); writes.push_back({0x44, a[4] | ((a[5] & 15) - 3) << 3 | ((a[5] >> 4 & 15) - 3)});
                }
                n = it->second;
            }
            tris.push_back({0x30, (a[3] & 1) << 31 | (a[3] >> 1 & 1) << 30 | (a[3] >> 2 & 1) << 29 | (a[3] >> 4 & 1) << 28 | (a[3] >> 3 & 1) << 25 | a[1] << 11 | a[0]}); tris.push_back({0x34, n << 16 | a[2]});
        }
        writes.insert(writes.end(), tris.begin(), tris.end()); writes.push_back({0x28, 1});
        return fits && known.size() <= 64;
    }
    fclose(in); return false;
}

extern "C" {
void triangle_engine_reset() { engine.reset(new Engine); engine->memory(texel); }
// Random textures, a quarter of their texels 0
void triangle_engine_fill(unsigned seed) { uint64_t r = seed * 2 + 1; for (auto &w : memory) { w = 0; for (int i = 0; i < 8; i++) { r = r * 6364136223846793005u + 1442695040888963407u; w = w << 8 | (r >> 62 ? r >> 40 & 255 : 0); } } }
void triangle_engine_poke(unsigned adr, unsigned data) { uint64_t &w = memory[fold(adr)]; w = adr & 4 ? (w & 0xFFFFFFFFu) | uint64_t(data) << 32 : (w & ~0xFFFFFFFFull) | data; }
unsigned triangle_engine_word(unsigned adr, int upper) { return u32(memory[fold(adr)] >> (upper ? 32 : 0)); }
int triangle_engine_bad(unsigned adr) { return bad(adr); }
void triangle_engine_write(unsigned adr, unsigned data) { engine->write(adr, data); }
void triangle_engine_frame_go(int ready) { engine->frame_go(ready != 0); }
int triangle_engine_on() { return engine->on(); }
int triangle_engine_width() { return engine->width(); }
int triangle_engine_height() { return engine->height(); }
// Draws line y, stopping after so many dots if limit isn't negative; how many it drew
int triangle_engine_line(int y, int limit) { shown = engine->line(y, limit); return int(engine->count.dots); }
int triangle_engine_budget(int y) { engine->line(y, -1); return int(engine->count.clocks); }     // What the triangles of a line may cost
unsigned triangle_engine_dot(int x) { return x >= 0 && size_t(x) < shown.size() ? shown[x] : 0xFFFFFFFF; }
int triangle_engine_kept() { return int(engine->back_set().size()); }
int triangle_engine_handed() { return engine->handed; }
int triangle_engine_over() { return engine->over; }
// Of triangle n in the set being written: which 0 to 5 as the RTL has it, part 0 at, 1 dx, 2 dy; which 6: first and last line
long long triangle_engine_plane(int n, int which, int part)
{
    if (n < 0 || size_t(n) >= engine->back_set().size()) return -1;
    const Kept &k = engine->back_set()[n];
    if (which == 6) return part ? k.y1 : k.y0;
    const Plane &p = which == 0 ? k.w : which <= 3 ? k.k[which - 1] : which == 4 ? k.u : k.v;
    return (part == 0 ? p.at : part == 1 ? p.dx : p.dy) & ((1LL << p.n) - 1);
}
int triangle_engine_scene(const char *path, int picture) { return scene(path, picture) ? int(writes.size()) : 0; }
unsigned triangle_engine_scene_adr(int n) { return writes[n].first; }
unsigned triangle_engine_scene_dat(int n) { return writes[n].second; }
// A picture that a bench collects from the RTL, dot by dot, then saved as a BMP file
static std::vector<u32> canvas;
void triangle_engine_canvas(int n, unsigned rgb) { if (size_t(n) >= canvas.size()) canvas.resize(n + 1); canvas[n] = rgb; }
int triangle_engine_save(const char *path, int width, int height)
{
    FILE *f = fopen(path, "wb"); if (!f) return 0;
    u32 size = u32(width * height * 4), h[13] = {size + 54, 0, 54, 40, u32(width), u32(-height), 32u << 16 | 1, 0, size, 2835, 2835, 0, 0};
    canvas.resize(size_t(width) * height); fwrite("BM", 1, 2, f); fwrite(h, 4, 13, f); fwrite(canvas.data(), 4, canvas.size(), f); return fclose(f) == 0;
}
}
