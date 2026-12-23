//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        tg16_sd_disc.sv
//  Module:      tg16_sd_disc
//  Description:
//      The TurboDuo's disc on an SD card (SPI mode, e.g. a Digilent PmodSD), behind
//      tg16_cd_drive's image port. Read only: nothing is ever written to the card.
//
//      Card layout: the image sw/tg16_cd_image.py writes (iadtm_ip/units/consoles/tg16),
//      raw from block 0 (dd if=game.img of=/dev/sdX): block 0 the header with the TOC,
//      then sector s in blocks 1 + 5 s .. 5 + 5 s (2352 bytes, then padding). The drive
//      checks the header's "IADTMPCE" itself (no disc without it).
//
//      The card is set up (sequence as snes_sd_loader, Hardware Verified: 80 idle clocks,
//      CMD0, CMD8, CMD55 + ACMD41, CMD58 (v2) or CMD16 (v1)) at i_clk / (2 x HALF_SLOW);
//      o_present then rises and the clock goes to i_clk / (2 x HALF_FAST).
//
//      A console reset does not reach the card, so it must not cut the card off: a block
//      being read when i_rst_n falls is clocked out to its end (and dropped), then CMD58
//      asks the card whether it is still ready. If so o_present rises again with no setup;
//      only a card that does not say so (swapped, or none) is set up. The first time after
//      configuration 520 bytes are clocked out before that CMD58, for a card the last
//      bitstream left inside a block. A 1 GB SDSC card, deselected inside a block, keeps the
//      rest of it and gives it as the answer to the next commands (seen 2026-12-09).
//
//      MISO is registered once and sampled at the end of SCLK's high phase, in the clock
//      SCLK falls: the card's bit from the falling edge before, so it has a whole SCLK
//      period less one clock to come back through SCLK's pad, the card (up to 14 ns) and
//      MISO's pad: 140 ns on the TurboDuo (21.5 MHz, HALF_FAST 2), 148 ns on the PS1
//      (33.9 MHz, HALF_FAST 3). Before 2026-12-23 it sampled as SCLK rose, which left half
//      a period less one clock (46 and 59 ns); the SD pins are false paths, so that margin
//      changed with each build (BUG-101). At 5.37 MHz a sector's five blocks take
//      about 4 ms plus the card's access times, under the drive's 16 ms a sector and CD
//      audio's 13 ms.
//
//      o_err_code: 1 CMD0, 2 CMD8, 3 ACMD41, 4 CMD58/CMD16, 5 CMD17, 6 data token.
//
//      Sharing the card (FEAT-084, the PS1 on the ZedBoard): i_base is added to every block
//      number, so the disc can start after another image on the same card. While i_hold is
//      high the sequencer stops at the next place where it is between commands with CS high
//      (before its setup, or idle with no request: never inside a block) and o_parked rises;
//      the pins are then free for another reader. A console reset during the hold makes it
//      ask the card again (CMD58) when the hold falls. Tie i_base and i_hold to 0 to use the
//      card alone.
//
//  Date:        2026-12-06
//---------------------------------------------------------------------------------------
`default_nettype none
module tg16_sd_disc
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int        HALF_SLOW = 43,        // 21.477 MHz / 86 = 250 kHz during setup
    parameter int        HALF_FAST = 2,         // 21.477 MHz / 4 = 5.37 MHz afterwards
    parameter int        HALF_ALT  = 4          // ... or with i_slow, 21.477 MHz / 8 = 2.68 MHz
)
(   //------------------------------------------//---------------------------------------
    // Ports                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire              i_clk,             // [CLK]
    input  wire              i_rst_n,           // Active-low synchronous reset of the console
    output logic             o_cs = 1'b1,              // SD CS (DAT3), low = selected
    output logic             o_sclk = 1'b0,            // SD CLK
    output logic             o_mosi = 1'b1,            // SD CMD
    input  wire              i_miso,            // SD DAT0 (pull-up on the pin)
    input  wire              i_slow,            // After setup, HALF_ALT instead of HALF_FAST
    input  wire  [31:0]      i_base,            // The disc's first card block (the header's)
    input  wire              i_hold,            // Stop between commands and leave the card
    output wire              o_parked,          // Stopped by i_hold: the pins may be shared
    //------------------------------------------//---------------------------------------
    // tg16_cd_drive image port                 // Descriptions
    //------------------------------------------//---------------------------------------
    output wire              o_present,         // The card is set up
    input  wire              i_req,             // One clock: read the header or a sector
    input  wire              i_hdr,             // With i_req: the header (512 bytes)
    input  wire  [19:0]      i_lba,             // With i_req: the sector (2352 bytes)
    output logic             o_valid = 1'b0,           // One byte, in order
    output logic [7:0]       o_data = '0,
    //------------------------------------------//---------------------------------------
    // Status                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic             o_busy = 1'b0,            // A request is being read
    output logic             o_err = 1'b0,             // The card did not answer as expected
    output logic [2:0]       o_err_code = '0,        // Which step failed (the first)
    output wire              o_v2,              // The card answered CMD8 (v2)
    output wire              o_hc               // High capacity (block addresses)
);

    localparam int HW = $clog2(HALF_SLOW + 1);
    wire  [HW-1:0] w_half_fast = i_slow ? HW'(HALF_ALT - 1) : HW'(HALF_FAST - 1);

    //-----------------------------------------------------------------------------------
    // SPI mode 0 byte engine, MSB first, with a run-time clock divider
    //-----------------------------------------------------------------------------------
    logic          r_miso;
    logic [7:0]    r_sh, r_tx = 8'hFF, r_rx = 8'hFF;
    logic [2:0]    r_bit;
    logic [HW-1:0] r_div, r_half = HW'(HALF_SLOW - 1);
    logic          r_active = 1'b0, r_start = 1'b0, r_done = 1'b0;

    always_ff @(posedge i_clk) begin : SPI
        r_miso <= i_miso;
        r_done <= 1'b0;
        if (!r_active) begin                            // (no reset: see the sequencer)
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
                r_sh   <= {r_sh[6:0], r_miso};
                if (r_bit == 3'd7) begin
                    r_active <= 1'b0; r_done <= 1'b1; r_rx <= {r_sh[6:0], r_miso}; o_mosi <= 1'b1;
                end else begin
                    r_bit <= r_bit + 3'd1; o_mosi <= r_sh[6];
                end
            end
        end else
            r_div <= r_div + HW'(1);
    end : SPI

    //-----------------------------------------------------------------------------------
    // Card sequencer
    //-----------------------------------------------------------------------------------
    typedef enum logic [5:0] {
        S_PWR, S_FLUSH, S_CHECK, S_CHECK_R, S_CHECK_X, S_X1, S_X2, S_CMD, S_CMD_A, S_CMD_B, S_CMD_R,
        S_CMD0, S_CMD0_R, S_CMD8, S_CMD8_R, S_CMD8_X, S_ACMD, S_ACMD55, S_ACMD41,
        S_CMD58, S_CMD58R, S_CMD58X, S_CMD16, S_CMD16R,
        S_IDLE, S_READ, S_READ_R, S_TOKEN, S_DATA, S_CRC, S_NEXT, S_PAD, S_DEAD
    } state_t;

    state_t      r_st = S_PWR, r_ret = S_PWR, r_cret = S_PWR;
    logic [47:0] r_cmd;
    logic [2:0]  r_bi;
    logic [3:0]  r_tries, r_cnt = '0, r_rcnt = '0;
    logic [7:0]  r_r1;
    logic [11:0] r_acnt = '0;
    logic [17:0] r_wcnt;
    logic [8:0]  r_idx;
    logic [31:0] r_blk = '0;                             // Card block being read
    logic [2:0]  r_nblk = '0;                            // Blocks of the request still to read
    logic [11:0] r_left = '0;                            // Bytes of the request still to send
    logic        r_v2 = 1'b0, r_hc = 1'b0;
    logic        r_pend = 1'b0, r_phdr = 1'b0;                    // A request waiting
    logic [19:0] r_plba = '0;
    logic        r_ready = 1'b0;                           // The card is set up
    logic        r_recheck = 1'b0;                         // The console was reset: ask the card again
    logic        r_first = 1'b1;                           // Nothing sent since configuration
    wire  [31:0] w_arg = r_hc ? r_blk : (r_blk << 9);
    assign o_present = r_ready && !r_recheck;

    // The places i_hold stops at: CS high, no byte moving, no block open
    wire         w_park_pt = (r_st == S_PWR && r_cnt == 4'd0) || r_st == S_IDLE || r_st == S_DEAD;
    assign o_parked  = i_hold && w_park_pt && !r_active && !r_start;

    // Configuration values: i_rst_n, the console's reset, does not reset the sequencer

    task automatic fail(input logic [2:0] code);
        if (!o_err) o_err_code <= code;
        o_err <= 1'b1;
    endtask

    always_ff @(posedge i_clk) begin : SEQ
        r_start <= 1'b0;
        o_valid <= 1'b0;
        if (i_req) begin r_pend <= 1'b1; r_phdr <= i_hdr; r_plba <= i_lba; end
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

            //-------------------------------------------------------------------
            // Setup
            //-------------------------------------------------------------------
            S_PWR:                                              // >= 74 clocks, CS high
                if (i_hold && r_cnt == 4'd0) ;                  // Held before it starts
                else if (r_cnt == 4'd10) begin
                    r_cnt <= '0; r_wcnt <= '0; r_first <= 1'b0;
                    r_st <= r_first ? S_FLUSH : S_CMD0;
                end
                else begin r_cnt <= r_cnt + 4'd1; r_tx <= 8'hFF; r_ret <= S_PWR; r_st <= S_X1; end

            S_FLUSH:                                            // 520 bytes, selected
                if (r_wcnt == 18'd520) r_st <= S_CHECK;
                else begin
                    o_cs <= 1'b0; r_wcnt <= r_wcnt + 18'd1;
                    r_tx <= 8'hFF; r_ret <= S_FLUSH; r_st <= S_X1;
                end

            // Is the card ready as it is? (CMD58: R1 0, then the OCR with bit 31 set)
            S_CHECK: begin r_cmd <= 48'h7A_0000_0000_01; r_cret <= S_CHECK_R; r_st <= S_CMD; end
            S_CHECK_R:
                if (r_r1 == 8'h00) begin
                    r_cnt <= '0; r_tx <= 8'hFF; r_ret <= S_CHECK_X; r_st <= S_X1;
                end else begin                                  // No: set it up
                    o_cs <= 1'b1; r_half <= HW'(HALF_SLOW - 1);
                    r_cnt <= '0; r_rcnt <= '0; r_acnt <= '0; r_v2 <= 1'b0; r_hc <= 1'b0;
                    r_ready <= 1'b0; r_recheck <= 1'b0; r_st <= S_PWR;
                end
            S_CHECK_X: begin
                if (r_cnt == 4'd0) begin
                    r_hc <= r_rx[6];
                    if (r_rx[6]) r_v2 <= 1'b1;
                    if (!r_rx[7]) r_r1 <= 8'h01;                // Still powering up
                end
                if (r_cnt == 4'd3) begin
                    if (r_r1 != 8'h00) r_st <= S_CHECK_R;
                    else begin
                        r_half <= w_half_fast; r_ready <= 1'b1; r_recheck <= 1'b0;
                        o_cs <= 1'b1; r_st <= S_IDLE;
                    end
                end
                else begin r_cnt <= r_cnt + 4'd1; r_tx <= 8'hFF; r_ret <= S_CHECK_X; r_st <= S_X1; end
            end

            S_CMD0: begin r_cmd <= 48'h40_0000_0000_95; r_cret <= S_CMD0_R; r_st <= S_CMD; end
            S_CMD0_R:
                if (r_r1 == 8'h01) r_st <= S_CMD8;
                else if (r_rcnt == 4'd9) begin fail(3'd1); r_st <= S_DEAD; end
                else begin r_rcnt <= r_rcnt + 4'd1; r_st <= S_CMD0; end

            S_CMD8: begin r_cmd <= 48'h48_0000_01AA_87; r_cret <= S_CMD8_R; r_st <= S_CMD; end
            S_CMD8_R:
                if (r_r1 == 8'h01) begin
                    r_v2 <= 1'b1; r_cnt <= '0; r_tx <= 8'hFF; r_ret <= S_CMD8_X; r_st <= S_X1;
                end else if (r_r1[2]) r_st <= S_ACMD;          // illegal command: v1 card
                else begin fail(3'd2); r_st <= S_DEAD; end
            S_CMD8_X:
                if (r_cnt == 4'd3) begin
                    if (r_rx == 8'hAA) r_st <= S_ACMD;
                    else begin fail(3'd2); r_st <= S_DEAD; end
                end else begin r_cnt <= r_cnt + 4'd1; r_tx <= 8'hFF; r_ret <= S_CMD8_X; r_st <= S_X1; end

            S_ACMD: begin r_cmd <= 48'h77_0000_0000_01; r_cret <= S_ACMD55; r_st <= S_CMD; end
            S_ACMD55:
                if (r_r1 > 8'h01) begin fail(3'd3); r_st <= S_DEAD; end
                else begin
                    r_cmd  <= r_v2 ? 48'h69_4000_0000_01 : 48'h69_0000_0000_01;
                    r_cret <= S_ACMD41; r_st <= S_CMD;
                end
            S_ACMD41:
                if (r_r1 == 8'h00) r_st <= r_v2 ? S_CMD58 : S_CMD16;
                else if (r_r1 == 8'h01 && r_acnt != 12'hFFF) begin r_acnt <= r_acnt + 12'd1; r_st <= S_ACMD; end
                else begin fail(3'd3); r_st <= S_DEAD; end

            S_CMD58: begin r_cmd <= 48'h7A_0000_0000_01; r_cret <= S_CMD58R; r_st <= S_CMD; end
            S_CMD58R:
                if (r_r1 != 8'h00) begin fail(3'd4); r_st <= S_DEAD; end
                else begin r_cnt <= '0; r_tx <= 8'hFF; r_ret <= S_CMD58X; r_st <= S_X1; end
            S_CMD58X: begin
                if (r_cnt == 4'd0) r_hc <= r_rx[6];             // OCR bit 30: CCS
                if (r_cnt == 4'd3) begin
                    r_half <= w_half_fast; r_ready <= 1'b1;
                    o_cs <= 1'b1; r_st <= S_IDLE;
                end
                else begin r_cnt <= r_cnt + 4'd1; r_tx <= 8'hFF; r_ret <= S_CMD58X; r_st <= S_X1; end
            end

            S_CMD16: begin r_cmd <= 48'h50_0000_0200_01; r_cret <= S_CMD16R; r_st <= S_CMD; end
            S_CMD16R:
                if (r_r1 == 8'h00) begin
                    r_half <= w_half_fast; r_ready <= 1'b1;
                    o_cs <= 1'b1; r_st <= S_IDLE;
                end
                else begin fail(3'd4); r_st <= S_DEAD; end

            //-------------------------------------------------------------------
            // Requests
            //-------------------------------------------------------------------
            S_IDLE: begin
                o_busy <= 1'b0;
                if (i_hold) ;                                   // Held: the card is shared
                else if (r_recheck) begin
                    o_err <= 1'b0; o_err_code <= '0; r_st <= S_CHECK;
                end
                else if (r_pend && !i_req) begin             // (a request this clock: next)
                    o_busy <= 1'b1;
                    r_pend <= 1'b0;
                    r_blk  <= i_base + (r_phdr ? 32'd0 : 32'd1 + 32'd5 * 32'(r_plba));
                    r_nblk <= r_phdr ? 3'd1 : 3'd5;
                    r_left <= r_phdr ? 12'd512 : 12'd2352;
                    r_st   <= S_READ;
                end
            end

            // CMD17 for block r_blk
            S_READ: begin r_cmd <= {8'h51, w_arg, 8'h01}; r_cret <= S_READ_R; r_st <= S_CMD; end
            S_READ_R:
                if (r_r1 != 8'h00) begin fail(3'd5); r_st <= S_PAD; end
                else begin r_wcnt <= '0; r_tx <= 8'hFF; r_ret <= S_TOKEN; r_st <= S_X1; end
            S_TOKEN:
                if (r_rx == 8'hFE) begin r_idx <= '0; r_tx <= 8'hFF; r_ret <= S_DATA; r_st <= S_X1; end
                else if (r_rx != 8'hFF || r_wcnt == 18'h3FFFF) begin fail(3'd6); r_st <= S_PAD; end
                else begin r_wcnt <= r_wcnt + 18'd1; r_tx <= 8'hFF; r_ret <= S_TOKEN; r_st <= S_X1; end
            S_DATA: begin                                       // r_rx = byte r_idx
                if (r_left != 12'd0) begin
                    o_valid <= 1'b1; o_data <= r_rx; r_left <= r_left - 12'd1;
                end
                if (r_idx == 9'd511) begin r_cnt <= '0; r_tx <= 8'hFF; r_ret <= S_CRC; r_st <= S_X1; end
                else begin r_idx <= r_idx + 9'd1; r_tx <= 8'hFF; r_ret <= S_DATA; r_st <= S_X1; end
            end
            S_CRC:                                              // Two CRC bytes, unchecked
                if (r_cnt == 4'd1) r_st <= S_NEXT;
                else begin r_cnt <= r_cnt + 4'd1; r_tx <= 8'hFF; r_ret <= S_CRC; r_st <= S_X1; end
            S_NEXT:
                if (r_nblk == 3'd1) begin o_cs <= 1'b1; r_st <= S_IDLE; end
                else begin r_nblk <= r_nblk - 3'd1; r_blk <= r_blk + 32'd1; r_st <= S_READ; end

            // A failed read: the rest of the request as zeros
            S_PAD:
                if (r_left == 12'd0) begin o_cs <= 1'b1; r_st <= S_IDLE; end
                else begin o_valid <= 1'b1; o_data <= 8'h00; r_left <= r_left - 12'd1; end

            // Setup failed: no disc (o_present stays low); deselect and stay until a reset
            S_DEAD: begin
                o_cs <= 1'b1; o_busy <= 1'b0;
                if (r_recheck && !i_hold) begin o_err <= 1'b0; o_err_code <= '0; r_st <= S_CHECK; end
            end
            default: r_st <= S_DEAD;
        endcase

        // The console's reset: no more bytes to it, and stop after the block in progress
        if (!i_rst_n) begin
            r_pend <= 1'b0; r_left <= '0; r_nblk <= 3'd1; r_recheck <= 1'b1;
            o_valid <= 1'b0; o_err <= 1'b0; o_err_code <= '0;
        end
    end : SEQ

    assign o_v2 = r_v2;
    assign o_hc = r_hc;

endmodule
`default_nettype wire
