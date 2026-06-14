//---------------------------------------------------------------------------------------
//  File:        nes_ppu_regs.sv
//  Module:      nes_ppu_regs
//  Description:
//      Basic CPU-visible PPU register bank skeleton for NES integration.
//      Implements register decode and latch behavior for CPU addresses
//      $2000-$2007 (mirrored externally by CPU map).
//---------------------------------------------------------------------------------------
`default_nettype none
module nes_ppu_regs (
    input  wire       i_clk,
    input  wire       i_rstn,
    input  wire       i_cpu_rd,
    input  wire       i_cpu_wr,
    input  wire [2:0] i_cpu_reg_addr,
    input  wire [7:0] i_cpu_wdata,
    input  wire       i_ppu_vblank,
    input  wire [7:0] i_ppu_data_in,
    output logic [7:0] o_cpu_rdata,
    output logic      o_nmi_n,
    output logic [7:0] o_ppu_ctrl,
    output logic [7:0] o_ppu_mask,
    output logic [7:0] o_oam_addr,
    output logic [7:0] o_oam_data,
    output logic [7:0] o_ppu_scroll_x,
    output logic [7:0] o_ppu_scroll_y,
    output logic [7:0] o_ppu_addr_hi,
    output logic [7:0] o_ppu_addr_lo,
    output logic [7:0] o_ppu_data_out,
    output logic      o_ppu_data_wr
);

    logic [7:0] r_status;
    logic       r_scroll_latch;
    logic       r_addr_latch;

    always_ff @(posedge i_clk or negedge i_rstn) begin
        if (!i_rstn) begin
            o_ppu_ctrl    <= 8'h00;
            o_ppu_mask    <= 8'h00;
            o_oam_addr    <= 8'h00;
            o_oam_data    <= 8'h00;
            o_ppu_scroll_x <= 8'h00;
            o_ppu_scroll_y <= 8'h00;
            o_ppu_addr_hi <= 8'h00;
            o_ppu_addr_lo <= 8'h00;
            o_ppu_data_out <= 8'h00;
            r_status      <= 8'h00;
            r_scroll_latch <= 1'b0;
            r_addr_latch  <= 1'b0;
            o_nmi_n       <= 1'b1;
            o_ppu_data_wr <= 1'b0;
        end else begin
            o_ppu_data_wr <= 1'b0;

            if (i_ppu_vblank) begin
                r_status[7] <= 1'b1;
            end

            if (i_cpu_wr) begin
                unique case (i_cpu_reg_addr)
                    3'd0: o_ppu_ctrl <= i_cpu_wdata; // $2000 PPUCTRL
                    3'd1: o_ppu_mask <= i_cpu_wdata; // $2001 PPUMASK
                    3'd3: o_oam_addr <= i_cpu_wdata; // $2003 OAMADDR
                    3'd4: o_oam_data <= i_cpu_wdata; // $2004 OAMDATA (stub)
                    3'd5: begin                    // $2005 PPUSCROLL
                        if (!r_scroll_latch) begin
                            o_ppu_scroll_x <= i_cpu_wdata;
                        end else begin
                            o_ppu_scroll_y <= i_cpu_wdata;
                        end
                        r_scroll_latch <= ~r_scroll_latch;
                    end
                    3'd6: begin                    // $2006 PPUADDR
                        if (!r_addr_latch) begin
                            o_ppu_addr_hi <= i_cpu_wdata;
                        end else begin
                            o_ppu_addr_lo <= i_cpu_wdata;
                        end
                        r_addr_latch <= ~r_addr_latch;
                    end
                    3'd7: begin                    // $2007 PPUDATA
                        o_ppu_data_out <= i_cpu_wdata;
                        o_ppu_data_wr  <= 1'b1;
                    end
                    default: begin
                    end
                endcase
            end

            if (i_cpu_rd && (i_cpu_reg_addr == 3'd2)) begin
                // Reading PPUSTATUS clears vblank and write latches.
                r_status[7]    <= 1'b0;
                r_scroll_latch <= 1'b0;
                r_addr_latch   <= 1'b0;
            end

            // Assert NMI when enabled and vblank is set.
            o_nmi_n <= ~(o_ppu_ctrl[7] & r_status[7]);
        end
    end

    always_comb begin
        o_cpu_rdata = 8'h00;
        unique case (i_cpu_reg_addr)
            3'd2: o_cpu_rdata = r_status;      // PPUSTATUS
            3'd4: o_cpu_rdata = o_oam_data;    // OAMDATA (stub)
            3'd7: o_cpu_rdata = i_ppu_data_in; // PPUDATA read proxy
            default: begin
                o_cpu_rdata = 8'h00;
            end
        endcase
    end

endmodule
