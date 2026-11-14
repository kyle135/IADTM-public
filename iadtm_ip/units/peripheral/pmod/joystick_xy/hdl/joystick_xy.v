// joystick_xy.v - Basys 2 (Spartan-3E) + KY-023 joystick + Digilent Pmod AD1
//
// The KY-023 is two potentiometers (X, Y) and a push switch. The Basys 2 has
// no ADC, so a Pmod AD1 (2x AD7476A, 12-bit, SPI-style) digitizes VRx and VRy.
//
// Outputs:
//   7-segment: left two digits = X (hex, 00..FF), right two digits = Y
//              all decimal points light while the joystick button is pressed
//   LD7 = X low   LD6 = X high   LD5 = Y low   LD4 = Y high   (stick pushed)
//   LD0 = joystick button pressed
//
// ADC: SCLK = 1 MHz, ~50 k samples/s per channel.

module joystick_xy (
    input  wire       mclk,          // 50 MHz
    // Pmod AD1 on JC
    output reg        ad_cs   = 1'b1,
    input  wire       ad_d0,         // channel A1 = VRx
    input  wire       ad_d1,         // channel A2 = VRy
    output reg        ad_sclk = 1'b1,
    // joystick switch on JD1 (active low, FPGA pull-up)
    input  wire       joy_sw,
    // board outputs
    output reg  [7:0] led = 8'h00,
    output reg  [6:0] seg = 7'h7F,   // {g,f,e,d,c,b,a}, active low
    output reg        dp  = 1'b1,    // active low
    output reg  [3:0] an  = 4'hF     // active low
);
    // ---------------- Pmod AD1 reader ----------------
    // AD7476A: CS falling starts a conversion and puts out the first of four
    // leading zeros; each SCLK falling edge then puts out the next bit, so
    // 16 SCLK cycles give 0000 + D11..D0. We sample just before each falling
    // edge, when the bit has been stable for a full half-period.
    reg [4:0]  half = 5'd0;                    // 25 clocks = 0.5 us
    wire       tick = (half == 5'd24);
    always @(posedge mclk) half <= tick ? 5'd0 : half + 1'b1;

    reg [5:0]  step = 6'd0;                    // 0..39
    reg [15:0] sh0  = 16'd0, sh1 = 16'd0;
    reg [11:0] x    = 12'h800, y = 12'h800;

    always @(posedge mclk) if (tick) begin
        if (step == 6'd0) begin                // start conversion
            ad_cs   <= 1'b0;
            ad_sclk <= 1'b1;
            step    <= 6'd1;
        end else if (step <= 6'd32) begin      // 16 SCLK cycles
            if (ad_sclk) begin                 // about to fall: sample
                sh0 <= {sh0[14:0], ad_d0};
                sh1 <= {sh1[14:0], ad_d1};
            end
            ad_sclk <= ~ad_sclk;
            step    <= step + 1'b1;
        end else if (step == 6'd33) begin      // end of frame
            ad_cs <= 1'b1;
            x     <= sh0[11:0];
            y     <= sh1[11:0];
            step  <= 6'd34;
        end else                               // quiet time, CS high
            step <= (step == 6'd39) ? 6'd0 : step + 1'b1;
    end

    // ---------------- Joystick button ----------------
    reg [1:0] sw_sync = 2'b11;
    always @(posedge mclk) sw_sync <= {sw_sync[0], joy_sw};
    wire pressed = ~sw_sync[1];

    // ---------------- Direction LEDs ----------------
    localparam [11:0] LO = 12'h400, HI = 12'hC00;   // 25% / 75% thresholds
    always @(posedge mclk)
        led <= {x < LO, x > HI, y < LO, y > HI, 3'b000, pressed};

    // ---------------- 7-segment display ----------------
    // Digits (left to right): X[11:8] X[7:4] Y[11:8] Y[7:4]
    reg [17:0] refresh = 18'd0;                // ~1.3 ms per digit
    always @(posedge mclk) refresh <= refresh + 1'b1;
    wire [1:0] digit = refresh[17:16];

    reg [3:0] nib;
    always @(*) begin
        case (digit)
            2'd3: nib = x[11:8];               // AN3 (leftmost)
            2'd2: nib = x[7:4];
            2'd1: nib = y[11:8];
            default: nib = y[7:4];             // AN0 (rightmost)
        endcase
    end

    function [6:0] hex7;                       // {g,f,e,d,c,b,a}, active low
        input [3:0] h;
        case (h)
            4'h0: hex7 = 7'h40;  4'h1: hex7 = 7'h79;
            4'h2: hex7 = 7'h24;  4'h3: hex7 = 7'h30;
            4'h4: hex7 = 7'h19;  4'h5: hex7 = 7'h12;
            4'h6: hex7 = 7'h02;  4'h7: hex7 = 7'h78;
            4'h8: hex7 = 7'h00;  4'h9: hex7 = 7'h10;
            4'hA: hex7 = 7'h08;  4'hB: hex7 = 7'h03;
            4'hC: hex7 = 7'h46;  4'hD: hex7 = 7'h21;
            4'hE: hex7 = 7'h06;  default: hex7 = 7'h0E;
        endcase
    endfunction

    always @(posedge mclk) begin
        an  <= ~(4'b0001 << digit);
        seg <= hex7(nib);
        dp  <= ~pressed;
    end
endmodule
