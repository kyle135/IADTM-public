// Copyright (c) 2026 It's All Digital to Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// The scene file: one statement a line; # starts a comment; numbers are decimal, colours
// RRGGBB. The first sprite in the file is in front. File names are relative to the scene file.
//
//   screen W H                         size of the picture (640 480)
//   double                             show each line twice (CTRL bit 1)
//   backdrop RRGGBB
//   window N X0 Y0 X1 Y1               clip window 0 to 3; both ends included
//   palette N RRGGBB [ALPHA] [add]     one palette entry; ALPHA 0 to 16 (16)
//   picture NAME FILE FORMAT [...]     a texture from a BMP of 1, 4, 8, 24 or 32 bits a dot
//       FORMAT                         idx4, idx8, argb1555, argb8888
//       blocks                         stored in blocks instead of rows
//       key RRGGBB                     this colour is clear
//       entry RRGGBB ALPHA [add]       idx4, idx8: this colour's palette entry gets this alpha
//       bank N                         idx4, idx8: first palette bank (the next free one)
//       frames N                       N animation frames, one below the other; 1, 2, 4, 8 or 16
//   text NAME RRGGBB "WORDS"           a texture of letters, 6 x 8 dots each
//   sprite NAME X Y [...]              a sprite; X Y is its upper left corner
//   solid X Y W H [...]                a sprite without a texture
//       middle                         X Y is its middle
//       scale S [SY]                   times its size, also below 1
//       turn DEGREES                   clockwise
//       slant K                        each line up moves K dots to the right
//       box W H                        the box on the screen, for wrap: the texture starts at its corner
//       from U V                       with box: the texel at the box's corner
//       smooth edge wrap hflip vflip keyoff add mesh skip      the CTRL bits
//       alpha N                        0 to 16 (16)
//       tint RRGGBB                    80 leaves a channel as it is
//       color RRGGBB                   the tint that gives white this colour
//       pri N, coll N, window N, outside N, bank N
//       when PAIR, unless PAIR         drawn only when these two groups met in the frame before,
//                                      as 12 for 1 and 2, or only when they didn't: what software
//                                      makes of COLLISION. The picture is then the second frame
//       hold N                         a picture with frames: each lasts 2^N screen frames
//   origin X Y                         added to what follows, until the next one
//   part NAME ... end                  a list of its own, drawn where it is called
//   call NAME
//   background FILE PRI                an incoming background, for an engine with BG_IN, from the
//                                      screen's upper left corner. A later one lies over those before it,
//                                      where it isn't clear, and its dots have their own priority
//---------------------------------------------------------------------------------------
#include "sprite_engine_scene.h"

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <sstream>
#include <stdexcept>

