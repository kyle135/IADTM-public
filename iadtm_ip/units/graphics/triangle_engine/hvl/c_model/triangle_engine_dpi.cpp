// Copyright (c) 2026 It's All Digital to Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// The model for the benches; triangle_engine_model_pkg.sv imports it. There is one engine. Only integers and strings cross
// over, so no simulator's own header is needed.
//---------------------------------------------------------------------------------------
#include "triangle_engine_geometry.h"
#include <cstdio>
#include <deque>
#include <map>
#include <memory>
#include <tuple>
using namespace triangle_engine;

static std::unique_ptr<Geometry> geometry(new Geometry);
static Engine *engine = &geometry->engine;
// What the geometry unit has to do next, in order: a corner's number, six bits and two words; what becomes of a triangle (0 to setup, 1 outside, 2 on the
// list, 3 lost), and its two words
struct Turned { u32 n, flags, xy, w; }; struct Judged { int what; u32 a, b; };
static std::deque<Turned> turned; static std::deque<Judged> judged; static u32 last_a;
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

// A picture of a program's writes (triangle_engine_geometry_main.cpp says what the file is like). A program writes only what has changed, so what the earlier
// pictures left in the registers and memories comes first. Two addresses aren't registers: FFFFFFFC and FFFFFFFD, as there
static bool program(const char *path, int picture)
{
    FILE *in = fopen(path, "rb"); u32 head[3]; writes.clear(); if (!in) return false;
    if (fread(head, 4, 3, in) != 3 || head[0] != 0x314F4547) { fclose(in); return false; }
    std::vector<uint8_t> tex(head[2]); bool ok = fread(tex.data(), 1, tex.size(), in) == tex.size() && tex.size() <= 8 * size_t(WORDS) && u32(picture) < head[1];
    std::fill(memory.begin(), memory.end(), 0); for (size_t i = 0; i < tex.size(); i++) memory[i / 8 % WORDS] |= uint64_t(tex[i]) << 8 * (i % 8);
    std::map<u32, u32> last; std::vector<std::pair<u32, u32>> tables;
    for (int i = 0; ok && i <= picture; i++) {
        u32 n; ok = fread(&n, 4, 1, in) == 1; std::vector<u32> w(ok ? 2 * n : 0); ok = ok && fread(w.data(), 8, n, in) == n;
        for (u32 k = 0; ok && k < n; k++) {
            const u32 a = w[2 * k], d = w[2 * k + 1];
            if (i == picture) writes.push_back({a, d});
            else if (a >= 0x40 && a < 0x60) tables.push_back({a, d});       // These count on by themselves
            else if (a >= 0x1000 && a < 0x10000) last[a] = d;
            else if (a == 0x20 || (a >= 0x70 && a < 0x7C)) last[a] = d;
        }
    }
    tables.insert(tables.end(), last.begin(), last.end()); writes.insert(writes.begin(), tables.begin(), tables.end()); fclose(in); return ok;
}

