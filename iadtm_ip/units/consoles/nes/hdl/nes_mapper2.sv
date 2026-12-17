// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  File:        nes_mapper2.sv
//  Module:      nes_mapper2
//  Description:
//      Mapper 2 (UxROM). CPU writes to $8000-$FFFF select the 16KB bank visible at
//      $8000-$BFFF. The final 16KB PRG bank is fixed at $C000-$FFFF.
//---------------------------------------------------------------------------------------
`default_nettype none
`include "nes_ext_prg.svh"
`include "nes_cart_data.svh"
module nes_mapper2
#(
    parameter int PRG_BANKS  = `NES_CART_PRG_BANKS,
    parameter int ADDR_WIDTH = `NES_CART_PRG_ADDR_WIDTH,
    parameter int BANK_BITS  = (ADDR_WIDTH > 14) ? (ADDR_WIDTH - 14) : 1
)
(   //--------------------------------------//-------------------------------------------
    // Global Signals                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire                    i_clk,             // Clock input
    input  wire                    i_rst_n,           // Active low reset input
    //--------------------------------------//-------------------------------------------
    // CPU Interface ($8000-$FFFF)          // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire [14:0]             i_cpu_prg_adr,     // CPU PRG-window offset
    input  wire                    i_cpu_wr,          // Mapper register write strobe
    input  wire [ 7:0]             i_cpu_wdat,        // Mapper register write data
    output logic [ 7:0]            o_cpu_prg_rdat     // PRG read data
    `NES_EXT_PRG_PORTS
);

    localparam logic [BANK_BITS-1:0] BANK_MASK  = PRG_BANKS - 1;
    localparam logic [BANK_BITS-1:0] FIXED_BANK = PRG_BANKS - 1;

    logic [3:0]             r_bank_sel;
    logic [BANK_BITS-1:0]   w_switch_bank;
    logic [ADDR_WIDTH-1:0]  w_prg_adr;

    assign w_switch_bank = r_bank_sel[BANK_BITS-1:0] & BANK_MASK;
    assign w_prg_adr = i_cpu_prg_adr[14] ? {FIXED_BANK, i_cpu_prg_adr[13:0]} :
                                           {w_switch_bank, i_cpu_prg_adr[13:0]};

    always_ff @(posedge i_clk) begin
        if (!i_rst_n)
            r_bank_sel <= 4'h0;
        else if (i_cpu_wr)
            r_bank_sel <= i_cpu_wdat[3:0] & o_cpu_prg_rdat[3:0];
    end

    nes_prg_banks #(
        .TOTAL_BYTES(PRG_BANKS * 16384),
        .ADDR_WIDTH (ADDR_WIDTH)
    ) u_prg_banks (
        .i_clk   (i_clk),
        .i_rd_adr(w_prg_adr),
        .o_rdat  (o_cpu_prg_rdat) `NES_EXT_PRG_CONN);

endmodule : nes_mapper2
`default_nettype wire