namespace sprite_engine {

typedef std::runtime_error Error;

//---------------------------------------------------------------------------------------
// BMP files
//---------------------------------------------------------------------------------------
Bmp read_bmp(const std::string& path) {
    std::ifstream f(path.c_str(), std::ios::binary);
    if (!f) throw Error("can't open " + path);
    const std::string d((std::istreambuf_iterator<char>(f)), std::istreambuf_iterator<char>());
    auto le = [&](size_t a, int n) {
        uint32_t v = 0;
        if (a + n > d.size()) throw Error(path + ": the file is cut short");
        for (int i = 0; i < n; i++) v |= uint32_t(uint8_t(d[a + i])) << 8 * i;
        return v;
    };
    if (d.size() < 54 || d[0] != 'B' || d[1] != 'M') throw Error(path + ": not a BMP file");
    const uint32_t start = le(10, 4), head = le(14, 4), bpp = le(28, 2), packing = le(30, 4);
    const int32_t w = int32_t(le(18, 4)), rows = int32_t(le(22, 4));
    if (head < 40 || (packing != 0 && !(packing == 3 && bpp == 32)))
        throw Error(path + ": only BMP files without compression can be read");
    if (bpp != 1 && bpp != 4 && bpp != 8 && bpp != 24 && bpp != 32)
        throw Error(path + ": BMP files of 1, 4, 8, 24 or 32 bits a dot can be read");
    if (packing == 3 && (le(54, 4) != 0xFF0000 || le(58, 4) != 0xFF00 || le(62, 4) != 0xFF))
        throw Error(path + ": its colours are in an order that can't be read");
    Bmp b;
    b.w = w;
    b.h = std::abs(rows);
    if (w < 1 || w > 16384 || b.h < 1 || b.h > 16384) throw Error(path + ": its size can't be read");
    b.dots.resize(size_t(b.w) * b.h);
    const size_t row = (size_t(w) * bpp + 31) / 32 * 4;
    bool alpha = false;
    for (int y = 0; y < b.h; y++) {
        const size_t at = start + row * (rows > 0 ? b.h - 1 - y : y);
        for (int x = 0; x < w; x++) {
            uint32_t c;
            if (bpp == 32) c = le(at + size_t(x) * 4, 4);
            else if (bpp == 24) c = 0xFF000000 | le(at + size_t(x) * 3, 3);
            else {
                const uint32_t byte = le(at + size_t(x) * bpp / 8, 1);
                const uint32_t n = byte >> (8 - bpp - x * bpp % 8) & ((1u << bpp) - 1);
                c = 0xFF000000 | le(14 + head + 4 * n, 3);
            }
            alpha = alpha || c >> 24;
            b.dots[size_t(y) * w + x] = c;
        }
    }
    if (!alpha) for (uint32_t& c : b.dots) c |= 0xFF000000;     // the fourth byte isn't used
    return b;
}

void write_bmp(const std::string& path, int w, int h, const std::vector<uint32_t>& dots) {
    const uint32_t row = (uint32_t(w) * 3 + 3) & ~3u, size = 54 + row * h;
    std::vector<uint8_t> d(size, 0);
    auto put = [&](uint32_t a, uint32_t v, int n) { for (int i = 0; i < n; i++) d[a + i] = uint8_t(v >> 8 * i); };
    d[0] = 'B';
    d[1] = 'M';
    put(2, size, 4); put(10, 54, 4); put(14, 40, 4); put(18, w, 4); put(22, h, 4);
    put(26, 1, 2);   put(28, 24, 2); put(34, row * h, 4);
    put(38, 2835, 4); put(42, 2835, 4);
    for (int y = 0; y < h; y++)
        for (int x = 0; x < w; x++) put(54 + row * (h - 1 - y) + 3 * x, dots[size_t(y) * w + x], 3);
    std::ofstream f(path.c_str(), std::ios::binary);
    f.write(reinterpret_cast<const char*>(d.data()), std::streamsize(d.size()));
    if (!f) throw Error("can't write " + path);
}

//---------------------------------------------------------------------------------------
// Memory and registers
//---------------------------------------------------------------------------------------
void Image::apply(Model& m) const {
    for (const auto& b : mem) m.poke8(b.first, b.second);
    for (const auto& r : regs) m.write(r.first, r.second);
    for (int y = 0; y < back.h; y++)
        for (int x = 0; x < back.w; x++) {
            const uint32_t b = back.dots[size_t(y) * back.w + x];
            m.background(x, y, b & 0xFFFFFF, int(b >> 24));
        }
}

void Image::behind(const Bmp& b, int pri) {
    Bmp n;
    n.w = std::max(back.w, b.w);
    n.h = std::max(back.h, b.h);
    n.dots.assign(size_t(n.w) * n.h, 0u);
    for (int y = 0; y < back.h; y++)
        for (int x = 0; x < back.w; x++) n.dots[size_t(y) * n.w + x] = back.dots[size_t(y) * back.w + x];
    for (int y = 0; y < b.h; y++)
        for (int x = 0; x < b.w; x++) {
            const uint32_t c = b.dots[size_t(y) * b.w + x];
            if (c >> 31) n.dots[size_t(y) * n.w + x] = uint32_t(pri) << 24 | (c & 0xFFFFFF);
        }
    back = n;
}

void Image::react(uint32_t collision, Model* m) {
    for (const Reaction& r : reactions) {
        uint8_t& ctrl = mem[r.adr];                         // its lowest byte, which has SKIP
        ctrl = uint8_t((ctrl & ~uint32_t(SKIP)) | ((collision >> r.pair & 1) != uint32_t(r.met) ? SKIP : 0u));
        if (m) m->poke8(r.adr, ctrl);
    }
}

void Image::save(const std::string& prefix) const {
    std::ofstream f((prefix + "_mem.hex").c_str()), g((prefix + "_reg.hex").c_str());
    char text[40];
    uint32_t next = 1;                                      // never a word's number at the start
    for (auto b = mem.begin(); b != mem.end(); ) {
        const uint32_t word = b->first / 8;
        uint64_t v = 0;
        for (; b != mem.end() && b->first / 8 == word; ++b) v |= uint64_t(b->second) << b->first % 8 * 8;
        if (word != next || word == 1) { snprintf(text, sizeof text, "@%x\n", word); f << text; }
        snprintf(text, sizeof text, "%016llx\n", static_cast<unsigned long long>(v));
        f << text;
        next = word + 1;
    }
    for (const auto& r : regs) {
        snprintf(text, sizeof text, "%08x%08x\n", r.first, r.second);
        g << text;
    }
    if (!f || !g) throw Error("can't write " + prefix + "_mem.hex and " + prefix + "_reg.hex");
    const std::string name = prefix + "_back.hex";
    std::remove(name.c_str());                              // of another scene
    if (!has_back()) return;
    std::ofstream h(name.c_str());
    snprintf(text, sizeof text, "%08x\n%08x\n", unsigned(back.w), unsigned(back.h));
    h << text;
    for (uint32_t b : back.dots) {
        snprintf(text, sizeof text, "%08x\n", b);
        h << text;
    }
    if (!h) throw Error("can't write " + name);
}

Image Image::load(const std::string& prefix) {
    std::ifstream f((prefix + "_mem.hex").c_str()), g((prefix + "_reg.hex").c_str());
    if (!f || !g) throw Error("can't open " + prefix + "_mem.hex and " + prefix + "_reg.hex");
    Image m;
    std::string s;
    uint32_t word = 0;
    while (f >> s) {
        if (s[0] == '@') { word = uint32_t(std::strtoul(s.c_str() + 1, nullptr, 16)); continue; }
        const unsigned long long v = std::strtoull(s.c_str(), nullptr, 16);
        for (int i = 0; i < 8; i++) m.mem[word * 8 + i] = uint8_t(v >> 8 * i);
        word++;
    }
    while (g >> s) {
        const unsigned long long v = std::strtoull(s.c_str(), nullptr, 16);
        m.regs.push_back(std::make_pair(uint32_t(v >> 32), uint32_t(v)));
    }
    std::ifstream h((prefix + "_back.hex").c_str());
    if (h) {
        uint32_t wide = 0, high = 0, b;
        h >> std::hex >> wide >> high;
        while (h >> b) m.back.dots.push_back(b);
        m.back.w = int(wide);
        m.back.h = int(high);
        if (!wide || wide > 16384 || high > 16384 || m.back.dots.size() != size_t(wide) * high)
            throw Error(prefix + "_back.hex: not as many dots as it says");
    }
    return m;
}

//---------------------------------------------------------------------------------------
// Letters: five columns by seven rows, a row in five bits, the left dot highest
//---------------------------------------------------------------------------------------
static const struct { char c; uint8_t row[7]; } LETTERS[] = {
    {'A', {14, 17, 17, 31, 17, 17, 17}}, {'B', {30, 17, 17, 30, 17, 17, 30}},
    {'C', {14, 17, 16, 16, 16, 17, 14}}, {'D', {30, 17, 17, 17, 17, 17, 30}},
    {'E', {31, 16, 16, 30, 16, 16, 31}}, {'F', {31, 16, 16, 30, 16, 16, 16}},
    {'G', {14, 17, 16, 23, 17, 17, 14}}, {'H', {17, 17, 17, 31, 17, 17, 17}},
    {'I', {14, 4, 4, 4, 4, 4, 14}},      {'J', {7, 2, 2, 2, 2, 18, 12}},
    {'K', {17, 18, 20, 24, 20, 18, 17}}, {'L', {16, 16, 16, 16, 16, 16, 31}},
    {'M', {17, 27, 21, 21, 17, 17, 17}}, {'N', {17, 25, 21, 19, 17, 17, 17}},
    {'O', {14, 17, 17, 17, 17, 17, 14}}, {'P', {30, 17, 17, 30, 16, 16, 16}},
    {'Q', {14, 17, 17, 17, 21, 18, 13}}, {'R', {30, 17, 17, 30, 20, 18, 17}},
    {'S', {15, 16, 16, 14, 1, 1, 30}},   {'T', {31, 4, 4, 4, 4, 4, 4}},
    {'U', {17, 17, 17, 17, 17, 17, 14}}, {'V', {17, 17, 17, 17, 17, 10, 4}},
    {'W', {17, 17, 17, 21, 21, 27, 17}}, {'X', {17, 17, 10, 4, 10, 17, 17}},
    {'Y', {17, 17, 10, 4, 4, 4, 4}},     {'Z', {31, 1, 2, 4, 8, 16, 31}},
    {'0', {14, 17, 19, 21, 25, 17, 14}}, {'1', {4, 12, 4, 4, 4, 4, 14}},
    {'2', {14, 17, 1, 6, 8, 16, 31}},    {'3', {30, 1, 1, 14, 1, 1, 30}},
    {'4', {2, 6, 10, 18, 31, 2, 2}},     {'5', {31, 16, 30, 1, 1, 17, 14}},
    {'6', {14, 16, 16, 30, 17, 17, 14}}, {'7', {31, 1, 2, 4, 8, 8, 8}},
    {'8', {14, 17, 17, 14, 17, 17, 14}}, {'9', {14, 17, 17, 15, 1, 1, 14}},
    {' ', {0, 0, 0, 0, 0, 0, 0}},        {'.', {0, 0, 0, 0, 0, 12, 12}},
    {',', {0, 0, 0, 0, 12, 4, 8}},       {':', {0, 12, 12, 0, 12, 12, 0}},
    {'-', {0, 0, 0, 31, 0, 0, 0}},       {'+', {0, 4, 4, 31, 4, 4, 0}},
    {'/', {1, 1, 2, 4, 8, 16, 16}},      {'=', {0, 0, 31, 0, 31, 0, 0}},
    {'(', {2, 4, 8, 8, 8, 4, 2}},        {')', {8, 4, 2, 2, 2, 4, 8}},
    {'%', {24, 25, 2, 4, 8, 19, 3}},     {'\'', {4, 4, 8, 0, 0, 0, 0}},
    {'!', {4, 4, 4, 4, 4, 0, 4}},        {'?', {14, 17, 1, 2, 4, 0, 4}},
};

static Bmp letters(const std::string& words) {
    Bmp b;
    b.w = std::max(1, int(words.size()) * 6);
    b.h = 8;
    b.dots.assign(size_t(b.w) * b.h, 0u);
    for (size_t i = 0; i < words.size(); i++) {
        const char c = words[i] >= 'a' && words[i] <= 'z' ? char(words[i] - 32) : words[i];
        const uint8_t* row = nullptr;
        for (const auto& l : LETTERS) if (l.c == c) row = l.row;
        if (!row) throw Error(std::string("there is no letter ") + words[i]);
        for (int y = 0; y < 7; y++)
            for (int x = 0; x < 5; x++)
                if (row[y] >> (4 - x) & 1) b.dots[size_t(y) * b.w + i * 6 + x] = 0xFFFFFFFF;
    }
    return b;
}

//---------------------------------------------------------------------------------------
// The scene file
//---------------------------------------------------------------------------------------
struct Texture {
    uint32_t adr, format, row, bank;
    int w, h, frames;
    uint32_t bytes;                                         // of one animation frame
    bool block;
};

typedef uint32_t Descriptor[WORDS];

struct List {
    std::vector<std::vector<uint32_t> > d;
    std::vector<std::string> calls;                         // the part a descriptor calls, or ""
    std::vector<Image::Reaction> reactions;                 // with the descriptor's number for adr
};

class Reader {
public:
    explicit Reader(const std::string& path) : m_next_bank(0) {
        const size_t slash = path.find_last_of("/\\");
        m_dir = slash == std::string::npos ? "" : path.substr(0, slash + 1);
        std::ifstream f(path.c_str());
        if (!f) throw Error("can't open " + path);
        m_lists[""];
        reg(CTRL, 1);
        std::string text;
        for (int n = 1; std::getline(f, text); n++) {
            split(text);
            try { if (!m_w.empty()) statement(); }
            catch (const Error& e) { throw Error(path + ", line " + std::to_string(n) + ": " + e.what()); }
        }
        if (!m_part.empty()) throw Error(path + ": part " + m_part + " has no end");
        try { lay_out(); }
        catch (const Error& e) { throw Error(path + ": " + e.what()); }
    }
    Image image;

private:
    std::string m_dir, m_part;
    std::vector<std::string> m_w;                           // the statement's words
    size_t m_at;                                            // the next one to read
    std::map<std::string, Texture> m_pictures;
    std::map<std::string, List> m_lists;                    // "" is the main one
    std::map<uint32_t, uint32_t> m_palette;
    uint32_t m_next_bank;
    static const uint32_t LISTS = 0x1000, TEXTURES = 0x20000;   // lists first, then textures
    uint32_t m_free = TEXTURES;

