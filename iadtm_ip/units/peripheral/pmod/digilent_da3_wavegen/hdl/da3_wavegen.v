// Author: Kyle D. Gilsdorf
// da3_wavegen.v - Basys 2 (Spartan-3E) + Digilent PmodDA3 (AD5541A, 16-bit DAC)
//
// A simple function generator. The PmodDA3 output (SMA jack) swings 0 V..2.5 V.
//
// SW7..SW6  waveform: 00 sine   01 triangle   10 sawtooth   11 square
// SW5..SW0  frequency N: f = N x 119.2 Hz   (N = 0 holds the output still,
//           N = 63 gives about 7.5 kHz)
// BTN1 held: output = mid-scale  (0x8000, about 1.25 V)  - for a multimeter
// BTN2 held: output = full-scale (0xFFFF, about 2.5 V)
//
// 7-segment shows the mode: "SinE", "tri", "SAu", "SquA", "HALF", "FULL"
// LEDs mirror the switches.
//
// DAC updates: 250,000 samples/s. SCLK = 12.5 MHz, 16 bits, MSB first.
// LDAC is held low, so the DAC output updates on every rising edge of CS.

module da3_wavegen (
    input  wire       mclk,          // 50 MHz
    input  wire [7:0] sw,
    input  wire       btn1,          // hold: mid-scale
    input  wire       btn2,          // hold: full-scale
    // PmodDA3 on JD
    output reg        da_cs_n  = 1'b1,
    output reg        da_din   = 1'b0,
    output wire       da_ldac_n,
    output reg        da_sclk  = 1'b0,
    // board outputs
    output reg  [7:0] led = 8'h00,
    output reg  [6:0] seg = 7'h7F,   // {g,f,e,d,c,b,a}, active low
    output wire       dp,
    output reg  [3:0] an  = 4'hF
);
    assign da_ldac_n = 1'b0;         // update DAC on CS rising edge
    assign dp        = 1'b1;

    // ---------------- Button sync ----------------
    reg [1:0] b1s = 2'b00, b2s = 2'b00;
    always @(posedge mclk) begin
        b1s <= {b1s[0], btn1};
        b2s <= {b2s[0], btn2};
    end
    wire half = b1s[1];
    wire full = b2s[1];

    // ---------------- Frame timer: 200 clocks = 4 us = 250 kS/s ----------------
    reg [7:0] c = 8'd0;
    always @(posedge mclk) c <= (c == 8'd199) ? 8'd0 : c + 1'b1;

    // ---------------- Phase accumulator (DDS) ----------------
    // f = inc * 250 kHz / 2^32;  inc = N << 11  ->  f = N * 119.2 Hz
    reg  [31:0] phase = 32'd0;
    wire [31:0] inc   = {13'd0, sw[5:0], 11'd0};

    // ---------------- Sine lookup (256 points, registered) ----------------
    reg [15:0] sine_q = 16'h8000;
    always @(posedge mclk) sine_q <= sine256(phase[31:24]);

    // ---------------- Waveform select ----------------
    wire [15:0] tri_v = phase[31] ? ~phase[30:15] : phase[30:15];
    wire [15:0] saw_v = phase[31:16];
    wire [15:0] sqr_v = phase[31] ? 16'hFFFF : 16'h0000;

    reg [15:0] wave;
    always @(*) begin
        case (sw[7:6])
            2'b00:   wave = sine_q;
            2'b01:   wave = tri_v;
            2'b10:   wave = saw_v;
            default: wave = sqr_v;
        endcase
    end

    // ---------------- DAC serial write ----------------
    // c = 0      : CS low, load shift register
    // c = 4..67  : 16 bits; DIN set while SCLK low, AD5541A latches on SCLK rise
    // c = 70     : CS high -> DAC output updates (LDAC is low)
    // c = 199    : step phase, pick next sample
    reg [15:0] sample = 16'h8000;
    reg [15:0] sh     = 16'h8000;

    always @(posedge mclk) begin
        if (c == 8'd0) begin
            da_cs_n <= 1'b0;
            sh      <= sample;
        end else if (c >= 8'd4 && c < 8'd68) begin
            case (c[1:0])
                2'd0: begin da_sclk <= 1'b0; da_din <= sh[15]; end
                2'd2: begin da_sclk <= 1'b1; sh <= {sh[14:0], 1'b0}; end
                default: ;
            endcase
        end else if (c == 8'd68) begin
            da_sclk <= 1'b0;
        end else if (c == 8'd70) begin
            da_cs_n <= 1'b1;
        end else if (c == 8'd199) begin
            phase  <= phase + inc;
            sample <= full ? 16'hFFFF : half ? 16'h8000 : wave;
        end
    end

    // ---------------- LEDs ----------------
    always @(posedge mclk) led <= sw;

    // ---------------- 7-segment: mode name ----------------
    localparam [6:0] L_S = 7'h12, L_i = 7'h7B, L_n = 7'h2B, L_E = 7'h06,
                     L_t = 7'h07, L_r = 7'h2F, L_A = 7'h08, L_u = 7'h63,
                     L_q = 7'h18, L_H = 7'h09, L_L = 7'h47, L_F = 7'h0E,
                     L_U = 7'h41, L__ = 7'h7F;

    reg [27:0] word;                         // 4 letters, leftmost first
    always @(*) begin
        if (full)      word = {L_F, L_U, L_L, L_L};
        else if (half) word = {L_H, L_A, L_L, L_F};
        else case (sw[7:6])
            2'b00:   word = {L_S, L_i, L_n, L_E};
            2'b01:   word = {L_t, L_r, L_i, L__};
            2'b10:   word = {L_S, L_A, L_u, L__};
            default: word = {L_S, L_q, L_u, L_A};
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

    // ---------------- 256-point sine table, 0x0000..0xFFFF ----------------
    function [15:0] sine256;
        input [7:0] i;
        reg   [15:0] s;
        begin
            case (i)
            8'd0: s = 16'h8000;  8'd1: s = 16'h8324;  8'd2: s = 16'h8647;  8'd3: s = 16'h896A;
            8'd4: s = 16'h8C8B;  8'd5: s = 16'h8FAB;  8'd6: s = 16'h92C7;  8'd7: s = 16'h95E1;
            8'd8: s = 16'h98F8;  8'd9: s = 16'h9C0B;  8'd10: s = 16'h9F19;  8'd11: s = 16'hA223;
            8'd12: s = 16'hA527;  8'd13: s = 16'hA826;  8'd14: s = 16'hAB1F;  8'd15: s = 16'hAE10;
            8'd16: s = 16'hB0FB;  8'd17: s = 16'hB3DE;  8'd18: s = 16'hB6B9;  8'd19: s = 16'hB98C;
            8'd20: s = 16'hBC56;  8'd21: s = 16'hBF17;  8'd22: s = 16'hC1CD;  8'd23: s = 16'hC47A;
            8'd24: s = 16'hC71C;  8'd25: s = 16'hC9B3;  8'd26: s = 16'hCC3F;  8'd27: s = 16'hCEBF;
            8'd28: s = 16'hD133;  8'd29: s = 16'hD39A;  8'd30: s = 16'hD5F5;  8'd31: s = 16'hD842;
            8'd32: s = 16'hDA82;  8'd33: s = 16'hDCB3;  8'd34: s = 16'hDED7;  8'd35: s = 16'hE0EB;
            8'd36: s = 16'hE2F1;  8'd37: s = 16'hE4E8;  8'd38: s = 16'hE6CF;  8'd39: s = 16'hE8A6;
            8'd40: s = 16'hEA6D;  8'd41: s = 16'hEC23;  8'd42: s = 16'hEDC9;  8'd43: s = 16'hEF5E;
            8'd44: s = 16'hF0E2;  8'd45: s = 16'hF254;  8'd46: s = 16'hF3B5;  8'd47: s = 16'hF504;
            8'd48: s = 16'hF641;  8'd49: s = 16'hF76B;  8'd50: s = 16'hF884;  8'd51: s = 16'hF989;
            8'd52: s = 16'hFA7C;  8'd53: s = 16'hFB5C;  8'd54: s = 16'hFC29;  8'd55: s = 16'hFCE3;
            8'd56: s = 16'hFD89;  8'd57: s = 16'hFE1D;  8'd58: s = 16'hFE9C;  8'd59: s = 16'hFF09;
            8'd60: s = 16'hFF61;  8'd61: s = 16'hFFA6;  8'd62: s = 16'hFFD8;  8'd63: s = 16'hFFF5;
            8'd64: s = 16'hFFFF;  8'd65: s = 16'hFFF5;  8'd66: s = 16'hFFD8;  8'd67: s = 16'hFFA6;
            8'd68: s = 16'hFF61;  8'd69: s = 16'hFF09;  8'd70: s = 16'hFE9C;  8'd71: s = 16'hFE1D;
            8'd72: s = 16'hFD89;  8'd73: s = 16'hFCE3;  8'd74: s = 16'hFC29;  8'd75: s = 16'hFB5C;
            8'd76: s = 16'hFA7C;  8'd77: s = 16'hF989;  8'd78: s = 16'hF884;  8'd79: s = 16'hF76B;
            8'd80: s = 16'hF641;  8'd81: s = 16'hF504;  8'd82: s = 16'hF3B5;  8'd83: s = 16'hF254;
            8'd84: s = 16'hF0E2;  8'd85: s = 16'hEF5E;  8'd86: s = 16'hEDC9;  8'd87: s = 16'hEC23;
            8'd88: s = 16'hEA6D;  8'd89: s = 16'hE8A6;  8'd90: s = 16'hE6CF;  8'd91: s = 16'hE4E8;
            8'd92: s = 16'hE2F1;  8'd93: s = 16'hE0EB;  8'd94: s = 16'hDED7;  8'd95: s = 16'hDCB3;
            8'd96: s = 16'hDA82;  8'd97: s = 16'hD842;  8'd98: s = 16'hD5F5;  8'd99: s = 16'hD39A;
            8'd100: s = 16'hD133;  8'd101: s = 16'hCEBF;  8'd102: s = 16'hCC3F;  8'd103: s = 16'hC9B3;
            8'd104: s = 16'hC71C;  8'd105: s = 16'hC47A;  8'd106: s = 16'hC1CD;  8'd107: s = 16'hBF17;
            8'd108: s = 16'hBC56;  8'd109: s = 16'hB98C;  8'd110: s = 16'hB6B9;  8'd111: s = 16'hB3DE;
            8'd112: s = 16'hB0FB;  8'd113: s = 16'hAE10;  8'd114: s = 16'hAB1F;  8'd115: s = 16'hA826;
            8'd116: s = 16'hA527;  8'd117: s = 16'hA223;  8'd118: s = 16'h9F19;  8'd119: s = 16'h9C0B;
            8'd120: s = 16'h98F8;  8'd121: s = 16'h95E1;  8'd122: s = 16'h92C7;  8'd123: s = 16'h8FAB;
            8'd124: s = 16'h8C8B;  8'd125: s = 16'h896A;  8'd126: s = 16'h8647;  8'd127: s = 16'h8324;
            8'd128: s = 16'h8000;  8'd129: s = 16'h7CDB;  8'd130: s = 16'h79B8;  8'd131: s = 16'h7695;
            8'd132: s = 16'h7374;  8'd133: s = 16'h7054;  8'd134: s = 16'h6D38;  8'd135: s = 16'h6A1E;
            8'd136: s = 16'h6707;  8'd137: s = 16'h63F4;  8'd138: s = 16'h60E6;  8'd139: s = 16'h5DDC;
            8'd140: s = 16'h5AD8;  8'd141: s = 16'h57D9;  8'd142: s = 16'h54E0;  8'd143: s = 16'h51EF;
            8'd144: s = 16'h4F04;  8'd145: s = 16'h4C21;  8'd146: s = 16'h4946;  8'd147: s = 16'h4673;
            8'd148: s = 16'h43A9;  8'd149: s = 16'h40E8;  8'd150: s = 16'h3E32;  8'd151: s = 16'h3B85;
            8'd152: s = 16'h38E3;  8'd153: s = 16'h364C;  8'd154: s = 16'h33C0;  8'd155: s = 16'h3140;
            8'd156: s = 16'h2ECC;  8'd157: s = 16'h2C65;  8'd158: s = 16'h2A0A;  8'd159: s = 16'h27BD;
            8'd160: s = 16'h257D;  8'd161: s = 16'h234C;  8'd162: s = 16'h2128;  8'd163: s = 16'h1F14;
            8'd164: s = 16'h1D0E;  8'd165: s = 16'h1B17;  8'd166: s = 16'h1930;  8'd167: s = 16'h1759;
            8'd168: s = 16'h1592;  8'd169: s = 16'h13DC;  8'd170: s = 16'h1236;  8'd171: s = 16'h10A1;
            8'd172: s = 16'h0F1D;  8'd173: s = 16'h0DAB;  8'd174: s = 16'h0C4A;  8'd175: s = 16'h0AFB;
            8'd176: s = 16'h09BE;  8'd177: s = 16'h0894;  8'd178: s = 16'h077B;  8'd179: s = 16'h0676;
            8'd180: s = 16'h0583;  8'd181: s = 16'h04A3;  8'd182: s = 16'h03D6;  8'd183: s = 16'h031C;
            8'd184: s = 16'h0276;  8'd185: s = 16'h01E2;  8'd186: s = 16'h0163;  8'd187: s = 16'h00F6;
            8'd188: s = 16'h009E;  8'd189: s = 16'h0059;  8'd190: s = 16'h0027;  8'd191: s = 16'h000A;
            8'd192: s = 16'h0000;  8'd193: s = 16'h000A;  8'd194: s = 16'h0027;  8'd195: s = 16'h0059;
            8'd196: s = 16'h009E;  8'd197: s = 16'h00F6;  8'd198: s = 16'h0163;  8'd199: s = 16'h01E2;
            8'd200: s = 16'h0276;  8'd201: s = 16'h031C;  8'd202: s = 16'h03D6;  8'd203: s = 16'h04A3;
            8'd204: s = 16'h0583;  8'd205: s = 16'h0676;  8'd206: s = 16'h077B;  8'd207: s = 16'h0894;
            8'd208: s = 16'h09BE;  8'd209: s = 16'h0AFB;  8'd210: s = 16'h0C4A;  8'd211: s = 16'h0DAB;
            8'd212: s = 16'h0F1D;  8'd213: s = 16'h10A1;  8'd214: s = 16'h1236;  8'd215: s = 16'h13DC;
            8'd216: s = 16'h1592;  8'd217: s = 16'h1759;  8'd218: s = 16'h1930;  8'd219: s = 16'h1B17;
            8'd220: s = 16'h1D0E;  8'd221: s = 16'h1F14;  8'd222: s = 16'h2128;  8'd223: s = 16'h234C;
            8'd224: s = 16'h257D;  8'd225: s = 16'h27BD;  8'd226: s = 16'h2A0A;  8'd227: s = 16'h2C65;
            8'd228: s = 16'h2ECC;  8'd229: s = 16'h3140;  8'd230: s = 16'h33C0;  8'd231: s = 16'h364C;
            8'd232: s = 16'h38E3;  8'd233: s = 16'h3B85;  8'd234: s = 16'h3E32;  8'd235: s = 16'h40E8;
            8'd236: s = 16'h43A9;  8'd237: s = 16'h4673;  8'd238: s = 16'h4946;  8'd239: s = 16'h4C21;
            8'd240: s = 16'h4F04;  8'd241: s = 16'h51EF;  8'd242: s = 16'h54E0;  8'd243: s = 16'h57D9;
            8'd244: s = 16'h5AD8;  8'd245: s = 16'h5DDC;  8'd246: s = 16'h60E6;  8'd247: s = 16'h63F4;
            8'd248: s = 16'h6707;  8'd249: s = 16'h6A1E;  8'd250: s = 16'h6D38;  8'd251: s = 16'h7054;
            8'd252: s = 16'h7374;  8'd253: s = 16'h7695;  8'd254: s = 16'h79B8;  default: s = 16'h7CDB;
            endcase
            sine256 = s;
        end
    endfunction
endmodule
