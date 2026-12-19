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
        .i_ppu_vblank(1'b0), .i_ppu_vbl_first_dot(1'b0), .i_ppu_vblend_first_dot(1'b0), .i_ppu_scroll_ev(5'd0),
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
        // Open bus: $4016 and $4017 drive only bit 0 (bits 1-4 with other devices); bits
        // 7-1 are the last byte on the CPU's bus. For LDA $4016 that is the operand's high
        // byte, $40, so a pressed A reads $41 and a released one $40 (nesdev "Open bus").
        // The instruction is fetched from work RAM here, so the bytes are known.
        begin
            logic       b;
            logic [7:0] v;
            pad1 = 8'h01; pad2 = 8'h00;
            bus(16'h0300, 1'b0, 8'hAD, b);                   // LDA $4016 at $0300
            bus(16'h0301, 1'b0, 8'h16, b);
            bus(16'h0302, 1'b0, 8'h40, b);
            bus(16'h0303, 1'b0, 8'hFF, b);                   // a pointer's high byte
            bus(16'h4016, 1'b0, 8'h01, b);                   // strobe
            bus(16'h4016, 1'b0, 8'h00, b);
            for (int port = 0; port < 2; port++) begin
                bus(16'h0300, 1'b1, 8'h00, b);               // opcode
                bus(16'h0301, 1'b1, 8'h00, b);               // operand low
                bus(16'h0302, 1'b1, 8'h00, b);               // operand high: $40
                cpu_adr = (port == 0) ? 16'h4016 : 16'h4017; cpu_rd_wr_n = 1'b1;
                #8;
                v = cpu_rdat;
                @(posedge clk); #1;
                if (v !== ((port == 0) ? 8'h41 : 8'h40))
                    $fatal(1, "FAIL: LDA $%0s read %02h, expected bits 7-1 from the operand's $40",
                           (port == 0) ? "4016" : "4017", v);
            end
            // After a read that put $FF on the bus (a pointer's high byte, as in LDA ($nn),Y
            // with the pointer at $3FFF... here the read of $0303), bits 7-1 are all set.
            bus(16'h0303, 1'b1, 8'h00, b);
            cpu_adr = 16'h4016; cpu_rd_wr_n = 1'b1;
            #8;
            v = cpu_rdat;
            @(posedge clk); #1;
            if (v[7:1] !== 7'h7F)
                $fatal(1, "FAIL: $4016 after $FF on the bus read %02h, expected bits 7-1 set", v);
        end

        $display("PASS: nes_joypad_map_tb: 256 button combinations on both ports, open-bus bits 7-1");
        $finish;
    end

endmodule
`default_nettype wire
