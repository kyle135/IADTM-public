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
    output wire        o_cpu_nmi_n
);

    logic [7:0] r_ram [0:2047];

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

    logic [7:0] w_unused_ppu_ctrl;
    logic [7:0] w_unused_ppu_mask;
    logic [7:0] w_unused_oam_addr;
    logic [7:0] w_unused_oam_data;
    logic [7:0] w_unused_scroll_x;
    logic [7:0] w_unused_scroll_y;
    logic [7:0] w_unused_addr_hi;
    logic [7:0] w_unused_addr_lo;
    logic [7:0] w_unused_data_out;
    logic       w_unused_data_wr;

    assign w_cpu_rd = i_cpu_rd_wr_n;
    assign w_cpu_wr = ~i_cpu_rd_wr_n;

    assign w_ppu_sel = (i_cpu_addr >= 16'h2000) && (i_cpu_addr <= 16'h3FFF);
    assign w_ppu_reg = i_cpu_addr[2:0];
    assign w_ppu_rd  = w_ppu_sel & w_cpu_rd;
    assign w_ppu_wr  = w_ppu_sel & w_cpu_wr;

    assign w_joy1_read_pulse = w_cpu_rd & (i_cpu_addr == 16'h4016);
    assign w_joy2_read_pulse = w_cpu_rd & (i_cpu_addr == 16'h4017);

    function automatic [7:0] f_prg_rom_byte;
        input [14:0] i_prg_addr;
        begin
            // ROM defaults to 0xEA NOP; explicit bytes are supplied by generated include.
            f_prg_rom_byte = 8'hEA; // NOP default
            unique case (i_prg_addr)
`include "nes_prg_rom_data.svh"
`NES_PRG_ROM_CASE_ITEMS
                default: begin
                end
            endcase
        end
    endfunction

    always_ff @(posedge i_clk or negedge i_rstn) begin
        if (!i_rstn) begin
            w_joy_strobe <= 1'b0;
        end else begin
            if (w_cpu_wr && (i_cpu_addr <= 16'h1FFF)) begin
                r_ram[i_cpu_addr[10:0]] <= i_cpu_wdata;
            end

            if (w_cpu_wr && (i_cpu_addr == 16'h4016)) begin
                w_joy_strobe <= i_cpu_wdata[0];
            end
        end
    end

    always_comb begin
        o_cpu_rdata = 8'h00;

        if (i_cpu_addr <= 16'h1FFF) begin
            o_cpu_rdata = r_ram[i_cpu_addr[10:0]];
        end else if (w_ppu_sel) begin
            o_cpu_rdata = w_ppu_rdata;
        end else if (i_cpu_addr == 16'h4016) begin
            o_cpu_rdata = {7'b0000000, w_joy1_data};
        end else if (i_cpu_addr == 16'h4017) begin
            o_cpu_rdata = {7'b0000000, w_joy2_data};
        end else if (i_cpu_addr >= 16'h8000) begin
            o_cpu_rdata = f_prg_rom_byte(i_cpu_addr[14:0]);
        end else begin
            o_cpu_rdata = 8'h00;
        end
    end

    nes_ppu_regs u_nes_ppu_regs (
        .i_clk          (i_clk),
        .i_rstn         (i_rstn),
        .i_cpu_rd       (w_ppu_rd),
        .i_cpu_wr       (w_ppu_wr),
        .i_cpu_reg_addr (w_ppu_reg),
        .i_cpu_wdata    (i_cpu_wdata),
        .i_ppu_vblank   (i_ppu_vblank),
        .i_ppu_data_in  (8'h00),
        .o_cpu_rdata    (w_ppu_rdata),
        .o_nmi_n        (o_cpu_nmi_n),
        .o_ppu_ctrl     (w_unused_ppu_ctrl),
        .o_ppu_mask     (w_unused_ppu_mask),
        .o_oam_addr     (w_unused_oam_addr),
        .o_oam_data     (w_unused_oam_data),
        .o_ppu_scroll_x (w_unused_scroll_x),
        .o_ppu_scroll_y (w_unused_scroll_y),
        .o_ppu_addr_hi  (w_unused_addr_hi),
        .o_ppu_addr_lo  (w_unused_addr_lo),
        .o_ppu_data_out (w_unused_data_out),
        .o_ppu_data_wr  (w_unused_data_wr)
    );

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
