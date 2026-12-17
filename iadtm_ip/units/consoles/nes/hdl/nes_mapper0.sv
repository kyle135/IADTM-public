// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  File:        nes_mapper0.sv
//  Module:      nes_mapper0
//  Description:
//      Mapper 0 (NROM). Reproduces the pre-cartridge-refactor PRG behavior exactly:
//      a single hardware-mirrored 16KB PRG bank visible at both $8000-$BFFF and
//      $C000-$FFFF (the CPU address's bit 14 is simply not connected to the ROM,
//      matching real NROM-128 wiring). PRG bank selection among a larger source
//      image (e.g. picking which 16KB half of a 32KB iNES image to expose) is
//      decided at ROM-conversion time by sw/nes_tools/nes_ines_to_cart.py, not here.
//---------------------------------------------------------------------------------------
`default_nettype none
`include "nes_ext_prg.svh"
module nes_mapper0
(   //--------------------------------------//-------------------------------------------
    // Global Signals                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire         i_clk,             // Clock input
    input  wire         i_rst_n,           // Active low reset input (unused by mapper 0)
    //--------------------------------------//-------------------------------------------
    // CPU Interface ($8000-$FFFF)          // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire  [13:0] i_cpu_prg_adr,      // CPU address, hardware-mirrored to 14 bits
    input  wire         i_cpu_wr,           // CPU write strobe (unused; mapper 0 has no registers)
    input  wire  [7:0]  i_cpu_wdat,         // CPU write data (unused)
    output logic [7:0]  o_cpu_prg_rdat      // PRG read data
    `NES_EXT_PRG_PORTS
);

    // i_rst_n/i_cpu_wr/i_cpu_wdat are unused on mapper 0: NROM has no bank-select
    // registers. Kept in the port list so nes_cart's mapper-select interface stays
    // identical across mappers as later phases add ones that do use them.

    nes_prg_banks #(
        .TOTAL_BYTES( 16384 ))
    u_prg_banks
    (   //-------------------------------------------//----------------------------------
        // Size & Descriptions
        //-------------------------------------------//----------------------------------
        .i_clk    ( i_clk          ),
        .i_rd_adr ( i_cpu_prg_adr  ),
        .o_rdat   ( o_cpu_prg_rdat ) `NES_EXT_PRG_CONN);

endmodule : nes_mapper0
`default_nettype wire
