//---------------------------------------------------------------------------------------
//  File:        nes_ppu_regs.sv
//  Module:      nes_ppu_regs
//  Description:
//      Basic CPU-visible PPU register bank skeleton for NES integration.
//      Implements register decode and latch behavior for CPU addresses
//      $2000-$2007 (mirrored externally by CPU map).

//
// PPU Memory Map
// --------------------------------------- $4000
//  Empty
// --------------------------------------- $3F20
//  Sprite Palette
// --------------------------------------- $3F10
//  Image Palette
// --------------------------------------- $3F00
//  Empty
// --------------------------------------- $3000
//  Attribute Table 3
// --------------------------------------- $2FC0
//  Name Table 3 (32x30 tiles)
// --------------------------------------- $2C00
//  Attribute Table 2
// --------------------------------------- $2BC0
//  Name Table 2 (32x30 tiles)
// --------------------------------------- $2800
//  Attribute Table 1
// --------------------------------------- $27C0
//  Name Table 1 (32x30 tiles)
// --------------------------------------- $2400
//  Attribute Table 0
// --------------------------------------- $23C0
//  Name Table 0 (32x30 tiles)
// --------------------------------------- $2000
//  Pattern Table 1 (256x2x8, may be VROM)
// --------------------------------------- $1000
//  Pattern Table 0 (256x2x8, may be VROM)
// --------------------------------------- $0000
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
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
    input  wire [7:0] i_ppu_data_underlay,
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
    output logic      o_ppu_data_wr,
    output logic      o_oam_wr
);

    // -------------------------------------------------------------------------
    // Architecture Note:
    // This block models CPU-visible PPU registers ($2000-$2007) and key
    // side-effects that software depends on, including:
    //   - PPUSCROLL two-write latch behavior
    //   - PPUADDR two-write latch behavior
    //   - PPUSTATUS vblank clear on read
    //   - NMI generation policy from PPUCTRL[7] and status vblank bit
    //
    // It is intentionally a register-semantic model, not a full PPU datapath.
    // -------------------------------------------------------------------------

    logic       r_status_vblank;
    logic       r_scroll_latch;
    logic       r_addr_latch;
    logic [13:0] r_ppu_addr;
    logic       r_ppu_inc_pending;
    logic [7:0] r_ppu_data_read_buf;
    logic [7:0] r_ppu_read_data;
    logic       r_prev_ppu_vblank;      // Previous vblank level for rising-edge detect
    logic       r_status7_clear_pend;   // Deferred clear: r_status[7] clears one cycle after read
    wire [13:0] w_ppu_addr_next;

    function automatic [13:0] f_ppu_addr_next;
        input [13:0] i_addr;
        input        i_inc32;
        begin
            f_ppu_addr_next = i_inc32 ? (i_addr + 14'd32) : (i_addr + 14'd1);
        end
    endfunction

    assign w_ppu_addr_next = f_ppu_addr_next(r_ppu_addr, o_ppu_ctrl[2]);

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
            o_oam_wr      <= 1'b0;
            r_ppu_addr     <= 14'h0000;
            r_ppu_inc_pending <= 1'b0;
            r_ppu_data_read_buf <= 8'h00;
            r_ppu_read_data <= 8'h00;
            r_status_vblank <= 1'b0;
            r_scroll_latch <= 1'b0;
            r_addr_latch  <= 1'b0;
            r_prev_ppu_vblank <= 1'b0;
            r_status7_clear_pend <= 1'b0;
            o_nmi_n       <= 1'b1;
            o_ppu_data_wr <= 1'b0;
        end else begin
            // PPUDATA write strobe is a one-cycle pulse when CPU writes $2007.
            o_ppu_data_wr <= 1'b0;
            o_oam_wr      <= 1'b0;

            // Defer PPUDATA-driven address increment by one cycle so downstream
            // memory sees the current address during the write/read pulse cycle.
            if (r_ppu_inc_pending) begin
                r_ppu_addr  <= w_ppu_addr_next;
                o_ppu_addr_hi <= {2'b00, w_ppu_addr_next[13:8]};
                o_ppu_addr_lo <= w_ppu_addr_next[7:0];
                r_ppu_inc_pending <= 1'b0;
            end

            // Vblank flag management:
            //   - Sets on RISING EDGE of i_ppu_vblank (so it stays set until read)
            //   - Clears one cycle AFTER a CPU read of PPUSTATUS ($2002)
            //     This 1-cycle delay ensures the CPU LDA always sees the set value.
            //   - If vblank re-asserts on the same cycle as the deferred clear,
            //     the new vblank edge takes priority and the flag stays set.
            r_prev_ppu_vblank    <= i_ppu_vblank;
            r_status7_clear_pend <= 1'b0;

            if (!r_prev_ppu_vblank && i_ppu_vblank) begin
                // Vblank rising edge: set flag unconditionally
                r_status_vblank <= 1'b1;
            end else if (r_status7_clear_pend) begin
                // Deferred clear from previous CPU read (only if no new vblank)
                r_status_vblank <= 1'b0;
            end

            if (i_cpu_wr) begin
                unique case (i_cpu_reg_addr)
                    3'd0: o_ppu_ctrl <= i_cpu_wdata; // $2000 PPUCTRL
                    3'd1: o_ppu_mask <= i_cpu_wdata; // $2001 PPUMASK
                    3'd3: o_oam_addr <= i_cpu_wdata; // $2003 OAMADDR
                    3'd4: begin                     // $2004 OAMDATA (stub)
                        o_oam_data <= i_cpu_wdata;
                        o_oam_addr <= o_oam_addr + 8'd1;
                        o_oam_wr   <= 1'b1;
                    end
                    3'd5: begin                    // $2005 PPUSCROLL
                        // First write targets X scroll, second write targets Y.
                        // Read of PPUSTATUS resets this write-pair state.
                        if (!r_scroll_latch) begin
                            o_ppu_scroll_x <= i_cpu_wdata;
                        end else begin
                            o_ppu_scroll_y <= i_cpu_wdata;
                        end
                        r_scroll_latch <= ~r_scroll_latch;
                    end
                    3'd6: begin                    // $2006 PPUADDR
                        // First write is high byte, second write is low byte.
                        // This forms the effective PPU address consumed by PPUDATA.
                        if (!r_addr_latch) begin
                            o_ppu_addr_hi <= i_cpu_wdata;
                            r_ppu_addr[13:8] <= i_cpu_wdata[5:0];
                        end else begin
                            o_ppu_addr_lo <= i_cpu_wdata;
                            r_ppu_addr[7:0] <= i_cpu_wdata;
                        end
                        r_addr_latch <= ~r_addr_latch;
                    end
                    3'd7: begin                    // $2007 PPUDATA
                        // Data path handoff: register model emits value and pulse;
                        // downstream memory model performs the actual memory update.
                        o_ppu_data_out <= i_cpu_wdata;
                        o_ppu_data_wr  <= 1'b1;
                        r_ppu_inc_pending <= 1'b1;
                    end
                    default: begin
                    end
                endcase
            end

            if (i_cpu_rd && (i_cpu_reg_addr == 3'd2)) begin
                // Schedule vblank clear for next cycle so the current read sees the set flag.
                r_status7_clear_pend <= 1'b1;
                r_scroll_latch <= 1'b0;
                r_addr_latch   <= 1'b0;
            end

            if (i_cpu_rd && (i_cpu_reg_addr == 3'd4)) begin
                // OAMDATA reads auto-increment OAMADDR.
                o_oam_addr <= o_oam_addr + 8'd1;
            end

            if (i_cpu_rd && (i_cpu_reg_addr == 3'd7)) begin
                // PPUDATA reads use delayed-buffer semantics for non-palette reads.
                if ((r_ppu_addr >= 14'h3F00) && (r_ppu_addr <= 14'h3FFF)) begin
                    r_ppu_read_data <= i_ppu_data_in;
                    r_ppu_data_read_buf <= i_ppu_data_underlay;
                end else begin
                    r_ppu_read_data <= r_ppu_data_read_buf;
                    r_ppu_data_read_buf <= i_ppu_data_in;
                end

                // PPUDATA reads also advance VRAM address per PPUCTRL increment mode.
                r_ppu_inc_pending <= 1'b1;
            end

            // NMI is active-low to match CPU pin convention in this design.
            // Assert (drive low) when both NMI enable and vblank status are high.
            o_nmi_n <= ~(o_ppu_ctrl[7] & r_status_vblank);
        end
    end

    always_comb begin
        // Read-data mux for CPU reads into mirrored $2000-$3FFF region.
        o_cpu_rdata = 8'h00;
        unique case (i_cpu_reg_addr)
            3'd2: o_cpu_rdata = {r_status_vblank, 7'h00}; // PPUSTATUS
            3'd4: o_cpu_rdata = o_oam_data;    // OAMDATA (stub)
            3'd7: o_cpu_rdata = r_ppu_read_data; // PPUDATA read with internal buffering
            default: begin
                o_cpu_rdata = 8'h00;
            end
        endcase
    end

endmodule