extern "C" {
void triangle_engine_reset() { geometry.reset(new Geometry); engine = &geometry->engine; engine->memory(texel); turned.clear(); judged.clear(); }
// Random textures, a quarter of their texels 0
void triangle_engine_fill(unsigned seed) { uint64_t r = seed * 2 + 1; for (auto &w : memory) { w = 0; for (int i = 0; i < 8; i++) { r = r * 6364136223846793005u + 1442695040888963407u; w = w << 8 | (r >> 62 ? r >> 40 & 255 : 0); } } }
void triangle_engine_poke(unsigned adr, unsigned data) { uint64_t &w = memory[fold(adr)]; w = adr & 4 ? (w & 0xFFFFFFFFu) | uint64_t(data) << 32 : (w & ~0xFFFFFFFFull) | data; }
unsigned triangle_engine_word(unsigned adr, int upper) { return u32(memory[fold(adr)] >> (upper ? 32 : 0)); }
int triangle_engine_bad(unsigned adr) { return bad(adr); }
void triangle_engine_write(unsigned adr, unsigned data)
{
    const Geometry::Stat was = geometry->stat; geometry->write(adr, data); const Geometry::Stat &is = geometry->stat;
    if (adr == 0x30) last_a = data;
    if (adr == 0x7C) for (u32 n = data & 2047; n <= (data >> 11 & 2047); n++) turned.push_back({n, u32(geometry->flags(n)), geometry->word(n, 0), geometry->word(n, 1)});
    if (adr == 0x34) judged.push_back({is.outside != was.outside ? 1 : is.cut != was.cut ? 2 : is.lost != was.lost ? 3 : 0, last_a, data});
}
void triangle_engine_frame_go(int ready) { geometry->frame_go(ready != 0); }
// The next corner that is turned: part 0 number, 1 bits, 2 X and Y, 3 W, 4 it is done with
unsigned triangle_engine_turned(int part)
{
    if (turned.empty()) return 0xFFFFFFFF;
    const Turned t = turned.front(); if (part == 4) turned.pop_front();
    return part == 0 ? t.n : part == 1 ? t.flags : part == 2 ? t.xy : t.w;
}
// The next triangle: part 0 what becomes of it, 1 TRI_A, 2 TRI_B, 3 it is done with
unsigned triangle_engine_judged(int part)
{
    if (judged.empty()) return 0xFFFFFFFF;
    const Judged j = judged.front(); if (part == 3) judged.pop_front();
    return part == 0 ? u32(j.what) : part == 1 ? j.a : j.b;
}
int triangle_engine_to_come() { return int(turned.size() + judged.size()); }
// The list for the program: part 0 how many, 1 CUT_A, 2 CUT_B, 3 the first is taken
unsigned triangle_engine_cut(int part)
{
    auto &c = geometry->cuts; if (part == 0) return u32(c.size());
    if (c.empty()) return 0xFFFFFFFF;
    const Geometry::Cut f = c.front(); if (part == 3) c.erase(c.begin());
    return part == 1 ? f.a : f.b;
}
// What the program writes for all on the list, with corners from `spare` on: how many writes; and the first corner that is free then
static std::vector<std::pair<u32, u32>> pieces; static u32 spare_now;
int triangle_engine_cutter(unsigned spare) { std::unique_ptr<Geometry> g(new Geometry(*geometry)); int full = 0; pieces.clear(); g->log = &pieces; spare_now = spare; cut_by_program(*g, spare_now, full); return int(pieces.size()); }
unsigned triangle_engine_spare() { return spare_now; }
unsigned triangle_engine_piece_adr(int n) { return pieces[n].first; }
unsigned triangle_engine_piece_dat(int n) { return pieces[n].second; }
int triangle_engine_program(const char *path, int picture) { return program(path, picture) ? int(writes.size()) : 0; }
int triangle_engine_outside() { return geometry->stat.outside; }
int triangle_engine_to_cut() { return geometry->stat.cut; }
int triangle_engine_lost() { return geometry->stat.lost; }
int triangle_engine_on() { return engine->on(); }
int triangle_engine_width() { return engine->width(); }
int triangle_engine_height() { return engine->height(); }
// Draws line y, stopping after so many dots if limit isn't negative; how many it drew
int triangle_engine_line(int y, int limit) { shown = engine->line(y, limit); return int(engine->count.dots); }
int triangle_engine_budget(int y) { engine->line(y, -1); return int(engine->count.clocks); }     // What the triangles of a line may cost if none of their dots is passed over
// What the line's clocks will be if no dot waits for a texel; way: clocks from a dot being walked to its depth being seen, -1 as it is
int triangle_engine_expected(int y, int way)
{
    engine->ahead(AHEAD, way < 0 ? ON_WAY : way); engine->line(y, -1); engine->ahead(0); return int(engine->count.line);
}
// The same at another pace: doc/TWO_DOTS_SPEC.md; ahead: dots looked at at once
int triangle_engine_paced(int y, int ahead, int dots, int least, int one_row)
{
    engine->ahead(ahead); engine->pace(dots, least, one_row); engine->line(y, -1); engine->ahead(0); engine->pace(1); return int(engine->count.line);
}
int triangle_engine_rows() { return int(engine->count.misses); }       // Rows of texels that the line drawn last asked for
int triangle_engine_on_line() { return int(engine->count.triangles); } // And its triangles
unsigned triangle_engine_dot(int x) { return x >= 0 && size_t(x) < shown.size() ? shown[x] : 0xFFFFFFFF; }
int triangle_engine_kept() { return int(engine->back_set().size()); }
int triangle_engine_handed() { return geometry->stat.handed; }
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
