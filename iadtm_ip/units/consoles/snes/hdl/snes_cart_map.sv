//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        snes_cart_map.sv
//  Module:      snes_cart_map
//  Description:
//      Cartridge address decode for the two common boards, from the 24-bit A-bus address of
//      snes. It is combinational, so a memory behind it sees the address as soon as the bus
//      does. Areas that snes claims for itself (WRAM, the B-bus, on-chip registers) never
//      reach the cartridge, so only the cartridge's own areas are decoded:
//        LoROM  ROM   $00-$7D,$80-$FF:$8000-$FFFF and $40-$6F,$C0-$EF:$0000-$7FFF,
//                     byte {bank[6:0], A[14:0]}
//               SRAM  $70-$7D,$F0-$FF:$0000-$7FFF, byte {bank[1:0], A[14:0]}
//        HiROM  ROM   $40-$7D,$C0-$FF:$0000-$FFFF and $00-$3F,$80-$BF:$8000-$FFFF,
//                     byte {bank[5:0], A[15:0]}
//               SRAM  $20-$3F,$A0-$BF:$6000-$7FFF, byte {bank[3:0], A[12:0]}
//      SRAM is decoded up to 128 KB, more than any of these boards carries.
//      Addresses are masked to the sizes given, so a smaller ROM or SRAM repeats through its
//      area. ROM sizes that are not a power of two are left to the loader, which pads them
//      by repeating their end, as the cartridges' own decoding does.
//
//  Date:        2026-11-08
//---------------------------------------------------------------------------------------
`default_nettype none
module snes_cart_map
(   //------------------------------------------//---------------------------------------
    // Inputs                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [23:0]   i_adr,                // A-bus address
    input  wire           i_hirom,              // 1 for HiROM, 0 for LoROM
    input  wire  [21:0]   i_rom_mask,           // ROM bytes - 1, a power of two - 1
    input  wire           i_sram_en,            // The cartridge has SRAM
    input  wire  [16:0]   i_sram_mask,          // SRAM bytes - 1, a power of two - 1
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_rom_sel,            // The address is in ROM
    output logic [21:0]   o_rom_adr,            // ROM byte
    output logic          o_sram_sel,           // The address is in SRAM
    output logic [16:0]   o_sram_adr            // SRAM byte
);

    //-----------------------------------------------------------------------------------
    //  Local nets
    //-----------------------------------------------------------------------------------
    // Wire / connectivity signals
    wire  [6:0]  w_bank;                        // Bank without the $80 mirror bit
    wire         w_a15;
    wire         w_wram_bank;                   // $7E and $7F
    wire         w_lo_rom;
    wire         w_lo_sram;
    wire         w_hi_rom;
    wire         w_hi_sram;
    // verilator lint_off UNUSEDSIGNAL
    wire         w_mirror;                      // Bank bit 7 only mirrors
    // verilator lint_on UNUSEDSIGNAL

    //-----------------------------------------------------------------------------------
    //  Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_mirror    = i_adr[23];
    assign w_bank      = i_adr[22:16];
    assign w_a15       = i_adr[15];
    assign w_wram_bank = (i_adr[23:17] == 7'b0111111);    // Not $FE/$FF, which are ROM
    // LoROM: the upper half of every bank, and the lower half of $40-$6F
    assign w_lo_rom    = !w_wram_bank && (w_a15 || (w_bank[6] && (w_bank[5:4] != 2'b11)));
    assign w_lo_sram   = !w_wram_bank && !w_a15 && (w_bank[6:4] == 3'b111);
    // HiROM: all of $40-$7D, and the upper half of $00-$3F
    assign w_hi_rom    = !w_wram_bank && (w_bank[6] || w_a15);
    assign w_hi_sram   = (w_bank[6:5] == 2'b01) && (i_adr[15:13] == 3'b011);

    assign o_rom_sel  = i_hirom ? w_hi_rom : w_lo_rom;
    assign o_rom_adr  = (i_hirom ? {w_bank[5:0], i_adr[15:0]} : {w_bank, i_adr[14:0]}) & i_rom_mask;
    assign o_sram_sel = i_sram_en && (i_hirom ? w_hi_sram : w_lo_sram);
    // Up to 128 KB: the bank bits above that only repeat it
    assign o_sram_adr = (i_hirom ? {w_bank[3:0], i_adr[12:0]} : {w_bank[1:0], i_adr[14:0]}) & i_sram_mask;

endmodule : snes_cart_map
`default_nettype wire
