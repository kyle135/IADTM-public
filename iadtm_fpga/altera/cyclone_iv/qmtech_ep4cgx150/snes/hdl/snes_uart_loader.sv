//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        snes_uart_loader.sv
//  Module:      snes_uart_loader
//  Description:
//      Loads a cartridge over the UART (8N1) into the SDRAM, for snes_board. sw/snes_load.py
//      sends, in order:
//        "SNES"                  magic, looked for in any byte stream
//        mode                    bit 0: HiROM
//        rom_log2                ROM bytes, log 2: 15 (32 KB) to 22 (4 MB)
//        sram_code               SRAM bytes: 0 for none, else 1 KB << code (code 1..7)
//        2^rom_log2 bytes        the ROM, already padded to that size
//      From a good header on, o_loading is high (snes_board holds the SNES in reset), and
//      each two bytes become one SDRAM word write, low byte first. After the last byte
//      the loader sends "K" and the 8-bit sum of the ROM bytes, takes the new cartridge
//      settings, and drops o_loading; o_loaded stays high from then on. A bad header gets
//      "E" back and changes nothing. If the bytes stop for TIMEOUT_CLOCKS mid-ROM, it goes
//      back to looking for the magic with o_loading still high: the SDRAM holds part of a
//      ROM, so the SNES stays in reset until a whole one arrives.
//
//  Date:        2026-11-08
//---------------------------------------------------------------------------------------
`default_nettype none
module snes_uart_loader
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int          CLKS_PER_BIT   = 23,         // 21.477 MHz / 921,600 baud; 4 or more
    parameter int          TIMEOUT_CLOCKS = 1 << 24     // 0.78 s at 21.477 MHz
)
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // [CLK] Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // UART                                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_rxd,                // From the PC, idles high
    output logic          o_txd,                // To the PC, idles high
    //------------------------------------------//---------------------------------------
    // SDRAM writes (snes_cart_sdram)           // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_wr_tgl,             // Toggles to request a write
    output logic [21:1]   o_wr_word,            // Word
    output logic [15:0]   o_wr_dat,             // Data
    input  wire           i_wr_ack,             // Follows o_wr_tgl once written
    //------------------------------------------//---------------------------------------
    // Cartridge                                // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_loading,            // A ROM is arriving: hold the SNES
    output logic          o_loaded,             // A whole ROM has arrived
    output logic          o_hirom,              // HiROM
    output logic [21:0]   o_rom_mask,           // ROM bytes - 1
    output logic          o_sram_en,            // The cartridge has SRAM
    output logic [16:0]   o_sram_mask           // SRAM bytes - 1
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int BIT_W = $clog2(CLKS_PER_BIT * 2);
    localparam int TO_W  = $clog2(TIMEOUT_CLOCKS + 1);
    localparam logic [31:0] MAGIC = "SNES";

    typedef enum logic [2:0] {
        ST_HUNT, ST_MODE, ST_SIZE, ST_SRAM, ST_DATA, ST_SUM
    } state_t;

    //-----------------------------------------------------------------------------------
    //  Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    logic [2:0]    r_rx_sync;                   // RXD synchroniser, newest in bit 0
    logic          r_rx_busy;
    logic [BIT_W-1:0] r_rx_cnt;
    logic [3:0]    r_rx_bit;                    // 0 start, 1..8 data, 9 stop
    logic [7:0]    r_rx_sh;
    logic          r_rx_stb;                    // A byte arrived
    logic [7:0]    r_rx_byte;
    logic          r_tx_busy;
    logic [BIT_W-1:0] r_tx_cnt;
    logic [3:0]    r_tx_bit;
    logic [8:0]    r_tx_sh;                     // Data and stop bit, LSB first
    logic          r_tx_req;                    // A byte waits to go
    logic [7:0]    r_tx_byte;
    logic          r_tx_more;                   // A second byte follows it
    logic [7:0]    r_tx_next;
    state_t        r_state;
    logic [23:0]   r_magic;                     // Last three bytes
    logic          r_mode;
    logic [4:0]    r_log2;
    logic [2:0]    r_sram;
    logic [22:0]   r_left;                      // ROM bytes still to come
    logic [21:0]   r_adr;                       // Byte being received
    logic [7:0]    r_lo;                        // Low byte of the word
    logic [7:0]    r_sum;
    logic [TO_W-1:0] r_idle;                    // Clocks since the last byte

    // Wire / connectivity signals
    wire           w_rx;                        // Synchronised RXD

    //-----------------------------------------------------------------------------------
    //  Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_rx = r_rx_sync[2];

    //-----------------------------------------------------------------------------------
    //  Sequential logic
    //-----------------------------------------------------------------------------------
    // Receiver: a start bit, then each bit sampled in its middle; a byte with a bad stop bit
    // is dropped
    always_ff @(posedge i_clk) begin : RX
        if (!i_rst_n) begin
            r_rx_sync <= 3'b111;
            r_rx_busy <= 1'b0;
            r_rx_cnt  <= '0;
            r_rx_bit  <= '0;
            r_rx_sh   <= '0;
            r_rx_stb  <= 1'b0;
            r_rx_byte <= '0;
        end
        else begin
            r_rx_sync <= {r_rx_sync[1:0], i_rxd};
            r_rx_stb  <= 1'b0;
            if (!r_rx_busy) begin
                if (!w_rx) begin
                    // Seen a clock after the synchronised edge: sample the start bit in its
                    // middle, and every bit after it a bit time later
                    r_rx_busy <= 1'b1;
                    r_rx_cnt  <= BIT_W'(CLKS_PER_BIT / 2 - 1);
                    r_rx_bit  <= 4'd0;
                end
            end
            else if (r_rx_cnt != '0) begin
                r_rx_cnt <= r_rx_cnt - 1'b1;
            end
            else begin
                r_rx_cnt <= BIT_W'(CLKS_PER_BIT - 1);
                r_rx_bit <= r_rx_bit + 4'd1;
                if (r_rx_bit == 4'd0) begin
                    if (w_rx) r_rx_busy <= 1'b0;            // A glitch, not a start bit
                end
                else if (r_rx_bit <= 4'd8) begin
                    r_rx_sh <= {w_rx, r_rx_sh[7:1]};
                end
                else begin
                    r_rx_busy <= 1'b0;
                    if (w_rx) begin
                        r_rx_stb  <= 1'b1;
                        r_rx_byte <= r_rx_sh;
                    end
                end
            end
        end
    end : RX

    // Transmitter: start bit, 8 data bits, stop bit
    always_ff @(posedge i_clk) begin : TX
        if (!i_rst_n) begin
            o_txd     <= 1'b1;
            r_tx_busy <= 1'b0;
            r_tx_cnt  <= '0;
            r_tx_bit  <= '0;
            r_tx_sh   <= '1;
        end
        else if (!r_tx_busy) begin
            if (r_tx_req) begin
                o_txd     <= 1'b0;
                r_tx_busy <= 1'b1;
                r_tx_cnt  <= BIT_W'(CLKS_PER_BIT - 1);
                r_tx_bit  <= 4'd0;
                r_tx_sh   <= {1'b1, r_tx_byte};
            end
        end
        else if (r_tx_cnt != '0) begin
            r_tx_cnt <= r_tx_cnt - 1'b1;
        end
        else begin
            r_tx_cnt <= BIT_W'(CLKS_PER_BIT - 1);
            r_tx_bit <= r_tx_bit + 4'd1;
            if (r_tx_bit == 4'd9) begin
                r_tx_busy <= 1'b0;
            end
            else begin
                o_txd   <= r_tx_sh[0];
                r_tx_sh <= {1'b1, r_tx_sh[8:1]};
            end
        end
    end : TX

    // The protocol
    always_ff @(posedge i_clk) begin : LOAD
        if (!i_rst_n) begin
            r_state     <= ST_HUNT;
            r_magic     <= '0;
            r_mode      <= 1'b0;
            r_log2      <= '0;
            r_sram      <= '0;
            r_left      <= '0;
            r_adr       <= '0;
            r_lo        <= '0;
            r_sum       <= '0;
            r_idle      <= '0;
            r_tx_req    <= 1'b0;
            r_tx_byte   <= '0;
            r_tx_more   <= 1'b0;
            r_tx_next   <= '0;
            o_wr_tgl    <= 1'b0;
            o_wr_word   <= '0;
            o_wr_dat    <= '0;
            o_loading   <= 1'b0;
            o_loaded    <= 1'b0;
            o_hirom     <= 1'b0;
            o_rom_mask  <= '0;
            o_sram_en   <= 1'b0;
            o_sram_mask <= '0;
        end
        else begin
            // Replies: a byte goes when the transmitter takes it, then the second if any
            if (r_tx_req && !r_tx_busy) begin
                r_tx_req  <= r_tx_more;
                r_tx_byte <= r_tx_next;
                r_tx_more <= 1'b0;
            end
            if (r_rx_stb || (r_state == ST_HUNT)) r_idle <= '0;
            else if (r_idle != TO_W'(TIMEOUT_CLOCKS)) r_idle <= r_idle + 1'b1;

            unique case (r_state)
                ST_HUNT: if (r_rx_stb) begin
                    r_magic <= {r_magic[15:0], r_rx_byte};
                    if ({r_magic[23:0], r_rx_byte} == MAGIC) r_state <= ST_MODE;
                end
                ST_MODE: if (r_rx_stb) begin
                    r_mode  <= r_rx_byte[0];
                    r_state <= ST_SIZE;
                end
                ST_SIZE: if (r_rx_stb) begin
                    r_log2  <= r_rx_byte[4:0];
                    r_state <= ST_SRAM;
                end
                ST_SRAM: if (r_rx_stb) begin
                    r_magic <= '0;
                    if ((r_log2 >= 5'd15) && (r_log2 <= 5'd22) && (r_rx_byte <= 8'd7)) begin
                        r_sram    <= r_rx_byte[2:0];
                        r_left    <= 23'd1 << r_log2;
                        r_adr     <= '0;
                        r_sum     <= '0;
                        o_loading <= 1'b1;
                        r_state   <= ST_DATA;
                    end
                    else begin
                        r_tx_req  <= 1'b1;
                        r_tx_byte <= "E";
                        r_state   <= ST_HUNT;
                    end
                end
                ST_DATA: begin
                    if (r_rx_stb) begin
                        r_sum  <= r_sum + r_rx_byte;
                        r_adr  <= r_adr + 22'd1;
                        r_left <= r_left - 23'd1;
                        if (!r_adr[0]) begin
                            r_lo <= r_rx_byte;
                        end
                        else begin
                            // The SDRAM has long finished the last word: one write per
                            // two bytes, each two bit times or more apart
                            o_wr_word <= r_adr[21:1];
                            o_wr_dat  <= {r_rx_byte, r_lo};
                            o_wr_tgl  <= !o_wr_tgl;
                        end
                        if (r_left == 23'd1) r_state <= ST_SUM;
                    end
                    else if (r_idle == TO_W'(TIMEOUT_CLOCKS)) begin
                        r_state <= ST_HUNT;
                    end
                end
                ST_SUM: if (i_wr_ack == o_wr_tgl) begin
                    // The last word is in: report and run the new cartridge
                    r_tx_req    <= 1'b1;
                    r_tx_byte   <= "K";
                    r_tx_more   <= 1'b1;
                    r_tx_next   <= r_sum;
                    o_hirom     <= r_mode;
                    o_rom_mask  <= 22'((23'd1 << r_log2) - 23'd1);
                    o_sram_en   <= (r_sram != 3'd0);
                    o_sram_mask <= (r_sram == 3'd0) ? 17'd0 : 17'((18'd1024 << r_sram) - 18'd1);
                    o_loading   <= 1'b0;
                    o_loaded    <= 1'b1;
                    r_state     <= ST_HUNT;
                end
                default: r_state <= ST_HUNT;
            endcase
        end
    end : LOAD

endmodule : snes_uart_loader
`default_nettype wire
