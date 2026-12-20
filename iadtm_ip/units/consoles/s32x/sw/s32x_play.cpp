//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        s32x_play.cpp
//  Description:
//      Plays a cartridge image on hvl/s32x_play_top.sv (Gate 6; see ../README.md), built
//      with Verilator by `make player`, and records it, as the Mega Drive's md_play does:
//        <out>/frames.raw  each recorded frame: a text line "<frame> <width> <height>",
//                          then width x height pixels as R, G, B bytes, 0-31
//        <out>/sound.wav   o_snd_l and o_snd_r, 53,267 Hz
//        <out>/fNNNNN.ppm  pictures, with --ppm
//        <out>/sh2.txt     a line a frame: instructions run by the master and the slave,
//                          and their PCs at its end
//      Frame 1 is the first after reset and ends with its 224th line, when the pad changes.
//
//      usage: s32x_play --rom <bin> --out <dir> [--frames N] [--every N] [--ppm N]
//                       [--pads "<frame>:<length>:<buttons> ..."] [--reset <frame>]
//        --every N  record every Nth frame (default 1); --ppm N  a picture every N frames
//        --pads     buttons held on pad 1 (3-button), joined by "+": UP DOWN LEFT RIGHT
//                   A B C START, e.g. "640:6:START 900:120:RIGHT+B"
//        --reset    press the reset button after this frame, for the time of 3
//      Ends with 1 if the 68000 halted or the DDR port saw an error.
//  Date:        2026-12-19
//---------------------------------------------------------------------------------------
#include "Vs32x_play_top.h"
#include "verilated.h"
#include <cstdio>
#include <cstdlib>
#include <sstream>
#include <string>
#include <vector>

static Vs32x_play_top *d;
struct Press { int frame, length, buttons; };

[[noreturn]] static void die(const std::string &m) {
    fprintf(stderr, "s32x_play: %s\n", m.c_str());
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
    std::string rom_path, out, pads;
    int frames = 60, every = 1, ppm = 0, reset = 0;
    for (int i = 1; i + 1 < argc; i += 2) {
        std::string a = argv[i], v = argv[i + 1];
        if (a == "--rom") rom_path = v;
        else if (a == "--out") out = v;
        else if (a == "--frames") frames = atoi(v.c_str());
        else if (a == "--every") every = atoi(v.c_str());
        else if (a == "--ppm") ppm = atoi(v.c_str());
        else if (a == "--pads") pads = v;
        else if (a == "--reset") reset = atoi(v.c_str());
        else die("unknown option " + a);
    }
    if (rom_path.empty() || out.empty() || every < 1) die("see the usage in sw/s32x_play.cpp");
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
    FILE *fp = fopen((out + "/sh2.txt").c_str(), "w");
    if (!ff || !fs || !fp) die("cannot write in " + out);
    uint32_t samples = 0;
    wav_header(fs, 0);

    VerilatedContext ctx;
    ctx.commandArgs(argc, argv);                // For the DDR model's +DDR_... options
    d = new Vs32x_play_top(&ctx);
    d->i_clk = 0; d->i_rst_n = 0; d->i_reset_btn = 0; d->i_rom_mask = words - 1; d->i_rom_dat = 0;
    d->i_pad1_type = 1; d->i_pad1 = 0;
    for (int i = 0; i < 16; i++) { d->i_clk = 1; d->eval(); d->i_clk = 0; d->eval(); }
    d->i_rst_n = 1;

    std::vector<uint8_t> px;
    px.reserve(320 * 240 * 3);
    int frame = 1, lines = 0, width = 0;
    bool de = false, aden = false;
    uint32_t run[2] = {0, 0};
    int held = 0;                               // Clocks left of the reset button: no frames end meanwhile
    while (frame <= frames) {
        if (held) {                             // No video: a new frame starts afterwards
            px.clear();
            lines = 0;
            de = false;
        }
        else if (d->o_pix_ce) {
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
                fprintf(f, "P6\n%d %d\n31\n", width, height);
                fwrite(px.data(), 1, width * height * 3, f);
                fclose(f);
            }
            fprintf(fp, "%d %u %u %08x %08x\n", frame, run[0], run[1], d->o_pc_m, d->o_pc_s);
            if (frame % 20 == 0) {
                printf("frame %d: SH-2 instructions %u %u, PCs %08x %08x\n", frame, run[0], run[1], d->o_pc_m, d->o_pc_s);
                fflush(stdout); fflush(fp);
            }
            run[0] = run[1] = 0;
            px.clear();
            lines = 0;
            d->i_pad1 = 0;
            for (const Press &p : presses)
                if (frame >= p.frame && frame < p.frame + p.length) d->i_pad1 |= p.buttons;
            if (frame == reset) held = 3 * 896040;
            frame++;
        }
        if (d->o_snd_tick) {
            const int16_t s[2] = {(int16_t)d->o_snd_l, (int16_t)d->o_snd_r};
            fwrite(s, 2, 2, fs);
            samples++;
        }
        run[0] += d->o_sh2_retire & 1;
        run[1] += d->o_sh2_retire >> 1;
        if (d->o_aden && !aden) printf("the 32X is on in frame %d\n", frame);
        aden = d->o_aden;
        if (d->o_ddr_err) { printf("DDR error in frame %d\n", frame); break; }
        if (d->o_halted) { printf("the 68000 halted in frame %d\n", frame); break; }
        d->i_reset_btn = held != 0;
        if (held) held--;
        const uint16_t next = rom[d->o_rom_adr]; // One clock after the address, as block RAM
        d->i_clk = 1; d->eval();
        d->i_rom_dat = next;
        d->i_clk = 0; d->eval();
    }
    wav_header(fs, samples);
    fclose(fs);
    fclose(ff);
    fclose(fp);

    printf("%d frames, %u samples\n", frame - 1, samples);
    const bool bad = d->o_halted || d->o_ddr_err;
    delete d;
    return bad ? 1 : 0;
}
