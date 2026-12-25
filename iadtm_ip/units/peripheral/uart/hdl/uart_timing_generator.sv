//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        uart_timing_generator.sv
//  Module:      uart_timing_generator
//  Description:
//      Generates the tx_clk/rx_clk oversample clocks from a runtime baud_rate
//      and oversampling_mode: one rising edge per oversample tick, 16 or 13
//      ticks per bit. tx_clk and rx_clk are the same signal; clk_en is high
//      in the clock after each edge of either.
//
//      A phase accumulator sets the rate. Every clock it adds
//      2 x baud_rate x oversample factor (the toggles wanted per second), and
//      each time the sum reaches CLK_FREQ it subtracts CLK_FREQ and the clocks
//      toggle. The average rate is exact, and each tick period is the ideal
//      CLK_FREQ / (oversample x baud) rounded down or up, so a bit or a whole
//      frame is never more than one clock off. A new configuration takes
//      effect on the next clock and keeps the current phase. The rate is
//      limited to one toggle per clock (a tick every two clocks, the fastest
//      an edge detector on clk can follow); baud_rate 0 stops the clocks.
//
//      History (BUG-017): the tick period used to be CLK_FREQ / (oversample x
//      baud) truncated, then rounded down to an even number of clocks for two
//      equal half periods, so the baud rate ran fast (57600 baud: +4.3 % from
//      25 MHz, +8.5 % from 20 MHz). Computing it took a multi-cycle divider
//      FSM, because XST cannot divide by a runtime value; the accumulator
//      needs no divider.
//
//      History (FEAT-037): baud_rate was 16 bits, so 65535 was the fastest
//      rate and 115200 could not be set. It is 32 bits, and the step is
//      computed in 37 bits so that no rate wraps to a slow one.
//
//  Date:        2026-10-31
//---------------------------------------------------------------------------------------
`default_nettype none
module uart_timing_generator
#(  //--------------------------------------//---------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//---------------------------------
    parameter int CLK_FREQ = 100_000_000,   // Clock frequency in Hz
    parameter bit RATE_PIPE = 1'b0          // 1: the rate's multiply has a clock of its own; a
                                            // new configuration takes effect one clock later
)  (//--------------------------------------//---------------------------------
    // Global Signals                       //
    //--------------------------------------//---------------------------------
    input wire        clk,                  // Clock signal
    input wire        rst_n,                 // Active-low reset signal
    //--------------------------------------//---------------------------------
    // Configuration Signals                // Descriptions
    //--------------------------------------//---------------------------------
    input wire [31:0] baud_rate,            // Baud rate in bits per second
    input wire        oversampling_mode,    // Oversampling mode (0: 16x, 1: 13x)
    //--------------------------------------//---------------------------------
    // Timing Strobes and clocks            // Descriptions
    //--------------------------------------//---------------------------------
    output reg        tx_clk,               // Transmit clock signal
    output reg        rx_clk,               // Receive clock signal
    output reg        clk_en                // Clock enable signal
);

    // XST 14.7 does not support the $clog2 system function in parameter
    // expressions; this is the standard Xilinx-template recursive-shift
    // replacement. It returns the number of bits needed to hold bit_depth.
    function integer clogb2(input integer bit_depth);
        for (clogb2 = 0; bit_depth > 0; clogb2 = clogb2 + 1)
            bit_depth = bit_depth >> 1;
    endfunction

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------
    localparam integer AW   = clogb2(CLK_FREQ);   // Accumulator width: holds 0..CLK_FREQ
    localparam [31:0]  FREQ = CLK_FREQ;

    //-------------------------------------------------------------------------
    // Local Nets
    //-------------------------------------------------------------------------
    wire [36:0]    w_step_mul;               // 2 x baud_rate x oversample factor
    reg  [36:0]    r_step_mul;               // The same, registered (RATE_PIPE)
    wire [36:0]    w_step_req;               // The one in use
    wire [AW-1:0]  w_step;                   // w_step_req, at most one toggle per clock
    wire           w_wrap;                   // Accumulator reaches CLK_FREQ: toggle

    reg  [AW-1:0]  r_step;                   // Added to the accumulator every clock
    reg  [AW-1:0]  r_gap;                    // CLK_FREQ - r_step
    reg  [AW-1:0]  r_acc;                    // Phase accumulator, always below CLK_FREQ

    //-------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-------------------------------------------------------------------------
    assign w_step_mul = {5'd0, baud_rate} * (oversampling_mode ? 37'd26 : 37'd32);
    assign w_step_req = RATE_PIPE ? r_step_mul : w_step_mul;
    assign w_step     = (w_step_req > {5'd0, FREQ}) ? FREQ[AW-1:0] : w_step_req[AW-1:0];
    // r_acc + r_step >= CLK_FREQ, compared without the add.
    assign w_wrap     = (r_acc >= r_gap);

    //-------------------------------------------------------------------------
    // Sequential Logic
    //-------------------------------------------------------------------------
    always @(posedge clk or negedge rst_n)
        if (!rst_n) r_step_mul <= '0;
        else        r_step_mul <= w_step_mul;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            r_step <= '0;
            r_gap  <= FREQ[AW-1:0];
            r_acc  <= '0;
        end
        else begin
            r_step <= w_step;
            r_gap  <= FREQ[AW-1:0] - w_step;
            r_acc  <= w_wrap ? (r_acc - r_gap) : (r_acc + r_step);
        end
    end

    always@(posedge clk, negedge rst_n)
        if (~rst_n) begin
            tx_clk  <= 1'b0;
            rx_clk  <= 1'b0;
            clk_en  <= 1'b0;
        end else begin
            clk_en <= w_wrap;
            if (w_wrap) begin
                tx_clk  <= ~tx_clk;
                rx_clk  <= ~rx_clk;
            end
        end

    //-------------------------------------------------------------------------
    // Module Instantiation
    //-------------------------------------------------------------------------

endmodule : uart_timing_generator
`default_nettype wire
