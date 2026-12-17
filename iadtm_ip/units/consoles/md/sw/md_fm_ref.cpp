// Author: Kyle D. Gilsdorf
// md_fm_ref: plays sw/md_fm_gen.py's port writes on ymfm's ym2612 and prints each sample as
// md_fm_expect.hex does (left and right, 5 hex digits each, and the timer flags), so the two
// files can be compared line by line.
//
// ymfm (BSD-3-Clause, https://github.com/aaronsgiles/ymfm) is not stored here; the
// Makefile's fm_ref_check target compiles this file against a copy given as YMFM=<dir>.
//
// Everything goes through ymfm's public ym2612: write(), generate() and read_status(), with
// its timers counted here in whole samples. Two things are added before and after each
// generate(), where ymfm skips work for speed and the chip does not:
//   - invalidate_caches(), so that the key state is sampled every sample. Alone, ymfm samples
//     it only after a register write or every 4096 samples, which delays the key-off that
//     ends a CSM key-on.
//   - while the DAC plays, ymfm does not compute channel 6, whose feedback then stands still.
//     keep_channel_6() computes it and drops the result.
//
// usage: md_fm_ref <md_fm_writes.hex> <number of samples>
#include <cstdio>
#include <cstdlib>
#include <vector>
#include "ymfm_opn.cpp"                      // one unit: the OPN and FM engine templates

namespace {
struct Event { unsigned t, port, dat; };

class Intf : public ymfm::ymfm_interface {
public:
    // ymfm asks for a timer in YM2612 clocks; they are whole samples of 144 here.
    void ymfm_set_timer(uint32_t tnum, int32_t clocks) override
    {
        if (clocks >= 0 && clocks % 144 != 0) {
            std::fprintf(stderr, "timer %u: %d clocks is not a whole sample\n", tnum, clocks);
            std::exit(1);
        }
        m_left[tnum] = clocks < 0 ? 0 : clocks / 144;
    }
    void sample_starts()
    {
        for (unsigned n = 0; n < 2; n++)
            if (m_left[n] > 0 && --m_left[n] == 0)
                m_engine->engine_timer_expired(n);
    }
private:
    int32_t m_left[2] = {0, 0};
};

class Chip : public ymfm::ym2612 {
public:
    using ym2612::ym2612;
    void keep_channel_6()
    {
        output_data unused;
        if (m_dac_enable)
            m_fm.output(unused.clear(), 5, 256, 1 << 5);
    }
};
}

int main(int argc, char **argv)
{
    if (argc != 3) {
        std::fprintf(stderr, "usage: %s <md_fm_writes.hex> <samples>\n", argv[0]);
        return 2;
    }
    std::FILE *f = std::fopen(argv[1], "r");
    if (!f) { std::perror(argv[1]); return 2; }
    std::vector<Event> ev;
    unsigned long long v;
    while (std::fscanf(f, "%llx", &v) == 1)
        ev.push_back({unsigned(v >> 12), unsigned((v >> 8) & 0xF), unsigned(v & 0xFF)});
    std::fclose(f);
    unsigned long samples = std::strtoul(argv[2], nullptr, 0);

    Intf intf;
    Chip chip(intf);
    chip.reset();
    size_t k = 0;
    for (unsigned long t = 0; t < samples; t++) {
        for (; k < ev.size() && ev[k].t == t; k++)
            chip.write(ev[k].port, uint8_t(ev[k].dat));
        intf.sample_starts();
        chip.invalidate_caches();
        Chip::output_data out;
        chip.generate(&out);
        chip.keep_channel_6();
        std::printf("%05x%05x%x\n", unsigned(out.data[0]) & 0x1FFFF, unsigned(out.data[1]) & 0x1FFFF,
                    unsigned(chip.read_status()) & 3);
    }
    return 0;
}
