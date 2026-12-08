//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        dp_8b10b_encoder.sv
//  Module:      dp_8b10b_encoder
//  Description:
//      Combinational 8b/10b encoder (Widmer-Franaszek, the line code DisplayPort uses at
//      RBR/HBR/HBR2). Encodes one data byte (Dx.y) or control character (Kx.y) for the
//      given running disparity and returns the new running disparity.
//
//      Input byte is {HGF, EDCBA} (Dx.y = {y[2:0], x[4:0]}, e.g. K28.5 = 8'hBC).
//      Output o_sym is {j,h,g,f,i,e,d,c,b,a}: bit 0 is `a`, the first bit transmitted
//      (LSB-first serialisation). Running disparity: i_rd/o_rd = 0 for RD-, 1 for RD+.
//      Valid control characters are K28.0-K28.7, K23.7, K27.7, K29.7 and K30.7; any
//      other i_k=1 byte raises o_k_err (the data encoding is returned instead).
//---------------------------------------------------------------------------------------
`default_nettype none
module dp_8b10b_encoder
(   //------------------------------------------//---------------------------------------
    // Encode                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [7:0] i_data,                  // Byte to encode, {HGF, EDCBA}
    input  wire        i_k,                     // 1 = control character, 0 = data
    input  wire        i_rd,                    // Running disparity before the symbol (0 = RD-, 1 = RD+)
    output logic [9:0] o_sym,                   // {j,h,g,f,i,e,d,c,b,a}; a is transmitted first
    output logic       o_rd,                    // Running disparity after the symbol
    output logic       o_k_err                  // i_k set for a byte that is not a valid control character
);

    //-----------------------------------------------------------------------------------
    // 5b/6b sub-block: returns {code for RD-, code for RD+}, each written abcdei (a = MSB)
    //-----------------------------------------------------------------------------------
    function automatic logic [11:0] f_6b(input logic [4:0] x);
        case (x)
            5'd0:  f_6b = {6'b100111, 6'b011000};
            5'd1:  f_6b = {6'b011101, 6'b100010};
            5'd2:  f_6b = {6'b101101, 6'b010010};
            5'd3:  f_6b = {6'b110001, 6'b110001};
            5'd4:  f_6b = {6'b110101, 6'b001010};
            5'd5:  f_6b = {6'b101001, 6'b101001};
            5'd6:  f_6b = {6'b011001, 6'b011001};
            5'd7:  f_6b = {6'b111000, 6'b000111};
            5'd8:  f_6b = {6'b111001, 6'b000110};
            5'd9:  f_6b = {6'b100101, 6'b100101};
            5'd10: f_6b = {6'b010101, 6'b010101};
            5'd11: f_6b = {6'b110100, 6'b110100};
            5'd12: f_6b = {6'b001101, 6'b001101};
            5'd13: f_6b = {6'b101100, 6'b101100};
            5'd14: f_6b = {6'b011100, 6'b011100};
            5'd15: f_6b = {6'b010111, 6'b101000};
            5'd16: f_6b = {6'b011011, 6'b100100};
            5'd17: f_6b = {6'b100011, 6'b100011};
            5'd18: f_6b = {6'b010011, 6'b010011};
            5'd19: f_6b = {6'b110010, 6'b110010};
            5'd20: f_6b = {6'b001011, 6'b001011};
            5'd21: f_6b = {6'b101010, 6'b101010};
            5'd22: f_6b = {6'b011010, 6'b011010};
            5'd23: f_6b = {6'b111010, 6'b000101};
            5'd24: f_6b = {6'b110011, 6'b001100};
            5'd25: f_6b = {6'b100110, 6'b100110};
            5'd26: f_6b = {6'b010110, 6'b010110};
            5'd27: f_6b = {6'b110110, 6'b001001};
            5'd28: f_6b = {6'b001110, 6'b001110};
            5'd29: f_6b = {6'b101110, 6'b010001};
            5'd30: f_6b = {6'b011110, 6'b100001};
            default: f_6b = {6'b101011, 6'b010100};   // 31
        endcase
    endfunction

    //-----------------------------------------------------------------------------------
    // 3b/4b sub-block: returns {code for RD-, code for RD+}, each written fghj (f = MSB).
    // "RD" here is the disparity after the 6b sub-block. alt7 selects D.x.A7 over D.x.P7.
    //-----------------------------------------------------------------------------------
    function automatic logic [7:0] f_4b(input logic [2:0] y, input logic k, input logic alt7);
        case (y)
            3'd0:    f_4b = {4'b1011, 4'b0100};
            3'd1:    f_4b = k ? {4'b0110, 4'b1001} : {4'b1001, 4'b1001};
            3'd2:    f_4b = k ? {4'b1010, 4'b0101} : {4'b0101, 4'b0101};
            3'd3:    f_4b = {4'b1100, 4'b0011};
            3'd4:    f_4b = {4'b1101, 4'b0010};
            3'd5:    f_4b = k ? {4'b0101, 4'b1010} : {4'b1010, 4'b1010};
            3'd6:    f_4b = k ? {4'b1001, 4'b0110} : {4'b0110, 4'b0110};
            default: f_4b = (k || alt7) ? {4'b0111, 4'b1000} : {4'b1110, 4'b0001};
        endcase
    endfunction

    //-----------------------------------------------------------------------------------
    // Number of ones in a sub-block
    //-----------------------------------------------------------------------------------
    function automatic logic [3:0] f_ones(input logic [5:0] v);
        f_ones = 4'd0;
        for (int n = 0; n < 6; n++) f_ones = f_ones + 4'(v[n]);
    endfunction

    //-----------------------------------------------------------------------------------
    // Encode
    //-----------------------------------------------------------------------------------
    logic [4:0]  w_x;           // EDCBA
    logic [2:0]  w_y;           // HGF
    logic        w_k_valid;     // i_k selects a legal control character
    logic        w_k;           // control encoding in use
    logic [5:0]  c_code6;       // abcdei
    logic [3:0]  c_code4;       // fghj
    logic        c_rd_mid;      // running disparity after the 6b sub-block
    logic        c_alt7;        // use D.x.A7 instead of D.x.P7
    logic [9:0]  c_str;         // abcdeifghj, a = MSB

    assign w_x = i_data[4:0];
    assign w_y = i_data[7:5];
    assign w_k_valid = (w_x == 5'd28) ||
                       (w_y == 3'd7 && (w_x == 5'd23 || w_x == 5'd27 || w_x == 5'd29 || w_x == 5'd30));
    assign w_k       = i_k && w_k_valid;
    assign o_k_err   = i_k && !w_k_valid;

    always_comb begin : ENCODE
        logic [11:0] t6;
        logic [7:0]  t4;
        t6 = f_6b(w_x);
        if (w_k && w_x == 5'd28) t6 = {6'b001111, 6'b110000};     // K28 has its own 6b code
        c_code6  = i_rd ? t6[5:0] : t6[11:6];
        c_rd_mid = (f_ones(c_code6) != 4'd3) ? ~i_rd : i_rd;           // a +/-2 sub-block flips RD
        c_alt7   = (!c_rd_mid && (w_x == 5'd17 || w_x == 5'd18 || w_x == 5'd20)) ||
                   ( c_rd_mid && (w_x == 5'd11 || w_x == 5'd13 || w_x == 5'd14));
        t4       = f_4b(w_y, w_k, c_alt7);
        c_code4  = c_rd_mid ? t4[3:0] : t4[7:4];
        o_rd     = (f_ones({2'b00, c_code4}) != 4'd2) ? ~c_rd_mid : c_rd_mid;
        c_str    = {c_code6, c_code4};
        for (int n = 0; n < 10; n++)
            o_sym[n] = c_str[9 - n];                                  // a = bit 0 (sent first)
    end : ENCODE

endmodule : dp_8b10b_encoder
`default_nettype wire
