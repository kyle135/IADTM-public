// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// File:        nes_mapper7.sv
// Module:      nes_mapper7
// Description: Mapper 7 (AxROM). CPU writes select a 32 KB PRG bank; the write
//              data bit 4 selects one-screen lower or upper nametable mirroring.
//---------------------------------------------------------------------------------------
`default_nettype none
`include "nes_ext_prg.svh"
`include "nes_cart_data.svh"

module nes_mapper7
#(
    parameter int PRG_BANKS  = `NES_CART_PRG_BANKS,
    parameter int ADDR_WIDTH = `NES_CART_PRG_ADDR_WIDTH
)(
    input  wire                    i_clk,
    input  wire                    i_rst_n,
    input  wire [14:0]             i_cpu_prg_adr,
    input  wire                    i_cpu_wr,
    input  wire [7:0]              i_cpu_wdat,
    output logic [7:0]              o_cpu_prg_rdat,
    output logic [1:0]              o_mirror_mode,
    output logic                    o_mapper7_active
    `NES_EXT_PRG_PORTS
);

    localparam int BANK_BITS = (ADDR_WIDTH > 15) ? (ADDR_WIDTH - 15) : 1;
    localparam int BANK_MASK_VALUE = (PRG_BANKS / 2) - 1;
    localparam logic [BANK_BITS-1:0] BANK_MASK = BANK_MASK_VALUE[BANK_BITS-1:0];

    logic [4:0] r_control;
    logic [BANK_BITS-1:0] w_bank;
    logic [ADDR_WIDTH-1:0] w_prg_adr;

    assign w_bank = r_control[BANK_BITS-1:0] & BANK_MASK;
    assign w_prg_adr = {w_bank, i_cpu_prg_adr[14:0]};
    assign o_mirror_mode = r_control[4] ? 2'b01 : 2'b00;
    assign o_mapper7_active = 1'b1;

    always_ff @(posedge i_clk) begin
        if (!i_rst_n)
            r_control <= 5'd0;
        else if (i_cpu_wr)
            r_control <= i_cpu_wdat[4:0] & o_cpu_prg_rdat[4:0];
    end

    nes_prg_banks #(
        .TOTAL_BYTES(PRG_BANKS * 16384),
        .ADDR_WIDTH (ADDR_WIDTH)
    ) u_prg_banks (
        .i_clk(i_clk), .i_rd_adr(w_prg_adr), .o_rdat(o_cpu_prg_rdat) `NES_EXT_PRG_CONN);

endmodule
`default_nettype wire
