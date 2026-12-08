//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mic_level_demo.sv
//  Module:      mic_level_demo
//  Description:
//      Digilent Basys 2 demo for the MuseLab PMOD-Microphone v1.0 (MSM261S4030H0R,
//      I2S). i2s_mic_rx reads the mic at 50 MHz / 16 = 3.125 MHz SCK (fs = 48.8 kHz).
//      Each sample passes through a DC-blocking high-pass filter; its magnitude drives
//      a peak envelope (instant attack, exponential release) and a peak-hold register.
//      LD0-LD7 form a 6 dB-per-step level bar: LDk lights when the envelope is at least
//      2^(11+k) (LD0 about -72 dBFS, LD7 about -30 dBFS). The 7-segment display shows
//      bits [23:8] of the envelope (SW0 down) or the peak hold (SW0 up, DP lit) in hex,
//      refreshed about six times a second. BTN0 clears the peak hold; BTN3 resets.
//
//  Date:        2026-12-01
//---------------------------------------------------------------------------------------
`default_nettype none

module mic_level_demo
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer      CLK_DIV       = 16,  // 50 MHz / 16 = 3.125 MHz SCK
    parameter integer      DC_SHIFT      = 10,  // DC filter: corner ~ fs / (2 pi 2^N)
    parameter integer      DECAY_SHIFT   = 12,  // Envelope release: tau ~ 2^N samples
    parameter integer      HOLD_BITS     = 23   // Display update every 2^N clocks
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // 50 MHz board oscillator
    input  wire           i_btn3,               // Reset button (active high)
    //------------------------------------------//---------------------------------------
    // Controls                                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_btn0,               // Clear peak hold (active high)
    input  wire           i_sw0,                // Display: 0 = envelope, 1 = peak hold
    //------------------------------------------//---------------------------------------
    // PMOD-Microphone (I2S)                    // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_mic_sck,            // Bit clock
    output logic          o_mic_ws,             // Word select
    input  wire           i_mic_sd,             // Serial data
    //------------------------------------------//---------------------------------------
    // Board outputs                            // Descriptions
    //------------------------------------------//---------------------------------------
    output logic    [7:0] o_led,                // Level bar
    output logic    [6:0] o_seg,                // Segments {g,f,e,d,c,b,a}, active low
    output logic          o_dp,                 // Decimal point, active low
    output logic    [3:0] o_an                  // Digit anodes, active low
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam integer SW         = 24;                     // Sample width
    localparam integer ACC_W      = SW + 1 + DC_SHIFT;      // DC accumulator width
    localparam integer LED_BASE   = 11;                     // LD0 threshold exponent
    localparam integer REFRESH_W  = 18;                     // 7-seg scan counter width

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    logic [1:0]           r_btn3_sync;          // Reset button synchroniser
    logic [3:0]           r_por_cnt;            // Power-on / button reset stretcher
    logic                 r_rst_n;              // Internal synchronous reset
    logic [1:0]           r_btn0_sync;          // Peak-clear button synchroniser
    logic [1:0]           r_sw0_sync;           // Display-select switch synchroniser
    logic signed [ACC_W-1:0] r_dc_acc;          // DC estimate, scaled by 2^DC_SHIFT
    logic                 r_y_valid;            // r_y holds a new filtered sample
    logic signed [SW:0]   r_y;                  // Filtered sample (25 bits)
    logic [SW-1:0]        r_env;                // Peak envelope of |y|
    logic [SW-1:0]        r_peak;               // Peak hold of |y|
    logic [HOLD_BITS-1:0] r_hold_cnt;           // Display update timer
    logic [15:0]          r_disp_value;         // Value shown on the display
    logic                 r_disp_peak;          // Display shows the peak hold
    logic [REFRESH_W-1:0] r_refresh;            // 7-seg digit scan counter

    // Combinational signals
    logic signed [SW:0]   c_dc;                 // Current DC estimate
    logic signed [SW:0]   c_x;                  // Incoming sample, sign-extended
    logic signed [SW:0]   c_y;                  // x - dc
    logic [SW-1:0]        c_mag;                // |r_y|, saturated to 24 bits
    logic [SW-1:0]        c_decay;              // Envelope release step (>= 1)
    logic [3:0]           c_nibble;             // Hex digit being displayed
    logic [1:0]           c_digit;              // Digit being scanned

    // Wire / connectivity signals
    wire  [SW-1:0]        w_sample;             // Raw mic sample from i2s_mic_rx
    wire                  w_sample_valid;       // Raw sample strobe

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_x     = {w_sample[SW-1], w_sample};
    assign c_dc    = (SW+1)'(r_dc_acc >>> DC_SHIFT);
    assign c_y     = c_x - c_dc;
    assign c_decay = ((r_env >> DECAY_SHIFT) != '0) ? (r_env >> DECAY_SHIFT) : SW'(1);
    assign c_digit = r_refresh[REFRESH_W-1 -: 2];

    always_comb begin : MAGNITUDE
        logic [SW:0] v_abs;
        v_abs = r_y[SW] ? (~r_y + 1'b1) : r_y;
        c_mag = v_abs[SW] ? {SW{1'b1}} : v_abs[SW-1:0];
    end : MAGNITUDE

    always_comb begin : DIGIT_SELECT
        case (c_digit)
            2'd3:    c_nibble = r_disp_value[15:12];    // Leftmost
            2'd2:    c_nibble = r_disp_value[11:8];
            2'd1:    c_nibble = r_disp_value[7:4];
            default: c_nibble = r_disp_value[3:0];      // Rightmost
        endcase
    end : DIGIT_SELECT

    function automatic logic [6:0] hex7(input logic [3:0] i_hex);  // {g..a}, active low
        case (i_hex)
            4'h0: hex7 = 7'h40;  4'h1: hex7 = 7'h79;  4'h2: hex7 = 7'h24;
            4'h3: hex7 = 7'h30;  4'h4: hex7 = 7'h19;  4'h5: hex7 = 7'h12;
            4'h6: hex7 = 7'h02;  4'h7: hex7 = 7'h78;  4'h8: hex7 = 7'h00;
            4'h9: hex7 = 7'h10;  4'hA: hex7 = 7'h08;  4'hB: hex7 = 7'h03;
            4'hC: hex7 = 7'h46;  4'hD: hex7 = 7'h21;  4'hE: hex7 = 7'h06;
            default: hex7 = 7'h0E;
        endcase
    endfunction

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // Reset generator. These flip-flops create r_rst_n, so they have no reset of their
    // own: the documented exception to the reset rule (CODING_STANDARDS §11). The FPGA
    // configures them to zero, so r_rst_n is held low for 15 clocks after
    // configuration and while BTN3 is pressed. A bench must press BTN3 first.
    always_ff @(posedge i_clk) begin : RESET_GEN
        r_btn3_sync <= {r_btn3_sync[0], i_btn3};
        if (r_btn3_sync[1])
            r_por_cnt <= '0;
        else if (r_por_cnt != 4'hF)
            r_por_cnt <= r_por_cnt + 4'd1;
        r_rst_n <= (r_por_cnt == 4'hF) && !r_btn3_sync[1];
    end : RESET_GEN

    always_ff @(posedge i_clk) begin : INPUT_SYNC
        if (!r_rst_n) begin
            r_btn0_sync <= '0;
            r_sw0_sync  <= '0;
        end
        else begin
            r_btn0_sync <= {r_btn0_sync[0], i_btn0};
            r_sw0_sync  <= {r_sw0_sync[0], i_sw0};
        end
    end : INPUT_SYNC

    // DC blocker: dc += (x - dc) / 2^DC_SHIFT, y = x - dc.
    always_ff @(posedge i_clk) begin : DC_BLOCK
        if (!r_rst_n) begin
            r_dc_acc  <= '0;
            r_y       <= '0;
            r_y_valid <= 1'b0;
        end
        else begin
            r_y_valid <= w_sample_valid;
            if (w_sample_valid) begin
                r_y      <= c_y;
                r_dc_acc <= r_dc_acc + ACC_W'(c_y);
            end
        end
    end : DC_BLOCK

    always_ff @(posedge i_clk) begin : LEVEL
        if (!r_rst_n) begin
            r_env  <= '0;
            r_peak <= '0;
        end
        else begin
            if (r_y_valid) begin
                if (c_mag > r_env)
                    r_env <= c_mag;
                else if (r_env > c_decay)
                    r_env <= r_env - c_decay;
                else
                    r_env <= '0;
            end
            if (r_btn0_sync[1])
                r_peak <= '0;
            else if (r_y_valid && (c_mag > r_peak))
                r_peak <= c_mag;
        end
    end : LEVEL

    always_ff @(posedge i_clk) begin : LED_BAR
        if (!r_rst_n)
            o_led <= '0;
        else
            for (int k = 0; k < 8; k++)
                o_led[k] <= (r_env >> (LED_BASE + k)) != '0;
    end : LED_BAR

    always_ff @(posedge i_clk) begin : DISPLAY_VALUE
        if (!r_rst_n) begin
            r_hold_cnt   <= '0;
            r_disp_value <= '0;
            r_disp_peak  <= 1'b0;
        end
        else begin
            r_hold_cnt <= r_hold_cnt + 1'b1;
            // {HOLD_BITS{1'b1}}, not '1: sv2v writes '1 as {N{1'sb1}}, which XST 14.7
            // sign-extends in the compare, so the display never updated.
            if (r_hold_cnt == {HOLD_BITS{1'b1}}) begin
                r_disp_peak  <= r_sw0_sync[1];
                r_disp_value <= r_sw0_sync[1] ? r_peak[SW-1 -: 16] : r_env[SW-1 -: 16];
            end
        end
    end : DISPLAY_VALUE

    always_ff @(posedge i_clk) begin : DISPLAY_SCAN
        if (!r_rst_n) begin
            r_refresh <= '0;
            o_an      <= 4'hF;
            o_seg     <= 7'h7F;
            o_dp      <= 1'b1;
        end
        else begin
            r_refresh <= r_refresh + 1'b1;
            o_an      <= ~(4'b0001 << c_digit);
            o_seg     <= hex7(c_nibble);
            o_dp      <= !(r_disp_peak && (c_digit == 2'd0));
        end
    end : DISPLAY_SCAN

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    i2s_mic_rx
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .CLK_DIV            ( CLK_DIV           ), // SCK = i_clk / CLK_DIV
        .CHANNEL            ( 0                 )) // Mic L/R tied low: left slot
    u_i2s_mic_rx                                   //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Clocks, resets, pins, samples           // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk             ), // [I][1]   50 MHz clock
        .i_rst_n            ( r_rst_n           ), // [I][1]   Reset active-low
        .o_sck              ( o_mic_sck         ), // [O][1]   I2S bit clock
        .o_ws               ( o_mic_ws          ), // [O][1]   I2S word select
        .i_sd               ( i_mic_sd          ), // [I][1]   I2S serial data
        .o_sample           ( w_sample          ), // [O][24]  Sample
        .o_sample_valid     ( w_sample_valid    )); // [O][1]   Sample strobe

endmodule : mic_level_demo
`default_nettype wire
