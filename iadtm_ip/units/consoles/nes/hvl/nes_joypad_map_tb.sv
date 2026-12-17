//---------------------------------------------------------------------------------------
// File Name: nes_joypad_map_tb.sv
// Module:      nes_joypad_map_tb
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   NES FPGA
//  Description:
//      The controller ports through nes_cpu_map, read as the 6502 reads them: the data is
//      taken within the cycle that reads. Every combination of buttons on both ports must
//      come back in order, then a 1. nes_joypad_tb alone once passed a pad that gave A
//      twice, because it looked after the clock edge.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module nes_joypad_map_tb;

    logic        clk, rst_n;

    // As a game does it: $4016 = 1, 0, then eight reads of
    // $4016 or $4017, each taken from the CPU's data bus in the cycle that reads
    logic [15:0] cpu_adr;
    logic        cpu_rd_wr_n;
    logic [7:0]  cpu_wdat, cpu_rdat, pad1, pad2;
    nes_cpu_map map (
        .i_clk(clk), .i_rst_n(rst_n),
        .i_cpu_adr(cpu_adr), .i_cpu_rd_wr_n(cpu_rd_wr_n), .i_cpu_wdat(cpu_wdat),
        .o_cpu_rdat(cpu_rdat), .o_cpu_rdy_n(),
        .i_joypad1_buttons(pad1), .i_joypad2_buttons(pad2),
        .i_ppu_vblank(1'b0), .i_ppu_vbl_first_dot(1'b0), .i_ppu_vblend_first_dot(1'b0),
        .i_ppu_sprite0_hit(1'b0), .i_ppu_sprite_overflow(1'b0),
        .i_ppu_dat_in(8'h00), .i_ppu_dat_underlay(8'h00),
        .o_cpu_nmi_n(), .o_cpu_irq_n(), .o_ppu_ctrl(), .o_ppu_mask(),
        .o_ppu_scroll_x(), .o_ppu_scroll_y(), .o_ppu_adr_hi(), .o_ppu_adr_lo(),
        .o_ppu_dat_out(), .o_ppu_dat_wr(), .o_ppu_oam_wr(), .o_ppu_oam_adr(), .o_ppu_oam_dat(),
        .o_apu_beep(), .o_apu_level());

    task automatic bus(input logic [15:0] adr, input logic rd, input logic [7:0] dat, output logic bit0);
        cpu_adr = adr; cpu_rd_wr_n = rd; cpu_wdat = dat;
        #8;
        bit0 = cpu_rdat[0];
        @(posedge clk);
        #1;
    endtask

    task automatic game_read(input logic [15:0] port, input logic [7:0] want);
        logic [7:0] got;
        logic       b;
        bus(16'h4016, 1'b0, 8'h01, b);
        bus(16'h0000, 1'b1, 8'h00, b);
        bus(16'h4016, 1'b0, 8'h00, b);
        for (int i = 0; i < 8; i++) begin
            repeat (3) bus(16'h0000, 1'b1, 8'h00, b);       // The loop's other cycles
            bus(port, 1'b1, 8'h00, got[i]);
        end
        bus(port, 1'b1, 8'h00, b);
        if (got !== want || b !== 1'b1)
            $fatal(1, "FAIL: %h read as %b, held %b (ninth read %b)", port, got, want, b);
    endtask

    initial clk = 1'b0;
    always #5 clk = ~clk;

    initial begin
        rst_n = 1'b0;
        cpu_adr = 16'h0000; cpu_rd_wr_n = 1'b1; cpu_wdat = 8'h00; pad1 = 8'h00; pad2 = 8'h00;
        repeat (3) @(posedge clk);
        rst_n = 1'b1;
        @(posedge clk);
        #1;
        for (int i = 0; i < 256; i++) begin
            pad1 = 8'(i);
            pad2 = ~8'(i);
            game_read(16'h4016, pad1);
            game_read(16'h4017, pad2);
        end
        $display("PASS: nes_joypad_map_tb: 256 button combinations on both ports");
        $finish;
    end

endmodule
`default_nettype wire
