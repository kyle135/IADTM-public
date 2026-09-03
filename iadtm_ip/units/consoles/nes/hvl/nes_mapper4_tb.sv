`timescale 1ns/1ps
`default_nettype none

module nes_mapper4_tb;
    logic clk;
    logic rst_n;
    logic [14:0] cpu_prg_adr;
    logic cpu_wr;
    logic [7:0] cpu_wdat;
    logic ppu_a12;
    wire [7:0] cpu_prg_rdat;
    wire [4:0] chr_bank0;
    wire [4:0] chr_bank1;
    wire [7:0] chr_bank0_2k;
    wire [7:0] chr_bank1_2k;
    wire [7:0] chr_bank2_1k;
    wire [7:0] chr_bank3_1k;
    wire [7:0] chr_bank4_1k;
    wire [7:0] chr_bank5_1k;
    wire chr_2k_mode;
    wire [1:0] mirror_mode;
    wire mapper4_active;
    wire irq_n;

    nes_mapper4 #(.PRG_BANKS(8), .ADDR_WIDTH(17)) dut (
        .i_clk(clk),
        .i_rst_n(rst_n),
        .i_cpu_prg_adr(cpu_prg_adr),
        .i_cpu_wr(cpu_wr),
        .i_cpu_wdat(cpu_wdat),
        .i_ppu_a12(ppu_a12),
        .o_cpu_prg_rdat(cpu_prg_rdat),
        .o_chr_bank0(chr_bank0),
        .o_chr_bank1(chr_bank1),
        .o_chr_bank0_2k(chr_bank0_2k),
        .o_chr_bank1_2k(chr_bank1_2k),
        .o_chr_bank2_1k(chr_bank2_1k),
        .o_chr_bank3_1k(chr_bank3_1k),
        .o_chr_bank4_1k(chr_bank4_1k),
        .o_chr_bank5_1k(chr_bank5_1k),
        .o_chr_2k_mode(chr_2k_mode),
        .o_mirror_mode(mirror_mode),
        .o_mapper4_active(mapper4_active),
        .o_irq_n(irq_n)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    task automatic check(input logic condition, input string message);
        if (!condition)
            $fatal(1, "FAIL [%0s] adr=%04h data=%02h bank0=%0d bank1=%0d mirror=%0d active=%0d",
                   message, cpu_prg_adr, cpu_prg_rdat, chr_bank0, chr_bank1, mirror_mode, mapper4_active);
    endtask

    task automatic mapper_write(input logic [14:0] address, input logic [7:0] value);
        begin
            cpu_prg_adr = address;
            cpu_wdat = value;
            cpu_wr = 1'b1;
            @(posedge clk);
            #1;
            cpu_wr = 1'b0;
        end
    endtask

    task automatic ppu_a12_rise;
        begin
            ppu_a12 = 1'b1;
            @(posedge clk);
            #1;
            ppu_a12 = 1'b0;
            repeat (8) @(posedge clk);
            #1;
        end
    endtask

    initial begin
        rst_n = 1'b0;
        cpu_prg_adr = 15'h0000;
        cpu_wr = 1'b0;
        cpu_wdat = 8'h00;
        ppu_a12 = 1'b0;
        repeat (2) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;

        dut.u_prg_banks.r_mem[17'h00000] = 8'h10;
        dut.u_prg_banks.r_mem[17'h02000] = 8'h11;
        dut.u_prg_banks.r_mem[17'h04000] = 8'h20;
        dut.u_prg_banks.r_mem[17'h06000] = 8'h21;
        dut.u_prg_banks.r_mem[17'h08000] = 8'h30;
        dut.u_prg_banks.r_mem[17'h0A000] = 8'h31;
        dut.u_prg_banks.r_mem[17'h0C000] = 8'h40;
        dut.u_prg_banks.r_mem[17'h0E000] = 8'h41;
        dut.u_prg_banks.r_mem[17'h10000] = 8'h50;
        dut.u_prg_banks.r_mem[17'h12000] = 8'h51;
        dut.u_prg_banks.r_mem[17'h14000] = 8'h60;
        dut.u_prg_banks.r_mem[17'h16000] = 8'h61;
        dut.u_prg_banks.r_mem[17'h1C000] = 8'h70;
        dut.u_prg_banks.r_mem[17'h1E000] = 8'h71;

        #1;
        check(cpu_prg_rdat == 8'h10 && mapper4_active,
              "reset selects the first 8 KB bank");

        mapper_write(15'h8000, 8'h00);
        mapper_write(15'h8001, 8'h01);
        cpu_prg_adr = 15'h0000;
        #1;
        check(cpu_prg_rdat == 8'h11 && mirror_mode == 2'b00,
              "bank select and data register drive PRG bank one");

          mapper_write(15'h8000, 8'h00);
          mapper_write(15'h8001, 8'h05);
          mapper_write(15'h8000, 8'h01);
          mapper_write(15'h8001, 8'h06);
          check(chr_bank0 == 5 && chr_bank1 == 6,
              "bank select writes update the two normal CHR registers");
          mapper_write(15'h8000, 8'h80);
          check(chr_2k_mode && chr_bank0_2k == 8'h04 && chr_bank1_2k == 8'h06,
              "CHR mode selects the alternate CHR register layout");
        mapper_write(15'h8000, 8'h82);
        mapper_write(15'h8001, 8'h07);
          check(chr_bank2_1k == 8'h07,
              "CHR mode preserves independent 1 KB bank registers");

          mapper_write(15'h8000, 8'h00);
          mapper_write(15'h8001, 8'h11);
          mapper_write(15'h8000, 8'h01);
          mapper_write(15'h8001, 8'h13);
          mapper_write(15'h8000, 8'h02);
          mapper_write(15'h8001, 8'h21);
          mapper_write(15'h8000, 8'h03);
          mapper_write(15'h8001, 8'h22);
          mapper_write(15'h8000, 8'h04);
          mapper_write(15'h8001, 8'h23);
          mapper_write(15'h8000, 8'h05);
          mapper_write(15'h8001, 8'h24);
          check(dut.o_chr_bank0_2k == 8'h10 && dut.o_chr_bank1_2k == 8'h12 &&
              dut.o_chr_bank2_1k == 8'h21 && dut.o_chr_bank5_1k == 8'h24,
              "MMC3 exposes even-aligned 2 KB and full-width 1 KB CHR banks");

          cpu_prg_adr = 15'h2000;
          #1;
          check(cpu_prg_rdat == 8'h21, "A000 window uses bank register 1");
          cpu_prg_adr = 15'h4000;
          #1;
          check(cpu_prg_rdat == 8'h70, "C000 window is fixed to the second-last bank");
          cpu_prg_adr = 15'h6000;
          #1;
          check(cpu_prg_rdat == 8'h71, "E000 window is fixed to the last bank");

          mapper_write(15'h8000, 8'h41);
          mapper_write(15'h8001, 8'h02);
          cpu_prg_adr = 15'h0000;
          #1;
          check(cpu_prg_rdat == 8'h71, "PRG mode 1 fixes the 8000 window to the last bank");
          cpu_prg_adr = 15'h4000;
          #1;
          check(cpu_prg_rdat == 8'h11, "PRG mode 1 maps the C000 window from bank register 0");

        mapper_write(15'hA001, 8'h01);
          cpu_prg_adr = 15'h2000;
        #1;
          check(cpu_prg_rdat == 8'h20 && mirror_mode == 2'b00,
              "MMC3-style bank data is addressable through the non-fixed PRG window");

          mapper_write(15'hA000, 8'h01);
          #1;
          check(mirror_mode == 2'b01 && mapper4_active,
              "mirroring mode is controlled by the A000 register");

          mapper_write(15'hC000, 8'h01);
          #1;
          check(mirror_mode == 2'b01 && mapper4_active,
              "IRQ latch writes do not disturb PRG window mapping");

                mapper_write(15'hC000, 8'h02);
                mapper_write(15'hC001, 8'h00);
                mapper_write(15'hE001, 8'h00);
                check(irq_n == 1'b1, "IRQ is inactive until the counter expires");
                ppu_a12_rise();
                check(irq_n == 1'b1, "IRQ latch value is loaded on the first A12 edge");
                ppu_a12_rise();
                check(irq_n == 1'b1, "IRQ counter decrements before asserting");
                ppu_a12_rise();
                check(irq_n == 1'b0, "IRQ asserts when the reloaded counter reaches zero");
                mapper_write(15'hE000, 8'h00);
                check(irq_n == 1'b1, "IRQ disable clears the pending interrupt");

        $display("PASS: nes_mapper4 MMC3 PRG banking checks");
        $finish;
    end
endmodule
`default_nettype wire
