// Author: Kyle D. Gilsdorf
// da4_wavegen.v - Basys 2 (Spartan-3E) + Digilent Pmod DA4 (AD5628, 8-channel 12-bit DAC)
//
// Drives all eight DAC outputs (A..H, 0 V..2.5 V) at about 39,000 samples/s each.
//
// SW7..SW6  mode: 00 sine on all eight channels, each 45 degrees behind the last
//                 01 A sine, B triangle, C sawtooth, D square; E..H = A..D upside down
//                 10 DC staircase: A 0.25 V, B 0.50 V ... H 2.00 V (for a multimeter)
//                 11 DC level from SW5..SW0 on every channel: N x 39 mV
// SW5..SW0  frequency N in modes 00 and 01: f = N x 9.54 Hz (N = 63 gives about 600 Hz)
// BTN0      re-initialise the DAC (reset, internal reference on); press it after
//           plugging the module in while the FPGA is already running
// BTN1 held: every channel mid-scale (code 2048, 1.25 V)
// BTN2 held: every channel full-scale (code 4095, about 2.5 V)
//
// 7-segment shows the mode: "SinE", "ShAP", "StEP", "dC" + N in hex, "HALF", "FULL".
// LEDs mirror the switches.
//
// The AD5628 takes 32-bit words, MSB first: [27:24] command, [23:20] channel,
// [19:8] 12-bit code. It samples DIN on the falling edge of SCLK (SPI mode 1,
// as in Digilent's PmodDA4 driver). SCLK = 12.5 MHz; one word every 3.2 us.