    void split(const std::string& text) {
        m_w.clear();
        m_at = 0;
        std::string w;
        bool quoted = false, any = false;
        for (char c : text) {
            if (c == '"') { quoted = !quoted; any = true; }
            else if (!quoted && c == '#') break;
            else if (!quoted && (c == ' ' || c == '\t' || c == '\r')) {
                if (any) m_w.push_back(w);
                w.clear();
                any = false;
            }
            else { w += c; any = true; }
        }
        if (any) m_w.push_back(w);
    }

    std::string word(const char* what) {
        if (m_at >= m_w.size()) throw Error(std::string("missing: ") + what);
        return m_w[m_at++];
    }
    bool more() const { return m_at < m_w.size(); }
    bool next_is(const char* w) {
        if (!more() || m_w[m_at] != w) return false;
        m_at++;
        return true;
    }
    static bool is_number(const std::string& s) {
        char* end;
        std::strtod(s.c_str(), &end);
        return !s.empty() && !*end;
    }
    double number(const char* what) {
        const std::string s = word(what);
        if (!is_number(s)) throw Error(s + " is not a number, for " + what);
        return std::strtod(s.c_str(), nullptr);
    }
    int integer(const char* what, int lo, int hi) {
        const double v = number(what);
        if (v < lo || v > hi || v != std::floor(v))
            throw Error(std::string(what) + " goes from " + std::to_string(lo) + " to " + std::to_string(hi));
        return int(v);
    }
    uint32_t color() {
        const std::string s = word("a colour");
        char* end;
        const unsigned long v = std::strtoul(s.c_str(), &end, 16);
        if (s.size() != 6 || *end) throw Error(s + " is not a colour RRGGBB");
        return uint32_t(v);
    }
    void reg(uint32_t adr, uint32_t data) { image.regs.push_back(std::make_pair(adr, data)); }

