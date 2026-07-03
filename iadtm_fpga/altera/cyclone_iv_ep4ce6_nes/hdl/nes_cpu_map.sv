//---------------------------------------------------------------------------------------
//  File:        nes_cpu_map.sv
//  Module:      nes_cpu_map
//  Description:
//      Minimal NES CPU memory map wrapper for a 6502 core.
//      Implemented regions:
//        - 2 KB internal RAM mirrored at $0000-$1FFF
//        - PPU register window mirrored at $2000-$3FFF
//        - Joypad I/O at $4016/$4017
//        - NROM PRG ROM at $8000-$FFFF
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module nes_cpu_map (
    input  wire        i_clk,
    input  wire        i_rstn,
    input  wire [15:0] i_cpu_addr,
    input  wire        i_cpu_rd_wr_n,
    input  wire [7:0]  i_cpu_wdata,
    output logic [7:0] o_cpu_rdata,
    input  wire [7:0]  i_joypad1_buttons,
    input  wire [7:0]  i_joypad2_buttons,
    input  wire        i_ppu_vblank,
    input  wire [7:0]  i_ppu_data_in,
    input  wire [7:0]  i_ppu_data_underlay,
    output wire        o_cpu_nmi_n,
    output logic [7:0] o_ppu_ctrl,
    output logic [7:0] o_ppu_mask,
    output logic [7:0] o_ppu_scroll_x,
    output logic [7:0] o_ppu_scroll_y,
    output logic [7:0] o_ppu_addr_hi,
    output logic [7:0] o_ppu_addr_lo,
    output logic [7:0] o_ppu_data_out,
    output logic       o_ppu_data_wr
);

    // -------------------------------------------------------------------------
    // Architecture Note:
    // This module is the CPU-facing interconnect for the NES memory map.
    // The 6502 core only drives address, read/write direction, and write data.
    // Here we decode those signals and route each access to one logical region:
    //   1) $0000-$1FFF : 2KB internal RAM mirrored repeatedly
    //   2) $2000-$3FFF : PPU register window (8 registers mirrored)
    //   3) $4016/$4017 : joypad serial interfaces
    //   4) $8000-$FFFF : PRG ROM bytes (mapper-0 style in this phase)
    //
    // Think of this as a hardware equivalent of an OS memory map table.
    // -------------------------------------------------------------------------

    logic [7:0] r_ram [0:2047];
    logic [7:0] r_ram_rdata;
    logic [7:0] r_prg_rdata;

    logic       w_cpu_rd;
    logic       w_cpu_wr;

    logic       w_ppu_sel;
    logic [2:0] w_ppu_reg;
    logic       w_ppu_rd;
    logic       w_ppu_wr;
    logic [7:0] w_ppu_rdata;

    logic       w_joy_strobe;
    logic       w_joy1_read_pulse;
    logic       w_joy2_read_pulse;
    logic       w_joy1_data;
    logic       w_joy2_data;

    logic [7:0] w_unused_oam_addr;
    logic [7:0] w_unused_oam_data;

    // Read/write split from R/W# pin convention used by this 6502 core:
    //   1 -> read cycle, 0 -> write cycle.
    assign w_cpu_rd = i_cpu_rd_wr_n;
    assign w_cpu_wr = ~i_cpu_rd_wr_n;

    // PPU register space selection and mirrored sub-register index extraction.
    // i_cpu_addr[2:0] maps to $2000..$2007 regardless of upper mirrored bits.
    assign w_ppu_sel = (i_cpu_addr >= 16'h2000) && (i_cpu_addr <= 16'h3FFF);
    assign w_ppu_reg = i_cpu_addr[2:0];
    assign w_ppu_rd  = w_ppu_sel & w_cpu_rd;
    assign w_ppu_wr  = w_ppu_sel & w_cpu_wr;

    // Joypad ports are read-driven shift interfaces.
    assign w_joy1_read_pulse = w_cpu_rd & (i_cpu_addr == 16'h4016);
    assign w_joy2_read_pulse = w_cpu_rd & (i_cpu_addr == 16'h4017);

    function automatic [7:0] f_prg_rom_byte;
        input [14:0] i_prg_addr;
        begin
            // PRG-ROM lookup path:
            // - explicit bytes come from generated case items
            // - unspecified bytes default to 0xEA (NOP), keeping execution safe
            //   for sparse ROM payloads during bring-up.
            f_prg_rom_byte = 8'hEA; // NOP default
            // synthesis translate_off
            unique case (i_prg_addr)
`include "nes_prg_rom_data.svh"
`NES_PRG_ROM_CASE_ITEMS
                default: begin
                end
            endcase
            // synthesis translate_on
        end
    endfunction

    always_ff @(posedge i_clk or negedge i_rstn) begin
        if (!i_rstn) begin
            w_joy_strobe <= 1'b0;
            r_ram_rdata  <= 8'h00;
            r_prg_rdata  <= 8'hEA;
        end else begin
            // Register RAM/ROM reads so Quartus can infer memory blocks.
            r_ram_rdata <= r_ram[i_cpu_addr[10:0]];
            r_prg_rdata <= f_prg_rom_byte(i_cpu_addr[14:0]);

            // CPU writes to internal RAM. Using [10:0] intentionally applies
            // hardware mirroring of 2KB across $0000-$1FFF.
            if (w_cpu_wr && (i_cpu_addr <= 16'h1FFF)) begin
                r_ram[i_cpu_addr[10:0]] <= i_cpu_wdata;
            end

            // Joypad strobe control at $4016 bit0.
            // When software toggles this bit, nes_joypad modules handle load/shift.
            if (w_cpu_wr && (i_cpu_addr == 16'h4016)) begin
                w_joy_strobe <= i_cpu_wdata[0];
            end
        end
    end

    always_comb begin
        // Open-bus-like default for unmapped reads in this simplified stage.
        o_cpu_rdata = 8'h00;

        // Priority-ordered read mux. This deterministic order is part of the
        // software-visible contract and should be changed only intentionally.
        if (i_cpu_addr <= 16'h1FFF) begin
            o_cpu_rdata = r_ram_rdata;
        end else if (w_ppu_sel) begin
            o_cpu_rdata = w_ppu_rdata;
        end else if (i_cpu_addr == 16'h4016) begin
            o_cpu_rdata = {7'b0000000, w_joy1_data};
        end else if (i_cpu_addr == 16'h4017) begin
            o_cpu_rdata = {7'b0000000, w_joy2_data};
        end else if (i_cpu_addr >= 16'h8000) begin
            o_cpu_rdata = r_prg_rdata;
        end else begin
            o_cpu_rdata = 8'h00;
        end
    end

    // PPU register bank is a separate control-plane module.
    // It owns register semantics (latches, status side-effects, NMI policy),
    // while this module owns decode/routing.
    nes_ppu_regs u_nes_ppu_regs (
        .i_clk          (i_clk),
        .i_rstn         (i_rstn),
        .i_cpu_rd       (w_ppu_rd),
        .i_cpu_wr       (w_ppu_wr),
        .i_cpu_reg_addr (w_ppu_reg),
        .i_cpu_wdata    (i_cpu_wdata),
        .i_ppu_vblank   (i_ppu_vblank),
        .i_ppu_data_in  (i_ppu_data_in),
        .i_ppu_data_underlay(i_ppu_data_underlay),
        .o_cpu_rdata    (w_ppu_rdata),
        .o_nmi_n        (o_cpu_nmi_n),
        .o_ppu_ctrl     (o_ppu_ctrl),
        .o_ppu_mask     (o_ppu_mask),
        .o_oam_addr     (w_unused_oam_addr),
        .o_oam_data     (w_unused_oam_data),
        .o_ppu_scroll_x (o_ppu_scroll_x),
        .o_ppu_scroll_y (o_ppu_scroll_y),
        .o_ppu_addr_hi  (o_ppu_addr_hi),
        .o_ppu_addr_lo  (o_ppu_addr_lo),
        .o_ppu_data_out (o_ppu_data_out),
        .o_ppu_data_wr  (o_ppu_data_wr)
    );

    // Joypad modules implement serial button read protocol.
    nes_joypad u_nes_joypad_p1 (
        .i_clk         (i_clk),
        .i_rstn        (i_rstn),
        .i_strobe      (w_joy_strobe),
        .i_read_pulse  (w_joy1_read_pulse),
        .i_buttons     (i_joypad1_buttons),
        .o_serial_data (w_joy1_data)
    );

    nes_joypad u_nes_joypad_p2 (
        .i_clk         (i_clk),
        .i_rstn        (i_rstn),
        .i_strobe      (w_joy_strobe),
        .i_read_pulse  (w_joy2_read_pulse),
        .i_buttons     (i_joypad2_buttons),
        .o_serial_data (w_joy2_data)
    );

endmodule
