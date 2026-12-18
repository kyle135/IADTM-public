//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_scu_tb.sv
//  Module:      ss_scu_tb
//  Description:
//      Self-checking testbench for the SCU's registers and interrupt controller
//      (hdl/ss_scu.sv, Saturn Gate 4 step 1, doc/SS_GATE4.md), its registers driven as
//      ss_cbus does (the request held until ready, then dropped) and its vector fetch
//      as the master SH-2 makes it (i_iack held until o_ivec_ready, then dropped). The
//      register fields, levels and vectors are written out here from the SCU manual
//      (figures 3.1-3.32, table 2.1), not taken from the DUT.
//
//      Named checks:
//        scu_reset   after reset every register's value (DxAD H'101, DxMD H'7, IMS
//                    H'BFFF, AREF H'10, the rest 0) and o_irl 0
//        scu_regs    every register written with random data and byte enables reads
//                    back its fields (unused bits 0; DxGO reads 0); unused addresses
//                    read 0; VER is 4 and stays
//        scu_dsp_ports the DSP's ports at H'80-H'8C (ss_scu_dsp, Gate 4 step 6): a
//                    word written through PDA/PDD reads back, PDA counting on; PPAF's
//                    LE sets the program address, which a PPD write counts on
//        scu_ist     a source's pulse sets its IST bit even while masked; o_irl stays 0
//        scu_unmask  a request pending while masked raises o_irl once IMS lets it
//                    through, at the source's level
//        scu_prio    with several pending, o_irl is the highest level, and each vector
//                    fetch answers that level's source (H'40 + bit), lowest bit first
//        scu_vec     o_ivec_ready holds until i_iack drops; the answered request ends
//                    (o_irl falls to the next) but its IST bit stays
//        scu_istw    an IST write ANDs: writing 0 clears the bit and its request
//        scu_abus    an A-bus request is taken only while AIACK is 1, sets IST bits
//                    16-31 from its type data, and clears AIACK; levels 7, 4 and 1,
//                    vectors H'50-H'5F; IMS bit 15 masks all of them
//        scu_random  +OPS (default 4000) random pulses, A-bus requests, IMS, IST and
//                    AIACK writes and vector fetches against a model of the controller
//                    kept here: o_irl, each vector, IST and AIACK after every step
//      Failures accumulate; a nonzero count ends with $fatal.
//  Date:        2026-12-17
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
    logic [15:0] abus_ivec = '0;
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
        .i_abus_ivec(abus_ivec),
        .o_irl(irl), .i_iack(iack), .i_iack_lvl(iack_lvl), .o_ivec_ready(ivec_ready),
        .o_ivec(ivec));
    /* verilator lint_on PINCONNECTEMPTY */

    int errors = 0;
    task automatic fail(input string s);
        errors++;
        if (errors <= 30) $display("FAIL %s at %0t", s, $time);
    endtask

    localparam logic [24:0] IMS = 25'hA0, IST = 25'hA4, AIACK = 25'hA8;

    task automatic cyc(input logic [24:0] a, input logic w, input logic [31:0] d,
                       input logic [3:0] b, output logic [31:0] q);
        @(posedge clk);
        req <= 1'b1; ofs <= a; we <= w; be <= b; wdat <= d;
        @(posedge clk);
        while (!ready) @(posedge clk);
        q = rdat;
        req <= 1'b0; we <= 1'b0;
        @(posedge clk);
    endtask
    task automatic wr(input logic [24:0] a, input logic [31:0] d);
        logic [31:0] q; cyc(a, 1'b1, d, 4'b1111, q);
    endtask
    task automatic rd(input logic [24:0] a, output logic [31:0] q);
        cyc(a, 1'b0, '0, 4'b1111, q);
    endtask

    task automatic reset_dut();
        @(posedge clk); rst_n <= 1'b0;
        repeat (3) @(posedge clk); rst_n <= 1'b1;
        repeat (2) @(posedge clk);
    endtask

    //-----------------------------------------------------------------------------------
    // The register map (manual figures 3.1-3.32): offset, the bits that read back, the
    // value after reset
    //-----------------------------------------------------------------------------------
    typedef struct { logic [7:0] off; logic [31:0] bits; logic [31:0] rst; string name; } reg_t;
    reg_t regs [$];
    initial begin
        for (int l = 0; l < 3; l++) begin
            logic [7:0] b;
            b = 8'(32 * l);
            regs.push_back('{b + 8'h00, 32'h07FF_FFFF, 32'h0, $sformatf("D%0dR", l)});
            regs.push_back('{b + 8'h04, 32'h07FF_FFFF, 32'h0, $sformatf("D%0dW", l)});
            regs.push_back('{b + 8'h08, (l == 0) ? 32'h000F_FFFF : 32'h0000_0FFF, 32'h0,
                             $sformatf("D%0dC", l)});
            regs.push_back('{b + 8'h0C, 32'h0000_0107, 32'h101, $sformatf("D%0dAD", l)});
            regs.push_back('{b + 8'h10, 32'h0000_0100, 32'h0, $sformatf("D%0dEN", l)});
            regs.push_back('{b + 8'h14, 32'h0101_0107, 32'h7, $sformatf("D%0dMD", l)});
        end
        regs.push_back('{8'h90, 32'h0000_03FF, 32'h0, "T0C"});
        regs.push_back('{8'h94, 32'h0000_01FF, 32'h0, "T1S"});
        regs.push_back('{8'h98, 32'h0000_0101, 32'h0, "T1MD"});
        regs.push_back('{8'hA0, 32'h0000_BFFF, 32'hBFFF, "IMS"});
        regs.push_back('{8'hA8, 32'h0000_0001, 32'h0, "AIACK"});
        regs.push_back('{8'hB0, 32'h7FFD_7FFD, 32'h0, "ASR0"});
        regs.push_back('{8'hB4, 32'h700D_7FFD, 32'h0, "ASR1"});
        regs.push_back('{8'hB8, 32'h0000_001F, 32'h10, "AREF"});
        regs.push_back('{8'hC4, 32'h0000_0001, 32'h0, "RSEL"});
    end
    function automatic bit is_reg(input logic [7:0] o);
        foreach (regs[i]) if (regs[i].off == o) return 1;
        return (o == 8'hA4) || (o == 8'hC8);    // IST, VER
    endfunction

    //-----------------------------------------------------------------------------------
    // Sources and the vector fetch
    //-----------------------------------------------------------------------------------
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
    // An A-bus request held for n clocks
    task automatic abus_req(input logic [15:0] v, input int n);
        @(posedge clk);
        abus <= 1'b1; abus_ivec <= v;
        repeat (n) @(posedge clk);
        abus <= 1'b0; abus_ivec <= '0;
        repeat (2) @(posedge clk);
    endtask

    task automatic fetch(input logic [3:0] lvl, output logic [7:0] v);
        int t = 0;
        @(posedge clk);
        iack <= 1'b1; iack_lvl <= lvl;
        @(posedge clk);
        while (!ivec_ready && t < 20) begin @(posedge clk); t++; end
        if (!ivec_ready) fail("scu_vec: no vector");
        v = ivec;
        repeat (3) begin
            @(posedge clk);
            if (!ivec_ready || ivec != v) fail("scu_vec: the answer did not hold");
        end
        iack <= 1'b0;
        @(posedge clk);
        @(posedge clk);
        if (ivec_ready) fail("scu_vec: ready after iack dropped");
    endtask

    function automatic logic [3:0] lvl_of(input int b);   // the manual's table 2.1
        case (b)
            0: return 4'hF; 1: return 4'hE; 2: return 4'hD; 3: return 4'hC; 4: return 4'hB;
            5: return 4'hA; 6: return 4'h9; 7: return 4'h8; 8: return 4'h8; 9: return 4'h6;
            10: return 4'h6; 11: return 4'h5; 12: return 4'h3; 13: return 4'h2;
            default:
                if (b >= 16 && b <= 19) return 4'h7;
                else if (b >= 20 && b <= 23) return 4'h4;
                else if (b >= 24 && b <= 31) return 4'h1;
                else return 4'h0;
        endcase
    endfunction

    //-----------------------------------------------------------------------------------
    // The model for scu_random
    //-----------------------------------------------------------------------------------
    logic [31:0] m_ist = '0, m_pend = '0;
    logic [15:0] m_ims = 16'hBFFF;
    logic        m_aiack = 1'b0;
    function automatic logic [31:0] m_live();
        logic [31:0] mask = {{16{m_ims[15]}}, 2'b11, m_ims[13:0]};
        return m_pend & ~mask;
    endfunction
    function automatic logic [3:0] m_irl();
        logic [3:0] l = 0;
        logic [31:0] live = m_live();
        for (int b = 0; b < 32; b++) if (live[b] && lvl_of(b) > l) l = lvl_of(b);
        return l;
    endfunction
    function automatic int m_pick(input logic [3:0] l);
        logic [31:0] live = m_live();
        for (int b = 0; b < 32; b++) if (live[b] && lvl_of(b) == l) return b;
        return -1;
    endfunction
    task automatic m_check(input string where);
        logic [31:0] q;
        repeat (2) @(posedge clk);
        if (irl !== m_irl()) fail($sformatf("scu_random: %s: o_irl %h, model %h", where, irl, m_irl()));
        rd(IST, q);
        if (q !== m_ist) fail($sformatf("scu_random: %s: IST %08x, model %08x", where, q, m_ist));
        rd(AIACK, q);
        if (q[0] !== m_aiack) fail($sformatf("scu_random: %s: AIACK %0d, model %0d", where, q[0], m_aiack));
    endtask

    initial begin
        logic [31:0] q, exp, d;
        logic [3:0]  b4;
        logic [7:0]  v;
        int src [7] = '{0, 1, 2, 6, 7, 8, 13};
        int ops = 4000;
        void'($value$plusargs("OPS=%d", ops));
        repeat (4) @(posedge clk);
        rst_n <= 1'b1;
        repeat (2) @(posedge clk);

        // scu_reset
        foreach (regs[i]) begin
            rd(25'(regs[i].off), q);
            if (q !== regs[i].rst) fail($sformatf("scu_reset: %s %08x, expected %08x", regs[i].name, q, regs[i].rst));
        end
        rd(IST, q); if (q !== 32'h0) fail($sformatf("scu_reset: IST %08x", q));
        rd(25'hC8, q); if (q !== 32'h4) fail($sformatf("scu_reset: VER %08x", q));
        if (irl !== 4'h0) fail("scu_reset: o_irl");

        // scu_regs: every register, random data and byte enables, 40 times each
        for (int n = 0; n < 40; n++)
            foreach (regs[i]) begin
                logic [31:0] old, bem;
                rd(25'(regs[i].off), old);
                d = $urandom; b4 = 4'($urandom_range(1, 15));
                if (regs[i].off[4:0] == 5'h10) d[0] = 1'b0;   // no DxGO: no DMA here
                bem = {{8{b4[3]}}, {8{b4[2]}}, {8{b4[1]}}, {8{b4[0]}}};
                cyc(25'(regs[i].off), 1'b1, d, b4, q);
                exp = ((old & ~bem) | (d & bem)) & regs[i].bits;
                rd(25'(regs[i].off), q);
                if (q !== exp) fail($sformatf("scu_regs: %s wrote %08x be %b over %08x: %08x, expected %08x",
                                              regs[i].name, d, b4, old, q, exp));
            end
        wr(25'h10, 32'h0000_0101);              // D0EN with DxGO: GO reads 0
        rd(25'h10, q); if (q !== 32'h100) fail($sformatf("scu_regs: D0EN with GO %08x", q));
        for (int o = 0; o < 256; o += 4)
            if (!is_reg(8'(o)) && (o < 'h80 || o > 'h8C)) begin
                wr(25'(o), 32'hFFFF_FFFF);
                rd(25'(o), q);
                if (q !== 32'h0) fail($sformatf("scu_regs: unused H'%02x reads %08x", o, q));
            end
        wr(25'hC8, 32'hFFFF_FFFF);
        rd(25'hC8, q); if (q !== 32'h4) fail("scu_regs: VER changed");
        $display("check scu_regs: %0d registers, unused addresses read 0", regs.size() + 2);
        // the DSP's ports
        wr(25'h88, 32'h0000_00C5);              // PDA: RAM3, address 5
        wr(25'h8C, 32'hA5C3_0F96);
        wr(25'h8C, 32'h1234_5678);
        wr(25'h88, 32'h0000_00C5);
        rd(25'h8C, q); if (q !== 32'hA5C3_0F96) fail($sformatf("scu_dsp_ports: PDD %08x", q));
        rd(25'h8C, q); if (q !== 32'h1234_5678) fail($sformatf("scu_dsp_ports: PDD+1 %08x", q));
        wr(25'h80, 32'h0000_8010);              // PPAF: LE, program address H'10
        rd(25'h80, q); if (q !== 32'h0000_0010) fail($sformatf("scu_dsp_ports: PPAF %08x", q));
        wr(25'h84, 32'hF800_0000);              // PPD: ENDI at H'10
        rd(25'h80, q); if (q !== 32'h0000_0011) fail($sformatf("scu_dsp_ports: PPAF after PPD %08x", q));
        $display("check scu_dsp_ports: PDA/PDD, PPAF LE, PPD");
        reset_dut();

        // scu_ist: each source while masked
        foreach (src[i]) pulse(src[i]);
        rd(IST, q);
        if (q !== 32'h21C7) fail($sformatf("scu_ist: IST %08x, expected 21c7", q));
        if (irl !== 4'h0) fail("scu_ist: o_irl while masked");

        // scu_unmask, scu_prio, scu_vec
        wr(IMS, 32'h0000_0000);
        repeat (2) @(posedge clk);
        if (irl !== 4'hF) fail($sformatf("scu_unmask: o_irl %h, expected f", irl));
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
        if (q !== 32'h21C7) fail($sformatf("scu_vec: IST %08x kept, expected 21c7", q));

        // scu_istw
        wr(IST, 32'hFFFF_FFFE);
        rd(IST, q);
        if (q !== 32'h21C6) fail($sformatf("scu_istw: IST %08x, expected 21c6", q));
        wr(IST, 32'h0);
        rd(IST, q);
        if (q !== 32'h0) fail("scu_istw: IST not cleared");
        wr(IMS, 32'h0000_BFFF);
        pulse(1);
        wr(IST, 32'h0);
        wr(IMS, 32'h0);
        repeat (2) @(posedge clk);
        if (irl !== 4'h0) fail("scu_istw: a cleared bit's request stayed");
        pulse(7); pulse(0);
        if (irl !== 4'hF) fail("scu_prio: V-blank in over SMPC");
        fetch(4'hF, v);
        if (v !== 8'h40) fail("scu_prio: the first vector");
        if (irl !== 4'h8) fail("scu_prio: then the SMPC's level");
        fetch(4'h8, v);
        if (v !== 8'h47) fail("scu_prio: the SMPC's vector");
        pulse(8); pulse(7);                     // two at level 8: SMPC (bit 7) first
        fetch(4'h8, v); if (v !== 8'h47) fail("scu_prio: SMPC before the pad");
        fetch(4'h8, v); if (v !== 8'h48) fail("scu_prio: then the pad");
        wr(IST, 32'h0);

        // scu_abus
        reset_dut();
        wr(IMS, 32'h0000_3FFF);                 // the A-bus unmasked, the rest masked
        abus_req(16'h0001, 4);                  // AIACK 0: not taken
        rd(IST, q); if (q !== 32'h0) fail($sformatf("scu_abus: taken with AIACK 0: IST %08x", q));
        if (irl !== 4'h0) fail("scu_abus: o_irl with AIACK 0");
        wr(AIACK, 32'h1);
        abus_req(16'h8111, 6);                  // external 0, 4, 8, 15
        rd(IST, q); if (q !== 32'h8111_0000) fail($sformatf("scu_abus: IST %08x, expected 81110000", q));
        rd(AIACK, q); if (q !== 32'h0) fail("scu_abus: AIACK not cleared");
        if (irl !== 4'h7) fail($sformatf("scu_abus: o_irl %h, expected 7", irl));
        fetch(4'h7, v); if (v !== 8'h50) fail($sformatf("scu_abus: vector %02x, expected 50", v));
        if (irl !== 4'h4) fail("scu_abus: level 4 next");
        fetch(4'h4, v); if (v !== 8'h54) fail($sformatf("scu_abus: vector %02x, expected 54", v));
        if (irl !== 4'h1) fail("scu_abus: level 1 next");
        fetch(4'h1, v); if (v !== 8'h58) fail($sformatf("scu_abus: vector %02x, expected 58", v));
        fetch(4'h1, v); if (v !== 8'h5F) fail($sformatf("scu_abus: vector %02x, expected 5f", v));
        if (irl !== 4'h0) fail("scu_abus: o_irl after all four");
        wr(IST, 32'h0);
        wr(IMS, 32'h0000_BFFF);                 // bit 15 masks: IST still sets
        wr(AIACK, 32'h1);
        abus_req(16'h0002, 3);
        rd(IST, q); if (q !== 32'h0002_0000) fail($sformatf("scu_abus: masked IST %08x", q));
        if (irl !== 4'h0) fail("scu_abus: o_irl while IMS bit 15 masks");
        $display("check scu_abus: done");

        // scu_random
        reset_dut();
        m_ist = '0; m_pend = '0; m_ims = 16'hBFFF; m_aiack = 1'b0;
        for (int n = 0; n < ops; n++) begin
            int k, b;
            logic [15:0] t;
            logic [3:0]  l;
            k = $urandom_range(0, 99);
            if (k < 35) begin
                b = src[$urandom_range(0, 6)];
                pulse(b);
                m_ist[b] = 1'b1; m_pend[b] = 1'b1;
                m_check($sformatf("op %0d pulse %0d", n, b));
            end else if (k < 45) begin
                t = 16'($urandom) & 16'($urandom);
                abus_req(t, $urandom_range(1, 4));
                if (m_aiack) begin
                    m_ist[31:16] |= t; m_pend[31:16] |= t; m_aiack = 1'b0;
                end
                m_check($sformatf("op %0d A-bus %04x", n, t));
            end else if (k < 55) begin
                d = $urandom & {32{$urandom_range(0, 1) == 1'b1}};
                wr(IMS, d); m_ims = d[15:0] & 16'hBFFF;
                m_check($sformatf("op %0d IMS %04x", n, d[15:0]));
            end else if (k < 65) begin
                d = $urandom | $urandom;
                wr(IST, d); m_ist &= d; m_pend &= d;
                m_check($sformatf("op %0d IST %08x", n, d));
            end else if (k < 72) begin
                wr(AIACK, 32'h1); m_aiack = 1'b1;
                m_check($sformatf("op %0d AIACK", n));
            end else begin
                l = m_irl();
                if (l != 0) begin
                    b = m_pick(l);
                    fetch(irl, v);
                    if (v !== 8'(8'h40 + b))
                        fail($sformatf("scu_random: op %0d: vector %02x at level %h, model %02x",
                                       n, v, l, 8'h40 + b));
                    m_pend[b] = 1'b0;
                    m_check($sformatf("op %0d fetch", n));
                end
            end
        end
        $display("check scu_random: %0d operations", ops);

        $display("check scu: done");
        if (errors != 0) $fatal(1, "ss_scu_tb: %0d failures", errors);
        $display("ss_scu_tb: PASS");
        $finish;
    end
endmodule
`default_nettype wire
