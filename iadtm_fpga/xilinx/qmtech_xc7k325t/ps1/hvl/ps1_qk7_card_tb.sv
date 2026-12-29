//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ps1_qk7_card_tb.sv
//  Module:      ps1_qk7_card_tb
//  Description:
//      The bench for ps1_qk7_card and ps1_qk7_save, with the real ps1_memory_card and a
//      modelled SD card (+SD=<image>, +sd_v1 for a byte-addressed one). The console's side is
//      a task that writes sectors over the controller port, at a faster clock than a game's.
//      The image has a file for the DDR, the memory card's file (unless +NOFILE) and random
//      bytes for a disc (from block +DISC=n). Checked: the load; disc sectors asked for while
//      sectors are written, every byte; after each part the whole SD card, the file against
//      the memory card and the rest against the image; that only the changed blocks are
//      written; SW2 with a save waiting, inside a save and inside a disc sector; a sector
//      written again while its block is being saved; a write the SD card refuses once, and
//      always; no file.
//  Date:        2026-12-29
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ps1_qk7_card_tb;
    localparam logic [31:0] SAVE_ADR = 32'h0200_0000, FILE_ADR = 32'h0120_0000;
    logic clk = 1'b0, sys_rst_n = 1'b0;
    always #14.77 clk = !clk;

    wire         cs, sclk, mosi, miso, ld_rst_n, boot, we, own, loaded, none, wrong, ld_err;
    wire         mwr, wr, valid, pend, busy, sv_err, present, d_valid, d_busy, d_err, dat, ack_n;
    wire  [31:0] wadr;
    wire  [7:0]  wdat, count, data;
    wire  [15:0] madr, mdat, mrdat;
    wire  [9:0]  wr_sector;
    logic        att_n = 1'b1, sck = 1'b1, cmd = 1'b1, req = 1'b0, hdr = 1'b0;
    logic [19:0] lba = '0;
    int          reads, bad_adr, writes;
    wire         ps1_rst_n = sys_rst_n && boot;

    ps1_qk7_card #(.QUIET(15)) dut (
        .i_clk(clk), .i_sys_rst_n(sys_rst_n), .i_ps1_rst_n(ps1_rst_n), .i_ddr_busy(1'b0), .i_wr_busy(1'b0),
        .o_ld_rst_n(ld_rst_n), .o_boot(boot), .o_cs(cs), .o_sclk(sclk), .o_mosi(mosi), .i_miso(miso),
        .o_we(we), .o_wadr(wadr), .o_wdat(wdat), .o_ld_own(own), .o_ld_loaded(loaded), .o_ld_none(none),
        .o_ld_wrong(wrong), .o_ld_err(ld_err), .o_ld_err_code(), .o_madr(madr), .o_mwr(mwr), .o_mdat(mdat),
        .i_mrdat(mrdat), .i_wr(wr), .i_wr_sector(wr_sector), .o_sv_valid(valid), .o_sv_pend(pend),
        .o_sv_busy(busy), .o_sv_err(sv_err), .o_sv_count(count), .o_disc_present(present), .i_disc_req(req),
        .i_disc_hdr(hdr), .i_disc_lba(lba), .o_disc_valid(d_valid), .o_disc_data(data), .o_disc_busy(d_busy),
        .o_disc_err(d_err), .o_disc_err_code(), .o_disc_v2(), .o_disc_hc());
    ps1_memory_card u_mc (
        .i_clk(clk), .i_rst_n(ps1_rst_n), .i_present(valid), .i_att_n(att_n), .i_sck(sck), .i_cmd(cmd),
        .o_dat(dat), .o_ack_n(ack_n), .i_b_adr(madr), .i_b_we(mwr), .i_b_wdat(mdat), .o_b_rdat(mrdat),
        .o_wr(wr), .o_wr_sector(wr_sector));
    zedboard_sd_card_model card (.i_cs(cs), .i_sclk(sclk), .i_mosi(mosi), .o_miso(miso),
        .o_reads(reads), .o_bad_adr(bad_adr), .o_writes(writes));

    int checks = 0, fails = 0;
    task automatic check(input string what, input bit ok);
        checks++;
        if (!ok) begin fails++; if (fails < 20) $display("FAIL: %s at %0t", what, $time); end
    endtask

    //-----------------------------------------------------------------------------------
    // The image as it was, and the loader's bytes
    //-----------------------------------------------------------------------------------
    bit [7:0]  orig [longint];
    longint    save_blk = 0, file_blk = 0, disc_blk = 0;
    int        file_len = 0, file_bytes = 0, file_bad = 0;
    bit        nofile;
    logic [255:0] touched = '0;                 // Blocks the console has written
    function automatic int le32(input longint a);
        return {orig[a + 3], orig[a + 2], orig[a + 1], orig[a]};
    endfunction
    always @(posedge clk) if (we) begin
        file_bytes++;
        if (wadr < FILE_ADR || wadr >= FILE_ADR + 32'(file_len)
            || wdat != orig[file_blk * 512 + longint'(wadr - FILE_ADR)]) file_bad++;
    end
    int        again = 0;                       // Sectors written to the block being saved
    logic      wr_q = 1'b0;
    always @(posedge clk) begin
        wr_q <= wr;
        if (wr) touched[wr_sector[9:2]] <= 1'b1;
        if (wr && !wr_q && busy && dut.u_save.r_n == wr_sector[9:2]) again++;
    end

    // The pins change hands only between the disc reader's commands
    logic img_q = 1'b0;
    always @(posedge clk) begin
        img_q <= own || busy;
        if ((own || busy) && !img_q) check("the disc reader left the card first", dut.w_parked && dut.w_dc_cs);
        if (own && busy) check("the loader and a save together", 1'b0);
    end

    // Bytes on the SD card that are wrong: the file against the memory card, the rest as it was
    function automatic int card_bad();
        card_bad = 0;
        foreach (card.img[a])
            if (!nofile && a >= save_blk * 512 && a < (save_blk + 256) * 512) begin
                automatic int o = int'(a - save_blk * 512);
                if (card.img[a] != (o[0] ? u_mc.r_mem[o / 2][7:0] : u_mc.r_mem[o / 2][15:8])) card_bad++;
            end else if (card.img[a] != orig[a]) card_bad++;
    endfunction
    task automatic saved(input string what);
        automatic int t = 0;
        while (pend && t < 40_000_000) begin @(posedge clk); t++; end
        check({what, ": the SD card"}, !pend && !sv_err && valid && card_bad() == 0);
    endtask

    //-----------------------------------------------------------------------------------
    // The console: sectors to the memory card, sectors from the disc
    //-----------------------------------------------------------------------------------
    task automatic byte_io(input logic [7:0] d, output logic [7:0] q);
        for (int i = 0; i < 8; i++) begin
            sck <= 1'b0; cmd <= d[i];
            repeat (8) @(posedge clk);
            sck <= 1'b1; q[i] = dat;
            repeat (8) @(posedge clk);
        end
    endtask
    task automatic write_sector(input logic [9:0] s, input logic [7:0] want = 8'h47);
        logic [7:0] q, d, sum;
        att_n <= 1'b0; repeat (20) @(posedge clk);
        byte_io(8'h81, q); byte_io(8'h57, q); byte_io(8'h00, q); byte_io(8'h00, q);
        byte_io({6'd0, s[9:8]}, q); byte_io(s[7:0], q);
        sum = {6'd0, s[9:8]} ^ s[7:0];
        for (int i = 0; i < 128; i++) begin d = 8'($urandom); sum ^= d; byte_io(d, q); end
        byte_io(sum, q); byte_io(8'h00, q); byte_io(8'h00, q); byte_io(8'h00, q);
        check("a write's end byte", q == want);
        att_n <= 1'b1; repeat (20) @(posedge clk);
    endtask

    int      n_got = 0, n_bad = 0, t_alone = 0, t_shared = 0;
    longint  from;
    always @(posedge clk) if (d_valid) begin
        if (data != orig[from + n_got]) n_bad++;
        n_got++;
    end
    task automatic ask(input int s);
        @(posedge clk);
        from = (disc_blk + 1 + 5 * longint'(s)) * 512; n_got = 0; n_bad = 0;
        req <= 1'b1; hdr <= 1'b0; lba <= 20'(s);
        @(posedge clk); req <= 1'b0;
    endtask
    task automatic sector(input int s);
        automatic int t = 0;
        automatic bit shared = 0;
        ask(s);
        while (n_got < 2352 && t < 20_000_000) begin @(posedge clk); t++; if (busy) shared = 1; end
        while (d_busy) @(posedge clk);
        check($sformatf("disc sector %0d", s), n_got == 2352 && n_bad == 0 && !d_err);
        if (shared) begin if (t > t_shared) t_shared = t; end
        else if (t > t_alone) t_alone = t;
    endtask

    logic [15:0] was_mem [0:65535];             // The memory card at SW2
    task automatic sw2;
        for (int i = 0; i < 65536; i++) was_mem[i] = u_mc.r_mem[i];
        sys_rst_n <= 1'b0; repeat (40) @(posedge clk); sys_rst_n <= 1'b1;
    endtask
    // After a load: the DDR's file, and the memory card equal to what the SD card has, and to
    // what it was before SW2 (kept)
    task automatic started(input string what, input int was, input bit kept = 1'b1);
        @(posedge clk);
        wait (boot && sys_rst_n);
        repeat (10) @(posedge clk);
        check({what, ": loaded"}, loaded && !ld_err && file_bytes - was == file_len && file_bad == 0);
        check({what, ": the memory card"}, valid == !nofile && !sv_err && card_bad() == 0);
        if (kept) begin
            automatic int lost = 0;
            for (int i = 0; i < 65536; i++) if (u_mc.r_mem[i] != was_mem[i]) lost++;
            check({what, ": nothing lost"}, lost == 0);
        end
    endtask

    initial begin
        automatic int f0, w0;
        automatic logic [15:0] m;
        nofile = $test$plusargs("NOFILE") != 0;
        if (!$value$plusargs("DISC=%d", disc_blk)) $fatal(1, "need +SD= and +DISC=");
        #1;
        foreach (card.img[a]) orig[a] = card.img[a];
        for (int i = 0; i < int'(orig[16]); i++)
            if (le32(32 + 16 * i) == SAVE_ADR) save_blk = le32(40 + 16 * i);
            else begin file_blk = le32(40 + 16 * i); file_len = (le32(36 + 16 * i) + 511) / 512 * 512; end
        check("the image's files", file_blk > 0 && (save_blk > 0) == !nofile);
        repeat (20) @(posedge clk);
        sys_rst_n <= 1'b1;
        started("the first start", 0, 1'b0);
        for (int i = 0; i < 6; i++) sector(i);
        check("nothing written yet", writes == 0);

        if (nofile) begin                       // No memory card, and no write to the SD card
            write_sector(10'd5, 8'hFF);
            for (int i = 0; i < 20; i++) sector(i);
            check("no file: nothing written", writes == 0 && !pend && card_bad() == 0);
        end else begin
            // A game's save: some sectors in a row, then the directory's; only their blocks go
            touched = '0;
            for (int i = 0; i < 24; i++) write_sector(10'(10'h2C3 + i));
            write_sector(10'd3);
            saved("a save");
            check("only the changed blocks", writes == $countones(touched) && int'(count) == writes);

            // Disc sectors all the time, writes now and then; every address bit
            fork
                for (int i = 0; i < 60; i++) sector($urandom_range(180));
                begin
                    for (int i = 0; i < 10; i++) write_sector(10'(1 << i));
                    write_sector(10'd0); write_sector(10'h3FF);
                    for (int i = 0; i < 12; i++) begin
                        write_sector(10'($urandom));
                        repeat ($urandom_range(150000)) @(posedge clk);
                    end
                end
            join
            saved("with the disc");

            // A sector written again while its block is being saved: the write starts before the
            // save does, so that it ends inside it. The save's quiet time is 32,768 clocks here
            again = 0;
            for (int i = 0; i < 10; i++) begin
                write_sector(10'h155);
                repeat (16000 + 1600 * i + $urandom_range(1500)) @(posedge clk);
                write_sector(10'(10'h154 + i % 4));
                saved("written again");
            end
            check("written again inside a save", again >= 4);

            // SW2 with a save waiting; the load must bring the new contents back
            f0 = file_bytes; w0 = writes;
            write_sector(10'h0A7); write_sector(10'h2F1);
            m = u_mc.r_mem[{10'h2F1, 6'd9}];
            check("it waits", pend && !busy && writes == w0);
            sw2();
            started("SW2 with a save waiting", f0);
            check("saved before the load", writes == w0 + 2 && u_mc.r_mem[{10'h2F1, 6'd9}] == m);

            // SW2 inside a save, with a disc sector asked for
            f0 = file_bytes; w0 = writes;
            for (int i = 0; i < 6; i++) write_sector(10'(10'h111 * (i % 4) + 16 * i));
            wait (busy); ask(7); repeat (6000) @(posedge clk);
            sw2();
            started("SW2 inside a save", f0);
            check("all of it saved", writes == w0 + 6);

            // SW2 inside a disc sector, a save waiting
            f0 = file_bytes; w0 = writes;
            write_sector(10'h3C0);
            ask(8); wait (n_got == 700);
            sw2();
            started("SW2 inside a disc sector", f0);
            check("saved then too", writes == w0 + 1);

            // The same with no save, which would have kept the loader waiting by itself
            f0 = file_bytes; w0 = writes;
            ask(9); wait (n_got == 300);
            sw2();
            started("SW2 inside a disc sector, no save", f0);
            check("nothing to save", writes == w0);
            for (int i = 20; i < 24; i++) sector(i);

            // Two refusals, then the SD card takes it
            w0 = writes;
            card.wrerr = 1;
            write_sector(10'h222);
            repeat (2) begin wait (busy); wait (!busy); end
            card.wrerr = 0;
            saved("after two refusals");
            check("written once", writes == w0 + 1);

            // It refuses for good: the memory card goes, the disc still reads; SW2 starts afresh
            f0 = file_bytes; w0 = writes;
            card.wrerr = 1;
            write_sector(10'h223);
            wait (sv_err);
            repeat (10) @(posedge clk);
            check("given up", !valid && writes == w0);
            for (int i = 30; i < 33; i++) sector(i);
            write_sector(10'h224, 8'hFF);
            repeat (100000) @(posedge clk);
            check("nothing tried any more", !pend && !busy && writes == w0);
            card.wrerr = 0;
            sw2();
            started("after giving up", f0, 1'b0);
            write_sector(10'h225);
            saved("and it saves again");
        end
        check("aligned addresses", bad_adr == 0);
        $display("%0d sectors written to a block being saved", again);
        $display("a disc sector: at most %0.2f ms alone, %0.2f ms around a save; %0d blocks read, %0d written",
                 t_alone * 29.54e-6, t_shared * 29.54e-6, reads, writes);
        $display("%s: ps1_qk7_card_tb, %0d checks, %0d failed", fails ? "FAIL" : "PASS", checks, fails);
        if (fails) $fatal(1, "failed");
        $finish;
    end
    initial begin #20s; $display("FAIL: ps1_qk7_card_tb, no end"); $fatal(1, "timeout"); end
endmodule
`default_nettype wire
