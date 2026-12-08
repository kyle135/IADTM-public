//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ml505_boot_rom.sv
//  Module:      ml505_boot_rom
//  Description:
//      Read-only AHB-Lite slave for the ML505 boot ROM, loaded from HEX_FILE. The
//      word is read on the clock edge that accepts the address phase, so HRDATA is
//      valid in the data phase and HREADY is always 1, the same timing as
//      mips32_1x2's boot_rom_ahb. That module reads the array asynchronously from an
//      address register with an asynchronous reset, which XST 14.7 builds from LUTs;
//      this clocked read with no reset maps onto block RAM.
//
//  Date:        2026-11-25
//---------------------------------------------------------------------------------------
`default_nettype none
module ml505_boot_rom
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer DEPTH_WORDS = 4096,       // ROM size in 32-bit words (power of two)
    parameter integer AW          = 12,         // log2(DEPTH_WORDS)
    parameter         HEX_FILE    = "boot_rom.hex" // $readmemh image (must fill the ROM for XST)
)  (//------------------------------------------//---------------------------------------
    // AHB-Lite slave                           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            clk,                 // Clock
    input  wire            HSEL,                // Slave select
    input  wire [1:0]      HTRANS,              // Transfer type
    input  wire [31:0]     HADDR,               // Byte address
    output reg  [31:0]     HRDATA,              // Read data (data phase)
    output wire            HREADY               // Always 1
);

    reg [31:0] r_rom [0:DEPTH_WORDS-1];

    initial $readmemh(HEX_FILE, r_rom);

    assign HREADY = 1'b1;

    always @(posedge clk)
        if (HSEL && HTRANS[1])
            HRDATA <= r_rom[HADDR[AW+1:2]];

endmodule : ml505_boot_rom
`default_nettype wire
