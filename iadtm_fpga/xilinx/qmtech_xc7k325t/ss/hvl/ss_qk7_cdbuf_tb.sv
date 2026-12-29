//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_qk7_cdbuf_tb.sv
//  Module:      ss_qk7_cdbuf_tb
//  Description:
//      The disc's whole way (Saturn Gate 10 step 2): a modelled card (+SD=<image>,
//      +DISC=<the disc's first block>, +sd_v1 for an SDSC card), ss_qk7_card, ss_qk7_cdbuf,
//      qk7_axi_merge and the board's memory port on the timed model of the DDR3 controller.
//      Two qk7_axi_traffic masters ask without pause, one as the merge's A, one on port 0,
//      and check what they read. Every sector delivered is read back through both channels
//      and compared with the image. Meanwhile other slots are written through i_wr_*, as the
//      host's data are, and read back through the third channel.
//        * the header and the index table, unpaced
//        * 2x with saves of backup RAM meanwhile; then 1x: every sector in order, exactly
//          a period apart, none late
//        * a seek inside a sector: nothing of the old place comes any more
//        * a transfer broken off, and the next one; 60 short ones close behind each other
//        * too little read ahead: o_late, and the sector at a later tick
//        * a card that answers wrongly once, and a recheck inside a sector: that sector is
//          marked, the next is right
//      Prints how far the reading ahead fell and how fast a channel gives a sector.
//  Date:        2026-12-27
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ss_qk7_cdbuf_tb;
    localparam int PERIOD = 763_224;
    logic clk = 1'b0, rst_n = 1'b0, run = 1'b0, mig_rst_n = 1'b0;
    always #8.736 clk = !clk;

    int checks = 0, fails = 0;
    task automatic check(input string what, input bit ok);
        checks++;
        if (!ok) begin fails++; if (fails < 20) $display("FAIL: %s at %0t", what, $time); end
    endtask

    //------------------------------------------------------------------ The card
    wire cs, sclk, mosi, miso_card, loaded, ld_busy, pend, sv_busy, sv_err, clean, bk_we;
    logic pull = 1'b0;                          // The card's line held low
    wire  miso = miso_card && !pull;
    wire [13:0] bk_adr;
    wire [15:0] bk_wdat;
    logic [15:0] bk_rdat;
    wire [7:0]  sv_count;
    logic dirty = 1'b0, cwr = 1'b0;
    wire d_present, d_req, d_hdr, d_rst_n, d_valid, d_busy, d_err;
    wire [19:0] d_lba;
    wire [7:0]  d_data;
    int reads, bad_adr, writes;
    ss_qk7_card #(.QUIET(14)) u_card (
        .i_clk(clk), .i_rst_n(rst_n), .i_run(run), .i_no_card(1'b0), .o_cs(cs), .o_sclk(sclk),
        .o_mosi(mosi), .i_miso(miso), .o_we(), .o_wadr(), .o_wdat(), .o_ld_busy(ld_busy),
        .o_ld_loaded(loaded), .o_ld_none(), .o_ld_wrong(), .o_ld_err(), .o_ld_err_code(),
        .o_bk_adr(bk_adr), .o_bk_we(bk_we), .o_bk_wdat(bk_wdat), .i_bk_rdat(bk_rdat),
        .i_bk_dirty(dirty), .o_bk_clean(clean), .o_sv_nblk(), .o_sv_pend(pend), .o_sv_busy(sv_busy),
        .o_sv_err(sv_err), .o_sv_count(sv_count), .o_disc_present(d_present), .i_disc_rst_n(d_rst_n),
        .i_disc_req(d_req), .i_disc_hdr(d_hdr), .i_disc_lba(d_lba), .o_disc_valid(d_valid),
        .o_disc_data(d_data), .o_disc_busy(d_busy), .o_disc_err(d_err));
    zedboard_sd_card_model card (.i_cs(cs), .i_sclk(sclk), .i_mosi(mosi), .o_miso(miso_card),
        .o_reads(reads), .o_bad_adr(bad_adr), .o_writes(writes));
    logic [15:0] mem [16384];
    always @(posedge clk) begin
        bk_rdat <= mem[bk_adr];
        if (bk_we) mem[bk_adr] <= bk_wdat;
        if (cwr) dirty <= 1'b1; else if (clean) dirty <= 1'b0;
    end

    //------------------------------------------------------------------ The buffer
    logic rq_v = 1'b0, rq_hdr = 1'b0, rq_now = 1'b0, flush = 1'b0, recheck = 1'b0, play = 1'b0, fast = 1'b0;
    logic [19:0] rq_lba = '0;
    logic [7:0]  rq_slot = '0;
    wire  rq_rdy, present, dl_v, dl_hdr, dl_err, late, buf_err;
    wire [4:0] asked, nread;
    wire [19:0] dl_lba;
    wire [7:0]  dl_slot;
    logic [1:0]       ch_v = '0, ch_stop = '0, ch_r = '0;
    logic [1:0][7:0]  ch_slot = '0;
    logic [1:0][11:2] ch_ofs = '0, ch_len = '0;
    logic             c2_v = 1'b0, c2_r = 1'b0;     // The third: whole slots
    logic [7:0]       c2_slot = '0;
    wire  [2:0]       ch_rdy, ch_dv, ch_last;
    wire  [2:0][31:0] ch_d;
    logic             wr_v = 1'b0;
    logic [7:0]       wr_slot = '0;
    logic [8:0]       wr_beat = '0;
    logic [63:0]      wr_d = '0;
    wire              wr_rdy, wr_busy;
    wire [31:0] b_araddr, b_awaddr;
    wire [63:0] b_wdata, p_rdata;
    wire [5:0]  p_rid, p_bid;
    wire [4:0]  b_arid;
    wire [3:0]  b_arlen, b_awlen;
    wire [1:0]  p_rresp, p_bresp;
    wire b_arvalid, b_arready, b_rvalid, b_rready, b_awvalid, b_awready, b_wlast, b_wvalid, b_wready, b_bvalid, b_bready, p_rlast;
    wire a_rst_n;
    ss_qk7_cdbuf #(.PERIOD(PERIOD), .CH(3)) dut (
        .i_wr_valid(wr_v), .i_wr_slot(wr_slot), .i_wr_beat(wr_beat), .i_wr_data(wr_d), .o_wr_ready(wr_rdy), .o_wr_busy(wr_busy),
        .i_clk(clk), .i_rst_n(a_rst_n && run), .i_rq_valid(rq_v), .i_rq_hdr(rq_hdr), .i_rq_now(rq_now), .i_rq_lba(rq_lba),
        .i_rq_slot(rq_slot), .o_rq_ready(rq_rdy), .i_flush(flush), .i_recheck(recheck), .o_present(present),
        .o_asked(asked), .o_read(nread), .i_play(play), .i_fast(fast), .o_dl_valid(dl_v), .o_dl_hdr(dl_hdr),
        .o_dl_lba(dl_lba), .o_dl_slot(dl_slot), .o_dl_err(dl_err), .o_late(late), .i_ch_valid({c2_v, ch_v}), .i_ch_slot({c2_slot, ch_slot}),
        .i_ch_ofs({10'd0, ch_ofs}), .i_ch_len({10'd588, ch_len}), .o_ch_ready(ch_rdy), .i_ch_stop({1'b0, ch_stop}), .o_ch_valid(ch_dv), .o_ch_data(ch_d),
        .o_ch_last(ch_last), .i_ch_ready({c2_r, ch_r}), .o_err(buf_err), .o_disc_req(d_req), .o_disc_hdr(d_hdr), .o_disc_lba(d_lba),
        .o_disc_rst_n(d_rst_n), .i_disc_present(d_present), .i_disc_valid(d_valid), .i_disc_data(d_data), .i_disc_busy(d_busy),
        .i_disc_err(d_err), .o_araddr(b_araddr), .o_arid(b_arid), .o_arlen(b_arlen), .o_arvalid(b_arvalid), .i_arready(b_arready),
        .i_rdata(p_rdata), .i_rid(p_rid[4:0]), .i_rresp(p_rresp), .i_rlast(p_rlast), .i_rvalid(b_rvalid), .o_rready(b_rready),
        .o_awaddr(b_awaddr), .o_awlen(b_awlen), .o_awvalid(b_awvalid), .i_awready(b_awready), .o_wdata(b_wdata), .o_wlast(b_wlast),
        .o_wvalid(b_wvalid), .i_wready(b_wready), .i_bresp(p_bresp), .i_bvalid(b_bvalid), .o_bready(b_bready));

    //------------------------------------------------------------------ The other masters, the merge, the DDR3
    wire [31:0] araddr [3], awaddr [3];         // 0: port 0's traffic, 1: the merge's A, 2: port 2
    wire [63:0] rdata0, wdata [3];
    wire [7:0]  wstrb [3];
    wire [5:0]  arid [3], awid [3], rid0, bid0;
    wire [3:0]  arlen [3], awlen [3];
    wire [1:0]  arsize [3], arburst [3], awsize [3], awburst [3], rresp0, bresp0;
    wire        arvalid [3], arready [3], rvalid [3], rready [3], awvalid [3], awready [3], wlast [3], wvalid [3], wready [3], bvalid [3], bready [3], rlast0;
    wire  [1:0] idle;
    logic       busy = 1'b0;
    qk7_axi_traffic #(.BASE(32'h0F00_0000)) u_t0 (
        .i_clk(clk), .i_rst_n(a_rst_n), .i_run(busy), .o_idle(idle[0]), .o_araddr(araddr[0]), .o_arid(arid[0]), .o_arlen(arlen[0]),
        .o_arsize(arsize[0]), .o_arburst(arburst[0]), .o_arvalid(arvalid[0]), .i_arready(arready[0]), .i_rdata(rdata0), .i_rid(rid0),
        .i_rresp(rresp0), .i_rlast(rlast0), .i_rvalid(rvalid[0]), .o_rready(rready[0]), .o_awaddr(awaddr[0]), .o_awid(awid[0]),
        .o_awlen(awlen[0]), .o_awsize(awsize[0]), .o_awburst(awburst[0]), .o_awvalid(awvalid[0]), .i_awready(awready[0]),
        .o_wdata(wdata[0]), .o_wid(), .o_wstrb(wstrb[0]), .o_wlast(wlast[0]), .o_wvalid(wvalid[0]), .i_wready(wready[0]),
        .i_bid(bid0), .i_bresp(bresp0), .i_bvalid(bvalid[0]), .o_bready(bready[0]));
    qk7_axi_traffic #(.BASE(32'h0E00_0000), .IDS(6'h1F)) u_t1 (
        .i_clk(clk), .i_rst_n(a_rst_n), .i_run(busy), .o_idle(idle[1]), .o_araddr(araddr[1]), .o_arid(arid[1]), .o_arlen(arlen[1]),
        .o_arsize(arsize[1]), .o_arburst(arburst[1]), .o_arvalid(arvalid[1]), .i_arready(arready[1]), .i_rdata(p_rdata), .i_rid(p_rid),
        .i_rresp(p_rresp), .i_rlast(p_rlast), .i_rvalid(rvalid[1]), .o_rready(rready[1]), .o_awaddr(awaddr[1]), .o_awid(awid[1]),
        .o_awlen(awlen[1]), .o_awsize(awsize[1]), .o_awburst(awburst[1]), .o_awvalid(awvalid[1]), .i_awready(awready[1]),
        .o_wdata(wdata[1]), .o_wid(), .o_wstrb(wstrb[1]), .o_wlast(wlast[1]), .o_wvalid(wvalid[1]), .i_wready(wready[1]),
        .i_bid(p_bid), .i_bresp(p_bresp), .i_bvalid(bvalid[1]), .o_bready(bready[1]));
    qk7_axi_merge u_merge (
        .i_clk(clk), .i_rst_n(a_rst_n), .i_a_araddr(araddr[1]), .i_a_arid(arid[1]), .i_a_arlen(arlen[1]), .i_a_arsize(arsize[1]),
        .i_a_arburst(arburst[1]), .i_a_arvalid(arvalid[1]), .o_a_arready(arready[1]), .o_a_rvalid(rvalid[1]), .i_a_rready(rready[1]),
        .i_a_awaddr(awaddr[1]), .i_a_awid(awid[1]), .i_a_awlen(awlen[1]), .i_a_awsize(awsize[1]), .i_a_awburst(awburst[1]),
        .i_a_awvalid(awvalid[1]), .o_a_awready(awready[1]), .i_a_wdata(wdata[1]), .i_a_wstrb(wstrb[1]), .i_a_wlast(wlast[1]),
        .i_a_wvalid(wvalid[1]), .o_a_wready(wready[1]), .o_a_bvalid(bvalid[1]), .i_a_bready(bready[1]),
        .i_b_araddr(b_araddr), .i_b_arid(b_arid), .i_b_arlen(b_arlen), .i_b_arvalid(b_arvalid), .o_b_arready(b_arready),
        .o_b_rvalid(b_rvalid), .i_b_rready(b_rready), .i_b_awaddr(b_awaddr), .i_b_awlen(b_awlen), .i_b_awvalid(b_awvalid),
        .o_b_awready(b_awready), .i_b_wdata(b_wdata), .i_b_wlast(b_wlast), .i_b_wvalid(b_wvalid), .o_b_wready(b_wready),
        .o_b_bvalid(b_bvalid), .i_b_bready(b_bready),
        .o_araddr(araddr[2]), .o_arid(arid[2]), .o_arlen(arlen[2]), .o_arsize(arsize[2]), .o_arburst(arburst[2]), .o_arvalid(arvalid[2]),
        .i_arready(arready[2]), .i_rid(p_rid), .i_rvalid(rvalid[2]), .o_rready(rready[2]), .o_awaddr(awaddr[2]), .o_awid(awid[2]),
        .o_awlen(awlen[2]), .o_awsize(awsize[2]), .o_awburst(awburst[2]), .o_awvalid(awvalid[2]), .i_awready(awready[2]),
        .o_wdata(wdata[2]), .o_wstrb(wstrb[2]), .o_wlast(wlast[2]), .o_wvalid(wvalid[2]), .i_wready(wready[2]), .i_bid(p_bid),
        .i_bvalid(bvalid[2]), .o_bready(bready[2]));
    wire port_err;
    qk7_ddr3_hp #(.HP2(1'b1)) u_mem (
        .i_aclk(clk), .i_hp0_araddr(araddr[0]), .i_hp0_arid(arid[0]), .i_hp0_arlen(arlen[0]), .i_hp0_arsize(arsize[0]),
        .i_hp0_arburst(arburst[0]), .i_hp0_arvalid(arvalid[0]), .o_hp0_arready(arready[0]), .o_hp0_rdata(rdata0), .o_hp0_rid(rid0),
        .o_hp0_rresp(rresp0), .o_hp0_rlast(rlast0), .o_hp0_rvalid(rvalid[0]), .i_hp0_rready(rready[0]), .i_hp0_awaddr(awaddr[0]),
        .i_hp0_awid(awid[0]), .i_hp0_awlen(awlen[0]), .i_hp0_awsize(awsize[0]), .i_hp0_awburst(awburst[0]), .i_hp0_awvalid(awvalid[0]),
        .o_hp0_awready(awready[0]), .i_hp0_wdata(wdata[0]), .i_hp0_wid('0), .i_hp0_wstrb(wstrb[0]), .i_hp0_wlast(wlast[0]),
        .i_hp0_wvalid(wvalid[0]), .o_hp0_wready(wready[0]), .o_hp0_bid(bid0), .o_hp0_bresp(bresp0), .o_hp0_bvalid(bvalid[0]),
        .i_hp0_bready(bready[0]),
        .i_hp1_araddr('0), .i_hp1_arid('0), .i_hp1_arlen('0), .i_hp1_arsize(2'b11), .i_hp1_arburst(2'b01), .i_hp1_arvalid(1'b0),
        .o_hp1_arready(), .o_hp1_rdata(), .o_hp1_rid(), .o_hp1_rresp(), .o_hp1_rlast(), .o_hp1_rvalid(), .i_hp1_rready(1'b1),
        .i_hp1_awaddr('0), .i_hp1_awid('0), .i_hp1_awlen('0), .i_hp1_awsize(2'b11), .i_hp1_awburst(2'b01), .i_hp1_awvalid(1'b0),
        .o_hp1_awready(), .i_hp1_wdata('0), .i_hp1_wid('0), .i_hp1_wstrb('0), .i_hp1_wlast(1'b0), .i_hp1_wvalid(1'b0),
        .o_hp1_wready(), .o_hp1_bid(), .o_hp1_bresp(), .o_hp1_bvalid(), .i_hp1_bready(1'b1),
        .i_hp2_araddr(araddr[2]), .i_hp2_arid(arid[2]), .i_hp2_arlen(arlen[2]), .i_hp2_arsize(arsize[2]),
        .i_hp2_arburst(arburst[2]), .i_hp2_arvalid(arvalid[2]), .o_hp2_arready(arready[2]), .o_hp2_rdata(p_rdata), .o_hp2_rid(p_rid),
        .o_hp2_rresp(p_rresp), .o_hp2_rlast(p_rlast), .o_hp2_rvalid(rvalid[2]), .i_hp2_rready(rready[2]), .i_hp2_awaddr(awaddr[2]),
        .i_hp2_awid(awid[2]), .i_hp2_awlen(awlen[2]), .i_hp2_awsize(awsize[2]), .i_hp2_awburst(awburst[2]), .i_hp2_awvalid(awvalid[2]),
        .o_hp2_awready(awready[2]), .i_hp2_wdata(wdata[2]), .i_hp2_wid('0), .i_hp2_wstrb(wstrb[2]), .i_hp2_wlast(wlast[2]),
        .i_hp2_wvalid(wvalid[2]), .o_hp2_wready(wready[2]), .o_hp2_bid(p_bid), .o_hp2_bresp(p_bresp), .o_hp2_bvalid(bvalid[2]),
        .i_hp2_bready(bready[2]),
        .o_fclk_resetn(a_rst_n), .i_gpio('0), .o_gpio(), .i_clk_200(1'b0), .i_mig_rst_n(mig_rst_n), .o_err(port_err),
        .ddr3_dq(), .ddr3_dqs_p(), .ddr3_dqs_n(), .ddr3_addr(), .ddr3_ba(), .ddr3_ras_n(), .ddr3_cas_n(), .ddr3_we_n(),
        .ddr3_reset_n(), .ddr3_ck_p(), .ddr3_ck_n(), .ddr3_cke(), .ddr3_dm(), .ddr3_odt());

    //------------------------------------------------------------------ The image
    bit [7:0] orig [longint];
    longint   disc_blk;
    int       sectors;
    function automatic logic [31:0] word(input bit h, input int s, input int w);
        automatic longint a = (h ? disc_blk * 512 : (disc_blk + 1 + 5 * longint'(s)) * 512) + 4 * w;
        return {orig[a], orig[a + 1], orig[a + 2], orig[a + 3]};
    endfunction

    //------------------------------------------------------------------ Deliveries: in order, at the pace, then read back
    typedef struct { bit hdr; bit now; int lba; int slot; bit bad; } sec_t;
    sec_t   want [$], got [$];                  // Asked for; delivered and not yet read back
    int     slots [$];
    longint clocks = 0, last_dl = -1;
    int     n_bad = 0;                          // Sectors marked bad
    int     n_dl = 0, n_late = 0, n_read = 0, low = 99;
    bit     paced = 0;                          // Every delivery a period after the last
    bit     watch = 0;
    always @(posedge clk) begin
        clocks <= clocks + 1;
        if (late) n_late <= n_late + 1;
        if (watch && int'(nread) < low) low <= int'(nread);
        if (dl_v) begin
            automatic sec_t s;
            if (want.size() == 0) check("a sector nobody asked for", 0);
            else begin
                s = want.pop_front();
                check($sformatf("sector %0d delivered (%0d expected)", dl_lba, s.lba),
                      dl_hdr == s.hdr && (s.hdr || int'(dl_lba) == s.lba) && int'(dl_slot) == s.slot);
                check($sformatf("sector %0d's mark", s.lba), dl_err == s.bad);
                if (paced && !s.now && last_dl >= 0)
                    check($sformatf("the pace, %0d clocks", clocks - last_dl), clocks - last_dl == (fast ? PERIOD / 2 : PERIOD));
                last_dl <= s.now ? -1 : clocks;
                n_dl <= n_dl + 1;
                if (s.bad) slots.push_back(s.slot); else got.push_back(s);
            end
        end
    end
    task automatic ask(input bit h, input bit now, input int s, input bit bad = 0);
        automatic int sl;
        while (!rq_rdy || slots.size() == 0) @(posedge clk);
        sl = slots.pop_front();
        want.push_back('{hdr: h, now: now, lba: s, slot: sl, bad: bad});
        rq_v <= 1'b1; rq_hdr <= h; rq_now <= now; rq_lba <= 20'(s); rq_slot <= 8'(sl);
        @(posedge clk); rq_v <= 1'b0;
        @(posedge clk);
    endtask

    // Channel c gives words ofs to ofs + len - 1 of a slot; slow: percent of clocks not ready
    int t_sector = 0;
    task automatic fetch(input int c, input sec_t s, input int ofs, input int len, input int slow, input int cut = 0);
        automatic int n = 0, bad = 0, lasts = 0, t = 0;
        ch_v[c] <= 1'b1; ch_slot[c] <= 8'(s.slot); ch_ofs[c] <= 10'(ofs); ch_len[c] <= 10'(len);
        do @(posedge clk); while (!ch_rdy[c]);
        ch_v[c] <= 1'b0;
        while (n < len) begin
            ch_r[c] <= $urandom_range(99) >= slow;
            @(posedge clk); t++;
            if (ch_dv[c] && ch_r[c]) begin
                if (ch_d[c] !== word(s.hdr, s.lba, ofs + n)) bad++;
                if (ch_last[c]) lasts += (n == len - 1) ? 1 : 100;
                n++;
            end
            if (cut != 0 && n == cut) begin
                ch_r[c] <= 1'b0; ch_stop[c] <= 1'b1; @(posedge clk); ch_stop[c] <= 1'b0; @(posedge clk);
                check("stopped", !ch_dv[c]);
                return;
            end
            if (t > 2_000_000) break;
        end
        ch_r[c] <= 1'b0;
        check($sformatf("channel %0d, sector %0d from word %0d, %0d words: %0d read, %0d wrong, lasts %0d", c, s.lba, ofs, len, n, bad, lasts),
              n == len && bad == 0 && lasts == 1);
        if (slow == 0 && len == 588 && t > t_sector) t_sector = t;
    endtask
    initial forever begin                       // Each sector: through both channels at once
        automatic sec_t s;
        automatic int o, l;
        while (got.size() == 0) @(posedge clk);
        s = got.pop_front();
        o = $urandom_range(s.hdr ? 120 : 580);
        l = 1 + $urandom_range((s.hdr ? 128 : 588) - o - 1);
        // Now and then the last words, which were written last, at once
        if ($urandom_range(1) == 0) begin o = s.hdr ? 124 : 584; l = 4; end
        fork
            fetch(0, s, 0, s.hdr ? 128 : 588, 0);
            fetch(1, s, o, l, 50);
        join
        slots.push_back(s.slot);
        n_read++;
    end

    // The host's writes: a slot, then a part of it again; nothing else of it may change
    bit w_run = 0, w_on = 0;
    int n_wr = 0;                               // Slots written and read back
    logic [80:0] wr_q [$];                      // Beats to write: slot, beat, data
    always @(posedge clk) if (!wr_v || wr_rdy) begin
        automatic bit go = wr_q.size() > 0 && $urandom_range(9) != 0;
        wr_v <= go;
        if (go) {wr_slot, wr_beat, wr_d} <= wr_q.pop_front();
    end
    initial forever begin
        automatic logic [31:0] w [640];
        automatic int sl, bad, n, from, cnt;
        automatic logic [63:0] d;
        while (!w_run || slots.size() < 4) @(posedge clk);
        w_on = 1;
        sl = slots.pop_front();
        for (int k = 0; k < 2; k++) begin
            from = k == 0 ? 0 : $urandom_range(293);
            cnt  = k == 0 ? 294 : 1 + $urandom_range(293 - from);
            for (int i = from; i < from + cnt; i++) begin
                w[2*i] = $urandom; w[2*i+1] = $urandom;
                d = {<<8{w[2*i], w[2*i+1]}};
                wr_q.push_back({8'(sl), 9'(i), d});
            end
            do @(posedge clk); while (wr_q.size() > 0 || wr_v || wr_busy);
        end
        c2_v <= 1'b1; c2_slot <= 8'(sl);
        do @(posedge clk); while (!ch_rdy[2]);
        c2_v <= 1'b0; c2_r <= 1'b1;
        n = 0; bad = 0;
        while (n < 588) begin
            @(posedge clk);
            if (ch_dv[2]) begin if (ch_d[2] !== w[n]) bad++; n++; end
        end
        c2_r <= 1'b0;
        check($sformatf("written slot %0d: %0d words wrong", sl, bad), bad == 0);
        slots.push_back(sl);
        n_wr++;
        w_on = 0;
        repeat (2) @(posedge clk);
    end

    task automatic console_write(input int n);
        repeat (n) begin
            @(posedge clk); mem[$urandom_range(16383)] <= 16'($urandom); cwr <= 1'b1;
            @(posedge clk); cwr <= 1'b0;
        end
    endtask
    task automatic settle();                    // All delivered and read back
        while (want.size() > 0 || got.size() > 0 || n_read < n_dl - n_bad) @(posedge clk);
        repeat (20) @(posedge clk);
    endtask
    task automatic seek();
        flush <= 1'b1; @(posedge clk); flush <= 1'b0;
        @(posedge clk);
        while (want.size() > 0) begin automatic sec_t s = want.pop_front(); slots.push_back(s.slot); end
    endtask
    task automatic stretch(input int from, input int n, input bit f);
        play <= 1'b0; fast <= f; last_dl = -1;
        fork
            for (int i = 0; i < n; i++) ask(0, 0, from + i);
            begin
                while (nread < 12) @(posedge clk);
                paced = 1; low = 99; watch = 1; play <= 1'b1;
                while (int'(dl_lba) != from + n - 14 || !dl_v) @(posedge clk);
                watch = 0;
            end
            begin
                while (!play) @(posedge clk);
                if (f) repeat (2) begin console_write(50); repeat (6_000_000) @(posedge clk); end
            end
        join
        settle();
        play <= 1'b0; paced = 0;
        $display("%s: %0d sectors, never fewer than %0d read ahead, %0d saves so far, %0d late",
                 f ? "2x" : "1x", n, low, sv_count, n_late);
    endtask

    initial begin
        automatic sec_t s;
        automatic int l0, d0;
        if (!$value$plusargs("DISC=%d", disc_blk)) $fatal(1, "need +SD= and +DISC=");
        #1;
        foreach (card.img[a]) orig[a] = card.img[a];
        sectors = {orig[disc_blk * 512 + 15], orig[disc_blk * 512 + 14], orig[disc_blk * 512 + 13], orig[disc_blk * 512 + 12]};
        check("a disc", sectors > 500);
        for (int i = 0; i < 256; i++) slots.push_back(i);
        slots.shuffle();
        repeat (20) @(posedge clk);
        mig_rst_n <= 1'b1; rst_n <= 1'b1;
        wait (a_rst_n); repeat (10) @(posedge clk); run <= 1'b1;
        wait (loaded && !ld_busy && present);
        busy <= 1'b1;
        w_run = 1;
        ask(1, 1, 0);
        for (int i = 0; i < 5; i++) ask(0, 1, sectors - 1 - i);
        settle();

        stretch(16, 44, 1);
        check("2x: none late, with two saves", n_late == 0 && sv_count == 2 && !sv_err);
        stretch(400, 16, 0);
        check("1x: none late", n_late == 0);

        // A seek inside a sector
        for (int i = 200; i < 210; i++) ask(0, 0, i);
        while (nread != 3) @(posedge clk);
        while (!d_valid) @(posedge clk);
        repeat (30_000) @(posedge clk);
        d0 = n_dl;
        seek();
        for (int i = 50; i < 53; i++) ask(0, 1, i);
        settle();
        check("after the seek", n_dl == d0 + 3);

        // A transfer broken off at several places, the next one right behind it
        ask(0, 1, 90); settle();
        begin
            s = '{hdr: 0, now: 1, lba: 90, slot: int'(dl_slot), bad: 0};
            for (int k = 1; k < 200; k += 23) begin
                fetch(0, s, k, 300, 0, k);
                fetch(0, s, 588 - k, k, 20);
            end
            // Short requests as fast as they are taken, the words not taken at first; then of one
            // or two words with the memory to themselves, so that most of them are on their way at once
            for (int k = 0; k < 2; k++) begin
                automatic int o [60], l [60], bad = 0, t = 0;
                foreach (o[i]) begin o[i] = $urandom_range(580); l[i] = 1 + $urandom_range(k == 0 ? 6 : 1); end
                if (k == 1) begin busy <= 1'b0; repeat (2000) @(posedge clk); end
                fork
                    begin
                        ch_slot[0] <= 8'(s.slot); ch_v[0] <= 1'b1;
                        foreach (o[i]) begin
                            ch_ofs[0] <= 10'(o[i]); ch_len[0] <= 10'(l[i]);
                            do @(posedge clk); while (!ch_rdy[0]);
                        end
                        ch_v[0] <= 1'b0;
                    end
                    begin
                        repeat (3000) @(posedge clk);
                        ch_r[0] <= 1'b1;
                        foreach (o[i]) for (int n = 0; n < l[i]; n++) begin
                            do begin @(posedge clk); t++; end while (!ch_dv[0] && t < 100_000);
                            if (ch_d[0] !== word(0, 90, o[i] + n) || ch_last[0] != (n == l[i] - 1)) bad++;
                        end
                        ch_r[0] <= 1'b0;
                    end
                join
                check($sformatf("short requests, %0d words wrong", bad), bad == 0 && t < 100_000);
            end
            busy <= 1'b1;
        end

        // Nothing read ahead: late, then at a tick
        l0 = n_late; fast <= 1'b1; play <= 1'b1;
        repeat (PERIOD - 20_000) @(posedge clk);        // Past one tick, just before the next
        check("nothing asked for is not late", n_late == l0);
        ask(0, 0, 300);
        settle();
        check($sformatf("late once (%0d)", n_late - l0), n_late == l0 + 1);
        play <= 1'b0;

        // A wrong answer from the card, once; a recheck inside a sector
        ask(0, 1, 310, 1); ask(0, 1, 311);
        while (!d_busy) @(posedge clk);         // Low: "ready", then not a data token
        pull <= 1'b1; while (!d_err) @(posedge clk); pull <= 1'b0;
        n_bad++; settle();
        ask(0, 1, 320, 1); ask(0, 1, 321);
        while (!d_valid) @(posedge clk);
        repeat (50_000) @(posedge clk);
        recheck <= 1'b1; @(posedge clk); recheck <= 1'b0;
        n_bad++; settle();

        w_run = 0; wait (!w_on);
        check($sformatf("%0d slots written", n_wr), n_wr > 100);
        busy <= 1'b0;
        wait (&idle); repeat (100) @(posedge clk);
        check("the other masters", u_t0.errors == 0 && u_t1.errors == 0 && u_t0.n_rd > 1000 && u_t1.n_rd > 1000);
        check("the memory port and the buffer without errors", !port_err && !buf_err && bad_adr == 0);
        $display("a sector through a channel, both busy and the memory with them: at most %0d clocks (%0.1f MB/s)",
                 t_sector, 2352.0 * 57.232704 / t_sector);
        $display("%s: ss_qk7_cdbuf_tb, %0d checks, %0d failed (%0d sectors; other masters %0d and %0d bursts)", fails ? "FAIL" : "PASS",
                 checks, fails, n_dl, u_t0.n_rd + u_t0.n_wr, u_t1.n_rd + u_t1.n_wr);
        if (fails) $fatal(1, "failed");
        $finish;
    end
    initial if ($test$plusargs("PROGRESS")) forever begin
        #5ms; $display("%0t: %0d delivered, %0d read back, %0d asked, %0d read", $time, n_dl, n_read, asked, nread); $fflush();
    end
    initial begin #4s; $display("FAIL: ss_qk7_cdbuf_tb, no end"); $fatal(1, "timeout"); end
endmodule
`default_nettype wire
