// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  File:        nes_mapper5_tb.sv
//  Module:      nes_mapper5_tb
//  Description:
//      Directed checks of nes_mapper5 (MMC5, CPU side) against the NESdev MMC5 page:
//      PRG modes 0-3 and the reset mapping (the external PRG port reports the 8 KB bank
//      of each address), PRG RAM at $6000 and its write protection, the $5205/$5206
//      multiplier, the scanline IRQ (in-frame, compare, $5204 and NMI-vector
//      acknowledge, scanline 240), ExRAM write and read gating by $5104, and the state
//      bus fields (CHR banks with $5130, the last-written set, $5105-$5107).
//      Built with NES_EXTERNAL_PRG (no PRG image needed) from this unit's directory:
//        flags --binary -DNES_EXTERNAL_PRG -Ihdl; sources hvl/nes_mapper5_tb.sv,
//        hdl/nes_mapper5.sv and hdl/nes_prg_banks.sv
//  Date:        2026-12-05
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
`include "nes_mmc5.svh"
module nes_mapper5_tb;
    logic        clk = 1'b0, rst_n = 1'b0;
    logic [15:0] adr = 16'h0000;
    logic        wr = 1'b0, rd = 1'b0;
    logic [7:0]  wdat = 8'h00;
    logic [8:0]  scanline = 9'd261;
    logic        rendering = 1'b0;
    logic [7:0]  exram_rdat = 8'hA5;
    wire  [7:0]  rdat;
    wire         sel, exram_wr, irq_n;
    wire  [`NES_MMC5_W-1:0] mmc5;
    wire  [19:0] prg_adr;
    int          errors = 0;

    nes_mapper5 #(.PRG_BANKS(16), .ADDR_WIDTH(18)) dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .i_cpu_adr ( adr ), .i_cpu_wr ( wr ), .i_cpu_rd ( rd ),
        .i_cpu_wdat ( wdat ), .o_cpu_rdat ( rdat ), .o_cpu_sel ( sel ),
        .i_ppu_scanline ( scanline ), .i_ppu_rendering ( rendering ),
        .i_exram_rdat ( exram_rdat ), .o_exram_wr ( exram_wr ), .o_mmc5 ( mmc5 ), .o_irq_n ( irq_n ),
        .o_ext_prg_adr ( prg_adr ), .i_ext_prg_rdat ( {1'b0, prg_adr[19:13]} )); // The 8 KB bank number

    always #5 clk = ~clk;

    task automatic check(input string what, input logic [31:0] got, input logic [31:0] exp);
        if (got !== exp) begin
            $display("FAIL: %s: got %0h, expected %0h", what, got, exp);
            errors++;
        end
    endtask

    task automatic cpu_wr(input logic [15:0] a, input logic [7:0] d);
        @(negedge clk); adr = a; wdat = d; wr = 1'b1;
        @(negedge clk); wr = 1'b0;
    endtask

    // Read: the value seen during the cycle; the read strobe takes effect at the edge
    task automatic cpu_rd(input logic [15:0] a, output logic [7:0] d);
        @(negedge clk); adr = a; rd = 1'b1; #1; d = rdat;
        @(negedge clk); rd = 1'b0;
    endtask

    // 8 KB ROM bank an address maps to (the PRG port's byte address / 8 KB)
    task automatic check_bank(input string what, input logic [15:0] a, input int exp);
        @(negedge clk); adr = a; #1;
        check(what, 32'(prg_adr[17:13]), 32'(exp));
    endtask

    task automatic next_line(input int n);
        @(negedge clk); scanline = 9'(n);
        @(negedge clk);
    endtask

    logic [7:0] d;
    initial begin
        repeat (3) @(negedge clk);
        rst_n = 1'b1;
        @(negedge clk);

        // Reset: mode 3, $5117 = $FF: $E000 is the last 8 KB bank (31 of 32)
        check_bank("reset $E000 bank", 16'hE123, 31);
        check("reset $E123 low bits", prg_adr[12:0], 13'h0123);

        // Mode 2 (Castlevania III): 16 KB at $8000 ($5115), 8 KB $C000 ($5116), $E000
        cpu_wr(16'h5100, 8'h02);
        cpu_wr(16'h5115, 8'h98);                // ROM, banks 24/25
        cpu_wr(16'h5116, 8'h8A);                // ROM, bank 10
        check_bank("mode 2 $8000", 16'h8000, 24);
        check_bank("mode 2 $A000", 16'hA000, 25);
        check_bank("mode 2 $C000", 16'hC000, 10);
        check_bank("mode 2 $E000", 16'hE000, 31);
        cpu_rd(16'hA000, d); check("mode 2 read $A000 (bank number)", d, 8'd25);

        // Mode 0: 32 KB from $5117 bits 6:2
        cpu_wr(16'h5100, 8'h00);
        cpu_wr(16'h5117, 8'h87);                // 32 KB bank 1: 8 KB banks 4-7
        check_bank("mode 0 $8000", 16'h8000, 4);
        check_bank("mode 0 $A000", 16'hA000, 5);
        check_bank("mode 0 $C000", 16'hC000, 6);
        check_bank("mode 0 $E000", 16'hE000, 7);

        // Mode 1: 16 KB + 16 KB ($5115, $5117 bits 6:1)
        cpu_wr(16'h5100, 8'h01);
        cpu_wr(16'h5115, 8'h84);
        cpu_wr(16'h5117, 8'h8F);
        check_bank("mode 1 $8000", 16'h8000, 4);
        check_bank("mode 1 $A000", 16'hA000, 5);
        check_bank("mode 1 $C000", 16'hC000, 14);
        check_bank("mode 1 $E000", 16'hE000, 15);

        // Mode 3: four 8 KB windows
        cpu_wr(16'h5100, 8'h03);
        cpu_wr(16'h5114, 8'h81); cpu_wr(16'h5115, 8'h82); cpu_wr(16'h5116, 8'h83);
        cpu_wr(16'h5117, 8'hFF);
        check_bank("mode 3 $8000", 16'h8000, 1);
        check_bank("mode 3 $A000", 16'hA000, 2);
        check_bank("mode 3 $C000", 16'hC000, 3);
        check_bank("mode 3 $E000", 16'hE000, 31);

        // PRG RAM at $6000: protected after reset, writable with $5102 = 2, $5103 = 1
        cpu_wr(16'h5113, 8'h00);
        cpu_wr(16'h6000, 8'h5A);
        cpu_rd(16'h6000, d); check("RAM write ignored while protected", d, 8'h00);
        cpu_wr(16'h5102, 8'h02); cpu_wr(16'h5103, 8'h01);
        cpu_wr(16'h6000, 8'h5A);
        cpu_rd(16'h6000, d); check("RAM read back", d, 8'h5A);
        check("RAM select", sel, 1'b1);
        cpu_wr(16'h5102, 8'h00);
        cpu_wr(16'h6001, 8'h77);
        cpu_rd(16'h6001, d); check("RAM write ignored after $5102 = 0", d, 8'h00);
        // RAM in a ROM window: $5114 bit 7 clear maps $8000 to RAM page 0
        cpu_wr(16'h5114, 8'h00);
        cpu_rd(16'h8000, d); check("$8000 RAM window", d, 8'h5A);
        cpu_wr(16'h5114, 8'h81);

        // Multiplier
        cpu_wr(16'h5205, 8'h12); cpu_wr(16'h5206, 8'h34);
        cpu_rd(16'h5205, d); check("multiplier low", d, 8'hA8);
        cpu_rd(16'h5206, d); check("multiplier high", d, 8'h03);

        // Scanline IRQ: compare 3, enabled, rendering on
        cpu_wr(16'h5203, 8'h03); cpu_wr(16'h5204, 8'h80);
        rendering = 1'b1;
        next_line(0);
        cpu_rd(16'h5204, d); check("in-frame after scanline 0", d, 8'h40);
        next_line(1); next_line(2);
        check("no IRQ before the compare line", irq_n, 1'b1);
        next_line(3);
        check("IRQ at the compare line", irq_n, 1'b0);
        cpu_rd(16'h5204, d); check("$5204 pending + in-frame", d, 8'hC0);
        check("IRQ acknowledged by the $5204 read", irq_n, 1'b1);
        next_line(4);
        check("no IRQ after the compare line", irq_n, 1'b1);
        next_line(240);
        cpu_rd(16'h5204, d); check("in-frame cleared at scanline 240", d, 8'h00);
        // Next frame: pending then the NMI vector read acknowledges and leaves the frame
        next_line(0); next_line(1); next_line(2); next_line(3);
        check("IRQ in the second frame", irq_n, 1'b0);
        cpu_rd(16'hFFFA, d);
        check("IRQ acknowledged by the NMI vector read", irq_n, 1'b1);
        cpu_rd(16'h5204, d); check("in-frame cleared by the NMI vector read", d, 8'h00);
        // Disabled: pending but no IRQ line
        cpu_wr(16'h5204, 8'h00);
        next_line(240); next_line(0); next_line(1); next_line(2); next_line(3);
        check("IRQ line idle while disabled", irq_n, 1'b1);
        rendering = 1'b0;

        // ExRAM: writes in modes 0-2, none in mode 3; reads in modes 2 and 3
        cpu_wr(16'h5104, 8'h00);
        @(negedge clk); adr = 16'h5C10; wr = 1'b1; #1; check("ExRAM write in mode 0", exram_wr, 1'b1);
        @(negedge clk); wr = 1'b0;
        cpu_rd(16'h5C10, d); check("ExRAM not readable in mode 0", sel, 1'b0);
        cpu_wr(16'h5104, 8'h02);
        cpu_rd(16'h5C10, d); check("ExRAM read in mode 2", d, 8'hA5);
        cpu_wr(16'h5104, 8'h03);
        @(negedge clk); adr = 16'h5C10; wr = 1'b1; #1; check("no ExRAM write in mode 3", exram_wr, 1'b0);
        @(negedge clk); wr = 1'b0;

        // State bus: CHR banks with $5130, the last-written set, $5101, $5105-$5107
        cpu_wr(16'h5101, 8'h03);
        cpu_wr(16'h5130, 8'h01);
        cpu_wr(16'h5128, 8'h41);
        check("bank 8 = {$5130, $5128}", mmc5[`NES_MMC5_BANK_LSB + 10*8 +: 10], 10'h141);
        check("last set B", mmc5[`NES_MMC5_LAST_B], 1'b1);
        cpu_wr(16'h5130, 8'h00);
        cpu_wr(16'h5127, 8'h6F);
        check("bank 7 = $5127", mmc5[`NES_MMC5_BANK_LSB + 10*7 +: 10], 10'h06F);
        check("last set A", mmc5[`NES_MMC5_LAST_B], 1'b0);
        cpu_wr(16'h5105, 8'hE4); cpu_wr(16'h5106, 8'h3C); cpu_wr(16'h5107, 8'h02);
        check("CHR mode", mmc5[`NES_MMC5_CHR_MODE], 2'd3);
        check("nametable map", mmc5[`NES_MMC5_NT_MAP], 8'hE4);
        check("fill tile", mmc5[`NES_MMC5_FILL_TILE], 8'h3C);
        check("fill attribute", mmc5[`NES_MMC5_FILL_ATTR], 2'd2);
        check("ExRAM mode", mmc5[`NES_MMC5_EXRAM_MODE], 2'd3);
        check("active", mmc5[`NES_MMC5_ACTIVE], 1'b1);

        if (errors == 0) $display("PASS: nes_mapper5_tb");
        else             $fatal(1, "FAIL: nes_mapper5_tb, %0d errors", errors);
        $finish;
    end
endmodule
`default_nettype wire