    static uint32_t entry(uint32_t rgb, int alpha, bool add) {
        return uint32_t(add) << 29 | uint32_t(alpha) << 24 | (rgb & 0xFFFFFF);
    }

    void statement() {
        const std::string s = word("a statement");
        if (s == "screen") {
            const int w = integer("the width", 1, 1024), h = integer("the height", 1, 1024);
            reg(SCREEN, uint32_t(h - 1) << 16 | uint32_t(w - 1));
        }
        else if (s == "double") reg(CTRL, 3);
        else if (s == "backdrop") reg(BACKDROP, color());
        else if (s == "window") {
            const int n = integer("the window", 0, 3);
            for (int i = 0; i < 2; i++) {
                const int x = integer("X", 0, 1023), y = integer("Y", 0, 1023);
                reg(WIN0_MIN + 8 * n + 4 * i, uint32_t(y) << 16 | uint32_t(x));
            }
        }
        else if (s == "palette") {
            const int n = integer("the entry", 0, 1023);
            const uint32_t c = color();
            const int a = more() && is_number(m_w[m_at]) ? integer("alpha", 0, 16) : 16;
            m_palette[n] = entry(c, a, next_is("add"));
        }
        else if (s == "picture") picture();
        else if (s == "text") {
            const std::string name = word("a name");
            const uint32_t c = color();
            Bmp b = letters(word("words"));
            for (uint32_t& d : b.dots) if (d) d = 0xFF000000 | c;
            m_pictures[name] = store(b, IDX4, false, -1, 1, std::map<uint32_t, uint32_t>());
        }
        else if (s == "sprite" || s == "solid") sprite(s == "solid");
        else if (s == "origin") {
            const int x = integer("X", -32768, 32767), y = integer("Y", -32768, 32767);
            std::vector<uint32_t> d(WORDS, 0u);
            d[W_CTRL] = TYPE_ORIGIN;
            d[W_XY] = uint32_t(y) << 16 | (uint32_t(x) & 0xFFFF);
            add(d, "");
        }
        else if (s == "part") {
            if (!m_part.empty()) throw Error("a part can't be inside another");
            m_part = word("a name");
            if (m_lists.count(m_part)) throw Error("there is a part " + m_part + " already");
            m_lists[m_part];
        }
        else if (s == "end") {
            if (m_part.empty()) throw Error("no part to end");
            m_part.clear();
        }
        else if (s == "call") {
            if (!m_part.empty()) throw Error("a part can't call another");     // one level (5)
            std::vector<uint32_t> d(WORDS, 0u);
            d[W_CTRL] = SKIP | JUMP_CALL;
            add(d, word("a part"));
        }
        else if (s == "background") {
            const Bmp b = read_bmp(m_dir + word("a file"));
            image.behind(b, integer("the priority", 0, 7));
        }
        else throw Error("no such statement: " + s);
        if (more()) throw Error("not understood: " + m_w[m_at]);
    }

