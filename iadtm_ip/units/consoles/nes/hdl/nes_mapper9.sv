// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// File:        nes_mapper9.sv
// Module:      nes_mapper9
// Description: Mapper 9 (MMC2, PNROM: Punch-Out!!). The CPU side: the PRG bank, the four
//              4 KB CHR bank registers and mirroring. There are no bus conflicts.
//
//                $8000-$9FFF  8 KB PRG bank, chosen at $A000-$AFFF (bits 3-0)
//                $A000-$FFFF  the last three 8 KB PRG banks, fixed
//                $B000/$C000  CHR bank (bits 4-0) at PPU $0000 while latch 0 is $FD/$FE
//                $D000/$E000  CHR bank (bits 4-0) at PPU $1000 while latch 1 is $FD/$FE
//                $F000        bit 0: 0 vertical, 1 horizontal mirroring
//
//              The two latches follow the PPU's pattern fetches in order, so they are in
//              the renderer (nes_vga_bg_test), which picks from the four banks on o_mmc2.
//              Reference: nesdev.org/wiki/MMC2.
//---------------------------------------------------------------------------------------
`default_nettype none
`include "nes_ext_prg.svh"
`include "nes_cart_data.svh"
`include "nes_mmc2.svh"

module nes_mapper9
#(
    parameter int PRG_BANKS  = `NES_CART_PRG_BANKS,     // 16 KB banks (2 or more)
    parameter int ADDR_WIDTH = `NES_CART_PRG_ADDR_WIDTH
)(
    input  wire                     i_clk,
    input  wire                     i_rst_n,
    input  wire  [14:0]             i_cpu_prg_adr,      // CPU address, $8000-$FFFF
    input  wire                     i_cpu_wr,           // CPU write to $8000-$FFFF
    input  wire  [7:0]              i_cpu_wdat,
    output logic [7:0]              o_cpu_prg_rdat,
    output logic [1:0]              o_mirror_mode,      // MMC1 coding: 2 vertical, 3 horizontal
    output wire  [`NES_MMC2_W-1:0]  o_mmc2              // Active flag and CHR banks (nes_mmc2.svh)
    `NES_EXT_PRG_PORTS
);

    localparam int BANK_BITS = ADDR_WIDTH - 13;         // 8 KB banks

    logic [3:0] r_prg_bank;
    logic [4:0] r_chr_fd0;
    logic [4:0] r_chr_fe0;
    logic [4:0] r_chr_fd1;
    logic [4:0] r_chr_fe1;
    logic       r_mirror_h;
    logic [BANK_BITS-1:0]  w_bank;
    logic [ADDR_WIDTH-1:0] w_prg_adr;

    // $8000: the register. $A000, $C000, $E000: the third last, second last and last bank.
    // The image is a power of two, so those are all ones above the window's two bits.
    assign w_bank = (i_cpu_prg_adr[14:13] == 2'd0) ? BANK_BITS'(r_prg_bank)
                  : (~BANK_BITS'(3) | BANK_BITS'(i_cpu_prg_adr[14:13]));
    assign w_prg_adr     = {w_bank, i_cpu_prg_adr[12:0]};
    assign o_mirror_mode = {1'b1, r_mirror_h};
    assign o_mmc2        = {1'b1, r_chr_fe1, r_chr_fd1, r_chr_fe0, r_chr_fd0};

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_prg_bank <= 4'd0;
            r_chr_fd0  <= 5'd0;
            r_chr_fe0  <= 5'd0;
            r_chr_fd1  <= 5'd0;
            r_chr_fe1  <= 5'd0;
            r_mirror_h <= 1'b0;
        end else if (i_cpu_wr) begin
            case (i_cpu_prg_adr[14:12])
                3'd2:    r_prg_bank <= i_cpu_wdat[3:0];     // $A000
                3'd3:    r_chr_fd0  <= i_cpu_wdat[4:0];     // $B000
                3'd4:    r_chr_fe0  <= i_cpu_wdat[4:0];     // $C000
                3'd5:    r_chr_fd1  <= i_cpu_wdat[4:0];     // $D000
                3'd6:    r_chr_fe1  <= i_cpu_wdat[4:0];     // $E000
                3'd7:    r_mirror_h <= i_cpu_wdat[0];       // $F000
                default: ;                                  // $8000, $9000: nothing
            endcase
        end
    end

    nes_prg_banks #(
        .TOTAL_BYTES(PRG_BANKS * 16384),
        .ADDR_WIDTH (ADDR_WIDTH)
    ) u_prg_banks (
        .i_clk(i_clk), .i_rd_adr(w_prg_adr), .o_rdat(o_cpu_prg_rdat) `NES_EXT_PRG_CONN);

endmodule
`default_nettype wire
