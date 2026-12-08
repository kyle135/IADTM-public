//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        uart_transmitter.sv
//  Module:      uart_transmitter
//  Description:
//      UART transmitter FSM. Serialises an 8-bit word with start/stop framing.
//
//  REWORK (2026-06-18) - two surgical changes so a single-cycle `transmit`
//  trigger reliably sends a whole frame, and so the wrapper can see TX status:
//    1. Frame advance no longer requires `transmit` to be held high. Previously
//       `enable_tx = clk_positive_edge_detect & transmit`, so a 1-cycle trigger
//       left the FSM stuck in START (TxD jammed low). Now it advances on the
//       tx_clk edge once out of IDLE; `transmit` only needs to pulse to start.
//    2. Added `o_busy` (= state_r != IDLE) so apb_uart can expose TX-ready and
//       throttle back-to-back writes.
//  Everything else is unchanged from the baseline.
//
//  Parity: the PARITY state existed but was never entered. With parity_en=1 a parity
//  bit now follows the last data bit (parity_odd=0: even parity, 1: odd parity) over
//  the data bits actually sent (5..8). Both inputs are latched when the frame starts.
//
//  Start bit: TxD stays high until the next tx_clk tick, and the start bit then lasts
//  exactly one bit period like every other bit; the frame starts up to one tick after
//  `transmit`.
//---------------------------------------------------------------------------------------
`default_nettype none
module uart_transmitter
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter CLK_FREQ = 100_000_000,       // Clock frequency in hertz
    parameter int D = 8                     // Width of the data bus
)  (//--------------------------------------//-------------------------------------------
    // Global Signals                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire        clk,                 // Core Clock Signal
    input  wire        rst_n,                // Core Reset (Active-Low)
    //--------------------------------------//-------------------------------------------
    // Configuration and Status Signals     // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire         oversampling_mode,  // Oversampling mode
    input  wire [ 31:0] baud_rate,          // Baud rate
    input  wire         stop_count,         // Stop bit count
    input  wire [  1:0] data_count,         // Data bit count
    input  wire         parity_en,          // 1 = send a parity bit after the data bits
    input  wire         parity_odd,         // Parity sense: 0 = even, 1 = odd
    input  wire         transmit,           // Start trigger (single-cycle pulse is OK)
    input  wire [D-1:0] parallel_in,        // Parallel input data
    input  wire         parallel_in_valid,  // Parallel input data valid
    input  wire         tx_clk,             // uart Transmit clock signal
    //--------------------------------------//-------------------------------------------
    // External uart Signals                // Descriptions
    //--------------------------------------//-------------------------------------------
    output reg          TxD,                // uart Serial Transmit Data
    output wire         o_busy              // High while a frame is in flight (state != IDLE)
);

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef enum int {
        IDLE,                   // Idle state
        START,                  // Start bit state
        DATA,                   // Data bit state
        PARITY,                 // Parity bit state
        STOP,                   // Stop bit state
        NULL                    // Null (single clock cycle pause)
    } state_t;

    //-----------------------------------------------------------------------------------
    // Local Nets
    //-----------------------------------------------------------------------------------
    reg         tx_clk_r;                           // Transmit clock signal
    wire        clk_positive_edge_detect;           // Receive clock edge detect signal
    wire        enable_tx;                          // Enable transmit
    wire [4:0]  w_oversample_div;                   // Ticks per bit (13x/16x mode)
    reg         enable_posi;                        // Enable Parallel to serial conversion
    state_t     state_c;                            // Next state
    state_t     state_r;                            // Current state
    reg  [2:0]  data_count_r;                       // Data bit counter (counts down from 4+data_count)
    reg         stop_count_r;                       // Stop bit counter
    reg         r_parity_en_l;                      // parity_en latched at frame start
    reg         r_parity_bit;                       // Parity bit value for the current frame
    wire [3:0]  w_nbits      = {2'b00, data_count} + 4'd5;       // Data bits sent (5..8)
    wire [3:0]  w_unsent     = 4'(D) - w_nbits;                  // Data bits not sent
    wire [D-1:0] w_data_mask = {D{1'b1}} >> w_unsent;            // Selects the bits actually sent
    reg  [4:0]  r_bit_tick_count;                   // Oversample tick counter for bit-period pacing
    reg         r_start_wait;                       // Frame accepted, line still high until the next tick
    wire        parallel_in_ready;                  // Parallel input data ready
    wire        serial_out;
    wire        w_unused_inputs;                    // Sink for unused config inputs

    //-----------------------------------------------------------------------------------
    // Combinational Logic and Contiunous Assignments
    //-----------------------------------------------------------------------------------
    assign clk_positive_edge_detect = tx_clk & ~tx_clk_r; // Rising edge detect
    assign w_oversample_div         = oversampling_mode ? 5'd13 : 5'd16;

    // Sink unused configuration inputs (oversampling_mode / baud_rate).
    assign w_unused_inputs = &{1'b0, oversampling_mode, baud_rate};

    // REWORK #1 + timing fix: tx_clk is an oversample tick; advance one frame step
    // only once per full bit period (13x or 16x ticks depending on mode).
    assign enable_tx = clk_positive_edge_detect &
                       (state_r != IDLE) &
                       (r_bit_tick_count == (w_oversample_div - 5'd1));

    // REWORK #2: expose busy.
    assign o_busy = (state_r != IDLE);

    always @* begin
        // Defaults — UART line idles HIGH (mark); no P2S shift
        TxD         = 1'b1;
        enable_posi = 1'b0;
        state_c     = state_r;
        case(state_r)
            IDLE: begin
                TxD         = 1'b1;   // Idle / mark
                enable_posi = 1'b0;
                if (transmit & parallel_in_ready & parallel_in_valid)
                    state_c = START;
                else
                    state_c = IDLE;
            end
            START: begin
                TxD = r_start_wait;   // Start bit is LOW (space), from the first tick on
                if (enable_tx) begin
                    enable_posi = 1'b1;  // Prime P2S with first bit
                    state_c = DATA;
                end else begin
                    state_c = START;
                end
            end
            DATA: begin
                TxD         = serial_out;
                enable_posi = enable_tx;  // Shift P2S on each baud clock
                if (enable_tx & (data_count_r == 3'd0)) begin
                    if (r_parity_en_l) state_c = PARITY;
                    else               state_c = STOP;
                end
                else
                    state_c = DATA;
            end
            PARITY: begin
                TxD         = r_parity_bit;
                enable_posi = 1'b0;
                if (enable_tx)
                    state_c = STOP;
                else
                    state_c = PARITY;
            end
            STOP: begin
                TxD = 1'b1;           // Stop bit is HIGH (mark)
                if (enable_tx & (stop_count_r == 1'b0))
                    state_c = NULL;
                else
                    state_c = STOP;
            end
            NULL: begin
                TxD     = 1'b1;
                state_c = IDLE;
            end
            default: begin
                state_c = IDLE;
            end
        endcase
    end

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always@(posedge clk, negedge rst_n)
        if (~rst_n) begin
            tx_clk_r <= 1'b0;
            data_count_r <= 3'b0;
            stop_count_r <= 1'b0;
            r_parity_en_l <= 1'b0;
            r_parity_bit  <= 1'b0;
            r_bit_tick_count <= 5'd0;
            r_start_wait <= 1'b1;
            state_r <= IDLE;

        end
        else begin
            tx_clk_r <= tx_clk;

            if (state_r == IDLE) begin
                r_bit_tick_count <= 5'd0;
                r_start_wait     <= 1'b1;
            end
            else if (clk_positive_edge_detect) begin
                r_start_wait <= 1'b0;
                if (r_start_wait)
                    r_bit_tick_count <= 5'd0;       // the first tick opens the start bit
                else if (r_bit_tick_count == (w_oversample_div - 5'd1))
                    r_bit_tick_count <= 5'd0;
                else
                    r_bit_tick_count <= r_bit_tick_count + 5'd1;
            end

            if (state_r == IDLE) begin
                // data_count[1:0] = 0..3 encodes 5..8 data bits; load as
                // count-down value (4..7) so that 0 signals last bit sent.
                data_count_r <= {1'b0, data_count} + 3'd4;
                stop_count_r <= stop_count;
                r_parity_en_l <= parity_en;
                r_parity_bit  <= parity_odd ^ (^(parallel_in & w_data_mask));
            end else if (state_r == DATA && enable_tx) begin
                data_count_r <= data_count_r - 3'd1;
            end else if (state_r == STOP && enable_tx) begin
                stop_count_r <= stop_count_r - 1'b1;
            end

            state_r <= state_c;
        end


    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------
    uart_parallel_to_serial
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D                  ( 8                 )) // Width of the data bus
    u_AXIM_UART_ParallelToSerial                   //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Direction, Size & Descriptions
        //-----------------------------------------//------------------------------------
        .clk                ( clk               ), // [I][1] Clock signal
        .rst_n               ( rst_n              ), // [I][1] Active low reset
        //-----------------------------------------//------------------------------------
        // Data to be serialized                   // Direction, Size & Descriptions
        //-----------------------------------------//------------------------------------
        .parallel_in_ready  ( parallel_in_ready ), // [O][1] Ready for serial data
        .parallel_in_valid  ( parallel_in_valid ), // [I][1] Serial data is valid
        .parallel_in        ( parallel_in       ), // [I][1] Serial data
        //-----------------------------------------//------------------------------------
        // Serialized Data                         // Direction, Size & Descriptions
        //-----------------------------------------//------------------------------------
        .serial_out_ready  ( enable_posi        ), // [I][1] Parallel data is ready
        /* verilator lint_off PINCONNECTEMPTY */
        .serial_out_valid  (                    ), // [O][1] Parallel data is valid
        /* verilator lint_on PINCONNECTEMPTY */
        .serial_out        ( serial_out         ));// [O][I] Parallel data

endmodule : uart_transmitter
`default_nettype wire
