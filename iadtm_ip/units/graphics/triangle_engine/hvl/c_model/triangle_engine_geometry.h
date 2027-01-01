// Copyright (c) 2026 It's All Digital to Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// The geometry unit's reference model: the rules of doc/GEOMETRY_UNIT_SPEC.md, in whole numbers of the widths given there. It stands
// in front of the triangle engine's model and takes the same register writes; those that it doesn't know go through unchanged.
//---------------------------------------------------------------------------------------
#pragma once
#include "triangle_engine_model.h"

namespace triangle_engine {
constexpr int MATRICES = 32, CUT_LIST = 64;                 // Matrices, and triangles that can wait to be cut by the program
constexpr int RUN_CLOCKS = 21;                              // What a corner costs, in clocks (measured)

struct Matrix { int32_t m[3][3], t[3]; };                   // m: 14 bits after the point; t: 8
struct View { s64 x, y, z; };                               // As the camera sees a corner: x right, y up, z away; 32 bits, 8 after the point
enum { NEAR_ = 1, LEFT = 2, RIGHT = 4, ABOVE = 8, BELOW = 16, CUT = 32 };       // What a corner is outside of; CUT: it has no place on the screen

struct Lens { int fx = 0, fy = 0, mx = 0, my = 0, near_ = 1, width = 640, height = 480; };      // fx to my in 1/16 dot
View turn(const Matrix &m, int x, int y, int z);            // Section 4, step 1
struct Place { int x = 0, y = 0, w = 0, flags = 0; };       // x, y, w hold only without CUT
Place project(const Lens &l, const View &v, bool limit = true);     // Section 4, steps 2 to 4; without limit, W as it comes

class Geometry {
public:
    Engine engine;
    void write(u32 adr, u32 data);
    void frame_go(bool ready);
    struct Cut { u32 a, b; };
    std::vector<Cut> cuts;                                  // The list that the program reads
    struct Stat { int corners = 0, handed = 0, outside = 0, cut = 0, lost = 0, words = 0; } stat;      // Of the set being written; words: all writes
    std::vector<std::pair<u32, u32>> *log = nullptr;        // If it is there, all writes are noted in it
    // What a program knows itself, for the one that stands in for it (triangle_engine_cutter.cpp)
    Lens lens() const;
    View view(u32 n) const { const int16_t *p = place[n]; return turn(matrix[used[n]], p[0], p[1], p[2]); }
    u32 word(u32 n, int k) const { return shadow[n][k]; }
    int flags(u32 n) const { return flag[n]; }
private:
    Matrix matrix[MATRICES] = {}; int16_t place[CORNERS][4] = {}; uint8_t used[CORNERS] = {}, flag[CORNERS] = {};
    u32 shadow[CORNERS][4] = {}, tri_a = 0, focal = 0, mid = 0, near_ = 1, ctrl = 0;
};

// Stands in for the program on the SH-2: takes the list, cuts each triangle and writes what is left of it from corner `spare` on.
// Returns how many it wrote; full counts those for which there were no corners left
int cut_by_program(Geometry &g, u32 &spare, int &full);
int geometry_cases(int &checks);
}
