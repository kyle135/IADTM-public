//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        fpga_top.sv
//  Module:      fpga_top
//  Description:
//      Board shell for the QMTECH XC7K325T development board: the first image to load.
//      It needs only the 50 MHz oscillator, the three LEDs and the two user buttons, and
//      no vendor IP beyond one MMCM and its buffers. LED D7 blinks at 1 Hz; D2 is on
//      while SW2 is held and D3 while SW3 is held. The LEDs light on 0 (each has its
//      resistor to 3.3 V) and the buttons read 0 while pressed. SW1 is PROGRAM_B: it
//      reconfigures the FPGA and never reaches the design.
//
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`default_nettype none
module fpga_top
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer     DEBOUNCE_TICKS  = 250_000,    // 10 ms at 25 MHz
    parameter integer     HEARTBEAT_TICKS = 12_500_000  // D7 toggle period: 0.5 s at 25 MHz
)  (//------------------------------------------//---------------------------------------
    // Clock                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk_50,             // 50 MHz oscillator (F22)
    //------------------------------------------//---------------------------------------
    // Buttons and LEDs                         // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_sw2_n,              // SW2, 0 while pressed
    input  wire           i_sw3_n,              // SW3, 0 while pressed
    output wire           o_led_d2_n,           // D2, lit by 0
    output wire           o_led_d3_n,           // D3, lit by 0
    output wire           o_led_d7_n            // D7, lit by 0
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int HB = $clog2(HEARTBEAT_TICKS); // Heartbeat counter width

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    logic [HB-1:0]        r_beat_count;         // Heartbeat divider
    logic                 r_beat;               // Heartbeat, toggles every HEARTBEAT_TICKS

    // Wire / connectivity signals
    wire                  w_clk;                // 25 MHz system clock
    wire                  w_rst_n;              // Synchronous reset
    wire                  w_sw2_n;              // SW2 debounced
    wire                  w_sw3_n;              // SW3 debounced

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign o_led_d2_n = w_sw2_n;
    assign o_led_d3_n = w_sw3_n;
    assign o_led_d7_n = ~r_beat;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge w_clk) begin : HEARTBEAT
        if (!w_rst_n) begin
            r_beat_count <= '0;
            r_beat       <= 1'b0;
        end
        else if (r_beat_count == HB'(HEARTBEAT_TICKS - 1)) begin
            r_beat_count <= '0;
            r_beat       <= ~r_beat;
        end
        else
            r_beat_count <= r_beat_count + 1'b1;
    end : HEARTBEAT

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    qk7_clk_rst u_clk_rst                          //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Clocks and reset                        // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk_50           ( i_clk_50          ), // [I][1] 50 MHz oscillator
        .o_clk_25           ( w_clk             ), // [O][1] 25 MHz
        .o_clk_200          (                   ), // [O][1] Only the DDR3 image uses it
        .o_clk_app          (                   ), // [O][1] Unused
        .o_clk_125          (                   ), // [O][1] Unused
        .o_locked           (                   ), // [O][1] Unused: o_rst_n covers it
        .o_rst_n            ( w_rst_n           )); // [O][1] Synchronous reset

    debounce #(.DEBOUNCE_TICKS(DEBOUNCE_TICKS), .RST_VALUE(1'b1)) u_debounce_sw2
    (   .i_clk(w_clk), .i_rst_n(w_rst_n), .i_raw(i_sw2_n), .o_clean(w_sw2_n));

    debounce #(.DEBOUNCE_TICKS(DEBOUNCE_TICKS), .RST_VALUE(1'b1)) u_debounce_sw3
    (   .i_clk(w_clk), .i_rst_n(w_rst_n), .i_raw(i_sw3_n), .o_clean(w_sw3_n));

endmodule : fpga_top
`default_nettype wire
