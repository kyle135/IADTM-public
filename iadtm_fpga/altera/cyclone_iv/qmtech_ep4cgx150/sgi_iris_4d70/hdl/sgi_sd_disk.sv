//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sgi_sd_disk.sv
//  Module:      sgi_sd_disk
//  Description:
//      A microSD card, in SPI mode, as the 4D/70's SCSI disk: disk block n is card block n,
//      so the card holds a raw disk image from its first block. It serves the block port of
//      ip4_scsi_disk.
//
//      The card is started at under 400 kHz (CMD0, CMD8, ACMD41, CMD58, CMD59 for CRCs, CMD16
//      on byte-addressed cards, CMD9 for the size) and then runs at i_clk / (2 x HALF_RUN).
//      With no card, or one that does not answer, it keeps trying. o_present and o_blocks
//      hold from the first start on; o_blocks is the card's size, at most MAX_BLOCKS.
//
//      A block goes through a 512-byte buffer. A read's CRC is checked before the disk gets
//      a byte of it. A write is taken whole, then sent with its CRC. After an error the card
//      is started again and the same block done again, for as long as it takes: wrong data
//      never reaches the machine, and a card pulled out holds the disk until it is back.
//      o_retry is high from an error until the block is done.
//
//      The I/O board's microSD Pmod: DAT3 is chip select, CMD is MOSI, DAT0 is MISO.
//
//  Date:        2026-12-22
//---------------------------------------------------------------------------------------
`default_nettype none
module sgi_sd_disk
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int HALF_INIT  = 40,              // Half an SCLK while starting, in clocks
    parameter int HALF_RUN   = 2,               // Half an SCLK afterwards, in clocks
    parameter int BUSY_BYTES = 800_000,         // Longest wait for the card, in SPI bytes
    parameter logic [31:0] MAX_BLOCKS = 32'd4_194_304   // Largest disk (2 GB)
)
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // System clock
    input  wire           i_rst_n,              // Reset, active low, synchronous
    //------------------------------------------//---------------------------------------
    // Status                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_present,            // The card has started once
    output logic [31:0]   o_blocks,             // Its size in blocks
    output logic          o_busy,               // A block is being moved
    output logic          o_retry,              // ... again, after an error
    //------------------------------------------//---------------------------------------
    // Block port (ip4_scsi_disk)               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_blk_req,            // A block wanted (held until o_blk_ack)
    input  wire           i_blk_we,             // Write
    input  wire  [31:0]   i_blk_lba,            // Block
    output logic          o_blk_ack,            // Taken
    output logic          o_blk_rvalid,         // Read data, 512 bytes
    output logic [7:0]    o_blk_rdata,
    input  wire           i_blk_rready,
    input  wire           i_blk_wvalid,         // Write data, 512 bytes
    input  wire  [7:0]    i_blk_wdata,
    output logic          o_blk_wready,
    //------------------------------------------//---------------------------------------
    // Card                                     // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_sd_cs_n,            // DAT3
    output logic          o_sd_sclk,            // CLK, idles low
    output logic          o_sd_mosi,            // CMD
    input  wire           i_sd_miso             // DAT0
);

    //-----------------------------------------------------------------------------------
    // CRCs, a byte at a time
    //-----------------------------------------------------------------------------------
    function automatic logic [6:0] crc7(input logic [6:0] c, input logic [7:0] d);
        crc7 = c;
        for (int i = 7; i >= 0; i--) crc7 = {crc7[5:0], 1'b0} ^ ((crc7[6] ^ d[i]) ? 7'h09 : 7'h00);
    endfunction
    function automatic logic [15:0] crc16(input logic [15:0] c, input logic [7:0] d);
        crc16 = c;
        for (int i = 7; i >= 0; i--) crc16 = {crc16[14:0], 1'b0} ^ ((crc16[15] ^ d[i]) ? 16'h1021 : 16'h0000);
    endfunction

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    typedef enum logic [4:0] {
        S_PWR, S_BYTE, S_CMD, S_CMDB, S_R1,                             // Start, a byte, a command
        S_CMD0, S_CMD8, S_R7, S_CMD55, S_ACMD41, S_CMD58, S_OCR, S_CMD59, S_CMD16, S_CMD9,
        S_TOKEN, S_DATA, S_CRC, S_READY,                                // A block in, waiting
        S_GIVE, S_GIVE2, S_TAKE, S_CMD17, S_CMD24, S_WTOK, S_WDATA, S_WCRC, S_WRESP, S_WBUSY,
        S_FAIL
    } state_t;
    state_t       r_state, r_ret;               // r_ret: where a byte or a command returns
    state_t       r_cret;

    logic [6:0]   r_div;                        // SPI: clocks left of this half
    logic [3:0]   r_bit;                        // SPI: halves done / 2
    logic         r_go;                         // SPI: a byte is moving
    logic [7:0]   r_tx, r_rx;
    logic         r_miso;
    logic         r_fast;

    logic [39:0]  r_cmd;                        // Command bytes left
    logic [6:0]   r_crc7;
    logic [7:0]   r_r1;
    logic [9:0]   r_cnt;                        // Bytes done
    logic [9:0]   r_len;                        // Data block's bytes
    logic [19:0]  r_wait;                       // Bytes waited
    logic [15:0]  r_crc;
    logic         r_v2, r_hc;                   // Answers CMD8; block addresses
    /* verilator lint_off UNUSEDSIGNAL */
    logic [127:0] r_csd;                        // Card-specific data: only the size is used
    /* verilator lint_on UNUSEDSIGNAL */
    logic         r_op, r_we;                   // A block is open; it is a write
    logic [31:0]  r_lba;

    logic [7:0]   r_buf [0:511];
    logic [7:0]   r_bq;
    logic         c_buf_we;
    logic [7:0]   c_buf_wd;

    wire  [31:0]  w_adr  = r_hc ? r_lba : {r_lba[22:0], 9'd0};
    wire  [3:0]   w_v1sh = 4'({1'b0, r_csd[49:47]} + r_csd[83:80] - 4'd7);      // Blocks a unit, log2
    wire  [31:0]  w_size = (r_csd[127:126] == 2'b01) ? ({10'd0, r_csd[69:48]} + 32'd1) << 10
                                                     : ({20'd0, r_csd[73:62]} + 32'd1) << w_v1sh;
    wire  [6:0]   w_half = r_fast ? 7'(HALF_RUN - 1) : 7'(HALF_INIT - 1);

    //-----------------------------------------------------------------------------------
    // Buffer: one port, addressed by r_cnt
    //-----------------------------------------------------------------------------------
    always_comb begin : p_buf_in
        c_buf_we = 1'b0;
        c_buf_wd = r_rx;
        if ((r_state == S_DATA) && r_len[9]) c_buf_we = 1'b1;     // A block, not the CSD
        if (r_state == S_TAKE) begin
            c_buf_we = i_blk_wvalid;
            c_buf_wd = i_blk_wdata;
        end
    end : p_buf_in
    always_ff @(posedge i_clk) begin : p_buf
        if (c_buf_we) r_buf[r_cnt[8:0]] <= c_buf_wd;
        r_bq <= r_buf[r_cnt[8:0]];
    end : p_buf

    //-----------------------------------------------------------------------------------
    // Control. A state that needs a byte moved sets r_tx and r_ret and goes to S_BYTE; a
    // command sets r_cmd and r_cret and goes to S_CMD, which leaves its answer in r_r1
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : p_ctl
        r_miso <= i_sd_miso;
        if (!i_rst_n) begin
            r_state   <= S_PWR;
            r_ret     <= S_PWR;
            r_cret    <= S_PWR;
            r_div     <= '0;
            r_bit     <= '0;
            r_go      <= 1'b0;
            r_tx      <= 8'hFF;
            r_rx      <= 8'hFF;
            r_fast    <= 1'b0;
            r_cmd     <= '0;
            r_crc7    <= '0;
            r_r1      <= 8'hFF;
            r_cnt     <= '0;
            r_len     <= '0;
            r_wait    <= '0;
            r_crc     <= '0;
            r_v2      <= 1'b0;
            r_hc      <= 1'b0;
            r_csd     <= '0;
            r_op      <= 1'b0;
            r_we      <= 1'b0;
            r_lba     <= '0;
            o_present <= 1'b0;
            o_blocks  <= '0;
            o_retry   <= 1'b0;
            o_sd_cs_n <= 1'b1;
            o_sd_sclk <= 1'b0;
            o_sd_mosi <= 1'b1;
        end else case (r_state)
            //--------------------------------------------------------------- one byte, mode 0
            S_BYTE:
                if (!r_go) begin
                    r_go      <= 1'b1;
                    r_bit     <= 4'd0;
                    r_div     <= w_half;
                    o_sd_mosi <= r_tx[7];
                    r_tx      <= {r_tx[6:0], 1'b1};
                end else if (r_div != 7'd0) begin
                    r_div <= r_div - 7'd1;
                end else begin
                    r_div <= w_half;
                    if (!o_sd_sclk) begin
                        o_sd_sclk <= 1'b1;
                    end else begin                              // MISO as it was all this half
                        o_sd_sclk <= 1'b0;
                        r_rx      <= {r_rx[6:0], r_miso};
                        o_sd_mosi <= r_tx[7];
                        r_tx      <= {r_tx[6:0], 1'b1};
                        r_bit     <= r_bit + 4'd1;
                        if (r_bit == 4'd7) begin
                            r_go    <= 1'b0;
                            r_state <= r_ret;
                        end
                    end
                end
            //------------------------------------------------------------------- one command
            S_CMD: begin                                        // A gap, then select
                r_cnt     <= r_cnt + 10'd1;
                r_tx      <= 8'hFF;
                r_state   <= S_BYTE;
                r_ret     <= S_CMD;
                r_crc7    <= '0;
                o_sd_cs_n <= (r_cnt == 10'd0);
                if (r_cnt == 10'd1) begin
                    r_cnt <= '0;
                    r_ret <= S_CMDB;
                end
            end
            S_CMDB: begin                                       // Five bytes and the CRC
                r_cnt   <= r_cnt + 10'd1;
                r_tx    <= (r_cnt == 10'd5) ? {r_crc7, 1'b1} : r_cmd[39:32];
                r_crc7  <= crc7(r_crc7, r_cmd[39:32]);
                r_cmd   <= {r_cmd[31:0], 8'hFF};
                r_state <= S_BYTE;
                r_ret   <= S_CMDB;
                if (r_cnt == 10'd6) begin
                    r_tx  <= 8'hFF;
                    r_cnt <= '0;
                    r_ret <= S_R1;
                end
            end
            S_R1: begin
                r_cnt <= r_cnt + 10'd1;
                r_r1  <= r_rx;
                if (!r_rx[7] || (r_cnt == 10'd16)) begin
                    r_cnt   <= '0;
                    r_wait  <= '0;
                    r_state <= r_cret;
                end else begin
                    r_tx    <= 8'hFF;
                    r_state <= S_BYTE;
                    r_ret   <= S_R1;
                end
            end
            //------------------------------------------------------------------------- start
            S_PWR: begin                                        // 80 clocks and more, not selected
                r_fast    <= 1'b0;
                r_v2      <= 1'b0;
                r_hc      <= 1'b0;
                o_sd_cs_n <= 1'b1;
                r_cnt     <= r_cnt + 10'd1;
                r_tx      <= 8'hFF;
                r_state   <= S_BYTE;
                r_ret     <= S_PWR;
                if (r_cnt == 10'd20) begin
                    r_cnt   <= '0;
                    r_cmd   <= 40'h40_0000_0000;
                    r_state <= S_CMD;
                    r_cret  <= S_CMD0;
                end
            end
            S_CMD0: begin
                r_cmd   <= 40'h48_0000_01AA;
                r_cret  <= S_CMD8;
                r_state <= (r_r1 == 8'h01) ? S_CMD : S_FAIL;
            end
            S_CMD8:
                if (r_r1 == 8'h01) begin
                    r_v2    <= 1'b1;
                    r_tx    <= 8'hFF;
                    r_state <= S_BYTE;
                    r_ret   <= S_R7;
                end else begin                                  // An old card: no such command
                    r_state <= r_r1[2] ? S_CMD55 : S_FAIL;
                    r_len   <= '0;
                end
            S_R7: begin                                         // Four bytes; the last is AA
                r_cnt   <= r_cnt + 10'd1;
                r_tx    <= 8'hFF;
                r_state <= S_BYTE;
                r_ret   <= S_R7;
                if (r_cnt == 10'd3) begin
                    r_cnt   <= '0;
                    r_len   <= '0;
                    r_state <= (r_rx == 8'hAA) ? S_CMD55 : S_FAIL;
                end
            end
            S_CMD55: begin                                      // r_len counts the tries
                r_cmd   <= 40'h77_0000_0000;
                r_state <= S_CMD;
                r_cret  <= S_ACMD41;
            end
            S_ACMD41: begin
                r_cmd   <= {8'h69, r_v2 ? 32'h4000_0000 : 32'h0000_0000};
                r_state <= S_CMD;
                r_cret  <= S_CMD58;
            end
            S_CMD58:
                if (r_r1 == 8'h00) begin
                    r_cmd   <= 40'h7A_0000_0000;
                    r_state <= S_CMD;
                    r_cret  <= S_OCR;
                    r_len   <= '0;
                end else begin                                  // Still starting: up to a second
                    r_len   <= r_len + 10'd1;
                    r_state <= ((r_r1 == 8'h01) && (r_len != 10'd1023)) ? S_CMD55 : S_FAIL;
                end
            S_OCR: begin                                        // Four bytes: bit 30 is CCS
                r_cnt   <= r_cnt + 10'd1;
                r_tx    <= 8'hFF;
                r_state <= S_BYTE;
                r_ret   <= S_OCR;
                if (r_cnt == 10'd1) r_hc <= r_v2 && r_rx[6];
                if (r_cnt == 10'd4) begin
                    r_cnt   <= '0;
                    r_cmd   <= 40'h7B_0000_0001;
                    r_state <= S_CMD;
                    r_cret  <= S_CMD59;
                end
            end
            S_CMD59: begin                                      // CRCs on, if the card can
                r_cmd   <= 40'h50_0000_0200;
                r_state <= S_CMD;
                r_cret  <= S_CMD16;
            end
            S_CMD16: begin
                r_fast  <= 1'b1;
                r_len   <= 10'd16;
                r_cmd   <= 40'h49_0000_0000;
                r_cret  <= S_CMD9;
                r_state <= (r_r1 == 8'h00) ? S_CMD : S_FAIL;
            end
            S_CMD9, S_CMD17: begin                              // A data block follows
                r_tx    <= 8'hFF;
                r_ret   <= S_TOKEN;
                r_state <= (r_r1 == 8'h00) ? S_BYTE : S_FAIL;
            end
            //------------------------------------------------------------------- a block in
            S_TOKEN: begin
                r_wait  <= r_wait + 20'd1;
                r_tx    <= 8'hFF;
                r_ret   <= (r_rx == 8'hFE) ? S_DATA : S_TOKEN;
                r_crc   <= '0;
                r_state <= ((r_rx != 8'hFE) && ((r_rx != 8'hFF) || (r_wait == 20'(BUSY_BYTES)))) ? S_FAIL : S_BYTE;
            end
            S_DATA: begin
                r_cnt   <= r_cnt + 10'd1;
                r_crc   <= crc16(r_crc, r_rx);
                if (!o_present) r_csd <= {r_csd[119:0], r_rx};
                r_tx    <= 8'hFF;
                r_state <= S_BYTE;
                r_ret   <= S_DATA;
                if (r_cnt == r_len - 10'd1) begin
                    r_cnt <= '0;
                    r_ret <= S_CRC;
                end
            end
            S_CRC: begin                                        // The CRC of data and CRC is 0
                r_cnt   <= r_cnt + 10'd1;
                r_crc   <= crc16(r_crc, r_rx);
                r_tx    <= 8'hFF;
                r_state <= S_BYTE;
                r_ret   <= S_CRC;
                if (r_cnt == 10'd2) begin                       // (one more byte: a gap)
                    r_cnt     <= '0;
                    o_sd_cs_n <= 1'b1;
                    if (r_crc != 16'h0000) r_state <= S_FAIL;
                    else if (r_op && !r_we && (r_len == 10'd512)) r_state <= S_GIVE;
                    else begin
                        r_state <= S_READY;
                        if (!o_present) begin
                            o_present <= 1'b1;
                            o_blocks  <= (w_size > MAX_BLOCKS) ? MAX_BLOCKS : w_size;
                        end
                    end
                end
            end
            //----------------------------------------------------------------- the block port
            S_READY:
                if (r_op) begin                                 // After an error: again
                    r_cmd   <= {r_we ? 8'h58 : 8'h51, w_adr};
                    r_len   <= 10'd512;
                    r_cret  <= r_we ? S_CMD24 : S_CMD17;
                    r_state <= S_CMD;
                end else if (i_blk_req && o_blk_ack) begin
                    r_op    <= 1'b1;
                    r_we    <= i_blk_we;
                    r_lba   <= i_blk_lba;
                    r_state <= i_blk_we ? S_TAKE : S_READY;
                end
            S_GIVE: r_state <= S_GIVE2;                         // The buffer reads
            S_GIVE2:
                if (i_blk_rready) begin
                    r_cnt   <= r_cnt + 10'd1;
                    r_state <= S_GIVE;
                    if (r_cnt == 10'd511) begin
                        r_cnt   <= '0;
                        r_op    <= 1'b0;
                        o_retry <= 1'b0;
                        r_state <= S_READY;
                    end
                end
            S_TAKE:
                if (i_blk_wvalid) begin
                    r_cnt <= r_cnt + 10'd1;
                    if (r_cnt == 10'd511) begin
                        r_cnt   <= '0;
                        r_state <= S_READY;
                    end
                end
            //------------------------------------------------------------------ a block out
            S_CMD24: begin
                r_tx    <= 8'hFF;
                r_ret   <= S_WTOK;
                r_state <= (r_r1 == 8'h00) ? S_BYTE : S_FAIL;
            end
            S_WTOK: begin
                r_crc   <= '0;
                r_tx    <= 8'hFE;
                r_ret   <= S_WDATA;
                r_state <= S_BYTE;
            end
            S_WDATA: begin                                      // r_bq is byte r_cnt
                r_cnt   <= r_cnt + 10'd1;
                r_crc   <= crc16(r_crc, r_bq);
                r_tx    <= r_bq;
                r_state <= S_BYTE;
                r_ret   <= S_WDATA;
                if (r_cnt == 10'd511) begin
                    r_cnt <= '0;
                    r_ret <= S_WCRC;
                end
            end
            S_WCRC: begin
                r_cnt   <= r_cnt + 10'd1;
                r_tx    <= r_cnt[1] ? 8'hFF : (r_cnt[0] ? r_crc[7:0] : r_crc[15:8]);
                r_state <= S_BYTE;
                r_ret   <= S_WCRC;
                if (r_cnt == 10'd2) begin
                    r_cnt <= '0;
                    r_ret <= S_WRESP;
                end
            end
            S_WRESP: begin                                      // xxx00101: accepted
                r_wait  <= '0;
                r_tx    <= 8'hFF;
                r_ret   <= S_WBUSY;
                r_state <= (r_rx[4:0] == 5'b00101) ? S_BYTE : S_FAIL;
            end
            S_WBUSY: begin                                      // Low while it writes
                r_wait  <= r_wait + 20'd1;
                r_tx    <= 8'hFF;
                r_ret   <= S_WBUSY;
                r_state <= (r_wait == 20'(BUSY_BYTES)) ? S_FAIL : S_BYTE;
                if (r_rx == 8'hFF) begin
                    o_sd_cs_n <= 1'b1;
                    r_op      <= 1'b0;
                    o_retry   <= 1'b0;
                    r_state   <= S_READY;
                end
            end
            default: begin                                      // S_FAIL
                r_cnt   <= '0;
                o_retry <= r_op;
                r_state <= S_PWR;
            end
        endcase
    end : p_ctl

    //-----------------------------------------------------------------------------------
    // Outputs
    //-----------------------------------------------------------------------------------
    assign o_blk_ack    = (r_state == S_READY) && !r_op && i_blk_req;
    assign o_blk_rvalid = (r_state == S_GIVE2);
    assign o_blk_rdata  = r_bq;
    assign o_blk_wready = (r_state == S_TAKE);
    assign o_busy       = r_op;

endmodule : sgi_sd_disk
`default_nettype wire
