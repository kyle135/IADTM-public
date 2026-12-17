// Author: Kyle D. Gilsdorf
// Reference outputs for hvl/snes_dsp_ref_tb.sv: runs a stimulus file from dsp_stim_gen.py on
// SPC_DSP from snes_spc 0.9.0 (Shay Green, LGPL 2.1), which is not stored in this repository.
//
//   g++ -std=gnu++11 -I<snes_spc dir> sw/dsp_ref.cpp <snes_spc dir>/SPC_DSP.cpp -o dsp_ref
//   dsp_ref stim.txt > golden.txt
//
// Output: "S <left> <right>" per sample, "X <endx> <envx0> <outx0> ... <envx7> <outx7>" every
// SNAPSHOT_CLOCKS clocks and "R <fnv1a of the 64 KB RAM>" at the end; all hex.
#include <cstdio>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <map>

#include "SPC_DSP.h"

static const int SNAPSHOT_CLOCKS = 1024;
static const int REG_FLG = 0x6C;
static const int RESET_FLG = 0xE0;

static unsigned char ram[0x10000 + 16];
static short samples[4];
static SPC_DSP dsp;

static uint32_t fnv1a(void) {
    uint32_t h = 2166136261u;
    for (int i = 0; i < 0x10000; i++) {
        h ^= ram[i];
        h *= 16777619u;
    }
    return h;
}

int main(int argc, char** argv) {
    if (argc != 2) {
        fprintf(stderr, "usage: %s stim.txt\n", argv[0]);
        return 2;
    }
    FILE* f = fopen(argv[1], "r");
    if (!f) {
        perror(argv[1]);
        return 2;
    }

    std::map<int, std::pair<int, int> > writes;
    int clocks = 0;
    char kind;
    unsigned a, b, c;
    while (fscanf(f, " %c", &kind) == 1) {
        if (kind == 'M' && fscanf(f, "%x %x", &a, &b) == 2) {
            ram[a] = (unsigned char)b;
        } else if (kind == 'W' && fscanf(f, "%x %x %x", &a, &b, &c) == 3) {
            writes[a] = std::make_pair(b, c);
        } else if (kind == 'E' && fscanf(f, "%x", &a) == 1) {
            clocks = a;
        } else {
            fprintf(stderr, "bad stimulus record %c\n", kind);
            return 2;
        }
    }
    fclose(f);

    dsp.init(ram);
    // The same start as the RTL's reset: registers zero, FLG $E0, no sample pending.
    unsigned char regs[SPC_DSP::register_count];
    memset(regs, 0, sizeof regs);
    regs[REG_FLG] = RESET_FLG;
    dsp.load(regs);

    for (int clock = 0; clock < clocks; clock++) {
        std::map<int, std::pair<int, int> >::const_iterator w = writes.find(clock);
        if (w != writes.end()) dsp.write(w->second.first, w->second.second);
        dsp.set_output(samples, 4);
        dsp.run(1);
        if (dsp.sample_count() != 0)
            printf("S %04x %04x\n", (unsigned short)samples[0], (unsigned short)samples[1]);
        if ((clock + 1) % SNAPSHOT_CLOCKS == 0) {
            printf("X %02x", dsp.read(0x7C));
            for (int v = 0; v < 8; v++)
                printf(" %02x %02x", dsp.read((v << 4) | 8), dsp.read((v << 4) | 9));
            printf("\n");
        }
    }
    printf("R %08x\n", fnv1a());
    return 0;
}
