// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module nes_mapper1_tb;
    logic clk;
    logic rst_n;
    logic [14:0] cpu_prg_adr;
    logic cpu_wr;
    logic [7:0] cpu_wdat;
    wire [7:0] cpu_prg_rdat;
    wire [4:0] chr_bank0;
    wire [4:0] chr_bank1;
    wire [1:0] mirror_mode;

    nes_mapper1 #(.PRG_BANKS(4), .ADDR_WIDTH(16)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_cpu_prg_adr(cpu_prg_adr),
        .i_cpu_wr(cpu_wr), .i_cpu_wdat(cpu_wdat),
        .o_cpu_prg_rdat(cpu_prg_rdat), .o_chr_bank0(chr_bank0),
        .o_chr_bank1(chr_bank1), .o_mirror_mode(mirror_mode)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    task automatic check(input logic [7:0] got, input logic [7:0] expected,
                         input string message);
        if (got !== expected)
            $fatal(1, "FAIL [%0s] got=%02h exp=%02h", message, got, expected);
    endtask

    // One CPU write, then a cycle without one: a 6502 never writes $8000-$FFFF on two
    // cycles in a row except in a read-modify-write, whose second write the MMC1 ignores.
    task automatic write_bit(input logic bit_value);
        begin
            cpu_wdat = {7'b0, bit_value};
            cpu_wr = 1'b1;
            @(posedge clk);
            #1;
            cpu_wr = 1'b0;
            @(posedge clk);
            #1;
        end
    endtask

    // A read-modify-write's two writes on consecutive cycles: first, then second.
    task automatic write_rmw(input logic [7:0] first, input logic [7:0] second);
        begin
            cpu_wdat = first;
            cpu_wr = 1'b1;
            @(posedge clk);
            #1;
            cpu_wdat = second;
            @(posedge clk);
            #1;
            cpu_wr = 1'b0;
            @(posedge clk);
            #1;
        end
    endtask

    task automatic write_serial(input logic [14:0] register_address,
                                 input logic [4:0] value);
        integer bit_index;
        begin
            for (bit_index = 0; bit_index < 5; bit_index = bit_index + 1)
                begin
                    cpu_prg_adr = register_address;
                    write_bit(value[bit_index]);
                end
        end
    endtask

    initial begin
        rst_n = 1'b0;
        cpu_prg_adr = 15'h0000;
        cpu_wr = 1'b0;
        cpu_wdat = 8'h00;
        repeat (2) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;

        dut.u_prg_banks.r_mem[16'h0000] = 8'h10;
        dut.u_prg_banks.r_mem[16'h4000] = 8'h20;
        dut.u_prg_banks.r_mem[16'h8000] = 8'h30;
        dut.u_prg_banks.r_mem[16'hC000] = 8'h40;

        cpu_prg_adr = 15'h0000;
        #1;
        check(cpu_prg_rdat, 8'h10, "reset selects bank 0 at $8000");
        cpu_prg_adr = 15'h4000;
        #1;
        check(cpu_prg_rdat, 8'h40, "reset fixes last bank at $C000");

        write_serial(15'h6000, 5'b00010);
        cpu_prg_adr = 15'h0000;
        #1;
        check(cpu_prg_rdat, 8'h30, "serial PRG write selects bank 2");
        cpu_prg_adr = 15'h4000;
        #1;
        check(cpu_prg_rdat, 8'h40, "switch mode preserves fixed upper bank");

        cpu_prg_adr = 15'h0000;
        cpu_wdat = 8'h80;
        cpu_wr = 1'b1;
        @(posedge clk);
        #1;
        cpu_wr = 1'b0;
        @(posedge clk);
        #1;
        write_serial(15'h0000, 5'b01000);
        cpu_prg_adr = 15'h0000;
        #1;
        check(cpu_prg_rdat, 8'h10, "mode 2 fixes bank 0 at $8000");
        cpu_prg_adr = 15'h4000;
        #1;
        check(cpu_prg_rdat, 8'h30, "mode 2 switches bank at $C000");

        write_serial(15'h0000, 5'b01101);
        check(mirror_mode, 2'b01, "control serial write selects one-screen upper mirroring");
        write_serial(15'h2000, 5'b00101);
        check(chr_bank0, 5'b00101, "CHR bank 0 serial write is retained");
        write_serial(15'h4000, 5'b01010);
        check(chr_bank1, 5'b01010, "CHR bank 1 serial write is retained");

        // Consecutive-cycle writes: the MMC1 takes the first and ignores the second.
        // INC $8000 on $FF writes $FF (reset) and then $00: with two bits already
        // shifted in, the reset must win and the $00 must not start a new value.
        cpu_prg_adr = 15'h2000;
        write_bit(1'b1);
        write_bit(1'b1);
        write_rmw(8'hFF, 8'h00);
        write_serial(15'h2000, 5'b10011);
        check(chr_bank0, 5'b10011, "RMW $FF/$00: reset taken, second write ignored");
        // ROR $A000 on $01 writes $01 and then $80: only the first is a data bit,
        // so four more writes complete the value with $01's bit 0 as bit 0.
        cpu_prg_adr = 15'h4000;
        write_rmw(8'h01, 8'h80);
        write_bit(1'b0);
        write_bit(1'b1);
        write_bit(1'b1);
        write_bit(1'b0);
        check(chr_bank1, 5'b01101, "RMW $01/$80: first write shifted, reset in second ignored");
        // A third consecutive write is ignored too (it follows a write).
        cpu_prg_adr = 15'h2000;
        cpu_wdat = 8'h01; cpu_wr = 1'b1;
        @(posedge clk); #1;
        cpu_wdat = 8'h00;
        @(posedge clk); #1;
        cpu_wdat = 8'h00;
        @(posedge clk); #1;
        cpu_wr = 1'b0;
        @(posedge clk); #1;
        write_bit(1'b0);
        write_bit(1'b0);
        write_bit(1'b0);
        write_bit(1'b1);
        check(chr_bank0, 5'b10001, "three consecutive writes shift one bit");

        $display("PASS: nes_mapper1 MMC1 serial and PRG checks");
        $finish;
    end
endmodule
`default_nettype wire