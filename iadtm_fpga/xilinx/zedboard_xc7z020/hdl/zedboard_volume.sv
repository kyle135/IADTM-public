//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        zedboard_volume.sv
//  Module:      zedboard_volume
//  Description:
//      The ZedBoard consoles' volume control. With i_mode (SW5 up) BTNU / BTND step the
//      level up and down: 16 levels 3 dB apart, 15 = 0 dB, 0 = mute, START after
//      configuration (kept across resets: there is no reset input). The buttons are
//      sampled about 60 times a second (debounced); a press steps once, a hold repeats
//      after 24 samples, every 6. The console's samples are scaled by the level's gain
//      (Q1.15) on their way to the codec, one clock late. The top masks the pad's Up and
//      Down while i_mode is set, and shows o_bar on the LEDs then (LD0 up to LD7, half a
//      LED a level: 0 none, 1-2 LD0, ... 15 all eight).
//
//  Date:        2026-12-08
//---------------------------------------------------------------------------------------
`default_nettype none
module zedboard_volume
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int          CLK_HZ = 21_477_272, // i_clk
    parameter logic [3:0]  START  = 4'd11       // -12 dB
)
(   //------------------------------------------//---------------------------------------
    // Ports                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire               i_clk,            // [CLK]
    input  wire               i_mode,           // SW5 up (any clock: synchronised here)
    input  wire               i_up,             // BTNU
    input  wire               i_down,           // BTND
    input  wire signed [15:0] i_left,
    input  wire signed [15:0] i_right,
    output logic signed [15:0] o_left,
    output logic signed [15:0] o_right,
    output logic [3:0]        o_level,
    output logic [7:0]        o_bar
);

    localparam int TICK = CLK_HZ / 60;

    logic [2:0][1:0]       r_s      = '0;          // {mode, up, down} synchronisers
    logic [1:0]            r_s_mode = '0;
    logic [$clog2(TICK)-1:0] r_tick = '0;
    logic [1:0]            r_btn    = 2'b00;       // {up, down} at the last sample
    logic [4:0]            r_hold   = '0;          // Samples held
    logic [3:0]            r_level  = START;

    wire                   w_mode = r_s_mode[1];
    wire  [1:0]            w_btn  = w_mode ? {r_s[1][1], r_s[1][0]} : 2'b00;

    always_ff @(posedge i_clk) begin
        r_s      <= {r_s[1:0], {i_up, i_down}};
        r_s_mode <= {r_s_mode[0], i_mode};
        if (r_tick != '0) r_tick <= r_tick - 1'b1;
        else begin
            r_tick <= ($bits(r_tick))'(TICK - 1);
            r_btn  <= w_btn;
            if (w_btn != r_btn) r_hold <= '0;
            else if (w_btn != 2'b00) r_hold <= (r_hold == 5'd23) ? 5'd17 : r_hold + 5'd1;
            if ((w_btn != r_btn) || (w_btn != 2'b00 && r_hold == 5'd23)) begin
                if (w_btn == 2'b10 && r_level != 4'd15) r_level <= r_level + 4'd1;
                if (w_btn == 2'b01 && r_level != 4'd0)  r_level <= r_level - 4'd1;
            end
        end
    end

    function automatic logic [15:0] gain(input logic [3:0] l);
        case (l)
            4'd0:  gain = 16'd0;     4'd1:  gain = 16'd260;   4'd2:  gain = 16'd368;
            4'd3:  gain = 16'd519;   4'd4:  gain = 16'd734;   4'd5:  gain = 16'd1036;
            4'd6:  gain = 16'd1464;  4'd7:  gain = 16'd2067;  4'd8:  gain = 16'd2920;
            4'd9:  gain = 16'd4125;  4'd10: gain = 16'd5827;  4'd11: gain = 16'd8231;
            4'd12: gain = 16'd11626; 4'd13: gain = 16'd16422; 4'd14: gain = 16'd23197;
            default: gain = 16'd32767;
        endcase
    endfunction

    logic signed [16:0]    r_gain = '0;
    wire  signed [32:0]    w_l = i_left  * r_gain;
    wire  signed [32:0]    w_r = i_right * r_gain;
    always_ff @(posedge i_clk) begin
        r_gain  <= $signed({1'b0, gain(r_level)});
        o_left  <= 16'(w_l >>> 15);
        o_right <= 16'(w_r >>> 15);
    end

    wire [4:0] w_leds = (5'(r_level) + 5'd1) >> 1; // 0 .. 8
    assign o_level = r_level;
    assign o_bar   = 8'((9'd1 << w_leds) - 9'd1);

endmodule
`default_nettype wire
