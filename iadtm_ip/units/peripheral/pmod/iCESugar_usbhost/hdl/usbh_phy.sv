//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        usbh_phy.sv
//  Module:      usbh_phy
//  Description:
//      USB 1.1 host line interface for full speed (12 Mbit/s) and low speed
//      (1.5 Mbit/s) on two FPGA pins, with no transceiver chip: the D+ and D- pads
//      are driven as plain 3.3 V outputs while sending and left to the device's
//      1.5 kohm pull-up (and the pads' pull-downs) otherwise.
//
//      i_clk must be 48 MHz. Everything runs on a tick at four times the bit rate:
//      every clock at full speed, every eighth clock at low speed.
//
//      Transmit: SYNC, the packet's bytes LSB first, bit stuffing (a 0 after six 1s,
//      including after the last bit), NRZI (0 = change, 1 = hold), then EOP (two bit
//      times of SE0 and one of J) and release. The engine supplies the bytes through
//      o_tx_idx / i_tx_byte. i_tx_mode = 1 sends a bare EOP, the low-speed keep-alive.
//      i_bus_reset drives SE0 for as long as it is held, while no packet is going out.
//
//      Receive: D+ and D- are synchronised, and the bit clock is recovered by
//      restarting a four-tick phase counter at every J/K change, so each bit is
//      sampled 2.5 ticks after the edge before it. NRZI decoding, SYNC detection (at
//      least three 0 bits, then a 1), bit unstuffing and byte assembly follow; a SE0
//      ends the packet. The receiver is held idle while this side transmits.
//
//      Line states: at full speed J is D+ high, D- low; at low speed the pair is
//      swapped. K is the opposite of J; SE0 is both low.
//
//  Date:        2026-12-08
//---------------------------------------------------------------------------------------
`default_nettype none
module usbh_phy
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // 48 MHz
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_ls,                 // 1 = low speed, 0 = full speed
    //------------------------------------------//---------------------------------------
    // Line                                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_dp,                 // D+ pad (asynchronous)
    input  wire           i_dn,                 // D- pad (asynchronous)
    output logic          o_dp,                 // D+ value while o_oe
    output logic          o_dn,                 // D- value while o_oe
    output logic          o_oe,                 // Drive the pair
    output wire  [1:0]    o_line,               // Synchronised {D+, D-}
    //------------------------------------------//---------------------------------------
    // Transmit                                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_tx_start,           // Start a packet (or a bare EOP)
    input  wire           i_tx_mode,            // 0 = packet, 1 = bare EOP (keep-alive)
    input  wire  [3:0]    i_tx_len,             // Packet bytes, PID included (1-11)
    output logic [3:0]    o_tx_idx,             // Byte the engine must present
    input  wire  [7:0]    i_tx_byte,            // Byte at o_tx_idx
    output wire           o_tx_busy,            // Packet or EOP in progress
    output logic          o_tx_done,            // Pulse: line released after EOP
    input  wire           i_bus_reset,          // Hold SE0 (bus reset)
    //------------------------------------------//---------------------------------------
    // Receive                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_rx_active,          // Between the first K and the EOP
    output logic [7:0]    o_rx_byte,            // Received byte
    output logic          o_rx_valid,           // Pulse: o_rx_byte is new
    output logic          o_rx_eop,             // Pulse: packet ended
    output logic          o_rx_err              // With o_rx_eop: stuffing or length error
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [2:0] T_IDLE  = 3'd0;      // Line released (or bus reset)
    localparam logic [2:0] T_DATA  = 3'd1;      // SYNC and packet bits
    localparam logic [2:0] T_SE0   = 3'd2;      // EOP: two bit times of SE0
    localparam logic [2:0] T_EOPJ  = 3'd3;      // EOP: one bit time of J
    localparam logic [2:0] T_RESET = 3'd4;      // Bus reset: SE0

    localparam logic [1:0] R_IDLE  = 2'd0;      // Waiting for the first K
    localparam logic [1:0] R_SYNC  = 2'd1;      // Counting the SYNC's 0 bits
    localparam logic [1:0] R_DATA  = 2'd2;      // Packet bits
    localparam logic [1:0] R_WAITJ = 2'd3;      // After EOP or an error, until idle J

    //-----------------------------------------------------------------------------------
    // Tick: four per bit
    //-----------------------------------------------------------------------------------
    logic [2:0]           r_div;                // Low-speed divider
    wire                  w_tick = i_ls ? (r_div == 3'd7) : 1'b1;

    always_ff @(posedge i_clk) begin : TICK_DIV
        if (!i_rst_n) r_div <= 3'd0;
        else          r_div <= r_div + 3'd1;
    end : TICK_DIV

    //-----------------------------------------------------------------------------------
    // Transmit
    //-----------------------------------------------------------------------------------
    logic [2:0]           r_tstate;             // Transmit state
    logic [1:0]           r_tphase;             // Tick within the bit
    logic                 r_level;              // NRZI level: 1 = J, 0 = K
    logic                 r_se0;                // Drive SE0
    logic [7:0]           r_tsh;                // Byte being shifted out, LSB first
    logic [2:0]           r_tbit;               // Bit within r_tsh
    logic [3:0]           r_tleft;              // Bytes still to load after r_tsh
    logic                 r_thave;              // r_tsh holds bits still to send
    logic [2:0]           r_tones;              // Consecutive 1s sent (stuffing)
    logic                 r_tcnt;               // SE0 bit count
    wire                  w_tbound = w_tick && (r_tphase == 2'd3);  // Bit boundary

    always_ff @(posedge i_clk) begin : TX_FSM
        if (!i_rst_n) begin
            r_tstate  <= T_IDLE;
            r_tphase  <= 2'd0;
            r_level   <= 1'b1;
            r_se0     <= 1'b0;
            r_tsh     <= 8'h00;
            r_tbit    <= 3'd0;
            r_tleft   <= 4'd0;
            r_thave   <= 1'b0;
            r_tones   <= 3'd0;
            r_tcnt    <= 1'b0;
            o_tx_idx  <= 4'd0;
            o_oe      <= 1'b0;
            o_tx_done <= 1'b0;
        end
        else begin
            o_tx_done <= 1'b0;
            if (w_tick) r_tphase <= r_tphase + 2'd1;
            case (r_tstate)
                T_IDLE: begin
                    if (i_tx_start && !i_tx_mode) begin
                        // Drive J for one tick; the first bit starts at the next boundary.
                        r_tstate <= T_DATA;
                        r_tphase <= 2'd3;
                        r_level  <= 1'b1;
                        r_se0    <= 1'b0;
                        r_tsh    <= 8'h80;      // SYNC: KJKJKJKK
                        r_tbit   <= 3'd0;
                        r_tleft  <= i_tx_len;
                        r_thave  <= 1'b1;
                        r_tones  <= 3'd0;
                        o_tx_idx <= 4'd0;
                        o_oe     <= 1'b1;
                    end
                    else if (i_tx_start) begin   // Bare EOP: SE0 starts now
                        r_tstate <= T_SE0;
                        r_tphase <= 2'd0;
                        r_se0    <= 1'b1;
                        r_tcnt   <= 1'b0;
                        o_oe     <= 1'b1;
                    end
                    else if (i_bus_reset) begin
                        r_tstate <= T_RESET;
                        r_se0    <= 1'b1;
                        o_oe     <= 1'b1;
                    end
                end
                T_RESET: begin
                    if (!i_bus_reset) begin
                        r_tstate <= T_IDLE;
                        r_se0    <= 1'b0;
                        r_level  <= 1'b1;
                        o_oe     <= 1'b0;
                    end
                end
                T_DATA: begin
                    if (w_tbound) begin
                        if (r_tones == 3'd6) begin          // Stuffed 0
                            r_level <= ~r_level;
                            r_tones <= 3'd0;
                        end
                        else if (r_thave) begin
                            if (r_tsh[0]) begin
                                r_tones <= r_tones + 3'd1;
                            end
                            else begin
                                r_level <= ~r_level;
                                r_tones <= 3'd0;
                            end
                            if (r_tbit == 3'd7) begin
                                r_tbit <= 3'd0;
                                if (r_tleft != 4'd0) begin
                                    r_tsh    <= i_tx_byte;
                                    o_tx_idx <= o_tx_idx + 4'd1;
                                    r_tleft  <= r_tleft - 4'd1;
                                end
                                else begin
                                    r_thave  <= 1'b0;
                                end
                            end
                            else begin
                                r_tsh  <= {1'b0, r_tsh[7:1]};
                                r_tbit <= r_tbit + 3'd1;
                            end
                        end
                        else begin                          // All bits out: EOP
                            r_tstate <= T_SE0;
                            r_se0    <= 1'b1;
                            r_tcnt   <= 1'b0;
                        end
                    end
                end
                T_SE0: begin
                    if (w_tbound) begin
                        if (r_tcnt) begin
                            r_tstate <= T_EOPJ;
                            r_se0    <= 1'b0;
                            r_level  <= 1'b1;
                        end
                        else begin
                            r_tcnt <= 1'b1;
                        end
                    end
                end
                T_EOPJ: begin
                    if (w_tbound) begin
                        r_tstate  <= T_IDLE;
                        o_oe      <= 1'b0;
                        o_tx_done <= 1'b1;
                    end
                end
                default: r_tstate <= T_IDLE;
            endcase
        end
    end : TX_FSM

    assign o_tx_busy = (r_tstate != T_IDLE) && (r_tstate != T_RESET);

    // Pad values: J/K mapped for the speed, SE0 both low.
    always_comb begin : TX_PADS
        if (r_se0) begin
            o_dp = 1'b0;
            o_dn = 1'b0;
        end
        else begin
            o_dp = i_ls ? ~r_level :  r_level;
            o_dn = i_ls ?  r_level : ~r_level;
        end
    end : TX_PADS

    //-----------------------------------------------------------------------------------
    // Receive
    //-----------------------------------------------------------------------------------
    logic [1:0]           r_dp_s;               // D+ synchroniser
    logic [1:0]           r_dn_s;               // D- synchroniser
    wire                  w_dp = r_dp_s[1];
    wire                  w_dn = r_dn_s[1];
    wire                  w_se0 = !w_dp && !w_dn;
    wire                  w_j   = i_ls ? (w_dn && !w_dp) : (w_dp && !w_dn);
    wire                  w_k   = i_ls ? (w_dp && !w_dn) : (w_dn && !w_dp);

    always_ff @(posedge i_clk) begin : RX_SYNC
        r_dp_s <= {r_dp_s[0], i_dp};
        r_dn_s <= {r_dn_s[0], i_dn};
    end : RX_SYNC

    assign o_line = {w_dp, w_dn};

    logic [1:0]           r_rstate;             // Receive state
    logic [1:0]           r_rphase;             // Ticks since the last J/K change
    logic                 r_last_k;             // Last J/K level seen (1 = K)
    logic                 r_prev_k;             // Level at the previous bit sample
    logic [3:0]           r_zeros;              // SYNC 0 bits counted
    logic [2:0]           r_rones;              // Consecutive 1s received
    logic [2:0]           r_rbit;               // Bits in r_rsh
    logic [7:0]           r_rsh;                // Byte being assembled
    logic                 r_rerr;               // Stuffing error in this packet
    logic                 c_change;             // J/K level changed this tick
    logic                 c_sample;             // Bit sample this tick
    logic                 c_bit;                // NRZI-decoded bit at the sample

    assign c_change = w_tick && !w_se0 && (w_k != r_last_k) && (w_j || w_k);
    assign c_sample = w_tick && !c_change && (r_rphase == 2'd1);
    assign c_bit    = (w_k == r_prev_k);

    always_ff @(posedge i_clk) begin : RX_FSM
        if (!i_rst_n || o_oe) begin
            r_rstate   <= R_IDLE;
            r_rphase   <= 2'd0;
            r_last_k   <= 1'b0;
            r_prev_k   <= 1'b0;
            r_zeros    <= 4'd0;
            r_rones    <= 3'd0;
            r_rbit     <= 3'd0;
            r_rsh      <= 8'h00;
            r_rerr     <= 1'b0;
            o_rx_byte  <= 8'h00;
            o_rx_valid <= 1'b0;
            o_rx_eop   <= 1'b0;
            o_rx_err   <= 1'b0;
        end
        else begin
            o_rx_valid <= 1'b0;
            o_rx_eop   <= 1'b0;
            o_rx_err   <= 1'b0;
            if (c_change) begin
                r_rphase <= 2'd0;
                r_last_k <= w_k;
            end
            else if (w_tick) begin
                r_rphase <= r_rphase + 2'd1;
            end
            if (c_sample) begin
                case (r_rstate)
                    R_IDLE: begin
                        if (w_k) begin                      // First SYNC bit (0)
                            r_rstate <= R_SYNC;
                            r_zeros  <= 4'd1;
                            r_prev_k <= 1'b1;
                        end
                    end
                    R_SYNC: begin
                        r_prev_k <= w_k;
                        if (w_se0) begin
                            r_rstate <= R_WAITJ;
                        end
                        else if (!c_bit) begin
                            if (r_zeros == 4'd10) r_rstate <= R_WAITJ;
                            else                  r_zeros  <= r_zeros + 4'd1;
                        end
                        else if (r_zeros >= 4'd3) begin     // SYNC's closing 1
                            r_rstate <= R_DATA;
                            r_rones  <= 3'd1;
                            r_rbit   <= 3'd0;
                            r_rerr   <= 1'b0;
                        end
                        else begin
                            r_rstate <= R_WAITJ;
                        end
                    end
                    R_DATA: begin
                        if (w_se0) begin                    // EOP; one dribble bit allowed
                            r_rstate <= R_WAITJ;
                            o_rx_eop <= 1'b1;
                            o_rx_err <= r_rerr || (r_rbit > 3'd1);
                        end
                        else begin
                            r_prev_k <= w_k;
                            if (r_rones == 3'd6) begin      // Must be a stuffed 0
                                r_rones <= 3'd0;
                                if (c_bit) r_rerr <= 1'b1;
                            end
                            else begin
                                r_rones <= c_bit ? (r_rones + 3'd1) : 3'd0;
                                r_rsh   <= {c_bit, r_rsh[7:1]};
                                r_rbit  <= r_rbit + 3'd1;
                                if (r_rbit == 3'd7 && !r_rerr) begin
                                    o_rx_byte  <= {c_bit, r_rsh[7:1]};
                                    o_rx_valid <= 1'b1;
                                end
                            end
                        end
                    end
                    default: begin                          // R_WAITJ
                        if (w_j) r_rstate <= R_IDLE;
                    end
                endcase
            end
        end
    end : RX_FSM

    assign o_rx_active = (r_rstate == R_SYNC) || (r_rstate == R_DATA);

endmodule : usbh_phy
`default_nettype wire
