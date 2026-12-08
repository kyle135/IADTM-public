//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ng_watchdog.sv
//  Module:      ng_watchdog
//  Description:
//      Neo Geo watchdog. A counter of master clocks restarts on each kick (a write to
//      REG_DIPSW, decoded by ng_io). If PERIOD clocks pass with no kick, the watchdog
//      holds the system reset o_rst_n low for RST_CLOCKS clocks, then counts again from
//      zero. o_rst_n is also low while the board reset i_rst_n is, which is the only
//      reset of this module, so the pulse it makes cannot cut itself short.
//
//      The NeoGeo Development Wiki gives the period as unverified. PERIOD defaults to
//      eight frames of 384 x 264 pixels at master / 4: 3,244,032 clocks, 134.2 ms on
//      the AES, the eight frames MAME uses.
//
//  Date:        2026-11-24
//---------------------------------------------------------------------------------------
`default_nettype none
module ng_watchdog
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer PERIOD     = 3244032,     // Master clocks without a kick
    parameter integer RST_CLOCKS = 32           // Length of the reset it gives
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_rst_n,              // Board reset, active-low synchronous
    //------------------------------------------//---------------------------------------
    // Watchdog                                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_kick,               // One-clock pulse: restart the count
    output logic          o_rst_n,              // System reset, active-low
    output logic          o_fired               // One-clock pulse when a reset starts
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam integer CW = $clog2(PERIOD + 1); // Counter width
    localparam integer RW = $clog2(RST_CLOCKS + 1);
    localparam logic [CW-1:0] CNT_LAST = CW'(PERIOD - 1);
    localparam logic [RW-1:0] RST_LEN  = RW'(RST_CLOCKS);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals
    logic [CW-1:0] r_cnt;                       // Clocks since the last kick
    logic [RW-1:0] r_rst_cnt;                   // Reset clocks still to give
    logic          r_fired;                     // The count expired last clock

    // Combinational signals
    logic          c_expire;                    // PERIOD clocks without a kick

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_expire = (r_rst_cnt == '0) && !i_kick && (r_cnt == CNT_LAST);
    assign o_rst_n  = i_rst_n && (r_rst_cnt == '0);
    assign o_fired  = r_fired;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : COUNT
        if (!i_rst_n) begin
            r_cnt     <= '0;
            r_rst_cnt <= '0;
            r_fired   <= 1'b0;
        end
        else begin
            r_fired <= c_expire;
            if (r_rst_cnt != '0) begin
                r_rst_cnt <= r_rst_cnt - 1'b1;
                r_cnt     <= '0;
            end
            else if (c_expire) begin
                r_rst_cnt <= RST_LEN;
                r_cnt     <= '0;
            end
            else if (i_kick)
                r_cnt <= '0;
            else
                r_cnt <= r_cnt + 1'b1;
        end
    end : COUNT

endmodule : ng_watchdog
`default_nettype wire