    void add(const std::vector<uint32_t>& d, const std::string& call) {
        m_lists[m_part].d.push_back(d);
        m_lists[m_part].calls.push_back(call);
    }

    void picture() {
        const std::string name = word("a name");
        Bmp b = read_bmp(m_dir + word("a file"));
        const std::string f = word("a format");
        const uint32_t format = f == "idx4" ? IDX4 : f == "idx8" ? IDX8 : f == "argb1555" ? ARGB1555 :
                                f == "argb8888" ? ARGB8888 : SOLID;
        if (format == SOLID) throw Error("no such format: " + f);
        bool block = false;
        int bank = -1, frames = 1;
        std::map<uint32_t, uint32_t> entries;
        while (more()) {
            if (next_is("blocks")) block = true;
            else if (next_is("bank")) bank = integer("the bank", 0, 63);
            else if (next_is("frames")) frames = integer("the frames", 1, 16);
            else if (next_is("key")) {
                const uint32_t key = color();
                for (uint32_t& d : b.dots) if ((d & 0xFFFFFF) == key) d = 0;
            }
            else if (next_is("entry")) {
                const uint32_t c = color();
                const int a = integer("alpha", 0, 16);
                entries[c] = entry(c, a, next_is("add"));
            }
            else throw Error("not understood: " + m_w[m_at]);
        }
        if (frames & (frames - 1) || b.h % frames) throw Error("the picture doesn't hold that many frames");
        m_pictures[name] = store(b, format, block, bank, frames, entries);
    }

