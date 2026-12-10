//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        md_play.cpp
//  Description:
//      Plays a cartridge image on hvl/md_play_top.sv (Gate 9; see ../README.md), built
//      with Verilator by `make player`, and records it:
//        <out>/frames.raw  each recorded frame: a text line "<frame> <width> <height>",
//                          then width x height pixels as R, G, B bytes holding the
//                          colour's level, 0-14
//        <out>/sound.wav   o_snd_l and o_snd_r, 53,267 Hz
//        <out>/fNNNNN.ppm  pictures, with --ppm
//      Frame 1 is the first after reset and ends with its 224th line, when the pads
//      change; MAME's frames are counted and its pads changed at the same point
//      (sw/md_mame_dump.lua).
//
//      usage: md_play --rom <bin> --out <dir> [--frames N] [--every N] [--ppm N]
//                     [--pads "<frame>:<length>:<buttons> ..."] [--save <file>]
//        --every N  record every Nth frame (default 1); --ppm N  a picture every N frames
//        --pads     buttons held on pad 1 (3-button), joined by "+": UP DOWN LEFT RIGHT
//                   A B C START, e.g. "640:6:START 900:120:RIGHT+B"
//        --save     the battery RAM, 64 KiB as md_cart holds it: loaded if the file
//                   exists, and written at the end if the program wrote the RAM
//  Date:        2026-12-09
//---------------------------------------------------------------------------------------
#include "Vmd_play_top.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <sstream>
#include <string>
#include <vector>

static Vmd_play_top *d;
struct Press { int frame, length, buttons; };

static void clock_once() {
    d->i_clk = 1; d->eval();
    d->i_clk = 0; d->eval();
}

[[noreturn]] static void die(const std::string &m) {
    fprintf(stderr, "md_play: %s\n", m.c_str());
    exit(2);
}

static std::vector<uint8_t> read_file(const std::string &path) {
    std::vector<uint8_t> b;
    FILE *f = fopen(path.c_str(), "rb");
    if (!f) return b;
    uint8_t buf[65536];
    for (size_t n; (n = fread(buf, 1, sizeof buf, f)) > 0;) b.insert(b.end(), buf, buf + n);
    fclose(f);
    return b;
}

static std::vector<Press> parse_pads(const std::string &s) {
    static const char *names[8] = {"UP", "DOWN", "LEFT", "RIGHT", "B", "C", "A", "START"};
    std::vector<Press> v;
    std::istringstream in(s);
    for (std::string w; in >> w;) {
        Press p{0, 0, 0};
        int at = 0;
        if (sscanf(w.c_str(), "%d:%d:%n", &p.frame, &p.length, &at) != 2 || !at) die("bad press " + w);
        std::istringstream bs(w.substr(at));
        for (std::string b; std::getline(bs, b, '+');) {
            int i = 0;
            while (i < 8 && b != names[i]) i++;
            if (i == 8) die("bad button " + b);
            p.buttons |= 1 << i;
        }
        v.push_back(p);
    }
    return v;
}

static void put32(FILE *f, uint32_t v) { for (int i = 0; i < 4; i++) fputc(v >> (8 * i) & 255, f); }

static void wav_header(FILE *f, uint32_t samples) {
    const uint32_t rate = 53267;
    fseek(f, 0, SEEK_SET);
    fwrite("RIFF", 1, 4, f); put32(f, 36 + samples * 4); fwrite("WAVEfmt ", 1, 8, f);
    put32(f, 16); put32(f, 1 | 2 << 16); put32(f, rate); put32(f, rate * 4); put32(f, 4 | 16 << 16);
    fwrite("data", 1, 4, f); put32(f, samples * 4);
}

