//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_scu_dma_tb.sv
//  Module:      ss_scu_dma_tb
//  Description:
//      Self-checking testbench for the SCU's DMA in direct mode (hdl/ss_scu.sv, Saturn
//      Gate 4 step 3, doc/SS_GATE4.md). The SCU runs alone; its C-bus master port is
//      answered here as ss_cbus answers it (random latency, ready held until an i_ce
//      clock takes it), by byte memories: WRAM-H, the A-bus (CS0, and a FIFO at the CD
//      block's data port H'581_8000 that gives a new longword on every read) and the
//      B-bus (sound RAM, VDP1 and VDP2 VRAM). A byte never written reads a value made
//      from its address. i_ce comes on random clocks.
//
//      For each transfer a model kept here works out, byte by byte from the manual's
//      rules (2.1, 3.2), what the memories must hold afterwards, the final DxR and DxW
//      (with DxRUP / DxWUP) and which interrupt ends it; the memories are then compared
//      in full.
//
//      Named checks:
//        dma_random  +XFERS (default 400) random transfers: a random level, WRAM-H, the
//                    A-bus (read only) and the B-bus (VDP2 written only) at random byte
//                    offsets, never a bus to itself (to WRAM-H any DxWA: the SCU adds
//                    4), 1 to 700 bytes (sometimes DxC = 0: 4 KB at levels 1 and 2), every write add
//                    value to the B-bus, the FIFO with DxRA = 0; started by DxGO or by
//                    a V-blank-in. Memory, DxR/DxW and the level's end bit after each
//        dma_ill     WRAM-L, the SCU's registers, the BIOS, backup RAM, a write to the
//                    A-bus, a read from the VDP2, and each bus to itself (WRAM-H to
//                    WRAM-H too) move nothing
//                    and raise DMA illegal (bit 12)
//        dma_prio    three levels started by one V-blank-in end in the order 2, 1, 0
//        dma_dsta    DSTA shows the running level (DxMV) and a waiting one (DxWT)
//        dma_prot    a running level's registers keep their values when written
//        dma_dstp    DSTP stops a transfer: no end interrupt, DSTA clears
//        dma_big     one 1 MB transfer at level 0 (D0C = 0), WRAM-H to VDP1 VRAM
//      Failures accumulate; a nonzero count ends with $fatal.
//  Date:        2026-12-17
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ss_scu_dma_tb;
`include "ss_defs.svh"

    logic clk = 1'b0, rst_n = 1'b0;
    always #5 clk = ~clk;

    logic ce = 1'b0;
    always @(posedge clk) ce <= ($urandom_range(0, 2) != 0);

    // CPU port
    logic        req = 1'b0, we = 1'b0, ready;
    logic [24:0] ofs = '0;
    logic [3:0]  be = 4'b1111;
    logic [31:0] wdat = '0, rdat;
    logic        vbi = 1'b0;
    logic [3:0]  irl;
    // DMA port
    logic        d_req, d_we, d_ready = 1'b0;
    logic [26:0] d_adr;
    logic [3:0]  d_be;
    logic [31:0] d_wdat, d_rdat = '0;
    logic        d_burst, d_busy;
    int          n_wide = 0;                    // longwords written to the B-bus

    /* verilator lint_off PINCONNECTEMPTY */
    ss_scu dut (
        .i_clk(clk), .i_ce(ce), .i_rst_n(rst_n),
        .i_cpu_req(req), .i_cpu_rgn(SS_RGN_SCU), .i_cpu_ofs(ofs), .i_cpu_we(we),
        .i_cpu_be(be), .i_cpu_wdat(wdat), .o_cpu_ready(ready), .o_cpu_rdat(rdat),
        .o_dma_req(d_req), .o_dma_adr(d_adr), .o_dma_we(d_we), .o_dma_be(d_be),
        .o_dma_wdat(d_wdat), .o_dma_burst(d_burst), .o_dma_busy(d_busy), .i_dma_ready(d_ready), .i_dma_rdat(d_rdat),
        .o_a_req(), .o_a_rgn(), .o_a_ofs(), .o_a_we(), .o_a_be(), .o_a_wdat(),
        .i_a_ready(1'b0), .i_a_rdat(32'd0),
        .o_b_req(), .o_b_rgn(), .o_b_ofs(), .o_b_we(), .o_b_be(), .o_b_wdat(),
        .i_b_ready(1'b0), .i_b_rdat(32'd0),
        .i_vblank_in(vbi), .i_vblank_out(1'b0), .i_hblank_in(1'b0), .i_vdp1_end(1'b0),
        .i_scsp_irq(1'b0), .i_smpc_irq(1'b0), .i_pad_irq(1'b0), .i_abus_irq(1'b0),
        .i_abus_ivec(16'd0),
        .o_irl(irl), .i_iack(1'b0), .i_iack_lvl(4'd0), .o_ivec_ready(), .o_ivec());
    /* verilator lint_on PINCONNECTEMPTY */

    int errors = 0;
    task automatic fail(input string s);
        errors++;
        if (errors <= 30) $display("FAIL %s at %0t", s, $time);
    endtask

    //-----------------------------------------------------------------------------------
    // The memories behind the DMA port
    //-----------------------------------------------------------------------------------
    localparam int FIFO = 32'h581_8000;
    byte unsigned mem [int];                    // what the DMA wrote
    byte unsigned exp_mem [int];                // what the model says it wrote
    int unsigned  fifo_n = 0;                   // FIFO longwords given so far
    int           n_rd = 0, n_wr = 0;
    function automatic byte unsigned f_init(input int a);
        int unsigned h = a * 32'h9E37_79B1;
        return byte'(h >> 24);
    endfunction
    function automatic byte unsigned rd_byte(input int a);
        return mem.exists(a) ? mem[a] : f_init(a);
    endfunction
    function automatic logic [31:0] fifo_word(input int unsigned n);
        return 32'hF1F0_0000 ^ (n * 32'h0101_0103);
    endfunction

    // A cycle: random latency, then ready held until an i_ce clock takes it
    always @(posedge clk) begin
        if (d_req && !d_ready) begin
            repeat ($urandom_range(0, 4)) @(posedge clk);
            if (d_we) begin
                n_wr++;
                if (d_be == 4'hF && is_bbus(int'(d_adr))) n_wide++;
                for (int k = 0; k < 4; k++)
                    if (d_be[3 - k]) mem[int'(d_adr) + k] = d_wdat[8*(3 - k) +: 8];
            end else begin
                n_rd++;
                if (int'(d_adr) == FIFO) begin
                    d_rdat <= fifo_word(fifo_n); fifo_n++;
                end else
                    d_rdat <= {rd_byte(int'(d_adr)), rd_byte(int'(d_adr) + 1),
                               rd_byte(int'(d_adr) + 2), rd_byte(int'(d_adr) + 3)};
            end
            d_ready <= 1'b1;
            @(posedge clk);
            while (!ce) @(posedge clk);
            d_ready <= 1'b0;
            @(posedge clk);
        end
    end
    // A cycle must be aligned and must not reach a bus the transfer may not use
    always @(posedge clk)
        if (d_req && d_adr[1:0] != 2'b00) fail($sformatf("dma: unaligned cycle at %07x", d_adr));
    always @(posedge clk)
        if (d_req && (!d_busy || (d_burst && d_we))) fail($sformatf("dma: busy %b, burst %b in a cycle, write %b", d_busy, d_burst, d_we));

    //-----------------------------------------------------------------------------------
    // The CPU's register cycles
    //-----------------------------------------------------------------------------------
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
    task automatic pulse_vbi();
        @(posedge clk); vbi <= 1'b1; @(posedge clk); vbi <= 1'b0;
    endtask

    //-----------------------------------------------------------------------------------
    // The model of one direct transfer: the bytes read, where they land, the final
    // addresses
    //-----------------------------------------------------------------------------------
    function automatic bit is_bbus(input int a);
        return a >= 32'h5A0_0000 && a < 32'h5FC_0000;
    endfunction
    task automatic model(input int src, input int dst, input int n, input bit ra,
                         input int add, output int src_end, output int dst_end);
        byte unsigned s [$];
        int u, base, off, o, w;
        // the bytes read: from src's offset in the first longword, then whole longwords
        o = src & 3; w = src & ~3;
        while (s.size() < n) begin
            logic [31:0] v;
            if (w == FIFO) begin v = fifo_word(fifo_n + 0); end
            else v = {rd_byte(w), rd_byte(w + 1), rd_byte(w + 2), rd_byte(w + 3)};
            if (w == FIFO) fifo_n++;            // the model takes the FIFO's words first;
            for (int k = o; k < 4 && s.size() < n; k++) s.push_back(v[8*(3 - k) +: 8]);
            o = 0;
            if (ra) w += 4;
        end
        src_end = w;
        // where they land: units of 4 bytes (2 on the B-bus), each unit's start moved by
        // the add value
        u = is_bbus(dst) ? 2 : 4;
        base = dst & ~(u - 1); off = dst - base;
        foreach (s[i]) begin
            exp_mem[base + off] = s[i];
            off++;
            if (off == u || i == s.size() - 1) begin base += add; off = 0; end
        end
        dst_end = base;
    endtask

    // Start a transfer and wait for its end; check everything
    int n_xfer = 0;
    task automatic xfer(input int l, input int src, input int dst, input int n, input bit ra,
                        input int wa, input bit rup, input bit wup, input bit by_vbi);
        int src_end, dst_end, add, cnt, t;
        int unsigned f0;
        logic [31:0] q;
        logic [24:0] b;
        b = 25'(32 * l);
        add = (dst >= 32'h600_0000) ? 4 : (wa == 0) ? 0 : (1 << wa);
        f0 = fifo_n;
        foreach (mem[a]) exp_mem[a] = mem[a];
        model(src, dst, n, ra, add, src_end, dst_end);
        fifo_n = f0;                            // the DUT's reads take the same words
        cnt = (l == 0) ? (n % 32'h10_0000) : (n % 4096);
        wr(b + 25'h00, src); wr(b + 25'h04, dst); wr(b + 25'h08, cnt);
        wr(b + 25'h0C, {23'd0, ra, 5'd0, 3'(wa)});
        wr(b + 25'h14, {7'd0, 1'b0, 7'd0, rup, 7'd0, wup, 5'd0, by_vbi ? 3'd0 : 3'd7});
        wr(25'hA4, 32'h0);
        if (by_vbi) begin wr(b + 25'h10, 32'h100); pulse_vbi(); end
        else wr(b + 25'h10, 32'h101);
        t = 0;
        do begin rd(25'hA4, q); t++; end while (q[11 - l] == 1'b0 && q[12] == 1'b0 && t < 2000 + 2 * n);
        if (q[11 - l] !== 1'b1) fail($sformatf("dma_random: transfer %0d (level %0d) did not end, IST %08x",
                                               n_xfer, l, q));
        if (q[12]) fail($sformatf("dma_random: transfer %0d raised DMA illegal", n_xfer));
        wr(b + 25'h10, 32'h0);                  // DxEN off
        // memory
        foreach (exp_mem[a])
            if (rd_byte(a) !== exp_mem[a])
                fail($sformatf("dma_random: transfer %0d (L%0d %07x->%07x n %0d ra %0d add %0d): byte %07x %02x, expected %02x",
                               n_xfer, l, src, dst, n, ra, add, a, rd_byte(a), exp_mem[a]));
        foreach (mem[a])
            if (!exp_mem.exists(a) || mem[a] !== exp_mem[a])
                fail($sformatf("dma_random: transfer %0d: byte %07x written, not expected", n_xfer, a));
        // final addresses
        rd(b + 25'h00, q);
        if (q !== (rup ? 32'(src_end) & 32'h07FF_FFFF : 32'(src)))
            fail($sformatf("dma_random: transfer %0d: D%0dR %07x, expected %07x", n_xfer, l, q,
                           rup ? src_end : src));
        rd(b + 25'h04, q);
        if (q !== (wup ? 32'(dst_end) & 32'h07FF_FFFF : 32'(dst)))
            fail($sformatf("dma_random: transfer %0d: D%0dW %07x, expected %07x", n_xfer, l, q,
                           wup ? dst_end : dst));
        exp_mem.delete();
        n_xfer++;
    endtask

    // An indirect start (step 4): a table of k entries at tbl in WRAM-H, each a random
    // legal transfer in its own 32 KB window (so no entry reads what another wrote);
    // bad >= 0 makes that entry illegal: the ones before it move, the rest do not, and
    // no end interrupt
    int n_ind = 0;
    task automatic xfer_ind(input int l, input int k, input int bad, input bit ra, input int wa,
                            input bit rup, input bit wup);
        int tbl, src_end, dst_end, t, last;
        int srcs [$], dsts [$], ns [$];
        int unsigned f0;
        logic [31:0] q;
        logic [24:0] b;
        b = 25'(32 * l);
        tbl = 32'h60F_0000 + 4 * $urandom_range(0, 32'h3FF);
        last = (bad >= 0) ? bad : k - 1;
        f0 = fifo_n;
        foreach (mem[a]) exp_mem[a] = mem[a];
        for (int e = 0; e < k; e++) begin
            int rs, rdst, src, dst, n, add, cnt, w;
            case ($urandom_range(0, 3))
                0: begin rs = 0; rdst = $urandom_range(2, 4); end
                1: begin rs = 1; rdst = 0; end
                2: begin rs = 1; rdst = $urandom_range(2, 4); end
                default: begin rs = $urandom_range(2, 3); rdst = 0; end
            endcase
            pick(rs, src); pick(rdst, dst);
            src = (src & ~32'h1_FFFF) + 32'h8000 * e + (src & 32'h1FFF);
            dst = (dst & ~32'h1_FFFF) + 32'h8000 * e + 32'h4000 + (dst & 32'h1FFF);
            if (rs == 1 && !ra) src = FIFO;
            if (e == bad) begin src = 32'h600_0000 + 32'h8000 * e; dst = 32'h604_0000; end
            n = $urandom_range(1, 300);
            if (rdst >= 2 && (wa == 0 || wa > 3)) n = (n > 64) ? 64 : n;  // stay in the window
            add = (dst >= 32'h600_0000) ? 4 : (wa == 0) ? 0 : (1 << wa);
            if (e < last || (e == last && bad < 0)) model(src, dst, n, ra, add, src_end, dst_end);
            cnt = (l == 0) ? n : (n % 4096);
            for (int j = 0; j < 12; j++) begin  // count, write address, read address
                logic [31:0] v;
                v = (j < 4) ? 32'(cnt) : (j < 8) ? 32'(dst) : (32'(src) | ((e == k - 1) ? 32'h8000_0000 : 0));
                w = tbl + 12 * e + j;
                mem[w] = v[8*(3 - (j % 4)) +: 8]; exp_mem[w] = mem[w];
            end
        end
        fifo_n = f0;
        wr(b + 25'h00, 32'h200_0040); wr(b + 25'h04, tbl); wr(b + 25'h08, 32'd5);
        wr(b + 25'h0C, {23'd0, ra, 5'd0, 3'(wa)});
        wr(b + 25'h14, {7'd0, 1'b1, 7'd0, rup, 7'd0, wup, 5'd0, 3'd7});
        wr(25'hA4, 32'h0);
        wr(b + 25'h10, 32'h101);
        t = 0;
        do begin rd(25'hA4, q); t++; end while (q[11 - l] == 1'b0 && q[12] == 1'b0 && t < 20000);
        if (bad < 0 && q[11 - l] !== 1'b1)
            fail($sformatf("dma_ind: start %0d (level %0d, %0d entries) did not end, IST %08x", n_ind, l, k, q));
        if (bad >= 0) begin
            repeat (40) @(posedge clk);
            rd(25'hA4, q);
            if (q[12] !== 1'b1 || q[11 - l] !== 1'b0)
                fail($sformatf("dma_ind: start %0d, entry %0d illegal: IST %08x", n_ind, bad, q));
        end else if (q[12]) fail($sformatf("dma_ind: start %0d raised DMA illegal", n_ind));
        rd(25'h7C, q); if (q !== 32'h0) fail($sformatf("dma_ind: start %0d: DSTA %08x after", n_ind, q));
        wr(b + 25'h10, 32'h0);
        foreach (exp_mem[a])
            if (rd_byte(a) !== exp_mem[a])
                fail($sformatf("dma_ind: start %0d (L%0d, %0d entries, bad %0d, ra %0d wa %0d): byte %07x %02x, expected %02x",
                               n_ind, l, k, bad, ra, wa, a, rd_byte(a), exp_mem[a]));
        foreach (mem[a])
            if (!exp_mem.exists(a) || mem[a] !== exp_mem[a])
                fail($sformatf("dma_ind: start %0d: byte %07x written, not expected", n_ind, a));
        // DxR kept; DxW past the last entry with DxWUP (decision H)
        rd(b + 25'h00, q);
        if (q !== 32'h200_0040) fail($sformatf("dma_ind: start %0d: D%0dR %07x changed", n_ind, l, q));
        rd(b + 25'h04, q);
        if (bad < 0 && q !== (wup ? 32'(tbl + 12 * k) : 32'(tbl)))
            fail($sformatf("dma_ind: start %0d: D%0dW %07x, expected %07x", n_ind, l, q,
                           wup ? tbl + 12 * k : tbl));
        exp_mem.delete();
        mem.delete();
        n_ind++;
    endtask

    // An address in a region: base, size
    task automatic pick(input int r, output int a);
        case (r)
            0: a = 32'h600_0000 + $urandom_range(0, 32'h1_FFFF);     // WRAM-H
            1: a = 32'h200_0000 + $urandom_range(0, 32'h1_FFFF);     // A-bus CS0
            2: a = 32'h5A0_0000 + $urandom_range(0, 32'h1_FFFF);     // sound RAM
            3: a = 32'h5C0_0000 + $urandom_range(0, 32'h1_FFFF);     // VDP1 VRAM
            default: a = 32'h5E0_0000 + $urandom_range(0, 32'h1_FFFF);  // VDP2 VRAM
        endcase
    endtask

    initial begin
        logic [31:0] q;
        int xfers = 400;
        void'($value$plusargs("XFERS=%d", xfers));
        repeat (4) @(posedge clk);
        rst_n <= 1'b1;
        repeat (4) @(posedge clk);

        // dma_random
        for (int i = 0; i < xfers; i++) begin
            int l, rs, rdst, src, dst, n, wa;
            bit ra, fifo;
            l = $urandom_range(0, 2);
            // legal pairs: C->B, A->C, A->B, B->C
            case ($urandom_range(0, 6))
                0: begin rs = 0; rdst = $urandom_range(2, 4); end
                1: begin rs = 0; rdst = $urandom_range(2, 4); end
                2: begin rs = 1; rdst = 0; end
                3: begin rs = 1; rdst = $urandom_range(2, 4); end
                4: begin rs = $urandom_range(2, 3); rdst = 0; end
                5: begin rs = 0; rdst = $urandom_range(2, 4); end
                default: begin rs = 1; rdst = 0; end
            endcase
            pick(rs, src); pick(rdst, dst);
            fifo = (rs == 1) && ($urandom_range(0, 3) == 0);
            if (fifo) src = FIFO;
            ra = !fifo;
            n = ($urandom_range(0, 9) == 0) ? ((l == 0) ? 4096 : 0) : $urandom_range(1, 700);
            if (n == 0) n = 4096;
            // any add value: to WRAM-H the SCU adds 4 whatever DxWA says
            wa = (rdst >= 2) ? (($urandom_range(0, 3) == 0) ? $urandom_range(0, 7) : 1)
                             : $urandom_range(0, 7);
            if (rdst >= 2 && wa == 0) n = (n > 64) ? 64 : n;   // all to one unit: keep short
            xfer(l, src, dst, n, ra, wa, 1'($urandom), 1'($urandom), $urandom_range(0, 4) == 0);
        end
        $display("check dma_random: %0d transfers, %0d reads, %0d writes", n_xfer, n_rd, n_wr);

        // dma_ind: indirect starts of 1-5 entries, some with an illegal entry
        for (int i = 0; i < xfers / 4; i++) begin
            int k, wa;
            bit ra;
            k = $urandom_range(1, 5);
            ra = ($urandom_range(0, 3) != 0);
            wa = ($urandom_range(0, 3) == 0) ? $urandom_range(0, 7) : 1;
            xfer_ind($urandom_range(0, 2), k, ($urandom_range(0, 7) == 0) ? $urandom_range(0, k - 1) : -1,
                     ra, wa, 1'($urandom), 1'($urandom));
        end
        $display("check dma_ind: %0d indirect starts", n_ind);

        // dma_ill: nothing moves, bit 12, no end bit
        begin
            int srcs [9] = '{32'h020_0000, 32'h5FE_0000, 32'h600_0000, 32'h200_0000, 32'h5C0_0000,
                             32'h600_0000, 32'h000_1000, 32'h018_0000, 32'h5E0_0000};
            int dsts [9] = '{32'h600_0000, 32'h600_0000, 32'h200_0000, 32'h200_1000, 32'h5E0_0000,
                             32'h604_0000, 32'h600_0000, 32'h5C0_0000, 32'h600_0000};
            foreach (srcs[k]) begin
                int w0;
                w0 = n_wr;
                wr(25'h00, srcs[k]); wr(25'h04, dsts[k]); wr(25'h08, 32'd16);
                wr(25'h0C, 32'h102); wr(25'h14, 32'h7); wr(25'hA4, 32'h0);
                wr(25'h10, 32'h101);
                repeat (40) @(posedge clk);
                rd(25'hA4, q);
                if (q[12] !== 1'b1 || q[11] !== 1'b0)
                    fail($sformatf("dma_ill: %07x->%07x IST %08x", srcs[k], dsts[k], q));
                if (n_wr != w0) fail($sformatf("dma_ill: %07x->%07x wrote", srcs[k], dsts[k]));
                wr(25'h10, 32'h0);
            end
        end
        $display("check dma_ill: done");

        // dma_prio and dma_dsta: three levels on one V-blank-in
        begin
            int order [$];
            for (int l = 0; l < 3; l++) begin
                logic [24:0] b;
                b = 25'(32 * l);
                wr(b + 25'h00, 32'h600_0000 + 32'h1000 * l); wr(b + 25'h04, 32'h5C0_0000 + 32'h1000 * l);
                wr(b + 25'h08, 32'd400); wr(b + 25'h0C, 32'h102); wr(b + 25'h14, 32'h0);
                wr(b + 25'h10, 32'h100);
            end
            wr(25'hA4, 32'h0);
            pulse_vbi();
            repeat (3) @(posedge clk iff ce);   // the engine takes a start on an i_ce clock
            rd(25'h7C, q);                      // level 2 runs, 1 and 0 wait
            if (q[12] !== 1'b1 || q[9] !== 1'b1 || q[5] !== 1'b1)
                fail($sformatf("dma_dsta: DSTA %08x, expected D2MV, D1WT, D0WT", q));
            fork
                begin
                    int t;
                    t = 0;
                    while (order.size() < 3 && t < 400000) begin
                        @(posedge clk); t++;
                        for (int l = 2; l >= 0; l--) if (dut.r_end_ev[l]) order.push_back(l);
                    end
                end
            join
            if (order.size() != 3 || order[0] != 2 || order[1] != 1 || order[2] != 0)
                fail($sformatf("dma_prio: end order %p, expected 2 1 0", order));
            rd(25'h7C, q);
            if (q !== 32'h0) fail($sformatf("dma_dsta: DSTA %08x after all ended", q));
            for (int l = 0; l < 3; l++) wr(25'(32 * l) + 25'h10, 32'h0);
            mem.delete();
        end
        $display("check dma_prio: done");

        // dma_prot and dma_dstp: a long transfer, its registers written, then stopped
        wr(25'h00, 32'h600_0000); wr(25'h04, 32'h5C0_0000); wr(25'h08, 32'h4_0000);
        wr(25'h0C, 32'h101); wr(25'h14, 32'h7); wr(25'hA4, 32'h0);
        wr(25'h10, 32'h101);
        repeat (200) @(posedge clk);
        wr(25'h08, 32'h10); wr(25'h04, 32'h600_0000);
        rd(25'h04, q); if (q !== 32'h5C0_0000) fail($sformatf("dma_prot: D0W %07x changed", q));
        rd(25'h08, q); if (q !== 32'h4_0000) fail($sformatf("dma_prot: D0C %05x changed", q));
        rd(25'h7C, q); if (q[4] !== 1'b1) fail($sformatf("dma_dstp: DSTA %08x, D0MV not set", q));
        wr(25'h60, 32'h1);                      // DSTP
        repeat (20) @(posedge clk);
        rd(25'h7C, q); if (q !== 32'h0) fail($sformatf("dma_dstp: DSTA %08x after the stop", q));
        if (d_req) fail("dma_dstp: a cycle still out");
        repeat (2000) @(posedge clk);
        rd(25'hA4, q); if (q[11] !== 1'b0) fail("dma_dstp: an end interrupt after the stop");
        wr(25'h10, 32'h0);
        $display("check dma_prot, dma_dstp: done");

        // dma_big: level 0, D0C = 0 (1 MB)
        mem.delete();
        xfer(0, 32'h600_0000, 32'h5C0_0000, 32'h10_0000, 1'b1, 1, 1'b1, 1'b1, 1'b0);
        $display("check dma_big: done");

        $display("check dma: done (%0d reads, %0d writes)", n_rd, n_wr);
        if (errors != 0) $fatal(1, "ss_scu_dma_tb: %0d failures", errors);
        $display("ss_scu_dma_tb: PASS");
        $finish;
    end
endmodule
`default_nettype wire
