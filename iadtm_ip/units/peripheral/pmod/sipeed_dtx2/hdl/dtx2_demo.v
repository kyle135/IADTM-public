// Author: Kyle D. Gilsdorf
// dtx2_demo.v - Basys 2 (Spartan-3E) + Sipeed PMOD-DTx2 (two-digit 7-segment display)
//
// The PMOD-DTx2 has two common-anode digits that share segment lines A..G, plus
// one SEL line that picks which digit is lit. The FPGA alternates between the two
// digits every 2 ms (250 times a second each), so both look steadily lit.
// Segments light when driven low. The header has no decimal-point line.
//
// BTN0      next mode:  HE  hex value of SW7..SW4 (left) and SW3..SW0 (right)
//                       dC  decimal count 00..99, 4 steps a second
//                       SG  segment walk: A, B, C, D, E, F, G one at a time on
//                           both digits (wiring check)
//                       AL  every segment on ("88")
// BTN1 held: left digit only (SEL held at the left level, no multiplexing)
// BTN2 held: right digit only    - wiring checks for the SEL line
// Basys 2 7-segment: mode on the left two digits, and on the right two digits a
// copy of what the module should be showing.
// LEDs mirror the switches.

module dtx2_demo #(
    parameter SEL_LEFT  = 1'b1,          // SEL level that lights the left digit
    parameter STEP_CLKS = 12_500_000     // 4 steps/s at 50 MHz
)(
    input  wire       mclk,              // 50 MHz
    input  wire       btn0,              // press: next mode
    input  wire       btn1,              // hold: left digit only
    input  wire       btn2,              // hold: right digit only
    input  wire [7:0] sw,
    // Sipeed PMOD-DTx2
    output reg  [6:0] dt_seg = 7'h7F,    // {g,f,e,d,c,b,a}, active low
    output reg        dt_sel = 1'b0,
    // board outputs
    output reg  [7:0] led = 8'h00,
    output reg  [6:0] seg = 7'h7F,       // {g,f,e,d,c,b,a}, active low
    output wire       dp,
    output reg  [3:0] an  = 4'hF
);
    assign dp = 1'b1;

    // ---------------- Input sync ----------------
    reg [1:0] b0s = 2'b00, b1s = 2'b00, b2s = 2'b00;
    reg [7:0] sw1 = 8'h00, sw2 = 8'h00;
    always @(posedge mclk) begin
        b0s <= {b0s[0], btn0};
        b1s <= {b1s[0], btn1};
        b2s <= {b2s[0], btn2};
        sw1 <= sw;
        sw2 <= sw1;
    end

    // ---------------- BTN0: sampled every 10 ms (debounce), rising edge = next mode ----------------
    reg [18:0] dtick = 19'd0;
    reg        b_q   = 1'b0;
    reg [1:0]  mode  = 2'd0;
    always @(posedge mclk) begin
        if (dtick == 19'd499_999) begin
            dtick <= 19'd0;
            b_q   <= b0s[1];
            if (b0s[1] && !b_q) mode <= mode + 1'b1;
        end else
            dtick <= dtick + 1'b1;
    end

    // ---------------- Animation: decimal counter and segment walk ----------------
    reg [23:0] stick = 24'd0;
    reg [3:0]  ones  = 4'd0, tens = 4'd0;
    reg [2:0]  walk  = 3'd0;             // segment 0..6 = A..G
    always @(posedge mclk) begin
        if (stick == STEP_CLKS - 1) begin
            stick <= 24'd0;
            walk  <= (walk == 3'd6) ? 3'd0 : walk + 1'b1;
            if (ones == 4'd9) begin
                ones <= 4'd0;
                tens <= (tens == 4'd9) ? 4'd0 : tens + 1'b1;
            end else
                ones <= ones + 1'b1;
        end else
            stick <= stick + 1'b1;
    end

    // ---------------- Glyphs ----------------
    function [6:0] hex7;                 // {g,f,e,d,c,b,a}, active low
        input [3:0] d;
        begin
            case (d)
            4'h0: hex7 = 7'h40;  4'h1: hex7 = 7'h79;  4'h2: hex7 = 7'h24;  4'h3: hex7 = 7'h30;
            4'h4: hex7 = 7'h19;  4'h5: hex7 = 7'h12;  4'h6: hex7 = 7'h02;  4'h7: hex7 = 7'h78;
            4'h8: hex7 = 7'h00;  4'h9: hex7 = 7'h10;  4'hA: hex7 = 7'h08;  4'hB: hex7 = 7'h03;
            4'hC: hex7 = 7'h46;  4'hD: hex7 = 7'h21;  4'hE: hex7 = 7'h06;  default: hex7 = 7'h0E;
            endcase
        end
    endfunction

    // Decoded outside the case below: slang turns a function call in one branch of an
    // always block into a latch on the function's argument.
    wire [6:0] sw_glyph_l  = hex7(sw2[7:4]);
    wire [6:0] sw_glyph_r  = hex7(sw2[3:0]);
    wire [6:0] cnt_glyph_l = hex7(tens);
    wire [6:0] cnt_glyph_r = hex7(ones);

    reg [6:0] glyph_l, glyph_r;          // what the module's left and right digits show
    always @(*) begin
        case (mode)
            2'd0:    begin glyph_l = sw_glyph_l;    glyph_r = sw_glyph_r;    end
            2'd1:    begin glyph_l = cnt_glyph_l;   glyph_r = cnt_glyph_r;   end
            2'd2:    begin glyph_l = ~(7'd1 << walk); glyph_r = ~(7'd1 << walk); end
            default: begin glyph_l = 7'h00;          glyph_r = 7'h00;          end
        endcase
    end

    // ---------------- Module multiplexing: 2 ms per digit, 10 us blank at each switch ----------------
    reg [16:0] mtick = 17'd0;
    reg        left  = 1'b0;             // 1 = left digit lit
    always @(posedge mclk) begin
        if (mtick == 17'd99_999) begin
            mtick <= 17'd0;
            left  <= ~left;
        end else
            mtick <= mtick + 1'b1;
        if (b1s[1]) begin                // BTN1: left digit only
            dt_sel <= SEL_LEFT;
            dt_seg <= glyph_l;
        end else if (b2s[1]) begin       // BTN2: right digit only
            dt_sel <= ~SEL_LEFT;
            dt_seg <= glyph_r;
        end else begin
            dt_sel <= left ? SEL_LEFT : ~SEL_LEFT;
            dt_seg <= (mtick < 17'd500) ? 7'h7F : (left ? glyph_l : glyph_r);
        end
    end

    // ---------------- LEDs ----------------
    always @(posedge mclk) led <= sw2;

    // ---------------- Basys 2 7-segment: mode tag + copy of the module ----------------
    localparam [6:0] L_H = 7'h09, L_E = 7'h06, L_d = 7'h21, L_C = 7'h46,
                     L_S = 7'h12, L_G = 7'h42, L_A = 7'h08, L_L = 7'h47;

    // A continuous assignment, not always @(*): mode only gets its initial value at
    // time 0, which is no event, so Questa did not run an always @(*) here until the
    // first press and the board's tag digits stayed X. Same logic in hardware.
    wire [13:0] tag = (mode == 2'd0) ? {L_H, L_E} :
                      (mode == 2'd1) ? {L_d, L_C} :
                      (mode == 2'd2) ? {L_S, L_G} :
                                       {L_A, L_L};

    reg [17:0] refresh = 18'd0;
    always @(posedge mclk) refresh <= refresh + 1'b1;
    wire [1:0] digit = refresh[17:16];

    always @(posedge mclk) begin
        an <= ~(4'b0001 << digit);
        case (digit)
            2'd3:    seg <= tag[13:7];        // leftmost
            2'd2:    seg <= tag[6:0];
            2'd1:    seg <= glyph_l;
            default: seg <= glyph_r;          // rightmost
        endcase
    end
endmodule
