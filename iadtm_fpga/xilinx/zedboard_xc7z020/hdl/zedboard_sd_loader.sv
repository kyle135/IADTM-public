//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        zedboard_sd_loader.sv
//  Module:      zedboard_sd_loader
//  Description:
//      Copies the files of a console image from an SD card (SPI mode, a Digilent PmodSD)
//      to the addresses the image names, after reset and before the console starts, as a
//      stream of bytes for the board to write (into the PS DDR through zedboard_ddr_writer,
//      or into block RAM). Read only: nothing is ever written to the card. Shared by the
//      ZedBoard console images.
//
//      Card layout (written by ../sw/zedboard_sd_image.py, raw from block 0):
//        block 0, bytes 0-7    "IADTMIMG"
//                 bytes 8-15   the console's tag (TAG, eight characters, space padded)
//                 byte  16     the number of files, 1 to 30
//                 bytes 32 + 16 i   file i: destination address, length in bytes, first
//                                   card block (each 32 bits, little-endian), 4 zero bytes
//        blocks 1..            the files, each from its first block, padded to 512 bytes
//      The files follow each other with no gap, so they are read with one multi-block
//      read (CMD18) from block 1 and stopped with CMD12; every byte of every block goes
//      out, padding included, at the file's address plus its offset. A file's length must
//      be at least 1.
//      Without the marker, or with another console's tag (an ordinary card, no card, a
//      card for another image), nothing is written: o_none (and o_wrong for a tag).
//
//      Commands as iCESugar_sd_reader's sd_reader and snes_sd_loader (Hardware Verified):
//      80 idle clocks, a flush (below), 80 idle clocks, CMD0, CMD8, CMD55 + ACMD41, CMD58
//      (v2) or CMD16 (v1), CMD17 for block 0, then CMD18. The SPI clock is
//      i_clk / (2 x HALF_SLOW) until the card is ready, then i_clk / (2 x HALF_FAST). MISO goes through two flops and is sampled at
//      the end of SCLK's high phase, in the clock SCLK falls: it is the pad's value of two
//      clocks before, which the card set after the falling edge before (mode 0). So a bit
//      has a whole SCLK period less two clocks to come back: SCLK's pad, the card's output
//      delay (up to 14 ns) and MISO's pad. The SD pins are false paths, so those delays
//      change with every build; sampling at the rise, as before 2026-12-23, left half a
//      period less two clocks (about 20 ns on the Neo Geo's 96.7 MHz with HALF_FAST 4),
//      and some builds read cards wrongly (BUG-101). It cannot sample too late: SCLK has
//      not fallen at the pad when the sample is taken.
//
//      A card is not reset with the FPGA: one the last bitstream stopped inside a block
//      gives out the rest of it, at most 514 bytes, whenever it is selected, and ignores
//      commands meanwhile (a 1 GB SDSC card, 2026-12-09, and BUG-100). So before CMD0 520
//      bytes are clocked out with CS low and MOSI high, then 80 clocks with CS high, as
//      tg16_sd_disc does. At 400 kHz this takes about 11 ms.
//
//      o_next_blk: once loaded, the first card block after the image (the last file's
//      last block + 1), where a board may keep more on the same card (the PS1's disc).
//
//      o_blk and o_hc, for zedboard_sd_saver: the card block each byte came from, and the
//      card's addressing, so a board can write a file (a save) back where it was read.
//
//      o_err_code: 1 CMD0, 2 CMD8, 3 ACMD41, 4 CMD58/CMD16, 5 CMD17/CMD18, 6 data token.
//  Date:        2026-12-14
//---------------------------------------------------------------------------------------
`default_nettype none
module zedboard_sd_loader
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter logic [63:0] TAG       = "CONSOLE ", // This image's tag
    parameter int          HALF_SLOW = 100,     // i_clk / (2 x HALF_SLOW) <= 400 kHz
    parameter int          HALF_FAST = 4,       // i_clk / (2 x HALF_FAST) <= 25 MHz
    parameter int          FILES     = 32       // Table size, a power of 2 (2-32): an image
                                                // of more files is refused (o_none)
)
(   //------------------------------------------//---------------------------------------
    // Ports                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // [CLK]
    input  wire           i_rst_n,              // Active-low synchronous reset: starts a load
    output logic          o_cs,                 // SD CS (DAT3), low = selected
    output logic          o_sclk,               // SD CLK
    output logic          o_mosi,               // SD CMD
    input  wire           i_miso,               // SD DAT0 (pull-up on the pin)
    output logic          o_we,                 // A byte
    output logic [31:0]   o_wadr,               // Its address
    output logic [7:0]    o_wdat,
    output logic          o_busy,               // Working: hold the console in reset
    output logic          o_loaded,             // The image was loaded
    output logic          o_none,               // No image for this console on the card
    output logic          o_wrong,              // An image for another console
    output logic          o_err,                // The card did not answer as expected
    output logic [2:0]    o_err_code,           // Which step failed
    output logic [31:0]   o_len0,               // File 0's length in bytes (once loaded)
    output wire  [31:0]   o_next_blk,           // The first block after the image (once loaded)
    output wire  [31:0]   o_blk,                // The card block of o_we's byte
    output wire           o_hc                  // Block addresses (SDHC), else bytes (once set up)
);

    localparam int HW = $clog2(HALF_SLOW + 1);
    localparam int FW = $clog2(FILES);
    localparam int FMAX = (FILES < 30) ? FILES : 30;    // block 0 has room for 30

    //-----------------------------------------------------------------------------------
    // SPI mode 0 byte engine, MSB first, with a run-time clock divider
    //-----------------------------------------------------------------------------------
    logic [1:0]    r_miso_s;
    logic [7:0]    r_sh, r_tx, r_rx;
    logic [2:0]    r_bit;
    logic [HW-1:0] r_div, r_half;
    logic          r_active, r_start, r_done;

    always_ff @(posedge i_clk) begin : SPI
        r_miso_s <= {r_miso_s[0], i_miso};
        r_done   <= 1'b0;
        if (!i_rst_n) begin
            r_active <= 1'b0; o_sclk <= 1'b0; o_mosi <= 1'b1; r_rx <= 8'hFF;
        end else if (!r_active) begin
            if (r_start) begin
                r_active <= 1'b1; r_sh <= r_tx; o_mosi <= r_tx[7];
                r_bit <= 3'd0; r_div <= '0; o_sclk <= 1'b0;
            end
        end else if (r_div == r_half) begin
            r_div <= '0;
            if (!o_sclk) begin                          // rising edge
                o_sclk <= 1'b1;
            end else begin                              // falling edge: sample, next bit
                o_sclk <= 1'b0;
                r_sh   <= {r_sh[6:0], r_miso_s[1]};
                if (r_bit == 3'd7) begin
                    r_active <= 1'b0; r_done <= 1'b1; r_rx <= {r_sh[6:0], r_miso_s[1]}; o_mosi <= 1'b1;
                end else begin
                    r_bit <= r_bit + 3'd1; o_mosi <= r_sh[6];
                end
            end
        end else
            r_div <= r_div + HW'(1);
    end : SPI

    //-----------------------------------------------------------------------------------
    // The file table, from block 0
    //-----------------------------------------------------------------------------------
    // LUT RAM: Vivado otherwise takes a RAMB18 for each bit of it, 16 block RAM tiles
    (* ram_style = "distributed" *) logic [31:0] r_fadr [0:FILES-1];
    logic [31:0]   r_flen [0:FILES-1];
    logic [31:0]   r_fblk [0:FILES-1];
    logic [4:0]    r_nfiles;

    //-----------------------------------------------------------------------------------
    // Card sequencer
    //-----------------------------------------------------------------------------------
    typedef enum logic [5:0] {
        S_PWR, S_FLUSH, S_X1, S_X2, S_CMD, S_CMD_A, S_CMD_B, S_CMD_R,
        S_CMD0, S_CMD0_R, S_CMD8, S_CMD8_R, S_CMD8_X, S_ACMD, S_ACMD55, S_ACMD41,
        S_CMD58, S_CMD58R, S_CMD58X, S_CMD16, S_CMD16R,
        S_READ0, S_READ0_R, S_TOKEN, S_DATA, S_CRC, S_NEXT, S_TABLE,
        S_READN, S_READN_R, S_STOP, S_STOP_B, S_STOP_S, S_STOP_R, S_STOP_W,
        S_FIN, S_DONE
    } state_t;
    state_t      r_st, r_ret, r_cret;
    logic [47:0] r_cmd;
    logic [2:0]  r_bi;
    logic [3:0]  r_tries, r_cnt, r_rcnt;
    logic [7:0]  r_r1;
    logic [11:0] r_acnt;
    logic [15:0] r_wcnt;
    logic [8:0]  r_idx;
    logic [31:0] r_blk;                             // Card block being read
    logic [31:0] r_last;                            // Last block of the image
    logic [4:0]  r_file;                            // File of r_blk
    logic [31:0] r_off;                             // Byte offset in that file
    logic        r_v2, r_hc, r_ok;
    logic        r_flushed;                         // S_FLUSH is done
    logic        r_multi;                           // In the CMD18 stream
    logic [63:0] r_mark, r_tag;                     // Block 0, bytes 0-15

    function automatic logic [31:0] arg(input logic [31:0] blk, input logic hc);
        arg = hc ? blk : (blk << 9);
    endfunction

    assign o_len0     = r_flen[0];
    assign o_next_blk = r_last + 32'd1;
    assign o_blk      = r_blk;
    assign o_hc       = r_hc;

    always_ff @(posedge i_clk) begin : SEQ
        r_start <= 1'b0;
        o_we    <= 1'b0;
        if (!i_rst_n) begin
            r_st <= S_PWR; o_cs <= 1'b1; r_tx <= 8'hFF; r_half <= HW'(HALF_SLOW - 1);
            r_cnt <= '0; r_rcnt <= '0; r_acnt <= '0; r_v2 <= 1'b0; r_hc <= 1'b0;
            r_blk <= '0; r_ok <= 1'b1; r_multi <= 1'b0; r_flushed <= 1'b0;
            o_busy <= 1'b1; o_loaded <= 1'b0; o_none <= 1'b0; o_wrong <= 1'b0;
            o_err <= 1'b0; o_err_code <= '0;
        end else begin
            case (r_st)
                // One byte: send r_tx, then go to r_ret with the reply in r_rx
                S_X1: begin r_start <= 1'b1; r_st <= S_X2; end
                S_X2: if (r_done) r_st <= r_ret;

                // A command: deselect, select, six bytes, poll for R1, then r_cret
                S_CMD:   begin o_cs <= 1'b1; r_tx <= 8'hFF; r_ret <= S_CMD_A; r_st <= S_X1; end
                S_CMD_A: begin o_cs <= 1'b0; r_bi <= '0; r_tx <= 8'hFF; r_ret <= S_CMD_B; r_st <= S_X1; end
                S_CMD_B:
                    if (r_bi == 3'd6) begin
                        r_tries <= '0; r_tx <= 8'hFF; r_ret <= S_CMD_R; r_st <= S_X1;
                    end else begin
                        r_tx <= r_cmd[47:40]; r_cmd <= {r_cmd[39:0], 8'h00};
                        r_bi <= r_bi + 3'd1; r_ret <= S_CMD_B; r_st <= S_X1;
                    end
                S_CMD_R:
                    if (!r_rx[7])             begin r_r1 <= r_rx;  r_st <= r_cret; end
                    else if (r_tries == 4'd15) begin r_r1 <= 8'hFF; r_st <= r_cret; end
                    else begin r_tries <= r_tries + 4'd1; r_tx <= 8'hFF; r_ret <= S_CMD_R; r_st <= S_X1; end

                // At least 74 clocks with CS and MOSI high, before the flush and again after it
                S_PWR:
                    if (r_cnt == 4'd10) begin r_cnt <= '0; r_wcnt <= '0; r_st <= r_flushed ? S_CMD0 : S_FLUSH; end
                    else begin r_cnt <= r_cnt + 4'd1; r_tx <= 8'hFF; r_ret <= S_PWR; r_st <= S_X1; end

                // The rest of a block the last bitstream stopped in (BUG-100): 520 bytes, selected
                S_FLUSH:
                    if (r_wcnt == 16'd520) begin o_cs <= 1'b1; r_flushed <= 1'b1; r_st <= S_PWR; end
                    else begin
                        o_cs <= 1'b0; r_wcnt <= r_wcnt + 16'd1;
                        r_tx <= 8'hFF; r_ret <= S_FLUSH; r_st <= S_X1;
                    end

                S_CMD0: begin r_cmd <= 48'h40_0000_0000_95; r_cret <= S_CMD0_R; r_st <= S_CMD; end
                S_CMD0_R:
                    if (r_r1 == 8'h01) r_st <= S_CMD8;
                    else if (r_rcnt == 4'd9) begin o_err_code <= 3'd1; r_st <= S_FIN; r_ok <= 1'b0; end
                    else begin r_rcnt <= r_rcnt + 4'd1; r_st <= S_CMD0; end

                S_CMD8: begin r_cmd <= 48'h48_0000_01AA_87; r_cret <= S_CMD8_R; r_st <= S_CMD; end
                S_CMD8_R:
                    if (r_r1 == 8'h01) begin
                        r_v2 <= 1'b1; r_cnt <= '0; r_tx <= 8'hFF; r_ret <= S_CMD8_X; r_st <= S_X1;
                    end else if (r_r1[2]) r_st <= S_ACMD;          // illegal command: v1 card
                    else begin o_err_code <= 3'd2; r_st <= S_FIN; r_ok <= 1'b0; end
                S_CMD8_X:
                    if (r_cnt == 4'd3) begin
                        if (r_rx == 8'hAA) r_st <= S_ACMD;
                        else begin o_err_code <= 3'd2; r_st <= S_FIN; r_ok <= 1'b0; end
                    end else begin r_cnt <= r_cnt + 4'd1; r_tx <= 8'hFF; r_ret <= S_CMD8_X; r_st <= S_X1; end

                S_ACMD: begin r_cmd <= 48'h77_0000_0000_01; r_cret <= S_ACMD55; r_st <= S_CMD; end
                S_ACMD55:
                    if (r_r1 > 8'h01) begin o_err_code <= 3'd3; r_st <= S_FIN; r_ok <= 1'b0; end
                    else begin
                        r_cmd  <= r_v2 ? 48'h69_4000_0000_01 : 48'h69_0000_0000_01;
                        r_cret <= S_ACMD41; r_st <= S_CMD;
                    end
                S_ACMD41:
                    if (r_r1 == 8'h00) r_st <= r_v2 ? S_CMD58 : S_CMD16;
                    else if (r_r1 == 8'h01 && r_acnt != 12'hFFF) begin r_acnt <= r_acnt + 12'd1; r_st <= S_ACMD; end
                    else begin o_err_code <= 3'd3; r_st <= S_FIN; r_ok <= 1'b0; end

                S_CMD58: begin r_cmd <= 48'h7A_0000_0000_01; r_cret <= S_CMD58R; r_st <= S_CMD; end
                S_CMD58R:
                    if (r_r1 != 8'h00) begin o_err_code <= 3'd4; r_st <= S_FIN; r_ok <= 1'b0; end
                    else begin r_cnt <= '0; r_tx <= 8'hFF; r_ret <= S_CMD58X; r_st <= S_X1; end
                S_CMD58X: begin
                    if (r_cnt == 4'd0) r_hc <= r_rx[6];             // OCR bit 30: CCS
                    if (r_cnt == 4'd3) begin r_half <= HW'(HALF_FAST - 1); r_st <= S_READ0; end
                    else begin r_cnt <= r_cnt + 4'd1; r_tx <= 8'hFF; r_ret <= S_CMD58X; r_st <= S_X1; end
                end

                S_CMD16: begin r_cmd <= 48'h50_0000_0200_01; r_cret <= S_CMD16R; r_st <= S_CMD; end
                S_CMD16R:
                    if (r_r1 == 8'h00) begin r_half <= HW'(HALF_FAST - 1); r_st <= S_READ0; end
                    else begin o_err_code <= 3'd4; r_st <= S_FIN; r_ok <= 1'b0; end

                // CMD17 for block 0
                S_READ0: begin r_cmd <= {8'h51, arg(32'd0, r_hc), 8'h01}; r_cret <= S_READ0_R; r_st <= S_CMD; end
                S_READ0_R:
                    if (r_r1 != 8'h00) begin o_err_code <= 3'd5; r_st <= S_FIN; r_ok <= 1'b0; end
                    else begin r_wcnt <= '0; r_tx <= 8'hFF; r_ret <= S_TOKEN; r_st <= S_X1; end

                // A data block: the token, 512 bytes, two CRC bytes (unchecked)
                S_TOKEN:
                    if (r_rx == 8'hFE) begin r_idx <= '0; r_tx <= 8'hFF; r_ret <= S_DATA; r_st <= S_X1; end
                    else if (r_rx != 8'hFF || r_wcnt == 16'hFFFF) begin
                        o_err_code <= 3'd6; r_st <= S_FIN; r_ok <= 1'b0;
                    end else begin r_wcnt <= r_wcnt + 16'd1; r_tx <= 8'hFF; r_ret <= S_TOKEN; r_st <= S_X1; end
                S_DATA: begin                                       // r_rx = byte r_idx
                    if (!r_multi) begin                     // Block 0: the table as it comes
                        if (r_idx < 9'd8)       r_mark <= {r_mark[55:0], r_rx};
                        else if (r_idx < 9'd16) r_tag  <= {r_tag[55:0], r_rx};
                        else if (r_idx == 9'd16) r_nfiles <= r_rx[4:0];
                        else if (r_idx == 9'd17) r_ok <= (r_mark == "IADTMIMG") && (r_rx == 8'd0) &&
                                                         (r_nfiles != 5'd0) && (r_nfiles <= 5'(FMAX));
                        else if (r_idx >= 9'd32 && int'(r_idx[8:4]) - 2 < FILES) begin
                            // Entry (idx - 32) / 16, field ((idx - 32) / 4) mod 4, byte idx mod 4
                            case (r_idx[3:2])
                                2'd0: r_fadr[FW'(r_idx[8:4] - 5'd2)][8*r_idx[1:0] +: 8] <= r_rx;
                                2'd1: r_flen[FW'(r_idx[8:4] - 5'd2)][8*r_idx[1:0] +: 8] <= r_rx;
                                2'd2: r_fblk[FW'(r_idx[8:4] - 5'd2)][8*r_idx[1:0] +: 8] <= r_rx;
                                default: ;
                            endcase
                        end
                    end
                    else begin
                        o_we   <= 1'b1;
                        o_wadr <= r_fadr[FW'(r_file)] + r_off;
                        o_wdat <= r_rx;
                        r_off  <= r_off + 32'd1;
                    end
                    if (r_idx == 9'd511) begin r_cnt <= '0; r_tx <= 8'hFF; r_ret <= S_CRC; r_st <= S_X1; end
                    else begin r_idx <= r_idx + 9'd1; r_tx <= 8'hFF; r_ret <= S_DATA; r_st <= S_X1; end
                end
                S_CRC:
                    if (r_cnt == 4'd1) r_st <= S_NEXT;
                    else begin r_cnt <= r_cnt + 4'd1; r_tx <= 8'hFF; r_ret <= S_CRC; r_st <= S_X1; end
                S_NEXT:
                    if (!r_multi)
                        r_st <= S_TABLE;                            // Block 0: check it
                    else if (r_blk == r_last) begin
                        r_st <= S_STOP;
                    end else begin
                        r_blk <= r_blk + 32'd1;
                        if (r_blk + 32'd1 == r_fblk[FW'(r_file + 5'd1)] && r_file + 5'd1 < r_nfiles) begin
                            r_file <= r_file + 5'd1; r_off <= '0;
                        end
                        r_wcnt <= '0; r_tx <= 8'hFF; r_ret <= S_TOKEN; r_st <= S_X1;
                    end

                // Block 0: marker, tag, file table
                S_TABLE:
                    if (!r_ok) begin o_none <= 1'b1; r_ok <= 1'b1; r_st <= S_FIN; end
                    else if (r_tag != TAG) begin o_none <= 1'b1; o_wrong <= 1'b1; r_st <= S_FIN; end
                    else r_st <= S_READN;

                // CMD18 from file 0's first block to the end of the last file
                S_READN: begin
                    r_blk   <= r_fblk[0];
                    r_last  <= r_fblk[FW'(r_nfiles - 5'd1)] + ((r_flen[FW'(r_nfiles - 5'd1)] - 32'd1) >> 9);
                    r_file  <= '0;
                    r_off   <= '0;
                    r_multi <= 1'b1;
                    r_cmd   <= {8'h52, arg(r_fblk[0], r_hc), 8'h01};
                    r_cret  <= S_READN_R; r_st <= S_CMD;
                end
                S_READN_R:
                    if (r_r1 != 8'h00) begin o_err_code <= 3'd5; r_st <= S_FIN; r_ok <= 1'b0; end
                    else begin r_wcnt <= '0; r_tx <= 8'hFF; r_ret <= S_TOKEN; r_st <= S_X1; end

                // CMD12 with CS held low: six bytes, a stuff byte, R1, then busy (0) until $FF
                S_STOP:   begin r_cmd <= 48'h4C_0000_0000_01; r_bi <= '0; r_st <= S_STOP_B; end
                S_STOP_B:
                    if (r_bi == 3'd6) begin r_tx <= 8'hFF; r_ret <= S_STOP_S; r_st <= S_X1; end
                    else begin
                        r_tx <= r_cmd[47:40]; r_cmd <= {r_cmd[39:0], 8'h00};
                        r_bi <= r_bi + 3'd1; r_ret <= S_STOP_B; r_st <= S_X1;
                    end
                S_STOP_S: begin r_tries <= '0; r_tx <= 8'hFF; r_ret <= S_STOP_R; r_st <= S_X1; end
                S_STOP_R:
                    if (!r_rx[7] || r_tries == 4'd15) begin r_wcnt <= '0; r_tx <= 8'hFF; r_ret <= S_STOP_W; r_st <= S_X1; end
                    else begin r_tries <= r_tries + 4'd1; r_tx <= 8'hFF; r_ret <= S_STOP_R; r_st <= S_X1; end
                S_STOP_W:
                    if (r_rx == 8'hFF || r_wcnt == 16'hFFFF) begin o_loaded <= 1'b1; r_st <= S_FIN; end
                    else begin r_wcnt <= r_wcnt + 16'd1; r_tx <= 8'hFF; r_ret <= S_STOP_W; r_st <= S_X1; end

                S_FIN: begin
                    o_err <= !r_ok;
                    o_cs <= 1'b1; r_tx <= 8'hFF; r_ret <= S_DONE; r_st <= S_X1;
                end
                S_DONE: o_busy <= 1'b0;
                default: r_st <= S_DONE;
            endcase
        end
    end : SEQ

endmodule : zedboard_sd_loader
`default_nettype wire
