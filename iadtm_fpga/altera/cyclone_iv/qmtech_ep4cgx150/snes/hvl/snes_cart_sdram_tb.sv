// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// snes_cart_sdram against the board's checking SDRAM model, with the A-bus driven as snes drives
// it: the address changes only on master edges, at least 3 clocks apart except that one change
// may follow another a clock or two later (DMA taking the bus). Every word must be right 3
// master clocks after its address changed, when snes's DMA takes it; the model must see no
// timing or protocol violation, and refresh must keep up even with a FastROM read every 6 clocks.
module snes_cart_sdram_tb;
    localparam real T2 = 1.0e9 / (21.477272e6 * 2.0);     // i_clk2 period [ns]
    localparam int  DEADLINE = 3;                           // master clocks
    localparam int  WORDS = 1 << 21;

    logic clk = 1'b0, clk2 = 1'b0, rst_n = 1'b0, ph = 1'b0;
    logic rd_sel = 1'b0;
    logic [21:1] rd_word = '0;
    logic wr_tgl = 1'b0;
    logic [21:1] wr_word = '0;
    logic [15:0] wr_dat = '0;
    wire  [15:0] word;
    wire wr_ack, ready;
    wire sd_clk, sd_cke, sd_cs_n, sd_ras_n, sd_cas_n, sd_we_n, sd_dqm, sd_dq_oe;
    wire [1:0] sd_ba;
    wire [12:0] sd_a;
    wire [15:0] sd_dq_out, sd_dq_in;
    wire md_oe;
    int n_viol, n_act, n_read, n_write, n_ref, n_wbeat;
    int errors = 0, checks = 0;
    logic [15:0] written [int];

    // Both clocks from one process, so every flop sees the other domain's value from before the edge
    initial forever begin
        #(T2 / 2.0);
        clk2 = 1'b1;
        clk  = !clk;
        #(T2 / 2.0);
        clk2 = 1'b0;
    end
    always @(posedge clk) ph <= !ph;

    snes_cart_sdram dut (
        .i_clk2(clk2), .i_rst_n(rst_n), .i_ph(ph), .i_rd_sel(rd_sel), .i_rd_word(rd_word),
        .o_word(word), .i_wr_tgl(wr_tgl), .i_wr_word(wr_word), .i_wr_dat(wr_dat), .o_wr_ack(wr_ack),
        .o_ready(ready), .o_sd_clk(sd_clk), .o_sd_cke(sd_cke), .o_sd_cs_n(sd_cs_n),
        .o_sd_ras_n(sd_ras_n), .o_sd_cas_n(sd_cas_n), .o_sd_we_n(sd_we_n), .o_sd_dqm(sd_dqm),
        .o_sd_ba(sd_ba), .o_sd_a(sd_a), .o_sd_dq(sd_dq_out), .o_sd_dq_oe(sd_dq_oe),
        .i_sd_dq(sd_dq_in)
    );

    sdram_model #(.COL_BITS(9), .NAME("cart")) sdram (
        .clk(sd_clk), .cke(sd_cke), .cs_n(sd_cs_n), .ras_n(sd_ras_n), .cas_n(sd_cas_n), .we_n(sd_we_n),
        .ldqm(sd_dqm), .udqm(sd_dqm), .ba(sd_ba), .a(sd_a), .dq_in(sd_dq_out), .ctl_oe(sd_dq_oe),
        .dq_out(sd_dq_in), .dq_oe(md_oe), .n_viol(n_viol), .n_act(n_act), .n_read(n_read),
        .n_write(n_write), .n_ref(n_ref), .n_wbeat(n_wbeat)
    );

    // Bank 0, row = word[20:9], column = word[8:0]: the model's key is the word number
    function automatic logic [15:0] expect_word(input logic [21:1] w);
        int k = int'(w);
        return written.exists(k) ? written[k] : sdram.init_word(longint'(k));
    endfunction

    task automatic check(input bit ok, input string what);
        checks++;
        if (!ok) begin
            errors++;
            if (errors <= 10) $display("FAIL %s", what);
        end
    endtask

    task automatic write_word(input logic [21:1] w, input logic [15:0] d);
        @(posedge clk);
        wr_word <= w;
        wr_dat  <= d;
        wr_tgl  <= !wr_tgl;
        @(posedge clk);
        while (wr_ack != wr_tgl) @(posedge clk);
        written[int'(w)] = d;
    endtask

    // One run of A-bus changes. gap_min..gap_max master clocks apart; with short_pct percent of
    // them followed a clock or two later by another (never twice in a row).
    task automatic traffic(input int events, input int gap_min, input int gap_max, input int short_pct,
                           input int sel_pct, input int same_pct);
        int gap = 0;
        logic last_short = 1'b0;
        logic [21:1] cur = rd_word;
        logic cur_sel = rd_sel;
        int age = 0;
        for (int e = 0; e < events; ) begin
            @(posedge clk);
            // Check the word DEADLINE clocks after the change, on the edge after that
            age++;
            if (cur_sel && age == DEADLINE + 1) begin
                check(word == expect_word(cur), $sformatf("word %06x read %04x, want %04x, at %0t",
                                                           cur, word, expect_word(cur), $realtime));
            end
            if (gap > 0) begin
                gap--;
                continue;
            end
            // The next change
            if (!last_short && ($urandom_range(99) < short_pct)) begin
                gap = $urandom_range(2, 1) - 1;
                last_short = 1'b1;
            end
            else begin
                gap = $urandom_range(gap_max, gap_min) - 1;
                last_short = 1'b0;
            end
            cur_sel = ($urandom_range(99) < sel_pct);
            if ($urandom_range(99) < same_pct && written.num() != 0) begin
                int k;
                void'(written.first(k));
                repeat ($urandom_range(written.num() - 1)) void'(written.next(k));
                cur = 21'(k);
            end
            else cur = 21'($urandom_range(WORDS - 1));
            rd_sel  <= cur_sel;
            rd_word <= cur;
            age = 0;
            e++;
        end
        // Let the last one finish
        repeat (DEADLINE + 2) @(posedge clk);
    endtask

    initial begin
        realtime t0;
        int ref0;
        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        wait (ready);
        check(n_viol == 0, "initialisation without violations");

        // Loader writes, then reads of them
        for (int i = 0; i < 256; i++) write_word(21'($urandom_range(WORDS - 1)), 16'($urandom));
        write_word(21'h000000, 16'hA55A);
        write_word(21'h1FFFFF, 16'h5AA5);
        check(n_wbeat == 258, $sformatf("258 write beats, saw %0d", n_wbeat));
        // A word held for the bus, then written: the new value has to show with no address change
        @(posedge clk);
        rd_sel  <= 1'b1;
        rd_word <= 21'h012345;
        repeat (8) @(posedge clk);
        check(word == expect_word(21'h012345), "a word read before it is written");
        write_word(21'h012345, 16'hC0DE);
        repeat (8) @(posedge clk);
        check(word == 16'hC0DE, $sformatf("the same word after writing it reads %04x, want c0de", word));
        traffic(4000, 6, 12, 0, 100, 60);

        // Bus-like traffic: CPU cycles of 6, 8 and 12 clocks, DMA taking the bus, ROM and not
        traffic(200000, 3, 12, 10, 80, 10);
        // Every short gap there is
        traffic(100000, 3, 4, 30, 100, 0);

        // FastROM reads back to back for 30 refresh intervals: refresh has to keep up
        t0 = $realtime;
        ref0 = n_ref;
        traffic(4 * 30 * 7800 / 280, 6, 6, 0, 100, 0);
        check((n_ref - ref0) >= int'(($realtime - t0) / 7800.0) - 1,
              $sformatf("%0d refreshes in %0.0f ns of FastROM reads", n_ref - ref0, $realtime - t0));
        // With the bus idle too
        t0 = $realtime;
        ref0 = n_ref;
        rd_sel <= 1'b0;
        repeat (int'(30 * 7800 / 46.56)) @(posedge clk);
        check((n_ref - ref0) >= int'(($realtime - t0) / 7800.0) - 1,
              $sformatf("%0d refreshes in %0.0f ns idle", n_ref - ref0, $realtime - t0));

        check(n_viol == 0, $sformatf("no SDRAM violations, saw %0d", n_viol));
        $display("snes_cart_sdram_tb: %0d ACTIVE, %0d READ, %0d WRITE, %0d REFRESH", n_act, n_read,
                 n_write, n_ref);
        if (errors != 0) $fatal(1, "snes_cart_sdram_tb: %0d of %0d checks failed", errors, checks);
        $display("PASS snes_cart_sdram_tb: %0d checks", checks);
        $finish;
    end
endmodule
`default_nettype wire
