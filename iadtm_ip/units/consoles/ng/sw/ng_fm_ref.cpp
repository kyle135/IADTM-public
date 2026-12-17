// Author: Kyle D. Gilsdorf
// ng_fm_ref: plays sw/ng_fm_gen.py's event script on ymfm's OPNA FM engine with the
// YM2610's channel mask, and prints each sample as ng_fm_expect.hex does (left and right,
// 5 hex digits each), so the two files can be compared line by line.
//
// ymfm (BSD-3-Clause, https://github.com/aaronsgiles/ymfm) is not stored here; the
// Makefile's fm_ref_check target compiles this file against a copy given as YMFM=<dir>.
//
// Every sample is clocked and output as ymfm's ym2610::clock_fm_and_adpcm() does for its
// FM part (right shift 1, no clipping below 32767), with one change: the caches are
// invalidated before every sample, so the key state is sampled every sample as on the
// chip. Unchanged, ymfm samples it only after a register write or every 4096 samples,
// which delays the key-off that ends a CSM key-on.
//
// usage: ng_fm_ref <ng_fm_writes.hex> <number of samples>
#include <cstdio>
#include <cstdlib>
#include <vector>
#include "ymfm_opn.cpp"                      // one unit: the OPN and FM engine templates

namespace {
struct Event { unsigned t, port, reg, dat; };
struct Intf : ymfm::ymfm_interface {};
const uint32_t YM2610_CHANNELS = 0x36;          // OPNA channels 1, 2, 4 and 5
}

int main(int argc, char **argv)
{
    if (argc != 3) {
        std::fprintf(stderr, "usage: %s <ng_fm_writes.hex> <samples>\n", argv[0]);
        return 2;
    }
    std::FILE *f = std::fopen(argv[1], "r");
    if (!f) { std::perror(argv[1]); return 2; }
    std::vector<Event> ev;
    unsigned long long v;
    while (std::fscanf(f, "%llx", &v) == 1)
        ev.push_back({unsigned(v >> 20), unsigned((v >> 16) & 0xF),
                      unsigned((v >> 8) & 0xFF), unsigned(v & 0xFF)});
    std::fclose(f);
    unsigned long samples = std::strtoul(argv[2], nullptr, 0);

    Intf intf;
    ymfm::fm_engine_base<ymfm::opna_registers> fm(intf);
    fm.reset();
    size_t k = 0;
    for (unsigned long t = 0; t < samples; t++) {
        for (; k < ev.size() && ev[k].t == t; k++) {
            const Event &e = ev[k];
            if (e.port == 0)
                fm.write(e.reg, e.dat);
            else if (e.port == 1 && e.reg >= 0x30)
                fm.write(0x100 | e.reg, e.dat);
            else if (e.port == 2)
                fm.write(0x27, e.dat & 0xC0);
            else if (e.port == 3)
                fm.engine_timer_expired(0);
        }
        fm.invalidate_caches();
        fm.clock(YM2610_CHANNELS);
        ymfm::fm_engine_base<ymfm::opna_registers>::output_data out;
        out.clear();
        fm.output(out, 1, 32767, YM2610_CHANNELS);
        std::printf("%05x%05x\n", unsigned(out.data[0]) & 0x3FFFF, unsigned(out.data[1]) & 0x3FFFF);
    }
    return 0;
}
