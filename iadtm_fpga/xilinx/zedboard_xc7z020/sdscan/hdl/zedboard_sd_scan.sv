//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        zedboard_sd_scan.sv
//  Module:      zedboard_sd_scan
//  Description:
//      Measures where in the SPI clock an SD card changes MISO (BUG-101). It sets the card
//      up at the slow clock, then reads blocks 0 to NBLK-1 with CMD17 at the fast clock
//      over and over, taking the card's bit at a different point of SCLK's period each
//      time: one pass for each of the 2 x half clocks of the period. Each block is checked
//      against its own CRC16, so no reference copy is needed.
//
//      The bit period, clock by clock (t = 0 is the clock SCLK's register falls; at
//      t = half it rises). In pass p the bit is the MISO pin as registered at the edge
//      that starts clock t = p, so pass p reads the pin p clocks after the register's
//      fall (10 ns steps at 100 MHz):
//
//          t       0   1   ...  half-1 | half  ...  2 half-1 | 0 (next bit)
//          SCLK    low ------------------ high -------------- low
//
//      A card that changes MISO D ns after the fall reads wrongly in the passes before
//      D and rightly after it; one that changes it D ns after the rise reads rightly up
//      to half x 10 + D and wrongly after. The pads add a few ns to D either way. Bytes
//      at the slow clock take the pin one clock before the rise, as tg16_sd_disc always
//      did (setup has microseconds to spare).
//
//      For each pass: blocks with a good CRC, blocks with a bad CRC, commands whose R1 was
//      not 0 (or never came), and data tokens that were wrong or never came. After a
//      failure the card is clocked RECOVER bytes, selected, to end any block it is still
//      sending. The commands themselves (MOSI) are the same in every pass.
//
//      Setup as tg16_sd_disc: 80 clocks deselected, CMD0, CMD8, CMD55 + ACMD41, CMD58 (v2)
//      or CMD16 (v1). o_err_code: 1 CMD0, 2 CMD8, 3 ACMD41, 4 CMD58 or CMD16.
//      i_start (a rising edge) sets the card up again and scans with i_half (2 to 16;
//      others mean HALF_DEF); the first scan starts after reset.
//
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`default_nettype none
module zedboard_sd_scan
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int        HALF_SLOW = 200,       // 100 MHz / 400 = 250 kHz during setup
    parameter int        HALF_DEF  = 9,         // 100 MHz / 18 = 5.56 MHz (the PS1's 5.64)
    parameter int        NBLK      = 64,        // Blocks read in each pass (up to 255)
    parameter int        TOKEN_MAX = 65535,     // Bytes to wait for a data token
    parameter int        RECOVER   = 2048       // Bytes clocked out after a failure
)
(   //------------------------------------------//---------------------------------------
    // Ports                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire              i_clk,             // [CLK]
    input  wire              i_rst_n,           // Synchronous reset
    input  wire              i_start,           // Rising edge: set up and scan again
    input  wire  [4:0]       i_half,            // Fast half period in clocks, 2 to 16
    input  wire  [4:0]       i_sel,             // Which pass o_counts shows
    output logic             o_cs   = 1'b1,     // SD CS (DAT3), low = selected
    output logic             o_sclk = 1'b0,     // SD CLK
    output logic             o_mosi = 1'b1,     // SD CMD
    input  wire              i_miso,            // SD DAT0 (pull-up on the pin)
    output wire  [31:0]      o_status,          // See below
    output wire  [31:0]      o_counts,          // Pass i_sel: {token bad, R1 bad, CRC bad, good}
    output wire  [7:0]       o_led              // LD7 done, LD6 busy, LD5 error, LD4-2 code, LD1 v2, LD0 HC
);

    localparam int TW = $clog2(2 * HALF_SLOW);

    //-----------------------------------------------------------------------------------
    // SPI mode 0 byte engine, MSB first: half period r_h, bit from the pin at t = r_p
    //-----------------------------------------------------------------------------------
    logic          r_pin = 1'b1, r_samp = 1'b1;
    logic [7:0]    r_sh = 8'hFF, r_tx = 8'hFF, r_rx = 8'hFF;
    logic [2:0]    r_bit = '0;
    logic [TW-1:0] r_t = '0, r_h = TW'(HALF_SLOW), r_p = TW'(HALF_SLOW - 1), r_per = TW'(2 * HALF_SLOW - 1);
    logic          r_active = 1'b0, r_start = 1'b0, r_done = 1'b0;
    wire           w_bit = (r_t == r_p) ? r_pin : r_samp;
    wire           w_restart;                           // From the sequencer

    always_ff @(posedge i_clk) begin : SPI
        r_pin  <= i_miso;                                // in the IOB (see the XDC)
        r_done <= 1'b0;
        if (!r_active) begin
            if (r_start) begin
                r_active <= 1'b1; r_sh <= r_tx; o_mosi <= r_tx[7]; r_bit <= '0; r_t <= '0;
            end
        end
        else begin
            if (r_t == r_p) r_samp <= r_pin;
            if (r_t == r_h - TW'(1)) o_sclk <= 1'b1;     // rises at t = r_h
            if (r_t == r_per) begin                      // falls at the next t = 0
                r_t <= '0; o_sclk <= 1'b0;
                r_sh <= {r_sh[6:0], w_bit};
                if (r_bit == 3'd7) begin
                    r_active <= 1'b0; r_done <= 1'b1; r_rx <= {r_sh[6:0], w_bit}; o_mosi <= 1'b1;
                end
                else begin
                    r_bit <= r_bit + 3'd1; o_mosi <= r_sh[6];
                end
            end
            else r_t <= r_t + TW'(1);
        end
        if (w_restart) begin r_active <= 1'b0; o_sclk <= 1'b0; o_mosi <= 1'b1; end
    end : SPI

    //-----------------------------------------------------------------------------------
    // CRC16 (CCITT, 0x1021, from 0), a byte at a time
    //-----------------------------------------------------------------------------------
    function automatic logic [15:0] crc16(input logic [15:0] c, input logic [7:0] d);
        logic [15:0] x;
        x = c;
        for (int i = 7; i >= 0; i--)
            x = {x[14:0], 1'b0} ^ ((x[15] ^ d[i]) ? 16'h1021 : 16'h0000);
        return x;
    endfunction

    //-----------------------------------------------------------------------------------
    // Sequencer
    //-----------------------------------------------------------------------------------
    typedef enum logic [4:0] {
        S_RST, S_PWR, S_X1, S_X2, S_CMD, S_CMD_A, S_CMD_B, S_CMD_R,
        S_CMD0, S_CMD0_R, S_CMD8, S_CMD8_R, S_CMD8_X, S_ACMD, S_ACMD55, S_ACMD41,
        S_CMD58, S_CMD58R, S_CMD58X, S_CMD16, S_CMD16R,
        S_PASS, S_BLK, S_BLK_R, S_TOKEN, S_DATA, S_CRC, S_COUNT, S_RECOV, S_ENDB, S_DONE
    } state_t;

    state_t      r_st = S_RST, r_ret = S_RST, r_cret = S_RST;
    logic [47:0] r_cmd;
    logic [2:0]  r_bi;
    logic [3:0]  r_tries, r_cnt, r_rcnt;
    logic [7:0]  r_r1;
    logic [11:0] r_acnt;
    logic [16:0] r_wcnt;
    logic [8:0]  r_idx;
    logic [15:0] r_crc, r_crc_rx;
    logic        r_v2 = 1'b0, r_hc = 1'b0, r_err = 1'b0, r_busy = 1'b0, r_fin = 1'b0;
    logic [2:0]  r_code = '0;
    logic [4:0]  r_hf = 5'(HALF_DEF);                    // Fast half period of this scan
    logic [4:0]  r_pass = '0;                            // Pass being run (= r_p at the fast clock)
    logic [7:0]  r_blk = '0;
    logic [7:0]  r_good, r_crcbad, r_r1bad, r_tokbad;
    logic [31:0] r_res [0:31];
    logic [1:0]  r_start_s = '0;
    logic        r_start_q = 1'b0;
    wire  [31:0] w_arg = r_hc ? 32'(r_blk) : (32'(r_blk) << 9);
    assign w_restart = !i_rst_n || (r_start_s[1] && !r_start_q && r_st == S_DONE);

    initial for (int i = 0; i < 32; i++) r_res[i] = '0;

    task automatic fail(input logic [2:0] code);
        r_err <= 1'b1; r_code <= code; o_cs <= 1'b1; r_st <= S_DONE;
    endtask

    always_ff @(posedge i_clk) begin : SEQ
        r_start   <= 1'b0;
        r_start_s <= {r_start_s[0], i_start};
        r_start_q <= r_start_s[1];
        case (r_st)
            S_RST: begin                                // The slow clock, sampled before the rise
                r_h <= TW'(HALF_SLOW); r_p <= TW'(HALF_SLOW - 1); r_per <= TW'(2 * HALF_SLOW - 1);
                r_v2 <= 1'b0; r_hc <= 1'b0; r_err <= 1'b0; r_code <= '0; r_busy <= 1'b1; r_fin <= 1'b0;
                r_cnt <= '0; r_rcnt <= '0; r_acnt <= '0; o_cs <= 1'b1;
                r_st <= S_PWR;
            end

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
                if (!r_rx[7])              begin r_r1 <= r_rx;  r_st <= r_cret; end
                else if (r_tries == 4'd15) begin r_r1 <= 8'hFF; r_st <= r_cret; end
                else begin r_tries <= r_tries + 4'd1; r_tx <= 8'hFF; r_ret <= S_CMD_R; r_st <= S_X1; end

            //-------------------------------------------------------------------
            // Setup
            //-------------------------------------------------------------------
            S_PWR:                                      // 80 clocks, CS high
                if (r_cnt == 4'd10) begin r_cnt <= '0; r_st <= S_CMD0; end
                else begin o_cs <= 1'b1; r_cnt <= r_cnt + 4'd1; r_tx <= 8'hFF; r_ret <= S_PWR; r_st <= S_X1; end

            S_CMD0: begin r_cmd <= 48'h40_0000_0000_95; r_cret <= S_CMD0_R; r_st <= S_CMD; end
            S_CMD0_R:
                if (r_r1 == 8'h01) r_st <= S_CMD8;
                else if (r_rcnt == 4'd9) fail(3'd1);
                else begin r_rcnt <= r_rcnt + 4'd1; r_st <= S_CMD0; end

            S_CMD8: begin r_cmd <= 48'h48_0000_01AA_87; r_cret <= S_CMD8_R; r_st <= S_CMD; end
            S_CMD8_R:
                if (r_r1 == 8'h01) begin
                    r_v2 <= 1'b1; r_cnt <= '0; r_tx <= 8'hFF; r_ret <= S_CMD8_X; r_st <= S_X1;
                end else if (r_r1[2]) r_st <= S_ACMD;   // illegal command: v1 card
                else fail(3'd2);
            S_CMD8_X:
                if (r_cnt == 4'd3) begin
                    if (r_rx == 8'hAA) r_st <= S_ACMD; else fail(3'd2);
                end else begin r_cnt <= r_cnt + 4'd1; r_tx <= 8'hFF; r_ret <= S_CMD8_X; r_st <= S_X1; end

            S_ACMD: begin r_cmd <= 48'h77_0000_0000_01; r_cret <= S_ACMD55; r_st <= S_CMD; end
            S_ACMD55:
                if (r_r1 > 8'h01) fail(3'd3);
                else begin
                    r_cmd  <= r_v2 ? 48'h69_4000_0000_01 : 48'h69_0000_0000_01;
                    r_cret <= S_ACMD41; r_st <= S_CMD;
                end
            S_ACMD41:
                if (r_r1 == 8'h00) r_st <= r_v2 ? S_CMD58 : S_CMD16;
                else if (r_r1 == 8'h01 && r_acnt != 12'hFFF) begin r_acnt <= r_acnt + 12'd1; r_st <= S_ACMD; end
                else fail(3'd3);

            S_CMD58: begin r_cmd <= 48'h7A_0000_0000_01; r_cret <= S_CMD58R; r_st <= S_CMD; end
            S_CMD58R:
                if (r_r1 != 8'h00) fail(3'd4);
                else begin r_cnt <= '0; r_tx <= 8'hFF; r_ret <= S_CMD58X; r_st <= S_X1; end
            S_CMD58X: begin
                if (r_cnt == 4'd0) r_hc <= r_rx[6];     // OCR bit 30: CCS
                if (r_cnt == 4'd3) begin r_pass <= '0; r_st <= S_PASS; end
                else begin r_cnt <= r_cnt + 4'd1; r_tx <= 8'hFF; r_ret <= S_CMD58X; r_st <= S_X1; end
            end

            S_CMD16: begin r_cmd <= 48'h50_0000_0200_01; r_cret <= S_CMD16R; r_st <= S_CMD; end
            S_CMD16R:
                if (r_r1 == 8'h00) begin r_pass <= '0; r_st <= S_PASS; end
                else fail(3'd4);

            //-------------------------------------------------------------------
            // The passes: r_pass = the clock of the bit period the pin is taken in
            //-------------------------------------------------------------------
            S_PASS: begin
                o_cs <= 1'b1;
                r_h  <= TW'(r_hf); r_per <= TW'({r_hf, 1'b0} - 6'd1); r_p <= TW'(r_pass);
                r_blk <= '0; r_good <= '0; r_crcbad <= '0; r_r1bad <= '0; r_tokbad <= '0;
                r_st <= S_BLK;
            end
            S_BLK: begin r_cmd <= {8'h51, w_arg, 8'h01}; r_cret <= S_BLK_R; r_st <= S_CMD; end
            S_BLK_R:
                if (r_r1 != 8'h00) begin r_r1bad <= r_r1bad + 8'd1; r_wcnt <= '0; r_st <= S_RECOV; end
                else begin r_wcnt <= '0; r_tx <= 8'hFF; r_ret <= S_TOKEN; r_st <= S_X1; end
            S_TOKEN:
                if (r_rx == 8'hFE) begin
                    r_idx <= '0; r_crc <= '0; r_tx <= 8'hFF; r_ret <= S_DATA; r_st <= S_X1;
                end
                else if (r_rx != 8'hFF || r_wcnt == 17'(TOKEN_MAX)) begin
                    r_tokbad <= r_tokbad + 8'd1; r_wcnt <= '0; r_st <= S_RECOV;
                end
                else begin r_wcnt <= r_wcnt + 17'd1; r_tx <= 8'hFF; r_ret <= S_TOKEN; r_st <= S_X1; end
            S_DATA: begin                               // r_rx = byte r_idx
                r_crc <= crc16(r_crc, r_rx);
                if (r_idx == 9'd511) r_cnt <= '0;
                else r_idx <= r_idx + 9'd1;
                r_tx <= 8'hFF; r_ret <= (r_idx == 9'd511) ? S_CRC : S_DATA; r_st <= S_X1;
            end
            S_CRC:                                      // r_rx = CRC byte r_cnt
                if (r_cnt == 4'd0) begin
                    r_crc_rx[15:8] <= r_rx; r_cnt <= 4'd1; r_tx <= 8'hFF; r_ret <= S_CRC; r_st <= S_X1;
                end
                else begin r_crc_rx[7:0] <= r_rx; r_st <= S_COUNT; end
            S_COUNT: begin
                if (r_crc_rx == r_crc) r_good <= r_good + 8'd1;
                else r_crcbad <= r_crcbad + 8'd1;
                r_st <= S_ENDB;
            end
            S_RECOV:                                    // End any block the card is sending
                if (r_wcnt == 17'(RECOVER)) r_st <= S_ENDB;
                else begin o_cs <= 1'b0; r_wcnt <= r_wcnt + 17'd1; r_tx <= 8'hFF; r_ret <= S_RECOV; r_st <= S_X1; end
            S_ENDB:
                if (r_blk == 8'(NBLK - 1)) begin
                    r_res[r_pass] <= {r_tokbad, r_r1bad, r_crcbad, r_good};
                    o_cs <= 1'b1;
                    if (r_pass == 5'({r_hf, 1'b0} - 6'd1)) begin r_busy <= 1'b0; r_fin <= 1'b1; r_st <= S_DONE; end
                    else begin r_pass <= r_pass + 5'd1; r_st <= S_PASS; end
                end
                else begin r_blk <= r_blk + 8'd1; r_st <= S_BLK; end

            S_DONE: r_busy <= 1'b0;
            default: r_st <= S_RST;
        endcase

        // A new scan: from reset, or i_start rising once a scan has ended
        if (w_restart) begin
            r_hf <= (i_half >= 5'd2 && i_half <= 5'd16) ? i_half : 5'(HALF_DEF);
            r_st <= S_RST; r_start <= 1'b0;
        end
    end : SEQ

    assign o_status = {8'(NBLK), 3'b000, r_pass, 3'b000, r_hf, r_hc, r_v2, r_code, r_err, r_fin, r_busy};
    assign o_counts = r_res[i_sel];
    assign o_led    = {r_fin, r_busy, r_err, r_code, r_v2, r_hc};

endmodule
`default_nettype wire
