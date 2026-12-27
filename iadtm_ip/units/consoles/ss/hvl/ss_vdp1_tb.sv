//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_vdp1_tb.sv
//  Module:      ss_vdp1_tb
//  Description:
//      Saturn Gate 6 steps 2 to 6 (doc/SS_GATE6.md): ss_vdp1 with ss_v1_axi in front of a DDR model
//      that gives no order between reads and writes (ss_axi_hp_model).
//
//        scenes    sw/tools/vdp1_scenes.py's command tables, written by the CPU and started
//                  at once: every drawing command reached, its table, the clipping and local
//                  coordinates in force, COPR, CEF and the interrupt must be vdp1_ref.py's,
//                  with other CPU traffic going on and drawing taking a random time; and its
//                  erases, every byte of the framebuffer
//                  And its drawings, the real drawing engine against the model, the whole
//                  framebuffer each (the tests before have the engine replaced by a delay)
//        directed  the registers, the frame change and erase modes of table 4.3, PTM, ENDR,
//                  restarts, EDSR/LOPR/COPR, a late erase, END on every clock around a
//                  change, and the device reset with reads on their way
//        display   the line fetch for VDP2's sprite layer (step 6): lines of each framebuffer
//                  shape read back dot by dot from both halves of the line buffer while a
//                  draw runs, a line asked for while another comes, and the time a line takes
//
//      +DIR=<dir> the scenes; +HP_RLAT=, +HP_WLAT=, +HP_JITTER= the memory.
//  Date:        2026-12-20
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps
module ss_vdp1_tb;
    logic clk = 1'b0, por_n = 1'b0, rst_n = 1'b0;
    always #5 clk = ~clk;

    logic        b_req = 1'b0, b_we = 1'b0, b_ready, change = 1'b0, vberase = 1'b0, draw_end, err;
    logic [1:0]  b_sel = '0;
    logic [18:0] b_ofs = '0;
    logic [3:0]  b_be = '0;
    logic [31:0] b_wdat = '0, b_rdat;

    logic        m_req, m_we, m_gnt, m_rvalid, m_rlast;
    logic [19:3] m_adr;
    logic [3:0]  m_len;
    logic [63:0] m_wdat, m_rdat;
    logic [7:0]  m_wstrb;

    logic [31:0] araddr, awaddr;
    logic [5:0]  arid, rid, awid, wid, bid;
    logic [3:0]  arlen, awlen;
    logic [1:0]  arsize, arburst, awsize, awburst, rresp, bresp;
    logic        arvalid, arready, rvalid, rready, rlast, awvalid, awready;
    logic        wvalid, wready, wlast, bvalid, bready;
    logic [63:0] rdata, wdata;
    logic [7:0]  wstrb;

    logic        spr_load = 1'b0, spr_half = 1'b0, spr_b8;
    logic        spr_fine = 1'b0, spr_turn = 1'b0;
    logic [1:0][19:0] spr_beg = '0;
    logic [1:0][11:0] spr_stp = '0;
    logic [8:0]  spr_line = '0;
    logic [9:0]  spr_x = '0;
    logic [15:0] spr_dat;

    ss_vdp1 dut (
        .i_clk(clk), .i_ce(1'b1), .i_rst_n(rst_n), .i_mem_rst_n(por_n),
        .i_b_req(b_req), .i_b_sel(b_sel), .i_b_ofs(b_ofs), .i_b_we(b_we), .i_b_be(b_be),
        .i_b_wdat(b_wdat), .o_b_ready(b_ready), .o_b_rdat(b_rdat),
        .o_mem_req(m_req), .o_mem_we(m_we), .o_mem_adr(m_adr), .o_mem_len(m_len),
        .o_mem_wdat(m_wdat), .o_mem_wstrb(m_wstrb), .i_mem_gnt(m_gnt),
        .i_mem_rvalid(m_rvalid), .i_mem_rlast(m_rlast), .i_mem_rdat(m_rdat),
        .i_change(change), .i_vberase(vberase),
        .i_spr_load(spr_load), .i_spr_line(spr_line), .i_spr_half(spr_half), .i_spr_x(spr_x), .i_spr_turn(spr_turn), .i_spr_beg(spr_beg), .i_spr_stp(spr_stp), .i_spr_fine(spr_fine), .o_spr_dat(spr_dat), .o_spr_b8(spr_b8),
        .o_draw_end(draw_end));

    ss_v1_axi #(.BASE(32'h0250_0000)) u_axi (
        .i_clk(clk), .i_rst_n(por_n), .o_err(err),
        .i_req(m_req), .i_we(m_we), .i_adr(m_adr), .i_len(m_len), .i_wdat(m_wdat),
        .i_wstrb(m_wstrb), .o_gnt(m_gnt), .o_rvalid(m_rvalid), .o_rlast(m_rlast),
        .o_rdat(m_rdat),
        .o_araddr(araddr), .o_arid(arid), .o_arlen(arlen), .o_arsize(arsize),
        .o_arburst(arburst), .o_arvalid(arvalid), .i_arready(arready),
        .i_rdata(rdata), .i_rid(rid), .i_rresp(rresp), .i_rlast(rlast),
        .i_rvalid(rvalid), .o_rready(rready),
        .o_awaddr(awaddr), .o_awid(awid), .o_awlen(awlen), .o_awsize(awsize),
        .o_awburst(awburst), .o_awvalid(awvalid), .i_awready(awready),
        .o_wdata(wdata), .o_wid(wid), .o_wstrb(wstrb), .o_wlast(wlast),
        .o_wvalid(wvalid), .i_wready(wready),
        .i_bid(bid), .i_bresp(bresp), .i_bvalid(bvalid), .o_bready(bready));

    ss_axi_hp_model #(.BASE(32'h0250_0000)) u_mem (
        .i_clk(clk), .i_rst_n(por_n),
        .i_araddr(araddr), .i_arid(arid), .i_arlen(arlen), .i_arsize(arsize),
        .i_arburst(arburst), .i_arvalid(arvalid), .o_arready(arready),
        .o_rdata(rdata), .o_rid(rid), .o_rresp(rresp), .o_rlast(rlast),
        .o_rvalid(rvalid), .i_rready(rready),
        .i_awaddr(awaddr), .i_awid(awid), .i_awlen(awlen), .i_awsize(awsize),
        .i_awburst(awburst), .i_awvalid(awvalid), .o_awready(awready),
        .i_wdata(wdata), .i_wid(wid), .i_wstrb(wstrb), .i_wlast(wlast),
        .i_wvalid(wvalid), .o_wready(wready),
        .o_bid(bid), .o_bresp(bresp), .o_bvalid(bvalid), .i_bready(bready));

    //-----------------------------------------------------------------------------------
    // Checks
    //-----------------------------------------------------------------------------------
    int checks = 0, errors = 0;
    string what = "";
    task automatic expect_eq(input string n, input longint got, input longint want);
        checks++;
        if (got !== want) begin
            errors++;
            if (errors <= 25) $display("FAIL %s %s: %0h, not %0h, at %0t", what, n, got, want, $time);
        end
    endtask

    // Drawing takes 0 to draw_max clocks; an abort lets go within 3
    int   draw_max = 0, draw_cnt = 0;
    logic draw_done = 1'b0;
    logic real_draw = 1'b0;                     // the drawing engine, not a delay
    always @(negedge clk) begin
        if (!dut.w_draw) begin
            draw_cnt  = (draw_max > 0) ? int'($urandom_range(0, draw_max)) : 0;
            draw_done = 1'b0;
        end else begin
            if (dut.w_abort && draw_cnt > 3) draw_cnt = 3;
            draw_done = (draw_cnt == 0);
            if (draw_cnt > 0) draw_cnt--;
        end
        if (real_draw) begin
            release dut.w_draw_done;
            release dut.w_draw_go;
        end else begin
            force dut.w_draw_go = 1'b0;
            if (draw_done) force dut.w_draw_done = 1'b1; else force dut.w_draw_done = 1'b0;
        end
    end

    // What the walk does
    typedef struct packed {
        logic [18:0]  a;
        logic [9:0]   sx; logic [8:0] sy;
        logic [9:0]   ux1; logic [8:0] uy1; logic [9:0] ux3; logic [8:0] uy3;
        logic [10:0]  lx, ly;
    } ev_t;
    ev_t  want_q [$];
    logic checking = 1'b0, was_draw = 1'b0;
    int   ends = 0, draws = 0;
    logic [19:0] last_draw_copr = '0;

    function automatic ev_t now_ev();
        return '{{dut.w_copr, 3'b000}, dut.w_sys_x, dut.w_sys_y, dut.w_usr_x1, dut.w_usr_y1,
                 dut.w_usr_x3, dut.w_usr_y3, dut.w_loc_x, dut.w_loc_y};
    endfunction
    function automatic logic [7:0] vbyte(input logic [18:0] a);
        return u_mem.mem[{1'b0, a}];
    endfunction
    always @(posedge clk) begin
        was_draw <= dut.w_draw && !dut.w_draw_done;
        if (rst_n && draw_end) ends++;
        if (rst_n && dut.w_draw && !was_draw) begin
            draws++;
            if (checking) begin
                ev_t e;
                logic [255:0] t;
                checks++;
                for (int k = 0; k < 32; k++) t[255 - 8*k -: 8] = vbyte({dut.w_copr, 3'b000} + 19'(k));
                if (want_q.size() == 0) begin
                    errors++;
                    $display("FAIL %s: a draw too many at %05x", what, {dut.w_copr, 3'b000});
                end else begin
                    e = want_q.pop_front();
                    if (now_ev() !== e || dut.w_table !== t) begin
                        errors++;
                        if (errors <= 25) $display("FAIL %s: draw %p, not %p (table %s)", what, now_ev(), e,
                                                   dut.w_table === t ? "right" : "wrong");
                    end
                end
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // The B-bus
    //-----------------------------------------------------------------------------------
    semaphore bus = new(1);
    task automatic cyc(input logic [1:0] sel, input logic [18:0] ofs, input logic we,
                       input logic [3:0] be, input logic [31:0] wd, output logic [31:0] rd);
        int n = 0;
        bus.get();
        b_req <= 1'b1; b_sel <= sel; b_ofs <= ofs; b_we <= we; b_be <= be; b_wdat <= wd;
        do begin
            @(posedge clk);
            n++;
            if (n > 200000) begin
                $display("FAIL %s: the B-bus hangs at sel %0d ofs %05x", what, sel, ofs);
                $finish;
            end
        end while (!b_ready);
        rd = b_rdat;
        b_req <= 1'b0;
        @(posedge clk);
        @(posedge clk);
        bus.put();
    endtask
    task automatic wr32(input logic [1:0] sel, input logic [18:0] ofs, input logic [31:0] d);
        logic [31:0] x;
        cyc(sel, ofs, 1'b1, 4'hF, d, x);
    endtask
    task automatic rd32(input logic [1:0] sel, input logic [18:0] ofs, output logic [31:0] d);
        cyc(sel, ofs, 1'b0, 4'hF, '0, d);
    endtask
    task automatic wreg(input logic [4:0] a, input logic [15:0] d);
        logic [31:0] x;
        cyc(2'd2, {14'd0, a[4:2], 2'b00}, 1'b1, a[1] ? 4'b0011 : 4'b1100, {2{d}}, x);
    endtask
    task automatic rreg(input logic [4:0] a, output logic [15:0] d);
        logic [31:0] x;
        cyc(2'd2, {14'd0, a[4:2], 2'b00}, 1'b0, a[1] ? 4'b0011 : 4'b1100, '0, x);
        d = a[1] ? x[15:0] : x[31:16];
    endtask
    task automatic xreg(input string n, input logic [4:0] a, input logic [15:0] want);
        logic [15:0] d;
        rreg(a, d);
        expect_eq(n, longint'(d), longint'(want));
    endtask
    localparam logic [4:0] TVMR = 5'h00, FBCR = 5'h02, PTMR = 5'h04, EWDR = 5'h06, EWLR = 5'h08,
                           EWRR = 5'h0A, ENDR = 5'h0C, EDSR = 5'h10, LOPR = 5'h12, COPR = 5'h14,
                           MODR = 5'h16;

    task automatic clocks(input int n);
        repeat (n) @(posedge clk);
    endtask
    task automatic quiet();                     // nothing left on its way
        int n = 0;
        do begin
            @(posedge clk);
            n++;
            if (n > 6000000) begin $display("FAIL %s: never quiet", what); $finish; end
        end while (dut.w_cmd_busy || dut.w_er_busy || u_axi.r_nw != 0 || u_axi.r_nr != 0);
        clocks(4);
    endtask
    task automatic p_change();
        change <= 1'b1; @(posedge clk); change <= 1'b0; @(posedge clk);
    endtask
    task automatic p_vberase();
        vberase <= 1'b1; @(posedge clk); vberase <= 1'b0; @(posedge clk);
    endtask
    task automatic field();                     // display, then V-blank, then the change
        clocks(20); p_vberase(); quiet(); p_change(); clocks(3);
    endtask
    task automatic reset_dev(input int n);
        rst_n <= 1'b0; b_req <= 1'b0;
        clocks(n);
        rst_n <= 1'b1;
        clocks(2);
    endtask

    // The framebuffers' copy in block RAM: the DDR's after every write but the bench's own,
    // which copy_fb() puts there too
    task automatic copy_fb();
        for (int w = 0; w < 65536; w++)
            for (int k = 0; k < 8; k++)
                dut.u_fbram.r_mem[w][63 - 8 * k -: 8] = u_mem.mem[{1'b1, 16'(w), 3'(k)}];
    endtask
    task automatic same_fb();
        int bad = 0;
        for (int w = 0; w < 65536; w++)
            for (int k = 0; k < 8; k++)
                if (dut.u_fbram.r_mem[w][63 - 8 * k -: 8] !== u_mem.mem[{1'b1, 16'(w), 3'(k)}]) bad++;
        expect_eq("wrong bytes in the framebuffers' copy", longint'(bad), 0);
    endtask

    // The word at the start of each framebuffer, behind the RTL's back
    function automatic logic [15:0] fbw(input logic b, input int a);
        return {u_mem.mem[{1'b1, b, 18'(a)}], u_mem.mem[{1'b1, b, 18'(a + 1)}]};
    endfunction
    task automatic fbset(input logic b, input int a, input logic [15:0] d);
        u_mem.mem[{1'b1, b, 18'(a)}] = d[15:8];
        u_mem.mem[{1'b1, b, 18'(a + 1)}] = d[7:0];
    endtask

    // The port's rule: a burst stays in its block of 128 bytes
    always @(posedge clk) if (por_n && m_req && m_gnt && 5'(m_adr[6:3]) + 5'(m_len) > 5'd15) begin
        errors++;
        if (errors <= 25) $display("FAIL %s: a burst of %0d at %05x", what, m_len + 1, {m_adr, 3'b000});
    end

    //-----------------------------------------------------------------------------------
    // CPU traffic above H'60000 of VRAM and in the framebuffer, against a shadow
    //-----------------------------------------------------------------------------------
    logic [7:0] shadow [131072];
    logic       traffic = 1'b0, fb_traffic = 1'b1;
    int         n_cpu = 0;
    logic [7:0] shadow_fb [1024];
    task automatic one_cpu();
        logic [18:0] a;
        logic [31:0] d, r;
        logic [3:0]  be;
        a  = {2'b11, 7'd0, 8'($urandom), 2'b00};        // few places, so they are met again
        d  = $urandom;
        be = 4'($urandom);
        n_cpu++;
        if (fb_traffic && $urandom_range(0, 2) == 0) begin  // a write and at once a read
            a  = {1'b0, 8'hC0, 8'($urandom), 2'b00};
            cyc(2'd1, a, 1'b1, be, d, r);
            for (int k = 0; k < 4; k++) if (be[3-k]) shadow_fb[a[9:0] + 10'(k)] = d[31 - 8*k -: 8];
            rd32(2'd1, a, r);
            for (int k = 0; k < 4; k++)
                expect_eq("CPU framebuffer read", longint'(r[31 - 8*k -: 8]),
                          longint'(shadow_fb[a[9:0] + 10'(k)]));
            return;
        end
        if ($urandom_range(0, 1) == 1) begin
            cyc(2'd0, a, 1'b1, be, d, r);
            for (int k = 0; k < 4; k++) if (be[3-k]) shadow[a[16:0] + 17'(k)] = d[31 - 8*k -: 8];
        end else begin
            cyc(2'd0, a, 1'b0, be, d, r);
            for (int k = 0; k < 4; k++)
                if (be[3-k]) expect_eq("CPU read", longint'(r[31 - 8*k -: 8]),
                                       longint'(shadow[a[16:0] + 17'(k)]));
        end
    endtask
    initial forever begin
        @(posedge clk);
        if (traffic) begin
            one_cpu();
            clocks(int'($urandom_range(0, 12)));
        end
    end

    // Something must be checked, read or written now and then
    initial begin
        longint c;
        do begin
            c = longint'(checks) + longint'(u_mem.n_reads) + longint'(u_mem.n_writes);
            clocks(2000000);
        end while (longint'(checks) + longint'(u_mem.n_reads) + longint'(u_mem.n_writes) != c);
        $display("FAIL %s: nothing happens any more", what);
        $display("  draw %0d, tex %0d with %0d reads out, plot: dot %0d, gathered %0d, read %0d; port %0d reads out",
                 dut.u_draw.r_st, dut.u_draw.u_tex.r_st, dut.u_draw.u_tex.r_out, dut.u_draw.u_plot.r_v,
                 dut.u_draw.u_plot.r_gv, dut.u_draw.u_plot.r_rd, dut.u_mem.r_n);
        $display("  AXI: %0d reads and %0d writes out, ARVALID %0d; model: %0d reads, %0d beats queued",
                 u_axi.r_nr, u_axi.r_nw, u_axi.o_arvalid, u_mem.n_rq, u_mem.rq.size());
        $finish;
    end

    //-----------------------------------------------------------------------------------
    // Scenes
    //-----------------------------------------------------------------------------------
    string dir = "";
    logic [7:0] before_fb [262144];
    logic [7:0] after_fb [262144];
    int n_walk = 0, n_erase = 0, n_scene = 0;

    task automatic load(input string f, output logic [7:0] m [262144]);
        int fd, n;
        fd = $fopen(f, "rb");
        if (fd == 0) begin $display("FAIL: cannot open %s", f); $finish; end
        n = $fread(m, fd);
        $fclose(fd);
        if (n != 262144) begin $display("FAIL: %s has %0d bytes", f, n); $finish; end
    endtask

    task automatic load_chars(input int at);    // and its first 32 bytes at the top of VRAM
        int fd, n;
        logic [7:0] m [131072];
        fd = $fopen({dir, "/chars.bin"}, "rb");
        if (fd == 0) begin $display("FAIL: no chars.bin"); $finish; end
        n = $fread(m, fd);
        $fclose(fd);
        for (int k = 0; k < n; k++)  u_mem.mem[20'(at + k)] = m[k];
        for (int k = 0; k < 32; k++) u_mem.mem[20'h7FFE0 + 20'(k)] = m[k];
    endtask

    task automatic run_walk(input ev_t last);
        int e0, n;
        logic [15:0] s;
        n_walk++;
        what     = $sformatf("walk %0d", n_walk);
        e0       = ends;
        draw_max = (n_walk % 3 == 0) ? 0 : (n_walk % 3 == 1) ? 5 : 60;
        traffic  = (n_walk % 4 != 0);
        checking = 1'b1;
        wreg(PTMR, 16'h0001);
        n = 0;
        do begin rreg(EDSR, s); n++; end while (!s[1] && n < 20000);
        expect_eq("CEF", longint'(s[1]), 1);
        xreg("COPR", COPR, last.a[18:3]);
        traffic = 1'b0;
        quiet();
        expect_eq("interrupts", longint'(ends - e0), 1);
        expect_eq("draws left", longint'(want_q.size()), 0);
        checks++;
        if (now_ev() !== last) begin
            errors++;
            if (errors <= 25) $display("FAIL %s: end %p, not %p", what, now_ev(), last);
        end
        want_q.delete();
        checking = 1'b0;
    endtask

    task automatic run_erase(input logic [15:0] tvm, d, l, r, input int n);
        logic b;
        int bad = 0;
        n_erase++;
        what = $sformatf("erase %0d (TVM %0d EWLR %04x EWRR %04x)", n, tvm, l, r);
        wreg(TVMR, tvm); wreg(FBCR, 16'h0000);
        wreg(EWDR, d); wreg(EWLR, l); wreg(EWRR, r);
        p_change();                             // takes EWxR; the other buffer is displayed
        quiet();
        b = !dut.r_dbuf;
        load($sformatf("%s/erase%0d.bin", dir, n), after_fb);
        for (int k = 0; k < 262144; k++) begin
            u_mem.mem[{1'b1, b, 18'(k)}]  = before_fb[k];
            u_mem.mem[{1'b1, !b, 18'(k)}] = ~before_fb[k];
        end
        copy_fb();
        p_vberase();
        quiet();
        for (int k = 0; k < 262144; k++) begin
            if (u_mem.mem[{1'b1, b, 18'(k)}] !== after_fb[k]) bad++;
            if (u_mem.mem[{1'b1, !b, 18'(k)}] !== ~before_fb[k]) bad++;
        end
        expect_eq("wrong bytes", longint'(bad), 0);
        same_fb();
    endtask

    task automatic run_scene(input logic [15:0] tvm, fbcr, input int n);
        logic b;
        int bad = 0, first = -1;
        n_scene++;
        what = $sformatf("drawing %0d (TVM %0d FBCR %0h)", n, tvm, fbcr);
        wreg(TVMR, tvm); wreg(FBCR, fbcr);
        p_change(); quiet();                    // EOS, DIE and DIL are taken at a change,
        wreg(FBCR, fbcr ^ 16'h001C);            // so this is for the next one
        b = dut.r_dbuf;
        load($sformatf("%s/draw%0d.bin", dir, n), after_fb);
        for (int k = 0; k < 262144; k++) begin
            u_mem.mem[{1'b1, b, 18'(k)}]  = before_fb[k];
            u_mem.mem[{1'b1, !b, 18'(k)}] = ~before_fb[k];
        end
        copy_fb();
        real_draw = 1'b1; fb_traffic = 1'b0; traffic = (n % 2 == 1);
        wreg(PTMR, 16'h0001);
        quiet();
        traffic = 1'b0; real_draw = 1'b0;
        clocks(200); quiet(); fb_traffic = 1'b1;
        for (int k = 0; k < 262144; k++) begin
            if (u_mem.mem[{1'b1, b, 18'(k)}] !== after_fb[k]) begin
                bad++;
                if (first < 0) first = k;
            end
            if (u_mem.mem[{1'b1, !b, 18'(k)}] !== ~before_fb[k]) bad++;
        end
        if (bad != 0 && $test$plusargs("DUMP")) begin     // what came out, for a look
            int fd = $fopen($sformatf("%s/got%0d.bin", dir, n), "wb");
            for (int k = 0; k < 262144; k++) $fwrite(fd, "%c", u_mem.mem[{1'b1, b, 18'(k)}]);
            $fclose(fd);
        end
        expect_eq($sformatf("wrong bytes, the first at %05x", first), longint'(bad), 0);
        same_fb();
        xreg("EDSR", EDSR, 16'h0002);
    endtask

    // A real draw broken off by a change or by ENDR stops at once and writes no more, and a
    // draw that starts in a framebuffer still being erased is on top of the erase
    task automatic t_cut();
        longint sum0, sum1;
        int w0;
        real_draw = 1'b1;
        wreg(TVMR, 16'h0000); wreg(FBCR, 16'h0000); wreg(EWLR, 16'h0000); wreg(EWRR, 16'h0000);
        wr32(2'd0, 19'h00, 32'h0009_0000); wr32(2'd0, 19'h14, {16'd319, 16'd223});
        wr32(2'd0, 19'h20, 32'h0004_0000); wr32(2'd0, 19'h24, 32'h0000_9999);
        wr32(2'd0, 19'h2C, 32'h0); wr32(2'd0, 19'h30, {16'd319, 16'd0});
        wr32(2'd0, 19'h34, {16'd319, 16'd223}); wr32(2'd0, 19'h38, {16'd0, 16'd223});
        wr32(2'd0, 19'h40, 32'h8000_0000);
        for (int k = 0; k < 24; k++) begin
            logic old;
            what = $sformatf("a draw cut off %0d", k);
            p_change(); quiet();
            old = dut.r_dbuf;
            fbset(old, 223 * 1024 + 638, 16'hBEEF);
            fbset(!old, 0, 16'hBEEF);
            wreg(PTMR, 16'h0001);
            clocks(600 + 37 * k);
            expect_eq("drawing", longint'(dut.w_draw), 1);
            if (k % 2 == 0) p_change(); else wreg(ENDR, 16'h0000);
            clocks(8);
            expect_eq("stopped", longint'(dut.w_cmd_busy), 0);
            quiet();
            w0 = u_mem.n_writes; clocks(300);
            expect_eq("no write after it", longint'(u_mem.n_writes - w0), 0);
            expect_eq("the start was drawn", longint'(fbw(old, 0)), 'h9999);
            expect_eq("the end was not", longint'(fbw(old, 223 * 1024 + 638)), 'hBEEF);
            expect_eq("nor the other framebuffer", longint'(fbw(!old, 0)), 'hBEEF);
        end
        what = "after a cut";                   // dots of a cut draw must not come later
        for (int k = 0; k < 12; k++) begin
            int left = 0;
            wr32(2'd0, 19'h24, (k % 2 == 1) ? 32'h0003_9999 : 32'h0000_9999);   // reads on the way
            wr32(2'd0, 19'h34, {16'd319, 16'd223}); wr32(2'd0, 19'h38, {16'd0, 16'd223});
            wr32(2'd0, 19'h30, {16'd319, 16'd0});
            p_change(); quiet();
            wreg(PTMR, 16'h0001); clocks(500 + 31 * k);
            p_change(); quiet();
            for (int a = 0; a < 262144; a++) u_mem.mem[{1'b1, dut.r_dbuf, 18'(a)}] = 8'h00;
            wr32(2'd0, 19'h30, 32'h0); wr32(2'd0, 19'h34, 32'h0); wr32(2'd0, 19'h38, 32'h0);
            wreg(PTMR, 16'h0001); quiet();      // one dot at (0, 0)
            for (int a = 0; a < 262144; a++) if (u_mem.mem[{1'b1, dut.r_dbuf, 18'(a)}] != 0) left++;
            expect_eq("bytes drawn", longint'(left), 2);
        end
        wr32(2'd0, 19'h24, 32'h0000_9999);
        wr32(2'd0, 19'h34, {16'd319, 16'd223}); wr32(2'd0, 19'h38, {16'd0, 16'd223});
        wr32(2'd0, 19'h30, {16'd319, 16'd0});
        // how long a whole screen takes: the console needs 2 clocks a dot
        begin
            longint t0;
            p_change(); quiet();
            wreg(PTMR, 16'h0001);
            t0 = $time;
            while (dut.w_cmd_busy) @(posedge clk);
            $display("check speed: 320 x 224 dots in %0d clocks", ($time - t0) / 10);
        end
        for (int k = 0; k < 2; k++) begin       // with colour calculation: the dots already there
            longint t0;                         // read first (3), or Gouraud shading (4)
            wr32(2'd0, 19'h24, (k == 0) ? 32'h0003_9999 : 32'h0004_9999);
            wr32(2'd0, 19'h3C, 32'h0);
            p_change(); quiet();
            wreg(PTMR, 16'h0001);
            t0 = $time;
            while (dut.w_cmd_busy) @(posedge clk);
            $display("check speed: 320 x 224 dots with colour calculation %0d in %0d clocks",
                     (k == 0) ? 3 : 4, ($time - t0) / 10);
        end
        wr32(2'd0, 19'h24, 32'h0000_9999);
        // sprites cut off with their reads on the way: nothing is left for the next command
        for (int k = 0; k < 60; k++) begin
            int left = 0;
            what = $sformatf("a sprite cut off %0d", k);
            for (int a = 0; a < 32'h1000; a++) u_mem.mem[20'h50000 + 20'(a)] = 8'h77;
            wr32(2'd0, 19'h20, 32'h0000_0000); wr32(2'd0, 19'h24, 32'h0028_5555);   // 16 bits a dot
            wr32(2'd0, 19'h28, {16'hA000, 16'h0810}); wr32(2'd0, 19'h2C, 32'h0);
            p_change(); quiet();
            wreg(PTMR, 16'h0001); clocks(20 + 5 * k);
            p_change();
            clocks(60 + 2 * (u_mem.rlat + u_mem.jitter + 64));
            expect_eq("stopped", longint'(dut.w_cmd_busy), 0);
            quiet();
            for (int a = 0; a < 4096; a++) u_mem.mem[{1'b1, dut.r_dbuf, 18'(a)}] = 8'h00;
            for (int a = 0; a < 32'h1000; a++) u_mem.mem[20'h50000 + 20'(a)] = 8'(8'h10 + k);
            wr32(2'd0, 19'h28, {16'hA000, 16'h0101});
            wreg(PTMR, 16'h0001); quiet();      // a row of 8 dots of the new data
            for (int a = 0; a < 4096; a++)
                if (u_mem.mem[{1'b1, dut.r_dbuf, 18'(a)}] != ((a < 16) ? 8'(8'h10 + k) : 8'h00)) left++;
            expect_eq("wrong bytes", longint'(left), 0);
        end
        for (int k = 0; k < 4; k++) begin       // how long sprites take, with their table
            longint t0;
            int     w, c16;
            w   = (k == 0) ? 8 : (k == 1) ? 16 : (k == 2) ? 32 : 320;
            c16 = (k == 3) ? 1 : 0;
            wr32(2'd0, 19'h24, (c16 != 0) ? 32'h00A8_5555 : 32'h0080_5550);
            wr32(2'd0, 19'h28, {16'hA000, 2'b00, 6'(w / 8), 8'((k == 3) ? 224 : w)});
            p_change(); quiet();
            wreg(PTMR, 16'h0001);
            t0 = $time;
            while (dut.w_cmd_busy) @(posedge clk);
            $display("check speed: a sprite of %0d x %0d dots, %0d bits each, in %0d clocks", w,
                     (k == 3) ? 224 : w, (c16 != 0) ? 16 : 4, ($time - t0) / 10);
        end
        wr32(2'd0, 19'h20, 32'h0004_0000); wr32(2'd0, 19'h24, 32'h0000_9999);
        what = "a draw after a late erase";
        wreg(EWRR, 16'h50DF); wreg(EWDR, 16'h4444);
        p_change(); quiet(); p_change(); quiet();
        wreg(PTMR, 16'h0002);
        p_vberase(); clocks(20); p_change(); quiet();
        expect_eq("start", longint'(fbw(dut.r_dbuf, 0)), 'h9999);
        expect_eq("end", longint'(fbw(dut.r_dbuf, 223 * 1024 + 638)), 'h9999);
        expect_eq("beside it", longint'(fbw(dut.r_dbuf, 223 * 1024 + 640)), longint'(fbw(dut.r_dbuf, 640)));
        wreg(PTMR, 16'h0000);
        real_draw = 1'b0;
        clocks(4);
    endtask

    // The framebuffer on display, a line at a time, for VDP2: each line comes whole into its
    // half of the line buffer while a draw keeps the memory busy, and the other half stays
    task automatic t_disp();
        logic b;
        int   most = 0, beside = 0;
        what = "display";
        real_draw = 1'b1;
        wreg(TVMR, 16'h0000); wreg(FBCR, 16'h0000);
        wr32(2'd0, 19'h00, 32'h0009_0000); wr32(2'd0, 19'h14, {16'd319, 16'd223});
        wr32(2'd0, 19'h20, 32'h0004_0000); wr32(2'd0, 19'h24, 32'h0003_9999);
        wr32(2'd0, 19'h2C, 32'h0); wr32(2'd0, 19'h30, {16'd319, 16'd0});
        wr32(2'd0, 19'h34, {16'd319, 16'd223}); wr32(2'd0, 19'h38, {16'd0, 16'd223});
        wr32(2'd0, 19'h40, 32'h8000_0000);
        p_change(); quiet();
        b = !dut.r_dbuf;                        // on display
        for (int k = 0; k < 262144; k++) u_mem.mem[{1'b1, b, 18'(k)}] = 8'($urandom);
        copy_fb();
        foreach (tvm_list[i]) begin
            logic [2:0] tvm = tvm_list[i];
            int stride = (tvm == 3'd3) ? 512 : 1024;
            wreg(TVMR, {13'd0, tvm});
            wreg(PTMR, 16'h0001);               // a draw into the other buffer meanwhile
            for (int n = 0; n < 12; n++) begin
                int line = (n * 37 + int'(tvm) * 11) % ((tvm == 3'd3) ? 512 : 256);
                longint t0;
                disp_load(9'(line));
                if (dut.w_cmd_busy) beside++;
                t0 = $time - 20;
                while (dut.w_disp_busy) @(posedge clk);
                if (($time - t0) / 10 > most) most = int'(($time - t0) / 10);
                if (n > 0) begin                // the line before, while this one comes
                    int prev = ((n - 1) * 37 + int'(tvm) * 11) % ((tvm == 3'd3) ? 512 : 256);
                    disp_load(9'(line + 2));
                    disp_line(b, tvm, stride, prev, "the other half");
                    while (dut.w_disp_busy) @(posedge clk);
                    disp_load(9'(line));
                    while (dut.w_disp_busy) @(posedge clk);
                end
                disp_line(b, tvm, stride, line, "its line");
            end
            for (int n = 0; n < 4; n++) begin   // a line asked for while one comes
                int la = (n * 53 + 6) % ((tvm == 3'd3) ? 512 : 224), lb = la + 1 + 2 * n;
                disp_load(9'(la));
                clocks(n * 20);
                disp_load(9'(lb));
                while (dut.w_disp_busy) @(posedge clk);
                disp_line(b, tvm, stride, la, "the first of two");
                disp_line(b, tvm, stride, lb, "the second, asked for meanwhile");
            end
            wreg(ENDR, 16'h0000); quiet();
        end
        $display("check display: a line fetched in %0d clocks at most, %0d of 36 beside a draw", most, beside);
        expect_eq("display: a line fetched within half a line (1820 clocks)", longint'(most < 1820), 1);
        expect_eq("display: fetches while the draw runs", longint'(beside), 36);
        t_turn(b, 3'd2);
        t_turn(b, 3'd3);
        wreg(TVMR, 16'h0000); wr32(2'd0, 19'h24, 32'h0000_9999);
        real_draw = 1'b0;
    endtask

    // The rotated framebuffers: lines of any direction, beside a draw. A line is named by the
    // load a line before; the next load comes while it fills
    task automatic t_turn(input logic b, input logic [2:0] tvm);
        int bad, n_in = 0;
        wreg(TVMR, {13'd0, tvm});
        wreg(PTMR, 16'h0001);
        for (int n = 0; n < 40; n++) begin
            logic [8:0] line;
            int c [2], d [2];
            line = 9'($urandom_range(0, 239));
            for (int k = 0; k < 2; k++) begin
                c[k] = $urandom_range(0, (k == 1 && tvm == 3'd2) ? 131071 : 262143);
                d[k] = int'($urandom_range(0, 1200)) - 600;
            end
            case (n)                            // unturned, a quarter turn, from outside, far steps
                0: begin c = '{0, 5 * 512}; d = '{512, 0}; end
                1: begin c = '{100 * 512, 0}; d = '{0, 512}; end
                2: begin c = '{-50 * 512, -3}; d = '{512, 1}; end
                3: begin c = '{-524288, 524287}; d = '{2047, -2048}; end
                4: begin c = '{511 * 512 + 511, 0}; d = '{1, 0}; end
                default: ;
            endcase
            disp_load(line);
            clocks(20);
            @(posedge clk);
            spr_turn <= 1'b1; spr_beg <= {20'(c[1]), 20'(c[0])}; spr_stp <= {12'(d[1]), 12'(d[0])};
            @(posedge clk); spr_turn <= 1'b0; spr_beg <= 'x; spr_stp <= 'x;
            clocks(8 + n % 16);                 // the first word needs 8 or 12 clocks
            if (n % 3 == 1) begin
                disp_load(9'(line + 1));        // the next line is named meanwhile
            end
            bad = 0;
            for (int x = 0; x < 352; x++) begin
                automatic int tx = (c[0] + x * d[0]) >>> 9, ty = (c[1] + x * d[1]) >>> 9, a;
                automatic logic [15:0] want = '0;
                a = ty * (tvm[0] ? 512 : 1024) + (tvm[0] ? tx : 2 * tx);
                if (tx >= 0 && tx < 512 && ty >= 0 && ty < (tvm[0] ? 512 : 256)) begin
                    n_in++;
                    want = tvm[0] ? {8'd0, u_mem.mem[{1'b1, b, 18'(a)}]}
                                  : {u_mem.mem[{1'b1, b, 18'(a)}], u_mem.mem[{1'b1, b, 18'(a + 1)}]};
                end
                spr_half <= line[0]; spr_x <= 10'(2 * x); spr_fine <= n[0];
                clocks(8);                      // a dot
                if (spr_dat !== want || spr_b8 !== tvm[0]) begin
                    if (bad < 6) $display("  x %0d: got %h want %h", x, spr_dat, want);
                    bad++;
                end
            end
            expect_eq($sformatf("TVM %0d, rotated line %0d: wrong dots", tvm, n), longint'(bad), 0);
        end
        $display("check rotated: TVM %0d, 40 lines, %0d of 14080 dots inside the framebuffer", tvm, n_in);
        wreg(ENDR, 16'h0000); quiet();
        what = "display";
    endtask
    task automatic disp_load(input logic [8:0] line);
        @(posedge clk); spr_load <= 1'b1; spr_line <= line;
        @(posedge clk); spr_load <= 1'b0;
        @(posedge clk);                         // o_busy from here
    endtask
    logic [2:0] tvm_list [3] = '{3'd0, 3'd1, 3'd4};
    task automatic disp_line(input logic b, input logic [2:0] tvm, input int stride, input int line,
                             input string which);
        int bad = 0;
        // in high resolution every place is asked for: two for a dot, or with TVM 1 one
        spr_fine <= line[1];
        for (int h = 0; h < 704; h += line[1] ? 1 : 2) begin
            logic [15:0] want;
            int a = line * stride, x = (line[1] && tvm == 3'd1) ? h : h / 2;
            want = tvm[0] ? {8'd0, u_mem.mem[{1'b1, b, 18'(a + x)}]}
                          : {u_mem.mem[{1'b1, b, 18'(a + 2 * x)}], u_mem.mem[{1'b1, b, 18'(a + 2 * x + 1)}]};
            @(posedge clk); spr_half <= line[0]; spr_x <= 10'(h);
            @(posedge clk); @(posedge clk); @(posedge clk);
            if (spr_dat !== want || spr_b8 !== tvm[0]) begin
                if (bad < 6) $display("  x %0d: got %h want %h", x, spr_dat, want);
                bad++;
            end
        end
        expect_eq($sformatf("TVM %0d line %0d, %s: wrong dots", tvm, line, which), longint'(bad), 0);
    endtask

    task automatic scenes();
        int fd, n;
        string op;
        longint v [9];
        ev_t e;
        load({dir, "/before.bin"}, before_fb);
        fd = $fopen({dir, "/scenes.txt"}, "r");
        if (fd == 0) begin $display("FAIL: no %s/scenes.txt", dir); $finish; end
        while ($fscanf(fd, "%s", op) == 1) begin
            n = (op == "w") ? 2 : (op == "x") ? 5 : (op == "p") ? 3 : (op == "v") ? 1 : 9;
            for (int k = 0; k < n; k++) void'($fscanf(fd, "%h", v[k]));
            e = '{19'(v[0]), 10'(v[1]), 9'(v[2]), 10'(v[3]), 9'(v[4]), 10'(v[5]), 9'(v[6]),
                  11'(v[7]), 11'(v[8])};
            if (op == "w")      wr32(2'd0, 19'(v[0]), 32'(v[1]));
            else if (op == "d") want_q.push_back(e);
            else if (op == "e") run_walk(e);
            else if (op == "v") load_chars(int'(v[0]));
            else if (op == "p") run_scene(16'(v[0]), 16'(v[1]), int'(v[2]));
            else                run_erase(16'(v[0]), 16'(v[1]), 16'(v[2]), 16'(v[3]), int'(v[4]));
        end
        $fclose(fd);
    endtask

    //-----------------------------------------------------------------------------------
    // Directed
    //-----------------------------------------------------------------------------------
    task automatic t_regs();
        logic [31:0] x;
        what = "reset";
        xreg("EDSR", EDSR, 16'h0000); xreg("LOPR", LOPR, 16'h0000);
        xreg("COPR", COPR, 16'h0000); xreg("MODR", MODR, 16'h1000);
        expect_eq("buffer drawn", longint'(dut.r_dbuf), 0);
        what = "registers";
        wreg(TVMR, 16'h000B); wreg(FBCR, 16'h001E); wreg(PTMR, 16'h0002);
        xreg("MODR", MODR, 16'h11FB);
        wreg(FBCR, 16'h0011); wreg(TVMR, 16'h0004); wreg(PTMR, 16'h0000);
        xreg("MODR", MODR, 16'h1084);
        // bytes: the other half of each stays
        wreg(EWLR, 16'h1234); wreg(EWRR, 16'h5678);
        cyc(2'd2, 19'h08, 1'b1, 4'b0100, 32'h00AB_0000, x);
        cyc(2'd2, 19'h08, 1'b1, 4'b0010, 32'h0000_CD00, x);
        expect_eq("EWLR", longint'(dut.r_ewlr), 'h12AB);
        expect_eq("EWRR", longint'(dut.r_ewrr), 'hCD78);
        wreg(TVMR, 16'h0000); wreg(FBCR, 16'h0000);
    endtask

    // END alone, or a loop without an end through the top of VRAM with a draw in it
    task automatic tab_end();
        wr32(2'd0, 19'h0, 32'h8000_0000);
    endtask
    task automatic tab_loop();
        wr32(2'd0, 19'h0, {16'h1004, 16'hFFFC});        // polygon, on to H'7FFE0
        wr32(2'd0, 19'h7FFE0, 32'h0004_0000);           // polygon, the next is H'00000
    endtask

    task automatic t_frames();
        logic b;
        int   e0, d0;
        draw_max = 0;
        // 1-cycle mode: a change each field; the displayed buffer erased with the values
        // in force at the change before
        what = "1-cycle";
        wreg(TVMR, 16'h0000); wreg(FBCR, 16'h0000);
        wreg(EWLR, 16'h0000); wreg(EWRR, 16'h02FF); wreg(EWDR, 16'h1111);
        field();
        for (int k = 0; k < 4; k++) begin
            b = dut.r_dbuf;
            wr32(2'd1, 19'h0, 32'hAAAA_0000 | 32'(k));  // to the buffer being drawn
            wreg(EWDR, 16'h2000 + 16'(k));
            clocks(4); quiet();
            expect_eq("CPU writes to the drawn buffer", longint'(fbw(b, 2)), longint'(k));
            fbset(!b, 0, 16'hBEEF);
            p_vberase(); quiet();
            expect_eq("erased with the old EWDR", longint'(fbw(!b, 0)),
                      (k == 0) ? 'h1111 : 'h2000 + k - 1);
            expect_eq("not erased", longint'(fbw(b, 0)), 'hAAAA);
            p_change(); clocks(3);
            expect_eq("changed", longint'(dut.r_dbuf), longint'(!b));
        end

        // manual: nothing without a write to FBCR, then one thing for one field
        what = "manual";
        wreg(FBCR, 16'h0002);                           // FCM 1, FCT 0: erase
        wreg(EWDR, 16'h3333);                           // not taken: no change
        b = dut.r_dbuf;
        p_change(); clocks(3);
        expect_eq("FCT 0 does not change", longint'(dut.r_dbuf), longint'(b));
        for (int k = 0; k < 3; k++) begin
            fbset(!b, 0, 16'hBEEF);
            p_vberase(); quiet();
            expect_eq("erase once", longint'(fbw(!b, 0)), (k == 0) ? 'h2003 : 'hBEEF);
            p_change(); clocks(3);
            expect_eq("no change", longint'(dut.r_dbuf), longint'(b));
        end
        wreg(FBCR, 16'h0003);                           // FCT 1: change
        for (int k = 0; k < 3; k++) begin
            fbset(!dut.r_dbuf, 0, 16'hBEEF);
            p_vberase(); quiet();
            expect_eq("no erase", longint'(fbw(!dut.r_dbuf, 0)), 'hBEEF);
            p_change(); clocks(3);
            expect_eq("change once", longint'(dut.r_dbuf), longint'(!b));
        end
        // table 4.3: erase in one field, change in the next
        wreg(FBCR, 16'h0002); field(); wreg(FBCR, 16'h0003);
        fbset(!dut.r_dbuf, 0, 16'hBEEF); b = dut.r_dbuf;
        p_vberase(); quiet();
        expect_eq("erased", longint'(fbw(!b, 0)), 'h3333);
        p_change(); clocks(3);
        expect_eq("then changed", longint'(dut.r_dbuf), longint'(!b));

        // V-blank erase: looked at one line into V-blank
        what = "V-blank erase";
        for (int k = 0; k < 2; k++) begin
            b = dut.r_dbuf;
            fbset(!b, 0, 16'hBEEF);
            if (k == 0) wreg(TVMR, 16'h0008);
            p_vberase(); quiet();
            expect_eq("erased", longint'(fbw(!b, 0)), 'h3333);
            p_change(); clocks(3);
            expect_eq("changed", longint'(dut.r_dbuf), longint'(!b));
        end
        wreg(TVMR, 16'h0000);
        fbset(!dut.r_dbuf, 0, 16'hBEEF); b = dut.r_dbuf;
        p_vberase(); quiet();
        wreg(TVMR, 16'h0008);                           // too late
        p_change(); clocks(3);
        expect_eq("VBE too late: no change", longint'(dut.r_dbuf), longint'(b));
        expect_eq("VBE too late: no erase", longint'(fbw(!b, 0)), 'hBEEF);
        wreg(TVMR, 16'h0000);
        field();

        // PTM = 10: a draw at each change, and only there
        what = "PTM 10";
        tab_end();
        wreg(FBCR, 16'h0000); wreg(PTMR, 16'h0002);
        clocks(100); e0 = ends;
        field(); quiet(); expect_eq("draw at a change", longint'(ends - e0), 1);
        xreg("EDSR", EDSR, 16'h0002);
        field(); quiet(); expect_eq("and the next", longint'(ends - e0), 2);
        xreg("EDSR", EDSR, 16'h0003);
        wreg(FBCR, 16'h0002);
        field(); quiet(); expect_eq("none without one", longint'(ends - e0), 2);
        wreg(PTMR, 16'h0000); wreg(FBCR, 16'h0000);
        field(); quiet(); expect_eq("PTM 00: none", longint'(ends - e0), 2);
        xreg("EDSR", EDSR, 16'h0001);
        field(); xreg("EDSR", EDSR, 16'h0000);

        // PTM = 01: at once, also over a draw; ENDR ends one without CEF
        what = "ENDR";
        tab_loop();
        draw_max = 20; e0 = ends; d0 = draws;
        wreg(PTMR, 16'h0001);
        clocks(2000);
        expect_eq("drawing", longint'(dut.w_cmd_busy), 1);
        expect_eq("both tables", longint'(draws - d0 > 4), 1);
        wreg(ENDR, 16'h0000);
        clocks(200 + 2 * (u_mem.rlat + u_mem.jitter));
        expect_eq("ended", longint'(dut.w_cmd_busy), 0);
        d0 = draws; clocks(500);
        expect_eq("nothing more drawn", longint'(draws - d0), 0);
        expect_eq("no interrupt", longint'(ends - e0), 0);
        xreg("EDSR", EDSR, 16'h0000);
        what = "restart";
        wreg(PTMR, 16'h0001); clocks(700);
        tab_end();
        wreg(PTMR, 16'h0001); quiet();
        expect_eq("one interrupt", longint'(ends - e0), 1);
        xreg("COPR", COPR, 16'h0000);
        xreg("EDSR", EDSR, 16'h0002);
        wreg(PTMR, 16'h0001); quiet();
        xreg("EDSR after another", EDSR, 16'h0003);

        // a change breaks off a draw, LOPR keeps where it was, BEF = 0
        what = "change in a draw";
        tab_loop();
        wreg(PTMR, 16'h0001);
        do @(posedge clk); while (!(dut.w_draw && dut.w_copr == 16'hFFFC && dut.u_cmd.r_st == 3'd4));
        draw_max = 100000;                              // the next draw stays in the table
        do @(posedge clk); while (!(dut.w_draw && dut.w_copr == 16'hFFFC && draw_cnt > 100));
        e0 = ends;
        p_change(); clocks(20);
        expect_eq("let go at once", longint'(dut.w_cmd_busy), 0);
        quiet();
        draw_max = 0;
        xreg("LOPR", LOPR, 16'hFFFC);
        xreg("EDSR", EDSR, 16'h0000);
        expect_eq("no interrupt", longint'(ends - e0), 0);
        wr32(2'd0, 19'h0, {16'h1000, 16'h0100});        // a table of 2, END at H'800
        wr32(2'd0, 19'h800, 32'h8000_0000);
        wreg(PTMR, 16'h0001); quiet();
        xreg("COPR", COPR, 16'h0100);
        xreg("LOPR", LOPR, 16'hFFFC);
        field();
        xreg("LOPR", LOPR, 16'h0100);
        xreg("COPR stays", COPR, 16'h0100);

        // the walk draws in the buffer it started with
        what = "buffer of the walk";
        wreg(PTMR, 16'h0002);
        for (int k = 0; k < 3; k++) begin
            field(); quiet();
            expect_eq("new buffer", longint'(dut.w_cmd_buf), longint'(dut.r_dbuf));
        end
        wreg(PTMR, 16'h0000); quiet();
    endtask

    // A change while V-blank's erase still runs: the draw and the CPU's accesses to that
    // framebuffer wait for it, VRAM does not
    task automatic t_late();
        int e0;
        logic [31:0] x;
        what = "late erase";
        tab_end();
        wreg(FBCR, 16'h0000); wreg(EWLR, 16'h0000); wreg(EWRR, 16'h50DF); wreg(EWDR, 16'h4444);
        wreg(PTMR, 16'h0002);
        field(); quiet(); field(); quiet();
        e0 = ends;
        p_vberase(); clocks(50); p_change();
        expect_eq("still erasing", longint'(dut.w_er_busy && dut.w_er_buf == dut.r_dbuf), 1);
        rd32(2'd0, 19'h0, x);
        expect_eq("VRAM read meanwhile", longint'(x), 'h8000_0000);
        expect_eq("still erasing then", longint'(dut.w_er_busy), 1);
        expect_eq("no draw yet", longint'(ends - e0), 0);
        wr32(2'd1, 19'h00DF0 << 2, 32'h1234_5678);
        expect_eq("erase over", longint'(dut.w_er_busy), 0);
        rd32(2'd1, 19'h00DF0 << 2, x);
        expect_eq("the CPU's write stays", longint'(x), 'h1234_5678);
        quiet();
        expect_eq("the draw ran", longint'(ends - e0), 1);
        expect_eq("the end was erased", longint'(fbw(dut.r_dbuf, 223 * 1024 + 638)), 'h4444);
        wreg(PTMR, 16'h0000);
    endtask

    // END is read at every distance from a change: the draw either counts, with its
    // interrupt and BEF, or was broken off, with neither
    task automatic t_race();
        int e0, whole = 0, span;
        logic [15:0] s;
        what = "END against a change";
        draw_max = 0;
        tab_end(); quiet();
        wreg(FBCR, 16'h0000); wreg(EWLR, 16'h0000); wreg(EWRR, 16'h0000);
        span = u_mem.rlat + u_mem.jitter + 30;
        for (int k = 0; k < span; k++) begin
            field(); field();
            e0 = ends;
            fork
                wreg(PTMR, 16'h0001);
                begin clocks(k + 1); p_change(); end
            join
            quiet();
            rreg(EDSR, s);
            if (k > 4) expect_eq("BEF is the interrupt", longint'(s), longint'(ends - e0));
            if (k > 4 && s[0]) whole++;
        end
        expect_eq("some of each", longint'(whole > 3 && whole < span - 6), 1);
    endtask

    // The SMPC's device reset at any moment: the memory goes on, nothing is left over
    task automatic t_reset();
        logic [31:0] x;
        for (int k = 0; k < 120; k++) begin
            what = $sformatf("device reset %0d", k);
            tab_loop();
            wreg(EWLR, 16'h0000); wreg(EWRR, 16'h50DF); wreg(FBCR, 16'h0000);
            p_change();
            wreg(PTMR, 16'h0001);
            if (k % 3 == 0) p_vberase();
            clocks(int'($urandom_range(0, 90)));
            // the CPU's read is cut off too
            if (k % 2 == 0) begin
                b_req <= 1'b1; b_sel <= 2'd0; b_ofs <= 19'h0; b_we <= 1'b0; b_be <= 4'hF;
                clocks(int'($urandom_range(1, 12)));
            end
            reset_dev(int'($urandom_range(1, 25)));
            expect_eq("idle", longint'(dut.w_cmd_busy || dut.w_er_busy), 0);
            rd32(2'd0, 19'h7FFE0, x);
            expect_eq("VRAM is kept", longint'(x), 'h0004_0000);
            xreg("EDSR", EDSR, 16'h0000); xreg("COPR", COPR, 16'h0000);
            tab_end();
            wreg(PTMR, 16'h0001); quiet();
            xreg("EDSR", EDSR, 16'h0002);
        end
    endtask

    initial begin
        void'($value$plusargs("DIR=%s", dir));
        clocks(8);
        por_n <= 1'b1; rst_n <= 1'b1;
        clocks(8);
        if (!$test$plusargs("SCENES")) begin       // +SCENES: only the scenes, for a look
            t_regs();
            t_frames();
            t_late();
            t_cut();
            t_race();
            t_reset();
            t_disp();
        end
        reset_dev(8);                               // the scenes start with clipping at 0
        for (int k = 0; k < 131072; k++) shadow[k] = u_mem.mem[20'h60000 + 20'(k)];
        for (int k = 0; k < 1024; k++) shadow_fb[k] = u_mem.mem[{2'b10, 8'hC0, 10'(k)}];
        scenes();
        what = "end";
        expect_eq("AXI errors", longint'(err), 0);
        expect_eq("AXI rules", longint'(u_mem.n_proto), 0);
        expect_eq("addresses out of VDP1's memory", longint'(u_mem.n_bad), 0);
        $display("check ss_vdp1: %0d checks, %0d walks, %0d draws, %0d erases, %0d drawings, %0d CPU accesses beside them",
                 checks, n_walk, draws, n_erase, n_scene, n_cpu);
        if ((n_walk == 0 || n_erase == 0 || n_scene == 0) && !$test$plusargs("SCENES")) begin errors++; $display("FAIL: no scenes"); end
        if (errors == 0) $display("PASS ss_vdp1_tb");
        else             $display("FAIL ss_vdp1_tb: %0d errors", errors);
        $finish;
    end
endmodule
`default_nettype wire
