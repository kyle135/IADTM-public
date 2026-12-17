// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// File:        nes_mapper3.sv
// Module:      nes_mapper3
// Description: Mapper 3 (CNROM). NROM-style PRG with an 8 KB CHR bank selected
//              by any CPU write in the cartridge address range.
//---------------------------------------------------------------------------------------
`default_nettype none
`include "nes_ext_prg.svh"
`include "nes_cart_data.svh"

module nes_mapper3
#(
    parameter int PRG_BANKS  = `NES_CART_PRG_BANKS,
    parameter int ADDR_WIDTH = `NES_CART_PRG_ADDR_WIDTH
)(
    input  wire                    i_clk,
    input  wire                    i_rst_n,
    input  wire [14:0]             i_cpu_prg_adr,
    input  wire                    i_cpu_wr,
    input  wire [7:0]              i_cpu_wdat,
    output logic [7:0]             o_cpu_prg_rdat,
    output logic [4:0]             o_chr_bank,
    output logic                  o_mapper3_active
    `NES_EXT_PRG_PORTS
);

    logic [4:0] r_chr_bank;
    logic [ADDR_WIDTH-1:0] w_prg_adr;

    assign o_chr_bank = r_chr_bank;
    assign o_mapper3_active = 1'b1;
    assign w_prg_adr = (PRG_BANKS == 1) ? i_cpu_prg_adr[13:0] :
                       i_cpu_prg_adr[14:0];

    always_ff @(posedge i_clk) begin
        if (!i_rst_n)
            r_chr_bank <= 5'd0;
        else if (i_cpu_wr)
            r_chr_bank <= i_cpu_wdat[4:0] & o_cpu_prg_rdat[4:0];
    end

    nes_prg_banks #(
        .TOTAL_BYTES(PRG_BANKS * 16384),
        .ADDR_WIDTH (ADDR_WIDTH)
    ) u_prg_banks (
        .i_clk(i_clk), .i_rd_adr(w_prg_adr), .o_rdat(o_cpu_prg_rdat) `NES_EXT_PRG_CONN);

endmodule
`default_nettype wire