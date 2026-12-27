//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_scu_timer_tb.sv
//  Module:      ss_scu_timer_tb
//  Description:
//      Self-checking testbench for the SCU's timers 0 and 1 (hdl/ss_scu.sv, Saturn Gate 4
//      step 2, doc/SS_GATE4.md) against the VDP2's own display timing (hdl/ss_vdp2.sv):
//      the SCU's blanking inputs are the VDP2's pulses, the dot clock is every fourth
//      system clock, and the system clock enable comes every clock or, with +GAP=1, on
//      random clocks.
//
//      A model kept here follows the manual's words (2.2, 3.4) in its own terms: timer 0
//      is the number of H-blank-ins since the last V-blank-out; timer 1, once loaded at
//      an H-blank-in that finds it idle, ends 4 x T1S system clocks later (T1S = 0: 512),
//      and fires if TENB is set and, with T1MD = 1, timer 0 equals T0C. Each clock the
//      SCU's two events must be what the model expects.
//
//      Named checks, each over two frames for each setting, in the 320 and the 352 mode:
//        timer_t0    timer 0's events (T0C 0, 1, 2, 100, 224, 225, 263; 264 and 1023
//                    never fire): each on the clock the model gives, one a frame
//        timer_t1    timer 1's events (T1S 1, 5, 200, H'1AA, H'1C6, 0 = 512, 300 with
//                    T1MD 0 and 1)
//        timer_off   with TENB = 0 neither fires
//        timer_ist   the events set IST bits 3 and 4, and with IMS open raise levels C
//                    and B
//      Failures accumulate; a nonzero count ends with $fatal.
//  Date:        2026-12-17
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ss_scu_timer_tb;
`include "ss_defs.svh"

    logic clk = 1'b0, rst_n = 1'b0;
    always #5 clk = ~clk;

    // The system clock enable (every clock, or random with +GAP=1) and the dot clock
    // (every fourth system clock)
    int   gap = 0;
    logic ce = 1'b0, ce_dot = 1'b0;
    logic [1:0] dotdiv = '0;
    always @(posedge clk) begin
        logic c;
        c = (gap == 0) ? 1'b1 : ($urandom_range(0, 2) != 0);
        ce     <= c;
        ce_dot <= c && (dotdiv == 2'd3);
        if (c) dotdiv <= dotdiv + 2'd1;
    end

    // SCU register port
    logic        req = 1'b0, we = 1'b0, ready;
    logic [24:0] ofs = '0;
    logic [31:0] wdat = '0, rdat;
    // VDP2 register port
    logic        vreq = 1'b0, vready;
    logic [18:0] vofs = '0;
    logic [31:0] vwdat = '0, vrdat;

    logic vbi, vbo, hbi;
    logic [3:0] irl;

    /* verilator lint_off PINCONNECTEMPTY */
    ss_vdp2 u_vdp2 (
        .i_clk(clk), .i_ce_dot(ce_dot), .i_rst_n(rst_n),
        .i_b_req(vreq), .i_b_sel(2'd2), .i_b_ofs(vofs), .i_b_we(1'b1), .i_b_be(4'b1111),
        .i_b_wdat(vwdat), .o_b_ready(vready), .o_b_rdat(vrdat),
        .o_spr_load(), .o_spr_turn(), .o_spr_beg(), .o_spr_stp(), .o_spr_line(), .o_spr_half(), .o_spr_x(), .o_spr_fine(), .i_spr_dat(16'd0), .i_spr_b8(1'b0),
        .o_vblank_in(vbi), .o_vblank_out(vbo), .o_hblank_in(hbi), .o_vblank(), .o_hres352(),
        .o_pix_ce(), .o_r(), .o_g(), .o_b(), .o_hs(), .o_vs(), .o_de());

    ss_scu dut (
        .i_clk(clk), .i_ce(ce), .i_rst_n(rst_n),
        .i_cpu_req(req), .i_cpu_rgn(SS_RGN_SCU), .i_cpu_ofs(ofs), .i_cpu_we(we),
        .i_cpu_be(4'b1111), .i_cpu_wdat(wdat), .o_cpu_ready(ready), .o_cpu_rdat(rdat),
        .o_dma_req(), .o_dma_adr(), .o_dma_we(), .o_dma_be(), .o_dma_wdat(),
        .i_dma_ready(1'b0), .i_dma_rdat(32'd0),
        .o_a_req(), .o_a_rgn(), .o_a_ofs(), .o_a_we(), .o_a_be(), .o_a_wdat(),
        .i_a_ready(1'b0), .i_a_rdat(32'd0),
        .o_b_req(), .o_b_rgn(), .o_b_ofs(), .o_b_we(), .o_b_be(), .o_b_wdat(),
        .i_b_ready(1'b0), .i_b_rdat(32'd0),
        .i_vblank_in(vbi), .i_vblank_out(vbo), .i_hblank_in(hbi), .i_vdp1_end(1'b0),
        .i_scsp_irq(1'b0), .i_smpc_irq(1'b0), .i_pad_irq(1'b0), .i_abus_irq(1'b0),
        .i_abus_ivec(16'd0),
        .o_irl(irl), .i_iack(1'b0), .i_iack_lvl(4'd0), .o_ivec_ready(), .o_ivec());
    /* verilator lint_on PINCONNECTEMPTY */

    int errors = 0;
    task automatic fail(input string s);
        errors++;
        if (errors <= 30) $display("FAIL %s at %0t", s, $time);
    endtask

    task automatic cyc(input logic [24:0] a, input logic w, input logic [31:0] d,
                       output logic [31:0] q);
        @(posedge clk);
        req <= 1'b1; ofs <= a; we <= w; wdat <= d;
        @(posedge clk);
        while (!ready) @(posedge clk);
        q = rdat;
        req <= 1'b0; we <= 1'b0;
        @(posedge clk);
    endtask
    task automatic wr(input logic [24:0] a, input logic [31:0] d);
        logic [31:0] q; cyc(a, 1'b1, d, q);
    endtask
    task automatic rd(input logic [24:0] a, output logic [31:0] q);
        cyc(a, 1'b0, '0, q);
    endtask
    task automatic vdp2_tvmd(input logic [15:0] v);   // TVMD, the high half of word 0
        @(posedge clk);
        vreq <= 1'b1; vofs <= '0; vwdat <= {v, 16'h0000};
        @(posedge clk);
        while (!vready) @(posedge clk);
        vreq <= 1'b0;
        @(posedge clk);
    endtask

    //-----------------------------------------------------------------------------------
    // The model, run on the same inputs as the SCU
    //-----------------------------------------------------------------------------------
    logic [9:0]  t0c = '0;
    logic [8:0]  t1s = '0;
    logic        t1md = 1'b0, tenb = 1'b0;
    bit          on = 0;                    // compare (off while a setting changes)
    int          m_t0 = 0;
    bit          m_run = 0;
    int          m_rem = 0;
    bit          e_t0 = 0, e_t1 = 0;        // expected on the next clock
    int          n_t0 = 0, n_t1 = 0;
    always @(posedge clk) if (rst_n) begin
        // compare what the SCU set at the last edge with what the model expected then
        if (on) begin
            if (dut.r_t0_ev !== e_t0) fail($sformatf("timer_t0: SCU %0d, model %0d (T0C %0d, line %0d)",
                                                     dut.r_t0_ev, e_t0, t0c, m_t0));
            if (dut.r_t1_ev !== e_t1) fail($sformatf("timer_t1: SCU %0d, model %0d (T1S %0d T1MD %0d, line %0d)",
                                                     dut.r_t1_ev, e_t1, t1s, t1md, m_t0));
            if (dut.r_t0_ev) n_t0++;
            if (dut.r_t1_ev) n_t1++;
        end
        e_t0 = 0; e_t1 = 0;
        if (vbo) begin
            m_t0 = 0;
            e_t0 = tenb && (t0c == 0);
        end else if (hbi) begin
            m_t0 = (m_t0 + 1) % 1024;
            e_t0 = tenb && (m_t0 == int'(t0c));
        end
        if (hbi && !m_run) begin
            m_run = 1;
            m_rem = 4 * ((t1s == 0) ? 512 : int'(t1s));
        end else if (m_run && ce) begin
            m_rem--;
            if (m_rem == 0) begin
                m_run = 0;
                e_t1 = tenb && (!t1md || m_t0 == int'(t0c));
            end
        end
    end

    // Run two frames with a setting; returns the event counts
    task automatic run(input logic [9:0] c0, input logic [8:0] s1, input logic md, input logic en,
                       output int c_t0, output int c_t1);
        on = 0;                                  // the SCU sees each write a few
        wr(25'h90, {22'd0, c0}); wr(25'h94, {23'd0, s1}); wr(25'h98, {23'd0, md, 7'd0, en});
        t0c = c0; t1s = s1; t1md = md; tenb = en;   // clocks before the model: compare
        repeat (2) begin @(posedge clk); while (!vbo) @(posedge clk); end  // a frame on
        on = 1;
        n_t0 = 0; n_t1 = 0;
        repeat (2) begin @(posedge clk); while (!vbo) @(posedge clk); end
        c_t0 = n_t0; c_t1 = n_t1;
    endtask

    initial begin
        int c0, c1;
        logic [31:0] q;
        logic [9:0] t0cs [9] = '{10'd0, 10'd1, 10'd2, 10'd100, 10'd224, 10'd225, 10'd263, 10'd264, 10'd1023};
        logic [8:0] t1ss [7] = '{9'd1, 9'd5, 9'd200, 9'h1AA, 9'h1C6, 9'd0, 9'd300};
        void'($value$plusargs("GAP=%d", gap));
        repeat (4) @(posedge clk);
        rst_n <= 1'b1;
        repeat (4) @(posedge clk);

        for (int mode = 0; mode < 2; mode++) begin
            vdp2_tvmd(mode ? 16'h0001 : 16'h0000);      // HRESO: 320 or 352
            // timer_t0: one event a frame up to line 263, none past it
            foreach (t0cs[i]) begin
                run(t0cs[i], 9'd1, 1'b1, 1'b1, c0, c1);
                if (c0 != ((t0cs[i] <= 263) ? 2 : 0))
                    fail($sformatf("timer_t0: T0C %0d gave %0d events in two frames", t0cs[i], c0));
            end
            // timer_t1: T1MD 0 and 1
            foreach (t1ss[i]) for (int md = 0; md < 2; md++) begin
                run(10'd100, t1ss[i], 1'(md), 1'b1, c0, c1);
                if (c1 == 0) fail($sformatf("timer_t1: T1S %0d T1MD %0d never fired", t1ss[i], md));
                if (md == 1 && t1ss[i] <= 9'h1AA && t1ss[i] != 0 && c1 != 2)
                    fail($sformatf("timer_t1: T1S %0d T1MD 1 gave %0d events, expected 2", t1ss[i], c1));
                if (md == 0 && t1ss[i] != 0 && t1ss[i] <= 9'd200 && c1 != 2 * 263)
                    fail($sformatf("timer_t1: T1S %0d T1MD 0 gave %0d events, expected 526", t1ss[i], c1));
            end
            // timer_off
            run(10'd5, 9'd5, 1'b0, 1'b0, c0, c1);
            if (c0 != 0 || c1 != 0) fail($sformatf("timer_off: %0d and %0d events with TENB 0", c0, c1));
            $display("check timer: %s mode done", mode ? "352" : "320");
        end

        // timer_ist: IST bits 3 and 4, and the levels with IMS open
        wr(25'hA4, 32'h0);
        run(10'd10, 9'd20, 1'b1, 1'b1, c0, c1);
        rd(25'hA4, q);
        if (q[4:3] !== 2'b11) fail($sformatf("timer_ist: IST %08x", q));
        wr(25'hA4, 32'h0);
        wr(25'hA0, 32'h0000_BFE7);                // timer 0 and 1 open
        @(posedge clk); while (!dut.r_t0_ev) @(posedge clk);
        repeat (2) @(posedge clk);
        if (irl !== 4'hC) fail($sformatf("timer_ist: o_irl %h after timer 0, expected c", irl));
        @(posedge clk); while (!dut.r_t1_ev) @(posedge clk);
        repeat (2) @(posedge clk);
        if (irl !== 4'hC) fail($sformatf("timer_ist: o_irl %h with both pending, expected c", irl));
        wr(25'hA0, 32'h0000_BFEF);                // timer 0 masked: timer 1's level
        repeat (2) @(posedge clk);
        if (irl !== 4'hB) fail($sformatf("timer_ist: o_irl %h, expected b", irl));

        $display("check timer: done");
        if (errors != 0) $fatal(1, "ss_scu_timer_tb: %0d failures", errors);
        $display("ss_scu_timer_tb: PASS");
        $finish;
    end
endmodule
`default_nettype wire
