// Author: Kyle D. Gilsdorf
// oledrgb_demo.v - Basys 2 (Spartan-3E) + Digilent Pmod OLEDrgb (96x64 RGB OLED, SSD1331)
//
// Powers the module up in the order Digilent's PmodOLEDrgb driver uses, then
// streams full 96 x 64 frames of 16-bit colour (RGB565) over SPI: about
// 49 frames/s with a 5 MHz SCK. Pixels are computed on the fly from the pixel
// position, so no frame buffer is needed.
//
// SW1..SW0  pattern: 00 colour bars over a grey ramp   01 colour gradient
//                    10 scrolling checkerboard         11 bouncing square
// SW2       freeze the animation
// SW6..SW3  dim the display: all down = full brightness (master current 16/16),
//           each step up takes away 1/16, all up = 1/16
// SW7       slow SCK (1.25 MHz instead of 5 MHz), for long jumper wires
// BTN0      hold: power the display down (display off, VCC off, 400 ms, Pmod off)
//           release: power it up and initialise it again
//
// 7-segment: pattern number and frames per second ("0 49") while streaming,
//            "OFF" while powered down, "----" during the power sequences.
// LD0 PMODEN, LD1 RES released, LD2 VCCEN, LD3 streaming, LD7..LD4 frame count.
//
// The Pmod OLEDrgb is a 12-pin Pmod and the Basys 2 has 6-pin headers, so the
// top row (pins 1-4: CS, MOSI, NC, SCK) goes to JA and the bottom row
// (pins 7-10: D/C, RES, VCCEN, PMODEN) goes to JB.

