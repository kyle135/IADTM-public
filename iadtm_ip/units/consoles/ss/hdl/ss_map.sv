//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_map.sv
//  Module:      ss_map
//  Description:
//      Address decoder for the SH-2 external space (A26-A0). Gives the region code
//      (ss_defs.svh) and the byte offset inside the region's window. Combinational.
//
//      The windows are those of Sega's SCU User's Manual (ST-97-R5, third version),
//      figures 1.3 and 1.5 (doc/SS_SCOPE.md section 1). Everything the manual shades as
//      "can't be accessed" gives SS_RGN_NONE, which ss answers at once with 0: there
//      are no mirrors. The manual's one sound region (0x5A0_0000-0x5B0_0EE3) is split
//      here into sound RAM (512 KB) and the SCSP's registers, and its one VDP1 region
//      (0x5C0_0000-0x5CB_FFFF) into VRAM (512 KB) and the framebuffer (256 KB); both
//      splits are to be checked against the SCSP and VDP1 manuals (Gates 7 and 6).
//  Date:        2026-12-17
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

    // One window: base and last byte address, inclusive.
    function automatic logic in_win(input logic [26:0] a, input logic [26:0] lo,
                                    input logic [26:0] hi);
        return (a >= lo) && (a <= hi);
    endfunction

    always_comb begin
        o_rgn = SS_RGN_NONE;
        o_ofs = '0;
        if      (in_win(i_adr, 27'h000_0000, 27'h007_FFFF)) begin   // ROM, 512 KB
            o_rgn = SS_RGN_BIOS;      o_ofs = 25'(i_adr[18:0]);
        end else if (in_win(i_adr, 27'h010_0000, 27'h010_007F)) begin // SMPC, 128 bytes
            o_rgn = SS_RGN_SMPC;      o_ofs = 25'(i_adr[6:0]);
        end else if (in_win(i_adr, 27'h018_0000, 27'h018_FFFF)) begin // Backup RAM, 64 KB
            o_rgn = SS_RGN_BACKUP;    o_ofs = 25'(i_adr[15:0]);
        end else if (in_win(i_adr, 27'h020_0000, 27'h02F_FFFF)) begin // Work RAM-L, 1 MB
            o_rgn = SS_RGN_WRAML;     o_ofs = 25'(i_adr[19:0]);
        end else if (in_win(i_adr, 27'h100_0000, 27'h100_0003)) begin // MINIT, 4 bytes
            o_rgn = SS_RGN_MINIT;
        end else if (in_win(i_adr, 27'h180_0000, 27'h180_0003)) begin // SINIT, 4 bytes
            o_rgn = SS_RGN_SINIT;
        end else if (in_win(i_adr, 27'h200_0000, 27'h3FF_FFFF)) begin // A-bus CS0, 32 MB
            o_rgn = SS_RGN_CS0;       o_ofs = i_adr[24:0];
        end else if (in_win(i_adr, 27'h400_0000, 27'h4FF_FFFF)) begin // A-bus CS1, 16 MB
            o_rgn = SS_RGN_CS1;       o_ofs = 25'(i_adr[23:0]);
        end else if (in_win(i_adr, 27'h500_0000, 27'h57F_FFFF)) begin // A-bus dummy, 8 MB
            o_rgn = SS_RGN_DUMMY;     o_ofs = 25'(i_adr[22:0]);
        end else if (in_win(i_adr, 27'h580_0000, 27'h58F_FFFF)) begin // A-bus CS2, 1 MB
            o_rgn = SS_RGN_CS2;       o_ofs = 25'(i_adr[19:0]);
        end else if (in_win(i_adr, 27'h5A0_0000, 27'h5A7_FFFF)) begin // Sound RAM, 512 KB
            o_rgn = SS_RGN_SNDRAM;    o_ofs = 25'(i_adr[18:0]);
        end else if (in_win(i_adr, 27'h5B0_0000, 27'h5B0_0EE3)) begin // SCSP registers
            o_rgn = SS_RGN_SCSP;      o_ofs = 25'(i_adr[11:0]);
        end else if (in_win(i_adr, 27'h5C0_0000, 27'h5C7_FFFF)) begin // VDP1 VRAM, 512 KB
            o_rgn = SS_RGN_VDP1_VRAM; o_ofs = 25'(i_adr[18:0]);
        end else if (in_win(i_adr, 27'h5C8_0000, 27'h5CB_FFFF)) begin // VDP1 framebuffer, 256 KB
            o_rgn = SS_RGN_VDP1_FB;   o_ofs = 25'(i_adr[17:0]);
        end else if (in_win(i_adr, 27'h5D0_0000, 27'h5D0_0017)) begin // VDP1 registers, 24 bytes
            o_rgn = SS_RGN_VDP1_REG;  o_ofs = 25'(i_adr[4:0]);
        end else if (in_win(i_adr, 27'h5E0_0000, 27'h5E7_FFFF)) begin // VDP2 VRAM, 512 KB
            o_rgn = SS_RGN_VDP2_VRAM; o_ofs = 25'(i_adr[18:0]);
        end else if (in_win(i_adr, 27'h5F0_0000, 27'h5F0_0FFF)) begin // VDP2 colour RAM, 4 KB
            o_rgn = SS_RGN_VDP2_CRAM; o_ofs = 25'(i_adr[11:0]);
        end else if (in_win(i_adr, 27'h5F8_0000, 27'h5F8_011F)) begin // VDP2 registers, 288 bytes
            o_rgn = SS_RGN_VDP2_REG;  o_ofs = 25'(i_adr[8:0]);
        end else if (in_win(i_adr, 27'h5FE_0000, 27'h5FE_00CF)) begin // SCU registers, 208 bytes
            o_rgn = SS_RGN_SCU;       o_ofs = 25'(i_adr[7:0]);
        end else if (in_win(i_adr, 27'h600_0000, 27'h60F_FFFF)) begin // Work RAM-H, 1 MB
            o_rgn = SS_RGN_WRAMH;     o_ofs = 25'(i_adr[19:0]);
        end
    end
endmodule
`default_nettype wire
