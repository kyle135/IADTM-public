//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        performance_counter.sv
//  Module:      performance_counter
//  Description:
//      Event counter with a per-epoch rate for performance statistics.
//
//        signal_count    Running total of the clock cycles in which signal_event was
//                        high since signal_rst was released. Free-running 32-bit
//                        counter; it wraps modulo 2**32, so software that polls it
//                        should take differences of successive reads.
//        signal_average  Events counted during the last completed epoch (an event
//                        rate in events per epoch). It is 0 until the first epoch
//                        completes and is replaced at every epoch boundary.
//
//      An epoch is EPOCH_LIMIT cycles of timer_clk (10000 cycles of the 100 MHz timer
//      clock = 100 us by default). The events are counted on signal_clk, so the epoch
//      boundary is carried across the clock domains as a toggle (two-flop
//      synchronizer plus edge detect). The boundary therefore lands within a couple of
//      signal_clk cycles of the ideal time, and every event is counted in exactly one
//      epoch: no event is lost or counted twice at a boundary.
//
//      Requirements: EPOCH_LIMIT >= 2, and an epoch (EPOCH_LIMIT timer_clk periods)
//      must be longer than two signal_clk periods so the toggle is always seen.
//
//      signal_rst is active-high. It asserts asynchronously in both domains and its
//      release is synchronized to timer_clk, so the epoch timer restarts from zero
//      after every reset.
//---------------------------------------------------------------------------------------
`default_nettype none

module performance_counter
#(  //----------------------------------//--------------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//--------------------------------------------------
    parameter int EPOCH_LIMIT = 10000   // timer_clk cycles per epoch (>= 2)
)  (//----------------------------------//--------------------------------------------------
    // Measurement domain               // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire        signal_clk,      // Clock the events are counted on
    input  wire        signal_rst,      // Reset (active-high)
    input  wire        signal_event,    // Event strobe: one count per clock it is high
    //----------------------------------//--------------------------------------------------
    // Results (signal_clk domain)      // Descriptions
    //----------------------------------//--------------------------------------------------
    output wire [31:0] signal_count,    // Events since reset (wraps modulo 2**32)
    output wire [31:0] signal_average,  // Events in the last completed epoch
    //----------------------------------//--------------------------------------------------
    // Epoch timing domain              // Descriptions
    //----------------------------------//--------------------------------------------------
    input  wire        timer_clk        // Epoch clock (100 MHz reference)
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam int TW = (EPOCH_LIMIT > 2) ? $clog2(EPOCH_LIMIT) : 1;   // Timer width

    //-----------------------------------------------------------------------------------
    // Timer domain
    //-----------------------------------------------------------------------------------
    reg  [1:0]     r_timer_rst_sync;    // signal_rst, released synchronously to timer_clk
    reg  [TW-1:0]  r_timer_cnt;         // Cycles into the epoch
    reg            r_epoch_toggle;      // Flips at every epoch boundary
    wire           w_timer_rst;
    wire           w_epoch_end;

    assign w_timer_rst = r_timer_rst_sync[1];
    assign w_epoch_end = (r_timer_cnt == TW'(EPOCH_LIMIT - 1));

    always_ff @(posedge timer_clk or posedge signal_rst) begin : TIMER_RESET_SYNC
        if (signal_rst) r_timer_rst_sync <= 2'b11;
        else            r_timer_rst_sync <= {r_timer_rst_sync[0], 1'b0};
    end : TIMER_RESET_SYNC

    always_ff @(posedge timer_clk or posedge w_timer_rst) begin : EPOCH_TIMER
        if (w_timer_rst) begin
            r_timer_cnt    <= '0;
            r_epoch_toggle <= 1'b0;
        end else if (w_epoch_end) begin
            r_timer_cnt    <= '0;
            r_epoch_toggle <= ~r_epoch_toggle;
        end else begin
            r_timer_cnt    <= r_timer_cnt + 1'b1;
        end
    end : EPOCH_TIMER

    //-----------------------------------------------------------------------------------
    // Measurement domain
    //-----------------------------------------------------------------------------------
    reg  [1:0]     r_toggle_sync;       // r_epoch_toggle synchronized to signal_clk
    reg            r_toggle_prev;       // Previous synchronized toggle (edge detect)
    reg  [31:0]    r_count;             // Events since reset
    reg  [31:0]    r_epoch_events;      // Events in the epoch in progress
    reg  [31:0]    r_average;           // Events in the last completed epoch
    wire           w_epoch_tick;        // Epoch boundary in the signal_clk domain
    wire [31:0]    w_epoch_total;       // Epoch events including this clock's event

    assign w_epoch_tick  = r_toggle_sync[1] ^ r_toggle_prev;
    assign w_epoch_total = r_epoch_events + {31'd0, signal_event};

    always_ff @(posedge signal_clk or posedge signal_rst) begin : EPOCH_SYNC
        if (signal_rst) begin
            r_toggle_sync <= 2'b00;
            r_toggle_prev <= 1'b0;
        end else begin
            r_toggle_sync <= {r_toggle_sync[0], r_epoch_toggle};
            r_toggle_prev <= r_toggle_sync[1];
        end
    end : EPOCH_SYNC

    always_ff @(posedge signal_clk or posedge signal_rst) begin : COUNTERS
        if (signal_rst) begin
            r_count        <= 32'd0;
            r_epoch_events <= 32'd0;
            r_average      <= 32'd0;
        end else begin
            r_count <= r_count + {31'd0, signal_event};
            if (w_epoch_tick) begin
                r_average      <= w_epoch_total;
                r_epoch_events <= 32'd0;
            end else begin
                r_epoch_events <= w_epoch_total;
            end
        end
    end : COUNTERS

    assign signal_count   = r_count;
    assign signal_average = r_average;

endmodule : performance_counter

`default_nettype wire
