//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ss_scu_tb.sv
//  Module:      ss_scu_tb
//  Description:
//      Self-checking testbench for the SCU's interrupt controller (hdl/ss_scu.sv,
//      Saturn Gate 3 step 5, doc/SS_GATE3.md decision N), its registers driven as
//      ss_cbus does (the request held until ready, then dropped) and its vector fetch
//      as the master SH-2 makes it (i_iack held until o_ivec_ready, then dropped). The
//      expected levels and vectors are written out here from the SCU manual's table,
//      not taken from the DUT.
//
//      Named checks:
//        scu_reset   after reset IMS H'BFFF, IST 0, o_irl 0
//        scu_ist     a source's pulse sets its IST bit even while masked; o_irl stays 0
//        scu_unmask  a request pending while masked raises o_irl once IMS lets it
//                    through, at the source's level
//        scu_prio    with several pending, o_irl is the highest level, and each vector
//                    fetch answers that level's source (H'40 + bit), highest first
//        scu_vec     o_ivec_ready holds until i_iack drops; the answered request ends
//                    (o_irl falls to the next) but its IST bit stays
//        scu_istw    an IST write ANDs: writing 0 clears the bit and its request
//        scu_none    the sources Gate 4 adds (timers, DSP, DMA, A-bus) raise nothing
//      Failures accumulate; a nonzero count ends with $fatal.
//  Date:        2026-12-16
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ss_scu_tb;
`include "ss_defs.svh"

    logic clk = 1'b0, rst_n = 1'b0;
    always #5 clk = ~clk;

    logic        req = 1'b0, we = 1'b0, ready;
    logic [24:0] ofs = '0;
    logic [3:0]  be = '0;
    logic [31:0] wdat = '0, rdat;
    logic        vbi = 0, vbo = 0, hbi = 0, v1e = 0, snd = 0, smpc = 0, pad = 0, abus = 0;
    logic [3:0]  irl, iack_lvl = '0;
    logic        iack = 1'b0, ivec_ready;
    logic [7:0]  ivec;

    /* verilator lint_off PINCONNECTEMPTY */
    ss_scu dut (
        .i_clk(clk), .i_ce(1'b1), .i_rst_n(rst_n),
        .i_cpu_req(req), .i_cpu_rgn(SS_RGN_SCU), .i_cpu_ofs(ofs), .i_cpu_we(we),
        .i_cpu_be(be), .i_cpu_wdat(wdat), .o_cpu_ready(ready), .o_cpu_rdat(rdat),
        .o_dma_req(), .o_dma_adr(), .o_dma_we(), .o_dma_be(), .o_dma_wdat(),
        .i_dma_ready(1'b0), .i_dma_rdat(32'd0),
        .o_a_req(), .o_a_rgn(), .o_a_ofs(), .o_a_we(), .o_a_be(), .o_a_wdat(),
        .i_a_ready(1'b0), .i_a_rdat(32'd0),
        .o_b_req(), .o_b_rgn(), .o_b_ofs(), .o_b_we(), .o_b_be(), .o_b_wdat(),
        .i_b_ready(1'b0), .i_b_rdat(32'd0),
        .i_vblank_in(vbi), .i_vblank_out(vbo), .i_hblank_in(hbi), .i_vdp1_end(v1e),
        .i_scsp_irq(snd), .i_smpc_irq(smpc), .i_pad_irq(pad), .i_abus_irq(abus),
        .o_irl(irl), .i_iack(iack), .i_iack_lvl(iack_lvl), .o_ivec_ready(ivec_ready),
        .o_ivec(ivec));
    /* verilator lint_on PINCONNECTEMPTY */

    int errors = 0;
    task automatic fail(input string s);
        errors++;
        if (errors <= 20) $display("FAIL %s at %0t", s, $time);
    endtask

    localparam logic [24:0] IMS = 25'hA0, IST = 25'hA4;

    task automatic cyc(input logic [24:0] a, input logic w, input logic [31:0] d,
                       output logic [31:0] q);
        @(posedge clk);
        req <= 1'b1; ofs <= a; we <= w; be <= 4'b1111; wdat <= d;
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

    // One clock's pulse on a source
    task automatic pulse(input int b);
        @(posedge clk);
        case (b)
            0: vbi <= 1;  1: vbo <= 1;  2: hbi <= 1;  6: snd <= 1;
            7: smpc <= 1; 8: pad <= 1;  13: v1e <= 1;
            default: ;
        endcase
        @(posedge clk);
        {vbi, vbo, hbi, snd, smpc, pad, v1e} <= '0;
        repeat (2) @(posedge clk);
    endtask

    // The master's vector fetch at a level: returns the vector
    task automatic fetch(input logic [3:0] lvl, output logic [7:0] v);
        int t = 0;
        @(posedge clk);
        iack <= 1'b1; iack_lvl <= lvl;
        @(posedge clk);
        while (!ivec_ready && t < 20) begin @(posedge clk); t++; end
        if (!ivec_ready) fail("scu_vec: no vector");
        v = ivec;
        repeat (3) begin                        // held while iack is
            @(posedge clk);
            if (!ivec_ready || ivec != v) fail("scu_vec: the answer did not hold");
        end
        iack <= 1'b0;
        @(posedge clk);
        @(posedge clk);
        if (ivec_ready) fail("scu_vec: ready after iack dropped");
    endtask

    function automatic logic [3:0] lvl_of(input int b);   // SCU manual's table
        case (b)
            0: return 4'hF; 1: return 4'hE; 2: return 4'hD; 6: return 4'h9;
            7: return 4'h8; 8: return 4'h8; 13: return 4'h2;
            default: return 4'h0;
        endcase
    endfunction

    initial begin
        logic [31:0] q;
        logic [7:0]  v;
        int src [7] = '{0, 1, 2, 6, 7, 8, 13};
        repeat (4) @(posedge clk);
        rst_n <= 1'b1;
        repeat (2) @(posedge clk);

        // scu_reset
        rd(IMS, q); if (q[15:0] !== 16'hBFFF) fail($sformatf("scu_reset: IMS %04x", q[15:0]));
        rd(IST, q); if (q[15:0] !== 16'h0000) fail($sformatf("scu_reset: IST %04x", q[15:0]));
        if (irl !== 4'h0) fail("scu_reset: o_irl");

        // scu_ist: each source while masked
        foreach (src[i]) pulse(src[i]);
        rd(IST, q);
        if (q[15:0] !== 16'h21C7) fail($sformatf("scu_ist: IST %04x, expected 21c7", q[15:0]));
        if (irl !== 4'h0) fail("scu_ist: o_irl while masked");

        // scu_unmask, scu_prio, scu_vec: unmask all; highest first
        wr(IMS, 32'h0000_0000);
        repeat (2) @(posedge clk);
        if (irl !== 4'hF) fail($sformatf("scu_unmask: o_irl %h, expected f", irl));
        // the order of service: 0 (F), 1 (E), 2 (D), 6 (9), 7 (8), 8 (8), 13 (2)
        foreach (src[i]) begin
            if (irl !== lvl_of(src[i]))
                fail($sformatf("scu_prio: o_irl %h before bit %0d, expected %h", irl, src[i],
                               lvl_of(src[i])));
            fetch(irl, v);
            if (v !== 8'h40 + 8'(src[i]))
                fail($sformatf("scu_prio: vector %02x, expected %02x", v, 8'h40 + 8'(src[i])));
            repeat (2) @(posedge clk);
        end
        if (irl !== 4'h0) fail("scu_vec: o_irl after every request was answered");
        rd(IST, q);
        if (q[15:0] !== 16'h21C7) fail($sformatf("scu_vec: IST %04x kept, expected 21c7", q[15:0]));

        // scu_istw: AND; and a cleared bit's request ends
        wr(IST, 32'hFFFF_FFFE);
        rd(IST, q);
        if (q[15:0] !== 16'h21C6) fail($sformatf("scu_istw: IST %04x, expected 21c6", q[15:0]));
        wr(IST, 32'h0);
        rd(IST, q);
        if (q[15:0] !== 16'h0) fail("scu_istw: IST not cleared");
        wr(IMS, 32'h0000_BFFF);                 // mask, pulse V-blank out, clear, unmask
        pulse(1);
        wr(IST, 32'h0);
        wr(IMS, 32'h0);
        repeat (2) @(posedge clk);
        if (irl !== 4'h0) fail("scu_istw: a cleared bit's request stayed");
        // pending while unmasked: V-blank in and SMPC; V-blank in first
        pulse(7); pulse(0);
        if (irl !== 4'hF) fail("scu_prio: V-blank in over SMPC");
        fetch(4'hF, v);
        if (v !== 8'h40) fail("scu_prio: the first vector");
        if (irl !== 4'h8) fail("scu_prio: then the SMPC's level");
        fetch(4'h8, v);
        if (v !== 8'h47) fail("scu_prio: the SMPC's vector");

        // scu_none: the A-bus line raises nothing yet
        abus <= 1'b1;
        repeat (4) @(posedge clk);
        if (irl !== 4'h0) fail("scu_none: the A-bus line");
        rd(IST, q);
        if (q[31:16] !== 16'h0) fail("scu_none: IST's external bits");
        abus <= 1'b0;

        $display("check scu: done");
        if (errors != 0) $fatal(1, "ss_scu_tb: %0d failures", errors);
        $display("ss_scu_tb: PASS");
        $finish;
    end
endmodule
`default_nettype wire
