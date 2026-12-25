//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        zedboard_sd_saver.sv
//  Module:      zedboard_sd_saver
//  Description:
//      Writes a console's save memory back to the SD card that zedboard_sd_loader read it
//      from: i_nblk blocks from card block i_blk0, one CMD24 each, the data read from a
//      16-bit memory (word w = bytes 2w, 2w + 1, the even one in bits 15:8, one clock of
//      read latency, as md_cart's battery port). It writes only those blocks: the loader
//      gives them (the save file of the image, zedboard_sd_image.py), so nothing else on the
//      card is ever written.
//
//      Started by i_start (a pulse) when idle, after the loader has set the card up and
//      left it (CS high): the card is in SPI mode at the fast clock, with 512-byte blocks.
//      i_hc is the loader's addressing: block numbers (SDHC) or byte addresses (v1, SDSC).
//      Per block: CS high and one byte, CS low, CMD24, R1 (up to 16 bytes), one byte of
//      gap, the token $FE, 512 bytes, two CRC bytes (not checked in SPI mode), the data
//      response (xxx0_0101 accepted), then busy (MISO low) until $FF. CS high at the end.
//
//      Its SPI pins go to the card when the loader is not busy (the board's mux): idle, CS
//      and MOSI are high and SCLK low, as the loader leaves them.
//
//      o_err_code: 1 CMD24 refused (R1 not 0), 2 data not accepted, 3 no data response,
//      4 still busy after 2^20 bytes (about a second at 9 MHz). An error ends the write;
//      o_err stays until the next i_start.
//  Date:        2026-12-25
//---------------------------------------------------------------------------------------
`default_nettype none
module zedboard_sd_saver
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int          HALF = 4,            // i_clk / (2 x HALF) <= 25 MHz
    parameter int          AW   = 15            // Memory word address width
)
(   //------------------------------------------//---------------------------------------
    // Ports                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // [CLK]
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_start,              // Pulse: write the blocks (ignored when busy)
    input  wire           i_hc,                 // Block addresses (SDHC), else byte addresses
    input  wire  [31:0]   i_blk0,               // First card block
    input  wire  [7:0]    i_nblk,               // Blocks, 1-255 (0: nothing is written)
    output logic          o_cs,                 // SD CS, low = selected
    output logic          o_sclk,               // SD CLK
    output logic          o_mosi,               // SD CMD
    input  wire           i_miso,               // SD DAT0
    output logic [AW-1:0] o_radr,               // Memory word address
    input  wire  [15:0]   i_rdat,               // Its data, one clock later
    output logic          o_busy,               // Writing
    output logic          o_err,                // The card refused (o_err_code)
    output logic [2:0]    o_err_code,
    output logic [7:0]    o_count               // Writes finished without an error (wraps)
);

    localparam int HW = $clog2(HALF + 1);

    //-----------------------------------------------------------------------------------
    // SPI mode 0 byte engine, MSB first (zedboard_sd_loader's, at one speed): MISO is
    // sampled at the end of SCLK's high phase, as the loader does since BUG-101
    //-----------------------------------------------------------------------------------
    logic [1:0]    r_miso_s;
    logic [7:0]    r_sh, r_tx, r_rx;
    logic [2:0]    r_bit;
    logic [HW-1:0] r_div;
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
        end else if (r_div == HW'(HALF - 1)) begin
            r_div <= '0;
            if (!o_sclk) begin
                o_sclk <= 1'b1;
            end else begin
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
    // Block sequencer
    //-----------------------------------------------------------------------------------
    typedef enum logic [4:0] {
        S_IDLE, S_X1, S_X2, S_BLK, S_SEL, S_CMD_B, S_R1, S_GAP, S_TOKEN,
        S_RD, S_RD_W, S_HI, S_LO, S_CRC, S_RESP, S_BUSY, S_NEXT, S_FIN, S_END
    } state_t;
    state_t      r_st, r_ret;
    logic [47:0] r_cmd;
    logic [2:0]  r_bi;
    logic [3:0]  r_tries;
    logic [1:0]  r_cnt;
    logic [7:0]  r_left;                            // Blocks still to write
    logic [31:0] r_blk;                             // Card block being written
    logic [AW-1:0] r_wadr;                          // Next memory word
    logic [7:0]  r_w;                               // Words of the block sent
    logic [7:0]  r_lo;                              // The odd byte, sent second
    logic [19:0] r_wait;
    logic        r_ok;

    always_ff @(posedge i_clk) begin : SEQ
        r_start <= 1'b0;
        if (!i_rst_n) begin
            r_st <= S_IDLE; o_cs <= 1'b1; r_tx <= 8'hFF;
            o_busy <= 1'b0; o_err <= 1'b0; o_err_code <= '0; o_count <= '0;
            o_radr <= '0;
        end else begin
            case (r_st)
                S_IDLE:
                    if (i_start && i_nblk != 8'd0) begin
                        o_busy <= 1'b1; o_err <= 1'b0; o_err_code <= '0; r_ok <= 1'b1;
                        r_left <= i_nblk; r_blk <= i_blk0; r_wadr <= '0;
                        r_st <= S_BLK;
                    end

                // One byte: send r_tx, then go to r_ret with the reply in r_rx
                S_X1: begin r_start <= 1'b1; r_st <= S_X2; end
                S_X2: if (r_done) r_st <= r_ret;

                // Deselect for a byte, select, then CMD24 with the block's address
                S_BLK: begin
                    o_cs <= 1'b1; r_tx <= 8'hFF; r_ret <= S_SEL; r_st <= S_X1;
                    r_cmd <= {8'h58, i_hc ? r_blk : (r_blk << 9), 8'h01};
                end
                S_SEL: begin o_cs <= 1'b0; r_bi <= '0; r_tx <= 8'hFF; r_ret <= S_CMD_B; r_st <= S_X1; end
                S_CMD_B:
                    if (r_bi == 3'd6) begin
                        r_tries <= '0; r_tx <= 8'hFF; r_ret <= S_R1; r_st <= S_X1;
                    end else begin
                        r_tx <= r_cmd[47:40]; r_cmd <= {r_cmd[39:0], 8'h00};
                        r_bi <= r_bi + 3'd1; r_ret <= S_CMD_B; r_st <= S_X1;
                    end
                S_R1:
                    if (r_rx == 8'h00) begin r_tx <= 8'hFF; r_ret <= S_GAP; r_st <= S_X1; end
                    else if (!r_rx[7] || r_tries == 4'd15) begin
                        o_err_code <= 3'd1; r_ok <= 1'b0; r_st <= S_FIN;
                    end else begin r_tries <= r_tries + 4'd1; r_tx <= 8'hFF; r_ret <= S_R1; r_st <= S_X1; end
                S_GAP: begin r_tx <= 8'hFE; r_ret <= S_TOKEN; r_st <= S_X1; end
                S_TOKEN: begin r_w <= '0; r_st <= S_RD; end

                // 256 words, each read from the memory and sent even byte first
                S_RD:   begin o_radr <= r_wadr; r_cnt <= '0; r_st <= S_RD_W; end
                S_RD_W:
                    if (r_cnt == 2'd2) begin
                        r_lo <= i_rdat[7:0]; r_tx <= i_rdat[15:8]; r_ret <= S_HI; r_st <= S_X1;
                    end else r_cnt <= r_cnt + 2'd1;
                S_HI: begin r_tx <= r_lo; r_ret <= S_LO; r_st <= S_X1; end
                S_LO: begin
                    r_wadr <= r_wadr + AW'(1);
                    if (r_w == 8'd255) begin r_cnt <= '0; r_tx <= 8'hFF; r_ret <= S_CRC; r_st <= S_X1; end
                    else begin r_w <= r_w + 8'd1; r_st <= S_RD; end
                end
                S_CRC:
                    if (r_cnt == 2'd1) begin r_tries <= '0; r_tx <= 8'hFF; r_ret <= S_RESP; r_st <= S_X1; end
                    else begin r_cnt <= r_cnt + 2'd1; r_tx <= 8'hFF; r_ret <= S_CRC; r_st <= S_X1; end

                // The data response, then busy until the card gives $FF
                S_RESP:
                    if (r_rx[4:0] == 5'b00101) begin
                        r_wait <= '0; r_tx <= 8'hFF; r_ret <= S_BUSY; r_st <= S_X1;
                    end else if (r_rx != 8'hFF) begin
                        o_err_code <= 3'd2; r_ok <= 1'b0; r_st <= S_FIN;
                    end else if (r_tries == 4'd15) begin
                        o_err_code <= 3'd3; r_ok <= 1'b0; r_st <= S_FIN;
                    end else begin r_tries <= r_tries + 4'd1; r_tx <= 8'hFF; r_ret <= S_RESP; r_st <= S_X1; end
                S_BUSY:
                    if (r_rx == 8'hFF) r_st <= S_NEXT;
                    else if (&r_wait) begin o_err_code <= 3'd4; r_ok <= 1'b0; r_st <= S_FIN; end
                    else begin r_wait <= r_wait + 20'd1; r_tx <= 8'hFF; r_ret <= S_BUSY; r_st <= S_X1; end
                S_NEXT:
                    if (r_left == 8'd1) r_st <= S_FIN;
                    else begin r_left <= r_left - 8'd1; r_blk <= r_blk + 32'd1; r_st <= S_BLK; end

                // Deselect, one byte so the card lets go of MISO, idle
                S_FIN: begin o_cs <= 1'b1; r_tx <= 8'hFF; r_ret <= S_END; r_st <= S_X1; end
                S_END: begin
                    o_busy <= 1'b0; o_err <= !r_ok;
                    if (r_ok) o_count <= o_count + 8'd1;
                    r_st <= S_IDLE;
                end
                default: r_st <= S_IDLE;
            endcase
        end
    end : SEQ

endmodule : zedboard_sd_saver
`default_nettype wire
