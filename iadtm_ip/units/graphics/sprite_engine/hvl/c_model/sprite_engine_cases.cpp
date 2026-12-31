// Copyright (c) 2026 It's All Digital to Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// Hand cases for the reference model: small lists whose dots were worked out on paper from
// doc/SPRITE_ENGINE_SPEC.md, whose section numbers stand beside the groups. The expected
// values are written out here; none was taken from the model.
//---------------------------------------------------------------------------------------
#include "sprite_engine_cases.h"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <string>

#include "sprite_engine_scene.h"

namespace sprite_engine {
namespace {

int checks, fails;
typedef std::vector<uint32_t> Row;
const uint32_t LIST = 0x1000, TEX = 0x8000, BLACK = 0, WHITE = 0xFFFFFF;

std::string text(uint32_t v) { char s[12]; snprintf(s, sizeof s, "%06x", v); return s; }
std::string text(const Row& r) { std::string s; for (uint32_t v : r) s += text(v) + " "; return s; }

void check(uint32_t got, uint32_t want, const char* what) {
    checks++;
    if (got == want) return;
    fails++;
    printf("FAIL %s: got %s, want %s\n", what, text(got).c_str(), text(want).c_str());
}
void check(const Row& got, const Row& want, const char* what) {
    checks++;
    if (got == want) return;
    fails++;
    printf("FAIL %s:\n  got  %s\n  want %s\n", what, text(got).c_str(), text(want).c_str());
}
void group(const char* name) {
    static int before;
    if (checks < before) before = 0;
    printf("check %s: %d checks\n", name, checks - before);
    before = checks;
}

// A descriptor, one sprite a dot for a texel and opaque unless changed
struct D {
    uint32_t w[WORDS];
    explicit D(uint32_t ctrl = TYPE_END) {
        std::fill(w, w + WORDS, 0u);
        w[W_CTRL] = ctrl;
        w[W_COLOR] = 16u << 24 | 0x808080;
        w[W_TEX_ADR] = TEX;
    }
    D& at(int x, int y) { w[W_XY] = uint32_t(y) << 16 | (uint32_t(x) & 0xFFFF); return *this; }
    D& box(int bw, int bh) { w[W_BOX] = uint32_t(bh - 1) << 16 | uint32_t(bw - 1); return *this; }
    D& tex(int tw, int th, int row, uint32_t adr = TEX) {
        w[W_TEX_SIZE] = uint32_t(th - 1) << 16 | uint32_t(tw - 1);
        w[W_TEX_ROW] = (w[W_TEX_ROW] & 0x3F0000) | uint32_t(row);
        w[W_TEX_ADR] = adr;
        return *this;
    }
    D& bank(int n) { w[W_TEX_ROW] = (w[W_TEX_ROW] & 0xFFFF) | uint32_t(n) << 16; return *this; }
    D& color(int alpha, uint32_t tint) { w[W_COLOR] = uint32_t(alpha) << 24 | tint; return *this; }
    D& mix(int n) { w[W_COLOR] |= uint32_t(n) << MIX_SHIFT; return *this; }
    D& wave() { w[W_BOX] |= WAVE; return *this; }
    D& link(uint32_t adr) { w[W_LINK] = adr; return *this; }
    D& set(int word, uint32_t v) { w[word] = v; return *this; }
    // The matrix, in sixteenths
    D& steps(int a, int b, int c, int d, int u0, int v0) {
        const int s[6] = {a, b, c, d, u0, v0};
        for (int i = 0; i < 6; i++) w[W_A + i] = uint32_t(s[i] * 4096);
        w[W_CTRL] |= AFFINE;
        return *this;
    }
};
D solid(int x, int y, int bw, int bh, uint32_t tint = 0x808080, int alpha = 16, uint32_t bits = 0) {
    return D(SOLID | bits).at(x, y).box(bw, bh).tex(bw, bh, 0).color(alpha, tint);
}
D end() { return D(TYPE_END); }

struct Bench : Model {
    explicit Bench(int w = 16, int h = 4, const Params& p = Params()) : Model(p) {
        write(CTRL, 1);
        write(SCREEN, uint32_t(h - 1) << 16 | uint32_t(w - 1));
        write(LIST_ADR, LIST);
    }
    void put(uint32_t adr, const D& d) { for (int i = 0; i < WORDS; i++) poke32(adr + 4 * i, d.w[i]); }
    void list(const std::vector<D>& l, uint32_t adr = LIST) {
        for (size_t i = 0; i < l.size(); i++) put(adr + 64 * uint32_t(i), l[i]);
    }
    void colors(int first, const Row& e) {
        write(PAL_ADR, first);
        for (uint32_t v : e) write(PAL_DAT, v);
    }
    void shifts(int first, const std::vector<int>& by) {
        write(WAVE_ADR, first);
        for (int v : by) write(WAVE_DAT, uint32_t(v));
    }
    void bytes(uint32_t adr, const std::vector<int>& b) { for (int v : b) poke8(adr++, uint8_t(v)); }
    // A row of 32-bit texels, opaque when only a colour is given
    void texels(uint32_t adr, const Row& t) {
        for (size_t i = 0; i < t.size(); i++) poke32(adr + 4 * uint32_t(i), t[i] >> 24 ? t[i] : t[i] | 0xFF000000);
    }
    Row row(int y, int x = 0, int n = -1) const {
        const Row& p = picture();
        const auto at = p.begin() + y * width() + x;
        return Row(at, at + (n < 0 ? width() - x : n));
    }
    // One frame of these sprites; the end is added
    Bench& show(std::vector<D> l) { l.push_back(end()); list(l); frame(); return *this; }
};

uint32_t grey(int v) { return uint32_t(v) * 0x10101; }

//---------------------------------------------------------------------------------------
void registers() {                                          // 8
    Model m;
    check(m.reg(ID), 0x53450002, "ID");
    check(m.reg(CAP), 0x10201050, "CAP: 16 KB, 256 / 8, 128 / 8, 640 / 8");
    check(m.reg(SCREEN), 0x01DF027F, "SCREEN after reset: 640 x 480");
    const uint32_t rw[][2] = {{IRQ_ENABLE, 0xFF}, {CTRL, 3}, {LIST_ADR, 0xFFFFFFC0}, {SCREEN, 0x03FF03FF},
                              {BACKDROP, 0xFFFFFF}, {LINE_IRQ, 0x3FF}, {WIN0_MIN, 0x03FF03FF},
                              {WIN0_MAX, 0x03FF03FF}, {WIN0_MAX + 24, 0x03FF03FF}, {PAL_ADR, 0x3FF}, {WAVE_ADR, 0x3FF}};
    for (const auto& r : rw) {
        check(m.write(r[0], ~0u), 1, "a write is answered");
        check(m.reg(r[0]), r[1], "the bits a register keeps");
        m.write(r[0], 0);
        check(m.reg(r[0]), 0, "and all of them cleared");
    }
    m.write(BACKDROP, 0x112233);
    m.write(BACKDROP, 0xAABBCCDD, 2);
    check(m.reg(BACKDROP), 0x11CC33, "one byte strobe");
    for (uint32_t adr : {ID, CAP, IRQ_RAW, COLLISION, FRAME, STAT_LIST, STAT_LINE, STAT_LOST}) {
        const uint32_t before = m.reg(adr);
        check(m.write(adr, ~before), 1, "a write to a read-only word is no error");
        check(m.reg(adr), before, "and changes nothing");
    }
    uint32_t v;
    check(m.read(0x3C, v) && v == 0, 1, "the reserved word 0x3C");
    check(m.read(0x7C, v), 0, "past the last register");
    check(m.write(0x7C, 0), 0, "past the last register, written");
    m.write(PAL_ADR, 1023);
    m.write(PAL_DAT, 0xFFFFFFFF);
    m.write(PAL_DAT, 0x10445566);
    check(m.palette(1023), 0x3FFFFFFF, "a palette entry has 30 bits");
    check(m.palette(0), 0x10445566, "PAL_ADR goes on from 1,023 to 0");
    check(m.reg(PAL_ADR), 1, "PAL_ADR after two writes");
    check(m.reg(PAL_DAT), 0, "PAL_DAT can't be read");
    m.write(WAVE_ADR, 1023);
    m.write(WAVE_DAT, 5);
    m.write(WAVE_DAT, 6);
    check(m.reg(WAVE_ADR), 1, "WAVE_ADR goes on from 1,023 to 0");
    check(m.reg(WAVE_DAT), 0, "WAVE_DAT can't be read");

    // Interrupts and when writes count, on a picture of 4 x 4
    Bench b(4, 4);
    b.list({solid(0, 0, 4, 4, 0x808080, 16, WIN_EN), end()});
    b.write(WIN0_MAX, 0x00030003);
    b.write(LINE_IRQ, 1);
    b.write(IRQ_ENABLE, IRQ_LINE);
    b.frame_go();
    check(b.reg(IRQ_STATUS), IRQ_LIST, "LIST once the list is loaded");
    check(b.irq(), 0, "an event that isn't enabled");
    b.write(IRQ_STATUS, IRQ_LIST);
    check(b.reg(IRQ_STATUS), 0, "written 1, cleared");
    b.write(SCREEN, 0);                                     // counts from the next frame on
    b.write(CTRL, 0);
    b.line_go(-2); b.line_go(-1); b.line_go(0);
    check(b.reg(IRQ_STATUS), 0, "before the LINE");
    b.line_go(1);                                           // line 1 shown, line 2 drawn
    check(b.reg(IRQ_STATUS), IRQ_LINE, "LINE as its line is shown");
    check(b.irq(), 1, "the enabled event");
    b.write(WIN0_MIN, 2);                                   // from line 3 on
    b.write(BACKDROP, 0x123456);
    b.line_go(2);                                           // line 3 drawn, the last
    check(b.reg(IRQ_STATUS), IRQ_LINE | IRQ_FRAME, "FRAME when the last line has been drawn");
    b.line_go(3);
    check(b.row(2), Row(4, WHITE), "line 2 was drawn before the window's write");
    check(b.row(3), {0x123456, 0x123456, WHITE, WHITE}, "line 3 has the window and the backdrop written");
    check(b.width(), 4, "SCREEN waits for vertical blank");
    b.frame();
    check(b.width(), 1, "SCREEN after it");
    check(b.row(0), {0x123456}, "switched off, only the backdrop is shown");
    check(b.table().size(), 0, "and no list is loaded");
    check(b.reg(FRAME), 2, "FRAME counts all the same");
    b.write(CTRL, 3);
    check(b.times(), 1, "CTRL waits for vertical blank");
    b.frame_go();
    check(b.times(), 2, "each line twice");
    b.write(SCREEN, 1023);
    b.frame_go();
    check(b.width(), 640, "a screen wider than LINE_WIDTH");
    b.reset();
    check(b.reg(CTRL) | b.reg(IRQ_STATUS) | b.reg(FRAME) | b.reg(LIST_ADR), 0, "reset");
    group("registers");
}

//---------------------------------------------------------------------------------------
Row places(const Model& m) { Row r; for (const Sprite& s : m.table()) r.push_back(s.w[W_XY]); return r; }

void lists() {                                              // 5, 11
    const D one = solid(1, 0, 1, 1), two = solid(2, 0, 1, 1), three = solid(3, 0, 1, 1), four = solid(4, 0, 1, 1);
    auto with = [](D d, uint32_t bits, uint32_t link = 0) { d.w[W_CTRL] |= bits; return d.link(link); };
    auto origin = [](int x, int y, uint32_t bits = 0, uint32_t link = 0) { return D(TYPE_ORIGIN | bits).at(x, y).link(link); };
    {
        Bench b;
        b.list({one, two, three, end(), four});
        b.frame_go();
        check(places(b), {1, 2, 3}, "one after the other, up to the end");
        b.list({with(one, JUMP_LINK, 0x2000), two, end()});
        b.list({three, with(four, JUMP_LINK, LIST + 64)}, 0x2000);
        b.frame_go();
        check(places(b), {1, 3, 4, 2}, "links there and back");
        b.list({one, with(two, SKIP), three, with(four, SKIP | JUMP_LINK, 0x2000), one, end()});
        b.list({with(two, 0), end()}, 0x2000);
        b.frame_go();
        check(places(b), {1, 3, 2}, "SKIP leaves the sprite out, and its jump counts");
        b.list({with(one, JUMP_CALL, 0x2000), two, end()});
        b.list({three, with(four, JUMP_RETURN), one}, 0x2000);
        b.frame_go();
        check(places(b), {1, 3, 4, 2}, "call and return");
        b.list({with(one, JUMP_RETURN), two, end()});
        b.frame_go();
        check(places(b), {1, 2}, "a return outside a call goes on");
        // A call inside a call replaces the return address; the second return is outside a call
        b.list({with(one, JUMP_CALL, 0x2000), one, end()});
        b.list({with(two, JUMP_CALL, 0x3000), with(four, JUMP_RETURN), end()}, 0x2000);
        b.list({with(three, JUMP_RETURN)}, 0x3000);
        b.frame_go();
        check(places(b), {1, 2, 3, 4}, "a call inside a call");
        check(b.reg(IRQ_STATUS), IRQ_LIST, "none of these is an error");
    }
    {
        Bench b;
        // The example of section 5: a call after an origin draws the same parts again
        b.list({origin(10, 20, JUMP_CALL, 0x2000), origin(-5, -6, JUMP_CALL, 0x2000), one, end()});
        b.list({one, with(solid(2, 3, 1, 1), JUMP_RETURN)}, 0x2000);
        b.frame_go();
        check(places(b), {0x0014000B, 0x0017000C, 0xFFFAFFFC, 0xFFFDFFFD, 0xFFFAFFFC},
              "an origin is added, and replaces the one before");
        b.list({one, end()});
        b.frame_go();
        check(places(b), {1}, "each list starts at (0, 0)");
        b.list({origin(9, 9, SKIP), one, end()});
        b.frame_go();
        check(places(b), {1}, "a skipped origin");
        b.list({origin(32767, -32768), solid(1, -1, 1, 1), solid(-1, 1, 1, 1), end()});
        b.frame_go();
        check(places(b), {0x80007FFF, 0x80017FFE}, "sums stop at the largest value");
    }
    {
        Bench b;
        D bad = one;
        bad.w[W_CTRL] = 3;
        b.list({one, bad, two, end()});
        b.frame_go();
        check(places(b), {1}, "TYPE 3 ends the list");
        check(b.reg(IRQ_STATUS), IRQ_LIST | IRQ_LIST_ERR, "and is an error");
        b.write(IRQ_STATUS, 255);
        b.texels(TEX, Row(3, 0x00FF00));
        for (uint32_t f = 5; f < 8; f++) {
            D d = one;
            d.w[W_CTRL] = f << 8;
            b.list({d, solid(0, 0, 3, 1), end()});
            b.frame();
            check(b.row(0, 0, 4), {WHITE, WHITE, WHITE, BLACK}, "a format above 4 is clear");
            check(b.reg(IRQ_STATUS) & IRQ_LIST_ERR, IRQ_LIST_ERR, "and an error");
            b.write(IRQ_STATUS, 255);
        }
    }
    {
        Params p;
        p.max_sprites = 8;
        Bench b(16, 4, p);
        std::vector<D> l(8, one);
        l.push_back(end());
        b.list(l);
        b.frame_go();
        check(b.table().size(), 8, "MAX_SPRITES sprites");
        check(b.reg(IRQ_STATUS), IRQ_LIST, "are no error");
        l[8] = two;
        l.push_back(end());
        b.list(l);
        b.frame_go();
        check(b.table().size(), 8, "one more is left out");
        check(b.reg(IRQ_STATUS), IRQ_LIST | IRQ_LIST_ERR, "and is an error");
        b.write(IRQ_STATUS, 255);
        l.assign(31, with(one, SKIP));                      // 32 descriptors, 4 x MAX_SPRITES
        l.push_back(end());
        b.list(l);
        b.frame_go();
        check(b.reg(IRQ_STATUS), IRQ_LIST, "4 x MAX_SPRITES descriptors with the end");
        l[31] = with(one, SKIP);
        l.push_back(end());
        b.list(l);
        b.frame_go();
        check(b.reg(IRQ_STATUS), IRQ_LIST | IRQ_LIST_ERR, "one more");
        b.write(IRQ_STATUS, 255);
        b.list({origin(1, 1, JUMP_LINK, LIST)});
        b.frame_go();
        check(b.reg(IRQ_STATUS), IRQ_LIST | IRQ_LIST_ERR, "a list that never ends");
    }
    {
        Bench b;
        b.list({one, two, three, end()});
        b.frame_go(2);
        check(places(b), {1, 2}, "not loaded in time: what is there is shown");
        check(b.reg(IRQ_STATUS), IRQ_LIST | IRQ_LIST_ERR, "and an error");
        b.write(IRQ_STATUS, 255);
        b.bad_memory(LIST + 64 + 32, 1);
        b.frame_go();
        check(places(b), {1}, "loading stops at a read error");
        check(b.reg(IRQ_STATUS), IRQ_LIST | IRQ_BUS_ERR, "BUS_ERR");
    }
    {
        // Animation: 4 frames of 64 bytes, 2 screen frames each. FRAME is 1 for the first list.
        Bench b;
        D d = D(IDX8).at(0, 0).tex(1, 1, 8).set(W_ANIM_STEP, 64).set(W_ANIM, 2 << 8 | 1);
        b.list({d, end()});
        Row got;
        for (int i = 1; i <= 9; i++) { b.frame_go(); got.push_back(b.table()[0].w[W_TEX_ADR] - TEX); }
        check(got, {0, 64, 64, 128, 128, 192, 192, 0, 0}, "animation frames 0, 1, 1, 2, 2, 3, 3, 0, 0");
        b.list({d.set(W_ANIM, 7 << 8), end()});             // FRAME 10 to 26: 16 pictures at most
        got.clear();
        for (int i = 10; i <= 16; i++) { b.frame_go(); got.push_back((b.table()[0].w[W_TEX_ADR] - TEX) / 64); }
        check(got, {10, 11, 12, 13, 14, 15, 0}, "a log2 above 4 counts as 4");
        b.list({d.set(W_ANIM, 0), end()});
        b.frame_go();
        check(b.table()[0].w[W_TEX_ADR], TEX, "one frame: no animation");
    }
    group("lists");
}

//---------------------------------------------------------------------------------------
void boxes() {                                              // 6, rules 1 to 3
    Bench b(8, 4);
    b.write(BACKDROP, 0x000040);
    const uint32_t O = 0x000040, W = WHITE;
    b.show({solid(2, 1, 3, 2)});
    check(b.row(0), Row(8, O), "above a box");
    check(b.row(1), {O, O, W, W, W, O, O, O}, "its first line");
    check(b.row(2), {O, O, W, W, W, O, O, O}, "its last line");
    check(b.row(3), Row(8, O), "below it");
    b.show({solid(-2, -1, 3, 2), solid(6, 3, 5, 5)});
    check(b.row(0), {W, O, O, O, O, O, O, O}, "partly off the left and the top");
    check(b.row(1), Row(8, O), "the line after it");
    check(b.row(3), {O, O, O, O, O, O, W, W}, "partly off the right and the bottom");
    b.show({solid(-3, 0, 3, 4), solid(8, 0, 3, 4), solid(0, -4, 8, 4), solid(0, 4, 8, 4), solid(-3, 0, 4, 1),
            solid(7, 0, 9, 1)});
    check(b.row(0), {W, O, O, O, O, O, O, W}, "wholly off each side, and just not");
    check(b.find(0).size(), 2, "those off the screen aren't found");
    check(b.reg(STAT_LIST), 2u << 16 | 6, "STAT_LIST: 2 on a line, 6 loaded");
    b.show({solid(-500, -500, 1024, 1024)});
    check(b.row(0) == Row(8, W) && b.row(3) == Row(8, W), 1, "the largest box over the whole screen");
    // Texture smaller than the box: what is outside it isn't drawn
    b.show({solid(0, 0, 8, 4).tex(3, 2, 0)});
    check(b.row(1), {W, W, W, O, O, O, O, O}, "a texture smaller than its box");
    check(b.row(2), Row(8, O), "below the texture");
    // The line table moves those with WAVE, and nothing else
    b.shifts(0, {0, 1, -1, 7});
    b.show({solid(1, 0, 2, 4).wave()});
    check(b.row(0), {O, W, W, O, O, O, O, O}, "WAVE: a shift of 0");
    check(b.row(1), {O, O, W, W, O, O, O, O}, "one to the right");
    check(b.row(2), {W, W, O, O, O, O, O, O}, "one to the left");
    check(b.row(3), Row(8, O), "off the screen");
    check(b.find(3).size(), 0, "and not found there");
    b.show({solid(1, 0, 2, 4)});
    check(b.row(1), {O, W, W, O, O, O, O, O}, "without WAVE it stays");
    b.shifts(0, {-1024, 1023, 0x7FF, 0x800});
    b.show({solid(1024, 0, 2, 4).wave(), solid(-1023, 0, 1, 4).wave(), solid(3, 0, 1, 4).wave()});
    check(b.row(0), {W, W, O, O, O, O, O, O}, "the largest shift to the left brings one in");
    check(b.row(1), {W, O, O, O, O, O, O, O}, "and to the right");
    check(b.row(2), {O, O, W, O, O, O, O, O}, "7FFh is -1");
    check(b.row(3), {O, O, O, W, O, O, O, O}, "bit 11 doesn't count");
    b.texels(TEX, {0x111111, 0x222222, 0x333333});
    b.shifts(0, {-1, 2});
    b.show({D(ARGB8888).box(3, 2).tex(3, 1, 0).steps(16, 0, 0, 0, 8, 8).wave()});
    check(b.row(0), {0x222222, 0x333333, O, O, O, O, O, O}, "its texture goes with it, off the left");
    check(b.row(1), {O, O, 0x111111, 0x222222, 0x333333, O, O, O}, "and in from there");
    // A shift is taken over when the line's search begins, two lines before it is shown
    b.shifts(0, {0, 0, 0, 0});
    b.list({solid(0, 0, 1, 4).wave(), end()});
    b.frame_go();
    b.line_go(-2);
    b.line_go(-1);
    b.shifts(0, {4, 4, 4, 4});
    for (int n = 0; n < 4; n++) b.line_go(n);
    check(b.row(0)[0] == W && b.row(1)[0] == W && b.row(2)[4] == W && b.row(3)[4] == W, 1, "a shift counts from two lines on");
    // Windows: the border is inside
    b.write(WIN0_MIN + 8, 1u << 16 | 2);                    // window 1: (2, 1) to (5, 2)
    b.write(WIN0_MAX + 8, 2u << 16 | 5);
    b.show({solid(0, 0, 8, 4, 0x808080, 16, WIN_EN | 1u << WIN_SHIFT)});
    check(b.row(0), Row(8, O), "above the window");
    check(b.row(1), {O, O, W, W, W, W, O, O}, "the window's first line");
    check(b.row(2), {O, O, W, W, W, W, O, O}, "the window's last line");
    check(b.row(3), Row(8, O), "below the window");
    b.show({solid(0, 0, 8, 4, 0x808080, 16, WIN_EN | WIN_OUT | 1u << WIN_SHIFT)});
    check(b.row(0), Row(8, W), "WIN_OUT above the window");
    check(b.row(1), {W, W, O, O, O, O, W, W}, "WIN_OUT beside it");
    b.show({solid(0, 0, 8, 4, 0x808080, 16, 1u << WIN_SHIFT)});
    check(b.row(0), Row(8, W), "no window without WIN_EN");
    b.write(WIN0_MIN + 8, 6);                               // ends before it starts
    b.show({solid(0, 0, 8, 4, 0x808080, 16, WIN_EN | 1u << WIN_SHIFT)});
    check(b.row(1), Row(8, O), "a window that ends before it starts holds nothing");
    // A mesh goes by the screen's dots, not the box's
    b.show({solid(1, 0, 6, 2, 0x808080, 16, MESH)});
    check(b.row(0), {O, O, W, O, W, O, W, O}, "MESH on an even line");
    check(b.row(1), {O, W, O, W, O, W, O, O}, "MESH on an odd line");
    group("boxes, windows and mesh");
}

//---------------------------------------------------------------------------------------
void formats() {                                            // 5, 7 step 1
    const uint32_t R = 0xFF0000, G = 0x00FF00, B = 0x0000FF, Y = 0xFFFF00;
    Bench b(8, 4);
    b.colors(0, {0x10111111, 0x10000000 | R, 0x10000000 | G, 0x10000000 | B, 0x10000000 | Y});
    b.bytes(TEX, {0x21, 0x43, 0x10, 0x02});
    b.show({D(IDX4).box(8, 1).tex(8, 1, 8)});
    check(b.row(0), {R, G, B, Y, BLACK, R, G, BLACK}, "IDX4: texel 0 in the low half, index 0 clear");
    b.show({D(IDX4 | KEY_OFF).box(8, 1).tex(8, 1, 8)});
    check(b.row(0), {R, G, B, Y, 0x111111, R, G, 0x111111}, "KEY_OFF draws colour 0");
    b.bytes(TEX, {1, 0, 16, 17, 255});
    b.colors(16, {0x10160000, 0x10170000});
    b.colors(255, {0x100000FE});
    b.show({D(IDX8).box(5, 1).tex(5, 1, 8)});
    check(b.row(0, 0, 5), {R, BLACK, 0x160000, 0x170000, 0xFE}, "IDX8: only index 0 is clear, not 16");
    b.colors(1008 + 1, {0x10000099});                       // bank 63, index 1
    b.colors(17, {0x10001700});
    b.bytes(TEX, {1, 33});                                  // 1008 + 33 = 1041, and 1041 - 1024 = 17
    b.show({D(IDX8).box(2, 1).tex(2, 1, 8).bank(63)});
    check(b.row(0, 0, 2), {0x99, 0x1700}, "banks, and entries modulo 1,024");
    b.colors(1, {0x08FF0000, 0x1F646464, 0x00FFFFFF, 0x20FFFFFF});
    b.bytes(TEX, {1, 2, 3, 4});
    b.show({D(IDX8).box(4, 1).tex(4, 1, 8)});
    check(b.row(0, 0, 4), {0x800000, 0x646464, BLACK, BLACK}, "an entry's alpha: 8, above 16, 0, ADD with 0");

    // 1555: 0x7C00 is red, bit 15 opaque; 5 bits widened: 1 -> 8, 16 -> 132, 31 -> 255
    b.poke32(TEX, 0x7FFFu << 16 | 0xFC00);
    b.poke32(TEX + 4, (0x8000u | 1 << 10 | 16 << 5 | 31) << 16 | 0x83E0);
    b.show({D(ARGB1555).box(4, 1).tex(4, 1, 8)});
    check(b.row(0, 0, 4), {R, BLACK, G, 0x0884FF}, "ARGB1555");
    // 8888: A, and one more from 0x80 on, of 256; so white over black comes to A itself
    b.write(BACKDROP, 0);
    Row t = {0x00FFFFFF, 0x01FFFFFF, 0x40FFFFFF, 0x7FFFFFFF, 0x80FFFFFF, 0xFEFFFFFF, 0xFF123456};
    for (size_t i = 0; i < t.size(); i++) b.poke32(TEX + 4 * uint32_t(i), t[i]);
    b.show({D(ARGB8888).box(7, 1).tex(7, 1, 32)});
    // 255 x 1/256 = 0.996, 64/256: 63.75, 127/256: 126.5, 129/256: 128.5, 255/256: 254.0
    check(b.row(0, 0, 7), {BLACK, grey(1), grey(64), grey(127), grey(128), grey(254), 0x123456}, "ARGB8888 and its alpha");
    b.show({D(SOLID).box(3, 1).tex(3, 1, 0).set(W_TEX_ADR, 0xFFFFFFF8), D(SOLID).at(3, 0).box(1, 1).color(16, 0x804020)});
    check(b.row(0, 0, 5), {WHITE, WHITE, WHITE, 0xFF8040, BLACK}, "SOLID is white, and takes its colour from TINT");

    // Rows: the next row's place, the low bits of the address and the row's length don't count
    b.colors(1, {0x10000000 | R, 0x10000000 | G, 0x10000000 | B, 0x10000000 | Y});
    b.bytes(TEX, {1, 2, 0, 0, 0, 0, 0, 0, 9, 9, 9, 9, 9, 9, 9, 9, 3, 4});
    b.show({D(IDX8).box(2, 2).tex(2, 2, 16 + 7, TEX + 7)});
    check(b.row(0, 0, 3), {R, G, BLACK}, "a texture in rows, its first");
    check(b.row(1, 0, 3), {B, Y, BLACK}, "and its second, 16 bytes on");
    // Flips
    b.show({D(IDX8 | HFLIP).box(2, 2).tex(2, 2, 16)});
    check(b.row(0, 0, 2), {G, R}, "HFLIP");
    b.show({D(IDX8 | VFLIP).box(2, 2).tex(2, 2, 16)});
    check(b.row(0, 0, 2), {B, Y}, "VFLIP");
    b.show({D(IDX8 | HFLIP | VFLIP).box(2, 2).tex(2, 2, 16)});
    check(b.row(0, 0, 2), {Y, B}, "both");
    group("formats");

    // Blocks: 32 bytes hold 8 x 8, 8 x 4, 4 x 4 or 4 x 2 texels. One texel is set in each
    // case: (u, v) = (9, 9) with 64 bytes a row of blocks, and where it lies is worked out here.
    Bench c(16, 16);
    c.colors(1, {0x10000000 | R});
    struct { uint32_t format; uint32_t at; int bytes; uint32_t v; int row; } k[] = {
        {IDX4, 1 * 64 + 1 * 32 + 1 * 4 + 0, 1, 0x10, 64},           // block (1, 1), texel (1, 1): byte 4, high half
        {IDX8, 2 * 64 + 1 * 32 + 1 * 8 + 1, 1, 0x01, 64},           // block (1, 2), texel (1, 1)
        {ARGB1555, 2 * 128 + 2 * 32 + (1 * 4 + 1) * 2, 2, 0xFC00, 128},     // block (2, 2), texel (1, 1)
        {ARGB8888, 4 * 128 + 2 * 32 + (1 * 4 + 1) * 4, 4, 0xFFFF0000, 128}, // block (2, 4), texel (1, 1)
    };
    for (const auto& i : k) {
        for (uint32_t a = 0; a < 1024; a++) c.poke8(TEX + a, 0);
        for (int n = 0; n < i.bytes; n++) c.poke8(TEX + i.at + n, uint8_t(i.v >> 8 * n));
        c.show({D(i.format | BLOCK).box(16, 16).tex(16, 16, i.row + 31, TEX + 24)});
        Row want(256, BLACK);
        want[9 * 16 + 9] = R;
        check(c.picture(), want, "a texel in blocks");
    }
    group("blocks");
}

//---------------------------------------------------------------------------------------
void scaling() {                                            // 5, 6 rule 4
    Bench b(16, 8);
    Row t;                                                  // texel (u, v) is u + 16 v + 1, as blue
    for (int i = 0; i < 64; i++) b.poke32(TEX + 4 * uint32_t(i), 0xFF000000 | uint32_t(i % 8 + 16 * (i / 8) + 1));
    auto sprite = [](int bw, int bh, uint32_t bits = 0) { return D(ARGB8888 | bits).box(bw, bh).tex(8, 8, 32); };
    // Even scaling: dot i of N takes texel floor((2i + 1) W / 2N)
    b.show({sprite(16, 1).steps(8, 0, 0, 16, 4, 8)});
    check(b.row(0), {1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8}, "8 texels onto 16 dots");
    b.show({sprite(4, 1).steps(32, 0, 0, 16, 16, 8)});
    check(b.row(0, 0, 5), {2, 4, 6, 8, 0}, "8 texels onto 4 dots: 1, 3, 5, 7");
    // 5 dots from 3 texels: A = 3 x 65536 / 5 = 39322, U0 = 19661; floor((2i + 1) 3 / 10) = 0 0 1 2 2
    b.show({D(ARGB8888 | AFFINE).box(5, 1).tex(3, 1, 32).set(W_A, 39322).set(W_D, 65536).set(W_U0, 19661).set(W_V0, 32768)});
    check(b.row(0, 0, 6), {1, 1, 2, 3, 3, 0}, "3 texels onto 5 dots");
    b.show({D(ARGB8888 | AFFINE | HFLIP).box(5, 1).tex(3, 1, 32).set(W_A, 39322).set(W_D, 65536).set(W_U0, 19661).set(W_V0, 32768)});
    check(b.row(0, 0, 6), {3, 3, 2, 1, 1, 0}, "a flip keeps the same places");
    b.show({sprite(1, 4).steps(16, 0, 0, 32, 8, 16)});      // X and Y apart: rows 1, 3, 5, 7
    check({b.row(0)[0], b.row(1)[0], b.row(2)[0], b.row(3)[0]}, {17, 49, 81, 113}, "down in Y alone");
    // Turned by 90 degrees (5): A = 0, B = 1, C = -1, D = 0; U0 = 4 - 7/2, V0 = 4 + 7/2
    b.show({sprite(8, 8).steps(0, 16, -16, 0, 8, 120)});
    check(b.row(0, 0, 8), {113, 97, 81, 65, 49, 33, 17, 1}, "a quarter turn: the first column from below");
    check(b.row(7, 0, 8), {120, 104, 88, 72, 56, 40, 24, 8}, "and the last");
    b.show({sprite(8, 8).steps(-16, 0, 0, -16, 120, 120)});
    check(b.row(0, 0, 8), {120, 119, 118, 117, 116, 115, 114, 113}, "a half turn, with negative steps");
    b.show({sprite(8, 2).steps(16, 8, 0, 16, 8, 8)});       // slanted: half a texel a line
    check(b.row(1, 0, 8), {18, 19, 20, 21, 22, 23, 24, 0}, "a slant: 0.5 + 0.5 is texel 1");
    // Rounding down, also below 0: U from -1.5 in steps of 0.5
    b.show({sprite(8, 1).steps(8, 0, 0, 16, -24, 8)});
    check(b.row(0, 0, 8), {0, 0, 0, 1, 1, 2, 2, 3}, "texels left of the texture aren't drawn");
    // The ends of the range: -32 and just under 32; a 22-bit step, so 0x00200000 is -32
    b.show({D(ARGB8888 | AFFINE).box(2, 1).tex(8, 8, 32).set(W_A, 0x00200000).set(W_U0, 33 << 16).set(W_V0, 0)});
    check(b.row(0, 0, 2), {0, 2}, "a step of -32: texels 33 and 1");
    b.show({D(ARGB8888 | AFFINE).box(2, 1).tex(8, 8, 32).set(W_A, 0x001FFFFF).set(W_U0, 0xFFE10001).set(W_V0, 0)});
    check(b.row(0, 0, 2), {0, 2}, "a step of 32 - 1/65536 from -31 + 1/65536");
    // The largest sums stay exact: -32 x 1023 x 2 and the lowest U0 end up at 0 by WRAP
    b.show({D(ARGB8888 | AFFINE | WRAP).at(-1023, 0).box(1024, 1).tex(8, 8, 32).set(W_A, 0xFFE00000)
                .set(W_U0, 0x80000000 | 3 << 16).set(W_V0, 0)});
    check(b.row(0, 0, 2), {4, 0}, "sums past 32 bits: -32768 + 3 - 32 x 1023, its low three bits 3");
    // WRAP
    b.show({D(ARGB8888 | WRAP).box(12, 1).tex(8, 8, 32)});
    check(b.row(0, 0, 13), {1, 2, 3, 4, 5, 6, 7, 8, 1, 2, 3, 4, 0}, "WRAP");
    b.show({sprite(4, 1, WRAP | HFLIP).steps(16, 0, 0, 16, -24, 8)});    // u = -2 (6), 7, 0, 1
    check(b.row(0, 0, 4), {2, 1, 8, 7}, "WRAP below 0, then the flip");
    b.show({sprite(1, 8, WRAP).steps(16, 0, 0, 32, 8, 16)});
    check(b.row(5, 0, 1), {49}, "WRAP down: row 11 is row 3");
    // Without AFFINE the matrix is ignored
    D d = sprite(3, 1);
    for (int i = W_A; i <= W_V0; i++) d.w[i] = 0x55555555;
    b.show({d});
    check(b.row(0, 0, 4), {1, 2, 3, 0}, "words 8 to 13 without AFFINE");
    // A turned SOLID box: its size counts
    b.show({D(SOLID).box(8, 4).tex(4, 8, 0).steps(0, 16, -16, 0, 8, 120)});
    check(b.row(3, 0, 9), {WHITE, WHITE, WHITE, WHITE, WHITE, WHITE, WHITE, WHITE, BLACK}, "a turned SOLID sprite");
    group("scaling and turning");
}

//---------------------------------------------------------------------------------------
void smooth() {                                             // 6, 7 step 2
    Bench b(16, 8);
    // Texels 0, 100, 200, 60 (grey) over 20, 40, 80, 255
    b.texels(TEX, {grey(0), grey(100), grey(200), grey(60), grey(20), grey(40), grey(80), grey(255)});
    const uint32_t F = ARGB8888 | SMOOTH;
    auto sprite = [&](int bw, int bh, uint32_t bits = 0) { return D(F | bits).box(bw, bh).tex(4, 2, 16); };
    b.show({sprite(4, 2)});
    check(b.row(0, 0, 5), {grey(0), grey(100), grey(200), grey(60), 0}, "size 1, upright: as without SMOOTH");
    check(b.row(1, 0, 5), {grey(20), grey(40), grey(80), grey(255), 0}, "and its second row");
    // Twice as wide with EDGE: U = i/2 + 1/4, so a dot is 3/4 one texel and 1/4 the other
    b.show({sprite(8, 1, EDGE).steps(8, 0, 0, 16, 4, 8)});
    check(b.row(0, 0, 9), {grey(0), grey(25), grey(75), grey(125), grey(175), grey(165), grey(95), grey(60), 0},
          "size 2 with EDGE: 0, 25, 75, 125, 175, 165, 95, 60");
    // Without EDGE there is a clear texel on both sides: 1/4 of it at the ends, over white
    b.write(BACKDROP, WHITE);
    b.show({sprite(10, 1).at(1, 0).steps(8, 0, 0, 16, -4, 8)});     // from a dot further left
    // U = -1/4: weight 1/4 on texel 0 (0), 3/4 clear: 255 x 3/4 = 191.25
    // U = 1/4: 3/4 on texel 0, 1/4 clear: 255 / 4 = 63.75; the far end 60 x 3/4 + 63.75 = 108.75
    check(b.row(0, 0, 13), {WHITE, grey(191), grey(64), grey(25), grey(75), grey(125), grey(175), grey(165), grey(95),
                            grey(109), grey(206), WHITE, WHITE}, "size 2 with soft edges");
    b.write(BACKDROP, 0);
    // Half size: the mean of 2 x 2. (0 + 100 + 20 + 40) / 4 = 40, (200 + 60 + 80 + 255) / 4 = 148.75
    b.show({sprite(2, 1).steps(32, 0, 0, 32, 16, 16)});
    check(b.row(0, 0, 3), {grey(40), grey(149), 0}, "half size: the mean of four");
    // One place by hand on both axes: fx = 64, fy = 192 between texels 1, 2 and rows 0, 1:
    // 100 x 3/16 + 200 x 1/16 + 40 x 9/16 + 80 x 3/16 = 18.75 + 12.5 + 22.5 + 15 = 68.75
    b.show({sprite(1, 1).steps(16, 0, 0, 16, 28, 20)});
    check(b.row(0, 0, 1), {grey(69)}, "weights 3/16, 1/16, 9/16, 3/16");
    // Only 8 bits of the fraction count: 1/2 + 255/65536 is no step yet
    b.show({sprite(1, 1).steps(0, 0, 0, 0, 8, 8).set(W_U0, 0x80FF)});
    check(b.row(0, 0, 1), {grey(0)}, "the ninth bit of the fraction");
    b.texels(TEX + 0x100, {grey(0), grey(255)});
    b.show({D(F).box(1, 1).tex(2, 1, 8, TEX + 0x100).set(W_CTRL, F | AFFINE).set(W_U0, 0x8100).set(W_V0, 0x8000)});
    check(b.row(0, 0, 1), {grey(1)}, "1/256 of 255");
    // Flips and WRAP act on each texel: repeated, texel 3 has texel 0 beside it
    b.show({sprite(8, 1, EDGE | HFLIP).steps(8, 0, 0, 16, 4, 8)});
    check(b.row(0, 0, 8), {grey(60), grey(95), grey(165), grey(175), grey(125), grey(75), grey(25), grey(0)}, "HFLIP");
    b.show({sprite(8, 1, WRAP).steps(8, 0, 0, 16, 4, 8)});
    check(b.row(0, 0, 8), {grey(15), grey(25), grey(75), grey(125), grey(175), grey(165), grey(95), grey(45)},
          "WRAP: 1/4 of 60 at the left, 3/4 of 60 at the right");
    b.show({sprite(1, 2, EDGE | VFLIP).steps(0, 0, 0, 8, 8, 4)});   // rows 20, 0: V = 1/4 and 3/4
    check({b.row(0)[0], b.row(1)[0]}, {grey(20), grey(15)}, "VFLIP between the rows");
    // With EDGE a dot whose nearest texel is outside isn't drawn; without, it still can be
    b.write(BACKDROP, 0x000040);
    b.show({sprite(3, 1, EDGE).steps(8, 0, 0, 16, -12, 8)});        // U = -3/4, -1/4, 1/4
    check(b.row(0, 0, 3), {0x40, 0x40, 0}, "EDGE ends at the texture");
    b.show({sprite(3, 1).steps(8, 0, 0, 16, -12, 8)});
    // -3/4: beyond the soft edge. -1/4: 1/4 black, blue 64 x 3/4 = 48. 1/4: 3/4 black, 16
    check(b.row(0, 0, 3), {0x40, 0x30, 0x10}, "a soft edge reaches half a texel out");
    b.write(BACKDROP, 0);
    // No dark rim: a clear texel thins its neighbour and leaves its colour alone. The clear
    // texel is black, or bright green: neither shows
    b.write(BACKDROP, 0x808080);
    b.poke32(TEX + 0x200, 0xFFFF0000);
    b.poke32(TEX + 0x204, 0x00000000);
    b.poke32(TEX + 0x208, 0x0000FF00);
    const uint32_t half = 0xC04040;                         // 255/2 + 128/2 = 191.5, 64, 64
    b.show({D(F).box(1, 1).tex(2, 1, 8, TEX + 0x200).steps(0, 0, 0, 0, 16, 8)});
    check(b.row(0, 0, 1), {half}, "half red, half clear black");
    b.poke32(TEX + 0x204, 0x0000FF00);
    b.show({D(F).box(1, 1).tex(2, 1, 8, TEX + 0x200).steps(0, 0, 0, 0, 16, 8)});
    check(b.row(0, 0, 1), {half}, "half red, half clear green");
    // The palette comes before the filter: between indices 1 (red) and 3 (blue) there is no 2 (green)
    b.write(BACKDROP, 0);
    b.colors(1, {0x10FF0000, 0x1000FF00, 0x100000FF});
    b.bytes(TEX + 0x300, {1, 3});
    b.show({D(IDX8 | SMOOTH).box(1, 1).tex(2, 1, 8, TEX + 0x300).steps(0, 0, 0, 0, 16, 8)});
    check(b.row(0, 0, 1), {0x800080}, "colours are mixed, not indices");
    // A black and white pattern of single dots gives even grey at half size (13)
    b.texels(TEX + 0x400, {0xFF000000, WHITE, 0xFF000000, WHITE});
    b.texels(TEX + 0x410, {WHITE, 0xFF000000, WHITE, 0xFF000000});
    b.show({D(F).box(2, 1).tex(4, 2, 16, TEX + 0x400).steps(32, 0, 0, 32, 16, 16)});
    check(b.row(0, 0, 2), {grey(128), grey(128)}, "a pattern of single dots at half size");
    // An even opaque colour stays exact, wherever the dots fall
    b.write(BACKDROP, 0xABCDEF);
    b.texels(TEX + 0x500, Row(16, 0x123456));
    b.show({D(F | WRAP | AFFINE).box(16, 8).tex(4, 4, 16, TEX + 0x500).set(W_A, 47319).set(W_B, 31234)
                .set(W_C, uint32_t(-31234)).set(W_D, 47319).set(W_U0, 12345).set(W_V0, 54321)});
    check(b.picture(), Row(128, 0x123456), "an even colour, turned and smooth");
    // A turned SOLID sprite has soft edges as well: half of its edge row
    b.write(BACKDROP, 0);
    b.show({D(SOLID | SMOOTH).box(3, 1).tex(1, 1, 0).steps(8, 0, 0, 16, 0, 8)});
    check(b.row(0, 0, 3), {grey(128), WHITE, grey(128)}, "SOLID with soft edges");
    group("smooth");
}

//---------------------------------------------------------------------------------------
void blending() {                                           // 7, steps 3 to 5
    Bench b(8, 2);
    const uint32_t BACK = 0x64C814;                         // 100, 200, 20
    b.write(BACKDROP, BACK);
    b.texels(TEX, {0x3C5AFF});                              // 60, 90, 255
    auto one = [](int alpha, uint32_t tint = 0x808080, uint32_t bits = 0) {
        return D(ARGB8888 | bits).tex(1, 1, 8).color(alpha, tint);
    };
    auto see = [&](const std::vector<D>& l, uint32_t want, const char* what) { check(b.show(l).row(0)[0], want, what); };
    // The table of section 7
    see({one(8)}, 0x50918A, "PS1 mode 0, B/2 + F/2: 80, 145, 137.5");
    see({one(16, 0x808080, ADD)}, 0xA0FFFF, "PS1 mode 1, B + F: 160, 255, 255");
    see({one(4, 0x808080, ADD)}, 0x73DF54, "PS1 mode 3, B + F/4: 115, 222.5, 83.75");
    see({one(8, 0)}, 0x32640A, "a shadow: TINT 0, ALPHA 8");
    see({solid(0, 0, 8, 2, 0, 12)}, 0x193205, "a fade to black, three quarters done");
    see({solid(0, 0, 8, 2, 0x808080, 4)}, 0x8BD64F, "a fade to white, a quarter done: 138.75, 213.75, 78.75");
    see({one(16)}, 0x3C5AFF, "opaque");
    see({one(0)}, BACK, "ALPHA 0");
    see({one(31)}, 0x3C5AFF, "an ALPHA above 16 counts as 16");
    // Tint: Q = min(255 S, (P T + 64) >> 7)
    see({one(16, 0x40FF00)}, 0x1EB300, "TINT 40h halves, FFh nearly doubles, 0 is black: 30, 179.3, 0");
    see({one(16, 0xFFFFFF)}, 0x78B3FF, "a tint stops at 255: 119.5, 179.3, 255");
    // MIX: so many eighths of the way to TINT, and 7 all of it
    see({one(16, 0xFFFFFF).mix(2)}, 0x6D83FF, "a quarter of the way to white: 108.75, 131.25, 255");
    see({one(16, 0x204000).mix(6)}, 0x274740, "three quarters of the way to 204000h: 39, 70.5, 63.75");
    see({one(16, 0xFF8001).mix(7)}, 0xFF8001, "MIX 7: TINT itself");
    see({one(16, 0).mix(1)}, 0x354FDF, "an eighth darker: 52.5, 78.75, 223.1");
    see({one(8, 0xFF0000).mix(7)}, 0xB2640A, "its ALPHA counts as before: 177.5, 100, 10");
    see({one(16, 0x202020, ADD).mix(7)}, 0x84E834, "with ADD as well: + 32");
    see({D(ARGB8888).tex(1, 1, 8, TEX + 0x80).color(16, 0xFF0000).mix(7)}, BACK, "a clear texel stays clear");
    // Front to back: the first opaque dot settles it
    see({solid(0, 0, 1, 1, 0x800000), one(16), one(16, 0x808080, ADD)}, 0xFF0000, "nothing shows behind an opaque dot");
    see({solid(0, 0, 1, 1, 0x800000, 8), solid(0, 0, 1, 1, 0x000080, 8)}, 0x993245, "red over blue: 152.5, 50, 68.75");
    see({solid(0, 0, 1, 1, 0x000080, 8), solid(0, 0, 1, 1, 0x800000, 8)}, 0x593285, "blue over red: 88.75, 50, 132.5");
    see({one(8, 0x808080, ADD), one(16)}, 0x5A87FF, "additive over opaque: 90, 135, 255");
    // Colours that act on what is beneath: palette entries with an alpha, or ADD
    b.colors(1, {0x08000000, 0x28404040, 0x30FFFFFF, 0x10FF8000});
    auto idx = [](uint32_t adr, uint32_t bits = 0) { return D(IDX8 | bits).tex(1, 1, 8, adr); };
    b.bytes(TEX + 0x40, {1, 0, 0, 0, 0, 0, 0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 3});
    see({idx(TEX + 0x40)}, 0x32640A, "the Mega Drive's shadow: black, alpha 8");
    see({idx(TEX + 0x48)}, 0x84E834, "a grey entry with ADD, alpha 8: + 32");
    see({idx(TEX + 0x50)}, WHITE, "a white entry with ADD");
    see({idx(TEX + 0x48), solid(0, 0, 1, 1, 0x800000)}, 0xFF2020, "ADD in an entry covers nothing");
    // Between an additive texel and a covering one, half each: covers half, adds half of the light
    b.bytes(TEX + 0x60, {4, 2});                            // FF8000 opaque, 404040 ADD alpha 8
    b.show({D(IDX8 | SMOOTH).tex(2, 1, 8, TEX + 0x60).steps(0, 0, 0, 0, 16, 8)});
    // C = (255, 128, 0) / 2 + 64 x 1/2 x 1/2 = 143.5, 80, 16; K = 128: + 50, 100, 10
    check(b.row(0)[0], 0xC2B41A, "a filter between a covering and an additive texel");
    // The formulas by themselves, step by step
    Texel four[4] = {{{200, 100, 0}, 256, false}, {{0, 0, 0}, 0, false}, {{200, 100, 0}, 256, false}, {{0, 0, 0}, 0, false}};
    Filtered f = filter(four, 128, 0);
    check({uint32_t(f.p[0]), uint32_t(f.p[1]), uint32_t(f.p[2]), uint32_t(f.s), uint32_t(f.v)},
          {25600, 12800, 0, 128, 128}, "filter: P = 200 x 128, S = V = 128");
    const Texel w = {{255, 255, 255}, 256, false}, clear = {{0, 0, 0}, 0, false};
    const Texel far[4] = {clear, clear, clear, w};          // 1/65536 of 255 x 256, rounded: 0.996
    f = filter(far, 1, 1);
    check({uint32_t(f.p[0]), uint32_t(f.s)}, {1, 0}, "filter: P is rounded");
    const Filtered half = filter(far, 128, 1), less = filter(far, 127, 1);  // 128 and 127 of 65536, times 256
    check({uint32_t(half.s), uint32_t(half.v), uint32_t(less.s), uint32_t(less.v)}, {1, 1, 0, 0},
          "filter: S and V are rounded");
    Dot e = Dot();
    const Filtered low = {{255, 253, 0}, 256, 256};         // times 40h: 127.5 and 126.5
    compose(e, low, 0x404040, 16, false);
    check({uint32_t(e.c[0]), uint32_t(e.c[1])}, {1, 0}, "tint: Q is rounded, 128 and 127 of 256");
    four[0].add = true;
    f = filter(four, 0, 0);
    check({uint32_t(f.p[0]), uint32_t(f.s), uint32_t(f.v)}, {51200, 256, 0}, "filter: an additive texel covers nothing");
    Dot d = Dot();
    compose(d, filter(four, 0, 128), 0x808080, 16, false);  // half additive, half covering
    check({uint32_t(d.c[0]), uint32_t(d.c[1]), uint32_t(d.k)}, {200, 100, 128}, "compose: C and K");
    check(mix(d, WHITE), 0xFFE480, "mix: 200 + 127.5 stops at 255, 100 + 127.5, 127.5");
    compose(d, filter(four, 0, 0), 0x808080, 8, false);     // an additive texel at half, under K = 128
    check({uint32_t(d.c[0]), uint32_t(d.c[1]), uint32_t(d.k)}, {250, 125, 128}, "compose: + 200 / 4, + 100 / 4");
    group("blending");
}

//---------------------------------------------------------------------------------------
void layers() {                                             // 7: priority, collision
    Params p;
    p.bg_in = true;
    Bench b(8, 2, p);
    for (int x = 0; x < 8; x++) b.background(x, 0, 0x204060, x);    // priorities 0 to 7
    const uint32_t B = 0x204060, W = WHITE;
    b.write(BACKDROP, 0xFF00FF);
    b.show({solid(0, 0, 8, 1, 0x808080, 16, 3u << PRI_SHIFT)});
    check(b.row(0), {W, W, W, W, B, B, B, B}, "PRI 3 wins a tie, and loses above it");
    check(b.row(1), Row(8, BLACK), "an incoming background takes BACKDROP's place");
    b.show({solid(0, 0, 8, 1, 0x808080, 8, 3u << PRI_SHIFT)});
    check(b.row(0, 3, 2), {0x90A0B0, B}, "half see-through over it: 143.5, 159.5, 175.5; and behind it");
    // PRI 1 before PRI 6: at a dot the first one's PRI holds, and the other isn't drawn there
    b.show({solid(0, 0, 4, 1, 0x808080, 8, 1u << PRI_SHIFT), solid(0, 0, 8, 1, 0x800000, 16, 6u << PRI_SHIFT)});
    check(b.row(0), {0x90A0B0, 0x90A0B0, B, B, 0xFF0000, 0xFF0000, 0xFF0000, B}, "sprites of two priorities");
    b.show({solid(0, 0, 8, 1, 0x808080, 0, 1u << PRI_SHIFT), solid(0, 0, 8, 1, 0x800000, 16, 6u << PRI_SHIFT)});
    check(b.row(0, 0, 8), {0xFF0000, 0xFF0000, 0xFF0000, 0xFF0000, 0xFF0000, 0xFF0000, 0xFF0000, B},
          "a sprite with ALPHA 0 takes no part in it");
    b.poke32(TEX, 0);
    b.show({D(ARGB8888 | 1u << PRI_SHIFT).box(8, 1).tex(8, 1, 32), solid(0, 0, 8, 1, 0x800000, 16, 6u << PRI_SHIFT)});
    check(b.row(0, 6, 2), {0xFF0000, B}, "nor does a clear dot");
    b.show({solid(0, 0, 8, 1, 0x808080, 16, 0u), solid(0, 0, 8, 1, 0x800000, 16, 7u << PRI_SHIFT)});
    check(b.row(0), {W, B, B, B, B, B, B, B}, "a dot covered whole keeps the first one's PRI");
    b.write(CTRL, 0);
    b.show({solid(0, 0, 8, 1, 0x808080, 16, 7u << PRI_SHIFT)});
    check(b.row(0), Row(8, B), "switched off, the background alone");
    b.write(CTRL, 1);
    // A scene's backgrounds lie over each other, each with its own priority
    Image image;
    Bmp far, near;
    far.w = 3; far.h = near.h = 1; near.w = 4;
    far.dots = {0xFF000011, 0xFF000022, 0xFF000033};
    near.dots = {0xFFAA0000, 0x00BB0000, 0x7FCC0000, 0x80DD0000};
    image.behind(far, 1);
    image.behind(near, 5);
    image.apply(b);
    check({b.back(0, 0), b.back(1, 0), b.back(2, 0), b.back(3, 0)}, {0x5AA0000, 0x1000022, 0x1000033, 0x5DD0000},
          "layers of a scene's background");
    group("priority");

    // Collision: pairs 11 12 13 14 22 23 24 33 34 44 in bits 0 to 9
    Bench c(8, 2);
    auto g = [](int x, int y, int n, uint32_t bits = 0) { return solid(x, y, 1, 1, 0x808080, 16, uint32_t(n) << COLL_SHIFT | bits); };
    const int pair[10][2] = {{1, 1}, {1, 2}, {1, 3}, {1, 4}, {2, 2}, {2, 3}, {2, 4}, {3, 3}, {3, 4}, {4, 4}};
    for (int i = 0; i < 10; i++) {
        c.show({g(3, 0, pair[i][0]), g(3, 0, pair[i][1])});
        check(c.reg(COLLISION), 1u << i, "a pair of groups");
        c.show({g(3, 0, pair[i][1]), g(3, 0, pair[i][0])});
        check(c.reg(COLLISION), 1u << i, "the other way round");
    }
    check(c.reg(IRQ_STATUS) & IRQ_COLL, IRQ_COLL, "COLL");
    c.write(IRQ_STATUS, 255);
    c.show({g(3, 0, 1), g(4, 0, 2), g(3, 1, 3), g(5, 0, 0), g(5, 0, 0), g(6, 0, 5), g(6, 0, 5)});
    check(c.reg(COLLISION), 0, "side by side, on other lines, or in no group");
    check(c.reg(IRQ_STATUS) & IRQ_COLL, 0, "no COLL");
    c.show({g(3, 0, 1), g(3, 0, 2), g(3, 0, 4)});
    check(c.reg(COLLISION), 1 << 1 | 1 << 3 | 1 << 6, "three at one dot: 12, 14 and 24");
    c.show({g(3, 0, 1), solid(0, 0, 8, 2), g(3, 0, 2)});
    check(c.reg(COLLISION), 2, "a hidden dot counts");
    c.show({g(3, 0, 1), g(3, 0, 2, MESH)});                 // 3 + 0 is odd
    check(c.reg(COLLISION), 0, "a dot the mesh leaves out doesn't");
    c.show({g(3, 0, 1), solid(3, 0, 1, 1, 0, 0, 2u << COLL_SHIFT)});
    check(c.reg(COLLISION), 2, "an invisible sprite, ALPHA 0, still counts");
    c.show({g(3, 0, 1), g(3, 0, 2, 1u << PRI_SHIFT)});
    check(c.reg(COLLISION), 2, "nor does priority matter");
    // Smooth: only the nearest texel decides. A single texel at double size covers four dots,
    // two of them soft: U = -1/4, 1/4, 3/4, 5/4
    for (int x = 0; x < 4; x++) {
        c.show({D(SOLID | SMOOTH | 1u << COLL_SHIFT).box(4, 1).tex(1, 1, 0).steps(8, 0, 0, 16, -4, 8), g(x, 0, 2)});
        check(c.reg(COLLISION), x == 1 || x == 2 ? 2 : 0, "a soft edge doesn't collide");
    }
    c.frame_go();
    check(c.reg(COLLISION), 0, "COLLISION holds the last whole frame");
    group("collision");
}

//---------------------------------------------------------------------------------------
void limits() {                                             // 11
    Params p;
    p.line_sprites = 8;
    Bench b(16, 4, p);
    std::vector<D> l;
    for (int i = 0; i < 10; i++) l.push_back(solid(i, 1, 1, 2));
    l.insert(l.begin(), solid(-9, 1, 9, 2));                // off the screen: doesn't count
    l.insert(l.begin(), solid(0, 3, 16, 1));                // nor does one on another line
    b.show(l);
    Row want(16, BLACK);
    std::fill(want.begin(), want.begin() + 8, uint32_t(WHITE));
    check(b.row(1), want, "the first 8 of 10 on a line are kept");
    check(b.reg(IRQ_STATUS) & (IRQ_OVER | IRQ_LATE), IRQ_OVER, "OVER");
    check(b.reg(STAT_LOST), 2u << 16, "STAT_LOST: two lines with too many");
    check(b.reg(STAT_LIST), 8u << 16 | 12, "STAT_LIST: 8 at most, 12 loaded");
    b.write(IRQ_STATUS, 255);
    b.show(std::vector<D>(8, solid(0, 0, 1, 1)));
    check(b.reg(IRQ_STATUS) & IRQ_OVER, 0, "8 are not too many");
    check(b.reg(STAT_LOST), 0, "the counters start again each frame");
    // Lines that aren't drawn in time
    b.list({solid(0, 0, 4, 4), solid(2, 0, 8, 4, 0x800000), solid(0, 0, 16, 4, 0x000080), end()});
    const uint32_t W = WHITE, R = 0xFF0000, U = 0x0000FF;
    b.cut(1, 1, 5);                                         // the first, and 5 dots of the second
    b.cut(2, 0, 0);
    b.cut(0, 2, 16);                                        // time enough, just
    b.cut(3, 3, 0);                                         // all of them: nothing is late
    b.frame();
    check(b.row(0), {W, W, W, W, R, R, R, R, R, R, U, U, U, U, U, U}, "a line drawn in time");
    check(b.row(1), {W, W, W, W, R, R, R, 0, 0, 0, 0, 0, 0, 0, 0, 0}, "one cut in its second sprite");
    check(b.row(2), Row(16, BLACK), "one with no sprite drawn");
    check(b.row(3), b.row(0), "the next line is whole");
    check(b.reg(STAT_LOST), 2, "STAT_LOST: two lines not finished");
    check(b.reg(IRQ_STATUS) & IRQ_LATE, IRQ_LATE, "LATE");
    b.frame();
    check(b.row(1), b.row(0), "the next frame is whole");
    // A read error: the 32 bytes it was for are clear
    b.write(IRQ_STATUS, 255);
    b.texels(TEX, Row(16, 0x00FF00));
    b.bad_memory(TEX + 40, 1);                              // texels 8 to 15 of 32 bits
    b.show({D(ARGB8888).box(16, 1).tex(16, 1, 64)});
    want.assign(16, BLACK);
    std::fill(want.begin(), want.begin() + 8, 0x00FF00u);
    check(b.row(0), want, "texels of a read with an error are clear");
    check(b.reg(IRQ_STATUS) & IRQ_BUS_ERR, IRQ_BUS_ERR, "BUS_ERR");
    b.write(IRQ_STATUS, 255);
    b.show({D(ARGB8888 | SMOOTH).box(8, 1).tex(8, 1, 64)});
    check(b.reg(IRQ_STATUS) & IRQ_BUS_ERR, 0, "a neighbour without weight isn't read");
    group("limits");
}

//---------------------------------------------------------------------------------------
void arithmetic() {                                         // 5 to 7
    // Even scaling against floor((2i + 1) W / 2N) for many sizes: at most a neighbour (6)
    uint32_t rnd = 1;
    auto random = [&](int n) { rnd = rnd * 1664525u + 1013904223u; return int((rnd >> 8) % uint32_t(n)); };
    int far = 0, off = 0, total = 0;
    Params p;
    Bench b(640, 1, p);
    for (int i = 0; i < 256; i++) b.poke32(TEX + 4 * uint32_t(i), 0xFF000000 | uint32_t(i + 1));
    for (int k = 0; k < 200; k++) {
        const int w = 1 + random(256), n = std::max(w / 31 + 1, 1 + random(640));
        const uint32_t a = uint32_t((uint32_t(w) * 65536 + uint32_t(n) / 2) / uint32_t(n));
        b.show({D(ARGB8888 | AFFINE).box(n, 1).tex(w, 1, 1024).set(W_A, a).set(W_D, 65536).set(W_U0, a / 2).set(W_V0, 32768)});
        for (int i = 0; i < n; i++) {
            const int got = int(b.row(0, i, 1)[0]) - 1, want = (2 * i + 1) * w / (2 * n);
            // past the last texel nothing is drawn: that dot would be the last texel's
            const int d = got < 0 ? (want == w - 1 ? 1 : 99) : std::abs(got - want);
            far += d > 1;
            off += d != 0;
            total++;
        }
    }
    check(far, 0, "scaling: never further off than a neighbour");
    check(off * 100 < total, 1, "scaling: less than 1% take a neighbour");
    // Filter, tint and composition against exact arithmetic (7)
    for (int layers = 1; layers <= 8; layers *= 2) {
        double worst = 0;
        for (int k = 0; k < 20000; k++) {
            Dot d = Dot();
            double c = 0, t = 1;
            const int back = random(256);
            for (int n = 0; n < layers; n++) {
                Texel four[4];
                const int fx = random(256), fy = random(256), alpha = random(17), tint = random(2) ? 128 : random(256);
                const int mix_ = random(3) ? 0 : random(8), part = mix_ == 7 ? 8 : mix_;
                const bool add = random(5) == 0;
                const double x = fx / 256.0, y = fy / 256.0, w[4] = {(1 - x) * (1 - y), x * (1 - y), (1 - x) * y, x * y};
                double pp = 0, s = 0, v = 0;
                for (int i = 0; i < 4; i++) {
                    four[i].c[0] = four[i].c[1] = four[i].c[2] = random(256);
                    four[i].a = random(257);
                    four[i].add = random(10) == 0;
                    pp += w[i] * four[i].c[0] * four[i].a / 256;
                    s += w[i] * four[i].a / 256;
                    v += four[i].add ? 0 : w[i] * four[i].a / 256;
                }
                compose(d, filter(four, fx, fy), uint32_t(mix_) << MIX_SHIFT | uint32_t(tint) * 0x10101, alpha, add);
                const double q = mix_ ? (pp * (8 - part) + s * tint * part) / 8 : pp * tint / 128;
                c += t * std::min(255 * s, q) * alpha / 16;
                if (!add) t *= 1 - v * alpha / 16;
            }
            worst = std::max(worst, std::fabs(int(mix(d, grey(back)) & 255) - std::min(255.0, c + t * back)));
        }
        const double most = layers <= 2 ? 2.5 : 5;
        check(worst < most, 1, "blending: about 2 steps with up to two layers, about 4 with eight");
        printf("  %d layers against exact arithmetic: %.2f of 255 at most\n", layers, worst);
    }
    group("arithmetic");
}

}  // namespace

int run_cases(int& count) {
    checks = fails = 0;
    registers();
    lists();
    boxes();
    formats();
    scaling();
    smooth();
    blending();
    layers();
    limits();
    arithmetic();
    count = checks;
    return fails;
}

}  // namespace sprite_engine
