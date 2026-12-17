// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  File:        nes_ext_prg.svh
//  Description:
//      Optional external PRG ROM. A board whose cartridge PRG ROM does not fit in the
//      FPGA defines NES_EXTERNAL_PRG; nes_prg_banks then drives the PRG byte address
//      (after mapper banking) on o_ext_prg_adr and returns i_ext_prg_rdat as its read
//      data, and these macros carry the two signals up through every level to the
//      nes top (nes, nes_cpu_map, nes_cart, nes_mapperN, nes_prg_banks). The data is
//      read combinationally as before: it must be valid by the next CPU clock edge,
//      about 14 system clocks after the address changes. Without NES_EXTERNAL_PRG the
//      macros are empty and nothing changes.
//---------------------------------------------------------------------------------------
`ifndef NES_EXT_PRG_SVH
`define NES_EXT_PRG_SVH
`ifdef NES_EXTERNAL_PRG
`define NES_EXT_PRG_PORTS , output wire [19:0] o_ext_prg_adr, input wire [7:0] i_ext_prg_rdat
`define NES_EXT_PRG_CONN  , .o_ext_prg_adr(o_ext_prg_adr), .i_ext_prg_rdat(i_ext_prg_rdat)
`else
`define NES_EXT_PRG_PORTS
`define NES_EXT_PRG_CONN
`endif
`endif
