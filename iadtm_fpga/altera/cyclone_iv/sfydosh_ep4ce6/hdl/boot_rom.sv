//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        boot_rom.sv
//  Module:      boot_rom
//  Description:
//      Byte-wide synchronous boot ROM for the rzrd 6502 SoC. Holds the
//      $C000-$FFFF image (EhBASIC + SoC monitor, or the smoke-test loop).
//
//      The 6502 core consumes read data combinationally within its bus cycle,
//      so this ROM is clocked at i_clk (50 MHz, 2x the 25 MHz CPU clock): a
//      read issued at the CPU cycle edge has its registered output valid by
//      mid-cycle, i.e. it presents as same-cycle data to the core. Maps onto a
//      Cyclone-IV M9K / PolarFire LSRAM block (initialised, read-only use).
//
//      INIT_FILE is a $readmemh byte image where line/address 0 == $C000.
//      Generate it with sw/bin2mem.py:  bin2mem.py rom.bin --base 0xC000 --hex ...
//
//  Date:        2026-06-18
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module boot_rom
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer AW        = 14,           // Address width (14 => 16 KB, $C000-$FFFF)
    parameter         INIT_FILE = "../sw/ehbasic/ehbasic_sdram.hex"   // $readmemh byte image; index 0 == $C000
)  (//------------------------------------------//---------------------------------------
    // Ports                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Read clock (run at 2x the CPU clock)
    input  wire [AW-1:0]  i_adr,                // Byte address within the ROM window
    output logic [ 7:0]   o_dat                 // Registered read data
);

    //-----------------------------------------------------------------------------------
    // Memory array + initialisation
    //-----------------------------------------------------------------------------------
    (* rom_style = "block", ram_style = "block" *)
    reg [7:0] r_rom [0:(1<<AW)-1];

    initial begin
        // Size the empty-string constant to the parameter width so the compare is
        // well-defined: $bits(INIT_FILE)'(0) is the zero-extension of "", giving the
        // same truth value (false only when INIT_FILE is the empty string).
        if (INIT_FILE != $bits(INIT_FILE)'(0))
            $readmemh(INIT_FILE, r_rom);
    end

    //-----------------------------------------------------------------------------------
    // Registered read
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk)
        o_dat <= r_rom[i_adr];

endmodule : boot_rom
`default_nettype wire