module oledrgb_demo #(
    parameter CLK_HZ = 50_000_000
)(
    input  wire       mclk,          // 50 MHz
    input  wire [7:0] sw,
    input  wire       btn0,          // hold: power the display down
    // Pmod OLEDrgb top row (JA)
    output reg        oled_cs_n   = 1'b1,
    output reg        oled_mosi   = 1'b0,
    output reg        oled_sck    = 1'b0,
    // Pmod OLEDrgb bottom row (JB)
    output reg        oled_dc     = 1'b0,   // 0 = command byte, 1 = pixel data
    output reg        oled_res_n  = 1'b1,
    output reg        oled_vccen  = 1'b0,   // panel supply (about 13 V, made on the module)
    output reg        oled_pmoden = 1'b0,   // module's 3.3 V logic supply
    // board outputs
    output reg  [7:0] led = 8'h00,
    output reg  [6:0] seg = 7'h7F,          // {g,f,e,d,c,b,a}, active low
    output wire       dp,
    output reg  [3:0] an  = 4'hF
);
    assign dp = 1'b1;

    localparam integer MS = CLK_HZ / 1000;
    // Sequencer delays, in clocks minus one
    localparam [24:0] T_1MS   = MS - 1,      T_2MS   = 2*MS - 1,   T_5MS   = 5*MS - 1,
                      T_20MS  = 20*MS - 1,   T_25MS  = 25*MS - 1,  T_100MS = 100*MS - 1,
                      T_400MS = 400*MS - 1,  T_GAP   = 25'd49;     // 1 us

    // ---------------- Input sync ----------------
    reg [1:0] b0s = 2'b00;
    reg [7:0] sw1 = 8'h00, sw2 = 8'h00;
    always @(posedge mclk) begin
        b0s <= {b0s[0], btn0};
        sw1 <= sw;
        sw2 <= sw1;
    end
    wire off_req = b0s[1];

    // ---------------- SPI byte writer (mode 0, MSB first) ----------------
    // SCK idles low. MOSI changes while SCK is low and the SSD1331 samples it on
    // the rising edge. D/C is held for the whole byte (the SSD1331 reads it with
    // the eighth bit). Half period: 5 clocks (5 MHz) or 20 clocks (1.25 MHz).
    reg       load    = 1'b0;            // from the sequencer: send tx_byte
    reg [7:0] tx_byte = 8'h00;
    reg       tx_dc   = 1'b0;
    reg       busy    = 1'b0;
    reg [7:0] sh      = 8'h00;
    reg [3:0] nbits   = 4'd0;
    reg       hi_half = 1'b0;
    reg [4:0] div     = 5'd0;
    wire [4:0] half   = sw2[7] ? 5'd19 : 5'd4;

    always @(posedge mclk) begin
        if (load) begin
            busy      <= 1'b1;
            oled_mosi <= tx_byte[7];
            sh        <= {tx_byte[6:0], 1'b0};
            oled_dc   <= tx_dc;
            oled_sck  <= 1'b0;
            hi_half   <= 1'b0;
            nbits     <= 4'd8;
            div       <= half;
        end else if (busy) begin
            if (div != 5'd0)
                div <= div - 1'b1;
            else begin
                div <= half;
                if (!hi_half) begin
                    oled_sck <= 1'b1;                // rising edge: display samples MOSI
                    hi_half  <= 1'b1;
                end else begin
                    oled_sck <= 1'b0;
                    hi_half  <= 1'b0;
                    if (nbits == 4'd1)
                        busy <= 1'b0;                // byte done, SCK left low
                    else begin
                        nbits     <= nbits - 1'b1;
                        oled_mosi <= sh[7];
                        sh        <= {sh[6:0], 1'b0};
                    end
                end
            end
        end
    end

    wire tx_free = !busy && !load;

    // ---------------- Command bytes (all sent with D/C low) ----------------
    // 0..38  unlock and the Univision init list from Digilent's OLEDrgb_DevInit
    // 39..43 clear the whole window
    // 44     display on
    // 45..50 drawing window = columns 0..95, rows 0..63
    // 51..52 master current = 15 - SW6..SW3 (sent before every frame; entry 52 is
    //        replaced by the switch value, see brightness below)
    // 53     display off
    localparam [5:0] R_INIT = 6'd0, R_ON = 6'd44, R_WIN = 6'd45, R_LVL = 6'd52,
                     R_OFF = 6'd53, R_END = 6'd54;

    // Brightness: the SSD1331 master current runs from 1/16 (0) to 16/16 (15).
    // Digilent's init list sets 7/16 (entry 31); the frame loop overrides it.
    wire [3:0] level = 4'hF - sw2[6:3];

    function [7:0] rom;
        input [5:0] i;
        begin
            case (i)
            6'd0:  rom = 8'hFD;  6'd1:  rom = 8'h12;   // command unlock
            6'd2:  rom = 8'hAE;                        // display off
            6'd3:  rom = 8'hA0;  6'd4:  rom = 8'h72;   // remap: 65k colour, RGB, COM split/remap
            6'd5:  rom = 8'hA1;  6'd6:  rom = 8'h00;   // display start line 0
            6'd7:  rom = 8'hA2;  6'd8:  rom = 8'h00;   // display offset 0
            6'd9:  rom = 8'hA4;                        // normal display
            6'd10: rom = 8'hA8;  6'd11: rom = 8'h3F;   // multiplex ratio: 64
            6'd12: rom = 8'hAD;  6'd13: rom = 8'h8E;   // master config: external VCC
            6'd14: rom = 8'hB0;  6'd15: rom = 8'h0B;   // power saving off
            6'd16: rom = 8'hB1;  6'd17: rom = 8'h31;   // phase 1/2 lengths
            6'd18: rom = 8'hB3;  6'd19: rom = 8'hF0;   // display clock divide / oscillator
            6'd20: rom = 8'h8A;  6'd21: rom = 8'h64;   // second pre-charge speed A
            6'd22: rom = 8'h8B;  6'd23: rom = 8'h78;   // second pre-charge speed B
            6'd24: rom = 8'h8C;  6'd25: rom = 8'h64;   // second pre-charge speed C
            6'd26: rom = 8'hBB;  6'd27: rom = 8'h3A;   // pre-charge voltage
            6'd28: rom = 8'hBE;  6'd29: rom = 8'h3E;   // VCOMH deselect level
            6'd30: rom = 8'h87;  6'd31: rom = 8'h06;   // master current
            6'd32: rom = 8'h81;  6'd33: rom = 8'h91;   // contrast A
            6'd34: rom = 8'h82;  6'd35: rom = 8'h50;   // contrast B
            6'd36: rom = 8'h83;  6'd37: rom = 8'h7D;   // contrast C
            6'd38: rom = 8'h2E;                        // scrolling off
            6'd39: rom = 8'h25;  6'd40: rom = 8'h00;   // clear window (0,0)..(95,63)
            6'd41: rom = 8'h00;  6'd42: rom = 8'h5F;
            6'd43: rom = 8'h3F;
            6'd44: rom = 8'hAF;                        // display on
            6'd45: rom = 8'h15;  6'd46: rom = 8'h00;   // columns 0..95
            6'd47: rom = 8'h5F;
            6'd48: rom = 8'h75;  6'd49: rom = 8'h00;   // rows 0..63
            6'd50: rom = 8'h3F;
            6'd51: rom = 8'h87;  6'd52: rom = 8'h0F;   // master current (52 replaced by level)
            default: rom = 8'hAE;                      // 53: display off
            endcase
        end
    endfunction

    // ---------------- Sequencer ----------------
    localparam [3:0] S_OFF     = 4'd0,  S_PMODEN = 4'd1,  S_RESET  = 4'd2,  S_RESWAIT = 4'd3,
                     S_INIT    = 4'd4,  S_CLRWAIT = 4'd5, S_VCCON  = 4'd6,  S_DISPON  = 4'd7,
                     S_ONWAIT  = 4'd8,  S_GAP    = 4'd9,  S_WINDOW = 4'd10, S_PIXELS  = 4'd11,
                     S_PWROFF  = 4'd12, S_VCCOFF = 4'd13;

    reg [3:0]  state      = S_OFF;
    reg [24:0] timer      = T_20MS;
    reg [5:0]  idx        = 6'd0;
    reg [5:0]  idx_end    = 6'd0;
    reg [6:0]  x          = 7'd0;        // 0..95
    reg [5:0]  y          = 6'd0;        // 0..63
    reg [3:0]  bx         = 4'd0;        // 0..11 within a colour bar
    reg [2:0]  bar        = 3'd0;        // colour bar 0..7
    reg [1:0]  rx         = 2'd0;        // 0..2 within a ramp step
    reg [4:0]  ramp       = 5'd0;        // 0..31 across the screen
    reg        lo_next    = 1'b0;        // next data byte is a pixel's low byte
    reg [7:0]  lo_byte    = 8'h00;
    reg        frame_done = 1'b0;
    reg        frame_tick = 1'b0;
    reg [15:0] pix;

    wire tdone = (timer == 25'd0);

    always @(posedge mclk) begin
        load       <= 1'b0;
        frame_tick <= 1'b0;
        if (!tdone) timer <= timer - 1'b1;

        case (state)
        S_OFF: begin                                 // unpowered; stays here while BTN0 is held
            if (off_req)
                timer <= T_20MS;
            else if (tdone) begin
                oled_res_n  <= 1'b1;
                oled_pmoden <= 1'b1;
                timer       <= T_20MS;
                state       <= S_PMODEN;
            end
        end
        S_PMODEN: if (tdone) begin                   // 3.3 V logic supply settles: 20 ms
            oled_res_n <= 1'b0;
            timer      <= T_1MS;
            state      <= S_RESET;
        end
        S_RESET: if (tdone) begin                    // reset held low: 1 ms
            oled_res_n <= 1'b1;
            timer      <= T_2MS;
            state      <= S_RESWAIT;
        end
        S_RESWAIT: if (tdone) begin                  // after reset: 2 ms
            idx     <= R_INIT;
            idx_end <= R_ON;
            state   <= S_INIT;
        end
        S_INIT, S_DISPON, S_WINDOW, S_PWROFF: if (tx_free) begin
            if (idx != idx_end) begin
                tx_byte <= (idx == R_LVL) ? {4'h0, level} : rom(idx);
                tx_dc   <= 1'b0;
                load    <= 1'b1;
                idx     <= idx + 1'b1;
            end else case (state)
                S_INIT:   begin timer <= T_5MS;   state <= S_CLRWAIT; end
                S_DISPON: begin timer <= T_100MS; state <= S_ONWAIT;  end
                S_WINDOW: begin
                    x <= 7'd0; y <= 6'd0; bx <= 4'd0; bar <= 3'd0; rx <= 2'd0; ramp <= 5'd0;
                    lo_next <= 1'b0;
                    state   <= S_PIXELS;
                end
                default:  begin                      // S_PWROFF: display is off, drop VCC
                    oled_vccen <= 1'b0;
                    timer      <= T_400MS;
                    state      <= S_VCCOFF;
                end
            endcase
        end
        S_CLRWAIT: if (tdone) begin                  // let the clear finish: 5 ms
            oled_vccen <= 1'b1;
            timer      <= T_25MS;
            state      <= S_VCCON;
        end
        S_VCCON: if (tdone) begin                    // panel supply settles: 25 ms
            idx     <= R_ON;
            idx_end <= R_WIN;
            state   <= S_DISPON;
        end
        S_ONWAIT: if (tdone) begin                   // after display on: 100 ms
            timer <= T_GAP;
            state <= S_GAP;
        end
        S_GAP: if (tdone) begin                      // CS high for 1 us between frames
            if (off_req) begin
                idx <= R_OFF; idx_end <= R_END; state <= S_PWROFF;
            end else begin
                idx <= R_WIN; idx_end <= R_OFF; state <= S_WINDOW;
            end
        end
        S_PIXELS: if (tx_free) begin                 // 6144 pixels, high byte first
            if (frame_done) begin
                frame_done <= 1'b0;
                frame_tick <= 1'b1;
                timer      <= T_GAP;
                state      <= S_GAP;
            end else if (!lo_next) begin
                tx_byte <= pix[15:8];
                lo_byte <= pix[7:0];
                tx_dc   <= 1'b1;
                load    <= 1'b1;
                lo_next <= 1'b1;
            end else begin
                tx_byte <= lo_byte;
                tx_dc   <= 1'b1;
                load    <= 1'b1;
                lo_next <= 1'b0;
                if (x == 7'd95) begin
                    x <= 7'd0; bx <= 4'd0; bar <= 3'd0; rx <= 2'd0; ramp <= 5'd0;
                    if (y == 6'd63) begin
                        y          <= 6'd0;
                        frame_done <= 1'b1;
                    end else
                        y <= y + 1'b1;
                end else begin
                    x <= x + 1'b1;
                    if (bx == 4'd11) begin bx <= 4'd0; bar <= bar + 1'b1; end
                    else bx <= bx + 1'b1;
                    if (rx == 2'd2) begin rx <= 2'd0; ramp <= ramp + 1'b1; end
                    else rx <= rx + 1'b1;
                end
            end
        end
        S_VCCOFF: if (tdone) begin                   // after VCC off: 400 ms, then logic off
            oled_pmoden <= 1'b0;
            timer       <= T_20MS;
            state       <= S_OFF;
        end
        default: state <= S_OFF;
        endcase
    end

    wire sending   = (state == S_INIT) || (state == S_DISPON) || (state == S_WINDOW) ||
                     (state == S_PIXELS) || (state == S_PWROFF);
    wire streaming = (state == S_GAP) || (state == S_WINDOW) || (state == S_PIXELS);

    always @(posedge mclk) oled_cs_n <= !(sending || load || busy);

    // ---------------- Animation (updated between frames) ----------------
    reg [1:0] pat    = 2'd0;
    reg [8:0] anim   = 9'd0;
    reg [7:0] frames = 8'd0;
    reg [6:0] box_x  = 7'd10;            // 0..84
    reg [5:0] box_y  = 6'd20;            // 0..52
    reg       dx     = 1'b1, dy = 1'b1;
    reg [2:0] hue    = 3'd4;             // {R,G,B}, never black

    always @(posedge mclk) begin
        if (frame_tick) begin
            pat    <= sw2[1:0];
            frames <= frames + 1'b1;
            if (!sw2[2]) begin
                anim <= anim + 1'b1;
                if (dx) begin
                    if (box_x == 7'd84) dx <= 1'b0; else box_x <= box_x + 1'b1;
                end else begin
                    if (box_x == 7'd0)  dx <= 1'b1; else box_x <= box_x - 1'b1;
                end
                if (dy) begin
                    if (box_y == 6'd52) dy <= 1'b0; else box_y <= box_y + 1'b1;
                end else begin
                    if (box_y == 6'd0)  dy <= 1'b1; else box_y <= box_y - 1'b1;
                end
                if ((dx && box_x == 7'd84) || (!dx && box_x == 7'd0) ||
                    (dy && box_y == 6'd52) || (!dy && box_y == 6'd0))
                    hue <= (hue == 3'd7) ? 3'd1 : hue + 1'b1;
            end
        end
    end

    // ---------------- Pixel colour: RGB565 = R[15:11] G[10:5] B[4:0] ----------------
    wire [4:0] tri5   = anim[5] ? ~anim[4:0] : anim[4:0];   // 0..31..0 every 64 frames
    wire [6:0] cx     = x - anim[6:0];
    wire [5:0] cy     = y - anim[5:0];
    wire [6:0] y7     = {1'b0, y};
    wire [6:0] by7    = {1'b0, box_y};
    wire       in_box = (x >= box_x) && (x < box_x + 7'd12) && (y7 >= by7) && (y7 < by7 + 7'd12);

    always @(*) begin
        case (pat)
        2'd0:    if (y[5:4] == 2'b11)
                     pix = {ramp, ramp, ramp[4], ramp};               // grey ramp, bottom 16 rows
                 else                                                 // white yellow cyan green
                     pix = {{5{~bar[1]}}, {6{~bar[2]}}, {5{~bar[0]}}}; // magenta red blue black
        2'd1:    pix = {ramp, y, tri5};                               // R across, G down, B pulses
        2'd2:    pix = (cx[3] ^ cy[3]) ? 16'hFFFF : 16'h0010;         // white / dark blue
        default: pix = in_box ? {{5{hue[2]}}, {6{hue[1]}}, {5{hue[0]}}} : 16'h0000;
        endcase
    end

    // ---------------- Frames per second (BCD) ----------------
    reg [25:0] sec      = 26'd0;
    reg [3:0]  f_ones   = 4'd0, f_tens   = 4'd0;
    reg [3:0]  fps_ones = 4'd0, fps_tens = 4'd0;

    always @(posedge mclk) begin
        if (sec == CLK_HZ - 1) begin
            sec      <= 26'd0;
            fps_ones <= f_ones;
            fps_tens <= f_tens;
            f_ones   <= {3'd0, frame_tick};
            f_tens   <= 4'd0;
        end else begin
            sec <= sec + 1'b1;
            if (frame_tick) begin
                if (f_ones == 4'd9) begin f_ones <= 4'd0; f_tens <= f_tens + 1'b1; end
                else f_ones <= f_ones + 1'b1;
            end
        end
    end

    // ---------------- LEDs ----------------
    always @(posedge mclk)
        led <= {frames[7:4], streaming, oled_vccen, oled_res_n & oled_pmoden, oled_pmoden};

    // ---------------- 7-segment ----------------
    localparam [6:0] L_O = 7'h40, L_F = 7'h0E, L_DASH = 7'h3F, L_BLANK = 7'h7F;

    function [6:0] hex7;
        input [3:0] d;
        begin
            case (d)
            4'd0: hex7 = 7'h40;  4'd1: hex7 = 7'h79;  4'd2: hex7 = 7'h24;  4'd3: hex7 = 7'h30;
            4'd4: hex7 = 7'h19;  4'd5: hex7 = 7'h12;  4'd6: hex7 = 7'h02;  4'd7: hex7 = 7'h78;
            4'd8: hex7 = 7'h00;  4'd9: hex7 = 7'h10;  default: hex7 = L_DASH;
            endcase
        end
    endfunction

    reg [27:0] word;                                 // 4 glyphs, leftmost first
    always @(*) begin
        if (streaming)
            word = {hex7({2'b00, pat}), L_BLANK,
                    (fps_tens == 4'd0) ? L_BLANK : hex7(fps_tens), hex7(fps_ones)};
        else if (state == S_OFF)
            word = {L_O, L_F, L_F, L_BLANK};
        else
            word = {L_DASH, L_DASH, L_DASH, L_DASH};
    end

    reg [17:0] refresh = 18'd0;
    always @(posedge mclk) refresh <= refresh + 1'b1;
    wire [1:0] digit = refresh[17:16];

    always @(posedge mclk) begin
        an <= ~(4'b0001 << digit);
        case (digit)
            2'd3:    seg <= word[27:21];             // leftmost
            2'd2:    seg <= word[20:14];
            2'd1:    seg <= word[13:7];
            default: seg <= word[6:0];               // rightmost
        endcase
    end
endmodule
