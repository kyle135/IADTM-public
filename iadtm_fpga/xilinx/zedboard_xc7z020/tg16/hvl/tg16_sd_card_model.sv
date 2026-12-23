// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// An SD card in SPI mode, for the TG16 ZedBoard benches. Answers CMD0, CMD8 (an illegal
// command with V1), CMD55 + ACMD41 (idle for ACMD41_BUSY tries), CMD58 (CCS set unless
// V1: SDHC block addresses, else byte addresses, which must be multiples of 512), CMD16
// and CMD17 (1 to ACCESS_MAX 0xFF bytes, at random, then 0xFE, 512 bytes, 2 CRC bytes);
// CMD18 sends such blocks one after another until CMD12 (a stuff byte, R1, busy bytes), as
// zedboard_sd_loader reads (the PS1 bench, FEAT-084).
// Block b's bytes: from the file +SD_IMAGE=<file> (IMAGE parameter) at 512 b (zeros past
// its end), else pattern(b, i). FAIL_BLOCK >= 0: CMD17 of that block answers R1 0x04
// (an error); ABSENT: MISO stays high (no card). MOSI is sampled as SCLK rises; MISO
// changes MISO_DLY ns (or +SD_MISO_DLY=n) after it falls. o_reads counts blocks sent, o_bad_adr misaligned byte
// addresses, o_setups CMD0s, o_cuts the times CS rose inside a data block.
// Before its first CMD0 the card answers nothing; i_replug (a pulse) takes it back there, as
// a card swapped. KEEP_CUT: a block cut off by CS is not dropped, its rest is the answer to
// the next commands (a 1 GB SDSC card, seen 2026-12-09). START_CUT: at time 0 the card is set
// up and inside a block, as a bitstream loaded during a read finds it.
module tg16_sd_card_model #(
    parameter string IMAGE       = "",
    parameter bit    V1          = 1'b0,
    parameter bit    ABSENT      = 1'b0,
    parameter int    FAIL_BLOCK  = -1,
    parameter int    ACMD41_BUSY = 3,
    parameter int    ACCESS_MAX  = 40,
    parameter real   MISO_DLY    = 14.0,
    parameter bit    KEEP_CUT    = 1'b0,
    parameter bit    START_CUT   = 1'b0
) (
    input  wire  cs,
    input  wire  sclk,
    input  wire  mosi,
    output logic miso,
    output int   o_reads,
    output int   o_bad_adr,
    input  wire  i_replug,
    output int   o_setups,
    output int   o_cuts
);
    function automatic logic [7:0] pattern(input int b, input int i);
        return 8'(b * 29 + i * 3 + (i >> 7) + (b >> 8));
    endfunction

    int    fd = 0;
    string name;
    real   miso_dly = MISO_DLY;                // +SD_MISO_DLY=n (ns) overrides it
    int    miso_ns;
    initial begin
        miso = 1'b1; o_reads = 0; o_bad_adr = 0; o_setups = 0; o_cuts = 0;
        if (START_CUT) begin
            spi = 1; idle = 0; block = 1;
            for (int i = 0; i < 400; i++) q.push_back(pattern(77, i));
        end
        name = IMAGE;
        void'($value$plusargs("SD_IMAGE=%s", name));
        void'($value$plusargs("SD_ACMD41_BUSY=%d", acmd41_left));   // A slow card's setup
        if ($value$plusargs("SD_MISO_DLY=%d", miso_ns)) miso_dly = miso_ns;
        if (name != "") begin
            fd = $fopen(name, "rb");
            if (fd == 0) $fatal(1, "tg16_sd_card_model: cannot open %s", name);
            $display("tg16_sd_card_model: %s", name);
        end
    end

    logic [7:0] q [$];                              // Bytes to send
    logic [7:0] rx_sh = 8'hFF, tx_sh = 8'hFF;
    int         nbits = 0;
    logic [7:0] cmd [0:5];
    int         ncmd = 0;
    bit         idle = 1, app = 0, spi = 0, block = 0, streaming = 0;
    int         next_blk;
    int         acmd41_left = ACMD41_BUSY;

    // One data block: the access time, the token, 512 bytes, the CRC
    task automatic push_block(input int blk);
        repeat ($urandom_range(ACCESS_MAX, 1)) q.push_back(8'hFF);   // Access time
        q.push_back(8'hFE);
        if (fd != 0) begin
            void'($fseek(fd, blk * 512, 0));
            for (int i = 0; i < 512; i++) begin
                int ch = $fgetc(fd);
                q.push_back(ch < 0 ? 8'h00 : 8'(ch));
            end
        end else
            for (int i = 0; i < 512; i++) q.push_back(pattern(blk, i));
        q.push_back(8'h12); q.push_back(8'h34);             // CRC, not checked
        block = 1;
        o_reads++;
    endtask

    task automatic respond(input logic [7:0] c [0:5]);
        logic [5:0]  idx = c[0][5:0];
        logic [31:0] arg = {c[1], c[2], c[3], c[4]};
        bit was_app = app;
        app = 0;
        if (idx == 0) begin spi = 1; o_setups++; end
        if (!spi) return;
        if (idx == 12) begin                        // Stop a CMD18 stream
            streaming = 0; q.delete(); block = 0;
            q.push_back(8'hFF);                     // Stuff byte
            q.push_back(8'h00);                     // R1
            repeat (4) q.push_back(8'h00);          // Busy
            return;
        end
        q.push_back(8'hFF);                         // Ncr: one byte before R1
        if (idx == 0) begin idle = 1; streaming = 0; q.push_back(8'h01); end
        else if (idx == 8) begin
            if (V1) q.push_back(8'h05);             // Illegal command, idle
            else begin q.push_back(8'h01); q.push_back(8'h00); q.push_back(8'h00);
                       q.push_back(8'h01); q.push_back(arg[7:0]); end
        end
        else if (idx == 55) begin app = 1; q.push_back(idle ? 8'h01 : 8'h00); end
        else if (idx == 41 && was_app) begin
            if (acmd41_left > 0) begin acmd41_left--; q.push_back(8'h01); end
            else begin idle = 0; q.push_back(8'h00); end
        end
        else if (idx == 58) begin
            q.push_back(idle ? 8'h01 : 8'h00); q.push_back(V1 ? 8'h80 : 8'hC0); q.push_back(8'hFF);
            q.push_back(8'h80); q.push_back(8'h00);
        end
        else if (idx == 16) q.push_back(arg == 512 ? 8'h00 : 8'h40);
        else if (idx == 17 || idx == 18) begin
            int blk;
            if (V1 && arg[8:0] != 0) o_bad_adr++;
            blk = V1 ? int'(arg >> 9) : int'(arg);
            if (blk == FAIL_BLOCK) begin o_reads++; q.push_back(8'h04); end
            else begin
                q.push_back(8'h00);
                push_block(blk);
                if (idx == 18) begin streaming = 1; next_blk = blk + 1; end
            end
        end
        else q.push_back(8'h04);                    // Illegal command
    endtask

    // Mode 0: sample MOSI on the rising edge, change MISO after the falling edge
    always @(posedge sclk) if (!cs && !ABSENT) begin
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
    always @(negedge sclk) if (!cs && !ABSENT) begin
        if (nbits == 0) begin
            if (streaming && q.size() < 4) begin push_block(next_blk); next_blk++; end
            tx_sh = (q.size() > 0) ? q.pop_front() : 8'hFF;
            if (q.size() == 0) block = 0;
        end
        else            tx_sh = {tx_sh[6:0], 1'b1};
        miso <= #(miso_dly) tx_sh[7];
    end
    always @(posedge cs) begin
        nbits = 0; ncmd = 0;
        if (block) o_cuts++;
        if (!(block && KEEP_CUT)) begin q.delete(); block = 0; streaming = 0; end
        miso <= #(miso_dly) 1'b1;
    end
    always @(posedge i_replug) begin
        spi = 0; idle = 1; app = 0; block = 0; streaming = 0; q.delete(); ncmd = 0; nbits = 0;
        acmd41_left = ACMD41_BUSY;
    end
    always @(negedge cs) begin tx_sh = 8'hFF; end
endmodule
`default_nettype wire
