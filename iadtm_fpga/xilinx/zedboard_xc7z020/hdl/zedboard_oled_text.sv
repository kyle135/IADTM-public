//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        zedboard_oled_text.sv
//  Module:      zedboard_oled_text
//  Description:
//      Four lines of sixteen characters on the ZedBoard's 128 x 32 OLED (an SSD1306 on a
//      write-only SPI bus: SCLK, SDIN, D/C, RES, and the active-low VDD and VBAT supply
//      enables). After reset: VDD on, display off, a RES pulse, charge pump and
//      pre-charge, VBAT on and 100 ms, contrast, the scan directions (FLIP), COM pins,
//      horizontal addressing, display on; then the whole screen is sent again and again
//      from i_text (about 1.6 ms a screen at CLK_HZ / (2 x HALF) SCLK).
//
//      i_text: 64 ASCII characters, line 0 character 0 in bits 511:504. Characters are
//      5 x 7 in 8-pixel cells: space, 0-9, A-Z, ':', '-', '.', '/', '+'; anything else is
//      blank.
//
//  Date:        2026-12-07
//---------------------------------------------------------------------------------------
`default_nettype none
module zedboard_oled_text
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int        CLK_HZ = 21_477_272,   // i_clk, for the power-up delays
    parameter int        HALF   = 4,            // Clocks per SCLK half (2.7 MHz at 21.5 MHz)
    parameter bit        FLIP   = 1'b1          // Segment and COM scan reversed (A1, C8)
)
(   //------------------------------------------//---------------------------------------
    // Ports                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire              i_clk,             // [CLK]
    input  wire              i_rst_n,           // Active-low synchronous reset
    input  wire  [511:0]     i_text,            // 4 x 16 ASCII characters
    output logic             o_sclk,
    output logic             o_sdin,
    output logic             o_dc,              // 0 command, 1 data
    output logic             o_res_n,           // Reset, low = reset
    output logic             o_vdd_n,           // Logic supply, low = on
    output logic             o_vbat_n           // Panel supply, low = on
);

    //-----------------------------------------------------------------------------------
    // Font: rows 0-6 of 5 pixels, leftmost first
    //-----------------------------------------------------------------------------------
    function automatic logic [34:0] glyph(input logic [7:0] c);
        glyph = '0;
        case (c)
            "0": glyph = 35'b01110_10001_10011_10101_11001_10001_01110;
            "1": glyph = 35'b00100_01100_00100_00100_00100_00100_01110;
            "2": glyph = 35'b01110_10001_00001_00010_00100_01000_11111;
            "3": glyph = 35'b11111_00010_00100_00010_00001_10001_01110;
            "4": glyph = 35'b00010_00110_01010_10010_11111_00010_00010;
            "5": glyph = 35'b11111_10000_11110_00001_00001_10001_01110;
            "6": glyph = 35'b00110_01000_10000_11110_10001_10001_01110;
            "7": glyph = 35'b11111_00001_00010_00100_01000_01000_01000;
            "8": glyph = 35'b01110_10001_10001_01110_10001_10001_01110;
            "9": glyph = 35'b01110_10001_10001_01111_00001_00010_01100;
            "A": glyph = 35'b01110_10001_10001_11111_10001_10001_10001;
            "B": glyph = 35'b11110_10001_10001_11110_10001_10001_11110;
            "C": glyph = 35'b01110_10001_10000_10000_10000_10001_01110;
            "D": glyph = 35'b11100_10010_10001_10001_10001_10010_11100;
            "E": glyph = 35'b11111_10000_10000_11110_10000_10000_11111;
            "F": glyph = 35'b11111_10000_10000_11110_10000_10000_10000;
            "G": glyph = 35'b01110_10001_10000_10111_10001_10001_01111;
            "H": glyph = 35'b10001_10001_10001_11111_10001_10001_10001;
            "I": glyph = 35'b01110_00100_00100_00100_00100_00100_01110;
            "J": glyph = 35'b00111_00010_00010_00010_00010_10010_01100;
            "K": glyph = 35'b10001_10010_10100_11000_10100_10010_10001;
            "L": glyph = 35'b10000_10000_10000_10000_10000_10000_11111;
            "M": glyph = 35'b10001_11011_10101_10101_10001_10001_10001;
            "N": glyph = 35'b10001_10001_11001_10101_10011_10001_10001;
            "O": glyph = 35'b01110_10001_10001_10001_10001_10001_01110;
            "P": glyph = 35'b11110_10001_10001_11110_10000_10000_10000;
            "Q": glyph = 35'b01110_10001_10001_10001_10101_10010_01101;
            "R": glyph = 35'b11110_10001_10001_11110_10100_10010_10001;
            "S": glyph = 35'b01111_10000_10000_01110_00001_00001_11110;
            "T": glyph = 35'b11111_00100_00100_00100_00100_00100_00100;
            "U": glyph = 35'b10001_10001_10001_10001_10001_10001_01110;
            "V": glyph = 35'b10001_10001_10001_10001_10001_01010_00100;
            "W": glyph = 35'b10001_10001_10001_10101_10101_10101_01010;
            "X": glyph = 35'b10001_10001_01010_00100_01010_10001_10001;
            "Y": glyph = 35'b10001_10001_01010_00100_00100_00100_00100;
            "Z": glyph = 35'b11111_00001_00010_00100_01000_10000_11111;
            ":": glyph = 35'b00000_00100_00100_00000_00100_00100_00000;
            "-": glyph = 35'b00000_00000_00000_11111_00000_00000_00000;
            ".": glyph = 35'b00000_00000_00000_00000_00000_01100_01100;
            "/": glyph = 35'b00000_00001_00010_00100_01000_10000_00000;
            "+": glyph = 35'b00000_00100_00100_11111_00100_00100_00000;
            default: glyph = '0;
        endcase
    endfunction

    // Screen byte d: page d[8:7] (a text line), column d[6:0]; bit r is pixel row r
    function automatic logic [7:0] screen_byte(input logic [8:0] d, input logic [511:0] t);
        logic [5:0]  ci = {d[8:7], d[6:3]};
        logic [7:0]  ch = t[511 - 8 * ci -: 8];
        logic [34:0] g  = glyph(ch);
        logic [2:0]  x  = d[2:0];
        screen_byte = '0;
        if (x >= 3'd1 && x <= 3'd5)
            for (int r = 0; r < 7; r++) screen_byte[r] = g[34 - 5 * r - (x - 1)];
    endfunction

    //-----------------------------------------------------------------------------------
    // The sequence: {kind, value}; kind 0 command, 1 wait value ms, 2 pins
    // {res_n, vbat_n, vdd_n} = value[2:0], 3 the screen (512 data bytes), then back to
    // LOOP for the next
    //-----------------------------------------------------------------------------------
    localparam int LOOP = 23;
    function automatic logic [9:0] seq(input logic [4:0] i);
        case (i)
            0:  seq = {2'd2, 8'h06};                // VDD on
            1:  seq = {2'd1, 8'd1};
            2:  seq = {2'd0, 8'hAE};                // Display off
            3:  seq = {2'd2, 8'h02};                // RES low
            4:  seq = {2'd1, 8'd1};
            5:  seq = {2'd2, 8'h06};                // RES high
            6:  seq = {2'd1, 8'd1};
            7:  seq = {2'd0, 8'h8D};                // Charge pump on
            8:  seq = {2'd0, 8'h14};
            9:  seq = {2'd0, 8'hD9};                // Pre-charge
            10: seq = {2'd0, 8'hF1};
            11: seq = {2'd2, 8'h04};                // VBAT on
            12: seq = {2'd1, 8'd100};
            13: seq = {2'd0, 8'h81};                // Contrast
            14: seq = {2'd0, 8'h0F};
            15: seq = {2'd0, FLIP ? 8'hA1 : 8'hA0}; // Segment remap
            16: seq = {2'd0, FLIP ? 8'hC8 : 8'hC0}; // COM scan direction
            17: seq = {2'd0, 8'hDA};                // COM pins: sequential, remapped
            18: seq = {2'd0, 8'h20};
            19: seq = {2'd0, 8'h20};                // Horizontal addressing
            20: seq = {2'd0, 8'h00};
            21: seq = {2'd0, 8'hAF};                // Display on
            22: seq = {2'd1, 8'd1};
            23: seq = {2'd0, 8'h21};                // Columns 0-127
            24: seq = {2'd0, 8'h00};
            25: seq = {2'd0, 8'h7F};
            26: seq = {2'd0, 8'h22};                // Pages 0-3
            27: seq = {2'd0, 8'h00};
            28: seq = {2'd0, 8'h03};
            default: seq = {2'd3, 8'h00};           // The screen
        endcase
    endfunction

    localparam int MS = CLK_HZ / 1000;
    localparam int HW = $clog2(HALF + 1);

    logic [4:0]    r_i;
    logic [8:0]    r_d;
    logic          r_scr;                           // Sending the screen
    logic [6:0]    r_ms;
    logic [$clog2(MS+1)-1:0] r_tick;
    logic          r_wait;
    logic [7:0]    r_sh;
    logic [3:0]    r_bit;                           // 0 idle, 1-8 bits left
    logic [HW-1:0] r_div;
    wire  [9:0]    w_seq = seq(r_i);
    wire  [7:0]    w_byte = screen_byte(r_d, i_text);

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_i <= '0; r_d <= '0; r_scr <= 1'b0; r_ms <= '0; r_tick <= '0; r_wait <= 1'b0;
            r_sh <= '0; r_bit <= '0; r_div <= '0;
            o_sclk <= 1'b0; o_sdin <= 1'b0; o_dc <= 1'b0;
            o_res_n <= 1'b1; o_vdd_n <= 1'b1; o_vbat_n <= 1'b1;
        end else if (r_bit != 4'd0) begin           // Shifting a byte, MSB first, mode 0
            if (r_div == HW'(HALF - 1)) begin
                r_div <= '0;
                if (!o_sclk) o_sclk <= 1'b1;        // The panel samples on the rise
                else begin
                    o_sclk <= 1'b0;
                    r_bit  <= r_bit - 4'd1;
                    o_sdin <= r_sh[6]; r_sh <= {r_sh[6:0], 1'b0};
                end
            end else
                r_div <= r_div + HW'(1);
        end else if (r_wait) begin
            if (r_tick == '0) begin
                r_tick <= ($bits(r_tick))'(MS - 1);
                if (r_ms == 7'd0) r_wait <= 1'b0;
                else r_ms <= r_ms - 7'd1;
            end else
                r_tick <= r_tick - 1'b1;
        end else if (r_scr) begin
            o_dc <= 1'b1;
            r_sh <= w_byte; o_sdin <= w_byte[7];
            r_bit <= 4'd8; r_div <= '0;
            r_d <= r_d + 9'd1;
            if (r_d == 9'd511) begin r_scr <= 1'b0; r_i <= 5'(LOOP); end
        end else begin
            case (w_seq[9:8])
                2'd0: begin
                    o_dc <= 1'b0; r_sh <= w_seq[7:0]; o_sdin <= w_seq[7];
                    r_bit <= 4'd8; r_div <= '0; r_i <= r_i + 5'd1;
                end
                2'd1: begin r_wait <= 1'b1; r_ms <= w_seq[6:0]; r_tick <= '0; r_i <= r_i + 5'd1; end
                2'd2: begin
                    {o_res_n, o_vbat_n, o_vdd_n} <= w_seq[2:0]; r_i <= r_i + 5'd1;
                end
                2'd3: begin r_scr <= 1'b1; r_d <= '0; end
            endcase
        end
    end

endmodule
`default_nettype wire