    // A picture into memory, and its colours into the palette
    Texture store(const Bmp& b, uint32_t format, bool block, int bank, int frames,
                  const std::map<uint32_t, uint32_t>& entries) {
        Texture t;
        t.format = format;
        t.w = b.w;
        t.h = b.h / frames;
        t.frames = frames;
        t.block = block;
        t.bank = 0;
        if (t.w > 1024 || t.h > 1024) throw Error("a texture has at most 1024 x 1024 texels");
        const int code = int(format >> 8);
        static const int BITS[4] = {4, 8, 16, 32}, BW[4] = {8, 8, 4, 4}, BH[4] = {8, 4, 4, 2};
        const int bits = BITS[code], bw = BW[code], bh = BH[code];
        t.row = block ? uint32_t((t.w + bw - 1) / bw) * 32 : uint32_t(t.w * bits + 63) / 64 * 8;
        t.bytes = t.row * uint32_t(block ? (t.h + bh - 1) / bh : t.h);
        t.bytes = (t.bytes + 31) & ~31u;
        t.adr = m_free;
        m_free += (t.bytes * uint32_t(frames) + 4095) & ~4095u;

        std::map<uint32_t, uint32_t> index;                 // of a palette entry
        const uint32_t most = format == IDX4 ? 16 : 256;
        for (int f = 0; f < frames; f++)
            for (int v = 0; v < t.h; v++)
                for (int u = 0; u < t.w; u++) {
                    const uint32_t c = b.dots[size_t(f * t.h + v) * b.w + u], a16 = ((c >> 24) + 8) >> 4;
                    uint32_t e = 0;
                    if (format == ARGB8888) e = c;
                    else if (format == ARGB1555)
                        e = c >> 31 << 15 | (c >> 19 & 31) << 10 | (c >> 11 & 31) << 5 | (c >> 3 & 31);
                    else {
                        const auto own = entries.find(c & 0xFFFFFF);
                        const uint32_t p = own != entries.end() && a16 ? own->second : entry(c, int(a16), false);
                        if (p >> 24 & 31) {                 // index 0 is the clear one
                            const auto known = index.find(p);
                            if (known != index.end()) e = known->second;
                            else {
                                e = uint32_t(index.size()) + 1;
                                index[p] = e;
                                if (e >= most)
                                    throw Error("more than " + std::to_string(most - 1) + " colours in the picture");
                            }
                        }
                    }
                    uint32_t adr = t.adr + uint32_t(f) * t.bytes;
                    int n = u;
                    if (block) {
                        adr += uint32_t(v / bh) * t.row + uint32_t(u / bw) * 32;
                        n = v % bh * bw + u % bw;
                    }
                    else adr += uint32_t(v) * t.row;
                    if (bits == 4) image.mem[adr + n / 2] |= uint8_t(e << n % 2 * 4);
                    else for (int i = 0; i < bits / 8; i++) image.mem[adr + n * bits / 8 + i] = uint8_t(e >> 8 * i);
                }
        if (format == IDX4 || format == IDX8) {
            const uint32_t banks = uint32_t(index.size()) / 16 + 1;
            if (bank < 0) {
                // the same colours in the same places are shared; letters mostly are
                for (uint32_t k = 0; k < m_next_bank && bank < 0; k++) {
                    bool same = true;
                    for (const auto& i : index) {
                        const auto e = m_palette.find(k * 16 + i.second);
                        same = same && e != m_palette.end() && e->second == i.first;
                    }
                    if (same && k + banks <= m_next_bank) bank = int(k);
                }
            }
            if (bank < 0) bank = int(m_next_bank);
            if (bank + banks > 64) throw Error("the palette is full");
            m_next_bank = std::max(m_next_bank, uint32_t(bank) + banks);
            t.bank = uint32_t(bank);
            for (const auto& i : index) m_palette[t.bank * 16 + i.second] = i.first;
        }
        return t;
    }

