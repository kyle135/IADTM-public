//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_map.sv
//  Module:      ss_map
//  Description:
//      Address decoder for the SH-2 external space (A26-A0). Gives the region code
//      (ss_defs.svh) and the offset inside the region's window, with mirrors folded:
//      the offset keeps only the address bits the device decodes. Combinational.
//
//      The map is the one in doc/SS_SCOPE.md section 1. It was first written after an
//      emulator's memory map and is still to be checked against Sega's SCU manual
//      (Gate 0, doc/SS_GATES.md). Addresses no device decodes give SS_RGN_NONE.
//  Date:        2026-12-11
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_map
(   //------------------------------------------//---------------------------------------
    // Ports                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [26:0]   i_adr,                // SH-2 external byte address
    output logic [4:0]    o_rgn,                // Region code (SS_RGN_*)
    output logic [24:0]   o_ofs                 // Byte offset inside the region
);
    `include "ss_defs.svh"

    // The decode works on 64 KB pages (A26-A16), the finest window edge in the map.
    wire [10:0] pg = i_adr[26:16];

    always_comb begin
        o_rgn = SS_RGN_NONE;
        o_ofs = '0;
        if (pg < 11'h010) begin                         // 0x000_0000
            o_rgn = SS_RGN_BIOS;      o_ofs = 25'(i_adr[18:0]);
        end else if (pg < 11'h018) begin                // 0x010_0000
            o_rgn = SS_RGN_SMPC;      o_ofs = 25'(i_adr[6:0]);
        end else if (pg < 11'h020) begin                // 0x018_0000
            o_rgn = SS_RGN_BACKUP;    o_ofs = 25'(i_adr[15:0]);
        end else if (pg < 11'h040) begin                // 0x020_0000
            o_rgn = SS_RGN_WRAML;     o_ofs = 25'(i_adr[19:0]);
        end else if (pg < 11'h100) begin                // 0x040_0000: unmapped
            o_rgn = SS_RGN_NONE;
        end else if (pg < 11'h180) begin                // 0x100_0000
            o_rgn = SS_RGN_MINIT;
        end else if (pg < 11'h200) begin                // 0x180_0000
            o_rgn = SS_RGN_SINIT;
        end else if (pg < 11'h400) begin                // 0x200_0000
            o_rgn = SS_RGN_CS0;       o_ofs = i_adr[24:0];
        end else if (pg < 11'h500) begin                // 0x400_0000
            o_rgn = SS_RGN_CS1;       o_ofs = 25'(i_adr[23:0]);
        end else if (pg < 11'h580) begin                // 0x500_0000
            o_rgn = SS_RGN_DUMMY;
        end else if (pg < 11'h590) begin                // 0x580_0000
            o_rgn = SS_RGN_CS2;       o_ofs = 25'(i_adr[19:0]);
        end else if (pg < 11'h5A0) begin                // 0x590_0000: unmapped
            o_rgn = SS_RGN_NONE;
        end else if (pg < 11'h5B0) begin                // 0x5A0_0000
            o_rgn = SS_RGN_SNDRAM;    o_ofs = 25'(i_adr[18:0]);
        end else if (pg < 11'h5C0) begin                // 0x5B0_0000
            o_rgn = SS_RGN_SCSP;      o_ofs = 25'(i_adr[11:0]);
        end else if (pg < 11'h5C8) begin                // 0x5C0_0000
            o_rgn = SS_RGN_VDP1_VRAM; o_ofs = 25'(i_adr[18:0]);
        end else if (pg < 11'h5D0) begin                // 0x5C8_0000
            o_rgn = SS_RGN_VDP1_FB;   o_ofs = 25'(i_adr[17:0]);
        end else if (pg < 11'h5D8) begin                // 0x5D0_0000
            o_rgn = SS_RGN_VDP1_REG;  o_ofs = 25'(i_adr[4:0]);
        end else if (pg < 11'h5E0) begin                // 0x5D8_0000: unmapped
            o_rgn = SS_RGN_NONE;
        end else if (pg < 11'h5F0) begin                // 0x5E0_0000
            o_rgn = SS_RGN_VDP2_VRAM; o_ofs = 25'(i_adr[18:0]);
        end else if (pg < 11'h5F8) begin                // 0x5F0_0000
            o_rgn = SS_RGN_VDP2_CRAM; o_ofs = 25'(i_adr[11:0]);
        end else if (pg < 11'h5FC) begin                // 0x5F8_0000
            o_rgn = SS_RGN_VDP2_REG;  o_ofs = 25'(i_adr[8:0]);
        end else if (pg < 11'h5FE) begin                // 0x5FC_0000: unmapped
            o_rgn = SS_RGN_NONE;
        end else if (pg < 11'h5FF) begin                // 0x5FE_0000
            o_rgn = SS_RGN_SCU;       o_ofs = 25'(i_adr[7:0]);
        end else if (pg < 11'h600) begin                // 0x5FF_0000: unmapped
            o_rgn = SS_RGN_NONE;
        end else begin                                  // 0x600_0000-0x7FF_FFFF
            o_rgn = SS_RGN_WRAMH;     o_ofs = 25'(i_adr[19:0]);
        end
    end
endmodule
`default_nettype wire
