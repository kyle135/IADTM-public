// Author: Kyle D. Gilsdorf
// led8_demo.v - Basys 2 (Spartan-3E) + an 8-LED Pmod (iCESugar PMOD-LED, Sipeed PMOD_LEDx8)
//
// Lights the module's eight LEDs in four patterns, and mirrors them on the
// Basys 2's own LD0..LD7, so module LED k and board LDk should always match.
//
// BTN0      next mode:  ChAS  one LED sweeping LED0 -> LED7 -> LED0 (wiring check)
//                       Cnt   8-bit binary counter
//                       HAnd  LED k follows switch SWk
//                       ALL   every LED on
// 7-segment the mode name
//
// Both modules light an LED when its pin is driven low, so ACTIVE_LOW = 1.
// The animation steps 8 times a second.

module led8_demo #(
    parameter ACTIVE_LOW = 1,
    parameter STEP_CLKS  = 6_250_000     // 8 steps/s at 50 MHz
)(
    input  wire       mclk,              // 50 MHz
    input  wire       btn0,              // press: next mode
    input  wire [7:0] sw,
    output reg  [7:0] pmod_led = ACTIVE_LOW ? 8'hFF : 8'h00,   // module LED0..LED7 (all off)
    output reg  [7:0] led      = 8'h00,               // board LD0..LD7, active high
    output reg  [6:0] seg      = 7'h7F,               // {g,f,e,d,c,b,a}, active low
    output wire       dp,
    output reg  [3:0] an       = 4'hF
);
    assign dp = 1'b1;

    // ---------------- Input sync ----------------
    reg [1:0] b0s = 2'b00;
    reg [7:0] sw1 = 8'h00, sw2 = 8'h00;
    always @(posedge mclk) begin
        b0s <= {b0s[0], btn0};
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

    // ---------------- Animation ----------------
    reg [22:0] stick = 23'd0;
    reg [7:0]  count = 8'd0;
    reg [2:0]  pos   = 3'd0;              // chaser position 0..7
    reg        up    = 1'b1;              // chaser direction
    always @(posedge mclk) begin
        if (stick == STEP_CLKS - 1) begin
            stick <= 23'd0;
            count <= count + 1'b1;
            if (up) begin
                if (pos == 3'd7) begin up <= 1'b0; pos <= 3'd6; end
                else pos <= pos + 1'b1;
            end else begin
                if (pos == 3'd0) begin up <= 1'b1; pos <= 3'd1; end
                else pos <= pos - 1'b1;
            end
        end else
            stick <= stick + 1'b1;
    end

    reg [7:0] pattern;                    // 1 = LED lit
    always @(*) begin
        case (mode)
            2'd0:    pattern = 8'b0000_0001 << pos;
            2'd1:    pattern = count;
            2'd2:    pattern = sw2;
            default: pattern = 8'hFF;
        endcase
    end

    always @(posedge mclk) begin
        pmod_led <= ACTIVE_LOW ? ~pattern : pattern;
        led      <= pattern;
    end

    // ---------------- 7-segment: mode name ----------------
    localparam [6:0] L_C = 7'h46, L_h = 7'h0B, L_A = 7'h08, L_S = 7'h12,
                     L_n = 7'h2B, L_t = 7'h07, L_H = 7'h09, L_d = 7'h21,
                     L_L = 7'h47, L__ = 7'h7F;

    // 4 glyphs, leftmost first. A continuous assignment, not always @(*): mode only gets
    // its initial value at time 0, which is no event, so Questa did not run an
    // always @(*) here until the first press and the display stayed X. Same logic.
    wire [27:0] word = (mode == 2'd0) ? {L_C, L_h, L_A, L_S} :
                       (mode == 2'd1) ? {L_C, L_n, L_t, L__} :
                       (mode == 2'd2) ? {L_H, L_A, L_n, L_d} :
                                        {L_A, L_L, L_L, L__};

    reg [17:0] refresh = 18'd0;
    always @(posedge mclk) refresh <= refresh + 1'b1;
    wire [1:0] digit = refresh[17:16];

    always @(posedge mclk) begin
        an <= ~(4'b0001 << digit);
        case (digit)
            2'd3:    seg <= word[27:21];      // leftmost
            2'd2:    seg <= word[20:14];
            2'd1:    seg <= word[13:7];
            default: seg <= word[6:0];        // rightmost
        endcase
    end
endmodule
