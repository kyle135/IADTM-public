//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        uart_receiver.sv
//  Module:      uart_receiver
//  Description:
//      UART receiver: 5-8 data bits (LSB first), optional even/odd parity, one
//      or more stop bits. The counterpart of uart_transmitter, configured by the
//      same oversampling_mode/data_count/parity inputs.
//
//      Everything runs on clk. rx_clk, the oversample clock from
//      uart_timing_generator, is sampled on clk like uart_transmitter samples
//      tx_clk, and each rising edge is one oversample tick: 16 ticks per bit,
//      or 13 with oversampling_mode = 1. RxD is asynchronous, so it passes
//      through a two-flop synchroniser and is then sampled once per tick.
//
//      Sampling:
//        - IDLE: a tick that sees RxD low after a tick that saw it high is a
//          start-bit edge, so a line held low (break, or a framing error) does
//          not retrigger until it returns high.
//        - START: half a bit later (8 ticks at 16x, 6 at 13x) RxD is sampled
//          again; if it is high the edge was a glitch and the FSM returns to
//          IDLE. That sample point is the centre of the start bit, and every
//          later bit is sampled one full bit period after the previous one.
//        - DATA, PARITY, STOP: one sample per bit at its centre.
//        - The frame ends at the centre of the first stop bit, so the receiver
//          is ready for the next start bit half a bit early. Like a 16550 it
//          checks only the first stop bit, so stop_count is not used here.
//
//      parallel_out_valid pulses for one clk cycle per frame, including frames
//      with an error. o_frame_error (first stop bit low) and o_parity_error
//      describe that frame; they update together with parallel_out and hold
//      until the next frame. Data bits sit in parallel_out[nbits-1:0] and the
//      bits above them read 0.
//
//      History: the earlier receiver was clocked by rx_clk itself and so could
//      not detect rx_clk edges; it also never exposed the assembled byte
//      (BUG-011). Its capture/RTS/CTS handshake is dropped.
//
//  Date:        2026-10-24
//---------------------------------------------------------------------------------------
`default_nettype none
module uart_receiver
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter CLK_FREQ = 100_000_000,       // Clock frequency in hertz (rate comes from rx_clk)
    parameter int D = 8                     // Width of the data bus (at least 8)
)  (//--------------------------------------//-------------------------------------------
    // Global Signals                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire          clk,               // Clock Signal
    input  wire          rst_n,             // Reset (Active-Low)
    //--------------------------------------//-------------------------------------------
    // Configuration Signals                // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire          oversampling_mode, // Oversampling mode (0: 16x, 1: 13x)
    input  wire [31:0]   baud_rate,         // Baud rate (unused: rx_clk already carries it)
    input  wire          stop_count,        // Stop bit count (unused: only the first is checked)
    input  wire [ 1:0]   data_count,        // Data bit count (00=5, 01=6, 10=7, 11=8)
    input  wire          parity_en,         // 1 = a parity bit follows the data bits
    input  wire          parity_odd,        // Parity sense: 0 = even, 1 = odd
    input  wire          rx_clk,            // Oversample clock from uart_timing_generator
    //--------------------------------------//-------------------------------------------
    // External uart Signals                // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire          RxD,               // Serial Receive Data (asynchronous)
    //--------------------------------------//-------------------------------------------
    // Received Data                        // Descriptions
    //--------------------------------------//-------------------------------------------
    output reg  [D-1:0]  parallel_out,      // Received data bits, right-aligned
    output reg           parallel_out_valid,// One-cycle pulse per received frame
    output reg           o_frame_error,     // Frame in parallel_out had a low stop bit
    output reg           o_parity_error     // Frame in parallel_out had a parity mismatch
);

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    //                                P
    // ________ S D D D D D D D D D D A S S _______________ S . . .
    // ////////|T|A|A|A|A|A|A|A|A|A|A|R|T|T|///////////////|T|.|.|.
    // ////////|A|T|T|T|T|T|T|T|T|T|T|I|O|O|///////////////|A|.|.|.
    // ////////|R|A|A|A|A|A|A|A|A|A|A|T|P|P|///////////////|R|.|.|.
    // ////////|T|0|1|2|3|4|5|6|7|7|8|Y|0|1|///////////////|T|.|.|.
    // '-'-'-'-'-'-'-'-'-'-'-'-'-'-'-'-'-'-'-'-'-'-'-'-'-'-'-'-'-'-
    typedef enum logic [2:0] {
        IDLE,                   // Wait for a start-bit edge
        START,                  // Confirm the start bit at its centre
        DATA,                   // Sample the data bits
        PARITY,                 // Sample the parity bit
        STOP                    // Sample the first stop bit and deliver the frame
    } state_t;

    //-----------------------------------------------------------------------------------
    // Local Nets
    //-----------------------------------------------------------------------------------
    state_t     state_r;                            // Current state
    reg         rx_clk_r;                           // rx_clk sampled on clk (edge detect)
    reg         rxd_meta;                           // RxD synchroniser, first stage
    reg         rxd_sync;                           // RxD synchroniser, second stage
    reg         rxd_tick_r;                         // RxD as seen at the previous tick
    reg  [3:0]  tick_count_r;                       // Ticks since the last sample point
    reg  [2:0]  bit_index_r;                        // Data bit being received
    reg  [2:0]  last_bit_r;                         // Index of the last data bit (4..7)
    reg         parity_en_r;                        // parity_en latched at frame start
    reg         parity_odd_r;                       // parity_odd latched at frame start
    reg         parity_r;                           // XOR of the data bits received so far
    reg         parity_error_r;                     // Parity mismatch seen in this frame
    reg  [D-1:0] shift_r;                           // Data bits received so far
    wire        tick;                               // One oversample tick
    wire [3:0]  last_tick;                          // Ticks per bit minus one: 15 or 12
    wire [3:0]  ticks_to_centre;                    // Half a bit: 8 or 6
    wire        bit_centre;                         // This tick is a sample point (not START)
    wire        w_unused_inputs;                    // Sink for unused config inputs

    //-----------------------------------------------------------------------------------
    // Combinational Logic and Continuous Assignments
    //-----------------------------------------------------------------------------------
    assign tick            = rx_clk & ~rx_clk_r;    // Rising edge of the oversample clock
    assign last_tick       = oversampling_mode ? 4'd12 : 4'd15;
    assign ticks_to_centre = oversampling_mode ? 4'd6  : 4'd8;
    assign bit_centre      = tick & (tick_count_r == last_tick);
    assign w_unused_inputs = &{1'b0, baud_rate, stop_count};

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always @(posedge clk, negedge rst_n)
        if (~rst_n) begin
            rx_clk_r           <= 1'b0;
            rxd_meta           <= 1'b1;
            rxd_sync           <= 1'b1;
            rxd_tick_r         <= 1'b0;             // see the line idle before a start edge
            tick_count_r       <= 4'd0;
            bit_index_r        <= 3'd0;
            last_bit_r         <= 3'd7;
            parity_en_r        <= 1'b0;
            parity_odd_r       <= 1'b0;
            parity_r           <= 1'b0;
            parity_error_r     <= 1'b0;
            shift_r            <= '0;
            parallel_out       <= '0;
            parallel_out_valid <= 1'b0;
            o_frame_error      <= 1'b0;
            o_parity_error     <= 1'b0;
            state_r            <= IDLE;
        end
        else begin
            rx_clk_r           <= rx_clk;
            rxd_meta           <= RxD;
            rxd_sync           <= rxd_meta;
            parallel_out_valid <= 1'b0;

            if (tick)
                rxd_tick_r <= rxd_sync;

            // Tick counter: counts oversample ticks between sample points.
            if (state_r == IDLE)
                tick_count_r <= 4'd0;
            else if (tick)
                tick_count_r <= bit_centre ? 4'd0 : tick_count_r + 4'd1;

            case (state_r)
                IDLE: begin
                    if (tick & rxd_tick_r & ~rxd_sync) begin
                        // Latch the frame format so a mid-frame write cannot split it.
                        last_bit_r     <= {1'b0, data_count} + 3'd4;
                        parity_en_r    <= parity_en;
                        parity_odd_r   <= parity_odd;
                        parity_r       <= 1'b0;
                        parity_error_r <= 1'b0;
                        bit_index_r    <= 3'd0;
                        shift_r        <= '0;
                        state_r        <= START;
                    end
                end
                // The detecting tick is up to one tick after the falling edge, so
                // ticks_to_centre more ticks lands on the centre of the start bit.
                START: begin
                    if (tick && (tick_count_r == (ticks_to_centre - 4'd1))) begin
                        tick_count_r <= 4'd0;
                        state_r      <= rxd_sync ? IDLE : DATA;   // high again: glitch
                    end
                end
                DATA: begin
                    if (bit_centre) begin
                        shift_r[bit_index_r] <= rxd_sync;
                        parity_r             <= parity_r ^ rxd_sync;
                        bit_index_r          <= bit_index_r + 3'd1;
                        if (bit_index_r == last_bit_r)
                            state_r <= parity_en_r ? PARITY : STOP;
                    end
                end
                // Even parity: data bits plus parity bit hold an even number of ones.
                PARITY: begin
                    if (bit_centre) begin
                        parity_error_r <= (parity_r ^ rxd_sync) != parity_odd_r;
                        state_r        <= STOP;
                    end
                end
                STOP: begin
                    if (bit_centre) begin
                        parallel_out       <= shift_r;
                        parallel_out_valid <= 1'b1;
                        o_frame_error      <= ~rxd_sync;
                        o_parity_error     <= parity_error_r;
                        state_r            <= IDLE;
                    end
                end
                default: state_r <= IDLE;
            endcase
        end

endmodule : uart_receiver
`default_nettype wire