int main(int argc, char **argv) {
    std::string rom_path, out, pads, save;
    int frames = 60, every = 1, ppm = 0;
    for (int i = 1; i + 1 < argc; i += 2) {
        std::string a = argv[i], v = argv[i + 1];
        if (a == "--rom") rom_path = v;
        else if (a == "--out") out = v;
        else if (a == "--frames") frames = atoi(v.c_str());
        else if (a == "--every") every = atoi(v.c_str());
        else if (a == "--ppm") ppm = atoi(v.c_str());
        else if (a == "--pads") pads = v;
        else if (a == "--save") save = v;
        else die("unknown option " + a);
    }
    if (rom_path.empty() || out.empty() || every < 1) die("see the usage in sw/md_play.cpp");
    const std::vector<Press> presses = parse_pads(pads);

    const std::vector<uint8_t> image = read_file(rom_path);
    if (image.size() < 512 || image.size() > (4u << 20)) die("no cartridge image of 512 B to 4 MiB at " + rom_path);
    size_t words = 256;
    while (words * 2 < image.size()) words *= 2;
    std::vector<uint16_t> rom(words, 0xFFFF);
    for (size_t i = 0; i < image.size(); i++)
        rom[i / 2] = (i & 1) ? (rom[i / 2] & 0xFF00) | image[i] : (rom[i / 2] & 0x00FF) | image[i] << 8;

    FILE *ff = fopen((out + "/frames.raw").c_str(), "wb");
    FILE *fs = fopen((out + "/sound.wav").c_str(), "wb");
    if (!ff || !fs) die("cannot write in " + out);
    uint32_t samples = 0;
    wav_header(fs, 0);

    VerilatedContext ctx;
    d = new Vmd_play_top(&ctx);
    d->i_clk = 0; d->i_rst_n = 0; d->i_rom_mask = words - 1; d->i_rom_ready = 1;
    d->i_pad1_type = 1; d->i_pad2_type = 0; d->i_pad1 = 0; d->i_pad2 = 0; d->i_bat_clean = 0;
    d->i_bat_wr = 0; d->i_rom_dat = 0;
    d->eval();

    // The battery RAM: the save file, or $FF. Byte 0 of the file is address bits 15-0 = 0.
    std::vector<uint8_t> ram = read_file(save);
    ram.resize(65536, 0xFF);
    for (int i = 0; i < 32768; i++) {
        d->i_bat_adr = i; d->i_bat_dat = ram[2 * i] << 8 | ram[2 * i + 1]; d->i_bat_wr = 1;
        clock_once();
    }
    d->i_bat_wr = 0;
    d->i_rst_n = 1;

    std::vector<uint8_t> px;
    px.reserve(320 * 240 * 3);
    int frame = 1, lines = 0, width = 0;
    bool de = false;
    while (frame <= frames) {
        if (d->o_pix_ce) {
            if (d->o_de) {
                px.push_back(d->o_r); px.push_back(d->o_g); px.push_back(d->o_b);
                width = d->o_h40 ? 320 : 256;
            }
            if (de && !d->o_de) lines++;
            de = d->o_de;
        }
        if (lines == 224) {                     // The frame's picture is complete
            const int height = px.size() / 3 / width;
            if (frame % every == 0) {
                fprintf(ff, "%d %d %d\n", frame, width, height);
                fwrite(px.data(), 1, width * height * 3, ff);
                fflush(ff);
            }
            if (ppm && frame % ppm == 0) {
                char name[32];
                snprintf(name, sizeof name, "/f%05d.ppm", frame);
                FILE *f = fopen((out + name).c_str(), "wb");
                fprintf(f, "P6\n%d %d\n14\n", width, height);
                fwrite(px.data(), 1, width * height * 3, f);
                fclose(f);
            }
            if (frame % 100 == 0) { printf("frame %d\n", frame); fflush(stdout); }
            px.clear();
            lines = 0;
            d->i_pad1 = 0;
            for (const Press &p : presses)
                if (frame >= p.frame && frame < p.frame + p.length) d->i_pad1 |= p.buttons;
            frame++;
        }
        if (d->o_snd_tick) {
            const int16_t s[2] = {(int16_t)d->o_snd_l, (int16_t)d->o_snd_r};
            fwrite(s, 2, 2, fs);
            samples++;
        }
        if (d->o_halted) { printf("the 68000 halted in frame %d\n", frame); break; }
        const uint16_t next = rom[d->o_rom_adr]; // One clock after the address, as block RAM
        d->i_clk = 1; d->eval();
        d->i_rom_dat = next;
        d->i_clk = 0; d->eval();
    }
    wav_header(fs, samples);
    fclose(fs);
    fclose(ff);

    printf("%d frames, %u samples; battery RAM %s%s\n", frame - 1, samples,
           d->o_bat_present ? "present" : "absent", d->o_bat_dirty ? ", written" : "");
    if (!save.empty() && d->o_bat_dirty) {
        d->i_rst_n = 0;
        FILE *f = fopen(save.c_str(), "wb");
        if (!f) die("cannot write " + save);
        for (int i = 0; i < 32768; i++) {
            d->i_bat_adr = i;
            clock_once();
            fputc(d->o_bat_dat >> 8, f);
            fputc(d->o_bat_dat & 255, f);
        }
        fclose(f);
    }
    const bool halted = d->o_halted;
    delete d;
    return halted ? 1 : 0;
}
