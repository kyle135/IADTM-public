//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sgi_sd_disk_tb.sv
//  Module:      sgi_sd_disk_tb
//  Description:
//      sgi_sd_disk with the card model: starts with no card, puts one in, checks its size,
//      then reads and writes random blocks against a copy with pauses on the block port,
//      among them reads that arrive damaged, writes the card refuses and a card pulled out
//      and put back during a block. At the end the card must hold what the copy holds.
//      +verilator+seed+<n> +COUNT=<blocks> +V1 (an old byte-addressed card)
//
//  Date:        2026-12-22
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module sgi_sd_disk_tb;
    localparam int BLOCKS = 4096;
    logic        clk = 1'b0, rst_n = 1'b0;
    always #20 clk = ~clk;

    logic        present, busy, retry, req = 1'b0, we = 1'b0, ack, rvalid, rready = 1'b0, wvalid = 1'b0, wready;
    logic [31:0] blocks, lba = '0;
    logic [7:0]  rdata, wdata = '0;
    wire         cs_n, sclk, mosi, miso;

    sgi_sd_disk #(.BUSY_BYTES(2000)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .o_present(present), .o_blocks(blocks), .o_busy(busy), .o_retry(retry),
        .i_blk_req(req), .i_blk_we(we), .i_blk_lba(lba), .o_blk_ack(ack),
        .o_blk_rvalid(rvalid), .o_blk_rdata(rdata), .i_blk_rready(rready),
        .i_blk_wvalid(wvalid), .i_blk_wdata(wdata), .o_blk_wready(wready),
        .o_sd_cs_n(cs_n), .o_sd_sclk(sclk), .o_sd_mosi(mosi), .i_sd_miso(miso));
    sgi_sd_card_model #(.BLOCKS(BLOCKS)) card (.i_cs_n(cs_n), .i_sclk(sclk), .i_mosi(mosi), .o_miso(miso));

    logic [7:0] copy [0:BLOCKS*512-1];
    int         errors = 0, count = 60, n_retry = 0, n_pull = 0;
    logic       retry_q = 1'b0;
    always @(posedge clk) begin retry_q <= retry; if (retry && !retry_q) n_retry++; end

    task automatic check(input logic ok, input string what);
        if (!ok) begin errors++; if (errors < 10) $display("FAIL %s", what); end
    endtask

    task automatic block(input logic w, input int k);
        int pause, gap;
        pause = $urandom_range(3) == 0 ? 6 : 0;
        req <= 1'b1; we <= w; lba <= k;
        do @(posedge clk); while (!ack);
        req <= 1'b0; lba <= $urandom;
        for (int i = 0; i < 512; i++) begin
            // wvalid and rready stay up between bytes with no gap: each is assigned once a clock,
            // as two assignments in one time step came out in the wrong order in Verilator 5.052
            gap = $urandom_range(pause);
            if (gap != 0) begin wvalid <= 1'b0; rready <= 1'b0; end
            repeat (gap) @(posedge clk);
            if (w) begin
                wvalid <= 1'b1; wdata <= $urandom;
                do @(posedge clk); while (!wready);
                copy[k*512 + i] = wdata;
            end else begin
                rready <= 1'b1;
                do @(posedge clk); while (!rvalid);
                check(rdata === copy[k*512 + i], $sformatf("block %0d byte %0d: %h, expected %h", k, i, rdata, copy[k*512 + i]));
            end
        end
        wvalid <= 1'b0; rready <= 1'b0;
    endtask

    // A hang is a failure (a run takes well under a second of simulated time)
    initial begin
        #5s;
        $display("RESULT: FAIL, stuck");
        $finish;
    end

    initial begin
        void'($value$plusargs("COUNT=%d", count));
        card.v1 = $test$plusargs("V1") != 0;
        for (int i = 0; i < BLOCKS*512; i++) begin copy[i] = 8'($urandom); card.mem[i] = copy[i]; end
        card.pulled = 1'b1;
        repeat (5) @(posedge clk);
        rst_n <= 1'b1;
        repeat (100000) @(posedge clk);
        check(!present, "a disk without a card");
        card.pulled = 1'b0;
        fork
            wait (present);
            #100ms;
        join_any
        check(present && blocks == BLOCKS, $sformatf("%0d blocks", blocks));
        if (!present) begin $display("RESULT: FAIL, no card"); $finish; end
        for (int n = 0; n < count; n++) begin
            automatic logic w = 1'($urandom_range(1));
            case ($urandom_range(7))
                0: card.bad_read = 1;
                1: card.bad_write = 1;
                2: fork begin
                       n_pull++;
                       repeat ($urandom_range(6000)) @(posedge clk);
                       card.pulled = 1'b1;
                       repeat (20000) @(posedge clk);
                       card.pulled = 1'b0;
                   end join_none
                default: ;
            endcase
            block(w, (n < 2) ? (n == 0 ? 0 : BLOCKS - 1) : $urandom_range(BLOCKS - 1));
            wait fork;
        end
        do @(posedge clk); while (busy);
        for (int i = 0; i < BLOCKS*512; i++) check(card.mem[i] === copy[i], $sformatf("card byte %0d", i));
        $display("[sgi_sd_disk_tb] %0d blocks, %0d sent and %0d written by the card, %0d retries, %0d pulls, %0d starts",
                 count, card.n_read, card.n_write, n_retry, n_pull, card.n_start);
        check(n_retry > 0 && card.n_read > 0 && card.n_write > 0, "nothing tested");
        $display("RESULT: %s, %0d errors, %0d card errors", (errors == 0 && card.n_err == 0) ? "PASS" : "FAIL", errors, card.n_err);
        $finish;
    end
endmodule
`default_nettype wire
