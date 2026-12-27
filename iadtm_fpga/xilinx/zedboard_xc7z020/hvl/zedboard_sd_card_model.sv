// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
//---------------------------------------------------------------------------------------
// A behavioural SD card in SPI mode (SDHC: block addresses; +sd_v1 for a v1 card with
// byte addresses and CMD16), serving the raw image file named by the plusarg PLUSARG from
// block 0, for the ZedBoard benches of zedboard_sd_loader. Commands: CMD0, CMD8, CMD55 +
// ACMD41, CMD58, CMD16, CMD17, CMD18 (blocks until CMD12), CMD12 (a stuff byte, R1, a few
// busy bytes). Bytes past the image read 0. With no file the card answers nothing (no
// card). Mode 0: MOSI sampled on SCLK's rising edge, MISO changed after its falling edge.
// o_reads counts the blocks sent; o_bad_adr misaligned v1 addresses.
// +MIDBLOCK=n: the card starts inside a block that the last bitstream stopped reading, n
// bytes of it (data, then CRC) still to come. As the 1 GB SDSC card does (2026-12-09,
// BUG-100): it gives them out whenever it is selected, before any answer, ignores
// commands meanwhile, and keeps them while deselected.
// +CMD0_CLKS=n: a stricter card, which answers its first CMD0 only once it has had n
// clocks in a row with CS high, and wants them again after a selection that carried clocks
// but no command (a flush). A guess at why real cards may have refused CHANGELOG 6.72's flush, not a measured card.
// +CRC16: each block's two CRC bytes are its real CRC16 (CCITT, 0x1021, from 0), not 1234h.
// +MISO_RISE=n: the card changes MISO n ns after SCLK *rises* (each bit then comes half a
// period early), as the board's 1 GB card seems to (BUG-101, CHANGELOG 7.31); +MISO_DLY is
// then not used.
// CMD24 (zedboard_sd_saver): R1, then the host's token $FE, 512 bytes and two CRC bytes
// are taken into the image, answered by the data response $05 and +SD_BUSY=n (8) busy
// bytes. o_writes counts the blocks written. +SD_WRERR: every block is refused ($0D,
// write error) and nothing is written.
//---------------------------------------------------------------------------------------
module zedboard_sd_card_model #(
    parameter string PLUSARG = "SD"
) (
    input  wire   i_cs,
    input  wire   i_sclk,
    input  wire   i_mosi,
    output logic  o_miso,
    output int    o_reads,
    output int    o_bad_adr,
    output int    o_writes
);
    bit [7:0]   img [longint];
    longint     img_len = 0;
    bit         present = 0, v1 = 0;
    // MISO's delay after SCLK falls, in ns (+MISO_DLY=n): the card's output delay and
    // both pads' (BUG-101). 2 by default.
    int         miso_dly = 2;
    int         miso_rise = -1;               // +MISO_RISE=n: after the rise instead
    bit         crc16 = 0;
    bit         wrerr = 0;
    int         cmd0_clks = 0, hi_clks = 0;   // +CMD0_CLKS, and the clocks in a row with CS high
    bit         awake = 0;                    // It has had them
    int         sel_clks = 0;                 // Clocks of this selection
    bit         sel_cmd = 0, reset_done = 0;  // It carried a command; CMD0 was answered
    int         wr_busy = 8;
    initial begin
        string path;
        int fd; logic [7:0] b;
        o_miso = 1'b1; o_reads = 0; o_bad_adr = 0; o_writes = 0;
        wrerr = $test$plusargs("SD_WRERR");
        void'($value$plusargs("SD_BUSY=%d", wr_busy));
        v1 = $test$plusargs("sd_v1");
        void'($value$plusargs("MISO_DLY=%d", miso_dly));
        void'($value$plusargs("MISO_RISE=%d", miso_rise));
        void'($value$plusargs("CMD0_CLKS=%d", cmd0_clks));
        crc16 = $test$plusargs("CRC16");
        if ($value$plusargs({PLUSARG, "=%s"}, path)) begin
            fd = $fopen(path, "rb");
            if (fd == 0) $fatal(1, "zedboard_sd_card_model: cannot open %s", path);
            while ($fread(b, fd) == 1) begin img[img_len] = b; img_len++; end
            $fclose(fd);
            present = 1;
            $display("zedboard_sd_card_model: %s, %0d bytes", path, img_len);
        end
        if ($value$plusargs("MIDBLOCK=%d", left) && left > 0) begin
            // The end of block 2 of the image, then its CRC: bytes like any other data
            for (int i = 514 - left; i < 512; i++)
                q.push_back(img.exists(2 * 512 + i) ? img[2 * 512 + i] : 8'h01);
            q.push_back(8'h01); q.push_back(8'hFE);
            $display("zedboard_sd_card_model: starts inside a block, %0d bytes to come", left);
        end
    end

    logic [7:0] q [$];
    logic [7:0] rx_sh = 8'hFF, tx_sh = 8'hFF;
    int         nbits = 0;
    logic [7:0] cmd [0:5];
    int         ncmd = 0;
    bit         idle = 1, app = 0, streaming = 0;
    longint     next_blk;
    int         acmd41_left = 3;
    int         left = 0;                     // Bytes of the stopped block still to give
    int         wr_state = 0;                 // CMD24: 1 waiting for $FE, 2 data and CRC
    int         wr_n = 0;
    longint     wr_blk;
    logic [7:0] wr_buf [0:511];

    task automatic push_block(input longint blk);
        logic [15:0] crc = '0;
        logic [7:0]  d;
        q.push_back(8'hFF); q.push_back(8'hFF);   // Access time
        q.push_back(8'hFE);
        for (int i = 0; i < 512; i++) begin
            d = img.exists(blk * 512 + i) ? img[blk * 512 + i] : 8'h00;
            q.push_back(d);
            for (int b = 7; b >= 0; b--)
                crc = {crc[14:0], 1'b0} ^ ((crc[15] ^ d[b]) ? 16'h1021 : 16'h0000);
        end
        if (crc16) begin q.push_back(crc[15:8]); q.push_back(crc[7:0]); end
        else begin q.push_back(8'h12); q.push_back(8'h34); end   // CRC, not checked
        o_reads++;
    endtask

    // The next bit onto MISO: after SCLK falls (mode 0), or with +MISO_RISE after it rises
    task automatic tx_next();
        if (nbits == 0) begin
            if (streaming && q.size() < 4) begin push_block(next_blk); next_blk++; end
            tx_sh = (q.size() > 0) ? q.pop_front() : 8'hFF;
            if (left > 0) left--;
        end
        else tx_sh = {tx_sh[6:0], 1'b1};
    endtask

    task automatic respond(input logic [7:0] c [0:5]);
        logic [5:0]  idx = c[0][5:0];
        logic [31:0] arg = {c[1], c[2], c[3], c[4]};
        bit was_app = app;
        longint blk;
        if (!reset_done) begin
            if (idx == 0 && (awake || cmd0_clks == 0)) reset_done = 1;
            else if (cmd0_clks > 0) return;
        end
        app = 0;
        if (idx == 12) begin                       // Stop: drop the stream
            streaming = 0; q.delete();
            q.push_back(8'hFF);                    // Stuff byte
            q.push_back(8'h00);                    // R1
            repeat (4) q.push_back(8'h00);         // Busy
            return;
        end
        q.push_back(8'hFF);                        // Ncr: one byte before R1
        if (idx == 0) begin idle = 1; streaming = 0; q.push_back(8'h01); end
        else if (idx == 8) begin
            if (v1) q.push_back(8'h05);
            else begin q.push_back(8'h01); q.push_back(8'h00); q.push_back(8'h00);
                       q.push_back(8'h01); q.push_back(arg[7:0]); end
        end
        else if (idx == 55) begin app = 1; q.push_back(idle ? 8'h01 : 8'h00); end
        else if (idx == 41 && was_app) begin
            if (acmd41_left > 0) begin acmd41_left--; q.push_back(8'h01); end
            else begin idle = 0; q.push_back(8'h00); end
        end
        else if (idx == 58) begin
            q.push_back(8'h00); q.push_back(v1 ? 8'h80 : 8'hC0); q.push_back(8'hFF);
            q.push_back(8'h80); q.push_back(8'h00);
        end
        else if (idx == 16) q.push_back(arg == 512 ? 8'h00 : 8'h40);
        else if (idx == 24) begin
            if (v1 && arg[8:0] != 0) o_bad_adr++;
            wr_blk = v1 ? longint'(arg >> 9) : longint'(arg);
            q.push_back(8'h00);
            wr_state = 1;
        end
        else if (idx == 17 || idx == 18) begin
            if (v1 && arg[8:0] != 0) o_bad_adr++;
            blk = v1 ? longint'(arg >> 9) : longint'(arg);
            q.push_back(8'h00);
            push_block(blk);
            if (idx == 18) begin streaming = 1; next_blk = blk + 1; end
        end
        else q.push_back(8'h04);
    endtask

    always @(posedge i_sclk) if (!i_cs && present) begin
        rx_sh = {rx_sh[6:0], i_mosi};
        sel_clks++;
        nbits++;
        if (nbits == 8) begin
            nbits = 0;
            if (left > 0) ;                         // Inside the stopped block: deaf
            else if (wr_state == 1) begin
                if (rx_sh == 8'hFE) begin wr_state = 2; wr_n = 0; end
            end
            else if (wr_state == 2) begin
                if (wr_n < 512) wr_buf[wr_n] = rx_sh;
                wr_n++;
                if (wr_n == 514) begin
                    wr_state = 0;
                    if (wrerr) q.push_back(8'h0D);
                    else begin
                        for (int i = 0; i < 512; i++) img[wr_blk * 512 + i] = wr_buf[i];
                        if ((wr_blk + 1) * 512 > img_len) img_len = (wr_blk + 1) * 512;
                        o_writes++;
                        q.push_back(8'h05);
                    end
                    repeat (wr_busy) q.push_back(8'h00);
                end
            end
            else if (ncmd > 0 || rx_sh[7:6] == 2'b01) begin
                cmd[ncmd] = rx_sh; ncmd++; sel_cmd = 1;
                if (ncmd == 6) begin ncmd = 0; respond(cmd); end
            end
        end
        if (miso_rise >= 0) begin tx_next(); o_miso <= #(miso_rise) tx_sh[7]; end
    end
    always @(negedge i_sclk) if (!i_cs && present && miso_rise < 0) begin
        tx_next(); o_miso <= #(miso_dly) tx_sh[7];
    end
    always @(posedge i_sclk) if (i_cs) begin hi_clks++; if (hi_clks >= cmd0_clks) awake = 1; end
    always @(posedge i_cs) if (sel_clks > 0 && !sel_cmd) awake = 0;
    always @(negedge i_cs) begin hi_clks = 0; sel_clks = 0; sel_cmd = 0; end
    always @(posedge i_cs) begin nbits = 0; ncmd = 0; wr_state = 0; if (left == 0) q.delete(); o_miso <= #2 1'b1; end
    always @(negedge i_cs) begin tx_sh = 8'hFF; end
endmodule
`default_nettype wire
