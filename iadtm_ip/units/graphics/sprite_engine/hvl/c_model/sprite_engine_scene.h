// Copyright (c) 2026 It's All Digital to Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// The scene tool: BMP pictures and a scene file in, textures, a palette and a sprite list
// out, as the bytes and register writes the engine is given. The scene file's language is
// described in sprite_engine_scene.cpp.
//---------------------------------------------------------------------------------------
#ifndef SPRITE_ENGINE_SCENE_H
#define SPRITE_ENGINE_SCENE_H

#include "sprite_engine_model.h"

namespace sprite_engine {

struct Bmp {                                    // {A, R, G, B} a dot, top row first
    int w, h;
    std::vector<uint32_t> dots;
    Bmp() : w(0), h(0) {}
};

// These throw std::runtime_error with a sentence that says what is wrong
Bmp read_bmp(const std::string& path);
void write_bmp(const std::string& path, int w, int h, const std::vector<uint32_t>& dots);

// Memory and registers as software would leave them before the first frame
struct Image {
    std::map<uint32_t, uint8_t> mem;
    std::vector<std::pair<uint32_t, uint32_t> > regs;       // address, data; in order
    // What software does between two frames: a sprite that is drawn only `when` two groups have
    // met, or `unless` they have. Until a frame has been drawn none have
    struct Reaction {
        uint32_t adr, pair;                                 // its descriptor; the bit in COLLISION
        bool met;                                           // drawn when it is 1
    };
    std::vector<Reaction> reactions;
    Bmp back;                   // an incoming background, for an engine with BG_IN: {priority, R, G, B}
    bool has_back() const { return back.w > 0; }
    void behind(const Bmp& b, int pri);                     // one more picture over what is in it

    void apply(Model& m) const;
    // Sets SKIP in the list for this COLLISION, and in the model's memory if there is one
    void react(uint32_t collision, Model* m = nullptr);
    int frames() const { return reactions.empty() ? 1 : 2; }    // until the picture is as it stays
    // <prefix>_mem.hex for $readmemh, 64-bit words with their addresses / 8; <prefix>_reg.hex,
    // an address and its data in each 64-bit word; and with a background <prefix>_back.hex, first
    // its width and its height, then its dots row by row, in 32-bit words.
    void save(const std::string& prefix) const;
    static Image load(const std::string& prefix);
};

Image read_scene(const std::string& path);

}  // namespace sprite_engine
#endif
