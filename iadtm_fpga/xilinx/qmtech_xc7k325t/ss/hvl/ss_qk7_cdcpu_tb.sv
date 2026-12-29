//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_qk7_cdcpu_tb.sv
//  Module:      ss_qk7_cdcpu_tb
//  Description:
//      The CD block's processor and its firmware with the sector buffer (Saturn Gate 10 step 4),
//      worked from outside: lines on stdin go to the program's test port, its answers to stdout;
//      and with the host's side of it (step 5): ss_cdblock, read and written as the SCU does.
//        +HEX=<program>   for its memory (cdb_host.c compiled for mips32_1, or fw.c with CDB_TEST)
//        +IMG=<image>     the disc (ss_disc_image.py)
//        +AUDIO=<file>    every sample of the CD audio, 4 bytes each, as on a CD
//        +HP_JITTER=n     the memory's (ss_axi_hp_model)
//      A line that begins with ! is the bench's:
//        !card 0 / 1      the card goes / comes      !bad n k   n sectors from the k-th next one fail
//        !gap n           clocks a byte of the card
//      or the host's, numbers in hex but for n, and answered when it is done:
//        !cr a b c d      CR1-CR4 written, CMOK waited for: CR1-CR4, HIRQ, clocks it took. HIRQ
//                         is not cleared before
//        !crs             CR1-CR4 read, and HIRQ
//        !hirq m          HIRQ written: the bits that are 0 cleared; !mask m the mask, and the
//                         interrupt line comes back
//        !until m n       until all of m are set, n clocks at most: HIRQ
//        !run n           n clocks
//        !rd n            n 16-bit words read, one a cycle; !rdl n the same as longwords, as
//                         the SCU's DMA does: how many, CRC-32, the first 6
//        !wr n k          n words written, word i being k * (i + 1) + (i >> 3); !wrl n k as longwords
//        !off n           CDOFF for n clocks
//      The card's side is a stand-in for ss_qk7_card's disc port, which cdbuf_sim tests with a
//      modelled card. Time is short: a sample is 80 clocks, a sector at 1x 588 of them, about
//      a sixteenth of the board's, so the firmware has that much less time than there.
//      The time stands still while a line is waited for: a run is the same each time.
//  Date:        2026-12-27
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ss_qk7_cdcpu_tb;
    localparam int SAMPLE = 80;
    localparam int IN = 32'h8000_0000, OUT = 32'h8000_0001;
    logic clk = 1'b0, rst_n = 1'b0;
    always #5 clk = !clk;

    wire         rq_v, rq_hdr, rq_now, rq_rdy, flush, recheck, present, play, fast;
    wire  [19:0] rq_lba, dl_lba;
    wire  [7:0]  rq_slot, dl_slot;
    wire  [4:0]  asked, nread;
    wire         dl_v, dl_hdr, dl_err, late, buf_err;
    wire  [2:0]  ch_v, ch_rdy, ch_dv, ch_last, ch_r, ch_stop;
    wire  [2:0][7:0]  ch_slot;
    wire  [2:0][11:2] ch_ofs, ch_len;
    wire  [2:0][31:0] ch_d;
    wire         wr_v, wr_rdy, wr_busy;
    wire  [7:0]  wr_slot;
    wire  [8:0]  wr_beat;
    wire  [63:0] wr_d;
    wire         h_cmd, h_set, h_resp, h_peri, h_more, h_rv, h_take, h_wv, h_wr;
    wire  [63:0] h_cr, f_cr;
    wire  [15:0] h_hirq, h_rd, h_wd;
    logic        cd_on = 1'b1;
    bit          open = 1;                      // A line sent has no answer yet
    wire         cdda_ce;
    wire  [15:0] cdda_l, cdda_r;
    wire  [31:0] status;
    logic        t_v = 1'b0;
    logic [7:0]  t_d = '0;
    wire         t_r, o_v;
    wire  [7:0]  o_d;
    logic        smp = 1'b0;

    ss_qk7_cdcpu #(.RAM_AW(16)) dut (
        .i_on(cd_on), .o_ch_stop(ch_stop), .o_wr_valid(wr_v), .o_wr_slot(wr_slot), .o_wr_beat(wr_beat), .o_wr_data(wr_d),
        .i_wr_ready(wr_rdy), .i_wr_busy(wr_busy), .i_cdb_cmd(h_cmd), .i_cdb_cr(h_cr), .o_cdb_set(h_set), .o_cdb_resp(h_resp),
        .o_cdb_peri(h_peri), .o_cdb_cr(f_cr), .o_cdb_hirq(h_hirq), .o_cdb_rd_more(h_more), .o_cdb_rd_valid(h_rv),
        .o_cdb_rd_data(h_rd), .i_cdb_rd_take(h_take), .i_cdb_wr_valid(h_wv), .i_cdb_wr_data(h_wd), .o_cdb_wr_ready(h_wr),
        .i_clk(clk), .i_rst_n(rst_n), .o_rq_valid(rq_v), .o_rq_hdr(rq_hdr), .o_rq_now(rq_now), .o_rq_lba(rq_lba),
        .o_rq_slot(rq_slot), .i_rq_ready(rq_rdy), .o_flush(flush), .o_recheck(recheck), .i_present(present),
        .i_asked(asked), .i_read(nread), .o_play(play), .o_fast(fast), .i_dl_valid(dl_v), .i_dl_hdr(dl_hdr),
        .i_dl_lba(dl_lba), .i_dl_slot(dl_slot), .i_dl_err(dl_err), .i_late(late), .o_ch_valid(ch_v), .o_ch_slot(ch_slot),
        .o_ch_ofs(ch_ofs), .o_ch_len(ch_len), .i_ch_ready(ch_rdy), .i_ch_valid(ch_dv), .i_ch_data(ch_d), .i_ch_last(ch_last),
        .o_ch_ready(ch_r), .i_smp(smp), .o_cdda_ce(cdda_ce), .o_cdda_l(cdda_l), .o_cdda_r(cdda_r), .o_status(status),
        .i_t_valid(t_v), .i_t_data(t_d), .o_t_ready(t_r), .o_t_valid(o_v), .o_t_data(o_d), .i_t_ready(1'b1));

    wire         d_req, d_hdr, d_rst_n;
    wire  [19:0] d_lba;
    logic        d_present = 1'b0, d_valid = 1'b0, d_busy = 1'b0, d_err = 1'b0;
    logic [7:0]  d_data = '0;
    wire  [31:0] araddr, awaddr;
    wire  [63:0] rdata, wdata;
    wire  [5:0]  rid, bid;
    wire  [4:0]  arid;
    wire  [3:0]  arlen, awlen;
    wire  [1:0]  rresp, bresp;
    wire         arvalid, arready, rlast, rvalid, rready, awvalid, awready, wlast, wvalid, wready, bvalid, bready;
    ss_qk7_cdbuf #(.PERIOD(588 * SAMPLE)) u_buf (
        .i_wr_valid(wr_v), .i_wr_slot(wr_slot), .i_wr_beat(wr_beat), .i_wr_data(wr_d), .o_wr_ready(wr_rdy), .o_wr_busy(wr_busy),
        .i_clk(clk), .i_rst_n(rst_n), .i_rq_valid(rq_v), .i_rq_hdr(rq_hdr), .i_rq_now(rq_now), .i_rq_lba(rq_lba),
        .i_rq_slot(rq_slot), .o_rq_ready(rq_rdy), .i_flush(flush), .i_recheck(recheck), .o_present(present),
        .o_asked(asked), .o_read(nread), .i_play(play), .i_fast(fast), .o_dl_valid(dl_v), .o_dl_hdr(dl_hdr),
        .o_dl_lba(dl_lba), .o_dl_slot(dl_slot), .o_dl_err(dl_err), .o_late(late), .i_ch_valid(ch_v), .i_ch_slot(ch_slot),
        .i_ch_ofs(ch_ofs), .i_ch_len(ch_len), .o_ch_ready(ch_rdy), .i_ch_stop(ch_stop), .o_ch_valid(ch_dv), .o_ch_data(ch_d),
        .o_ch_last(ch_last), .i_ch_ready(ch_r), .o_err(buf_err), .o_disc_req(d_req), .o_disc_hdr(d_hdr), .o_disc_lba(d_lba),
        .o_disc_rst_n(d_rst_n), .i_disc_present(d_present), .i_disc_valid(d_valid), .i_disc_data(d_data), .i_disc_busy(d_busy),
        .i_disc_err(d_err), .o_araddr(araddr), .o_arid(arid), .o_arlen(arlen), .o_arvalid(arvalid), .i_arready(arready),
        .i_rdata(rdata), .i_rid(rid[4:0]), .i_rresp(rresp), .i_rlast(rlast), .i_rvalid(rvalid), .o_rready(rready),
        .o_awaddr(awaddr), .o_awlen(awlen), .o_awvalid(awvalid), .i_awready(awready), .o_wdata(wdata), .o_wlast(wlast),
        .o_wvalid(wvalid), .i_wready(wready), .i_bresp(bresp), .i_bvalid(bvalid), .o_bready(bready));
    ss_axi_hp_model #(.BASE(32'h0260_0000)) u_mem (
        .i_clk(clk), .i_rst_n(rst_n), .i_araddr(araddr), .i_arid({1'b0, arid}), .i_arlen(arlen), .i_arsize(2'b11),
        .i_arburst(2'b01), .i_arvalid(arvalid), .o_arready(arready), .o_rdata(rdata), .o_rid(rid), .o_rresp(rresp),
        .o_rlast(rlast), .o_rvalid(rvalid), .i_rready(rready), .i_awaddr(awaddr), .i_awid(6'd0), .i_awlen(awlen),
        .i_awsize(2'b11), .i_awburst(2'b01), .i_awvalid(awvalid), .o_awready(awready), .i_wdata(wdata), .i_wid(6'd0),
        .i_wstrb(8'hFF), .i_wlast(wlast), .i_wvalid(wvalid), .o_wready(wready), .o_bid(bid), .o_bresp(bresp),
        .o_bvalid(bvalid), .i_bready(bready));

    //------------------------------------------------------------------ The host
    logic        q_req = 1'b0, q_we = 1'b0;
    logic [19:0] q_ofs = '0;
    logic [3:0]  q_be = '0;
    logic [31:0] q_d = '0;
    wire         q_ack, q_irq;
    wire  [31:0] q_q;
    ss_cdblock #(.FIRMWARE(1'b1)) u_host (
        .i_clk(clk), .i_ce(1'b0), .i_rst_n(rst_n), .i_cd_on(cd_on), .i_req(q_req), .i_ofs(q_ofs), .i_we(q_we), .i_be(q_be),
        .i_wdat(q_d), .o_ready(q_ack), .o_rdat(q_q), .o_irq(q_irq), .o_fw_cmd(h_cmd), .o_fw_cr(h_cr), .i_fw_set(h_set),
        .i_fw_resp(h_resp), .i_fw_peri(h_peri), .i_fw_cr(f_cr), .i_fw_hirq(h_hirq), .i_rd_more(h_more), .i_rd_valid(h_rv),
        .i_rd_data(h_rd), .o_rd_take(h_take), .o_wr_valid(h_wv), .o_wr_data(h_wd), .i_wr_ready(h_wr));

    // The SCU's cycle: the request until the clock after ready. be 1111: a longword
    task automatic cyc(input bit w, input logic [19:0] a, input logic [3:0] be, input logic [31:0] d, output logic [31:0] q);
        q_req <= 1'b1; q_we <= w; q_ofs <= a; q_be <= be; q_d <= d;
        do @(posedge clk); while (!q_ack);
        q = q_q;
        q_req <= 1'b0;
        @(posedge clk);
    endtask
    task automatic put(input logic [7:0] a, input int v);
        automatic logic [31:0] q;
        cyc(1, {12'h900, a}, 4'b1100, {16'(v), 16'hDEAD}, q);
    endtask
    task automatic get(input logic [7:0] a, output logic [15:0] v);
        automatic logic [31:0] q;
        cyc(0, {12'h900, a}, 4'b1100, 0, q);
        v = q[31:16];
    endtask
    function automatic logic [31:0] crc(input logic [31:0] c, input logic [15:0] w);
        for (int i = 15; i >= 0; i--) begin
            automatic int k = (i >= 8) ? 23 - i : 7 - i;        // The high byte first, each from bit 0
            c = (c >> 1) ^ ((c[0] ^ w[k]) ? 32'hEDB8_8320 : 32'd0);
        end
        return c;
    endfunction

    string  h_line = "";
    bit     h_go = 0;
    longint clocks = 0;
    always @(posedge clk) clocks <= clocks + 1;
    function automatic logic [15:0] pat(input int k, input int i); return 16'(k * (i + 1) + (i >> 3)); endfunction
    initial forever begin
        automatic int a, b, c, d, n, k;
        automatic logic [15:0] v [5];
        automatic logic [31:0] q, sum;
        automatic longint t;
        automatic string s;
        while (!h_go) @(posedge clk);
        h_go = 0;
        s = "";
        if ($sscanf(h_line, "!cr %x %x %x %x", a, b, c, d) == 4) begin
            put(8'h18, a); put(8'h1C, b); put(8'h20, c); put(8'h24, d);
            t = clocks;
            do get(8'h08, v[4]); while (!v[4][0] && clocks - t < 3_000_000);
            t = clocks - t;
            for (int i = 0; i < 4; i++) get(8'(8'h18 + 4 * i), v[i]);
            s = $sformatf("%04x%04x%04x%04x %04x %0d", v[0], v[1], v[2], v[3], v[4], t);
        end
        else if (h_line.substr(0, 3) == "!crs") begin
            for (int i = 0; i < 4; i++) get(8'(8'h18 + 4 * i), v[i]);
            get(8'h08, v[4]);
            s = $sformatf("%04x%04x%04x%04x %04x", v[0], v[1], v[2], v[3], v[4]);
        end
        else if ($sscanf(h_line, "!hirq %x", a) == 1) begin put(8'h08, a); s = "ok"; end
        else if ($sscanf(h_line, "!mask %x", a) == 1) begin
            put(8'h0C, a); get(8'h0C, v[0]); @(posedge clk);
            s = $sformatf("%04x %0d", v[0], q_irq);
        end
        else if ($sscanf(h_line, "!until %x %d", a, n) == 2) begin
            t = clocks;
            do get(8'h08, v[4]); while ((int'(v[4]) & a) != a && clocks - t < longint'(n));
            s = $sformatf("%04x", v[4]);
        end
        else if ($sscanf(h_line, "!run %d", n) == 1) begin repeat (n) @(posedge clk); s = "ok"; end
        else if ($sscanf(h_line, "!rd %d", n) == 1 || $sscanf(h_line, "!rdl %d", n) == 1) begin
            sum = '1; k = 0;
            for (int i = 0; i < n; i++) begin
                if (h_line[3] == "l") begin
                    if (i[0] == 1'b0) cyc(0, 20'h98000, 4'b1111, 0, q);
                    v[0] = i[0] ? q[15:0] : q[31:16];
                end
                else begin
                    cyc(0, 20'h98000 + (i[0] ? 20'd2 : 20'd0), i[0] ? 4'b0011 : 4'b1100, 0, q);
                    v[0] = i[0] ? q[15:0] : q[31:16];
                end
                sum = crc(sum, v[0]);
                if (i < 6) s = {s, $sformatf(" %04x", v[0])};
            end
            s = $sformatf("%0d %08x%s", n, ~sum, s);
        end
        else if ($sscanf(h_line, "!wr %d %d", n, k) == 2 || $sscanf(h_line, "!wrl %d %d", n, k) == 2) begin
            for (int i = 0; i < n; i++)
                if (h_line[3] != "l") cyc(1, 20'h98000, 4'b1100, {pat(k, i), 16'hDEAD}, q);
                else if (i[0]) cyc(1, 20'h98000, 4'b1111, {pat(k, i - 1), pat(k, i)}, q);
            s = "ok";
        end
        else if ($sscanf(h_line, "!off %d", n) == 1) begin
            cd_on <= 1'b0; repeat (n) @(posedge clk); cd_on <= 1'b1; @(posedge clk); s = "ok";
        end
        else s = "?";
        $fwrite(OUT, "%s\n", s); $fflush(OUT);
        @(posedge clk);
        open <= 0;
    end

    //------------------------------------------------------------------ The disc
    logic [7:0] img [1 << 23];                  // 8 MB
    int         img_n = 0;
    int     gap = 4, bad_n = 0, bad_k = 0;      // bad_n sectors fail, after bad_k good ones
    bit     card = 0;
    int     d_left = 0, d_gap = 0, d_setup = 0;
    longint d_at = 0;
    bit     d_bad = 0;
    always @(posedge clk) begin
        d_valid <= 1'b0;
        if (!d_rst_n || !card) begin d_present <= 1'b0; d_busy <= 1'b0; d_setup <= 3000; d_left <= 0; d_err <= 1'b0; end
        else if (d_setup > 0) begin d_setup <= d_setup - 1; if (d_setup == 1) d_present <= 1'b1; end
        else if (d_req) begin
            d_busy <= 1'b1; d_err <= 1'b0; d_gap <= 50;
            d_left <= d_hdr ? 512 : 2352;
            d_at   <= d_hdr ? 0 : 512 + 2560 * longint'(d_lba);
            d_bad  <= 0;
            if (!d_hdr && !rq_none) begin
                if (bad_k > 0) bad_k <= bad_k - 1; else if (bad_n > 0) begin bad_n <= bad_n - 1; d_bad <= 1; end
            end
        end
        else if (d_busy) begin
            if (d_gap > 0) d_gap <= d_gap - 1;
            else if (d_bad && d_left < 1000) begin d_err <= 1'b1; d_busy <= 1'b0; end
            else if (d_left == 0) d_busy <= 1'b0;
            else begin
                d_valid <= 1'b1; d_data <= d_at < longint'(img_n) ? img[d_at[22:0]] : 8'h00;
                d_at <= d_at + 1; d_left <= d_left - 1; d_gap <= gap - 1;
            end
        end
    end
    wire rq_none = bad_n == 0;

    //------------------------------------------------------------------ The audio
    int  t_smp = 0, f_audio = 0;
    always @(posedge clk) begin
        t_smp <= (t_smp == SAMPLE - 1) ? 0 : t_smp + 1;
        smp   <= t_smp == 0;
        if (cdda_ce && f_audio != 0) $fwrite(f_audio, "%c%c%c%c", cdda_l[7:0], cdda_l[15:8], cdda_r[7:0], cdda_r[15:8]);
    end

    //------------------------------------------------------------------ The console
    string line = "";
    int    at = 0, got, n1, n2, quiet = 0;
    always @(posedge clk) begin
        if (o_v) begin
            $fwrite(OUT, "%c", o_d);
            if (o_d == 8'h0A) begin $fflush(OUT); open <= 0; end
        end
        if (rst_n && !open && !o_v) begin
            got = $fgets(line, IN);
            if (got == 0) begin
                if (f_audio != 0) $fclose(f_audio);
                if (buf_err || u_mem.n_bad + u_mem.n_proto != 0) $display("MEMORY %b %0d %0d", buf_err, u_mem.n_bad, u_mem.n_proto);
                $finish;
            end
            else if (line[0] == "!") begin
                if      ($sscanf(line, "!card %d", n1) == 1) card <= n1 != 0;
                else if ($sscanf(line, "!bad %d %d", n1, n2) == 2) begin bad_n <= n1; bad_k <= n2; end
                else if ($sscanf(line, "!gap %d", n1) == 1) gap <= n1;
                else begin h_line = line; h_go = 1; open <= 1; at <= 0; end
                if (!h_go) begin $fwrite(OUT, "%s", line); $fflush(OUT); end
            end
            else begin open <= 1; at <= 0; t_v <= 1'b1; t_d <= line[0]; end
        end
        else if (t_v && t_r) begin
            at <= at + 1;
            t_v <= at + 1 < line.len();
            t_d <= line[at + 1];
        end
        quiet <= (o_v || !open) ? 0 : quiet + 1;
        if (quiet == 40_000_000) begin $display("HANG after %s", line); $finish; end
        if (status[31:24] == 8'hEE) begin $display("EXCEPTION %08x", status); $finish; end
    end

    string s;
    int    f;
    initial begin
        if (!$value$plusargs("HEX=%s", s)) $fatal(1, "+HEX=");
        #1 $readmemh(s, dut.mem);
        if ($value$plusargs("IMG=%s", s)) begin
            f = $fopen(s, "rb");
            if (f == 0) $fatal(1, "no %s", s);
            img_n = $fread(img, f); $fclose(f);
            card = 1;
        end
        if ($value$plusargs("AUDIO=%s", s)) f_audio = $fopen(s, "wb");
        repeat (10) @(posedge clk);
        open <= 0;
        @(posedge clk) rst_n <= 1'b1;
    end
endmodule
`default_nettype wire
