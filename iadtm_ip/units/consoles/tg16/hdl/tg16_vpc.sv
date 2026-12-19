//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        tg16_vpc.sv
//  Module:      tg16_vpc
//  Description:
//      HuC6202 video priority controller of the SuperGrafx (FEAT-050): mixes the pixels of
//      its two HuC6270s (tg16_vdc) into the one the VCE shows, in four screen regions set
//      by two windows, and can send the CPU's ST0/ST1/ST2 to the second VDC.
//
//      Registers (A2:A0 of $FF:$0008-$000F, i_cs one clock per access):
//        $08  bits 7:4 the region inside window 2 only, 3:0 inside both windows
//        $09  bits 7:4 the region inside neither window, 3:0 inside window 1 only
//             each nibble: 3:2 priority mode, 1 VDC 2 shown, 0 VDC 1 shown
//        $0A, $0B  window 1 width, 10 bits (low, then bits 9:8)
//        $0C, $0D  window 2 width
//        $0E  bit 0: ST0/ST1/ST2 go to VDC 2 (o_st_vdc2). Reads $00
//        $0F  reads $00
//      $08-$0D read back what was written (the high width bytes: bits 1:0). Reset: $08 and
//      $09 $11 (VDC 1 alone everywhere), the rest 0 (no windows).
//
//      A window covers the dots of every line left of its width, counted from the start of
//      the line (VDC 1's horizontal sync); a width below $40 is no window. The dot is
//      measured in VGA clocks at the VCE's dot clock (i_dot_div: 2, 1.5 or 1 VGA clocks a
//      dot). VERIFY: where the count starts.
//
//      Mixing, per region nibble. Each VDC's pixel (i_pix1, i_pix2) is already resolved
//      inside the VDC: a sprite (bit 8, colour not 0), a background pixel (colour not 0),
//      transparent (colour 0), or $100, the overscan outside its display window. A VDC not
//      shown in the region counts as transparent. Front to back:
//        modes 00, 11: VDC 1 (sprite or background), then VDC 2
//        mode 01: VDC 1 sprites, VDC 2 sprites, VDC 1 background, VDC 2 background
//                 (VDC 2's sprites in front of VDC 1's background; 1941 uses it)
//        mode 10: VDC 1 background, VDC 2 background, VDC 1 sprites, VDC 2 sprites
//                 (VDC 1's sprites behind VDC 2's background)
//      Nothing opaque: $100 if a shown VDC is in its overscan, otherwise 0 (so a region with
//      both VDCs off is colour 0, overscan included). VERIFY: modes 01 and 10 past what the
//      source describes, and the overscan rule.
//
//      With i_sgx low (the console's switch at PC Engine) the output is VDC 1's pixel.
//
//      Source: Charles MacDonald's "NEC SuperGrafx hardware notes" (preliminary; text, no
//      code). The choices marked VERIFY are listed in doc/TG16_GATES.md (SuperGrafx phases).
//  Date:        2026-12-18
//---------------------------------------------------------------------------------------
`default_nettype none
module tg16_vpc
(   //------------------------------------------//---------------------------------------
    // Clock and reset                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // 21.477 MHz master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_sgx,                // SuperGrafx mode (the console's switch)
    //------------------------------------------//---------------------------------------
    // CPU side                                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_cs,                 // One clock per access to $08-$0F
    input  wire           i_write,              // The access is a write
    input  wire  [2:0]    i_adr,                // A2:A0
    input  wire  [7:0]    i_wdata,              // Write data
    output logic [7:0]    o_rdat,               // Read data
    output wire           o_st_vdc2,            // ST0/ST1/ST2 go to VDC 2
    //------------------------------------------//---------------------------------------
    // Video                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [1:0]    i_dot_div,            // VCE dot clock: 0 /4, 1 /3, 2/3 /2
    input  wire           i_hsync,              // VDC 1's horizontal sync, active low
    input  wire  [8:0]    i_pix1,               // VDC 1's pixel
    input  wire  [8:0]    i_pix2,               // VDC 2's pixel
    output logic [8:0]    o_pixel               // To the VCE
);

    logic [7:0] r_pri0, r_pri1;                 // $08, $09
    logic [9:0] r_w1, r_w2;                     // Window widths
    logic       r_st;                           // $0E bit 0
    logic [9:0] r_h;                            // VGA clocks since horizontal sync
    logic       r_hs_q;

    assign o_st_vdc2 = r_st;

    // Registers
    always_comb
        case (i_adr)
            3'd0: o_rdat = r_pri0;
            3'd1: o_rdat = r_pri1;
            3'd2: o_rdat = r_w1[7:0];
            3'd3: o_rdat = {6'd0, r_w1[9:8]};
            3'd4: o_rdat = r_w2[7:0];
            3'd5: o_rdat = {6'd0, r_w2[9:8]};
            default: o_rdat = 8'h00;
        endcase

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_pri0 <= 8'h11; r_pri1 <= 8'h11; r_w1 <= '0; r_w2 <= '0; r_st <= 1'b0;
        end
        else if (i_cs && i_write)
            case (i_adr)
                3'd0: r_pri0      <= i_wdata;
                3'd1: r_pri1      <= i_wdata;
                3'd2: r_w1[7:0]   <= i_wdata;
                3'd3: r_w1[9:8]   <= i_wdata[1:0];
                3'd4: r_w2[7:0]   <= i_wdata;
                3'd5: r_w2[9:8]   <= i_wdata[1:0];
                3'd6: r_st        <= i_wdata[0];
                default: ;
            endcase
    end

    // The line position, from the fall of horizontal sync
    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_h <= '0; r_hs_q <= 1'b1;
        end
        else begin
            r_hs_q <= i_hsync;
            r_h <= (r_hs_q && !i_hsync) ? 10'd0 : (r_h == 10'h3FF ? r_h : r_h + 10'd1);
        end
    end

    // Inside a window: 2h < width x (4, 3 or 2): the dot is 2, 1.5 or 1 VGA clocks
    function automatic logic f_in(input logic [9:0] w, input logic [9:0] h, input logic [1:0] div);
        logic [12:0] lim;
        lim = (div == 2'd0) ? {1'b0, w, 2'b00} :
              (div == 2'd1) ? 13'({w, 1'b0}) + 13'(w) : {2'b00, w, 1'b0};
        return (w >= 10'h040) && ({2'b00, h, 1'b0} < lim);
    endfunction

    // The position of the pixel now at the inputs: r_h counts from the clock after the
    // sync fell, as the pixels do
    wire       w_in1 = f_in(r_w1, r_h, i_dot_div);
    wire       w_in2 = f_in(r_w2, r_h, i_dot_div);
    wire [3:0] w_nib = (w_in1 && w_in2) ? r_pri0[3:0] :
                       w_in2            ? r_pri0[7:4] :
                       w_in1            ? r_pri1[3:0] : r_pri1[7:4];

    // Mixing
    always_comb begin
        logic       en1, en2, ovs1, ovs2, spr1, spr2, bg1, bg2;
        logic [1:0] mode;
        mode = w_nib[3:2];
        en1  = w_nib[0];
        en2  = w_nib[1];
        ovs1 = en1 && (i_pix1 == 9'h100);
        ovs2 = en2 && (i_pix2 == 9'h100);
        spr1 = en1 &&  i_pix1[8] && (i_pix1[3:0] != 4'd0);
        spr2 = en2 &&  i_pix2[8] && (i_pix2[3:0] != 4'd0);
        bg1  = en1 && !i_pix1[8] && (i_pix1[3:0] != 4'd0);
        bg2  = en2 && !i_pix2[8] && (i_pix2[3:0] != 4'd0);
        if (!i_sgx)
            o_pixel = i_pix1;
        else begin
            case (mode)
                2'b01:   o_pixel = spr1 ? i_pix1 : spr2 ? i_pix2 : bg1  ? i_pix1 : i_pix2;
                2'b10:   o_pixel = bg1  ? i_pix1 : bg2  ? i_pix2 : spr1 ? i_pix1 : i_pix2;
                default: o_pixel = (spr1 || bg1) ? i_pix1 : i_pix2;
            endcase
            if (!(spr1 || spr2 || bg1 || bg2))      // Nothing opaque
                o_pixel = (ovs1 || ovs2) ? 9'h100 : 9'h000;
        end
    end

endmodule : tg16_vpc
`default_nettype wire
