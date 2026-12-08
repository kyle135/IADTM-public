//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        sd_sdio_core.sv
//  Module:      sd_sdio_core
//  Description:
//      Firmware-driven SD/SDIO physical-layer engine (native SD mode, 1- or 4-bit DAT).
//      Handles all bit-level framing so firmware only sequences the protocol:
//        - programmable SD_CLK divider (init <=400 kHz, then <=25/50 MHz);
//        - command TX: frames the 48-bit command (start/dir/index/arg), computes CRC7,
//          shifts it out MSB-first on CMD;
//        - response RX: waits for the CMD start bit (with timeout), shifts in a 48-bit
//          (R1/R3/R6/R7) or 136-bit (R2) response and checks CRC7; resp_type 3 (R1b,
//          CMD7/12/38) then waits for the card to release DAT0 before completing;
//        - data engine: one 512-byte block per transfer over DAT[3:0] (4-bit) or DAT0
//          (1-bit), generating/checking CRC16 per active lane, plus the write CRC-status
//          token. Payload lives in a 128x32 buffer shared with the register file.
//
//      Protocol *sequencing* (CMD0/8, ACMD41, CMD2/3/7, ACMD6, CMD16, CMD17/24, ...) is
//      left to firmware; this core executes one command (+ optional data block) per
//      i_start pulse. CMD/DAT tri-state is split into out/oe/in so the wrapper owns the
//      bidirectional pads.
//
//  Data ordering: SD sends/receives payload MSB-first; in 4-bit mode DAT[3] is the MSB of
//      each nibble and the high nibble of each byte precedes the low nibble. Bytes map to
//      the 32-bit buffer big-endian (byte 0 -> bits[31:24]).
//
//  Verification status: lint-clean (verilator). Simulated against the apb_sdcard_tb card
//      model (CRC7/CRC16, R1b busy); NOT yet brought up on hardware.
//
//  Date:        2026-07-23
//---------------------------------------------------------------------------------------
`default_nettype none
module sd_sdio_core
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer BLOCK_BYTES = 512,        // Data block size in bytes (SDHC fixed = 512)
    parameter integer BUF_WORDS   = 128,        // 32-bit words in the block buffer (512/4)
    parameter integer AW          = 7           // Buffer word-address width ($clog2(128))
)  (//------------------------------------------//---------------------------------------
    // Clock / reset                            // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // Peripheral/system clock
    input  wire            i_rst_n,              // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // Static configuration                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [15:0]     i_clk_div,           // SD_CLK half-period = (i_clk_div+1) i_clk cycles
    input  wire            i_bus_width4,         // 1 = 4-bit DAT bus, 0 = 1-bit (DAT0 only)
    input  wire            i_clk_en,            // 1 = run SD_CLK, 0 = gate it (idle low)
    //------------------------------------------//---------------------------------------
    // Command request (latched on i_start)     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_start,             // 1-cycle pulse: begin a transaction
    input  wire [5:0]      i_cmd_index,         // SD command index (0..63)
    input  wire [31:0]     i_cmd_arg,           // 32-bit command argument
    input  wire [1:0]      i_resp_type,         // 0=none, 1=48-bit, 2=136-bit(R2), 3=48-bit+busy
    input  wire            i_data_present,      // 1 = command has a data block phase
    input  wire            i_data_write,        // 1 = write block to card, 0 = read from card
    //------------------------------------------//---------------------------------------
    // Block buffer port (firmware side, synchronous) // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_buf_we,            // Firmware buffer write enable (use only when idle)
    input  wire [AW-1:0]   i_buf_addr,          // Firmware buffer word address
    input  wire [31:0]     i_buf_wdata,         // Firmware buffer write data
    output wire [31:0]     o_buf_rdata,         // Firmware buffer read data (registered: the word at i_buf_addr a cycle earlier)
    //------------------------------------------//---------------------------------------
    // Status / results                         // Descriptions
    //------------------------------------------//---------------------------------------
    output wire            o_busy,              // 1 = transaction in progress
    output wire            o_done,              // 1-cycle pulse when the transaction completes
    output wire [127:0]    o_resp,              // Captured response (R2 = 128-bit CID/CSD)
    output wire            o_cmd_crc_err,       // Response CRC7 mismatch (until next start)
    output wire            o_cmd_timeout,       // No response start bit before timeout
    output wire            o_dat_crc_err,       // Data-block CRC16 mismatch / timeout
    output wire            o_dat0_busy,         // Card pulling DAT0 low (programming busy)
    //------------------------------------------//---------------------------------------
    // SD pads (tri-state split; wrapper owns the inout pads) // Descriptions
    //------------------------------------------//---------------------------------------
    output wire            o_sd_clk,            // SD clock to the card
    output wire            o_cmd_out,           // CMD line drive value
    output wire            o_cmd_oe,            // CMD line output-enable (1=drive)
    input  wire            i_cmd_in,            // CMD line sampled value
    output wire [3:0]      o_dat_out,           // DAT[3:0] drive value
    output wire            o_dat_oe,            // DAT[3:0] output-enable (1=drive all four)
    input  wire [3:0]      i_dat_in             // DAT[3:0] sampled value
);
    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int BLOCK_BITS  = BLOCK_BYTES*8; // 4096 payload bits per block
    localparam int N_ELEM_4    = BLOCK_BITS/4;  // 1024 nibbles in 4-bit mode
    localparam int N_ELEM_1    = BLOCK_BITS;    // 4096 bits  in 1-bit mode
    localparam [31:0] RESP_TO  = 32'd200_000;   // Response/data start-bit timeout (SD ticks)

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef enum logic [3:0] {
        ST_IDLE,                                // Waiting for i_start
        ST_CMD_TX,                              // Command bits shifted out
        ST_RESP_WAIT,                           // Wait for response start bit from card
        ST_RESP_RX,                             // Response bits shifted in
        ST_RESP_CHK,                            // Response CRC7 check
        ST_RESP_BUSY,                           // R1b: wait for card to release DAT0 (busy)
        ST_DAT_RWAIT,                           // Wait for data start bit from card
        ST_DAT_READ,                            // Data read from card 
        ST_DAT_RCRC,                            // Data CRC16 check  
        ST_DAT_WSETUP,                          // Drive start bit, prefetch first word
        ST_DAT_WRITE,                           // Data write to card
        ST_DAT_WCRC,                            // Drive CRC16 to card
        ST_DAT_WACK,                            // Wait for card to release DAT0 (busy)
        ST_DONE                                 // Transaction complete, return to idle
    } state_t;

    //-----------------------------------------------------------------------------------
    //  Tasks & Functions
    //-----------------------------------------------------------------------------------
    // Bit-serial CRC step functions - CRC7: x^7 + x^3 + 1 (command/response), MSB-first.
    function automatic logic [6:0] crc7_step(input logic [6:0] c, input logic d);
        logic inv;
        begin
            inv          = d ^ c[6];
            crc7_step    = {c[5:0], 1'b0};
            crc7_step[0] = inv;
            crc7_step[3] = crc7_step[3] ^ inv;
        end
    endfunction
    // CRC16-CCITT: x^16 + x^12 + x^5 + 1 (data), MSB-first.
    function automatic logic [15:0] crc16_step(input logic [15:0] c, input logic d);
        logic inv;
        begin
            inv           = d ^ c[15];
            crc16_step    = {c[14:0], 1'b0};
            crc16_step[0]  = crc16_step[0]  ^ inv;
            crc16_step[5]  = crc16_step[5]  ^ inv;
            crc16_step[12] = crc16_step[12] ^ inv;
        end
    endfunction

    //-----------------------------------------------------------------------------------
    // Local nets / registers
    //-----------------------------------------------------------------------------------
    // Clock generation                 //-----------------------------------------------
    logic [  15:0] r_clk_cnt;           // CLKDIV counter (half-period) 
    logic          r_sd_clk;            // 
    logic          w_tick;              //
    logic          w_fall;              //
    logic          w_rise;              // 
    // FSM + status                     //-----------------------------------------------
    state_t        r_state;             // current state
    logic          r_done;              // 1-cycle pulse when transaction completes
    logic          r_cmd_crc_err;       // response CRC7 mismatch (until next start)
    logic          r_cmd_timeout;       // no response start bit before timeout
    logic          r_dat_crc_err;       // data-block CRC16 mismatch / timeout
    logic [  31:0] r_timeout;           // response/data start-bit timeout counter
    // Command / response               //-----------------------------------------------
    logic [  47:0] r_cmd_sh;            // command shift register (48 bits)
    logic [   7:0] r_bit;               // 
    logic [ 135:0] r_resp_sh;           // 
    logic [   7:0] r_resp_len;          //
    logic [   1:0] r_resp_type_l;       //
    logic          r_data_present_l;    //
    logic          r_data_write_l;      // 
    // Data engine                      //---------------------------------------------------
    logic [  12:0] r_delem;             // payload element counter
    logic [  12:0] w_elem_last;         // terminal element index
    logic [   4:0] r_wcnt;              // bits/nibbles accumulated toward current word
    logic [AW-1:0] r_waddr;             // engine buffer word address
    logic [  31:0] r_acc;               // read accumulator
    logic [  31:0] r_wsh;               // write shift register (current word)
    logic [   3:0] r_dcrc_cnt;          // CRC16 shift counter (4-bit lanes)
    logic [  15:0] r_crc16    [3:0];    // per-lane CRC16 gen/check
    logic [  15:0] r_crc16_rx [3:0];    // per-lane received CRC16
    logic [   2:0] r_wack;              // wait for card to release DAT0 (busy) after write
    // Pad drives                       //---------------------------------------
    logic          r_cmd_out;           // 
    logic          r_cmd_oe;            //
    logic          r_dat_oe;            //
    logic [   3:0] r_dat_out;           //
    // Block buffer (firmware + engine, mutually exclusive in time). One write port and one
    // registered read port, so it maps to a single block RAM (HW-023: three asynchronous
    // reads built it from 4,096 registers and about 5,200 LEs on the GX150).
    logic [  31:0] r_buf [0:BUF_WORDS-1];
    logic [  31:0] r_buf_rdata;         // Read port: r_buf[w_rd_addr] one cycle later
    logic [AW-1:0] w_rd_addr;           // Engine address while busy, firmware address while idle
    logic          r_wsetup_seen;       // WSETUP has held read address 0 for a cycle
    // CRC7 recomputation for response check
    logic [   6:0] v_c7;                   //

    integer li;
    // Block buffer writes (firmware write when idle; engine write during read-from-card)
    logic          w_eng_buf_we;
    logic [AW-1:0] w_eng_buf_addr;
    logic [  31:0] w_eng_buf_wdata;


    //-----------------------------------------------------------------------------------
    // Continuous assignments
    //-----------------------------------------------------------------------------------
    assign o_sd_clk      = r_sd_clk & i_clk_en;
    assign o_cmd_out     = r_cmd_out;
    assign o_cmd_oe      = r_cmd_oe;
    assign o_dat_out     = r_dat_out;
    assign o_dat_oe      = r_dat_oe;
    assign o_busy        = (r_state != ST_IDLE);
    assign o_done        = r_done;
    assign o_resp        = r_resp_sh[127:0];
    assign o_cmd_crc_err = r_cmd_crc_err;
    assign o_cmd_timeout = r_cmd_timeout;
    assign o_dat_crc_err = r_dat_crc_err;
    assign o_dat0_busy   = ((r_state == ST_DAT_WACK) | (r_state == ST_RESP_BUSY)) & ~i_dat_in[0];
    // Firmware reads only while idle (its pointer is a register that settles at least a
    // cycle before an APB access phase). While busy the engine reads: word 0 in WSETUP,
    // then the next word at r_waddr, which changes only on a word boundary.
    assign w_rd_addr     = !o_busy                     ? i_buf_addr :
                           (r_state == ST_DAT_WSETUP)  ? '0         : r_waddr;
    assign o_buf_rdata   = r_buf_rdata;

    assign w_tick = (r_clk_cnt >= i_clk_div);   // >= so lowering CLKDIV can't stall the counter
    assign w_fall =  w_tick &  r_sd_clk;   // SD_CLK about to fall (host drives here)
    assign w_rise =  w_tick & ~r_sd_clk;   // SD_CLK about to rise (host samples here)
    assign w_elem_last = i_bus_width4 ? 13'(N_ELEM_4 - 1) : 13'(N_ELEM_1 - 1);

    
    // CRC7 of the received response, from bit 127 (R2) or bit 47 (48-bit responses)
    // down to bit 8. BUG-FIX: these two ranges were previously swapped (R2 used the
    // 48-bit range and vice versa), which made cmd_crc_err spurious for real content.
    // A function with its own loop variable and accumulator: the block it replaces
    // shared li with the FSM and read v_c7 back, which Verilator reported as a
    // multi-driven variable and a combinational loop.
    function automatic logic [6:0] resp_crc7(input logic [135:0] sh, input logic is_r2);
        logic [6:0] c;
        begin
            c = 7'd0;
            for (int b = 127; b >= 8; b--)
                if (is_r2 || b <= 47) c = crc7_step(c, sh[b]);
            resp_crc7 = c;
        end
    endfunction

    assign v_c7 = resp_crc7(r_resp_sh, r_resp_type_l == 2'd2);


    //-----------------------------------------------------------------------------------
    // SD clock divider
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk or negedge i_rst_n) begin : CLKGEN
        if (!i_rst_n) begin
            r_clk_cnt <= 16'd0;
            r_sd_clk  <= 1'b0;
        end
        else if (w_tick) begin
            r_clk_cnt <= 16'd0;
            r_sd_clk  <= ~r_sd_clk;
        end
        else r_clk_cnt <= r_clk_cnt + 16'd1;
    end : CLKGEN

    //-----------------------------------------------------------------------------------
    // Block buffer writes (firmware write when idle; engine write during read-from-card)
    //-----------------------------------------------------------------------------------

    always_ff @(posedge i_clk) begin : BUFWR
        if (i_buf_we && !o_busy)      r_buf[i_buf_addr]     <= i_buf_wdata;
        else if (w_eng_buf_we)        r_buf[w_eng_buf_addr] <= w_eng_buf_wdata;
    end : BUFWR

    always_ff @(posedge i_clk) begin : BUFRD
        r_buf_rdata   <= r_buf[w_rd_addr];
        r_wsetup_seen <= (r_state == ST_DAT_WSETUP);
    end : BUFRD

    //-----------------------------------------------------------------------------------
    // Main transaction FSM
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk or negedge i_rst_n) begin : FSM
        if (!i_rst_n) begin
            r_state       <= ST_IDLE;
            r_done        <= 1'b0;
            r_cmd_crc_err <= 1'b0;
            r_cmd_timeout <= 1'b0;
            r_dat_crc_err <= 1'b0;
            r_cmd_out     <= 1'b1;
            r_cmd_oe      <= 1'b0;
            r_dat_out     <= 4'hF;
            r_dat_oe      <= 1'b0;
            r_bit         <= 8'd0;
            r_waddr       <= '0;
        end
        else begin
            r_done          <= 1'b0;
            w_eng_buf_we    <= 1'b0;
            w_eng_buf_addr  <= r_waddr;
            w_eng_buf_wdata <= r_acc;

            case (r_state)
                //-----------------------------------------------------------------------
                ST_IDLE: begin
                    r_cmd_oe <= 1'b0;
                    r_dat_oe <= 1'b0;
                    if (i_start) begin
                        logic [39:0] frame40;
                        logic [6:0]  c7;
                        frame40 = {1'b0, 1'b1, i_cmd_index, i_cmd_arg};
                        c7 = 7'd0;
                        for (li = 39; li >= 0; li = li - 1)
                            c7 = crc7_step(c7, frame40[li]);
                        r_cmd_sh         <= {frame40, c7, 1'b1};
                        r_resp_type_l    <= i_resp_type;
                        r_data_present_l <= i_data_present;
                        r_data_write_l   <= i_data_write;
                        r_resp_len       <= (i_resp_type == 2'd2) ? 8'd136 : 8'd48;
                        r_cmd_crc_err    <= 1'b0;
                        r_cmd_timeout    <= 1'b0;
                        r_dat_crc_err    <= 1'b0;
                        r_bit            <= 8'd47;
                        r_cmd_oe         <= 1'b1;
                        r_cmd_out        <= 1'b1;   // start bit goes out on the first SD_CLK fall
                        r_state          <= ST_CMD_TX;
                    end
                end
                //-----------------------------------------------------------------------
                ST_CMD_TX: begin
                    r_cmd_oe <= 1'b1;
                    if (w_fall) begin
                        r_cmd_out <= r_cmd_sh[r_bit[5:0]];
                        if (r_bit == 8'd0) begin
                            if (r_resp_type_l == 2'd0) begin
                                r_cmd_oe <= 1'b0;
                                r_timeout <= RESP_TO;
                                if (r_data_present_l)
                                    r_state <= state_t'(r_data_write_l ? ST_DAT_WSETUP : ST_DAT_RWAIT);
                                else
                                    r_state <= ST_DONE;
                            end
                            else begin
                                r_cmd_oe  <= 1'b0;
                                r_timeout <= RESP_TO;
                                r_bit     <= 8'd0;
                                r_state   <= ST_RESP_WAIT;
                            end
                        end
                        else r_bit <= r_bit - 8'd1;
                    end
                end
                //-----------------------------------------------------------------------
                ST_RESP_WAIT: begin
                    r_cmd_oe <= 1'b0;
                    if (w_rise) begin
                        if (i_cmd_in == 1'b0) begin           // start bit captured (frame MSB=0)
                            r_resp_sh <= 136'd0;
                            r_bit     <= 8'd1;
                            r_state   <= ST_RESP_RX;
                        end
                        else if (r_timeout == 32'd0) begin
                            r_cmd_timeout <= 1'b1;
                            r_state       <= ST_DONE;
                        end
                        else r_timeout <= r_timeout - 32'd1;
                    end
                end
                ST_RESP_RX: begin
                    if (w_rise) begin
                        r_resp_sh <= {r_resp_sh[134:0], i_cmd_in};
                        if (r_bit == (r_resp_len - 8'd1))
                            r_state <= ST_RESP_CHK;   // full frame assembled by next cycle
                        else
                            r_bit <= r_bit + 8'd1;
                    end
                end
                ST_RESP_CHK: begin
                    // Recompute CRC7 over the assembled response content and compare to the
                    // CRC field [7:1]. Content = [47:8] (48-bit) or [127:8] (R2). Firmware
                    // should ignore this flag for R3/OCR (CMD41/58), which carries no CRC.

                    r_cmd_crc_err <= (v_c7 != r_resp_sh[7:1]);
                    r_timeout     <= RESP_TO;
                    if (r_resp_type_l == 2'd3) begin
                        r_wack  <= 3'd0;
                        r_state <= ST_RESP_BUSY;
                    end
                    else if (r_data_present_l)
                        r_state <= state_t'(r_data_write_l ? ST_DAT_WSETUP : ST_DAT_RWAIT);
                    else
                        r_state <= ST_DONE;
                end
                //-----------------------------------------------------------------------
                // R1b: the card may hold DAT0 low after the response (CMD7/12/38)
                //-----------------------------------------------------------------------
                ST_RESP_BUSY: begin
                    r_dat_oe <= 1'b0;
                    if (w_rise) begin
                        if (r_wack != 3'd7) r_wack <= r_wack + 3'd1;   // busy can start a few clocks late
                        else if (i_dat_in[0]) begin
                            if (r_data_present_l)
                                r_state <= state_t'(r_data_write_l ? ST_DAT_WSETUP : ST_DAT_RWAIT);
                            else
                                r_state <= ST_DONE;
                        end
                    end
                end
                //-----------------------------------------------------------------------
                // DATA READ
                //-----------------------------------------------------------------------
                ST_DAT_RWAIT: begin
                    r_dat_oe <= 1'b0;
                    if (w_rise) begin
                        if (i_dat_in[0] == 1'b0) begin
                            r_delem <= 13'd0;
                            r_wcnt  <= 5'd0;
                            r_waddr <= '0;
                            r_acc   <= 32'd0;
                            for (li = 0; li < 4; li = li + 1) r_crc16[li] <= 16'd0;
                            r_state <= ST_DAT_READ;
                        end
                        else if (r_timeout == 32'd0) begin
                            r_dat_crc_err <= 1'b1;
                            r_state       <= ST_DONE;
                        end
                        else r_timeout <= r_timeout - 32'd1;
                    end
                end
                ST_DAT_READ: begin
                    if (w_rise) begin
                        logic [31:0] v_acc;
                        logic        v_word_done;
                        if (i_bus_width4) begin
                            v_acc = {r_acc[27:0], i_dat_in};
                            for (li = 0; li < 4; li = li + 1)
                                r_crc16[li] <= crc16_step(r_crc16[li], i_dat_in[li]);
                            v_word_done = (r_wcnt == 5'd7);      // 8 nibbles = 1 word
                        end
                        else begin
                            v_acc = {r_acc[30:0], i_dat_in[0]};
                            r_crc16[0] <= crc16_step(r_crc16[0], i_dat_in[0]);
                            v_word_done = (r_wcnt == 5'd31);     // 32 bits = 1 word
                        end
                        r_acc <= v_acc;
                        if (v_word_done) begin
                            w_eng_buf_we    <= 1'b1;
                            w_eng_buf_addr  <= r_waddr;
                            w_eng_buf_wdata <= v_acc;
                            r_waddr <= r_waddr + 1'b1;
                            r_wcnt  <= 5'd0;
                        end
                        else r_wcnt <= r_wcnt + 5'd1;

                        if (r_delem == w_elem_last) begin
                            r_dcrc_cnt <= 4'd0;
                            for (li = 0; li < 4; li = li + 1) r_crc16_rx[li] <= 16'd0;
                            r_state <= ST_DAT_RCRC;
                        end
                        else r_delem <= r_delem + 13'd1;
                    end
                end
                ST_DAT_RCRC: begin
                    if (w_rise) begin
                        for (li = 0; li < 4; li = li + 1)
                            r_crc16_rx[li] <= {r_crc16_rx[li][14:0], i_dat_in[li]};
                        if (r_dcrc_cnt == 4'd15) begin
                            if (i_bus_width4) begin
                                for (li = 0; li < 4; li = li + 1)
                                    if ({r_crc16_rx[li][14:0], i_dat_in[li]} != r_crc16[li])
                                        r_dat_crc_err <= 1'b1;
                            end
                            else if ({r_crc16_rx[0][14:0], i_dat_in[0]} != r_crc16[0])
                                r_dat_crc_err <= 1'b1;
                            r_state <= ST_DONE;
                        end
                        else r_dcrc_cnt <= r_dcrc_cnt + 4'd1;
                    end
                end
                //-----------------------------------------------------------------------
                // DATA WRITE
                //-----------------------------------------------------------------------
                ST_DAT_WSETUP: begin
                    r_dat_oe <= 1'b1;
                    if (w_fall && r_wsetup_seen) begin           // word 0 is on the read port
                        r_dat_out <= 4'h0;                       // start bit
                        r_delem   <= 13'd0;
                        r_wcnt    <= 5'd0;
                        r_waddr   <= 'd1;                        // word 0 pre-fetched below
                        r_wsh     <= r_buf_rdata;
                        for (li = 0; li < 4; li = li + 1) r_crc16[li] <= 16'd0;
                        r_state   <= ST_DAT_WRITE;
                    end
                end
                ST_DAT_WRITE: begin
                    r_dat_oe <= 1'b1;
                    if (w_fall) begin
                        logic [3:0] nib;
                        logic       v_word_done;
                        if (i_bus_width4) begin
                            nib = r_wsh[31:28];
                            r_wsh <= {r_wsh[27:0], 4'h0};
                            for (li = 0; li < 4; li = li + 1)
                                r_crc16[li] <= crc16_step(r_crc16[li], nib[li]);
                            r_dat_out   <= nib;
                            v_word_done = (r_wcnt == 5'd7);
                        end
                        else begin
                            nib = {3'b111, r_wsh[31]};
                            r_wsh <= {r_wsh[30:0], 1'b0};
                            r_crc16[0] <= crc16_step(r_crc16[0], r_wsh[31]);
                            r_dat_out   <= nib;
                            v_word_done = (r_wcnt == 5'd31);
                        end
                        if (v_word_done) begin
                            r_wsh   <= r_buf_rdata;              // next word (r_waddr, prefetched)
                            r_waddr <= r_waddr + 1'b1;
                            r_wcnt  <= 5'd0;
                        end
                        else r_wcnt <= r_wcnt + 5'd1;

                        if (r_delem == w_elem_last) begin
                            r_dcrc_cnt <= 4'd0;
                            r_state    <= ST_DAT_WCRC;
                        end
                        else r_delem <= r_delem + 13'd1;
                    end
                end
                ST_DAT_WCRC: begin
                    r_dat_oe <= 1'b1;
                    if (w_fall) begin
                        for (li = 0; li < 4; li = li + 1) begin
                            r_dat_out[li] <= r_crc16[li][15];
                            r_crc16[li]   <= {r_crc16[li][14:0], 1'b0};
                        end
                        if (r_dcrc_cnt == 4'd15) begin
                            r_wack  <= 3'd0;
                            r_state <= ST_DAT_WACK;
                        end
                        else r_dcrc_cnt <= r_dcrc_cnt + 4'd1;
                    end
                end
                ST_DAT_WACK: begin
                    r_dat_oe <= 1'b0;
                    if (w_rise) begin
                        if (r_wack < 3'd4) r_wack <= r_wack + 3'd1;
                        else if (i_dat_in[0]) r_state <= ST_DONE;  // busy cleared
                    end
                end
                //-----------------------------------------------------------------------
                ST_DONE: begin
                    r_done   <= 1'b1;
                    r_cmd_oe <= 1'b0;
                    r_dat_oe <= 1'b0;
                    r_state  <= ST_IDLE;
                end
                default: r_state <= ST_IDLE;
            endcase
        end
    end : FSM

endmodule : sd_sdio_core
`default_nettype wire
