//------------------------------------------------------------------------------
//  Licensing:   Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital To Me
//  Author:      Kyle D. Gilsdorf
//  File:        mot_68000_golden_tb.sv
//  Module:      mot_68000_golden_tb
//  Description: Gate 17, the cases the single-instruction vectors leave out (FEAT-054):
//               divide by zero, MOVEM with an empty mask, bus errors, interrupts. Replays
//               the bus cycles MAME's microcoded 68000 made (sw/golden/golden.trc, from
//               sw/golden/golden_cases.py) against the core, in lockstep: each cycle's
//               kind, address, strobes and write data must be the recording's, and reads,
//               vectors and bus errors are answered from it, so no memory is modelled.
//               Each case starts from reset with SSP and PC at its first instruction.
//               Clocks are printed (+TIMES=1), not checked: the core places an instruction's
//               idle clocks elsewhere inside it, and the recordings have the Atari ST's bus
//               error timeout and MFP wait states in them. Gate 13 checks times.
//               An interrupt a case has pending is asserted from its start. One that
//               comes later has no recorded arrival time, only an effect: the bench tries
//               arrival times from 4 cycles before the exception's first until the core
//               follows the recording, so when IPL is sampled is NOT checked here.
//               Plusargs: +TRC=<file>, +CASE=<name> only that one, +SHOW=1 print cycles,
//               +TIMES=1 list each case's clocks and each interrupt's (core against recording).
//               Cases of kind 8 are known to differ (golden_cases.py says why): reported only.
//------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module mot_68000_golden_tb;
    logic        clk = 1'b0, rst_n = 1'b0;
    logic        as_n, rd_wr_n, uds_n, lds_n, bg_n, e, vma_n, cpu_clk, bus_oe_n, rst_out_n, halted;
    logic [23:1] adr;
    tri   [15:0] dat;
    logic [ 2:0] fc;
    tri1         halt_n;
    logic [ 2:0] ipl_n = 3'b111;
    always #5 clk = ~clk;

    typedef struct {
        byte         k;                          // r w i, R W with /BERR
        logic [23:0] a;
        logic [15:0] d, m;
        int          t;
    } cyc_t;
    cyc_t        rec [$];
    int          idx = 0;                        // the next cycle to match
    int          boot = 0;                       // reset vector words served
    int          as_states = 0, now = 0;
    int          at [$];                         // when each matched cycle came, in states
    bit          fail = 0, running = 0;
    string       why;
    bit          show = 0, times = 0;
    logic [23:0] first_pc;

    wire  [23:0] badr   = {adr, 1'b0};
    wire         strobe = !as_n && !(rd_wr_n && uds_n && lds_n);
    wire         have   = running && (boot == 4) && (idx < rec.size() || cur_valid);
    cyc_t        cur;                            // the cycle on the bus
    bit          cur_valid = 0;
    wire         w_berr = cur_valid && (cur.k == "R" || cur.k == "W");
    wire         w_auto = cur_valid && (cur.k == "i") && (cur.a[3:1] != 3'd6);
    logic [15:0] r_dat = 16'h0;
    assign dat = (!as_n && rd_wr_n) ? r_dat : 16'hzzzz;
    wire         dtack_n = !(!as_n && (as_states >= 2) && !w_berr && !w_auto);
    wire         berr_n  = !(!as_n && (as_states >= 6) && w_berr);
    wire         vpa_n   = !(!as_n && w_auto);

    mot_68000 dut (
        .i_clk      ( clk      ), .i_rst_n    ( rst_n    ), .i_ce ( 1'b1 ),
        .o_as_n     ( as_n     ), .o_rd_wr_n  ( rd_wr_n  ),
        .o_uds_n    ( uds_n    ), .o_lds_n    ( lds_n    ),
        .i_dtack_n  ( dtack_n  ), .o_adr      ( adr      ), .t_dat ( dat ),
        .o_fc       ( fc       ), .i_ipl_n    ( ipl_n    ),
        .i_berr_n   ( berr_n   ), .t_halt_n   ( halt_n   ),
        .i_br_n     ( 1'b1     ), .o_bg_n     ( bg_n     ), .i_bgack_n ( 1'b1 ),
        .o_e        ( e        ), .o_vma_n    ( vma_n    ), .i_vpa_n   ( vpa_n ),
        .o_clk      ( cpu_clk  ), .o_bus_oe_n ( bus_oe_n ), .o_rst_n   ( rst_out_n ),
        .o_halted   ( halted   )
    );

    // Interrupts: the index of each acknowledge, its level, and the arrival being tried
    int          iack [$], arr [$];
    int          kind, level, nxt;               // nxt: the next one to assert
    int          arm = -1;                       // states until it is asserted

    // What the core does on the bus against what is due
    function automatic void check(input bit iswr);
        cyc_t x;
        logic [15:0] mask;
        bit isack;
        mask  = {{8{!uds_n}}, {8{!lds_n}}};
        isack = (fc == 3'b111);
        if (idx >= rec.size()) begin fail = 1; why = "a cycle past the end"; return; end
        x = rec[idx];
        if (show) $display("   %4d %s %06h %04h %04h   core %s fc%0d %06h %04h %04h  t %0d", idx, string'(x.k), x.a, x.d, x.m,
                           isack ? "i" : iswr ? "w" : "r", fc, badr, dat, mask, now / 2);
        if (isack != (x.k == "i") || iswr != (x.k == "w" || x.k == "W")) fail = 1;
        else if (isack) begin if (adr[3:1] != x.a[3:1]) fail = 1; end
        else if (badr != x.a || mask != x.m) fail = 1;
        else if (iswr && ((dat ^ x.d) & x.m) != 0) fail = 1;
        if (fail) begin
            why = $sformatf("cycle %0d: core %s %06h %04h/%04h, recording %s %06h %04h/%04h", idx, isack ? "i" : iswr ? "w" : "r",
                            badr, dat, mask, string'(x.k), x.a, x.d, x.m);
            return;
        end
        at.push_back(now);
        idx++;
    endfunction

    bit          seen = 0;                       // this cycle has been taken
    always @(posedge clk) begin
        now++;
        if (!rst_n || !strobe) begin
            as_states <= 0;
            seen      <= 0;
            if (as_n) cur_valid <= 0;
        end else begin
            as_states <= as_states + 1;
            if (as_states == 0 && rd_wr_n && running) begin       // a read: its answer
                if (boot < 4) r_dat <= (boot == 0) ? 16'h0001 : (boot == 1) ? 16'h0000
                                     : (boot == 2) ? {8'h00, first_pc[23:16]} : first_pc[15:0];
                else if (idx < rec.size()) begin
                    r_dat <= rec[idx].d; cur <= rec[idx]; cur_valid <= 1;
                end
            end
            if (as_states == 0 && !rd_wr_n && idx < rec.size()) begin cur <= rec[idx]; cur_valid <= 1; end
            if (as_states == 2 && !seen && running && !fail) begin
                seen <= 1;
                if (boot < 4) boot++;
                else begin
                    check(!rd_wr_n);
                    if (!fail) begin
                        // an acknowledge ends its request
                        if (nxt < iack.size() && idx == iack[nxt] + 1) begin ipl_n <= 3'b111; nxt++; arm = -1; end
                        // the next interrupt's arrival, counted from 4 cycles before its first
                        if (nxt < iack.size() && arr[nxt] >= 0 && idx - 1 == ((iack[nxt] >= 5) ? iack[nxt] - 5 : 0)) arm = arr[nxt];
                    end
                end
            end
        end
        if (arm == 0) begin ipl_n <= ~rec[iack[nxt]].a[3:1]; arm = -1; end
        else if (arm > 0) arm--;
    end

    task automatic run_once;
        int idle, last;
        rst_n = 0; ipl_n = 3'b111; running = 0; arm = -1;
        repeat (6) @(posedge clk);
        #1;
        idx = 0; boot = 0; fail = 0; why = ""; nxt = 0; at.delete(); cur_valid = 0;
        if (kind == 1) ipl_n = ~3'(level);
        running = 1; rst_n = 1;
        idle = 0; last = 0;
        while (!fail && idx < rec.size()) begin
            @(posedge clk);
            #1;
            if (idx != last) begin last = idx; idle = 0; end
            else if (++idle > 1500) begin
                fail = 1;
                why = $sformatf("cycle %0d: the core made none for 750 clocks%s, recording %s %06h", idx, halted ? " (halted)" : "",
                                string'(rec[idx].k), rec[idx].a);
            end
        end
        running = 0;
    endtask

    int          fd, rc, n, lvl;
    int          cases = 0, bad = 0, known = 0, irqs = 0, cycles = 0;
    string       tag, name, only, path, ks, slow;
    initial begin
        path = "sw/golden/golden.trc"; only = "";
        void'($value$plusargs("TRC=%s", path));
        void'($value$plusargs("CASE=%s", only));
        show  = $test$plusargs("SHOW");
        times = $test$plusargs("TIMES");
        fd = $fopen(path, "r");
        if (fd == 0) $fatal(1, "[golden_tb] cannot open %s", path);
        rc = $fgets(tag, fd);
        forever begin
            cyc_t x;
            rc = $fscanf(fd, " %s", tag);
            if (rc != 1 || tag != "C") break;
            rc = $fscanf(fd, " %s %h %h %h", name, kind, level, n);
            rec.delete(); iack.delete(); arr.delete();
            for (int i = 0; i < n; i++) begin
                rc = $fscanf(fd, " %s %h %h %h %h", ks, x.a, x.d, x.m, x.t);
                x.k = ks[0];
                rec.push_back(x);
                if (x.k == "i") begin
                    arr.push_back((kind == 1 && iack.size() == 0) ? -1 : 0);
                    iack.push_back(i);
                end
            end
            if (only != "" && only != name) continue;
            first_pc = rec[0].a;
            cases++;
            forever begin : TRY
                int j;
                run_once();
                if (!fail) break;
                // the interrupt due next may have come too early or too late
                j = 0;
                while (j < iack.size() && iack[j] < idx - 1) j++;
                if (j >= iack.size() || arr[j] < 0 || arr[j] >= 500) break;
                arr[j] += (arr[j] < 64) ? 2 : 16;
                for (int i = j + 1; i < iack.size(); i++) arr[i] = 0;
            end
            if (fail && kind[3]) begin
                known++;
                $display("known to differ: %s: %s", name, why);
                continue;
            end
            if (fail) begin
                bad++;
                $display("FAIL %s: %s", name, why);
                continue;
            end
            irqs   += iack.size();
            cycles += rec.size();
            // Clocks, from the end of the code that loads the registers to END: summed over the
            // case, since the core places an instruction's idle clocks differently inside it.
            begin
                int dm, dc, from;
                dm = 0; dc = 0; from = 0;
                for (int i = 0; (i < rec.size()) && (i < 48); i++)
                    if (rec[i].a[23:16] == 8'hFC && rec[i].a < first_pc) from = i;
                for (int i = from + 1; i < rec.size(); i++) begin
                    if (rec[i].k == "R" || rec[i].k == "W" || rec[i-1].k == "R" || rec[i-1].k == "W") continue;
                    if (rec[i-1].a[23:8] == 16'hFFFA || rec[i].a[23:8] == 16'hFFFA) continue;
                    if ((rec[i].k == "i" && rec[i].a[3:1] != 6) || (rec[i-1].k == "i" && rec[i-1].a[3:1] != 6)) continue;
                    dm += rec[i].t - rec[i-1].t;
                    dc += at[i] - at[i-1];
                end
                if (times) for (int j = 0; j < iack.size(); j++) if (rec[iack[j]].a[3:1] == 6 && iack[j] + 6 < rec.size() && iack[j] > 2) begin
                    int q; q = iack[j];
                    $display("INT %s #%0d lead core %0d rec %0d; to vector core %0d rec %0d; to 2nd word core %0d rec %0d", name, j,
                             (at[q-1]-at[q-2]), 2*(rec[q-1].t-rec[q-2].t), at[q+4]-at[q-1], 2*(rec[q+4].t-rec[q-1].t), at[q+6]-at[q+4], 2*(rec[q+6].t-rec[q+4].t));
                end
                if (times) $display("TIME %s core %0d.%0d recording %0d diff %0d states", name, dc / 2, 5 * (dc % 2), dm, dc - 2 * dm);
            end
        end
        $display("[golden_tb] %0d cases, %0d follow the recording, %0d known to differ (%0d cycles, %0d interrupts)",
                 cases, cases - bad - known, known, cycles, irqs);
        if (cases == 0 || bad != 0) $fatal(1, "[golden_tb] FAIL");
        $display("[golden_tb] PASS");
        $finish;
    end
endmodule
`default_nettype wire