    void sprite(bool solid) {
        Texture t = Texture();
        if (solid) { t.format = SOLID; t.frames = 1; }
        else {
            const std::string name = word("a picture");
            if (!m_pictures.count(name)) throw Error("no such picture: " + name);
            t = m_pictures[name];
        }
        const double x = number("X"), y = number("Y");
        if (solid) {
            t.w = integer("the width", 1, 1024);
            t.h = integer("the height", 1, 1024);
        }
        uint32_t ctrl = t.format | (t.block ? uint32_t(BLOCK) : 0u), tint = 0x808080;
        bool middle = false;
        double sx = 1, sy = 1, turn = 0, slant = 0, from_u = 0, from_v = 0;
        int alpha = 16, box_w = 0, box_h = 0, hold = 0;
        std::vector<Image::Reaction> reactions;
        while (more()) {
            if (next_is("middle")) middle = true;
            else if (next_is("scale")) {
                sx = sy = number("the scale");
                if (more() && is_number(m_w[m_at])) sy = number("the scale in Y");
                if (sx <= 1 / 32.0 || sy <= 1 / 32.0) throw Error("a scale is above 1/32");
            }
            else if (next_is("turn")) turn = number("degrees");
            else if (next_is("slant")) slant = number("the slant");
            else if (next_is("box")) {
                box_w = integer("the box's width", 1, 1024);
                box_h = integer("the box's height", 1, 1024);
            }
            else if (next_is("from")) { from_u = number("U"); from_v = number("V"); }
            else if (next_is("smooth")) ctrl |= SMOOTH;
            else if (next_is("edge")) ctrl |= EDGE;
            else if (next_is("wrap")) ctrl |= WRAP;
            else if (next_is("hflip")) ctrl |= HFLIP;
            else if (next_is("vflip")) ctrl |= VFLIP;
            else if (next_is("keyoff")) ctrl |= KEY_OFF;
            else if (next_is("add")) ctrl |= ADD;
            else if (next_is("mesh")) ctrl |= MESH;
            else if (next_is("skip")) ctrl |= SKIP;
            else if (next_is("alpha")) alpha = integer("alpha", 0, 16);
            else if (next_is("tint")) tint = color();
            else if (next_is("color")) {
                const uint32_t c = color();
                tint = 0;
                for (int i = 0; i < 3; i++) tint |= ((c >> 8 * i & 255) * 128 + 127) / 255 << 8 * i;
            }
            else if (next_is("pri")) ctrl |= uint32_t(integer("the priority", 0, 7)) << PRI_SHIFT;
            else if (next_is("coll")) ctrl |= uint32_t(integer("the group", 0, 4)) << COLL_SHIFT;
            else if (next_is("when")) reactions.push_back(reaction(true));
            else if (next_is("unless")) reactions.push_back(reaction(false));
            else if (next_is("window")) ctrl |= uint32_t(integer("the window", 0, 3)) << WIN_SHIFT | WIN_EN;
            else if (next_is("outside"))
                ctrl |= uint32_t(integer("the window", 0, 3)) << WIN_SHIFT | WIN_EN | WIN_OUT;
            else if (next_is("bank")) t.bank = uint32_t(integer("the bank", 0, 63));
            else if (next_is("hold")) hold = integer("the frames held", 0, 15);
            else throw Error("not understood: " + m_w[m_at]);
        }
        if (ctrl & WRAP && (t.w & (t.w - 1) || t.h & (t.h - 1)))
            throw Error("a texture that repeats has sizes that are powers of two");
        if (reactions.size() > 1) throw Error("only one `when` or `unless` a sprite");

        std::vector<uint32_t> d(WORDS, 0u);
        int bw = t.w, bh = t.h;
        double left = x, top = y;
        if (sx == 1 && sy == 1 && turn == 0 && slant == 0 && !box_w) {
            if (middle) { left = x - bw / 2; top = y - bh / 2; }
        }
        else {
            // From texture to screen: size, then slant, then turn; and back again (5)
            ctrl |= AFFINE;
            const double r = turn * std::acos(-1.0) / 180;
            double c = std::cos(r), s = std::sin(r);
            if (std::fabs(c) < 1e-12) c = 0;
            if (std::fabs(s) < 1e-12) s = 0;
            const double f[4] = {c * sx, (-c * slant - s) * sy, s * sx, (-s * slant + c) * sy};
            const double det = f[0] * f[3] - f[1] * f[2];
            double g[4] = {f[3] / det, -f[1] / det, -f[2] / det, f[0] / det};
            if (box_w) { bw = box_w; bh = box_h; }
            else if (turn == 0 && slant == 0) {             // a texture W wide onto N dots
                bw = std::max(1, int(std::lround(t.w * sx)));
                bh = std::max(1, int(std::lround(t.h * sy)));
                g[0] = double(t.w) / bw;
                g[3] = double(t.h) / bh;
            }
            else {
                bw = int(std::ceil(t.w * std::fabs(f[0]) + t.h * std::fabs(f[1]) - 1e-9));
                bh = int(std::ceil(t.w * std::fabs(f[2]) + t.h * std::fabs(f[3]) - 1e-9));
            }
            if (middle) { left = x - bw / 2; top = y - bh / 2; }
            if (!box_w && (ctrl & SMOOTH) && !(ctrl & (EDGE | WRAP))) {
                // Room for the soft edge, the same on both sides so that the middle stays
                const int ex = int(std::ceil(sx / 2)), ey = int(std::ceil(sy / 2));
                bw += 2 * ex; left -= ex;
                bh += 2 * ey; top -= ey;
            }
            int64_t step[4];
            for (int i = 0; i < 4; i++) {
                step[i] = std::llround(g[i] * 65536);
                if (step[i] < -(1 << 21) || step[i] >= 1 << 21) throw Error("a step is from -32 to just under 32");
                d[W_A + i] = uint32_t(step[i]);
            }
            const int64_t half[2] = {step[0] * (bw - 1) + step[1] * (bh - 1), step[2] * (bw - 1) + step[3] * (bh - 1)};
            const int64_t size[2] = {int64_t(t.w) << 16, int64_t(t.h) << 16};
            for (int i = 0; i < 2; i++) {
                if (box_w) d[W_U0 + i] = uint32_t(std::llround((i ? from_v : from_u) * 65536) + (step[2 * i] + step[2 * i + 1]) / 2);
                else d[W_U0 + i] = uint32_t((size[i] - half[i]) >> 1);
            }
        }
        if (bw > 1024 || bh > 1024) throw Error("a box has at most 1024 x 1024 dots");
        const int ix = int(std::floor(left)), iy = int(std::floor(top));
        if (ix < -32768 || ix > 32767 || iy < -32768 || iy > 32767) throw Error("X and Y go from -32768 to 32767");
        d[W_CTRL] = ctrl;
        d[W_XY] = uint32_t(iy) << 16 | (uint32_t(ix) & 0xFFFF);
        d[W_BOX] = uint32_t(bh - 1) << 16 | uint32_t(bw - 1);
        d[W_TEX_ADR] = t.adr;
        d[W_TEX_SIZE] = uint32_t(t.h - 1) << 16 | uint32_t(t.w - 1);
        d[W_TEX_ROW] = t.bank << 16 | t.row;
        d[W_COLOR] = uint32_t(alpha) << 24 | tint;
        if (t.frames > 1) {
            uint32_t log2 = 0;
            while (1 << log2 < t.frames) log2++;
            d[W_ANIM_STEP] = t.bytes;
            d[W_ANIM] = log2 << 8 | uint32_t(hold);
        }
        add(d, "");
        List& l = m_lists.at(m_part);
        for (Image::Reaction& r : reactions) {
            r.adr = uint32_t(l.d.size()) - 1;
            l.reactions.push_back(r);
        }
    }

