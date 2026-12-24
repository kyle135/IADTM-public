//------------------------------------------------------------------------------
//  Licensing:   Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital To Me
//  Author:      Kyle D. Gilsdorf
//  File:        mot_68000_step_tb.sv
//  Module:      mot_68000_step_tb
//  Description: Gate 17, golden single-instruction vectors (FEAT-054). Runs the
//               SingleStepTests/m68000 tests (MAME's microcoded 68000; not in this
//               repository) converted by sw/step_tests.py.
//               For each test the core is reset into a preamble served from an overlay
//               (the reset vectors and a ROM window at pre_base, visible only until the
//               preamble's last instruction): it loads USP and D0-D7/A0-A6, then RTE
//               pops SR and PC (from an overlaid frame below SSP) into the instruction
//               under test. When that instruction (or the
//               exception it takes) ends, the registers, SR, next-instruction address
//               and every RAM byte the test lists are compared with the test's final
//               state. Tests with an odd SSP are skipped (the preamble's RTE pops its
//               frame from SSP-6). The bus cycles are compared in order too (Gate 14)
//               and counted apart: kind, address, FC, strobes and write data, from the
//               third program read on (the RTE reads the test's first two words on the
//               chip). Clock counts are only reported against the test's.
//               Plusargs: +VEC=<file> (required), +MAX=<n> tests, +SHOW=<n> failures
//               printed (default 10), +SHOWBUS=<n> bus-order mismatches printed
//               (default 0), +TRACE=1.
//               Ends with $fatal if any test fails.
//------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module mot_68000_step_tb;

    logic [23:0] pre_base = 24'hFFF000;               // preamble ROM window (overlay), chosen per test

    logic        clk = 1'b0;
    logic        rst_n = 1'b0;
    logic        as_n, rd_wr_n, uds_n, lds_n, bg_n, e, vma_n, cpu_clk, bus_oe_n, rst_out_n;
    logic [23:1] adr;
    tri   [15:0] dat;
    logic [ 2:0] fc;
    tri1         halt_n;
    logic        dtack_n;
    int          as_states;

    always #5 clk = ~clk;

    // Memory: the test's RAM (bytes), plus the preamble overlay.
    logic [7:0]  mem [int];
    logic [7:0]  snap_mem [int];
    logic [7:0]  init_mem [int];
    logic [31:0] snap_d [0:7], snap_a [0:6], snap_usp, snap_ssp;
    logic [15:0] snap_sr;
    logic [15:0] pre [0:63];
    logic        pre_on;                             // overlay visible
    logic        frame_last = 1'b0;
    // Bus cycles since the preamble ended: {write, fc, uds, lds, address, data}
    typedef struct packed {
        logic        wr;
        logic [ 2:0] fc;
        logic        uds, lds;
        logic [23:0] adr;
        logic [15:0] dat;
    } bus_t;
    bus_t        blog [$], bexp [$];
    wire  [23:0] badr = {adr, 1'b0};
    logic [23:0] frame_base;                         // RTE frame (SR, PC) the preamble pops
    logic [15:0] frame [0:2];
    wire         w_frame_hit = pre_on && (badr >= frame_base) && (badr < frame_base + 24'd6);
    wire         w_pre_hit = pre_on && ((badr < 24'd8) || (badr[23:7] == pre_base[23:7]));

    function automatic logic [7:0] rd8(input int a);
        return mem.exists(a) ? mem[a] : 8'h00;
    endfunction
    function automatic logic [7:0] rd_init(input int a);
        return init_mem.exists(a) ? init_mem[a] : 8'h00;
    endfunction
    bit aedump;                                   // +AEDUMP: print the stacked frame of address-error tests
    function automatic logic [7:0] snap8(input int a);
        return snap_mem.exists(a) ? snap_mem[a] : 8'h00;
    endfunction

    wire [15:0] w_rdat = w_frame_hit ? frame[(badr - frame_base) >> 1] :
                         w_pre_hit ? ((badr < 24'd8) ? (badr == 24'd4 ? {8'h00, pre_base[23:16]} :
                                                        badr == 24'd6 ? pre_base[15:0] :
                                                        badr == 24'd0 ? 16'h0000 : 16'h0400)
                                                     : pre[badr[6:1]])
                                   : {rd8(int'(badr)), rd8(int'(badr) | 1)};
    assign dat     = (!as_n && rd_wr_n) ? w_rdat : 16'hzzzz;
    assign dtack_n = !(!as_n && (as_states >= 2));

    always @(posedge clk) begin
        if (!rst_n || as_n || (rd_wr_n && uds_n && lds_n)) as_states <= 0;  // or between TAS's halves
        else                as_states <= as_states + 1;
        if (trace && !as_n && (as_states == 2))
            $display("    bus %s %06h fc=%0d %04h uds=%0b lds=%0b", rd_wr_n ? "rd" : "WR", badr, fc,
                     rd_wr_n ? w_rdat : dat, uds_n, lds_n);
        if (rst_n && !pre_on && !as_n && (as_states == 2))
            blog.push_back('{!rd_wr_n, fc, !uds_n, !lds_n, badr, rd_wr_n ? w_rdat : dat});
        // The RTE's last frame read ends the overlay, once that bus cycle ends.
        if (!as_n && rd_wr_n && w_frame_hit && (badr == frame_base + 24'd4))
            frame_last <= 1'b1;
        else if (as_n && frame_last) begin
            frame_last <= 1'b0;
            pre_on     <= 1'b0;
        end
        if (!as_n && !rd_wr_n && (as_states == 2)) begin
            if (!uds_n) mem[int'(badr)]     = dat[15:8];
            if (!lds_n) mem[int'(badr) | 1] = dat[7:0];
        end
    end

    mot_68000 dut (
        .i_clk      ( clk      ), .i_rst_n    ( rst_n    ), .i_ce ( 1'b1 ),
        .o_as_n     ( as_n     ), .o_rd_wr_n  ( rd_wr_n  ),
        .o_uds_n    ( uds_n    ), .o_lds_n    ( lds_n    ),
        .i_dtack_n  ( dtack_n  ), .o_adr      ( adr      ), .t_dat ( dat ),
        .o_fc       ( fc       ), .i_ipl_n    ( 3'b111   ),
        .i_berr_n   ( 1'b1     ), .t_halt_n   ( halt_n   ),
        .i_br_n     ( 1'b1     ), .o_bg_n     ( bg_n     ), .i_bgack_n ( 1'b1 ),
        .o_e        ( e        ), .o_vma_n    ( vma_n    ), .i_vpa_n   ( 1'b1 ),
        .o_clk      ( cpu_clk  ), .o_bus_oe_n ( bus_oe_n ), .o_rst_n   ( rst_out_n )
    );

    // Instruction boundaries
    wire boundary = dut.w_boundary;

    // Vector file
    int          fd;
    string       vec_path;
    int          max_tests = 1 << 30, show = 10, trace = 0;
    int          n_run = 0, n_pass = 0, n_fail = 0, n_skip = 0, n_timeout = 0, n_fail_ae = 0, n_ae = 0;
    int          show_bus = 0, n_bus = 0;        // Tests whose bus cycles all match, in order
    int          clk_hist [int];                 // Measured - expected clocks: count
    int          ae_hist [int];                  // The same, for address-error tests

    function automatic void put_pre(input int w, input logic [15:0] v); pre[w] = v; endfunction

    task automatic build_preamble(input logic [31:0] r [0:18]);
        // MOVEA.L #usp,A0 / MOVE A0,USP / MOVEM.L table,D0-D7/A0-A6 / MOVEA.L #ssp-6,A7 /
        // RTE ; table of 15 longs at +32. RTE loads SR and PC together, so a set trace
        // bit first applies to the instruction under test, and pops a frame served from
        // the overlay (the test's RAM below SSP is left alone).
        logic [31:0] tgt = r[18] - 32'd4;
        logic [31:0] fsp = r[16] - 32'd6;
        logic [31:0] tab;
        // The 128-byte window must not hide the RTE frame or any of the test's RAM
        // (a test whose SSP is just above $FFF000 would otherwise read its frame
        // words as register values).
        logic [23:0] cand [0:3] = '{24'hFFF000, 24'hF00000, 24'h800000, 24'h400000};
        foreach (cand[c]) begin
            bit clash = (fsp[23:0] + 24'd6 > cand[c]) && (fsp[23:0] < cand[c] + 24'd128);
            foreach (mem[a]) if (a >= int'(cand[c]) && a < int'(cand[c]) + 128) clash = 1;
            if (!clash) begin pre_base = cand[c]; break; end
        end
        tab = {8'h00, pre_base} + 32'd32;
        put_pre(0, 16'h207C); put_pre(1, r[15][31:16]); put_pre(2, r[15][15:0]);
        put_pre(3, 16'h4E60);
        put_pre(4, 16'h4CF9); put_pre(5, 16'h7FFF); put_pre(6, tab[31:16]); put_pre(7, tab[15:0]);
        put_pre(8, 16'h2E7C); put_pre(9, fsp[31:16]); put_pre(10, fsp[15:0]);
        put_pre(11, 16'h4E73);
        frame_base = fsp[23:0];
        frame[0] = r[17][15:0]; frame[1] = tgt[31:16]; frame[2] = tgt[15:0];
        for (int i = 0; i < 15; i++) begin
            put_pre(16 + 2*i, r[i][31:16]);
            put_pre(17 + 2*i, r[i][15:0]);
        end
    endtask

    initial begin
        string       tag, name;
        logic [31:0] ir [0:18], fr [0:18], pf0, pf1, v;
        int          n, a, b, clocks, rc;
        int          bcount, cyc, t0, tc, te, tb, over;
        bit [1:0]    seen;                           // The next address's two words have been read
        bit          bad, skip, ae;
        logic [31:0] got_pc;

        if (!$value$plusargs("VEC=%s", vec_path)) $fatal(1, "[step_tb] +VEC=<file> required");
        void'($value$plusargs("MAX=%d", max_tests));
        void'($value$plusargs("SHOW=%d", show));
        void'($value$plusargs("TRACE=%d", trace));
        void'($value$plusargs("SHOWBUS=%d", show_bus));
        aedump = $test$plusargs("AEDUMP");
        fd = $fopen(vec_path, "r");
        if (fd == 0) $fatal(1, "[step_tb] cannot open %s", vec_path);

        while (n_run + n_skip < max_tests) begin
            rc = $fscanf(fd, " %s", tag);
            if (rc != 1 || tag == "E") break;
            rc = $fscanf(fd, " %s", name);
            rc = $fscanf(fd, " I");
            for (int i = 0; i < 19; i++) rc = $fscanf(fd, " %h", ir[i]);
            rc = $fscanf(fd, " %h %h", pf0, pf1);
            mem.delete();
            init_mem.delete();
            snap_mem.delete();
            rc = $fscanf(fd, " R %h", n);
            for (int i = 0; i < n; i++) begin rc = $fscanf(fd, " %h %h", a, b); mem[a] = 8'(b); init_mem[a] = 8'(b); end
            rc = $fscanf(fd, " F");
            for (int i = 0; i < 19; i++) rc = $fscanf(fd, " %h", fr[i]);
            skip = ir[16][0];                        // odd SSP: the preamble's RTE would fault
            if (skip) begin
                rc = $fscanf(fd, " M %h", n);
                for (int i = 0; i < n; i++) rc = $fscanf(fd, " %h %h", a, b);
                rc = $fscanf(fd, " L %h", clocks);
                rc = $fscanf(fd, " B %h", n);
                for (int i = 0; i < n; i++) rc = $fscanf(fd, " %h %h %h %h %h %h", a, a, a, a, a, a);
                n_skip++;
                continue;
            end

            // Run: reset into the preamble, count boundaries, stop after the test's.
            build_preamble(ir);
            blog.delete();
            bexp.delete();
            pre_on = 1'b1;
            rst_n  = 1'b0;
            repeat (4) @(posedge clk);
            rst_n  = 1'b1;
            // One boundary per instruction (or exception). Once the RTE has read its frame,
            // its boundary comes next, then the test's. At a boundary w_next_fetch_pc is
            // the next instruction's address (MAME's final PC, m_au, is that + 4), and the
            // finished instruction's results are written on that clock: sample one later.
            bcount = 0; cyc = 0; t0 = -1; tc = -1; te = -1; tb = -1; over = -1; got_pc = 32'hFFFFFFFF;
            while (cyc < 40000) begin
                @(posedge clk);
                cyc++;
                if ((t0 >= 0) && (tc < 0) && dut.w_fc_valid) begin      // the test's commit
                    tc = cyc;
                    over = -1;
                end else if (tc >= 0) begin
                    if (over < 0) over = int'(dut.r_win_cnt);           // what the RTE left to make up
                    if (!dut.r_win_ok) te = -1;
                    else if (te < 0) te = cyc;
                end
                if (boundary) begin
                    bcount++;
                    if (trace) $display("  [%0d] boundary %0d pc=%08h next=%08h sr=%04h", cyc, bcount,
                                        dut.w_pc, dut.w_next_fetch_pc, dut.w_sr);
                    // An odd next PC (a branch, RTS, RTE target) is an address error the
                    // core takes at the following boundary; MAME's test includes it, so
                    // run on to that one. (A trace exception is not part of the test.)
                    if ((t0 >= 0) && !dut.w_next_pc_odd) begin   // the test's boundary
                        // STOP prefetches nothing more, so m_au stays at the next address.
                        got_pc = dut.w_next_fetch_pc + (dut.w_stop_enter ? 32'd0 : 32'd4);
                        break;
                    end
                    if (!pre_on) t0 = cyc;                   // the RTE's
                end
                // (A cycle that starts at the boundary is the next instruction's.)
                if (dut.u_bus_arbiter.u_bus_cycle.r_state == dut.u_bus_arbiter.u_bus_cycle.S0) tb = cyc + 7;
            end
            @(posedge clk);
            for (int i = 0; i < 8; i++) snap_d[i] = dut.w_reg_d[i];
            for (int i = 0; i < 7; i++) snap_a[i] = dut.w_reg_a[i];
            snap_usp = dut.w_reg_usp; snap_ssp = dut.w_reg_ssp; snap_sr = dut.w_sr;
            foreach (mem[k]) snap_mem[k] = mem[k];
            // Its time runs to where the governor lets the next instruction go (a state
            // short of 2 x clocks after the commit), or to the end of its own last bus cycle
            // if that is later. The boundary can come before that cycle's S7, and the window
            // stands three states ahead of the bus: S7 at commit + 2 x clocks + 2 is on time.
            // STOP has no next instruction, and is not timed.
            if (!dut.r_win_ok) te = -1;                   // (MUL and DIV: their time was not known yet)
            // The two words at the next address are read in this instruction's time, even when
            // the boundary comes first (JSR's second word); the words after them are not, and
            // nor is a second read of either, by a branch back to it.
            seen = 2'b00;
            foreach (blog[i]) if (!blog[i].wr && (blog[i].fc[1:0] == 2'b10)) begin
                if (blog[i].adr == got_pc[23:0] - 24'd4) seen[0] = 1'b1;
                if (blog[i].adr == got_pc[23:0] - 24'd2) seen[1] = 1'b1;
            end
            for (int i = 1; (i < 1200) && ((te < 0) || (i < 32)); i++) begin
                if ((te < 0) && dut.r_win_ok) te = cyc + i;
                if ((dut.u_bus_arbiter.u_bus_cycle.r_state == dut.u_bus_arbiter.u_bus_cycle.S2) && rd_wr_n &&
                    (fc[1:0] == 2'b10)) begin
                    if (!seen[0] && (badr == got_pc[23:0] - 24'd4)) begin seen[0] = 1'b1; tb = cyc + i + 5; end
                    if (!seen[1] && (badr == got_pc[23:0] - 24'd2)) begin seen[1] = 1'b1; tb = cyc + i + 5; end
                end
                @(posedge clk);
            end
            if (tb - 3 > te) te = tb - 3;
            if (cyc - 1 > te) te = cyc - 1;               // (a boundary later still counts too)
            if (dut.r_stopped) tc = -1;
            n_run++;
            bad = (cyc >= 40000);
            if (bad) n_timeout++;

            // Compare
            for (int i = 0; i < 8; i++) if (snap_d[i] !== fr[i]) bad = 1;
            for (int i = 0; i < 7; i++) if (snap_a[i] !== fr[8+i]) bad = 1;
            if (snap_usp !== fr[15] || snap_ssp !== fr[16]) bad = 1;
            if (snap_sr !== fr[17][15:0]) bad = 1;
            if (got_pc[23:0] !== fr[18][23:0]) bad = 1;
            rc = $fscanf(fd, " M %h", n);
            for (int i = 0; i < n; i++) begin
                rc = $fscanf(fd, " %h %h", a, b);
                if (snap8(a) !== 8'(b)) begin
                    bad = 1;
                    if (n_fail < show) $display("    RAM %06h = %02h, expected %02h", a, snap8(a), b);
                end
            end
            rc = $fscanf(fd, " L %h", clocks);

            // Bus cycles, in order. A TAS is one entry in the vectors and a read and a write
            // here; its data isn't compared.
            begin
                int kind, efc, eadr, edat, euds, elds;
                bit bus_bad;
                bus_t g, x;
                bus_bad = 0;
                rc = $fscanf(fd, " B %h", n);
                for (int i = 0; i < n; i++) begin
                    rc = $fscanf(fd, " %h %h %h %h %h %h", kind, efc, eadr, edat, euds, elds);
                    bexp.push_back('{kind == 1, 3'(efc), euds[0], elds[0], 24'(eadr) & 24'hFFFFFE, 16'(edat)});
                    if (kind == 3) bexp.push_back('{1'b1, 3'(efc), euds[0], elds[0], 24'(eadr) & 24'hFFFFFE, 16'hxxxx});
                end
                for (int i = 0; (i < 400) && (blog.size() < bexp.size() + 2); i++) @(posedge clk);
                for (int i = 0; i < bexp.size(); i++) begin
                    if (i + 2 >= blog.size()) bus_bad = 1;
                    else begin
                        g = blog[i+2]; x = bexp[i];
                        if ({g.wr, g.fc, g.uds, g.lds, g.adr} !== {x.wr, x.fc, x.uds, x.lds, x.adr}) bus_bad = 1;
                        if (x.wr && !$isunknown(x.dat) &&
                            ((x.uds && g.dat[15:8] !== x.dat[15:8]) || (x.lds && g.dat[7:0] !== x.dat[7:0]))) bus_bad = 1;
                    end
                end
                if (!bus_bad) n_bus++;
                else if (show_bus > 0) begin
                    show_bus--;
                    $display("BUS %s", name);
                    for (int i = 0; i < bexp.size() || i + 2 < blog.size(); i++) begin
                        $write("    ");
                        if (i < bexp.size()) $write("%s %0d %06h %04h %b%b", bexp[i].wr ? "w" : "r", bexp[i].fc, bexp[i].adr,
                                                    bexp[i].dat, bexp[i].uds, bexp[i].lds);
                        else $write("                  ");
                        if (i + 2 < blog.size()) $write("   |   %s %0d %06h %04h %b%b", blog[i+2].wr ? "w" : "r", blog[i+2].fc,
                                                        blog[i+2].adr, blog[i+2].dat, blog[i+2].uds, blog[i+2].lds);
                        $display("");
                    end
                end
            end

            // Address-error tests end in the address-error handler (vector 3 at $0C).
            ae = ({8'h00, fr[18][23:0]} == ({rd_init(12), rd_init(13), rd_init(14), rd_init(15)} & 32'h00FFFFFF) + 32'd4);
            if (ae) n_ae++;
            if (tc >= 0) begin
                n = (te - tc + over + 1) / 2 - clocks;
                if (ae) ae_hist[n]++; else clk_hist[n]++;
                if ((n != 0) && $test$plusargs("CLOCKS"))
                    $display("CLK %s%s measured %0d, expected %0d", name, ae ? " (address error)" : "", n + clocks, clocks);
            end
            if (bad && ae) n_fail_ae++;
            // +AEDUMP: the frame the core stacked for each address-error test (status,
            // access address, IR, SR, PC), for working out the 68000's frame rules.
            if (ae && aedump)
                $display("AE %s %0d %04h %02h%02h%02h%02h %02h%02h %02h%02h %02h%02h%02h%02h", name, bad,
                         {snap8(snap_ssp), snap8(snap_ssp+1)},
                         snap8(snap_ssp+2), snap8(snap_ssp+3), snap8(snap_ssp+4), snap8(snap_ssp+5),
                         snap8(snap_ssp+6), snap8(snap_ssp+7), snap8(snap_ssp+8), snap8(snap_ssp+9),
                         snap8(snap_ssp+10), snap8(snap_ssp+11), snap8(snap_ssp+12), snap8(snap_ssp+13));
            if (bad) begin
                n_fail++;
                if (n_fail <= show) begin
                    $display("FAIL %s%s", name, ae ? "  (address error)" : "");
                    for (int i = 0; i < 8; i++) if (snap_d[i] !== fr[i])
                        $display("    D%0d %08h, expected %08h (was %08h)", i, snap_d[i], fr[i], ir[i]);
                    for (int i = 0; i < 7; i++) if (snap_a[i] !== fr[8+i])
                        $display("    A%0d %08h, expected %08h (was %08h)", i, snap_a[i], fr[8+i], ir[8+i]);
                    if (snap_usp !== fr[15]) $display("    USP %08h, expected %08h", snap_usp, fr[15]);
                    if (snap_ssp !== fr[16]) $display("    SSP %08h, expected %08h", snap_ssp, fr[16]);
                    if (snap_sr !== fr[17][15:0]) $display("    SR %04h, expected %04h (was %04h)", snap_sr, fr[17][15:0], ir[17][15:0]);
                    if (got_pc[23:0] !== fr[18][23:0])
                        $display("    PC %06h, expected %06h (was %06h)", got_pc[23:0], fr[18][23:0], ir[18][23:0]);
                    if (cyc >= 40000) $display("    timeout: %0d boundaries", bcount);
                end
            end else n_pass++;
        end

        $display("[step_tb] %s: %0d run, %0d pass, %0d fail (%0d timeouts), %0d skipped (odd SSP); address-error tests %0d, of which %0d fail",
                 vec_path, n_run, n_pass, n_fail, n_timeout, n_skip, n_ae, n_fail_ae);
        $display("[step_tb] bus order: %0d of %0d", n_bus, n_run);
        $write("[step_tb] measured clocks - test clocks:");
        foreach (clk_hist[k]) $write(" %0d:%0d", k, clk_hist[k]);
        $write("; address errors:");
        foreach (ae_hist[k]) $write(" %0d:%0d", k, ae_hist[k]);
        $display("");
        if (n_fail != 0) $fatal(1, "[step_tb] FAIL");
        $display("[step_tb] PASS");
        $finish;
    end

endmodule
`default_nettype wire
