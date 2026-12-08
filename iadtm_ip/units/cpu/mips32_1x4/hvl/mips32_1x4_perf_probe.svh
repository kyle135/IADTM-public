//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mips32_1x4_perf_probe.svh
//  Description:
//      Cache and bus event counters for a bench that instantiates mips32_1x4 as u_dut
//      (FEAT-015 step 6). Included inside the bench module, which must declare clk,
//      rst_n, DCACHE_EN, i_ready, d_ready, i_HSEL, i_HTRANS, d_HSEL, d_HTRANS and
//      d_HWRITE. Counting is simulation-only: probes are hierarchical, nothing is
//      added to the RTL. perf_report() prints one line per core and the bus totals.
//---------------------------------------------------------------------------------------
    int pp_i_hit  [4] = '{default: 0};    // I-cache bursts served from the cache
    int pp_i_miss [4] = '{default: 0};    // I-cache line fills
    int pp_i_byp  [4] = '{default: 0};    // I-cache bursts forwarded (uncached)
    int pp_d_hit  [4] = '{default: 0};    // D-cache load hits
    int pp_d_miss [4] = '{default: 0};    // D-cache load misses (line fills)
    int pp_d_shit [4] = '{default: 0};    // D-cache stores that updated a cached line
    int pp_i_beats = 0, pp_d_beats = 0, pp_d_wbeats = 0, pp_cycles = 0;

    for (genvar c = 0; c < 4; c++) begin : g_pp_core
        always @(posedge clk) if (rst_n) begin
            if (u_dut.CPU_CORES[c].u_icache.acc_c && u_dut.CPU_CORES[c].u_icache.tag_hit_c)   pp_i_hit[c]++;
            if (u_dut.CPU_CORES[c].u_icache.fill_start_c)                                   pp_i_miss[c]++;
            if (u_dut.CPU_CORES[c].u_icache.acc_c && u_dut.CPU_CORES[c].u_icache.bypass_ns_c) pp_i_byp[c]++;
        end
        if (DCACHE_EN) begin : g_pp_d
            always @(posedge clk) if (rst_n) begin
                if (u_dut.CPU_CORES[c].u_dcache.g_cache.state_r == 3'd1 &&
                    u_dut.CPU_CORES[c].u_dcache.g_cache.tag_hit_c)      pp_d_hit[c]++;
                if (u_dut.CPU_CORES[c].u_dcache.g_cache.fill_start_c) pp_d_miss[c]++;
                if (u_dut.CPU_CORES[c].u_dcache.g_cache.st_update_c)  pp_d_shit[c]++;
            end
        end
    end

    always @(posedge clk) if (rst_n) begin
        pp_cycles++;
        if (i_HSEL && i_HTRANS[1] && i_ready) pp_i_beats++;
        if (d_HSEL && d_HTRANS[1] && d_ready) begin
            pp_d_beats++;
            if (d_HWRITE) pp_d_wbeats++;
        end
    end

    task automatic perf_report(input string tag, input int run_cycles);
        for (int c = 0; c < 4; c++)
            $display("PERF %s core %0d: I hit %0d miss %0d bypass %0d | D load hit %0d miss %0d, store hit %0d",
                     tag, c, pp_i_hit[c], pp_i_miss[c], pp_i_byp[c], pp_d_hit[c], pp_d_miss[c], pp_d_shit[c]);
        $display("PERF %s total: %0d cycles to finish; bus beats I %0d, D %0d (%0d writes)",
                 tag, run_cycles, pp_i_beats, pp_d_beats, pp_d_wbeats);
    endtask
