//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        scn2681_channel.sv
//  Module:      scn2681_channel
//  Description:
//      One of the two full-duplex channels of an SCN2681: mode registers, command
//      register, transmitter with its holding register, receiver with its three-character
//      FIFO, status register, and the echo and loopback modes. The parent supplies the
//      clock waves, one-clock access strobes and synchronized pins.
//
//  Date:        2026-12-22
//---------------------------------------------------------------------------------------
`default_nettype none
module scn2681_channel
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // System clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Baud clocks                              // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_tx_wave,            // Transmitter clock
    input  wire           i_tx_x1,              // 1: i_tx_wave is 1x, 0: 16x
    input  wire           i_rx_wave,            // Receiver clock
    input  wire           i_rx_x1,              // 1: i_rx_wave is 1x, 0: 16x
    output logic          o_txc_1x,             // Transmitter's 1x clock
    output logic          o_rxc_1x,             // Receiver's 1x clock
    //------------------------------------------//---------------------------------------
    // Register access (one-clock strobes)      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_mr_wr,              // Write MR1 or MR2
    input  wire           i_mr_rd,              // Read MR1 or MR2 (moves the pointer)
    input  wire           i_cr_wr,              // Write the command register
    input  wire           i_thr_wr,             // Write the transmit holding register
    input  wire           i_rhr_rd,             // Read the receive holding register
    input  wire  [7:0]    i_wdat,               // Write data
    output logic [7:0]    o_mr,                 // MR1 or MR2, as the pointer says
    output logic [7:0]    o_sr,                 // Status register
    output logic [7:0]    o_rhr,                // Oldest received character
    //------------------------------------------//---------------------------------------
    // Interrupt sources                        // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_tx_rdy,             // TxRDY
    output logic          o_rx_int,             // RxRDY, or FFULL when MR1[6] is set
    output logic          o_delta_break,        // A break began or ended
    //------------------------------------------//---------------------------------------
    // Pins                                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_rxd,                // Receive data, synchronized
    output logic          o_txd,                // Transmit data
    input  wire           i_cts_n,              // Clear to send, synchronized
    output logic          o_rts_block,          // RxRTS: hold the RTS output high
    output logic          o_rts_clr             // TxRTS: clear the RTS bit of the OPR
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [1:0] MODE_ECHO   = 2'b01; // MR2[7:6]: automatic echo
    localparam logic [1:0] MODE_LOCAL  = 2'b10; // MR2[7:6]: local loopback
    localparam logic [1:0] MODE_REMOTE = 2'b11; // MR2[7:6]: remote loopback

    localparam logic [2:0] CMD_MR_PTR  = 3'd1;  // CR[6:4]: point at MR1
    localparam logic [2:0] CMD_RX_RST  = 3'd2;  // CR[6:4]: reset the receiver
    localparam logic [2:0] CMD_TX_RST  = 3'd3;  // CR[6:4]: reset the transmitter
    localparam logic [2:0] CMD_ERR_RST = 3'd4;  // CR[6:4]: reset the error status
    localparam logic [2:0] CMD_BRK_INT = 3'd5;  // CR[6:4]: reset the break interrupt
    localparam logic [2:0] CMD_BRK_ON  = 3'd6;  // CR[6:4]: start a break
    localparam logic [2:0] CMD_BRK_OFF = 3'd7;  // CR[6:4]: stop the break

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef enum logic [1:0] {S_TX_IDLE, S_TX_SHIFT, S_TX_STOP, S_TX_BREAK} tx_state_t;
    typedef enum logic [2:0] {S_RX_IDLE, S_RX_START, S_RX_DATA, S_RX_PARITY, S_RX_STOP,
                              S_RX_BREAK} rx_state_t;
    typedef struct packed {
        logic       brk;                        // Received break
        logic       fe;                         // Framing error
        logic       pe;                         // Parity error, or the address bit
        logic [7:0] data;                       // Character
    } rx_char_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Mode registers
    logic [7:0] r_mr1;                          // Mode register 1
    logic [7:0] r_mr2;                          // Mode register 2
    logic       r_mr_ptr;                       // 0: MR1 is next, 1: MR2
    wire        w_echo;                         // Automatic echo
    wire        w_local;                        // Local loopback
    wire        w_remote;                       // Remote loopback
    wire        w_parity;                       // Characters carry a ninth bit
    wire        w_multidrop;                    // ... which is the address bit
    wire  [2:0] w_last_bit;                     // Index of the last data bit
    wire  [2:0] w_cmd;                          // Command of this CR write, or 0

    // Transmitter
    tx_state_t  r_tx_state;                     // Transmitter state
    logic       r_tx_wave;                      // i_tx_wave on the previous clock
    logic       r_tx_en;                        // Transmitter enabled
    logic [7:0] r_thr;                          // Holding register
    logic       r_thr_full;                     // It holds a character
    logic       r_tx_break;                     // A break is asked for
    logic [8:0] r_tx_shift;                     // Data and parity still to go
    logic [3:0] r_tx_left;                      // Bits still to go after this one
    logic [3:0] r_tx_cnt;                       // Position in the bit, 16ths
    logic [5:0] r_tx_stop;                      // Clocks left of the stop bit
    logic       r_tx_bit;                       // Transmitter output
    logic       r_rts_pend;                     // TxRTS: one bit time to go
    wire        w_tx_tick;                      // Transmitter clock edge
    wire        w_tx_bit_end;                   // ... that ends a bit
    wire        w_tx_go;                        // A character may start
    wire        w_tx_load;                      // It starts now
    logic [7:0] c_tx_data;                      // Character without its unused bits
    logic       c_tx_parity;                    // Ninth bit to send
    logic [5:0] c_stop_len;                     // Stop bit length, transmitter clocks

    // Receiver
    rx_state_t  r_rx_state;                     // Receiver state
    logic       r_rx_wave;                      // Receiver clock on the previous clock
    logic       r_rx_en;                        // Receiver enabled
    logic [3:0] r_rx_cnt;                       // Position in the bit, 16ths
    logic [2:0] r_rx_idx;                       // Data bit being received
    rx_char_t   r_rsr;                          // Shift register, and the character waiting
    logic       r_rsr_full;                     // A whole character waits for the FIFO
    logic       r_rx_high;                      // A high bit came since the start bit
    logic       r_overrun;                      // Overrun error
    logic       r_no_room;                      // RxRTS: a start bit came with the FIFO full
    rx_char_t   r_fifo [3];                     // FIFO, oldest character first
    logic [1:0] r_fifo_cnt;                     // Characters in it
    logic [2:0] r_block_err;                    // Block mode: errors since the last reset
    logic       r_top_seen;                     // r_fifo[0] is already in r_block_err
    wire        w_rx_wave;                      // Receiver clock
    wire        w_rx_x1;                        // It is 1x
    wire        w_rx_tick;                      // Receiver clock edge
    wire        w_rx_sample;                    // ... in the middle of a bit
    wire        w_rxd;                          // Receiver input
    wire        w_rx_on;                        // The receiver runs
    wire        w_rx_keep;                      // Its characters go to the FIFO
    wire        w_push;                         // r_rsr goes to the FIFO
    wire        w_pop;                          // The CPU takes the oldest character
    logic       c_rx_parity;                    // Ninth bit expected
    logic [1:0] c_push_idx;                     // Where the pushed character lands

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // The ninth bit: even, odd, forced, or the address bit.
    function automatic logic ninth_bit(input logic [7:0] data, input logic [2:0] mode);
        ninth_bit = (mode[2:1] == 2'b00) ? (^data) ^ mode[0] : mode[0];
    endfunction

    assign w_echo      = (r_mr2[7:6] == MODE_ECHO);
    assign w_local     = (r_mr2[7:6] == MODE_LOCAL);
    assign w_remote    = (r_mr2[7:6] == MODE_REMOTE);
    assign w_parity    = (r_mr1[4:3] != 2'b10);
    assign w_multidrop = (r_mr1[4:3] == 2'b11);
    assign w_last_bit  = {1'b1, r_mr1[1:0]};
    assign w_cmd       = i_cr_wr ? i_wdat[6:4] : 3'd0;
    assign o_mr        = r_mr_ptr ? r_mr2 : r_mr1;

    // Data changes on the falling edge of the transmitter clock.
    assign w_tx_tick    = r_tx_wave && !i_tx_wave;
    assign w_tx_bit_end = w_tx_tick && (i_tx_x1 || (r_tx_cnt == 4'd15));
    assign w_tx_go      = r_thr_full && !r_tx_break && !(r_mr2[4] && i_cts_n);
    assign w_tx_load    = w_tx_go &&
                          (((r_tx_state == S_TX_IDLE) && w_tx_bit_end) ||
                           ((r_tx_state == S_TX_STOP) && w_tx_tick && (r_tx_stop == 6'd1)));
    assign c_tx_data    = r_thr & (8'hFF >> (3'd7 - w_last_bit));
    assign c_tx_parity  = ninth_bit(c_tx_data, r_mr1[4:2]);

    // MR2[3:0] counts 16ths from 9/16, or from 1 1/16 with five data bits; its upper half
    // is for two stop bits.
    always_comb begin : STOP_LENGTH
        if (i_tx_x1)
            c_stop_len = r_mr2[3] ? 6'd2 : 6'd1;
        else
            c_stop_len = 6'd9 + {2'b00, r_mr2[3:0]} +
                         ((r_mr2[3] || (r_mr1[1:0] == 2'b00)) ? 6'd8 : 6'd0);
    end : STOP_LENGTH

    // Local loopback runs the receiver from the transmitter's output and clock.
    assign w_rx_wave   = w_local ? i_tx_wave : i_rx_wave;
    assign w_rx_x1     = w_local ? i_tx_x1   : i_rx_x1;
    assign w_rxd       = w_local ? r_tx_bit  : i_rxd;
    assign w_rx_tick   = !r_rx_wave && w_rx_wave;
    assign w_rx_sample = w_rx_tick && (w_rx_x1 || (r_rx_cnt == 4'd15));

    // Local loopback needs no receiver enable. A disabled multidrop receiver listens for
    // address characters. Remote loopback gives the CPU nothing.
    assign w_rx_on     = r_rx_en || w_local || w_multidrop;
    assign w_rx_keep   = !w_remote && (r_rx_en || w_local || r_rsr.pe);
    assign c_rx_parity = ninth_bit(r_rsr.data, r_mr1[4:2]);

    assign w_push      = r_rsr_full && (r_fifo_cnt != 2'd3);
    assign w_pop       = i_rhr_rd && (r_fifo_cnt != 2'd0);
    assign c_push_idx  = r_fifo_cnt - {1'b0, w_pop};

    assign o_tx_rdy    = r_tx_en && !r_thr_full && !w_echo && !w_remote;
    assign o_rx_int    = r_mr1[6] ? (r_fifo_cnt == 2'd3) : (r_fifo_cnt != 2'd0);
    assign o_rhr       = r_fifo[0].data;
    assign o_rts_block = r_mr1[7] && r_no_room && (r_fifo_cnt == 2'd3);

    always_comb begin : STATUS
        o_sr[7:5] = r_mr1[5]             ? r_block_err :
                    (r_fifo_cnt != 2'd0) ? {r_fifo[0].brk, r_fifo[0].fe, r_fifo[0].pe} : 3'b000;
        o_sr[4]   = r_overrun;
        o_sr[3]   = o_tx_rdy && ((r_tx_state == S_TX_IDLE) || (r_tx_state == S_TX_BREAK));
        o_sr[2]   = o_tx_rdy;
        o_sr[1]   = (r_fifo_cnt == 2'd3);
        o_sr[0]   = (r_fifo_cnt != 2'd0);
    end : STATUS

    assign o_txc_1x = i_tx_x1 ? i_tx_wave : r_tx_cnt[3];
    assign o_rxc_1x = w_rx_x1 ? w_rx_wave : !r_rx_cnt[3];

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : MODE_REGISTERS
        if (!i_rst_n) begin
            r_mr1    <= '0;
            r_mr2    <= '0;
            r_mr_ptr <= 1'b0;
        end
        else begin
            if (i_mr_wr && !r_mr_ptr) r_mr1 <= i_wdat;
            if (i_mr_wr &&  r_mr_ptr) r_mr2 <= i_wdat;
            if (i_mr_wr || i_mr_rd)   r_mr_ptr <= 1'b1;
            if (w_cmd == CMD_MR_PTR)  r_mr_ptr <= 1'b0;
        end
    end : MODE_REGISTERS

    always_ff @(posedge i_clk) begin : TRANSMITTER
        if (!i_rst_n) begin
            r_tx_state <= S_TX_IDLE;
            r_tx_wave  <= 1'b0;
            r_tx_en    <= 1'b0;
            r_thr      <= '0;
            r_thr_full <= 1'b0;
            r_tx_break <= 1'b0;
            r_tx_shift <= '1;
            r_tx_left  <= '0;
            r_tx_cnt   <= '0;
            r_tx_stop  <= '0;
            r_tx_bit   <= 1'b1;
            r_rts_pend <= 1'b0;
            o_rts_clr  <= 1'b0;
        end
        else begin
            r_tx_wave <= i_tx_wave;
            o_rts_clr <= 1'b0;
            if (w_tx_tick)
                r_tx_cnt <= r_tx_cnt + 4'd1;

            case (r_tx_state)
                S_TX_IDLE: begin
                    if (w_tx_bit_end) begin
                        if (r_rts_pend) begin
                            r_rts_pend <= 1'b0;
                            o_rts_clr  <= r_mr2[5];
                        end
                        if (r_tx_break) begin
                            r_tx_bit   <= 1'b0;
                            r_tx_state <= S_TX_BREAK;
                        end
                    end
                end
                S_TX_SHIFT: begin
                    if (w_tx_bit_end) begin
                        r_tx_left  <= r_tx_left - 4'd1;
                        r_tx_shift <= {1'b1, r_tx_shift[8:1]};
                        r_tx_bit   <= r_tx_shift[0];
                        if (r_tx_left == 4'd0) begin
                            r_tx_bit   <= 1'b1;
                            r_tx_stop  <= c_stop_len;
                            r_tx_state <= S_TX_STOP;
                        end
                    end
                end
                S_TX_STOP: begin
                    if (w_tx_tick) begin
                        r_tx_stop <= r_tx_stop - 6'd1;
                        if (r_tx_stop == 6'd1) begin
                            r_tx_cnt   <= '0;
                            r_rts_pend <= !r_tx_en && !r_thr_full;
                            r_tx_bit   <= !r_tx_break;
                            r_tx_state <= r_tx_break ? S_TX_BREAK : S_TX_IDLE;
                        end
                    end
                end
                default: begin                  // S_TX_BREAK
                    if (!r_tx_break && w_tx_bit_end) begin
                        r_tx_bit   <= 1'b1;     // High for a bit time before anything else
                        r_tx_stop  <= i_tx_x1 ? 6'd1 : 6'd16;
                        r_tx_state <= S_TX_STOP;
                    end
                end
            endcase

            if (w_tx_load) begin
                r_tx_cnt   <= '0;
                r_tx_bit   <= 1'b0;             // Start bit
                r_tx_shift <= {1'b1, c_tx_data};
                r_tx_shift[{1'b0, w_last_bit} + 4'd1] <= c_tx_parity;
                r_tx_left  <= {1'b0, w_last_bit} + 4'd1 + {3'd0, w_parity};
                r_thr_full <= 1'b0;
                r_rts_pend <= 1'b0;
                r_tx_state <= S_TX_SHIFT;
            end
            if (i_thr_wr && r_tx_en && !w_echo && !w_remote) begin
                r_thr      <= i_wdat;
                r_thr_full <= 1'b1;
            end

            // A disabled transmitter still sends what it holds.
            if (i_cr_wr) begin
                if (i_wdat[3]) begin
                    r_tx_en <= 1'b0;
                    if ((r_tx_state == S_TX_IDLE) && !r_thr_full && r_tx_en)
                        r_rts_pend <= 1'b1;
                end
                else if (i_wdat[2]) begin
                    r_tx_en    <= 1'b1;
                    r_rts_pend <= 1'b0;
                end
            end
            if ((w_cmd == CMD_BRK_ON) && r_tx_en)
                r_tx_break <= 1'b1;
            if (w_cmd == CMD_BRK_OFF)
                r_tx_break <= 1'b0;
            if (w_cmd == CMD_TX_RST) begin
                r_tx_state <= S_TX_IDLE;
                r_tx_en    <= i_wdat[2] && !i_wdat[3];
                r_thr_full <= 1'b0;
                r_tx_break <= 1'b0;
                r_tx_bit   <= 1'b1;
                r_rts_pend <= 1'b0;
            end
        end
    end : TRANSMITTER

    // The echo modes send the received data on; local loopback leaves the pin marking.
    always_ff @(posedge i_clk) begin : TXD_PIN
        if (!i_rst_n)                 o_txd <= 1'b1;
        else if (w_local)             o_txd <= 1'b1;
        else if (w_echo || w_remote)  o_txd <= i_rxd || !r_rx_en;
        else                          o_txd <= r_tx_bit;
    end : TXD_PIN

    always_ff @(posedge i_clk) begin : RECEIVER
        if (!i_rst_n) begin
            r_rx_state    <= S_RX_IDLE;
            r_rx_wave     <= 1'b0;
            r_rx_en       <= 1'b0;
            r_rx_cnt      <= '0;
            r_rx_idx      <= '0;
            r_rsr         <= '0;
            r_rsr_full    <= 1'b0;
            r_rx_high     <= 1'b0;
            r_overrun     <= 1'b0;
            r_no_room     <= 1'b0;
            o_delta_break <= 1'b0;
        end
        else begin
            r_rx_wave <= w_rx_wave;
            if (w_push)
                r_rsr_full <= 1'b0;
            if (r_fifo_cnt != 2'd3)
                r_no_room <= 1'b0;
            if (w_rx_tick)
                r_rx_cnt <= r_rx_cnt + 4'd1;
            if (w_cmd == CMD_BRK_INT)
                o_delta_break <= 1'b0;

            case (r_rx_state)
                S_RX_IDLE: begin
                    if (w_rx_tick && !w_rxd) begin
                        r_rx_cnt   <= '0;
                        r_rx_state <= S_RX_START;
                    end
                end
                S_RX_START: begin               // Look again in the middle of the bit
                    if (w_rx_tick && (r_rx_cnt == 4'd6))
                        r_rx_state <= S_RX_IDLE;
                end
                S_RX_DATA: begin
                    if (w_rx_sample) begin
                        r_rsr.data[r_rx_idx] <= w_rxd;
                        r_rx_high            <= r_rx_high || w_rxd;
                        r_rx_idx             <= r_rx_idx + 3'd1;
                        if (r_rx_idx == w_last_bit)
                            r_rx_state <= w_parity ? S_RX_PARITY : S_RX_STOP;
                    end
                end
                S_RX_PARITY: begin
                    if (w_rx_sample) begin
                        r_rsr.pe   <= w_multidrop ? w_rxd : (w_rxd != c_rx_parity);
                        r_rx_high  <= r_rx_high || w_rxd;
                        r_rx_state <= S_RX_STOP;
                    end
                end
                S_RX_STOP: begin
                    if (w_rx_sample) begin
                        r_rsr.fe   <= !w_rxd;
                        r_rsr.brk  <= !w_rxd && !r_rx_high;
                        r_rsr_full <= w_rx_keep;
                        r_rx_cnt   <= '0;
                        r_rx_state <= S_RX_IDLE;
                        if (!w_rxd && !r_rx_high) begin
                            o_delta_break <= !w_remote || o_delta_break;
                            r_rx_state    <= S_RX_BREAK;
                        end
                    end
                end
                default: begin                  // S_RX_BREAK: high for half a bit ends it
                    if (w_rx_tick && !w_rxd)
                        r_rx_cnt <= '0;
                    else if (w_rx_tick && (w_rx_x1 || (r_rx_cnt == 4'd7))) begin
                        o_delta_break <= !w_remote || o_delta_break;
                        r_rx_state    <= S_RX_IDLE;
                    end
                end
            endcase

            // A valid start bit. At 1x the first low sample is one. A character that still
            // waits for a full FIFO is lost here.
            if (w_rx_tick && !w_rxd &&
                (((r_rx_state == S_RX_IDLE) && w_rx_x1) ||
                 ((r_rx_state == S_RX_START) && (r_rx_cnt == 4'd6)))) begin
                r_rx_cnt   <= '0;
                r_rx_idx   <= '0;
                r_rx_high  <= 1'b0;
                r_rsr      <= '0;
                r_rsr_full <= 1'b0;
                r_overrun  <= r_overrun || (r_rsr_full && !w_push);
                r_no_room  <= (r_fifo_cnt == 2'd3);
                r_rx_state <= S_RX_DATA;
            end

            if (!w_rx_on)
                r_rx_state <= S_RX_IDLE;
            if (i_cr_wr)
                r_rx_en <= (r_rx_en || i_wdat[0]) && !i_wdat[1];
            if (w_cmd == CMD_ERR_RST)
                r_overrun <= 1'b0;
            if (w_cmd == CMD_RX_RST) begin
                r_rx_state <= S_RX_IDLE;
                r_rx_en    <= i_wdat[0] && !i_wdat[1];
                r_rsr_full <= 1'b0;
                r_overrun  <= 1'b0;
            end
        end
    end : RECEIVER

    always_ff @(posedge i_clk) begin : RECEIVE_FIFO
        if (!i_rst_n) begin
            for (int i = 0; i < 3; i++)
                r_fifo[i] <= '0;
            r_fifo_cnt  <= '0;
            r_block_err <= '0;
            r_top_seen  <= 1'b0;
        end
        else begin
            // Block mode adds up the errors of each character that reaches the top.
            if ((r_fifo_cnt != 2'd0) && !r_top_seen) begin
                r_block_err <= r_block_err | {r_fifo[0].brk, r_fifo[0].fe, r_fifo[0].pe};
                r_top_seen  <= 1'b1;
            end
            if (w_pop) begin
                r_top_seen <= 1'b0;
                if (r_fifo_cnt != 2'd1) begin   // The last character stays readable
                    r_fifo[0] <= r_fifo[1];
                    r_fifo[1] <= r_fifo[2];
                end
            end
            if (w_push)
                r_fifo[c_push_idx] <= r_rsr;
            r_fifo_cnt <= r_fifo_cnt + {1'b0, w_push} - {1'b0, w_pop};

            if (w_cmd == CMD_ERR_RST) begin
                r_block_err <= '0;
                if ((r_fifo_cnt != 2'd0) && !w_pop) begin
                    r_fifo[0].brk <= 1'b0;
                    r_fifo[0].fe  <= 1'b0;
                    r_fifo[0].pe  <= 1'b0;
                end
            end
            if (w_cmd == CMD_RX_RST) begin
                r_fifo_cnt  <= '0;
                r_block_err <= '0;
                r_top_seen  <= 1'b0;
            end
        end
    end : RECEIVE_FIFO

endmodule : scn2681_channel
`default_nettype wire
