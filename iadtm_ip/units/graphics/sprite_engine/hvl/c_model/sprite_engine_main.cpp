// Copyright (c) 2026 It's All Digital to Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// The reference model as a program of its own: no simulator needed. `make model` builds it.
//---------------------------------------------------------------------------------------
#include <cstdio>
#include <cstdlib>
#include <exception>
#include <string>
#include <vector>

#include "sprite_engine_cases.h"
#include "sprite_engine_scene.h"

using namespace sprite_engine;

static int usage() {
    fputs("sprite_engine_model test                        run the hand cases\n"
          "sprite_engine_model draw SCENE OUT.bmp [FRAME]   draw a scene, or its FRAMEth frame\n"
          "sprite_engine_model list SCENE                   the sprites the engine would load\n"
          "sprite_engine_model pack SCENE PREFIX            PREFIX_mem.hex and PREFIX_reg.hex for a bench,\n"
          "                                                 and PREFIX_back.hex if a background comes in\n"
          "sprite_engine_model run PREFIX OUT.bmp           draw what pack wrote\n"
          "A scene's language is described in sprite_engine_scene.cpp.\n", stderr);
    return 2;
}

static void report(const Model& m) {
    const uint32_t list = m.reg(STAT_LIST);
    printf("%d x %d, %u sprites, at most %u on a line, collisions %03x, interrupts %02x, crc %08x\n",
           m.width(), m.height(), list & 0xFFFF, list >> 16, m.reg(COLLISION), m.reg(IRQ_STATUS), m.crc());
}

static int draw(Image image, const std::string& out, int frames) {
    Params p;
    p.bg_in = image.has_back();
    Model m(p);
    image.apply(m);
    if (frames < 1) frames = image.frames();
    for (int i = 0; i < frames; i++) {
        if (i > 0) image.react(m.reg(COLLISION), &m);
        m.frame();
    }
    write_bmp(out, m.width(), m.height(), m.picture());
    printf("%s: ", out.c_str());
    report(m);
    return m.reg(IRQ_STATUS) & (IRQ_LIST_ERR | IRQ_BUS_ERR | IRQ_OVER) ? 1 : 0;
}

// With the list as it is once software has seen the first frame's collisions
static void pack(Image image, const std::string& prefix) {
    if (image.frames() > 1) {
        Model m;
        image.apply(m);
        m.frame();
        image.react(m.reg(COLLISION));
    }
    image.save(prefix);
}

static int list(const Image& image) {
    Params p;
    p.bg_in = image.has_back();
    Model m(p);
    image.apply(m);
    m.frame_go();
    static const char* FORMAT[8] = {"IDX4", "IDX8", "ARGB1555", "ARGB8888", "SOLID", "?", "?", "?"};
    static const struct { uint32_t bit; const char* name; } BIT[] = {
        {BLOCK, "BLOCK"}, {WRAP, "WRAP"}, {HFLIP, "HFLIP"}, {VFLIP, "VFLIP"}, {KEY_OFF, "KEY_OFF"}, {ADD, "ADD"},
        {MESH, "MESH"}, {SMOOTH, "SMOOTH"}, {EDGE, "EDGE"}, {WIN_EN, "WIN_EN"}, {WIN_OUT, "WIN_OUT"}};
    for (size_t i = 0; i < m.table().size(); i++) {
        const Sprite& s = m.table()[i];
        printf("%3d  at %5d %5d  box %4d x %4d  texture %4d x %4d at %08x  alpha %2u tint %06x", int(i), s.x(), s.y(),
               s.width(), s.height(), s.tex_width(), s.tex_height(), s.w[W_TEX_ADR], s.w[W_COLOR] >> 24 & 31,
               s.w[W_COLOR] & 0xFFFFFF);
        if (s.has(AFFINE))
            printf("  steps %.4f %.4f %.4f %.4f", int32_t(s.w[W_A]) / 65536.0, int32_t(s.w[W_B]) / 65536.0,
                   int32_t(s.w[W_C]) / 65536.0, int32_t(s.w[W_D]) / 65536.0);
        printf("  %s", FORMAT[s.w[W_CTRL] >> 8 & 7]);
        for (const auto& b : BIT) if (s.has(b.bit)) printf(" %s", b.name);
        printf("\n");
    }
    return 0;
}

int main(int argc, char** argv) {
    const std::vector<std::string> a(argv + 1, argv + argc);
    try {
        if (a.size() == 1 && a[0] == "test") {
            int checks;
            const int fails = run_cases(checks);
            printf("%s: %d of %d checks\n", fails ? "FAIL" : "PASS", checks - fails, checks);
            return fails ? 1 : 0;
        }
        if ((a.size() == 3 || a.size() == 4) && a[0] == "draw") {
            const int frames = a.size() == 4 ? std::atoi(a[3].c_str()) : 0;
            if (a.size() == 4 && frames < 1) return usage();
            return draw(read_scene(a[1]), a[2], frames);
        }
        if (a.size() == 2 && a[0] == "list") return list(read_scene(a[1]));
        if (a.size() == 3 && a[0] == "pack") { pack(read_scene(a[1]), a[2]); return 0; }
        if (a.size() == 3 && a[0] == "run") return draw(Image::load(a[1]), a[2], 1);
    }
    catch (const std::exception& e) {
        fprintf(stderr, "%s\n", e.what());
        return 1;
    }
    return usage();
}