module da4_wavegen (
    input  wire       mclk,          // 50 MHz
    input  wire [7:0] sw,
    input  wire       btn0,          // press: re-initialise the DAC
    input  wire       btn1,          // hold: mid-scale
    input  wire       btn2,          // hold: full-scale
    // Pmod DA4 on JC
    output reg        da_sync_n = 1'b1,
    output reg        da_din    = 1'b0,
    output reg        da_sclk   = 1'b0,
    // board outputs
    output reg  [7:0] led = 8'h00,
    output reg  [6:0] seg = 7'h7F,   // {g,f,e,d,c,b,a}, active low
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
    wire reinit = b0s[1];
    wire half   = b1s[1];
    wire full   = b2s[1];
    wire [1:0] mode = sw2[7:6];
    wire [5:0] n    = sw2[5:0];

    // ---------------- Slot timer: 160 clocks = 3.2 us per 32-bit word ----------------
    // c = 1        : look up the sine for this slot's channel
    // c = 4        : pick this slot's 12-bit code
    // c = 8        : SYNC low, load the word
    // c = 12..136  : 32 bits; DIN changes on the SCLK rising edge (c%4 == 0)
    //                and the AD5628 samples it on the falling edge (c%4 == 2)
    // c = 142      : SYNC high, after the 32nd falling edge
    // c = 159      : next channel; after channel H, step the phase
    reg [7:0]  c       = 8'd0;
    reg [2:0]  ch      = 3'd0;           // channel A..H = 0..7
    reg [18:0] startup = 19'd500_000;    // 10 ms before the first word
    reg [1:0]  init    = 2'd3;           // init words left: 3 reset, 2 reference, 1 clear code
    reg        reinit_req = 1'b0;        // BTN0 seen; restart the init words at the next slot end

    always @(posedge mclk) c <= (c == 8'd159) ? 8'd0 : c + 1'b1;

    // ---------------- Phase accumulator (DDS), stepped once per 8-channel round ----------------
    // round = 8 x 3.2 us = 25.6 us (39,062.5 Hz); inc = N << 20  ->  f = N x 9.537 Hz
    reg  [31:0] phase = 32'd0;
    wire [31:0] inc   = {6'd0, n, 20'd0};

    // ---------------- Sample for this slot's channel ----------------
    // Mode 00: channel k is k x 45 degrees (k << 29) behind channel A.
    reg  [7:0]  sine_addr = 8'd0;
    reg  [11:0] sine_q    = 12'h800;
    always @(posedge mclk) sine_q <= sine256(sine_addr);

    wire [31:0] ph_k  = phase - {ch, 29'd0};
    wire [11:0] tri_v = phase[31] ? ~phase[30:19] : phase[30:19];
    wire [11:0] saw_v = phase[31:20];
    wire [11:0] sqr_v = phase[31] ? 12'hFFF : 12'h000;

    reg  [11:0] shape;
    always @(*) begin
        case (ch[1:0])
            2'd0:    shape = sine_q;
            2'd1:    shape = tri_v;
            2'd2:    shape = saw_v;
            default: shape = sqr_v;
        endcase
    end

    reg  [11:0] stair;                   // (k + 1) x 0.25 V = (k + 1) x 409.6 codes
    always @(*) begin
        case (ch)
            3'd0:    stair = 12'd410;
            3'd1:    stair = 12'd819;
            3'd2:    stair = 12'd1229;
            3'd3:    stair = 12'd1638;
            3'd4:    stair = 12'd2048;
            3'd5:    stair = 12'd2458;
            3'd6:    stair = 12'd2867;
            default: stair = 12'd3277;
        endcase
    end

    reg  [11:0] code = 12'h800;
    reg  [31:0] sh   = 32'd0;
    reg         sent = 1'b0;           // a word went out in this slot

    always @(posedge mclk) begin
        if (reinit) reinit_req <= 1'b1;
        if (startup != 19'd0) startup <= startup - 1'b1;

        if (c == 8'd1)
            sine_addr <= (mode == 2'b00) ? ph_k[31:24] : phase[31:24];

        if (c == 8'd4) begin
            if (full)      code <= 12'hFFF;
            else if (half) code <= 12'h800;
            else case (mode)
                2'b00:   code <= sine_q;
                2'b01:   code <= ch[2] ? ~shape : shape;
                2'b10:   code <= stair;
                default: code <= {n, 6'd0};
            endcase
        end

        if (c == 8'd8 && startup == 19'd0) begin
            da_sync_n <= 1'b0;
            sent      <= 1'b1;
            case (init)
                2'd3:    sh <= 32'h0700_0000;                    // reset (power-on reset)
                2'd2:    sh <= 32'h0800_0001;                    // internal reference on
                2'd1:    sh <= 32'h0500_0000;                    // clear code = 0x000
                default: sh <= {8'h03, 1'b0, ch, code, 8'h00};   // write and update channel ch
            endcase
        end else if (c >= 8'd12 && c < 8'd140 && !da_sync_n) begin
            case (c[1:0])
                2'd0: begin da_sclk <= 1'b1; da_din <= sh[31]; sh <= {sh[30:0], 1'b0}; end
                2'd2:       da_sclk <= 1'b0;                     // AD5628 samples DIN here
                default: ;
            endcase
        end else if (c == 8'd142) begin
            da_sync_n <= 1'b1;
        end else if (c == 8'd159) begin
            // A re-init is applied here, at the slot boundary, so the word that was in flight
            // cannot count down the restarted init sequence and skip the reset word.
            sent <= 1'b0;
            if (reinit_req) begin
                reinit_req <= 1'b0;
                init       <= 2'd3;
            end else if (sent) begin
                if (init != 2'd0)
                    init <= init - 1'b1;
                else begin
                    ch <= ch + 1'b1;
                    if (ch == 3'd7) phase <= phase + inc;
                end
            end
        end
    end

    // ---------------- LEDs ----------------
    always @(posedge mclk) led <= sw2;

    // ---------------- 7-segment: mode name ----------------
    localparam [6:0] L_S = 7'h12, L_i = 7'h7B, L_n = 7'h2B, L_E = 7'h06,
                     L_h = 7'h0B, L_A = 7'h08, L_P = 7'h0C, L_t = 7'h07,
                     L_d = 7'h21, L_C = 7'h46, L_H = 7'h09, L_L = 7'h47,
                     L_F = 7'h0E, L_U = 7'h41;

    function [6:0] hex7;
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
    wire [6:0] n_glyph_l = hex7({2'b00, n[5:4]});
    wire [6:0] n_glyph_r = hex7(n[3:0]);

    reg [27:0] word;                         // 4 glyphs, leftmost first
    always @(*) begin
        if (full)      word = {L_F, L_U, L_L, L_L};
        else if (half) word = {L_H, L_A, L_L, L_F};
        else case (mode)
            2'b00:   word = {L_S, L_i, L_n, L_E};
            2'b01:   word = {L_S, L_h, L_A, L_P};
            2'b10:   word = {L_S, L_t, L_E, L_P};
            default: word = {L_d, L_C, n_glyph_l, n_glyph_r};
        endcase
    end

    reg [17:0] refresh = 18'd0;
    always @(posedge mclk) refresh <= refresh + 1'b1;
    wire [1:0] digit = refresh[17:16];

    always @(posedge mclk) begin
        an <= ~(4'b0001 << digit);
        case (digit)
            2'd3:    seg <= word[27:21];         // leftmost
            2'd2:    seg <= word[20:14];
            2'd1:    seg <= word[13:7];
            default: seg <= word[6:0];           // rightmost
        endcase
    end

    // ---------------- 256-point sine table, 12-bit, 0x000..0xFFF ----------------
    function [11:0] sine256;
        input [7:0] i;
        reg   [11:0] s;
        begin
            case (i)
            8'd0: s = 12'h800;  8'd1: s = 12'h832;  8'd2: s = 12'h864;  8'd3: s = 12'h896;
            8'd4: s = 12'h8C8;  8'd5: s = 12'h8FA;  8'd6: s = 12'h92C;  8'd7: s = 12'h95E;
            8'd8: s = 12'h98F;  8'd9: s = 12'h9C0;  8'd10: s = 12'h9F1;  8'd11: s = 12'hA22;
            8'd12: s = 12'hA52;  8'd13: s = 12'hA82;  8'd14: s = 12'hAB1;  8'd15: s = 12'hAE0;
            8'd16: s = 12'hB0F;  8'd17: s = 12'hB3D;  8'd18: s = 12'hB6B;  8'd19: s = 12'hB98;
            8'd20: s = 12'hBC5;  8'd21: s = 12'hBF1;  8'd22: s = 12'hC1C;  8'd23: s = 12'hC47;
            8'd24: s = 12'hC71;  8'd25: s = 12'hC9A;  8'd26: s = 12'hCC3;  8'd27: s = 12'hCEB;
            8'd28: s = 12'hD12;  8'd29: s = 12'hD39;  8'd30: s = 12'hD5F;  8'd31: s = 12'hD83;
            8'd32: s = 12'hDA7;  8'd33: s = 12'hDCA;  8'd34: s = 12'hDED;  8'd35: s = 12'hE0E;
            8'd36: s = 12'hE2E;  8'd37: s = 12'hE4E;  8'd38: s = 12'hE6C;  8'd39: s = 12'hE8A;
            8'd40: s = 12'hEA6;  8'd41: s = 12'hEC1;  8'd42: s = 12'hEDC;  8'd43: s = 12'hEF5;
            8'd44: s = 12'hF0D;  8'd45: s = 12'hF24;  8'd46: s = 12'hF3A;  8'd47: s = 12'hF4F;
            8'd48: s = 12'hF63;  8'd49: s = 12'hF76;  8'd50: s = 12'hF87;  8'd51: s = 12'hF98;
            8'd52: s = 12'hFA7;  8'd53: s = 12'hFB5;  8'd54: s = 12'hFC2;  8'd55: s = 12'hFCD;
            8'd56: s = 12'hFD8;  8'd57: s = 12'hFE1;  8'd58: s = 12'hFE9;  8'd59: s = 12'hFF0;
            8'd60: s = 12'hFF5;  8'd61: s = 12'hFF9;  8'd62: s = 12'hFFD;  8'd63: s = 12'hFFE;
            8'd64: s = 12'hFFF;  8'd65: s = 12'hFFE;  8'd66: s = 12'hFFD;  8'd67: s = 12'hFF9;
            8'd68: s = 12'hFF5;  8'd69: s = 12'hFF0;  8'd70: s = 12'hFE9;  8'd71: s = 12'hFE1;
            8'd72: s = 12'hFD8;  8'd73: s = 12'hFCD;  8'd74: s = 12'hFC2;  8'd75: s = 12'hFB5;
            8'd76: s = 12'hFA7;  8'd77: s = 12'hF98;  8'd78: s = 12'hF87;  8'd79: s = 12'hF76;
            8'd80: s = 12'hF63;  8'd81: s = 12'hF4F;  8'd82: s = 12'hF3A;  8'd83: s = 12'hF24;
            8'd84: s = 12'hF0D;  8'd85: s = 12'hEF5;  8'd86: s = 12'hEDC;  8'd87: s = 12'hEC1;
            8'd88: s = 12'hEA6;  8'd89: s = 12'hE8A;  8'd90: s = 12'hE6C;  8'd91: s = 12'hE4E;
            8'd92: s = 12'hE2E;  8'd93: s = 12'hE0E;  8'd94: s = 12'hDED;  8'd95: s = 12'hDCA;
            8'd96: s = 12'hDA7;  8'd97: s = 12'hD83;  8'd98: s = 12'hD5F;  8'd99: s = 12'hD39;
            8'd100: s = 12'hD12;  8'd101: s = 12'hCEB;  8'd102: s = 12'hCC3;  8'd103: s = 12'hC9A;
            8'd104: s = 12'hC71;  8'd105: s = 12'hC47;  8'd106: s = 12'hC1C;  8'd107: s = 12'hBF1;
            8'd108: s = 12'hBC5;  8'd109: s = 12'hB98;  8'd110: s = 12'hB6B;  8'd111: s = 12'hB3D;
            8'd112: s = 12'hB0F;  8'd113: s = 12'hAE0;  8'd114: s = 12'hAB1;  8'd115: s = 12'hA82;
            8'd116: s = 12'hA52;  8'd117: s = 12'hA22;  8'd118: s = 12'h9F1;  8'd119: s = 12'h9C0;
            8'd120: s = 12'h98F;  8'd121: s = 12'h95E;  8'd122: s = 12'h92C;  8'd123: s = 12'h8FA;
            8'd124: s = 12'h8C8;  8'd125: s = 12'h896;  8'd126: s = 12'h864;  8'd127: s = 12'h832;
            8'd128: s = 12'h800;  8'd129: s = 12'h7CD;  8'd130: s = 12'h79B;  8'd131: s = 12'h769;
            8'd132: s = 12'h737;  8'd133: s = 12'h705;  8'd134: s = 12'h6D3;  8'd135: s = 12'h6A1;
            8'd136: s = 12'h670;  8'd137: s = 12'h63F;  8'd138: s = 12'h60E;  8'd139: s = 12'h5DD;
            8'd140: s = 12'h5AD;  8'd141: s = 12'h57D;  8'd142: s = 12'h54E;  8'd143: s = 12'h51F;
            8'd144: s = 12'h4F0;  8'd145: s = 12'h4C2;  8'd146: s = 12'h494;  8'd147: s = 12'h467;
            8'd148: s = 12'h43A;  8'd149: s = 12'h40E;  8'd150: s = 12'h3E3;  8'd151: s = 12'h3B8;
            8'd152: s = 12'h38E;  8'd153: s = 12'h365;  8'd154: s = 12'h33C;  8'd155: s = 12'h314;
            8'd156: s = 12'h2ED;  8'd157: s = 12'h2C6;  8'd158: s = 12'h2A0;  8'd159: s = 12'h27C;
            8'd160: s = 12'h258;  8'd161: s = 12'h235;  8'd162: s = 12'h212;  8'd163: s = 12'h1F1;
            8'd164: s = 12'h1D1;  8'd165: s = 12'h1B1;  8'd166: s = 12'h193;  8'd167: s = 12'h175;
            8'd168: s = 12'h159;  8'd169: s = 12'h13E;  8'd170: s = 12'h123;  8'd171: s = 12'h10A;
            8'd172: s = 12'h0F2;  8'd173: s = 12'h0DB;  8'd174: s = 12'h0C5;  8'd175: s = 12'h0B0;
            8'd176: s = 12'h09C;  8'd177: s = 12'h089;  8'd178: s = 12'h078;  8'd179: s = 12'h067;
            8'd180: s = 12'h058;  8'd181: s = 12'h04A;  8'd182: s = 12'h03D;  8'd183: s = 12'h032;
            8'd184: s = 12'h027;  8'd185: s = 12'h01E;  8'd186: s = 12'h016;  8'd187: s = 12'h00F;
            8'd188: s = 12'h00A;  8'd189: s = 12'h006;  8'd190: s = 12'h002;  8'd191: s = 12'h001;
            8'd192: s = 12'h000;  8'd193: s = 12'h001;  8'd194: s = 12'h002;  8'd195: s = 12'h006;
            8'd196: s = 12'h00A;  8'd197: s = 12'h00F;  8'd198: s = 12'h016;  8'd199: s = 12'h01E;
            8'd200: s = 12'h027;  8'd201: s = 12'h032;  8'd202: s = 12'h03D;  8'd203: s = 12'h04A;
            8'd204: s = 12'h058;  8'd205: s = 12'h067;  8'd206: s = 12'h078;  8'd207: s = 12'h089;
            8'd208: s = 12'h09C;  8'd209: s = 12'h0B0;  8'd210: s = 12'h0C5;  8'd211: s = 12'h0DB;
            8'd212: s = 12'h0F2;  8'd213: s = 12'h10A;  8'd214: s = 12'h123;  8'd215: s = 12'h13E;
            8'd216: s = 12'h159;  8'd217: s = 12'h175;  8'd218: s = 12'h193;  8'd219: s = 12'h1B1;
            8'd220: s = 12'h1D1;  8'd221: s = 12'h1F1;  8'd222: s = 12'h212;  8'd223: s = 12'h235;
            8'd224: s = 12'h258;  8'd225: s = 12'h27C;  8'd226: s = 12'h2A0;  8'd227: s = 12'h2C6;
            8'd228: s = 12'h2ED;  8'd229: s = 12'h314;  8'd230: s = 12'h33C;  8'd231: s = 12'h365;
            8'd232: s = 12'h38E;  8'd233: s = 12'h3B8;  8'd234: s = 12'h3E3;  8'd235: s = 12'h40E;
            8'd236: s = 12'h43A;  8'd237: s = 12'h467;  8'd238: s = 12'h494;  8'd239: s = 12'h4C2;
            8'd240: s = 12'h4F0;  8'd241: s = 12'h51F;  8'd242: s = 12'h54E;  8'd243: s = 12'h57D;
            8'd244: s = 12'h5AD;  8'd245: s = 12'h5DD;  8'd246: s = 12'h60E;  8'd247: s = 12'h63F;
            8'd248: s = 12'h670;  8'd249: s = 12'h6A1;  8'd250: s = 12'h6D3;  8'd251: s = 12'h705;
            8'd252: s = 12'h737;  8'd253: s = 12'h769;  8'd254: s = 12'h79B;  default: s = 12'h7CD;
            endcase
            sine256 = s;
        end
    endfunction
endmodule
