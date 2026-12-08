//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        nes_mapper5.sv
//  Module:      nes_mapper5
//  Description:
//      Nintendo MMC5 (iNES mapper 5, ExROM boards), the CPU side. Per the NESdev wiki
//      (MMC5 page, read 2026-12-05):
//        - PRG: $5100 modes 0-3 (32 KB, 16+16, 16+8+8, 8 KB x 4) over $5114-$5117; bit 7
//          of $5114-$5116 picks ROM (1) or RAM (0); $5117 is ROM only; $6000-$7FFF is
//          RAM bank $5113. Reset: mode 3, $5117 = $FF. RAM writes need $5102 = %10 and
//          $5103 = %01. WRAM_BYTES of RAM (8 KB here: EKROM; ELROM boards simply never
//          enable it), banks wrapping within it.
//        - CHR: $5101 modes and the sprite ($5120-$5127) and background ($5128-$512B)
//          sets, each stored with $5130's two bits on top when written. The renderer
//          forms the addresses from the state bus (nes_mmc5.svh).
//        - Nametables: $5105 quadrant map, $5106/$5107 fill, $5104 ExRAM mode. The 1 KB
//          ExRAM itself lives in the renderer beside CIRAM (it is read every pixel);
//          CPU $5C00-$5FFF writes go there through o_exram_wr, reads come back on
//          i_exram_rdat (modes 2 and 3; modes 0 and 1 read as open bus).
//        - Scanline IRQ: $5203 compare, $5204 enable / pending / in-frame. The core has
//          no PPU bus to snoop, so a "scanline detection" is a new 2C02 scanline 0-239
//          while rendering is enabled (i_ppu_scanline from nes_2c02_timing): the first
//          after the in-frame flag clears sets it and zeroes the counter, each later
//          one counts up and sets pending when the counter equals $5203. In-frame
//          clears from scanline 240 on, with rendering off, and on an NMI vector read
//          ($FFFA/$FFFB), which also acknowledges. Reading $5204 acknowledges.
//        - $5205/$5206 multiplier.
//      Not modelled: vertical split ($5200-$5202), expansion audio ($5000-$5015), the
//      ExRAM "writes only while rendering" rule in modes 0/1 (writes are always taken).
//  Date:        2026-12-05
//---------------------------------------------------------------------------------------
`default_nettype none
`include "nes_ext_prg.svh"
`include "nes_cart_data.svh"
`include "nes_mmc5.svh"
module nes_mapper5
#(
    parameter int PRG_BANKS  = `NES_CART_PRG_BANKS,      // 16 KB units
    parameter int ADDR_WIDTH = `NES_CART_PRG_ADDR_WIDTH,
    parameter int WRAM_BYTES = 8192
)(
    input  wire                    i_clk,               // CPU clock
    input  wire                    i_rst_n,
    input  wire [15:0]             i_cpu_adr,
    input  wire                    i_cpu_wr,
    input  wire                    i_cpu_rd,            // A CPU read cycle (not DMA)
    input  wire [7:0]              i_cpu_wdat,
    output logic [7:0]             o_cpu_rdat,
    output logic                   o_cpu_sel,           // The mapper drives this read
    input  wire [8:0]              i_ppu_scanline,      // 2C02 scanline (0-261)
    input  wire                    i_ppu_rendering,     // PPUMASK bit 3 or 4
    input  wire [7:0]              i_exram_rdat,        // ExRAM byte at i_cpu_adr[9:0]
    output wire                    o_exram_wr,          // Write i_cpu_wdat to ExRAM
    output logic [`NES_MMC5_W-1:0] o_mmc5,              // State bus (nes_mmc5.svh)
    output wire                    o_irq_n
    `NES_EXT_PRG_PORTS
);

    localparam int PRG_8K_BANKS = PRG_BANKS * 2;
    localparam int BANK_BITS    = (ADDR_WIDTH > 13) ? (ADDR_WIDTH - 13) : 1;
    localparam logic [6:0] BANK_MASK = 7'(PRG_8K_BANKS - 1);
    localparam int WRAM_AW      = $clog2(WRAM_BYTES);
    localparam logic [3:0] WRAM_BANK_MASK = 4'((WRAM_BYTES / 8192) - 1);

    //-----------------------------------------------------------------------------------
    // Registers
    //-----------------------------------------------------------------------------------
    logic [1:0]  r_prg_mode, r_chr_mode, r_exram_mode, r_chr_hi, r_fill_attr;
    logic [1:0]  r_ram_prot1, r_ram_prot2;
    logic [7:0]  r_nt_map, r_fill_tile, r_irq_cmp, r_mul_a, r_mul_b;
    logic [7:0]  r_prg [0:4];                           // $5113-$5117
    logic [9:0]  r_chr [0:11];                          // $5120-$512B
    logic        r_last_b, r_irq_en, r_irq_pend, r_in_frame;
    logic [7:0]  r_line_cnt;
    logic [8:0]  r_sl_q;
    logic [7:0]  r_wram [0:WRAM_BYTES-1];

    wire         w_reg_wr = i_cpu_wr && (i_cpu_adr[15:12] == 4'h5);
    wire  [15:0] w_mul    = r_mul_a * r_mul_b;

    //-----------------------------------------------------------------------------------
    // PRG windows: which register, ROM or RAM, and the 8 KB bank
    //-----------------------------------------------------------------------------------
    logic [6:0]  c_bank;                                // 8 KB bank (ROM) or RAM page
    logic        c_is_ram;
    always_comb begin
        c_is_ram = 1'b0;
        c_bank   = 7'd0;
        if (i_cpu_adr[15:13] == 3'b011) begin           // $6000-$7FFF: RAM $5113
            c_is_ram = 1'b1;
            c_bank   = {3'b000, r_prg[0][3:0]};
        end else begin
            case (r_prg_mode)
                2'd0: c_bank = {r_prg[4][6:2], i_cpu_adr[14:13]};
                2'd1: if (!i_cpu_adr[14]) begin
                          c_is_ram = !r_prg[2][7]; c_bank = {r_prg[2][6:1], i_cpu_adr[13]};
                      end else
                          c_bank = {r_prg[4][6:1], i_cpu_adr[13]};
                2'd2: if (!i_cpu_adr[14]) begin
                          c_is_ram = !r_prg[2][7]; c_bank = {r_prg[2][6:1], i_cpu_adr[13]};
                      end else if (!i_cpu_adr[13]) begin
                          c_is_ram = !r_prg[3][7]; c_bank = r_prg[3][6:0];
                      end else
                          c_bank = r_prg[4][6:0];
                default: case (i_cpu_adr[14:13])
                          2'd0: begin c_is_ram = !r_prg[1][7]; c_bank = r_prg[1][6:0]; end
                          2'd1: begin c_is_ram = !r_prg[2][7]; c_bank = r_prg[2][6:0]; end
                          2'd2: begin c_is_ram = !r_prg[3][7]; c_bank = r_prg[3][6:0]; end
                          default: c_bank = r_prg[4][6:0];
                      endcase
            endcase
        end
    end

    wire  [6:0]            w_rom_bank = c_bank & BANK_MASK;
    wire  [ADDR_WIDTH-1:0] w_rom_adr  = ADDR_WIDTH'({w_rom_bank, i_cpu_adr[12:0]});
    wire  [3:0]            w_ram_bank = c_bank[3:0] & WRAM_BANK_MASK;
    wire  [WRAM_AW-1:0]    w_ram_adr  = WRAM_AW'({w_ram_bank, i_cpu_adr[12:0]});
    wire  [7:0]            w_rom_rdat;
    wire  [7:0]            w_ram_rdat = r_wram[w_ram_adr];
    wire                   w_ram_wr_ok = (r_ram_prot1 == 2'b10) && (r_ram_prot2 == 2'b01);
    wire                   w_prg_sel  = (i_cpu_adr[15:13] == 3'b011) || i_cpu_adr[15];

    nes_prg_banks #(
        .TOTAL_BYTES ( PRG_BANKS * 16384 ),
        .ADDR_WIDTH  ( ADDR_WIDTH        )
    ) u_prg_banks (
        .i_clk    ( i_clk      ),
        .i_rd_adr ( w_rom_adr  ),
        .o_rdat   ( w_rom_rdat ) `NES_EXT_PRG_CONN);

    //-----------------------------------------------------------------------------------
    // CPU reads
    //-----------------------------------------------------------------------------------
    always_comb begin
        o_cpu_sel  = 1'b0;
        o_cpu_rdat = 8'h00;
        if (i_cpu_adr[15:13] == 3'b011 || i_cpu_adr[15]) begin
            o_cpu_sel  = 1'b1;
            o_cpu_rdat = c_is_ram ? w_ram_rdat : w_rom_rdat;
        end else if (i_cpu_adr == 16'h5204) begin
            o_cpu_sel  = 1'b1;
            o_cpu_rdat = {r_irq_pend, r_in_frame, 6'd0};
        end else if (i_cpu_adr == 16'h5205) begin
            o_cpu_sel  = 1'b1;
            o_cpu_rdat = w_mul[7:0];
        end else if (i_cpu_adr == 16'h5206) begin
            o_cpu_sel  = 1'b1;
            o_cpu_rdat = w_mul[15:8];
        end else if (i_cpu_adr[15:10] == 6'b010111 && r_exram_mode[1]) begin
            o_cpu_sel  = 1'b1;                          // $5C00-$5FFF in modes 2 and 3
            o_cpu_rdat = i_exram_rdat;
        end
    end

    assign o_exram_wr = i_cpu_wr && (i_cpu_adr[15:10] == 6'b010111) && (r_exram_mode != 2'd3);
    assign o_irq_n    = !(r_irq_pend && r_irq_en);

    //-----------------------------------------------------------------------------------
    // State bus to the renderer
    //-----------------------------------------------------------------------------------
    always_comb begin
        o_mmc5 = '0;
        o_mmc5[`NES_MMC5_ACTIVE]     = 1'b1;
        o_mmc5[`NES_MMC5_CHR_MODE]   = r_chr_mode;
        o_mmc5[`NES_MMC5_LAST_B]     = r_last_b;
        o_mmc5[`NES_MMC5_NT_MAP]     = r_nt_map;
        o_mmc5[`NES_MMC5_FILL_TILE]  = r_fill_tile;
        o_mmc5[`NES_MMC5_FILL_ATTR]  = r_fill_attr;
        o_mmc5[`NES_MMC5_EXRAM_MODE] = r_exram_mode;
        o_mmc5[`NES_MMC5_CHR_HI]     = r_chr_hi;
        for (int k = 0; k < 12; k++)
            o_mmc5[`NES_MMC5_BANK_LSB + 10*k +: 10] = r_chr[k];
    end

    //-----------------------------------------------------------------------------------
    // Register writes, PRG RAM and the scanline IRQ
    //-----------------------------------------------------------------------------------
    wire  w_new_line = (i_ppu_scanline != r_sl_q);
    wire  w_visible  = (i_ppu_scanline < 9'd240);
    wire  w_nmi_vec  = i_cpu_rd && ((i_cpu_adr == 16'hFFFA) || (i_cpu_adr == 16'hFFFB));

    always_ff @(posedge i_clk) begin
        if (i_cpu_wr && w_prg_sel && c_is_ram && w_ram_wr_ok)
            r_wram[w_ram_adr] <= i_cpu_wdat;
    end

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_prg_mode <= 2'd3;  r_chr_mode <= 2'd3;  r_exram_mode <= 2'd3;
            r_chr_hi   <= 2'd0;  r_fill_attr <= 2'd0;
            r_ram_prot1 <= 2'b01; r_ram_prot2 <= 2'b10;
            r_nt_map <= 8'h00; r_fill_tile <= 8'h00; r_irq_cmp <= 8'h00;
            r_mul_a  <= 8'hFF; r_mul_b <= 8'hFF;
            r_prg[0] <= 8'h00; r_prg[1] <= 8'hFF; r_prg[2] <= 8'hFF; r_prg[3] <= 8'hFF;
            r_prg[4] <= 8'hFF;
            for (int k = 0; k < 12; k++) r_chr[k] <= 10'(k);
            r_last_b <= 1'b0; r_irq_en <= 1'b0; r_irq_pend <= 1'b0; r_in_frame <= 1'b0;
            r_line_cnt <= 8'd0; r_sl_q <= 9'd0;
        end else begin
            // Scanline detection and the in-frame flag
            r_sl_q <= i_ppu_scanline;
            if (!i_ppu_rendering || !w_visible) begin
                if (r_in_frame) r_irq_pend <= 1'b0;     // Scanline 240/241: acknowledge
                r_in_frame <= 1'b0;
            end else if (w_new_line) begin
                if (!r_in_frame) begin
                    r_in_frame <= 1'b1;
                    r_line_cnt <= 8'd0;
                    r_irq_pend <= 1'b0;                 // Scanline 0 detection acknowledges
                end else begin
                    r_line_cnt <= r_line_cnt + 8'd1;
                    if ((r_line_cnt + 8'd1) == r_irq_cmp && r_irq_cmp != 8'd0)
                        r_irq_pend <= 1'b1;
                end
            end
            if (w_nmi_vec) begin
                r_in_frame <= 1'b0;
                r_irq_pend <= 1'b0;
            end
            if (i_cpu_rd && i_cpu_adr == 16'h5204)
                r_irq_pend <= 1'b0;

            if (w_reg_wr) begin
                case (i_cpu_adr[11:0])
                    12'h100: r_prg_mode   <= i_cpu_wdat[1:0];
                    12'h101: r_chr_mode   <= i_cpu_wdat[1:0];
                    12'h102: r_ram_prot1  <= i_cpu_wdat[1:0];
                    12'h103: r_ram_prot2  <= i_cpu_wdat[1:0];
                    12'h104: r_exram_mode <= i_cpu_wdat[1:0];
                    12'h105: r_nt_map     <= i_cpu_wdat;
                    12'h106: r_fill_tile  <= i_cpu_wdat;
                    12'h107: r_fill_attr  <= i_cpu_wdat[1:0];
                    12'h113: r_prg[0]     <= i_cpu_wdat;
                    12'h114: r_prg[1]     <= i_cpu_wdat;
                    12'h115: r_prg[2]     <= i_cpu_wdat;
                    12'h116: r_prg[3]     <= i_cpu_wdat;
                    12'h117: r_prg[4]     <= i_cpu_wdat;
                    12'h130: r_chr_hi     <= i_cpu_wdat[1:0];
                    12'h203: r_irq_cmp    <= i_cpu_wdat;
                    12'h204: r_irq_en     <= i_cpu_wdat[7];
                    12'h205: r_mul_a      <= i_cpu_wdat;
                    12'h206: r_mul_b      <= i_cpu_wdat;
                    default: ;
                endcase
                if (i_cpu_adr[11:4] == 8'h12 && i_cpu_adr[3:0] <= 4'hB) begin
                    r_chr[i_cpu_adr[3:0]] <= {r_chr_hi, i_cpu_wdat};
                    r_last_b <= i_cpu_adr[3];
                end
            end
        end
    end

endmodule : nes_mapper5
`default_nettype wire
