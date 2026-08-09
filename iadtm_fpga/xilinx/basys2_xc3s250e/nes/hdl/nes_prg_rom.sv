//---------------------------------------------------------------------------------------
//  File:        nes_prg_rom.sv
//  Module:      nes_prg_rom
//  Description:
//      PRG ROM wrapper for NES CPU map.
//      The ROM content comes from the auto-generated SVH case table.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

`include "nes_prg_rom_data.svh"

module nes_prg_rom (
    input  wire [13:0] i_addr,
    output logic [7:0] o_rdata
);

`ifndef XILINX_ISE
    (* ramstyle = "M9K" *) logic [7:0] r_prg_mem [0:16383];
`endif

    function logic [7:0] f_prg_rom_byte(input logic [14:0] i_byte_addr);
        begin
            f_prg_rom_byte = 8'hEA;
            case (i_byte_addr)
                `NES_PRG_ROM_CASE_ITEMS
                default: f_prg_rom_byte = 8'hEA;
            endcase
        end
    endfunction

`ifdef XILINX_ISE
    always_comb begin
        o_rdata = f_prg_rom_byte({1'b1, i_addr});
    end
`else
    initial begin : PRG_ROM_INIT
        // Split loops to avoid Quartus elaboration limits on loop trip counts.
        // ROM case items are emitted in the 0x4000..0x7FFF CPU-offset space for
        // the fixed upper PRG bank. Populate 16KB memory from that half so
        // reset vectors (0x7FFC/0x7FFD) map to mem[16'h3FFC/16'h3FFD].
        for (int idx = 0; idx < 4096; idx = idx + 1)
            r_prg_mem[idx] = f_prg_rom_byte({1'b1, idx[13:0]});
        for (int idx = 4096; idx < 8192; idx = idx + 1)
            r_prg_mem[idx] = f_prg_rom_byte({1'b1, idx[13:0]});
        for (int idx = 8192; idx < 12288; idx = idx + 1)
            r_prg_mem[idx] = f_prg_rom_byte({1'b1, idx[13:0]});
        for (int idx = 12288; idx < 16384; idx = idx + 1)
            r_prg_mem[idx] = f_prg_rom_byte({1'b1, idx[13:0]});
    end

    always_comb begin
        o_rdata = r_prg_mem[i_addr];
    end
`endif

endmodule
