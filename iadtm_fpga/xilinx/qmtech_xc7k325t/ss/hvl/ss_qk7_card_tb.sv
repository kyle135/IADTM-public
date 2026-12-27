//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_qk7_card_tb.sv
//  Module:      ss_qk7_card_tb
//  Description:
//      ss_qk7_card on a modelled card (+SD=<image>, +sd_v1 for an SDSC card): the image (a
//      file, backup RAM's file), then our test disc, whose first block is +DISC=<block>.
//        * the image's file reaches the DDR3 side, backup RAM's the memory, no more
//        * the disc's header and sectors, in order and at random, are the image's bytes while
//          the console writes backup RAM; the saves are on the card, only in their blocks,
//          and none begins inside a sector
//        * a sector asked for during a save comes after it
//        * SW2 inside a sector, with a save waiting: the save is written, the image read
//          again with it, and the disc goes on; the same with no save waiting
//        * the disc reader has left the card each time another module gets the pins
//        * a start over JTAG: the image isn't read, the disc is, nothing is saved
//      Prints how long sectors took.
//  Date:        2026-12-27
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ss_qk7_card_tb;
    localparam logic [31:0] SAVE_ADR = 32'h0230_0000;
    logic clk = 1'b0, rst_n = 1'b0, run = 1'b0, no_card = 1'b0;
    always #8.736 clk = !clk;                   // 57.23 MHz

    wire cs, sclk, mosi, miso, we, ld_busy, loaded, none, wrong, ld_err, bk_we, clean, pend, sv_busy, sv_err;
    wire present, valid, d_busy, d_err;
    wire [31:0] wadr;
    wire [7:0]  wdat, nblk, count, data;
    wire [2:0]  code;
    wire [13:0] bk_adr;
    wire [15:0] bk_wdat;
    logic [15:0] bk_rdat;
    logic dirty = 1'b0, cwr = 1'b0, req = 1'b0, hdr = 1'b0;
    logic [19:0] lba = '0;
    int reads, bad_adr, writes;

    ss_qk7_card #(.QUIET(14)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_run(run), .i_no_card(no_card), .o_cs(cs), .o_sclk(sclk),
        .o_mosi(mosi), .i_miso(miso), .o_we(we), .o_wadr(wadr), .o_wdat(wdat), .o_ld_busy(ld_busy),
        .o_ld_loaded(loaded), .o_ld_none(none), .o_ld_wrong(wrong), .o_ld_err(ld_err),
        .o_ld_err_code(code), .o_bk_adr(bk_adr), .o_bk_we(bk_we), .o_bk_wdat(bk_wdat),
        .i_bk_rdat(bk_rdat), .i_bk_dirty(dirty), .o_bk_clean(clean), .o_sv_nblk(nblk),
        .o_sv_pend(pend), .o_sv_busy(sv_busy), .o_sv_err(sv_err), .o_sv_count(count),
        .o_disc_present(present), .i_disc_rst_n(1'b1), .i_disc_req(req), .i_disc_hdr(hdr), .i_disc_lba(lba),
        .o_disc_valid(valid), .o_disc_data(data), .o_disc_busy(d_busy), .o_disc_err(d_err));
    zedboard_sd_card_model card (.i_cs(cs), .i_sclk(sclk), .i_mosi(mosi), .o_miso(miso),
        .o_reads(reads), .o_bad_adr(bad_adr), .o_writes(writes));

    int checks = 0, fails = 0;
    task automatic check(input string what, input bit ok);
        checks++;
        if (!ok) begin fails++; if (fails < 20) $display("FAIL: %s at %0t", what, $time); end
    endtask

    // Backup RAM, as ss_backup's
    logic [15:0] mem [16384];
    always @(posedge clk) begin
        bk_rdat <= mem[bk_adr];
        if (bk_we) mem[bk_adr] <= bk_wdat;
        if (cwr) dirty <= 1'b1; else if (clean) dirty <= 1'b0;
    end
    task automatic console_write(input int n);
        repeat (n) begin
            @(posedge clk); mem[$urandom_range(16383)] <= 16'($urandom); cwr <= 1'b1;
            @(posedge clk); cwr <= 1'b0;
        end
    endtask

    // The image as it was, and where things are in it
    bit [7:0] orig [longint];
    longint   save_blk = 0, file_blk = 0, file_len = 0, disc_blk;
    int       sectors, file_bytes = 0, file_bad = 0, leaks = 0;
    function automatic int le32(input longint a);
        return {orig[a + 3], orig[a + 2], orig[a + 1], orig[a]};
    endfunction
    always @(posedge clk) if (we) begin
        if (wadr >= SAVE_ADR) leaks++;
        else begin
            file_bytes++;
            if (wdat != orig[file_blk * 512 + longint'(wadr - 32'h0200_0000)]) file_bad++;
        end
    end
    // A save must not begin inside a sector
    logic sv_q = 1'b0;
    int   sv_t = 0, sv_max = 0;
    always @(posedge clk) begin
        if (sv_busy) sv_t++;
        else if (sv_q) begin if (sv_t > sv_max) sv_max = sv_t; sv_t = 0; end
        sv_q <= sv_busy; if (sv_busy && !sv_q) check("a save begins outside a sector", !d_busy); end

    // The pins change hands only once the disc reader has left the card
    logic img_q = 1'b0;
    always @(posedge clk) begin
        img_q <= dut.w_image;
        if (dut.w_image && !img_q) check("the disc reader left the card first", dut.w_parked);
    end

    int  n_got = 0, n_bad = 0;
    longint from;
    always @(posedge clk) if (valid) begin
        if (data != orig[from + n_got]) n_bad++;
        n_got++;
    end
    int  t_max = 0, t_save = 0, n_late = 0;
    task automatic ask(input bit h, input int s);
        @(posedge clk);
        from = h ? disc_blk * 512 : (disc_blk + 1 + 5 * longint'(s)) * 512;
        n_got = 0; n_bad = 0;
        req <= 1'b1; hdr <= h; lba <= 20'(s);
        @(posedge clk); req <= 1'b0;
    endtask
    task automatic sector(input bit h, input int s);
        automatic int t = 0, len = h ? 512 : 2352;
        automatic bit saved = 0;
        ask(h, s);
        while (n_got < len && t < 20_000_000) begin @(posedge clk); t++; if (sv_busy) saved = 1; end
        repeat (300) @(posedge clk);
        while (d_busy) @(posedge clk);
        check($sformatf("sector %0d", s), n_got == len && n_bad == 0 && !d_err);
        if (saved) begin n_late++; if (t > t_save) t_save = t; end
        else if (!h && t > t_max) t_max = t;
    endtask
    function automatic int card_bad();          // Backup RAM's blocks against the memory, the rest as it was
        card_bad = 0;
        for (longint a = 0; a < (disc_blk + 200) * 512; a++)
            if (a >= save_blk * 512 && a < (save_blk + 64) * 512) begin
                automatic int o = int'(a - save_blk * 512);
                if (card.img[a] != (o[0] ? mem[o / 2][7:0] : mem[o / 2][15:8])) card_bad++;
            end else if (card.img[a] != orig[a]) card_bad++;
    endfunction
    task automatic loaded_right(input string what, input int was);
        wait (loaded && !ld_busy);
        repeat (10) @(posedge clk);
        check({what, ": the file"}, file_bytes - was == (file_len + 511) / 512 * 512 && file_bad == 0 && leaks == 0);
        check({what, ": backup RAM"}, nblk == 64 && card_bad() == 0);
    endtask

    initial begin
        automatic int w0, f0, c0;
        automatic longint n;
        if (!$value$plusargs("DISC=%d", disc_blk)) $fatal(1, "need +SD= and +DISC=");
        #1;
        foreach (card.img[a]) orig[a] = card.img[a];
        for (int i = 0; i < 2; i++)
            if (le32(32 + 16 * i) == SAVE_ADR) save_blk = le32(40 + 16 * i);
            else begin file_blk = le32(40 + 16 * i); file_len = le32(36 + 16 * i); end
        sectors = le32(disc_blk * 512 + 12);
        check("the image has both files and a disc", save_blk > 0 && file_blk > 0 && sectors > 100);
        for (int i = 0; i < 16384; i++) mem[i] = 16'hDEAD;
        repeat (20) @(posedge clk);
        rst_n <= 1'b1; repeat (5) @(posedge clk); run <= 1'b1;
        loaded_right("the first load", 0);
        wait (present);
        sector(1'b1, 0);
        for (int i = 0; i < 12; i++) sector(1'b0, i);
        check("nothing written yet", writes == 0);

        // Sectors at random with the console writing now and then
        fork
            for (int i = 0; i < 45; i++) sector(1'b0, $urandom_range(sectors - 1));
            repeat (3) begin console_write(200); repeat (2_000_000) @(posedge clk); end
        join
        wait (!pend && !sv_busy && !dirty);
        check("the saves", count >= 2 && writes == 64 * int'(count) && !sv_err);
        check("the card after them", card_bad() == 0);
        // One asked for in the middle of a save
        console_write(5);
        wait (sv_busy); repeat (5000) @(posedge clk);
        sector(1'b0, sectors - 1);
        check("it waited", n_late > 0 && !sv_busy);

        // SW2 inside a sector, a save waiting
        c0 = count; w0 = writes; f0 = file_bytes;
        ask(1'b0, 77);
        wait (n_got == 700);
        console_write(20);
        repeat (20) @(posedge clk);
        run <= 1'b0; repeat (40) @(posedge clk); run <= 1'b1;
        wait (sv_busy); wait (!sv_busy);
        check("the save before the load", writes == w0 + 64 && int'(count) == c0 + 1 && file_bytes == f0);
        for (int i = 0; i < 16384; i++) mem[i] = 16'h0000;
        // The card has it: what comes back is checked against the card
        loaded_right("after SW2", f0);
        for (int i = 300; i < 304; i++) sector(1'b0, i);

        // SW2 inside a sector, no save waiting: the load itself must wait for the disc reader
        f0 = file_bytes; w0 = writes;
        ask(1'b0, 78);
        wait (n_got == 700);
        run <= 1'b0; repeat (40) @(posedge clk);
        for (int i = 0; i < 16384; i++) mem[i] = 16'h0000;
        run <= 1'b1;
        loaded_right("after SW2 with no save", f0);
        check("no save then", writes == w0);
        for (int i = 304; i < 308; i++) sector(1'b0, i);

        // Over JTAG
        run <= 1'b0; repeat (40) @(posedge clk);
        no_card <= 1'b1; run <= 1'b1; f0 = file_bytes; w0 = writes;
        repeat (2) @(posedge clk);
        check("not reading", !ld_busy);
        for (int i = 500; i < 504; i++) begin console_write(3); sector(1'b0, i); end
        check("JTAG: no load and no save", file_bytes == f0 && writes == w0 && !pend);
        check("aligned addresses", bad_adr == 0);
        $display("a sector: at most %0.2f ms; %0d asked for around a save, at most %0.2f ms; a save %0.2f ms; %0d blocks read, %0d written",
                 t_max * 17.472e-6, n_late, t_save * 17.472e-6, sv_max * 17.472e-6, reads, writes);
        $display("%s: ss_qk7_card_tb, %0d checks, %0d failed", fails ? "FAIL" : "PASS", checks, fails);
        if (fails) $fatal(1, "failed");
        $finish;
    end
    initial begin #3s; $display("FAIL: ss_qk7_card_tb, no end"); $fatal(1, "timeout"); end
endmodule
`default_nettype wire