    Image::Reaction reaction(bool met) {
        static const uint32_t FIRST[5] = {0, 0, 4, 7, 9};
        const int pair = integer("two groups", 11, 44), a = pair / 10, b = pair % 10;
        if (b < a || b > 4) throw Error("two groups are 11, 12, 13, 14, 22, 23, 24, 33, 34 or 44");
        Image::Reaction r = {0, FIRST[a] + uint32_t(b - a), met};
        return r;
    }

    // Each list in one piece, the main one first, and the links between them
    void lay_out() {
        std::map<std::string, uint32_t> at;
        uint32_t adr = LISTS;
        for (const auto& l : m_lists) {
            at[l.first] = adr;
            adr += uint32_t(l.second.d.size() + 1) * 64;
        }
        if (adr > TEXTURES) throw Error("too many sprites");
        for (auto& l : m_lists) {
            uint32_t a = at[l.first];
            for (size_t i = 0; i <= l.second.d.size(); i++, a += 64) {
                std::vector<uint32_t> d(WORDS, 0u);
                if (i < l.second.d.size()) {
                    d = l.second.d[i];
                    const std::string& call = l.second.calls[i];
                    if (!call.empty()) {
                        if (!at.count(call)) throw Error("no such part: " + call);
                        d[W_LINK] = at[call];
                    }
                }
                else d[W_CTRL] = l.first.empty() ? uint32_t(TYPE_END) : uint32_t(SKIP | JUMP_RETURN);
                for (int k = 0; k < 64; k++) image.mem[a + k] = uint8_t(d[k / 4] >> 8 * (k % 4));
            }
            for (Image::Reaction r : l.second.reactions) {
                r.adr = at[l.first] + r.adr * 64;
                image.reactions.push_back(r);
            }
        }
        image.react(0);
        for (const auto& e : m_palette) {
            reg(PAL_ADR, e.first);
            reg(PAL_DAT, e.second);
        }
        reg(LIST_ADR, LISTS);
    }
};

Image read_scene(const std::string& path) { return Reader(path).image; }

}  // namespace sprite_engine
