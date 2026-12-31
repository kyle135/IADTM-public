// Copyright (c) 2026 It's All Digital to Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// Reference model of the sprite engine; see sprite_engine_model.h.
//---------------------------------------------------------------------------------------
#include "sprite_engine_model.h"

#include <algorithm>

namespace sprite_engine {

static const uint32_t UNIT_ID = 0x53450002;     // "SE", version 2
static const int BACK_ROWS = 1024;

static int channel(uint32_t rgb, int i) { return int(rgb >> (16 - 8 * i) & 255); }     // 0 is R

//---------------------------------------------------------------------------------------
// Registers (8)
//---------------------------------------------------------------------------------------
Model::Model(const Params& p) : m_par(p) {
    std::fill(m_palette, m_palette + 1024, 0u);
    std::fill(m_wave, m_wave + 1024, 0u);
    if (m_par.bg_in) m_back.assign(size_t(m_par.line_width) * BACK_ROWS, 0u);
    reset();
}

void Model::reset() {
    m_status = m_enable = m_ctrl = m_list = m_backdrop = m_line_irq = 0;
    m_screen = 479u << 16 | 639;
    std::fill(m_win, m_win + 8, 0u);
    m_shift[0] = m_shift[1] = 0;
    m_pal_adr = m_wave_adr = m_frame = m_collision = m_stat_list = m_stat_lost = 0;
    m_on = m_double = false;
    m_width = std::min(640, m_par.line_width);
    m_height = 480;
    m_pairs = m_line_pairs = 0;
    m_most = m_over = m_late = 0;
    m_table.clear();
    m_drawn.clear();
    m_drawn_backdrop = 0;
    m_cuts.clear();
    m_shown.clear();
    m_picture.assign(size_t(m_width) * m_height, 0u);
}

bool Model::write(uint32_t adr, uint32_t data, uint32_t strobes) {
    uint32_t mask = 0;
    for (int i = 0; i < 4; i++) if (strobes >> i & 1) mask |= 255u << 8 * i;
    auto put = [&](uint32_t& r, uint32_t bits) { r = (r & ~mask) | (data & mask & bits); };
    adr &= 0xFFC;
    if (adr >= WIN0_MIN && adr < WIN0_MIN + 32) {
        put(m_win[(adr - WIN0_MIN) / 4], 0x03FF03FF);
        return true;
    }
    switch (adr) {
        case IRQ_STATUS: m_status &= ~(data & mask);        break;
        case IRQ_ENABLE: put(m_enable, 0xFF);               break;
        case CTRL:       put(m_ctrl, 3);                    break;
        case LIST_ADR:   put(m_list, ~63u);                 break;
        case SCREEN:     put(m_screen, 0x03FF03FF);         break;
        case BACKDROP:   put(m_backdrop, 0xFFFFFF);         break;
        case LINE_IRQ:   put(m_line_irq, 1023);             break;
        case PAL_ADR:    put(m_pal_adr, 1023);              break;
        case PAL_DAT:
            put(m_palette[m_pal_adr], 0x3FFFFFFF);
            m_pal_adr = (m_pal_adr + 1) & 1023;
            break;
        case WAVE_ADR:   put(m_wave_adr, 1023);             break;
        case WAVE_DAT:
            put(m_wave[m_wave_adr], 2047);
            m_wave_adr = (m_wave_adr + 1) & 1023;
            break;
        default: return adr <= WAVE_DAT;                    // read-only and reserved words
    }
    return true;
}

bool Model::read(uint32_t adr, uint32_t& data) const {
    adr &= 0xFFC;
    data = 0;
    if (adr >= WIN0_MIN && adr < WIN0_MIN + 32) {
        data = m_win[(adr - WIN0_MIN) / 4];
        return true;
    }
    switch (adr) {
        case ID:         data = UNIT_ID;     break;
        case CAP:
            data = uint32_t(m_par.cache_kb) << 24 | uint32_t(m_par.max_sprites / 8) << 16 |
                   uint32_t(m_par.line_sprites / 8) << 8 | uint32_t(m_par.line_width / 8);
            break;
        case IRQ_STATUS: data = m_status;    break;
        case IRQ_ENABLE: data = m_enable;    break;
        case CTRL:       data = m_ctrl;      break;
        case LIST_ADR:   data = m_list;      break;
        case SCREEN:     data = m_screen;    break;
        case BACKDROP:   data = m_backdrop;  break;
        case LINE_IRQ:   data = m_line_irq;  break;
        case COLLISION:  data = m_collision; break;
        case FRAME:      data = m_frame;     break;
        case STAT_LIST:  data = m_stat_list; break;
        case STAT_LOST:  data = m_stat_lost; break;
        case PAL_ADR:    data = m_pal_adr;   break;
        case WAVE_ADR:   data = m_wave_adr;  break;
        default: return adr <= WAVE_DAT;                    // STAT_LINE is clocks: 0 here
    }
    return true;
}

//---------------------------------------------------------------------------------------
// Memory and the incoming background
//---------------------------------------------------------------------------------------
void Model::poke8(uint32_t adr, uint8_t v) {
    std::vector<uint8_t>& page = m_mem[adr / PAGE];
    if (page.empty()) page.assign(PAGE, 0);
    page[adr % PAGE] = v;
}

uint8_t Model::peek8(uint32_t adr) const {
    auto page = m_mem.find(adr / PAGE);
    return page == m_mem.end() ? 0 : page->second[adr % PAGE];
}

uint32_t Model::peek32(uint32_t adr) const {
    uint32_t v = 0;
    for (int i = 0; i < 4; i++) v |= uint32_t(peek8(adr + i)) << 8 * i;
    return v;
}

void Model::bad_memory(uint32_t adr, uint32_t bytes) {
    if (bytes) m_bad.push_back(std::make_pair(adr / 32, (adr + bytes - 1) / 32));
}

bool Model::bad(uint32_t adr) const {
    for (const auto& b : m_bad) if (adr / 32 >= b.first && adr / 32 <= b.second) return true;
    return false;
}

void Model::background(int x, int y, uint32_t rgb, int pri) {
    if (m_par.bg_in && x >= 0 && x < m_par.line_width && y >= 0 && y < BACK_ROWS)
        m_back[size_t(y) * m_par.line_width + x] = uint32_t(pri & 7) << 24 | (rgb & 0xFFFFFF);
}

uint32_t Model::back(int x, int y) const {
    if (!m_par.bg_in || x < 0 || x >= m_par.line_width || y < 0 || y >= BACK_ROWS) return 0;
    return m_back[size_t(y) * m_par.line_width + x];
}

//---------------------------------------------------------------------------------------
// The list (5)
//---------------------------------------------------------------------------------------
static uint32_t sum16(uint32_t a, uint32_t b) {             // stops at the largest value
    int s = int(int16_t(a)) + int(int16_t(b));
    return uint32_t(std::max(-32768, std::min(32767, s))) & 0xFFFF;
}

void Model::load(int limit) {
    uint32_t adr = m_list, ret = 0, origin = 0;
    bool called = false;
    m_table.clear();
    for (int n = 0; ; n++) {
        if (n == 4 * m_par.max_sprites || n == limit) {     // never ends, or out of time (11)
            m_status |= IRQ_LIST_ERR;
            break;
        }
        if (bad(adr) || bad(adr + 32)) {
            m_status |= IRQ_BUS_ERR;
            break;
        }
        Sprite s;
        for (int i = 0; i < WORDS; i++) s.w[i] = peek32(adr + 4 * i);
        const uint32_t ctrl = s.w[W_CTRL], type = ctrl & 3;
        if (type >= TYPE_END) {
            if (type != TYPE_END) m_status |= IRQ_LIST_ERR;
            break;
        }
        if (!(ctrl & SKIP) && type == TYPE_ORIGIN) origin = s.w[W_XY];
        if (!(ctrl & SKIP) && type == TYPE_SPRITE) {
            if (int(m_table.size()) == m_par.max_sprites) {
                m_status |= IRQ_LIST_ERR;
                break;
            }
            if ((ctrl >> 8 & 7) > 4) m_status |= IRQ_LIST_ERR;
            s.w[W_XY] = sum16(s.w[W_XY] >> 16, origin >> 16) << 16 | sum16(s.w[W_XY], origin);
            const uint32_t log2 = std::min(4u, s.w[W_ANIM] >> 8 & 7), hold = s.w[W_ANIM] & 15;
            const uint32_t picture = m_frame >> hold & ((1u << log2) - 1);
            s.w[W_TEX_ADR] = (s.w[W_TEX_ADR] & ~7u) + picture * (s.w[W_ANIM_STEP] & ~7u);
            if (!(ctrl & AFFINE)) {
                s.w[W_A] = s.w[W_D] = 0x10000;
                s.w[W_B] = s.w[W_C] = 0;
                s.w[W_U0] = s.w[W_V0] = 0x8000;
            }
            m_table.push_back(s);
        }
        const uint32_t after = adr + 64, link = s.w[W_LINK] & ~63u;
        switch (ctrl >> 3 & 3) {
            case 0: adr = after; break;
            case 1: adr = link; break;
            case 2: adr = link; ret = after; called = true; break;
            default: adr = called ? ret : after; called = false; break;
        }
    }
    m_status |= IRQ_LIST;                                   // its memory is free, error or not
}

//---------------------------------------------------------------------------------------
// The raster (4, 9)
//---------------------------------------------------------------------------------------
void Model::frame_go(int descriptors) {
    m_on = m_ctrl & 1;
    m_double = m_ctrl >> 1 & 1;
    m_width = std::min(int(m_screen & 1023) + 1, m_par.line_width);
    m_height = int(m_screen >> 16 & 1023) + 1;
    m_frame++;
    m_pairs = 0;
    m_most = m_over = m_late = 0;
    m_table.clear();
    m_drawn.clear();
    m_picture.assign(size_t(m_width) * m_height, 0u);
    if (m_on) load(descriptors);
}

std::vector<int> Model::find(int line, bool& over) const {
    std::vector<int> out;
    over = false;
    for (size_t i = 0; i < m_table.size(); i++) {
        const Sprite& s = m_table[i];
        if (line < s.y() || line >= s.y() + s.height()) continue;
        const int x = left(s, line);
        if (x >= m_width || x + s.width() <= 0) continue;
        if (int(out.size()) == m_par.line_sprites) { over = true; break; }
        out.push_back(int(i));
    }
    return out;
}

std::vector<int> Model::find(int line) const {
    bool over;
    return find(line, over);
}

void Model::cut(int n, int sprites, int dots) { m_cuts[n] = std::make_pair(sprites, dots); }

void Model::line_go(int n) {
    // SHOW: line n, drawn a line ago
    if (n >= 0 && n < m_height && int(m_drawn.size()) == m_width) {
        m_shown.assign(m_width, 0u);
        for (int x = 0; x < m_width; x++) {
            uint32_t back = m_drawn_backdrop;
            bool sprites = m_drawn[x].drawn;
            if (m_par.bg_in && m_back_on) {
                back = m_back[size_t(n) * m_par.line_width + x];
                sprites = sprites && m_drawn[x].pri >= int(back >> 24);
                back &= 0xFFFFFF;
            }
            m_shown[x] = sprites ? mix(m_drawn[x], back) : back;
            m_picture[size_t(n) * m_width + x] = m_shown[x];
        }
        if (n == int(m_line_irq)) m_status |= IRQ_LINE;
    }
    // DRAW: line n + 1, with the windows and the backdrop as they are now
    if (n + 1 >= 0 && n + 1 < m_height) {
        m_drawn_backdrop = m_backdrop;
        draw(n + 1);
        if (n + 2 == m_height) {                            // the last line has been drawn
            m_status |= IRQ_FRAME | (m_pairs ? uint32_t(IRQ_COLL) : 0u);
            m_collision = m_pairs;
            m_stat_list = uint32_t(m_most) << 16 | uint32_t(m_table.size());
            m_stat_lost = uint32_t(m_over) << 16 | uint32_t(m_late);
            m_cuts.clear();
        }
    }
    // FIND: line n + 2, with the line table's shift as it is now. draw() takes the same list from
    // find(), for neither that shift nor the table changes.
    if (n + 2 >= 0 && n + 2 < m_height) {
        bool over;
        m_shift[n & 1] = int32_t(m_wave[n + 2] << 21) >> 21;    // 11 bits, signed
        m_most = std::max(m_most, int(find(n + 2, over).size()));
        if (over) { m_over++; m_status |= IRQ_OVER; }
    }
}

void Model::frame() {
    frame_go();
    for (int n = -2; n < m_height; n++) line_go(n);
}

//---------------------------------------------------------------------------------------
// Which dots are drawn (6) and their texels (7, step 1)
//---------------------------------------------------------------------------------------
Texel Model::texel(const Sprite& s, int u, int v) {
    static const int BITS[8] = {4, 8, 16, 32, 0, 0, 0, 0};
    static const int BLOCK_W[4] = {8, 8, 4, 4}, BLOCK_H[4] = {8, 4, 4, 2};
    const int tw = s.tex_width(), th = s.tex_height(), format = int(s.w[W_CTRL] >> 8 & 7);
    Texel t = {{0, 0, 0}, 0, false};
    if (s.has(WRAP)) {
        u &= tw - 1;
        v &= th - 1;
    }
    else if (s.has(SMOOTH) && s.has(EDGE)) {
        u = std::max(0, std::min(tw - 1, u));
        v = std::max(0, std::min(th - 1, v));
    }
    else if (u < 0 || u >= tw || v < 0 || v >= th) return t;
    if (s.has(HFLIP)) u = tw - 1 - u;
    if (s.has(VFLIP)) v = th - 1 - v;
    if (format > 4) return t;                               // clear (11)
    if (format == 4) {                                      // SOLID
        for (int i = 0; i < 3; i++) t.c[i] = 255;
        t.a = 256;
        return t;
    }
    // Where the texel is (5): texel 0 in the lowest bits
    const int bits = BITS[format];
    const uint32_t row = s.w[W_TEX_ROW] & 0xFFFF;
    uint32_t adr = s.w[W_TEX_ADR];
    int n;                                                  // texels from there
    if (s.has(BLOCK)) {
        const int bw = BLOCK_W[format], bh = BLOCK_H[format];
        adr = (adr & ~31u) + uint32_t(v / bh) * (row & ~31u) + uint32_t(u / bw) * 32;
        n = (v % bh) * bw + u % bw;
    }
    else {
        adr += uint32_t(v) * (row & ~7u);                   // load() cleared its low bits
        n = u;
    }
    adr += uint32_t(n * bits / 8);
    if (bad(adr)) {
        m_status |= IRQ_BUS_ERR;
        return t;
    }
    uint32_t e;
    switch (format) {
        case 0: case 1: {
            uint32_t index = peek8(adr);
            if (format == 0) index = index >> (n % 2 * 4) & 15;
            if (index == 0 && !s.has(KEY_OFF)) return t;
            e = m_palette[((s.w[W_TEX_ROW] >> 16 & 63) * 16 + index) & 1023];
            t.a = 16 * std::min(16, int(e >> 24 & 31));
            t.add = e >> 29 & 1;
            break;
        }
        case 2:
            e = uint32_t(peek8(adr)) | uint32_t(peek8(adr + 1)) << 8;
            t.a = e >> 15 & 1 ? 256 : 0;
            for (int i = 0; i < 3; i++) {
                const int c = int(e >> (10 - 5 * i) & 31);
                t.c[i] = c << 3 | c >> 2;
            }
            return t;
        default:
            e = peek32(adr);
            t.a = int((e >> 24) + (e >> 31));               // 255 is 256: opaque
            break;
    }
    for (int i = 0; i < 3; i++) t.c[i] = channel(e, i);
    return t;
}

// The dot (dx, dy) of a sprite's box: its colour after the filter, and whether its nearest
// texel is one that isn't clear, which is what collisions go by. False: not drawn.
bool Model::dot(const Sprite& s, int dx, int dy, Filtered& f, bool& solid) {
    // Steps are 22 bits, -32 to just under 32; the sums are exact
    auto step = [&](int w) { return int64_t(int32_t(s.w[w] << 10) >> 10); };
    const int64_t u = int64_t(int32_t(s.w[W_U0])) + step(W_A) * dx + step(W_B) * dy;
    const int64_t v = int64_t(int32_t(s.w[W_V0])) + step(W_C) * dx + step(W_D) * dy;
    const int nu = int(u >> 16), nv = int(v >> 16);         // rounding down
    const bool inside = s.has(WRAP) || (nu >= 0 && nu < s.tex_width() && nv >= 0 && nv < s.tex_height());
    Texel four[4] = {};
    if (!s.has(SMOOTH)) {
        if (!inside) return false;
        four[0] = texel(s, nu, nv);
        solid = four[0].a != 0;
        f = filter(four, 0, 0);
        return f.s != 0;
    }
    if (s.has(EDGE) && !inside) return false;
    const int64_t us = u - 0x8000, vs = v - 0x8000;
    const int fx = int(us >> 8 & 255), fy = int(vs >> 8 & 255);
    const int tu = int(us >> 16), tv = int(vs >> 16);
    for (int i = 0; i < 4; i++)                             // one without weight is not read
        if ((!(i & 1) || fx) && (!(i & 2) || fy)) four[i] = texel(s, tu + (i & 1), tv + (i >> 1));
    solid = inside && four[(nu - tu) + 2 * (nv - tv)].a != 0;
    f = filter(four, fx, fy);
    return f.s != 0;
}

void Model::draw(int line) {
    m_drawn.assign(m_width, Dot());                         // C = 0, K = 0, nothing drawn
    m_line_pairs = 0;
    const std::vector<int> list = find(line);
    const auto cut = m_cuts.find(line);
    for (size_t n = 0; n < list.size(); n++) {
        const Sprite& s = m_table[list[n]];
        const uint32_t ctrl = s.w[W_CTRL];
        const int left_ = left(s, line);
        const int first = std::max(0, left_);
        int last = std::min(m_width, left_ + s.width());
        bool late = false;
        if (cut != m_cuts.end() && int(n) >= cut->second.first) {
            const int dots = int(n) == cut->second.first ? cut->second.second : 0;
            late = first + dots < last;
            last = std::min(last, first + dots);
        }
        const int win = int(ctrl >> WIN_SHIFT & 3), group = int(ctrl >> COLL_SHIFT & 7);
        const int x0 = int(m_win[2 * win] & 1023), x1 = int(m_win[2 * win + 1] & 1023);
        const int y0 = int(m_win[2 * win] >> 16), y1 = int(m_win[2 * win + 1] >> 16);
        const int pri = int(ctrl >> PRI_SHIFT & 7);
        const int alpha = std::min(16, int(s.w[W_COLOR] >> 24 & 31));
        for (int x = first; x < last; x++) {
            if (ctrl & WIN_EN) {
                const bool in = x >= x0 && x <= x1 && line >= y0 && line <= y1;
                if (in == ((ctrl & WIN_OUT) != 0)) continue;
            }
            if ((ctrl & MESH) && (x + line) % 2) continue;
            Filtered f;
            bool solid;
            if (!dot(s, x - left_, line - s.y(), f, solid)) continue;
            Dot& d = m_drawn[x];
            if (solid && group >= 1 && group <= 4) {        // collision (7)
                static const int FIRST[5] = {0, 0, 4, 7, 9};    // pairs 11, 22, 33 and 44
                for (int g = 1; g <= 4; g++)
                    if (d.flags >> (g - 1) & 1)
                        m_line_pairs |= 1u << (FIRST[std::min(g, group)] + std::abs(g - group));
                d.flags |= 1 << (group - 1);
            }
            if (alpha == 0 || (d.drawn && d.pri != pri)) continue;  // priority (7)
            compose(d, f, s.w[W_COLOR], alpha, (ctrl & ADD) != 0);
            d.drawn = true;
            d.pri = pri;
        }
        if (late) {
            m_late++;
            m_status |= IRQ_LATE;
            break;
        }
    }
    m_pairs |= m_line_pairs;
}

//---------------------------------------------------------------------------------------
// Colour, blending and priority (7)
//---------------------------------------------------------------------------------------
Filtered filter(const Texel four[4], int fx, int fy) {
    const int w[4] = {(256 - fx) * (256 - fy), fx * (256 - fy), (256 - fx) * fy, fx * fy};
    int64_t p[3] = {32768, 32768, 32768}, s = 32768, v = 32768;
    for (int i = 0; i < 4; i++) {
        for (int j = 0; j < 3; j++) p[j] += int64_t(w[i]) * four[i].c[j] * four[i].a;
        s += int64_t(w[i]) * four[i].a;
        if (!four[i].add) v += int64_t(w[i]) * four[i].a;
    }
    Filtered f;
    for (int j = 0; j < 3; j++) f.p[j] = int(p[j] >> 16);
    f.s = int(s >> 16);
    f.v = int(v >> 16);
    return f;
}

void compose(Dot& d, const Filtered& f, uint32_t color, int alpha, bool add) {
    const int t = 256 - d.k;
    const int mix_ = int(color >> MIX_SHIFT), eighths = mix_ == 7 ? 8 : mix_;
    for (int i = 0; i < 3; i++) {
        const int tint = channel(color, i);
        // MIX 0: times TINT. Otherwise so many eighths of the way from its own colour to TINT
        const int sum = mix_ == 0 ? f.p[i] * tint : 16 * (f.p[i] * (8 - eighths) + f.s * tint * eighths);
        const int q = std::min(255 * f.s, (sum + 64) >> 7);
        d.c[i] = std::min(255, d.c[i] + int((int64_t(q) * alpha * t + 524288) >> 20));
    }
    if (!add) d.k += (f.v * alpha * t + 2048) >> 12;
}

uint32_t mix(const Dot& d, uint32_t back) {
    uint32_t out = 0;
    for (int i = 0; i < 3; i++)
        out = out << 8 | uint32_t(std::min(255, d.c[i] + ((channel(back, i) * (256 - d.k) + 128) >> 8)));
    return out;
}

uint32_t Model::crc() const {
    uint32_t c = ~0u;
    for (uint32_t rgb : m_picture)
        for (int i = 0; i < 3; i++) {
            c ^= uint32_t(channel(rgb, i));
            for (int b = 0; b < 8; b++) c = c >> 1 ^ (c & 1 ? 0xEDB88320u : 0u);
        }
    return ~c;
}

}  // namespace sprite_engine
