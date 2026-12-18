//---------------------------------------------------------------------------------------
// File Name: ps1_cd_disc_model.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: A disc for ps1_cdrom's image port, made up by rule
//      Track 1 data (mode 2, LBA 0-199), track 2 audio from LBA 350 after a 150-frame
//      pregap, track 3 audio from 380 (no pregap), track 4 audio from 400 after 10
//      frames, lead-out 420. With i_audio all four are audio; i_region "SCEx" or 0.
//        * data sector n: sync, header (BCD address, mode 2), subheader 01, n[7:0],
//          submode 08h (data), 00; then byte i = dbyte(n, i)
//        * where n % 8 = 7 and n >= 64, XA-ADPCM (real-time audio): subheader 01,
//          channel n[3], submode 64h, coding xa_ci(n): the eight codings in turn every 16
//          sectors, 4-bit mono at 18900 Hz (the longest) at 183; then byte i = dbyte(n, i)
//          (any byte is a valid block header). ps1_xa_ref.py makes the same sectors.
//        * audio sector n: sample i is left asample(n, i), right ~left
//      A request is answered after a random pause, a byte every 2-5 clocks or so (GAP_MAX).
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ps1_cd_disc_model #(
    parameter int GAP_MAX = 4
) (
    input  wire         i_clk,
    input  wire         i_audio,
    input  wire  [31:0] i_region,           // first letter in 7:0
    input  wire         i_bad_magic,
    input  wire         i_req,
    input  wire         i_hdr,
    input  wire  [19:0] i_lba,
    output logic        o_valid,
    output logic [ 7:0] o_data,
    output int          o_reqs              // sectors asked for
);
    localparam int LEADOUT = 420;

    function automatic logic [7:0] dbyte(input int n, input int i);
        return 8'(n * 37 + i * 5 + (i >> 8) + (n >> 3));
    endfunction
    function automatic logic xa(input int n);
        return (n >= 64) && (n % 8 == 7);
    endfunction
    function automatic logic [7:0] xa_ci(input int n);       // stereo, 18900 Hz, 8-bit
        logic [2:0] k;
        k = 3'((n >> 4) + 7);
        return {3'd0, k[2], 1'b0, k[1], 1'b0, k[0]};
    endfunction
    function automatic logic [15:0] asample(input int n, input int i);
        return 16'(n * 4001 + i * 61 + 7);
    endfunction
    function automatic logic [7:0] bcd(input int v);
        return 8'((v / 10) * 16 + v % 10);
    endfunction
    function automatic logic [31:0] toc(input int t);       // {data, pregap, start}
        case (t)
            1:       return {!i_audio, 12'd0,   19'd0};
            2:       return {1'b0,     12'd150, 19'd350};
            3:       return {1'b0,     12'd0,   19'd380};
            4:       return {1'b0,     12'd10,  19'd400};
            default: return 32'd0;
        endcase
    endfunction
    function automatic logic [7:0] header(input int i);
        logic [63:0] magic;
        logic [31:0] w;
        magic = i_bad_magic ? "IADTMPCE" : "IADTMPS1";
        if (i < 8)                   return magic[8 * (7 - i) +: 8];
        if (i == 8 || i == 9)        return 8'd1;
        if (i == 10)                 return 8'd4;
        if (i >= 12 && i < 16)       begin w = LEADOUT; return w[8 * (i - 12) +: 8]; end
        if (i == 16)                 return 8'd5;
        if (i >= 20 && i < 24)       return i_region[8 * (i - 20) +: 8];
        if (i >= 32 && i < 428)      begin w = toc((i - 28) / 4); return w[8 * (i % 4) +: 8]; end
        return 8'h00;
    endfunction
    function automatic logic [7:0] sector(input int n, input int i);
        logic [15:0] s;
        int          f;
        f = n + 150;
        if (i_audio || n >= 200) begin
            s = asample(n, i / 4);
            if (i[1]) s = ~s;
            return i[0] ? s[15:8] : s[7:0];
        end
        if (i < 12)  return (i == 0 || i == 11) ? 8'h00 : 8'hFF;
        case (i)
            12:      return bcd(f / 4500);
            13:      return bcd(f / 75 % 60);
            14:      return bcd(f % 75);
            15:      return 8'h02;
            16, 20:  return 8'h01;
            17, 21:  return xa(n) ? {7'd0, n[3]} : 8'(n);
            18, 22:  return xa(n) ? 8'h64 : 8'h08;
            19, 23:  return xa(n) ? xa_ci(n) : 8'h00;
            default: return dbyte(n, i);
        endcase
    endfunction

    initial begin
        o_valid = 1'b0; o_data = 8'd0; o_reqs = 0;
        forever begin
            @(posedge i_clk);
            if (i_req) begin
                automatic int  n   = int'(i_lba);
                automatic logic h  = i_hdr;
                automatic int  len = h ? 512 : 2352;
                if (!h) o_reqs++;
                repeat ($urandom_range(200, 10)) @(posedge i_clk);
                for (int i = 0; i < len; i++) begin
                    repeat ($urandom_range(GAP_MAX, 1)) @(posedge i_clk);
                    o_valid <= 1'b1; o_data <= h ? header(i) : sector(n, i);
                    @(posedge i_clk);
                    o_valid <= 1'b0;
                end
            end
        end
    end
endmodule : ps1_cd_disc_model
`default_nettype wire
