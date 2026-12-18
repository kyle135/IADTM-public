// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// File:        nes_mapper1.sv
// Module:      nes_mapper1
// Description: Mapper 1 (MMC1) serial control and PRG mapping.
//              This module implements the CPU-visible MMC1 shift protocol and
//              all four PRG banking modes. CHR registers and mirroring control
//              are retained for the PPU cartridge path to consume next.
//---------------------------------------------------------------------------------------
`default_nettype none
`include "nes_ext_prg.svh"
`include "nes_cart_data.svh"

module nes_mapper1
#(
    parameter int PRG_BANKS  = `NES_CART_PRG_BANKS,
    parameter int ADDR_WIDTH = `NES_CART_PRG_ADDR_WIDTH,
    parameter int BANK_BITS  = (ADDR_WIDTH > 14) ? (ADDR_WIDTH - 14) : 1
)
(
    input  wire                    i_clk,
    input  wire                    i_rst_n,
    input  wire [14:0]             i_cpu_prg_adr,
    input  wire                    i_cpu_wr,
    input  wire [7:0]             i_cpu_wdat,
    output logic [7:0]             o_cpu_prg_rdat,
    output logic [4:0]             o_chr_bank0,
    output logic [4:0]             o_chr_bank1,
    output logic [1:0]             o_mirror_mode,
    output logic                   o_chr_4k_mode,
    output logic                   o_mapper1_active
    `NES_EXT_PRG_PORTS
);

    localparam logic [BANK_BITS-1:0] BANK_MASK = PRG_BANKS - 1;
    localparam logic [BANK_BITS-1:0] LAST_BANK = PRG_BANKS - 1;

    logic [4:0] r_shift;
    logic [2:0] r_shift_count;
    logic [4:0] r_control;
    logic [4:0] r_chr_bank0;
    logic [4:0] r_chr_bank1;
    logic [4:0] r_prg_bank;
    logic       r_wr_prev;                  // The last CPU cycle wrote $8000-$FFFF
    logic [ADDR_WIDTH-1:0] w_prg_adr;
    logic [BANK_BITS-1:0] w_bank;

    assign o_chr_bank0   = r_chr_bank0;
    assign o_chr_bank1   = r_chr_bank1;
    assign o_mirror_mode = r_control[1:0];
    assign o_chr_4k_mode = r_control[4];
    assign o_mapper1_active = 1'b1;

    always_comb begin
        if (r_control[3:2] <= 2'b01) begin
            if (ADDR_WIDTH == 15)
                w_prg_adr = i_cpu_prg_adr;
            else begin
                w_bank = (r_prg_bank & ~{{(BANK_BITS-1){1'b0}}, 1'b1}) |
                         i_cpu_prg_adr[14];
                w_prg_adr = {w_bank, i_cpu_prg_adr[13:0]};
            end
        end else if (r_control[3:2] == 2'b10) begin
            w_bank = i_cpu_prg_adr[14] ? (r_prg_bank[BANK_BITS-1:0] & BANK_MASK) : '0;
            w_prg_adr = {w_bank, i_cpu_prg_adr[13:0]};
        end else begin
            w_bank = i_cpu_prg_adr[14] ? LAST_BANK : (r_prg_bank[BANK_BITS-1:0] & BANK_MASK);
            w_prg_adr = {w_bank, i_cpu_prg_adr[13:0]};
        end
    end

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_shift    <= 5'b10000;
            r_shift_count <= 3'd0;
            r_control  <= 5'b01100;
            r_chr_bank0 <= 5'd0;
            r_chr_bank1 <= 5'd0;
            r_prg_bank  <= 5'd0;
        end else if (i_cpu_wr && r_wr_prev) begin
            // The MMC1 ignores a write on the cycle after another: of a read-modify-write's
            // two writes (the unmodified byte, then the result) only the first is taken
            // (games reset the shift register with INC $8000-$FFFF on $FF).
        end else if (i_cpu_wr) begin
            if (i_cpu_wdat[7]) begin
                r_shift   <= 5'b10000;
                r_shift_count <= 3'd0;
                r_control <= r_control | 5'b01100;
            end else if (r_shift_count == 3'd4) begin
                r_shift <= 5'b10000;
                r_shift_count <= 3'd0;
                case (i_cpu_prg_adr[14:13])
                    2'b00: r_control   <= {i_cpu_wdat[0], r_shift[4:1]};
                    2'b01: r_chr_bank0 <= {i_cpu_wdat[0], r_shift[4:1]};
                    2'b10: r_chr_bank1 <= {i_cpu_wdat[0], r_shift[4:1]};
                    default: r_prg_bank <= {i_cpu_wdat[0], r_shift[4:1]};
                endcase
            end else begin
                r_shift <= {i_cpu_wdat[0], r_shift[4:1]};
                r_shift_count <= r_shift_count + 3'd1;
            end
        end
    end

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) r_wr_prev <= 1'b0;
        else          r_wr_prev <= i_cpu_wr;
    end

    nes_prg_banks #(
        .TOTAL_BYTES(PRG_BANKS * 16384),
        .ADDR_WIDTH (ADDR_WIDTH)
    ) u_prg_banks (
        .i_clk   (i_clk),
        .i_rd_adr(w_prg_adr),
        .o_rdat  (o_cpu_prg_rdat) `NES_EXT_PRG_CONN);

endmodule
`default_nettype wire