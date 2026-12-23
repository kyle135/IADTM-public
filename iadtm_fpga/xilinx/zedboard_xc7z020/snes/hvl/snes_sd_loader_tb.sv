// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// snes_sd_loader against a behavioural SD card in SPI mode, serving an image file.
// +IMG=<hex, one byte a line>    the card's contents from block 0 (sw/snes_sd_image.py output)
// +V1                            an SD v1 card (CMD8 illegal, byte addresses, CMD16) instead of SDHC
// +EXPECT=loaded|none            what the loader should report
// Checks: the result flags, HiROM, the length and the SRAM code against the image's marker,
// every ROM byte written once and equal to the card's blocks 1..N, nothing written past the
// ROM, no writes without a marker (or with a length over the loader's largest ROM), and CS
// high at the end.
module snes_sd_loader_tb;
    localparam int ADR_W  = 17;
    localparam int BLOCKS = 1 << (ADR_W - 9);
    localparam int IMG_BYTES = 512 * (1 + 4 * BLOCKS);   // Room for an image too big to load

    logic clk = 1'b0, rst_n = 1'b0;
    always #23.28 clk = ~clk;                       // 21.477 MHz

    wire cs, sclk, mosi;
    logic miso = 1'b1;
    int   miso_dly = 5;                             // ns after SCLK falls: +MISO_DLY=n
    initial void'($value$plusargs("MISO_DLY=%d", miso_dly));
    wire we, hirom, busy, loaded, none, err;
    wire [15:0] blocks;
    wire [3:0] sram;
    wire [ADR_W-1:0] wadr;
    wire [7:0] wdat;
    wire [2:0] err_code;

    snes_sd_loader #(.ADR_W(ADR_W)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .o_cs(cs), .o_sclk(sclk), .o_mosi(mosi), .i_miso(miso),
        .o_we(we), .o_wadr(wadr), .o_wdat(wdat), .o_hirom(hirom), .o_blocks(blocks),
        .o_sram(sram), .o_busy(busy),
        .o_loaded(loaded), .o_none(none), .o_err(err), .o_err_code(err_code));

    //-----------------------------------------------------------------------------------
    // The card
    //-----------------------------------------------------------------------------------
    logic [7:0] img [0:IMG_BYTES-1];
    bit         v1 = 0;
    logic [7:0] q [$];                              // Bytes to send
    logic [7:0] rx_sh = 8'hFF, tx_sh = 8'hFF;
    int         nbits = 0;
    logic [7:0] cmd [0:5];
    int         ncmd = 0;
    bit         idle = 1, app = 0;
    int         acmd41_left = 3;
    int         bad_adr = 0, reads = 0;

    task automatic respond(input logic [7:0] c [0:5]);
        logic [5:0]  idx = c[0][5:0];
        logic [31:0] arg = {c[1], c[2], c[3], c[4]};
        bit was_app = app;
        app = 0;
        q.push_back(8'hFF);                         // Ncr: one byte before R1
        if (idx == 0) begin idle = 1; q.push_back(8'h01); end
        else if (idx == 8) begin
            if (v1) q.push_back(8'h05);             // Illegal command, idle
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
        else if (idx == 17) begin
            int blk;
            if (v1 && arg[8:0] != 0) bad_adr++;
            blk = v1 ? int'(arg >> 9) : int'(arg);
            reads++;
            q.push_back(8'h00);
            repeat (3) q.push_back(8'hFF);          // Access time
            q.push_back(8'hFE);
            for (int i = 0; i < 512; i++)
                q.push_back((blk * 512 + i < IMG_BYTES) ? img[blk * 512 + i] : 8'h00);
            q.push_back(8'h12); q.push_back(8'h34); // CRC, not checked
        end
        else q.push_back(8'h04);                    // Illegal command
    endtask

    // Mode 0: sample MOSI on the rising edge, change MISO after the falling edge
    always @(posedge sclk) if (!cs) begin
        rx_sh = {rx_sh[6:0], mosi};
        nbits++;
        if (nbits == 8) begin
            nbits = 0;
            if (ncmd > 0 || rx_sh[7:6] == 2'b01) begin
                cmd[ncmd] = rx_sh; ncmd++;
                if (ncmd == 6) begin ncmd = 0; respond(cmd); end
            end
        end
    end
    always @(negedge sclk) if (!cs) begin
        if (nbits == 0) tx_sh = (q.size() > 0) ? q.pop_front() : 8'hFF;
        else            tx_sh = {tx_sh[6:0], 1'b1};
        miso <= #(miso_dly) tx_sh[7];
    end
    always @(posedge cs) begin nbits = 0; ncmd = 0; q.delete(); miso <= #(miso_dly) 1'b1; end
    always @(negedge cs) begin tx_sh = 8'hFF; end

    //-----------------------------------------------------------------------------------
    // The ROM it writes
    //-----------------------------------------------------------------------------------
    logic [7:0] rom [0:(1<<ADR_W)-1];
    int         writes [0:(1<<ADR_W)-1];
    int         nwrites = 0;
    always @(posedge clk) if (we) begin rom[wadr] <= wdat; writes[wadr]++; nwrites++; end

    int pass_count = 0, fail_count = 0;
    task automatic check(input string what, input bit ok, input string detail = "");
        if (ok) pass_count++;
        else begin fail_count++; $display("FAIL: %s %s", what, detail); end
    endtask

    initial begin
        string path, expect_s;
        int bad, missing, extra, nblk;
        bit marker_hirom;
        for (int i = 0; i < (1<<ADR_W); i++) writes[i] = 0;
        if (!$value$plusargs("IMG=%s", path)) $fatal(1, "need +IMG=");
        if (!$value$plusargs("EXPECT=%s", expect_s)) expect_s = "loaded";
        v1 = $test$plusargs("V1");
        for (int i = 0; i < IMG_BYTES; i++) img[i] = 8'h00;
        $readmemh(path, img);
        marker_hirom = img[8][0];
        nblk = int'({img[10], img[9]});
        repeat (5) @(posedge clk);
        rst_n = 1'b1;
        fork
            wait (rst_n && !busy);
            begin #2s; $fatal(1, "the loader did not finish"); end
        join_any
        disable fork;
        repeat (100) @(posedge clk);
        check("not busy at the end", !busy);
        check("CS high at the end", cs == 1'b1);
        check("no error", !err, $sformatf("code %0d", err_code));
        if (expect_s == "loaded") begin
            check("reports loaded", loaded && !none);
            check("HiROM as the marker says", hirom == marker_hirom, $sformatf("%0d", hirom));
            check("length as the marker says", blocks == 16'(nblk), $sformatf("%0d", blocks));
            check("SRAM code as the marker says", sram == img[11][3:0], $sformatf("%0d", sram));
            check("1 + N blocks read", reads == 1 + nblk, $sformatf("%0d of %0d", reads, 1 + nblk));
            check("byte addresses on a v1 card", bad_adr == 0, $sformatf("%0d bad", bad_adr));
            bad = 0; missing = 0; extra = 0;
            for (int i = 0; i < (1<<ADR_W); i++) begin
                if (i >= 512 * nblk) begin if (writes[i] != 0) extra++; end
                else if (writes[i] != 1) missing++;
                else if (rom[i] !== img[512 + i]) bad++;
            end
            check("every ROM byte written once", missing == 0, $sformatf("%0d not", missing));
            check("every ROM byte right", bad == 0, $sformatf("%0d wrong", bad));
            check("nothing written past the ROM", extra == 0, $sformatf("%0d", extra));
        end else begin
            check("reports no image", none && !loaded);
            check("only the marker block read", reads == 1, $sformatf("%0d", reads));
            check("nothing written", nwrites == 0, $sformatf("%0d writes", nwrites));
            check("LoROM reported", !hirom);
        end
        $display("snes_sd_loader_tb (%s card, expect %s): %0d PASS, %0d FAIL",
                 v1 ? "v1" : "SDHC", expect_s, pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "snes_sd_loader_tb failed");
        $finish;
    end
endmodule
`default_nettype wire
