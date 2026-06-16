//---------------------------------------------------------------------------------------
//  File:        nes_fpga_top.sv
//  Module:      nes_fpga_top
//  Target:      rzrd Altera Cyclone IV E starter board V3.0 (EP4CE6E22C8)
//  Description:
//      Dedicated NES-focused top-level wrapper for staged EP4CE6 bring-up.
//      This wrapper wires mos_6502 directly to nes_cpu_map (items 1/2/3):
//        - CPU memory map skeleton
//        - basic PPU register interface
//        - joypad serial register interface
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module nes_fpga_top (
    input  wire         clk,
    input  wire         rst_n,
    output wire [3:0]   leds,
    input  wire [3:0]   ckey,
    output wire [3:0]   dig,
    output wire [7:0]   seg,
    output wire         beep,
    input  wire         ir,
    inout  wire         i2c_scl,
    inout  wire         i2c_sda,
    inout  wire         scl,
    inout  wire         sda,
    output wire         uart_txd,
    input  wire         uart_rxd,
    input  wire         ps_clock,
    input  wire         ps_data,
    output wire         vga_hsync,
    output wire         vga_vsync,
    output wire         vga_r,
    output wire         vga_g,
    output wire         vga_b,
    output wire         lcd_rw,
    output wire         lcd_rs,
    output wire         lcd_en,
    output wire [7:0]   lcd_d,
    output wire         sd_clk,
    output wire         sd_cke,
    output wire         sd_cs_n,
    output wire         sd_ras_n,
    output wire         sd_cas_n,
    output wire         sd_we_n,
    output wire         sd_ldqm,
    output wire         sd_udqm,
    output wire [1:0]   sd_bs,
    output wire [11:0]  sd_a,
    inout  wire [15:0]  sd_dq
);

    reg         r_cpu_clk_div = 1'b0;
    reg  [1:0]  r_rst_n_sync  = 2'b00;
    reg  [24:0] r_heartbeat   = 25'd0;

    wire        w_cpu_clk;
    wire        w_cpu_rstn;

    wire [7:0]  w_cpu_dat_i;
    wire [7:0]  w_cpu_dat_o;
    wire [15:0] w_cpu_adr;
    wire        w_cpu_rd_wr_n;
    wire        w_cpu_sync;
    wire        w_cpu_phi2_stopped;
    wire        w_cpu_nmi_n;

    wire [7:0]  w_joypad1_buttons;
    wire [7:0]  w_joypad2_buttons;
    wire        w_vga_hsync;
    wire        w_vga_vsync;
    wire        w_vga_r;
    wire        w_vga_g;
    wire        w_vga_b;
    wire        w_ppu_vblank;

    wire [7:0]  w_ppu_ctrl;
    wire [7:0]  w_ppu_mask;
    wire [7:0]  w_ppu_scroll_x;
    wire [7:0]  w_ppu_scroll_y;
    wire [7:0]  w_ppu_addr_hi;
    wire [7:0]  w_ppu_addr_lo;
    wire [7:0]  w_ppu_data_out;
    wire        w_ppu_data_wr;

    assign w_cpu_clk  = r_cpu_clk_div;
    assign w_cpu_rstn = r_rst_n_sync[1];

    // Map active-low pushbuttons to a minimal controller shape.
    // ckey[0..3] -> A/B/Select/Start for player 1.
    assign w_joypad1_buttons = {4'b0000, ~ckey[3], ~ckey[2], ~ckey[1], ~ckey[0]};
    assign w_joypad2_buttons = 8'h00;

    // LEDs are active-low on this board.
    assign leds[0] = ~r_heartbeat[24];
    assign leds[1] = ~w_cpu_sync;
    assign leds[2] = ~w_cpu_phi2_stopped;
    assign leds[3] = ~w_cpu_rd_wr_n;

    // Tie off non-NES interfaces for now.
    assign dig      = 4'hF;
    // seg[3:0] show A/B/Select/Start button state (active-low segments).
    assign seg      = {4'hF, ~w_joypad1_buttons[3:0]};
    assign beep     = 1'b0;
    assign uart_txd = 1'b1;

    assign vga_hsync = w_vga_hsync;
    assign vga_vsync = w_vga_vsync;
    assign vga_r     = w_vga_r;
    assign vga_g     = w_vga_g;
    assign vga_b     = w_vga_b;

    assign lcd_rw = 1'b1;
    assign lcd_rs = 1'b0;
    assign lcd_en = 1'b0;
    assign lcd_d  = 8'h00;

    assign i2c_scl = 1'bz;
    assign i2c_sda = 1'bz;
    assign scl     = 1'bz;
    assign sda     = 1'bz;

    assign sd_clk   = 1'b0;
    assign sd_cke   = 1'b0;
    assign sd_cs_n  = 1'b1;
    assign sd_ras_n = 1'b1;
    assign sd_cas_n = 1'b1;
    assign sd_we_n  = 1'b1;
    assign sd_ldqm  = 1'b1;
    assign sd_udqm  = 1'b1;
    assign sd_bs    = 2'b00;
    assign sd_a     = 12'h000;
    assign sd_dq    = 16'hzzzz;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            r_cpu_clk_div <= 1'b0;
        end else begin
            r_cpu_clk_div <= ~r_cpu_clk_div;
        end
    end

    always_ff @(posedge w_cpu_clk or negedge rst_n) begin
        if (!rst_n) begin
            r_rst_n_sync <= 2'b00;
        end else begin
            r_rst_n_sync <= {r_rst_n_sync[0], 1'b1};
        end
    end

    always_ff @(posedge w_cpu_clk or negedge w_cpu_rstn) begin
        if (!w_cpu_rstn) begin
            r_heartbeat <= 25'd0;
        end else begin
            r_heartbeat <= r_heartbeat + 25'd1;
        end
    end

    mos_6502 #(
        .A (16),
        .D (8)
    ) u_cpu (
        .i_clk           (w_cpu_clk),
        .i_rstn          (w_cpu_rstn),
        .i_phi1          (1'b0),
        .i_m2_ext        (1'b1),
        .i_irq_n         (1'b1),
        .i_nmi_n         (w_cpu_nmi_n),
        .i_ready_n       (1'b0),
        .i_so_n          (1'b1),
        .i_dat           (w_cpu_dat_i),
        .o_dat           (w_cpu_dat_o),
        .o_adr           (w_cpu_adr),
        .o_rd_wr_n       (w_cpu_rd_wr_n),
        .o_sync          (w_cpu_sync),
        .o_phi2_stopped  (w_cpu_phi2_stopped)
    );

    nes_cpu_map u_nes_cpu_map (
        .i_clk             (w_cpu_clk),
        .i_rstn            (w_cpu_rstn),
        .i_cpu_addr        (w_cpu_adr),
        .i_cpu_rd_wr_n     (w_cpu_rd_wr_n),
        .i_cpu_wdata       (w_cpu_dat_o),
        .o_cpu_rdata       (w_cpu_dat_i),
        .i_joypad1_buttons (w_joypad1_buttons),
        .i_joypad2_buttons (w_joypad2_buttons),
        .i_ppu_vblank      (w_ppu_vblank),
        .o_cpu_nmi_n       (w_cpu_nmi_n),
        .o_ppu_ctrl        (w_ppu_ctrl),
        .o_ppu_mask        (w_ppu_mask),
        .o_ppu_scroll_x    (w_ppu_scroll_x),
        .o_ppu_scroll_y    (w_ppu_scroll_y),
        .o_ppu_addr_hi     (w_ppu_addr_hi),
        .o_ppu_addr_lo     (w_ppu_addr_lo),
        .o_ppu_data_out    (w_ppu_data_out),
        .o_ppu_data_wr     (w_ppu_data_wr)
    );

    nes_vga_bg_test u_nes_vga_bg_test (
        .i_pix_clk      (w_cpu_clk),
        .i_rstn         (w_cpu_rstn),
        .i_ppu_ctrl     (w_ppu_ctrl),
        .i_ppu_mask     (w_ppu_mask),
        .i_ppu_scroll_x (w_ppu_scroll_x),
        .i_ppu_scroll_y (w_ppu_scroll_y),
        .i_ppu_addr_hi  (w_ppu_addr_hi),
        .i_ppu_addr_lo  (w_ppu_addr_lo),
        .i_ppu_data_out (w_ppu_data_out),
        .i_ppu_data_wr  (w_ppu_data_wr),
        .o_hsync        (w_vga_hsync),
        .o_vsync        (w_vga_vsync),
        .o_r            (w_vga_r),
        .o_g            (w_vga_g),
        .o_b            (w_vga_b),
        .o_ppu_vblank   (w_ppu_vblank)
    );

endmodule
