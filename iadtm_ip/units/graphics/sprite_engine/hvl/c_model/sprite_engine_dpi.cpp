// Copyright (c) 2026 It's All Digital to Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// The reference model's DPI front end; sprite_engine_model_pkg.sv imports it. Only integers,
// strings and one pointer cross over, so no simulator's own header is needed.
//---------------------------------------------------------------------------------------
#include <cstdio>
#include <exception>
#include <vector>

#include "sprite_engine_cases.h"
#include "sprite_engine_scene.h"

using namespace sprite_engine;

static Model& model(void* h) { return *static_cast<Model*>(h); }

extern "C" {

void* sprite_engine_new(int max_sprites, int line_sprites, int line_width, int cache_kb, int bg_in) {
    Params p;
    p.max_sprites = max_sprites;
    p.line_sprites = line_sprites;
    p.line_width = line_width;
    p.cache_kb = cache_kb;
    p.bg_in = bg_in != 0;
    return new Model(p);
}
void sprite_engine_free(void* h) { delete static_cast<Model*>(h); }
void sprite_engine_reset(void* h) { model(h).reset(); }

// Registers: 1 when the address is one of them, 0 for PSLVERR
int sprite_engine_write(void* h, unsigned adr, unsigned data, unsigned strobes) {
    return model(h).write(adr, data, strobes);
}
int sprite_engine_read(void* h, unsigned adr, unsigned* data) {
    uint32_t d;
    const bool ok = model(h).read(adr, d);
    *data = d;
    return ok;
}
int sprite_engine_irq(void* h) { return model(h).irq(); }

// Memory
void sprite_engine_poke(void* h, unsigned adr, unsigned data) { model(h).poke32(adr, data); }
unsigned sprite_engine_peek(void* h, unsigned adr) { return model(h).peek32(adr); }
void sprite_engine_bad_memory(void* h, unsigned adr, unsigned bytes) { model(h).bad_memory(adr, bytes); }
void sprite_engine_good_memory(void* h) { model(h).good_memory(); }

// The raster
void sprite_engine_frame_go(void* h, int descriptors) { model(h).frame_go(descriptors); }
void sprite_engine_line_go(void* h, int line) { model(h).line_go(line); }
void sprite_engine_cut(void* h, int line, int sprites, int dots) { model(h).cut(line, sprites, dots); }
void sprite_engine_background_on(void* h, int on) { model(h).background_on(on != 0); }
void sprite_engine_background(void* h, int x, int y, unsigned rgb, int pri) { model(h).background(x, y, rgb, pri); }
unsigned sprite_engine_back(void* h, int x, int y) { return model(h).back(x, y); }
int sprite_engine_width(void* h) { return model(h).width(); }
int sprite_engine_height(void* h) { return model(h).height(); }

// What came out; 0 past the end
unsigned sprite_engine_shown(void* h, int x) {
    const auto& v = model(h).shown();
    return x >= 0 && size_t(x) < v.size() ? v[x] : 0;
}
unsigned sprite_engine_drawn(void* h, int x, int part) {
    const auto& v = model(h).drawn();
    if (x < 0 || size_t(x) >= v.size()) return 0;
    const Dot& d = v[x];
    if (part == 0) return unsigned(d.c[0] << 16 | d.c[1] << 8 | d.c[2]);
    return unsigned(d.drawn) << 16 | unsigned(d.flags) << 12 | unsigned(d.pri) << 9 | unsigned(d.k);
}
unsigned sprite_engine_pairs(void* h) { return model(h).pairs(); }
unsigned sprite_engine_crc(void* h) { return model(h).crc(); }

// The palette, the table and the line lists
int sprite_engine_shift(void* h, int line) { return model(h).shift(line); }
unsigned sprite_engine_palette(void* h, int entry) { return model(h).palette(entry); }
int sprite_engine_table_size(void* h) { return int(model(h).table().size()); }
unsigned sprite_engine_table(void* h, int sprite, int word) {
    const auto& t = model(h).table();
    return sprite >= 0 && size_t(sprite) < t.size() && word >= 0 && word < WORDS ? t[sprite].w[word] : 0;
}
int sprite_engine_find(void* h, int line, int n) {
    const std::vector<int> found = model(h).find(line);
    return n < 0 ? int(found.size()) : size_t(n) < found.size() ? found[n] : -1;
}

// Files, and the hand cases
static Image scene;                             // the last one
int sprite_engine_scene(void* h, const char* path) {
    try { scene = read_scene(path); scene.apply(model(h)); return 1; }
    catch (const std::exception& e) { printf("%s\n", e.what()); return 0; }
}
int sprite_engine_scene_behind(const char* path) {
    try { return read_scene(path).has_back(); }
    catch (const std::exception& e) { printf("%s\n", e.what()); return 0; }
}
int sprite_engine_frames(void*) { return scene.frames(); }
void sprite_engine_react(void* h, unsigned collision) { scene.react(collision, &model(h)); }
int sprite_engine_picture(void* h, const char* path) {
    try { write_bmp(path, model(h).width(), model(h).height(), model(h).picture()); return 1; }
    catch (const std::exception& e) { printf("%s\n", e.what()); return 0; }
}
int sprite_engine_cases(int* checks) { return run_cases(*checks); }

// A picture of the bench's own, dot by dot, and saved: what the RTL drew, not the model
static std::vector<uint32_t> canvas;
void sprite_engine_canvas(int dots) { canvas.assign(size_t(dots > 0 ? dots : 0), 0u); }
void sprite_engine_canvas_dot(int n, unsigned rgb) { if (n >= 0 && size_t(n) < canvas.size()) canvas[n] = rgb; }
int sprite_engine_canvas_save(const char* path, int width, int height) {
    try {
        if (width < 1 || height < 1 || size_t(width) * height != canvas.size()) return 0;
        write_bmp(path, width, height, canvas);
        return 1;
    }
    catch (const std::exception& e) { printf("%s\n", e.what()); return 0; }
}

}
