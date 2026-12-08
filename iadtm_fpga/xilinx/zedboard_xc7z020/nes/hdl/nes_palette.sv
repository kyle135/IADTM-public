//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        nes_palette.sv
//  Module:      nes_palette
//  Description:
//      The NES palette: a 6-bit palette index to 24-bit RGB, the same table as the
//      NES core's f_nes_rgb (nes_vga_bg_test), so the frame-buffer picture has the
//      core's colours. Combinational.
//
//  Date:        2026-11-28
//---------------------------------------------------------------------------------------
`default_nettype none
module nes_palette
(   //------------------------------------------//---------------------------------------
    // Ports                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [5:0]    i_idx,                // NES palette index
    output logic [23:0]   o_rgb                 // RGB, 8 bits per channel
);
    always_comb begin : PALETTE
        case (i_idx)
            6'h00: o_rgb = 24'h757575;
            6'h01: o_rgb = 24'h271B8F;
            6'h02: o_rgb = 24'h0000AB;
            6'h03: o_rgb = 24'h47009F;
            6'h04: o_rgb = 24'h8F0077;
            6'h05: o_rgb = 24'hAB0013;
            6'h06: o_rgb = 24'hA70000;
            6'h07: o_rgb = 24'h7F0B00;
            6'h08: o_rgb = 24'h432F00;
            6'h09: o_rgb = 24'h004700;
            6'h0A: o_rgb = 24'h005100;
            6'h0B: o_rgb = 24'h003F17;
            6'h0C: o_rgb = 24'h1B3F5F;
            6'h0D: o_rgb = 24'h000000;
            6'h0E: o_rgb = 24'h000000;
            6'h0F: o_rgb = 24'h000000;
            6'h10: o_rgb = 24'hBCBCBC;
            6'h11: o_rgb = 24'h0073EF;
            6'h12: o_rgb = 24'h233BEF;
            6'h13: o_rgb = 24'h8300F3;
            6'h14: o_rgb = 24'hBF00BF;
            6'h15: o_rgb = 24'hE7005B;
            6'h16: o_rgb = 24'hDB2B00;
            6'h17: o_rgb = 24'hCB4F0F;
            6'h18: o_rgb = 24'h8B7300;
            6'h19: o_rgb = 24'h009700;
            6'h1A: o_rgb = 24'h00AB00;
            6'h1B: o_rgb = 24'h00933B;
            6'h1C: o_rgb = 24'h00838B;
            6'h1D: o_rgb = 24'h000000;
            6'h1E: o_rgb = 24'h000000;
            6'h1F: o_rgb = 24'h000000;
            6'h20: o_rgb = 24'hFFFFFF;
            6'h21: o_rgb = 24'h3FBFFF;
            6'h22: o_rgb = 24'h5F97FF;
            6'h23: o_rgb = 24'hA78BFD;
            6'h24: o_rgb = 24'hF77BFF;
            6'h25: o_rgb = 24'hFF77B7;
            6'h26: o_rgb = 24'hFF7763;
            6'h27: o_rgb = 24'hFF9B3B;
            6'h28: o_rgb = 24'hF3BF3F;
            6'h29: o_rgb = 24'h83D313;
            6'h2A: o_rgb = 24'h4FDF4B;
            6'h2B: o_rgb = 24'h58F898;
            6'h2C: o_rgb = 24'h00EBDB;
            6'h2D: o_rgb = 24'h000000;
            6'h2E: o_rgb = 24'h000000;
            6'h2F: o_rgb = 24'h000000;
            6'h30: o_rgb = 24'hFFFFFF;
            6'h31: o_rgb = 24'hABE7FF;
            6'h32: o_rgb = 24'hC7D7FF;
            6'h33: o_rgb = 24'hD7CBFF;
            6'h34: o_rgb = 24'hFFC7FF;
            6'h35: o_rgb = 24'hFFC7DB;
            6'h36: o_rgb = 24'hFFBFB3;
            6'h37: o_rgb = 24'hFFDBAB;
            6'h38: o_rgb = 24'hFFE7A3;
            6'h39: o_rgb = 24'hE3FFA3;
            6'h3A: o_rgb = 24'hABF3BF;
            6'h3B: o_rgb = 24'hB3FFCF;
            6'h3C: o_rgb = 24'h9FFFF3;
            6'h3D: o_rgb = 24'h000000;
            6'h3E: o_rgb = 24'h000000;
            default: o_rgb = 24'h000000;
        endcase
    end : PALETTE
endmodule : nes_palette
`default_nettype wire
