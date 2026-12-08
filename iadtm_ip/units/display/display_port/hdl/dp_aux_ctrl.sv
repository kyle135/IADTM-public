//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        dp_aux_ctrl.sv
//  Module:      dp_aux_ctrl
//  Description:
//      Source-side DisplayPort AUX channel transaction engine: one request, one reply.
//
//      A request is {CMD[3:0], ADDR[19:0], LEN, data}; the engine sends it Manchester
//      coded at 1 Mbit/s, waits for the sink's reply, decodes it, and reports ACK, NACK,
//      DEFER or a failure. Native AUX (CMD 8 = write, 9 = read) and I2C-over-AUX (CMD 0 /
//      1 = write / read, bit 2 = MOT, 2 = write-status-update) share the engine: bit 0
//      of CMD is the direction, bit 3 selects which reply field carries the status.
//
//      Frame (this unit's line coding; one unit interval, UI, is two half-bits, HB):
//        SYNC      16 bits of 0
//        START     line low for 4 HB, then high for 4 HB
//        data      bytes, MSB first: B0 = {CMD, ADDR[19:16]}, B1 = ADDR[15:8],
//                  B2 = ADDR[7:0], B3 = LEN - 1 (omitted when LEN = 0), then the write data
//        STOP      line high for 4 HB, then released
//      A 1 is sent high-low and a 0 low-high, so a 0 is a rising edge in mid-bit. The
//      reply has the same frame: B0 = {I2C reply[1:0], native reply[1:0], 4'b0} (0 = ACK,
//      1 = NACK, 2 = DEFER), then the read data.
//
//      The pair is modelled digitally: p != n is a valid signal and its level is p; p == n
//      is the idle line. The receiver takes the bit period from the SYNC edges, then
//      classifies each edge by its distance from the last mid-bit edge (1/4 to 3/4 UI:
//      boundary edge, ignored; 3/4 to 5/4 UI: mid-bit edge, one bit). A frame ends when no
//      mid-bit edge comes for 5/4 UI, so the sink's bit period may differ from 1 us by
//      about 20 %.
//
//      Failures: a DEFER is retried (DEFER_RETRIES times, after DEFER_WAIT_US); no reply in
//      REPLY_TO_US, or a malformed one, is retried TIMEOUT_RETRIES times. A NACK is final.
//      The line must be idle for 2 HB before the engine takes the next request.
//
//      Active-low asynchronous reset.
//---------------------------------------------------------------------------------------
`default_nettype none
module dp_aux_ctrl
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int CLK_KHZ         = 100_000,    // clk frequency in kHz (>= 8000)
    parameter int REPLY_TO_US     = 400,        // Reply timeout from the end of the request
    parameter int DEFER_WAIT_US   = 50,         // Wait before re-sending a deferred request
    parameter int DEFER_RETRIES   = 7,          // Re-sends after a DEFER reply
    parameter int TIMEOUT_RETRIES = 3           // Re-sends after no or a malformed reply
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          clk,                   // System clock
    input  wire          rst_n,                 // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // Request                                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_req_valid,           // Request present (taken when ready)
    output wire          o_req_ready,           // 1 = idle, takes a request
    input  wire [3:0]    i_req_cmd,             // AUX command
    input  wire [19:0]   i_req_addr,            // DPCD address, or I2C address in [6:0]
    input  wire [4:0]    i_req_len,             // Data bytes, 1..16; 0 = address only
    input  wire [127:0]  i_req_wdata,           // Write data, byte k in [8k +: 8]
    //------------------------------------------//---------------------------------------
    // Completion                               // Descriptions
    //------------------------------------------//---------------------------------------
    output logic         o_done,                // 1-cycle pulse: the transaction ended
    output logic [2:0]   o_status,              // 0 ACK, 1 NACK, 2 DEFER, 3 timeout, 4 error
    output logic [4:0]   o_rlen,                // Read data bytes returned
    output logic [127:0] o_rdata,               // Read data, byte k in [8k +: 8]
    //------------------------------------------//---------------------------------------
    // AUX pair (digital model)                 // Descriptions
    //------------------------------------------//---------------------------------------
    output logic         o_aux_oe,              // 1 = drive the pair
    output logic         o_aux_tx,              // Level to drive on p (n is the inverse)
    input  wire          i_aux_p,               // Pair p as seen
    input  wire          i_aux_n                // Pair n as seen
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam int HB         = CLK_KHZ / 2000;               // clocks per half-bit
    localparam int US_CLKS    = CLK_KHZ / 1000;               // clocks per microsecond
    localparam int REPLY_CLKS = REPLY_TO_US * US_CLKS;
    localparam int DEFER_CLKS = DEFER_WAIT_US * US_CLKS;
    localparam int SYNC_MIN   = 8;                            // sync edges needed before START

    localparam logic [15:0] UI_NOM   = 16'(2 * HB);           // nominal clocks per bit
    localparam logic [15:0] T_GAP    = 16'(2 * HB);           // idle line needed between frames

    localparam logic [2:0] ST_ACK = 3'd0, ST_NACK = 3'd1, ST_DEFER = 3'd2,
                           ST_TIMEOUT = 3'd3, ST_ERROR = 3'd4;

    typedef enum logic [3:0] {
        S_IDLE       = 4'd0,
        S_TX_BEGIN   = 4'd1,
        S_TX_SYNC    = 4'd2,
        S_TX_START   = 4'd3,
        S_TX_DATA    = 4'd4,
        S_TX_STOP    = 4'd5,
        S_RX_WAIT    = 4'd6,
        S_RX_SYNC    = 4'd7,
        S_RX_VIOL    = 4'd8,
        S_RX_ALIGN   = 4'd9,
        S_RX_DATA    = 4'd10,
        S_EVAL       = 4'd11,
        S_RX_FAIL    = 4'd12,
        S_GAP        = 4'd13,
        S_DEFER_WAIT = 4'd14
    } aux_state_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    aux_state_t    r_state;
    logic          r_native;        // Latched command: native AUX (1) or I2C-over-AUX (0)
    logic          r_read;          // Latched command: read (1) or write (0)
    logic [159:0]  r_frame;         // Request bytes, byte 0 first
    logic [7:0]    r_tx_bits;       // Bits in the request
    logic [7:0]    r_bitcnt;        // Request bit being sent
    logic          r_half;          // 0 = first half of the bit cell, 1 = second
    logic [5:0]    r_slot;          // Half-bit slot in SYNC / START / STOP
    logic [15:0]   r_hb_cnt;        // Clocks into the current half-bit
    logic [3:0]    r_defer_cnt;     // DEFER replies so far
    logic [3:0]    r_to_cnt;        // Timeouts / malformed replies so far
    logic          r_p1, r_p2;      // Synchronizer, p
    logic          r_n1, r_n2;      // Synchronizer, n
    logic          r_lvl_d;         // Previous line level
    logic [15:0]   r_dt;            // Clocks since the last mid-bit edge
    logic [15:0]   r_ui;            // Clocks per bit, measured on the SYNC edges
    logic [4:0]    r_sync_cnt;      // Sync edges seen
    logic [2:0]    r_rbit;          // Bits in the reply byte so far
    logic [6:0]    r_rsh;           // Reply byte shift register (the 8th bit is the edge in hand)
    logic [4:0]    r_rbytes;        // Reply bytes complete (the reply byte counts)
    logic [3:0]    r_reply;         // Reply byte [7:4]: the reply command
    logic          r_rx_seen;       // A reply began
    logic [23:0]   r_tmr;           // Reply timeout / gap watchdog / DEFER wait
    logic [15:0]   r_gap;           // Idle clocks seen
    logic [2:0]    r_fin_status;    // Status to report once the line is idle
    logic          r_retry;         // Send the request again once the line is idle
    logic          r_retry_defer;   // ... after the DEFER wait

    wire           w_rx_valid = r_p2 ^ r_n2;
    wire           w_rx_lvl   = w_rx_valid & r_p2;
    wire           w_rise     =  w_rx_lvl & ~r_lvl_d;
    wire           w_fall     = ~w_rx_lvl &  r_lvl_d;
    wire           w_edge     = w_rise | w_fall;
    // Edge windows, from the bit period: a boundary edge comes about 1/2 UI after the
    // last mid-bit edge and a mid-bit edge about 1 UI after it
    wire [15:0]    w_t_lo      = r_ui >> 2;                    // 1/4 UI
    wire [15:0]    w_t_mid_lo  = (r_ui * 16'd3) >> 2;          // 3/4 UI
    wire [15:0]    w_t_mid_hi  = (r_ui * 16'd5) >> 2;          // 5/4 UI: no more edges, frame end
    wire [15:0]    w_t_viol    = r_ui * 16'd3;                 // longest START low
    wire [15:0]    w_t_align   = r_ui + (r_ui >> 1);           // START high to the first bit cell
    wire           w_in_bnd    = (r_dt >= w_t_lo)     && (r_dt < w_t_mid_lo);
    wire           w_in_mid    = (r_dt >= w_t_mid_lo) && (r_dt < w_t_mid_hi);
    wire           w_hb_tick  = (r_hb_cnt == 16'(HB - 1));
    wire [1:0]     w_code     = r_native ? r_reply[1:0] : r_reply[3:2];

    // Request bit r_bitcnt (byte r_bitcnt[7:3], MSB first) and the one after it
    wire [7:0]     w_bit_idx   = {r_bitcnt[7:3], 3'b000} + {5'b00000, ~r_bitcnt[2:0]};
    wire [7:0]     w_bitn      = r_bitcnt + 8'd1;
    wire [7:0]     w_bit_idx_n = {w_bitn[7:3], 3'b000} + {5'b00000, ~w_bitn[2:0]};
    wire           w_tx_bit    = r_frame[w_bit_idx];
    wire           w_tx_bit_n  = r_frame[w_bit_idx_n];

    wire [4:0]     w_req_nbytes = (i_req_len == 5'd0) ? 5'd3 :
                                  i_req_cmd[0]        ? 5'd4 : (5'd4 + i_req_len);

    assign o_req_ready = (r_state == S_IDLE);

    //-----------------------------------------------------------------------------------
    // Input synchronizer
    //-----------------------------------------------------------------------------------
    always_ff @(posedge clk or negedge rst_n) begin : RX_SYNC_FF
        if (!rst_n) begin
            r_p1 <= 1'b0; r_p2 <= 1'b0;
            r_n1 <= 1'b0; r_n2 <= 1'b0;
            r_lvl_d <= 1'b0;
        end
        else begin
            r_p1 <= i_aux_p; r_p2 <= r_p1;
            r_n1 <= i_aux_n; r_n2 <= r_n1;
            r_lvl_d <= w_rx_lvl;
        end
    end : RX_SYNC_FF

    //-----------------------------------------------------------------------------------
    // Transaction FSM
    //-----------------------------------------------------------------------------------
    always_ff @(posedge clk or negedge rst_n) begin : AUX_FSM
        if (!rst_n) begin
            r_state      <= S_IDLE;
            o_done       <= 1'b0;
            o_status     <= ST_ACK;
            o_rlen       <= 5'd0;
            o_rdata      <= '0;
            o_aux_oe     <= 1'b0;
            o_aux_tx     <= 1'b0;
            r_native     <= 1'b0;
            r_read       <= 1'b0;
            r_frame      <= '0;
            r_tx_bits    <= 8'd0;
            r_bitcnt     <= 8'd0;
            r_half       <= 1'b0;
            r_slot       <= 6'd0;
            r_hb_cnt     <= 16'd0;
            r_defer_cnt  <= 4'd0;
            r_to_cnt     <= 4'd0;
            r_dt         <= 16'd0;
            r_ui         <= UI_NOM;
            r_sync_cnt   <= 5'd0;
            r_rbit       <= 3'd0;
            r_rsh        <= 7'd0;
            r_rbytes     <= 5'd0;
            r_reply      <= 4'd0;
            r_rx_seen    <= 1'b0;
            r_tmr        <= 24'd0;
            r_gap        <= 16'd0;
            r_fin_status <= ST_ACK;
            r_retry      <= 1'b0;
            r_retry_defer <= 1'b0;
        end
        else begin
            o_done <= 1'b0;

            case (r_state)
                //-------------------------------------------------------------
                S_IDLE: begin
                    o_aux_oe <= 1'b0;
                    if (i_req_valid) begin
                        r_native    <= i_req_cmd[3];
                        r_read      <= i_req_cmd[0];
                        r_frame     <= {i_req_wdata, 4'b0000, 4'(i_req_len - 5'd1),
                                        i_req_addr[7:0], i_req_addr[15:8],
                                        i_req_cmd, i_req_addr[19:16]};
                        r_tx_bits   <= {w_req_nbytes, 3'b000};
                        r_defer_cnt <= 4'd0;
                        r_to_cnt    <= 4'd0;
                        r_state     <= S_TX_BEGIN;
                    end
                end

                //-------------------------------------------------------------
                // Request: SYNC, START, data, STOP, one half-bit slot at a time.
                //-------------------------------------------------------------
                S_TX_BEGIN: begin
                    o_aux_oe  <= 1'b1;
                    o_aux_tx  <= 1'b0;
                    r_slot    <= 6'd0;
                    r_hb_cnt  <= 16'd0;
                    r_rbytes  <= 5'd0;
                    r_rbit    <= 3'd0;
                    r_rx_seen <= 1'b0;
                    r_ui      <= UI_NOM;
                    o_rdata   <= '0;
                    o_rlen    <= 5'd0;
                    r_state   <= S_TX_SYNC;
                end

                S_TX_SYNC: begin                            // 16 x (low, high)
                    r_hb_cnt <= w_hb_tick ? 16'd0 : r_hb_cnt + 16'd1;
                    if (w_hb_tick) begin
                        if (r_slot == 6'd31) begin
                            r_slot   <= 6'd0;
                            o_aux_tx <= 1'b0;
                            r_state  <= S_TX_START;
                        end
                        else begin
                            r_slot   <= r_slot + 6'd1;
                            o_aux_tx <= ~r_slot[0];
                        end
                    end
                end

                S_TX_START: begin                           // low x 4, high x 4
                    r_hb_cnt <= w_hb_tick ? 16'd0 : r_hb_cnt + 16'd1;
                    if (w_hb_tick) begin
                        if (r_slot == 6'd7) begin
                            r_bitcnt <= 8'd0;
                            r_half   <= 1'b0;
                            o_aux_tx <= r_frame[7];         // first half of bit 0: B0[7]
                            r_state  <= S_TX_DATA;
                        end
                        else begin
                            r_slot   <= r_slot + 6'd1;
                            o_aux_tx <= (r_slot >= 6'd3);
                        end
                    end
                end

                S_TX_DATA: begin                            // 1 = high-low, 0 = low-high
                    r_hb_cnt <= w_hb_tick ? 16'd0 : r_hb_cnt + 16'd1;
                    if (w_hb_tick) begin
                        if (!r_half) begin
                            r_half   <= 1'b1;
                            o_aux_tx <= ~w_tx_bit;
                        end
                        else begin
                            r_half <= 1'b0;
                            if (w_bitn == r_tx_bits) begin
                                r_slot   <= 6'd0;
                                o_aux_tx <= 1'b1;
                                r_state  <= S_TX_STOP;
                            end
                            else begin
                                r_bitcnt <= w_bitn;
                                o_aux_tx <= w_tx_bit_n;
                            end
                        end
                    end
                end

                S_TX_STOP: begin                            // high x 4, then release
                    r_hb_cnt <= w_hb_tick ? 16'd0 : r_hb_cnt + 16'd1;
                    if (w_hb_tick) begin
                        if (r_slot == 6'd3) begin
                            o_aux_oe <= 1'b0;
                            o_aux_tx <= 1'b0;
                            r_tmr    <= 24'd0;
                            r_state  <= S_RX_WAIT;
                        end
                        else r_slot <= r_slot + 6'd1;
                    end
                end

                //-------------------------------------------------------------
                // Reply: wait for the first edge, lock on the SYNC edges, find the
                // START violation, then take one bit per mid-bit edge.
                //-------------------------------------------------------------
                S_RX_WAIT: begin
                    r_tmr <= r_tmr + 24'd1;
                    if (w_rise) begin
                        r_dt       <= 16'd0;
                        r_sync_cnt <= 5'd1;
                        r_rx_seen  <= 1'b1;
                        r_state    <= S_RX_SYNC;
                    end
                    else if (r_tmr >= 24'(REPLY_CLKS)) r_state <= S_RX_FAIL;
                end

                S_RX_SYNC: begin
                    r_dt <= r_dt + 16'd1;
                    if (w_edge) begin
                        if (w_rise && w_in_mid) begin
                            r_dt <= 16'd0;
                            r_ui <= r_dt;
                            if (r_sync_cnt != 5'd31) r_sync_cnt <= r_sync_cnt + 5'd1;
                        end
                        else if (!(w_fall && w_in_bnd)) r_state <= S_RX_FAIL;
                    end
                    else if (r_dt >= w_t_mid_hi) begin
                        r_state <= (r_sync_cnt >= 5'(SYNC_MIN)) ? S_RX_VIOL : S_RX_FAIL;
                    end
                end

                S_RX_VIOL: begin
                    r_dt <= r_dt + 16'd1;
                    if (w_rise) begin
                        r_dt    <= 16'd0;
                        r_state <= S_RX_ALIGN;
                    end
                    else if (w_fall || r_dt >= w_t_viol) r_state <= S_RX_FAIL;
                end

                S_RX_ALIGN: begin
                    r_dt <= r_dt + 16'd1;
                    if (r_dt >= w_t_align) begin
                        r_dt     <= 16'd0;
                        r_rbit   <= 3'd0;
                        r_rbytes <= 5'd0;
                        r_state  <= S_RX_DATA;
                    end
                end

                S_RX_DATA: begin
                    r_dt <= r_dt + 16'd1;
                    if (w_edge) begin
                        if (w_in_mid) begin
                            r_dt  <= 16'd0;
                            r_rsh <= {r_rsh[5:0], ~w_rx_lvl};
                            if (r_rbit == 3'd7) begin
                                r_rbit   <= 3'd0;
                                r_rbytes <= r_rbytes + 5'd1;
                                if (r_rbytes == 5'd0)
                                    r_reply <= r_rsh[6:3];
                                else if (r_rbytes <= 5'd16)
                                    o_rdata[{4'(r_rbytes - 5'd1), 3'b000} +: 8] <= {r_rsh, ~w_rx_lvl};
                                else
                                    r_state <= S_RX_FAIL;
                            end
                            else r_rbit <= r_rbit + 3'd1;
                        end
                        else if (!w_in_bnd) r_state <= S_RX_FAIL;
                    end
                    else if (r_dt >= w_t_mid_hi) begin
                        r_state <= (r_rbit == 3'd0 && r_rbytes != 5'd0) ? S_EVAL : S_RX_FAIL;
                    end
                end

                //-------------------------------------------------------------
                // A whole reply arrived: ACK / NACK end the transaction, DEFER re-sends.
                //-------------------------------------------------------------
                S_EVAL: begin
                    r_retry <= 1'b0;
                    case (w_code)
                        2'd0: begin
                            r_fin_status <= ST_ACK;
                            o_rlen       <= r_read ? (r_rbytes - 5'd1) : 5'd0;
                        end
                        2'd1: r_fin_status <= ST_NACK;
                        2'd2: begin
                            if (r_defer_cnt < 4'(DEFER_RETRIES)) begin
                                r_defer_cnt   <= r_defer_cnt + 4'd1;
                                r_retry       <= 1'b1;
                                r_retry_defer <= 1'b1;
                            end
                            else r_fin_status <= ST_DEFER;
                        end
                        default: r_fin_status <= ST_ERROR;
                    endcase
                    r_tmr   <= 24'd0;
                    r_gap   <= 16'd0;
                    r_state <= S_GAP;
                end

                // No reply in time, or a malformed one: send again, or give up.
                S_RX_FAIL: begin
                    if (r_to_cnt < 4'(TIMEOUT_RETRIES)) begin
                        r_to_cnt      <= r_to_cnt + 4'd1;
                        r_retry       <= 1'b1;
                        r_retry_defer <= 1'b0;
                    end
                    else begin
                        r_retry      <= 1'b0;
                        r_fin_status <= r_rx_seen ? ST_ERROR : ST_TIMEOUT;
                    end
                    r_tmr   <= 24'd0;
                    r_gap   <= 16'd0;
                    r_state <= S_GAP;
                end

                //-------------------------------------------------------------
                // Let the sink release the line before the next frame.
                //-------------------------------------------------------------
                S_GAP: begin
                    r_tmr <= r_tmr + 24'd1;
                    r_gap <= w_rx_valid ? 16'd0 : r_gap + 16'd1;
                    if (!w_rx_valid && r_gap >= T_GAP) begin
                        r_tmr <= 24'd0;
                        if (!r_retry) begin
                            o_done   <= 1'b1;
                            o_status <= r_fin_status;
                            r_state  <= S_IDLE;
                        end
                        else r_state <= r_retry_defer ? S_DEFER_WAIT : S_TX_BEGIN;
                    end
                    else if (r_tmr >= 24'(2 * REPLY_CLKS)) begin    // line stuck
                        o_done   <= 1'b1;
                        o_status <= ST_ERROR;
                        r_state  <= S_IDLE;
                    end
                end

                S_DEFER_WAIT: begin
                    r_tmr <= r_tmr + 24'd1;
                    if (r_tmr >= 24'(DEFER_CLKS)) r_state <= S_TX_BEGIN;
                end

                default: r_state <= S_IDLE;
            endcase
        end
    end : AUX_FSM

endmodule : dp_aux_ctrl
`default_nettype wire
