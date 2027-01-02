//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_defs.svh
//  Description:
//      Region codes of the SH-2 external address space (27 bits, 0x000_0000-0x7FF_FFFF),
//      as ss_map decodes it. One code per device window; mirrors fold inside a window.
//      Included inside each module that needs it (module-scope localparams), so it has
//      no include guard.
//  Date:        2026-12-11
//---------------------------------------------------------------------------------------
/* verilator lint_off UNUSEDPARAM */
localparam logic [4:0] SS_RGN_NONE      = 5'd0;  // Unmapped: reads 0, writes dropped
localparam logic [4:0] SS_RGN_BIOS      = 5'd1;  // 0x000_0000-0x00F_FFFF, 512 KB mirrored
localparam logic [4:0] SS_RGN_SMPC      = 5'd2;  // 0x010_0000-0x017_FFFF, 128 B mirrored
localparam logic [4:0] SS_RGN_BACKUP    = 5'd3;  // 0x018_0000-0x01F_FFFF, 32 KB on odd bytes
localparam logic [4:0] SS_RGN_WRAML     = 5'd4;  // 0x020_0000-0x03F_FFFF, 1 MB mirrored
localparam logic [4:0] SS_RGN_MINIT     = 5'd5;  // 0x100_0000-0x17F_FFFF, write: slave FTI
localparam logic [4:0] SS_RGN_SINIT     = 5'd6;  // 0x180_0000-0x1FF_FFFF, write: master FTI
localparam logic [4:0] SS_RGN_CS0       = 5'd7;  // 0x200_0000-0x3FF_FFFF, A-bus cartridge
localparam logic [4:0] SS_RGN_CS1       = 5'd8;  // 0x400_0000-0x4FF_FFFF, A-bus cartridge
localparam logic [4:0] SS_RGN_DUMMY     = 5'd9;  // 0x500_0000-0x57F_FFFF, A-bus dummy
localparam logic [4:0] SS_RGN_CS2       = 5'd10; // 0x580_0000-0x58F_FFFF, A-bus CD block
localparam logic [4:0] SS_RGN_SNDRAM    = 5'd11; // 0x5A0_0000-0x5AF_FFFF, 512 KB mirrored
localparam logic [4:0] SS_RGN_SCSP      = 5'd12; // 0x5B0_0000-0x5BF_FFFF, SCSP registers
localparam logic [4:0] SS_RGN_VDP1_VRAM = 5'd13; // 0x5C0_0000-0x5C7_FFFF, 512 KB
localparam logic [4:0] SS_RGN_VDP1_FB   = 5'd14; // 0x5C8_0000-0x5CF_FFFF, 256 KB mirrored
localparam logic [4:0] SS_RGN_VDP1_REG  = 5'd15; // 0x5D0_0000-0x5D7_FFFF, registers
localparam logic [4:0] SS_RGN_VDP2_VRAM = 5'd16; // 0x5E0_0000-0x5EF_FFFF, 512 KB mirrored
localparam logic [4:0] SS_RGN_VDP2_CRAM = 5'd17; // 0x5F0_0000-0x5F7_FFFF, 4 KB mirrored
localparam logic [4:0] SS_RGN_VDP2_REG  = 5'd18; // 0x5F8_0000-0x5FB_FFFF, registers
localparam logic [4:0] SS_RGN_SCU       = 5'd19; // 0x5FE_0000-0x5FE_FFFF, SCU registers
localparam logic [4:0] SS_RGN_WRAMH     = 5'd20; // 0x600_0000-0x7FF_FFFF, 1 MB mirrored
// Not from ss_map: ss_cart's RAM, four regions of 1 MB, for ss_ddr
localparam logic [4:0] SS_RGN_CART      = 5'd21; // to 5'd24
/* verilator lint_on UNUSEDPARAM */
