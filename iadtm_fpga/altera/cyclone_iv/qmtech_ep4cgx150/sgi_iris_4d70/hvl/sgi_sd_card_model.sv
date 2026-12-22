//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sgi_sd_card_model.sv
//  Module:      sgi_sd_card_model
//  Description:
//      A microSD card in SPI mode for the benches of sgi_sd_disk: reads and writes single
//      blocks of mem, which the bench fills. SDHC, or with v1 = 1 an old byte-addressed card
//      that does not know CMD8. Mode 0. It checks CMD0's and CMD8's CRC, and once CMD59 has
//      turned CRCs on, every command's and every written block's. It answers nothing until it
//      has had 74 clocks unselected.
//
//      Faults, one at a time, each counted down once: bad_read sends a block with one bit
//      wrong, bad_write refuses a block. pulled = 1 takes the card out; it needs a new start
//      when it is back. n_err counts what a card would not forgive.
//
//  Date:        2026-12-22
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module sgi_sd_card_model
#(
    parameter int BLOCKS = 4096                 // Size, a multiple of 1024
)
(
    input  wire   i_cs_n,
    input  wire   i_sclk,
    input  wire   i_mosi,
    output logic  o_miso
);
    logic [7:0] mem [0:BLOCKS*512-1];
    bit         v1 = 0, pulled = 0;
    int         bad_read = 0, bad_write = 0;
    int         n_err = 0, n_read = 0, n_write = 0, n_start = 0, n_crc = 0;

    logic [7:0] q [$], in = 8'hFF, out = 8'hFF;
    logic [7:0] cmd [0:5];
    int         nbit = 0, ncmd = 0, idle_clk = 0, tries = 0, wr = -1;   // wr: byte of the block written
    longint     wblk = 0;
    bit         spi = 0, idle = 1, app = 0, crc_on = 0;
    logic [15:0] wcrc;
    logic [7:0] wbuf [0:511];

    function automatic logic [6:0] crc7(input logic [7:0] c [0:5]);
        crc7 = 0;
        for (int i = 0; i < 40; i++) crc7 = {crc7[5:0], 1'b0} ^ ((crc7[6] ^ c[i/8][7 - i%8]) ? 7'h09 : 7'h00);
    endfunction
    function automatic logic [15:0] crc16(input logic [15:0] c, input logic [7:0] d);
        crc16 = c;
        for (int i = 7; i >= 0; i--) crc16 = {crc16[14:0], 1'b0} ^ ((crc16[15] ^ d[i]) ? 16'h1021 : 16'h0);
    endfunction

    task automatic err(input string what);
        n_err++;
        if (n_err < 10) $display("sgi_sd_card_model: %s @%0t", what, $realtime);
    endtask

    task automatic send(input logic [7:0] d [$], input bit bad);
        logic [15:0] c = 0;
        repeat ($urandom_range(12, 1)) q.push_back(8'hFF);
        q.push_back(8'hFE);
        foreach (d[i]) begin
            c = crc16(c, d[i]);
            q.push_back(d[i] ^ ((bad && i == 77) ? 8'h10 : 8'h00));
        end
        q.push_back(c[15:8]); q.push_back(c[7:0]);
    endtask

    task automatic answer();
        logic [5:0]  n;
        logic [31:0] arg;
        logic [7:0]  d [$];
        longint      blk;
        bit          was_app;
        n = cmd[0][5:0]; arg = {cmd[1], cmd[2], cmd[3], cmd[4]}; was_app = app; app = 0;
        if (!spi && n != 0) begin err("a command before CMD0"); return; end
        if (n == 0 && idle_clk < 74) return;        // Not awake yet: no answer
        q.push_back(8'hFF);
        if ((crc_on || n == 0 || n == 8) && cmd[5] != {crc7(cmd), 1'b1}) begin
            err($sformatf("CMD%0d's CRC", n)); q.push_back(8'h09); return;
        end
        blk = v1 ? longint'(arg >> 9) : longint'(arg);
        case (n)
            0: begin
                spi = 1; idle = 1; crc_on = 0; tries = 0; n_start++; q.push_back(8'h01);
            end
            8: if (v1) q.push_back(8'h05);
               else begin q.push_back(8'h01); q.push_back(0); q.push_back(0); q.push_back(8'h01); q.push_back(arg[7:0]); end
            55: begin app = 1; q.push_back({7'd0, idle}); end
            41: if (!was_app) q.push_back(8'h05);
                else begin
                    if (!v1 && !arg[30]) err("ACMD41 without HCS");
                    tries++; if (tries > 3) idle = 0;
                    q.push_back({7'd0, idle});
                end
            58: begin q.push_back(0); q.push_back(v1 ? 8'h80 : 8'hC0); q.push_back(8'hFF); q.push_back(8'h80); q.push_back(0); end
            59: begin crc_on = arg[0]; q.push_back(0); end
            16: q.push_back(arg == 512 ? 8'h00 : 8'h40);
            9: begin
                logic [127:0] csd;
                csd = '0;
                if (v1) begin csd[83:80] = 4'd9; csd[73:62] = 12'(BLOCKS / 512 - 1); csd[49:47] = 3'd7; end
                else    begin csd[127:126] = 2'b01; csd[69:48] = 22'(BLOCKS / 1024 - 1); csd[83:80] = 4'd9; end
                q.push_back(0);
                for (int i = 0; i < 16; i++) d.push_back(csd[127 - 8*i -: 8]);
                send(d, 0);
            end
            17: begin
                if (idle || (v1 && arg[8:0] != 0) || blk >= BLOCKS) begin err("CMD17's address or time"); q.push_back(8'h40); end
                else begin
                    q.push_back(0);
                    for (int i = 0; i < 512; i++) d.push_back(mem[blk*512 + i]);
                    send(d, bad_read == 1);
                    if (bad_read > 0) bad_read--;
                    n_read++;
                end
            end
            24: begin
                if (idle || (v1 && arg[8:0] != 0) || blk >= BLOCKS) begin err("CMD24's address or time"); q.push_back(8'h40); end
                else begin q.push_back(0); wblk = blk; wr = -2; end
            end
            default: q.push_back(8'h04);
        endcase
    endtask

    // A byte of a block written: -2 waits for the token, 512 and 513 are the CRC
    task automatic take(input logic [7:0] b);
        if (wr == -2) begin
            if (b == 8'hFE) begin wr = 0; wcrc = 0; end
            else if (b != 8'hFF) err("a write token other than FE");
            return;
        end
        wcrc = crc16(wcrc, b);
        if (wr < 512) wbuf[wr] = b;
        wr++;
        if (wr == 514) begin
            wr = -1;
            if (wcrc != 0) begin n_crc++; err("a written block's CRC"); end
            if (bad_write == 1 || wcrc != 0) q.push_back(8'hEB);
            else begin
                q.push_back(8'hE5);
                for (int i = 0; i < 512; i++) mem[wblk*512 + i] = wbuf[i];
                n_write++;
                repeat ($urandom_range(40, 2)) q.push_back(8'h00);
            end
            if (bad_write > 0) bad_write--;
        end
    endtask

    initial o_miso = 1'b1;
    always @(posedge pulled) begin spi = 0; idle = 1; idle_clk = 0; wr = -1; q.delete(); end
    always @(posedge i_sclk) if (!pulled) begin
        if (i_cs_n) idle_clk++;
        else begin
            in = {in[6:0], i_mosi};
            nbit++;
            if (nbit == 8) begin
                nbit = 0;
                if (wr != -1 && q.size() == 0) take(in);
                else if (ncmd > 0 || in[7:6] == 2'b01) begin
                    cmd[ncmd] = in; ncmd++;
                    if (ncmd == 6) begin ncmd = 0; q.delete(); answer(); end
                end
            end
        end
    end
    always @(negedge i_sclk or posedge i_cs_n or negedge i_cs_n) begin
        if (i_cs_n || pulled) begin
            nbit = 0; ncmd = 0; q.delete(); wr = -1; out = 8'hFF;
            o_miso <= #14 1'b1;
        end else if (!i_sclk) begin
            if (nbit == 0) out = (q.size() != 0) ? q.pop_front() : 8'hFF;
            else           out = {out[6:0], 1'b1};
            o_miso <= #14 out[7];
        end
    end
endmodule
`default_nettype wire
