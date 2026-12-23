//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        snes_sd_loader.sv
//  Module:      snes_sd_loader
//  Description:
//      Copies an SNES ROM from an SD card (SPI mode, e.g. a Digilent PmodSD) into the
//      board's built-in ROM after reset, before the SNES starts. Read only: nothing is
//      ever written to the card.
//
//      Card layout (written by sw/snes_sd_image.py, raw from block 0):
//        block 0      marker: "IADTMSNS" at bytes 0-7, byte 8 = 1 for HiROM, bytes 9-10 =
//                     ROM blocks N (little endian, 1 to 2^(ADR_W-9)), byte 11 = SRAM size
//                     as in the cartridge header (0 none, else 2^n KB; images made before
//                     it existed hold 0 there)
//        block 1..N   the ROM (sw/snes_sd_image.py mirrors it to a power of two)
//      Without the marker (an ordinary card, no card, or any error) nothing is written
//      and the built-in ROM is left as it was.
//
//      Command sequence as iCESugar_sd_reader's sd_reader (Hardware Verified): 80 idle
//      clocks, CMD0, CMD8, CMD55 + ACMD41, CMD58 (v2) or CMD16 (v1), then CMD17 per
//      block (block addresses on SDHC/SDXC, byte addresses otherwise). The SPI clock is
//      i_clk / (2 * HALF_SLOW) until the card is ready, then i_clk / (2 * HALF_FAST).
//      MISO goes through two flops and is sampled at the end of SCLK's high phase, in the
//      clock SCLK falls, so the card's bit has a whole SCLK period less two clocks to come
//      back (279 ns at 21.5 MHz and HALF_FAST 4); sampling as SCLK rose, before 2026-12-23,
//      left half a period less two clocks (BUG-101).
//
//      o_err_code: 1 CMD0, 2 CMD8, 3 ACMD41, 4 CMD58/CMD16, 5 CMD17, 6 data token.
//
//  Date:        2026-12-04
//---------------------------------------------------------------------------------------
`default_nettype none
module snes_sd_loader
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int        ADR_W     = 17,        // Largest ROM, bytes, log 2 (>= 10)
    parameter int        HALF_SLOW = 43,        // 21.477 MHz / 86 = 250 kHz during setup
    parameter int        HALF_FAST = 4          // 21.477 MHz / 8 = 2.68 MHz for the data
)
(   //------------------------------------------//---------------------------------------
    // Ports                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire              i_clk,             // [CLK]
    input  wire              i_rst_n,           // Active-low synchronous reset: starts a load
    output logic             o_cs,              // SD CS (DAT3), low = selected
    output logic             o_sclk,            // SD CLK
    output logic             o_mosi,            // SD CMD
    input  wire              i_miso,            // SD DAT0 (pull-up on the pin)
    output logic             o_we,              // ROM write
    output logic [ADR_W-1:0] o_wadr,            // ROM byte
    output logic [7:0]       o_wdat,            // ROM data
    output logic             o_hirom,           // The loaded ROM is HiROM
    output logic [15:0]      o_blocks,          // Its length in 512-byte blocks
    output logic [3:0]       o_sram,            // Its SRAM size code (0 none, else 2^n KB)
    output logic             o_busy,            // Working: hold the SNES in reset
    output logic             o_loaded,          // A ROM was loaded
    output logic             o_none,            // The card works but has no marker
    output logic             o_err,             // The card did not answer as expected
    output logic [2:0]       o_err_code         // Which step failed
);

    localparam int BLOCKS = 1 << (ADR_W - 9);
    localparam int HW     = $clog2(HALF_SLOW + 1);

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
    // Card sequencer
    //-----------------------------------------------------------------------------------
    typedef enum logic [4:0] {
        S_PWR, S_X1, S_X2, S_CMD, S_CMD_A, S_CMD_B, S_CMD_R,
        S_CMD0, S_CMD0_R, S_CMD8, S_CMD8_R, S_CMD8_X, S_ACMD, S_ACMD55, S_ACMD41,
        S_CMD58, S_CMD58R, S_CMD58X, S_CMD16, S_CMD16R,
        S_READ, S_READ_R, S_TOKEN, S_DATA, S_CRC, S_NEXT, S_FIN, S_DONE
    } state_t;

    state_t      r_st, r_ret, r_cret;
    logic [47:0] r_cmd;
    logic [2:0]  r_bi;
    logic [3:0]  r_tries, r_cnt, r_rcnt;
    logic [7:0]  r_r1;
    logic [11:0] r_acnt;
    logic [13:0] r_wcnt;
    logic [8:0]  r_idx;
    logic [ADR_W-9:0] r_blk;                        // Card block: 0 marker, 1..BLOCKS ROM
    logic        r_v2, r_hc, r_ok;
    logic [15:0] r_nblk;
    logic [3:0]  r_sram;
    wire         w_nblk_ok = (r_nblk != 16'd0) && (r_nblk <= 16'(BLOCKS));
    logic [31:0] w_arg;

    assign w_arg = r_hc ? 32'(r_blk) : (32'(r_blk) << 9);
    assign o_blocks = r_nblk;
    assign o_sram   = r_sram;

    always_ff @(posedge i_clk) begin : SEQ
        r_start <= 1'b0;
        o_we    <= 1'b0;
        if (!i_rst_n) begin
            r_st <= S_PWR; o_cs <= 1'b1; r_tx <= 8'hFF; r_half <= HW'(HALF_SLOW - 1);
            r_cnt <= '0; r_rcnt <= '0; r_acnt <= '0; r_v2 <= 1'b0; r_hc <= 1'b0;
            r_blk <= '0; r_ok <= 1'b1; r_nblk <= '0; r_sram <= '0;
            o_hirom <= 1'b0; o_busy <= 1'b1; o_loaded <= 1'b0; o_none <= 1'b0;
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

                // At least 74 clocks with CS and MOSI high
                S_PWR:
                    if (r_cnt == 4'd10) r_st <= S_CMD0;
                    else begin r_cnt <= r_cnt + 4'd1; r_tx <= 8'hFF; r_ret <= S_PWR; r_st <= S_X1; end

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
                    if (r_cnt == 4'd3) begin r_half <= HW'(HALF_FAST - 1); r_st <= S_READ; end
                    else begin r_cnt <= r_cnt + 4'd1; r_tx <= 8'hFF; r_ret <= S_CMD58X; r_st <= S_X1; end
                end

                S_CMD16: begin r_cmd <= 48'h50_0000_0200_01; r_cret <= S_CMD16R; r_st <= S_CMD; end
                S_CMD16R:
                    if (r_r1 == 8'h00) begin r_half <= HW'(HALF_FAST - 1); r_st <= S_READ; end
                    else begin o_err_code <= 3'd4; r_st <= S_FIN; r_ok <= 1'b0; end

                // CMD17 for block r_blk
                S_READ: begin r_cmd <= {8'h51, w_arg, 8'h01}; r_cret <= S_READ_R; r_st <= S_CMD; end
                S_READ_R:
                    if (r_r1 != 8'h00) begin o_err_code <= 3'd5; r_st <= S_FIN; r_ok <= 1'b0; end
                    else begin r_wcnt <= '0; r_tx <= 8'hFF; r_ret <= S_TOKEN; r_st <= S_X1; end
                S_TOKEN:
                    if (r_rx == 8'hFE) begin r_idx <= '0; r_tx <= 8'hFF; r_ret <= S_DATA; r_st <= S_X1; end
                    else if (r_rx != 8'hFF || r_wcnt == 14'h3FFF) begin
                        o_err_code <= 3'd6; r_st <= S_FIN; r_ok <= 1'b0;
                    end else begin r_wcnt <= r_wcnt + 14'd1; r_tx <= 8'hFF; r_ret <= S_TOKEN; r_st <= S_X1; end
                S_DATA: begin                                       // r_rx = byte r_idx
                    if (r_blk == '0) begin                          // The marker
                        case (r_idx)
                            9'd0: r_ok <= (r_rx == "I");
                            9'd1: r_ok <= r_ok && (r_rx == "A");
                            9'd2: r_ok <= r_ok && (r_rx == "D");
                            9'd3: r_ok <= r_ok && (r_rx == "T");
                            9'd4: r_ok <= r_ok && (r_rx == "M");
                            9'd5: r_ok <= r_ok && (r_rx == "S");
                            9'd6: r_ok <= r_ok && (r_rx == "N");
                            9'd7: r_ok <= r_ok && (r_rx == "S");
                            9'd8: o_hirom <= r_rx[0];
                            9'd9: r_nblk[7:0]  <= r_rx;
                            9'd10: r_nblk[15:8] <= r_rx;
                            9'd11: r_sram <= (r_rx > 8'd7) ? 4'd7 : r_rx[3:0];
                            default: ;
                        endcase
                    end else begin
                        o_we   <= 1'b1;
                        o_wadr <= (ADR_W'(r_blk - 1'b1) << 9) | ADR_W'(r_idx);
                        o_wdat <= r_rx;
                    end
                    if (r_idx == 9'd511) begin r_cnt <= '0; r_tx <= 8'hFF; r_ret <= S_CRC; r_st <= S_X1; end
                    else begin r_idx <= r_idx + 9'd1; r_tx <= 8'hFF; r_ret <= S_DATA; r_st <= S_X1; end
                end
                S_CRC:                                              // Two CRC bytes, unchecked
                    if (r_cnt == 4'd1) r_st <= S_NEXT;
                    else begin r_cnt <= r_cnt + 4'd1; r_tx <= 8'hFF; r_ret <= S_CRC; r_st <= S_X1; end
                S_NEXT:
                    if (r_blk == '0 && !(r_ok && w_nblk_ok)) begin
                        o_none <= 1'b1; r_st <= S_FIN;              // No marker: leave the ROM
                    end else if (r_blk == (ADR_W-8)'(r_nblk)) begin
                        o_loaded <= 1'b1; r_st <= S_FIN;
                    end else begin
                        r_blk <= r_blk + 1'b1; r_st <= S_READ;
                    end

                S_FIN: begin
                    o_err <= !r_ok && !o_none;
                    if (!o_loaded) o_hirom <= 1'b0;
                    o_cs <= 1'b1; r_tx <= 8'hFF; r_ret <= S_DONE; r_st <= S_X1;
                end
                S_DONE: o_busy <= 1'b0;
                default: r_st <= S_DONE;
            endcase
        end
    end : SEQ

endmodule
`default_nettype wire
